import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audionotebook/model/voice_segment.dart';
import 'package:audionotebook/utils/pipeline_control.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:logger/logger.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

Logger logger = Logger();

const _sampleRate = 16000;
const _nFft = 400;
const _hop = 160;
const _nMels = 80;
const _nFrames = 3000;
const _maxSamples = 30 * _sampleRate;
const _startOfTranscript = 50258;
const _englishToken = 50259;
const _languageCount = 99;
const _minSamples = 400;
const _languageThreshold = 0.9; // Minimum probability for english detection

/// English vs. non-English detection using Whisper-tiny's language head.
class LanguageId {
  Future<String> get modelDirectory async =>
      path.join((await getApplicationSupportDirectory()).path, 'whisper-lid');

  /// Labels normalized-position ranges in mono 16 kHz audio as english, or
  /// mvskoke when the audio is not English.
  Future<List<SegmentLanguage>> identify(
    List<double> samples,
    List<({double start, double end})> ranges, {
    PipelineControl? control,
  }) async {
    if (ranges.isEmpty) return [];

    final directory = await modelDirectory;
    final encoderFile = File(path.join(directory, 'encoder.onnx'));
    final decoderFile = File(path.join(directory, 'decoder.onnx'));
    if (!await encoderFile.exists() || !await decoderFile.exists()) {
      final e =
          'Whisper language detection model not installed. Install it to '
          '$directory (download it from Settings). Segments remain unlabeled.';
      logger.e(e);
      throw StateError(e);
    }

    final options = OrtSessionOptions(intraOpNumThreads: 4);
    final encoder = await OnnxRuntime().createSession(
      encoderFile.path,
      options: options,
    );
    OrtSession? decoder;
    try {
      decoder = await OnnxRuntime().createSession(
        decoderFile.path,
        options: options,
      );
      final results = <SegmentLanguage>[];
      for (final range in ranges) {
        control?.check();
        control?.report(results.length / ranges.length);
        if (!range.start.isFinite ||
            !range.end.isFinite ||
            range.start < 0 ||
            range.end > 1 ||
            range.end <= range.start) {
          throw ArgumentError('Invalid language detection range: $range');
        }
        final start = (range.start * samples.length).floor();
        final end = (range.end * samples.length).ceil();
        if (end - start < _minSamples) {
          throw ArgumentError('Audio segment is too short for detection.');
        }
        final chunk = samples.sublist(
          start,
          math.min(end, start + _maxSamples),
        );
        final label = await _identifyChunk(encoder, decoder, chunk);
        results.add(label);
      }
      return results;
    } finally {
      await decoder?.close();
      await encoder.close();
    }
  }

  Future<SegmentLanguage> _identifyChunk(
    OrtSession encoder,
    OrtSession decoder,
    List<double> chunk,
  ) async {
    final features = logMelSpectrogram(chunk);
    final featureTensor = await OrtValue.fromList(features, [
      1,
      _nMels,
      _nFrames,
    ]);
    final tokens = await OrtValue.fromList(
      Int64List.fromList([_startOfTranscript]),
      [1, 1],
    );
    Map<String, OrtValue>? encoded;
    Map<String, OrtValue>? decoded;
    try {
      encoded = await encoder.run({'input_features': featureTensor});
      final hidden = encoded['last_hidden_state'];
      if (hidden == null) {
        throw const FormatException('Missing Whisper encoder output.');
      }
      decoded = await decoder.run({
        'input_ids': tokens,
        'encoder_hidden_states': hidden,
      });
      final logits = decoded['logits'];
      if (logits == null || logits.shape.length != 3) {
        throw const FormatException('Unexpected Whisper decoder output.');
      }
      final values = await logits.asFlattenedList();
      final vocab = logits.shape[2];
      if (values.length < vocab || vocab < _englishToken + _languageCount) {
        throw const FormatException('Unexpected Whisper decoder output.');
      }
      final offset = values.length - vocab;
      return languageFromLogits(
        values.sublist(
          offset + _englishToken,
          offset + _englishToken + _languageCount,
        ),
      );
    } finally {
      await featureTensor.dispose();
      await tokens.dispose();
      for (final output in [...?encoded?.values, ...?decoded?.values]) {
        await output.dispose();
      }
    }
  }
}

/// [logits] cover Whisper's language tokens, English first. Anything that is
/// not predominantly English is treated as Mvskoke.
@visibleForTesting
SegmentLanguage languageFromLogits(List<dynamic> logits) {
  if (logits.length != _languageCount) {
    throw const FormatException('Invalid Whisper language logits.');
  }
  var maxLogit = double.negativeInfinity;
  for (final value in logits) {
    if (value is! num || !value.isFinite) {
      throw const FormatException('Invalid Whisper language logits.');
    }
    maxLogit = math.max(maxLogit, value.toDouble());
  }
  var sum = 0.0;
  for (final value in logits) {
    sum += math.exp((value as num).toDouble() - maxLogit);
  }
  final englishProbability =
      math.exp((logits[0] as num).toDouble() - maxLogit) / sum;
  return englishProbability >= _languageThreshold
      ? SegmentLanguage.english
      : SegmentLanguage.mvskoke;
}

/// Whisper log-mel features, padded to 30 s: shape [80, 3000], row-major.
Float32List logMelSpectrogram(List<double> samples) {
  final length = math.min(samples.length, _maxSamples);
  // Audio is zero-padded to 30 s, so later frames are pure silence.
  final frames = math.min(_nFrames, length ~/ _hop + 2);
  const bins = _nFft ~/ 2 + 1;
  final padded = Float64List(frames * _hop + _nFft);
  for (var i = 0; i < length; i++) {
    padded[_nFft ~/ 2 + i] = samples[i];
  }
  // Reflect the start, as in a centered STFT.
  for (var i = 1; i <= _nFft ~/ 2; i++) {
    if (i < length) padded[_nFft ~/ 2 - i] = samples[i];
  }
  final window = Float64List.fromList(
    List.generate(_nFft, (n) => 0.5 - 0.5 * math.cos(2 * math.pi * n / _nFft)),
  );
  final cosTable = _dftTable(math.cos);
  final sinTable = _dftTable(math.sin);
  final filters = _melFilters;

  final mel = List<Float64List>.generate(_nMels, (_) => Float64List(frames));
  final frame = Float64List(_nFft);
  final power = Float64List(bins);
  for (var t = 0; t < frames; t++) {
    for (var n = 0; n < _nFft; n++) {
      frame[n] = padded[t * _hop + n] * window[n];
    }
    for (var k = 0; k < bins; k++) {
      var re = 0.0;
      var im = 0.0;
      final row = k * _nFft;
      for (var n = 0; n < _nFft; n++) {
        re += frame[n] * cosTable[row + n];
        im -= frame[n] * sinTable[row + n];
      }
      power[k] = re * re + im * im;
    }
    for (var m = 0; m < _nMels; m++) {
      var sum = 0.0;
      final row = m * bins;
      for (var k = 0; k < bins; k++) {
        sum += filters[row + k] * power[k];
      }
      mel[m][t] = sum;
    }
  }

  final usedFrames = frames;
  var maxLog = -10.0;
  final logs = List<Float64List>.generate(_nMels, (m) {
    final row = Float64List(usedFrames);
    for (var t = 0; t < usedFrames; t++) {
      row[t] = math.log(math.max(mel[m][t], 1e-10)) / math.ln10;
      maxLog = math.max(maxLog, row[t]);
    }
    return row;
  });
  final output = Float32List(_nMels * _nFrames);
  for (var m = 0; m < _nMels; m++) {
    for (var t = 0; t < _nFrames; t++) {
      // Frames past the audio are silence, whose log value is -10.
      final value = t < usedFrames ? logs[m][t] : -10.0;
      output[m * _nFrames + t] = (math.max(value, maxLog - 8) + 4) / 4;
    }
  }
  return output;
}

Float64List _dftTable(double Function(num) fn) {
  const bins = _nFft ~/ 2 + 1;
  final table = Float64List(bins * _nFft);
  for (var k = 0; k < bins; k++) {
    for (var n = 0; n < _nFft; n++) {
      table[k * _nFft + n] = fn(2 * math.pi * k * n / _nFft);
    }
  }
  return table;
}

/// Slaney-scale mel filterbank [80 x 201], matching Whisper's.
final Float64List _melFilters = _buildMelFilters();

double _hzToMel(double hz) => hz < 1000
    ? hz / (200 / 3)
    : 15 + math.log(hz / 1000) / (math.log(6.4) / 27);

double _melToHz(double mel) => mel < 15
    ? mel * (200 / 3)
    : 1000 * math.exp(math.log(6.4) / 27 * (mel - 15));

Float64List _buildMelFilters() {
  const bins = _nFft ~/ 2 + 1;
  final maxMel = _hzToMel(_sampleRate / 2);
  final points = List.generate(
    _nMels + 2,
    (i) => _melToHz(maxMel * i / (_nMels + 1)),
  );
  final filters = Float64List(_nMels * bins);
  for (var m = 0; m < _nMels; m++) {
    final norm = 2 / (points[m + 2] - points[m]);
    for (var k = 0; k < bins; k++) {
      final hz = k * _sampleRate / _nFft;
      final lower = (hz - points[m]) / (points[m + 1] - points[m]);
      final upper = (points[m + 2] - hz) / (points[m + 2] - points[m + 1]);
      filters[m * bins + k] = math.max(0, math.min(lower, upper)) * norm;
    }
  }
  return filters;
}
