import 'dart:io';
import 'dart:typed_data';

import 'package:audionotebook/pipelines/vad.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const window = 512;

  test(
    'feeds recurrent state, pads the last window and releases tensors',
    () async {
      final directory = await Directory.systemTemp.createTemp('vad_test_');
      await File('${directory.path}/silero_vad.onnx').writeAsBytes([1]);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
      const onnxChannel = MethodChannel('flutter_onnxruntime');
      final values = <String, Object>{};
      final inputs = <Map<String, String>>[];
      var nextId = 0;
      var sessionsClosed = 0;

      messenger.setMockMethodCallHandler(
        pathChannel,
        (call) async => directory.path,
      );
      messenger.setMockMethodCallHandler(onnxChannel, (call) async {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        switch (call.method) {
          case 'createSession':
            return {
              'sessionId': 'session',
              'inputNames': ['x', 'h', 'c'],
              'outputNames': ['prob', 'new_h', 'new_c'],
            };
          case 'createOrtValue':
            final id = 'value${nextId++}';
            values[id] = args['data'] as Object;
            return {
              'valueId': id,
              'dataType': 'float32',
              'shape': args['shape'],
            };
          case 'runInference':
            final rawInputs = args['inputs'] as Map;
            final frame = {
              for (final entry in rawInputs.entries)
                entry.key as String: (entry.value as Map)['valueId'] as String,
            };
            inputs.add(frame);
            final audio = values[frame['x']] as Float32List;
            if (inputs.length == 2) {
              expect(audio[0], 0.25);
              expect(audio.sublist(1).every((sample) => sample == 0), isTrue);
              expect(frame['h'], 'h0');
              expect(frame['c'], 'c0');
            }
            final n = inputs.length - 1;
            values['p$n'] = [0.1];
            values['h$n'] = Float32List(128);
            values['c$n'] = Float32List(128);
            return {
              'prob': [
                'p$n',
                'float32',
                [1, 1],
              ],
              'new_h': [
                'h$n',
                'float32',
                [2, 1, 64],
              ],
              'new_c': [
                'c$n',
                'float32',
                [2, 1, 64],
              ],
            };
          case 'getOrtValueData':
            return {'data': values[args['valueId']]};
          case 'releaseOrtValue':
            expect(values.remove(args['valueId']), isNotNull);
            return null;
          case 'closeSession':
            sessionsClosed++;
            return null;
          default:
            throw StateError('Unexpected method ${call.method}');
        }
      });
      try {
        final waveform = List<double>.filled(window + 1, 0)..last = 0.25;
        expect(await detectVoiceSegments(waveform, vadSampleRate), isEmpty);
        expect(inputs, hasLength(2));
        expect(values, isEmpty);
        expect(sessionsClosed, 1);
      } finally {
        messenger.setMockMethodCallHandler(pathChannel, null);
        messenger.setMockMethodCallHandler(onnxChannel, null);
        await directory.delete(recursive: true);
      }
    },
  );

  test('joins short gaps and keeps longer gaps separate', () {
    final probabilities = [
      ...List.filled(2, 0.0),
      ...List.filled(20, 0.9),
      ...List.filled(7, 0.1),
      ...List.filled(20, 0.9),
      ...List.filled(8, 0.1),
      ...List.filled(40, 0.9),
    ];
    final samples = probabilities.length * window;
    final segments = segmentsFromVadProbabilities(probabilities, samples);
    expect(segments, hasLength(2));
    expect(segments[0].start, closeTo((2 * window - 480) / samples, 1e-9));
    expect(segments[0].end, closeTo((49 * window + 480) / samples, 1e-9));
    expect(segments[1].end, 1.0);
    expect(segments.map((s) => s.index), [0, 1]);
  });

  test('discards short speech before adding padding', () {
    final probabilities = [
      ...List.filled(31, 0.8),
      ...List.filled(10, 0.0),
      ...List.filled(32, 0.8),
    ];
    final segments = segmentsFromVadProbabilities(
      probabilities,
      probabilities.length * window,
    );
    expect(segments, hasLength(1));
    expect(segments.single.start, greaterThan(0.5));
  });

  test('splits long speech without gaps or extending past the audio', () {
    const samples = 16000 * 17 + 100;
    final probabilities = List.filled((samples + window - 1) ~/ window, 0.8);
    final segments = segmentsFromVadProbabilities(probabilities, samples);
    expect(segments, hasLength(3));
    expect(segments.first.start, 0);
    expect(segments.last.end, 1);
    for (var i = 0; i < segments.length; i++) {
      expect(
        (segments[i].end - segments[i].start) * samples,
        lessThanOrEqualTo(128000),
      );
      if (i > 0) expect(segments[i - 1].end, segments[i].start);
    }
  });

  test('rejects unsupported rates and handles empty audio', () async {
    await expectLater(detectVoiceSegments([], 8000), throwsArgumentError);
    expect(await detectVoiceSegments([], vadSampleRate), isEmpty);
    expect(segmentsFromVadProbabilities(List.filled(4, 0.0), 2000), isEmpty);
  });
}
