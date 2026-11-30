import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:audionotebook/pipelines/language_id.dart';
import 'package:audionotebook/utils/pipeline_control.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:path/path.dart' as path;

const _prompt = [50258, 50259, 50359, 50363];
const _endOfText = 50257;
const _maxTokens = 128;
const _maxSamples = 30 * 16000;

/// English transcription with Whisper tiny, using greedy decoding.
class WhisperAsr {
  WhisperAsr(this.directory);

  final String directory;

  Future<List<String>> transcribe(
    List<List<double>> chunks, {
    PipelineControl? control,
  }) async {
    final encoderFile = File(path.join(directory, 'encoder.onnx'));
    final decoderFile = File(path.join(directory, 'decoder.onnx'));
    final vocabFile = File(path.join(directory, 'vocab.json'));
    if (!await encoderFile.exists() ||
        !await decoderFile.exists() ||
        !await vocabFile.exists()) {
      throw StateError(
        'Whisper model not installed. Install it to $directory as described '
        'in the README (language detection download in Settings).',
      );
    }
    final vocab = jsonDecode(await vocabFile.readAsString());
    if (vocab is! Map) throw const FormatException('Invalid Whisper vocab.');
    final tokens = <int, String>{
      for (final e in vocab.entries) e.value as int: e.key as String,
    };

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
      final results = <String>[];
      for (final chunk in chunks) {
        control?.check();
        control?.report(results.length / chunks.length);
        results.add(
          await _transcribeChunk(encoder, decoder, tokens, chunk, control),
        );
      }
      return results;
    } finally {
      await decoder?.close();
      await encoder.close();
    }
  }

  Future<String> _transcribeChunk(
    OrtSession encoder,
    OrtSession decoder,
    Map<int, String> tokens,
    List<double> chunk,
    PipelineControl? control,
  ) async {
    final features = logMelSpectrogram(
      chunk.length > _maxSamples ? chunk.sublist(0, _maxSamples) : chunk,
    );
    final featureTensor = await OrtValue.fromList(features, [1, 80, 3000]);
    Map<String, OrtValue>? encoded;
    try {
      encoded = await encoder.run({'input_features': featureTensor});
      final hidden = encoded['last_hidden_state'];
      if (hidden == null) {
        throw const FormatException('Missing Whisper encoder output.');
      }
      final generated = <int>[..._prompt];
      while (generated.length - _prompt.length < _maxTokens) {
        control?.check();
        final ids = await OrtValue.fromList(Int64List.fromList(generated), [
          1,
          generated.length,
        ]);
        Map<String, OrtValue>? decoded;
        try {
          decoded = await decoder.run({
            'input_ids': ids,
            'encoder_hidden_states': hidden,
          });
          final logits = decoded['logits'];
          if (logits == null || logits.shape.length != 3) {
            throw const FormatException('Unexpected Whisper decoder output.');
          }
          final vocab = logits.shape[2];
          final values = await logits.asFlattenedList();
          final offset = values.length - vocab;
          // Special tokens past end-of-text (timestamps etc.) are excluded.
          var best = 0;
          for (var i = 1; i <= _endOfText && i < vocab; i++) {
            if ((values[offset + i] as num) > (values[offset + best] as num)) {
              best = i;
            }
          }
          if (best == _endOfText) break;
          generated.add(best);
        } finally {
          await ids.dispose();
          for (final output in decoded?.values ?? <OrtValue>[]) {
            await output.dispose();
          }
        }
      }
      return decodeWhisperTokens(generated.sublist(_prompt.length), tokens);
    } finally {
      await featureTensor.dispose();
      for (final output in encoded?.values ?? <OrtValue>[]) {
        await output.dispose();
      }
    }
  }
}

/// Maps GPT-2 byte-level BPE tokens back to text.
@visibleForTesting
String decodeWhisperTokens(List<int> ids, Map<int, String> tokens) {
  final byteForChar = _byteForChar;
  final bytes = <int>[];
  for (final id in ids) {
    final token = tokens[id];
    if (token == null) throw FormatException('Unknown token $id.');
    for (final rune in token.runes) {
      final byte = byteForChar[rune];
      if (byte == null) throw FormatException('Unexpected token char.');
      bytes.add(byte);
    }
  }
  return utf8.decode(bytes, allowMalformed: true).trim();
}

final Map<int, int> _byteForChar = () {
  final printable = <int>[
    for (var i = 33; i <= 126; i++) i,
    for (var i = 161; i <= 172; i++) i,
    for (var i = 174; i <= 255; i++) i,
  ];
  final map = <int, int>{for (final b in printable) b: b};
  var extra = 0;
  for (var b = 0; b < 256; b++) {
    if (!map.containsKey(b)) map[256 + extra++] = b;
  }
  return map;
}();
