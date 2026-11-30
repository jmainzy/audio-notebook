import 'dart:typed_data';

import 'package:audionotebook/model/voice_segment.dart';
import 'package:audionotebook/utils/pipeline_control.dart';
import 'package:flutter/foundation.dart' show listEquals, visibleForTesting;
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';

const int vadSampleRate = 16000;
const int _windowSamples = 512;
const int _stateSize = 2 * 64;
const double _speechThreshold = 0.5;
const int _silenceGapToleranceMs = 250;
const int _speechPaddingMs = 30;
const int _targetSegmentDurationMs = 8000;

/// Detects speech in a normalized mono 16 kHz waveform.
///
/// Segment positions are fractions of the original waveform's length.
Future<List<Segment>> detectVoiceSegments(
  List<double> waveform,
  int sampleRate, {
  PipelineControl? control,
}) async {
  if (sampleRate != vadSampleRate) {
    throw ArgumentError.value(sampleRate, 'sampleRate', 'Expected 16000 Hz');
  }
  if (waveform.isEmpty) return <Segment>[];

  final session = await OnnxRuntime().createSessionFromAsset(
    'assets/silero_vad.onnx',
    options: OrtSessionOptions(intraOpNumThreads: 1, interOpNumThreads: 1),
  );
  OrtValue? h;
  OrtValue? c;
  try {
    h = await OrtValue.fromList(Float32List(_stateSize), [2, 1, 64]);
    c = await OrtValue.fromList(Float32List(_stateSize), [2, 1, 64]);
    final probabilities = <double>[];
    for (var offset = 0; offset < waveform.length; offset += _windowSamples) {
      final window = Float32List(_windowSamples);
      final count = (waveform.length - offset).clamp(0, _windowSamples);
      control?.check();
      control?.report(offset / waveform.length);
      window.setRange(0, count, waveform, offset);
      final input = await OrtValue.fromList(window, [1, _windowSamples]);
      Map<String, OrtValue>? outputs;
      try {
        outputs = await session.run({'x': input, 'h': h!, 'c': c!});
        final probability = outputs['prob'];
        final nextH = outputs['new_h'];
        final nextC = outputs['new_c'];
        if (probability == null ||
            nextH == null ||
            nextC == null ||
            !listEquals(nextH.shape, [2, 1, 64]) ||
            !listEquals(nextC.shape, [2, 1, 64])) {
          throw const FormatException('Unexpected Silero VAD output.');
        }
        final values = await probability.asFlattenedList();
        if (values.length != 1 || values.single is! num) {
          throw const FormatException('Invalid Silero VAD probability.');
        }
        final value = (values.single as num).toDouble();
        if (!value.isFinite || value < 0 || value > 1) {
          throw const FormatException('Invalid Silero VAD probability.');
        }
        probabilities.add(value);
        await h.dispose();
        h = outputs.remove('new_h')!;
        await c.dispose();
        c = outputs.remove('new_c')!;
      } finally {
        await input.dispose();
        if (outputs != null) {
          for (final output in outputs.values) {
            await output.dispose();
          }
        }
      }
    }
    return segmentsFromVadProbabilities(probabilities, waveform.length);
  } finally {
    await h?.dispose();
    await c?.dispose();
    await session.close();
  }
}

@visibleForTesting
List<Segment> segmentsFromVadProbabilities(
  List<double> probabilities,
  int sampleCount,
) {
  if (probabilities.isEmpty || sampleCount == 0) return <Segment>[];

  final decisions = probabilities.map((p) => p >= _speechThreshold).toList();
  final gapSamples = _silenceGapToleranceMs * vadSampleRate ~/ 1000;
  var frame = 0;
  while (frame < decisions.length) {
    if (decisions[frame]) {
      frame++;
      continue;
    }
    final start = frame;
    while (frame < decisions.length && !decisions[frame]) {
      frame++;
    }
    if (start > 0 &&
        frame < decisions.length &&
        (frame - start) * _windowSamples <= gapSamples) {
      decisions.fillRange(start, frame, true);
    }
  }

  final segments = <Segment>[];
  var startSample = -1;
  for (var i = 0; i <= decisions.length; i++) {
    final voiced = i < decisions.length && decisions[i];
    if (voiced && startSample == -1) {
      startSample = i * _windowSamples;
    } else if (!voiced && startSample != -1) {
      final endSample = (i * _windowSamples).clamp(0, sampleCount);
      if (endSample - startSample >= vadSampleRate) {
        final padding = _speechPaddingMs * vadSampleRate ~/ 1000;
        final start = (startSample - padding).clamp(0, sampleCount);
        final end = (endSample + padding).clamp(0, sampleCount);
        final target = _targetSegmentDurationMs * vadSampleRate ~/ 1000;
        final count = (end - start + target - 1) ~/ target;
        for (var index = 0; index < count; index++) {
          final segmentStart = start + (end - start) * index ~/ count;
          final segmentEnd = start + (end - start) * (index + 1) ~/ count;
          segments.add(
            Segment(
              start: segmentStart / sampleCount,
              end: segmentEnd / sampleCount,
              index: segments.length,
            ),
          );
        }
      }
      startSample = -1;
    }
  }
  return segments;
}
