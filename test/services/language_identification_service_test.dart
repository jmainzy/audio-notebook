import 'dart:math' as math;
import 'dart:io';

import 'package:audionotebook/model/voice_segment.dart';
import 'package:audionotebook/services/language_identification_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('log-mel features match the Whisper feature extractor', () {
    final samples = List<double>.generate(
      8000,
      (n) =>
          0.3 * math.sin(2 * math.pi * 440 * n / 16000) +
          0.1 * math.sin(2 * math.pi * 1500 * n / 16000 + 1),
    );
    final features = logMelSpectrogram(samples);
    expect(features.length, 80 * 3000);
    const expected = {
      (0, 0): 0.8830693,
      (10, 20): 1.2378137,
      (25, 30): -0.6727196,
      (40, 10): -0.21353793,
      (60, 0): 0.10202849,
      (5, 49): 0.2528907,
      (20, 499): -0.6727196,
    };
    expected.forEach((key, value) {
      expect(features[key.$1 * 3000 + key.$2], closeTo(value, 0.01));
    });
  });

  test('labels audio english only when English dominates the languages', () {
    List<double> logits(int best) =>
        List.generate(99, (i) => i == best ? 20.0 : 0.0);
    expect(languageFromLogits(logits(0)), SegmentLanguage.english);
    expect(languageFromLogits(logits(5)), SegmentLanguage.mvskoke);
    expect(languageFromLogits(List.filled(99, 1.0)), SegmentLanguage.mvskoke);
    expect(
      () => languageFromLogits(List.filled(99, double.nan)),
      throwsFormatException,
    );
    expect(() => languageFromLogits([0, 0]), throwsFormatException);
  });

  test('defaults new segments to unlabeled', () {
    expect(
      Segment(index: 0, start: 0, end: 1).language,
      SegmentLanguage.unlabeled,
    );
  });

  test('reports a missing model instead of assigning a language', () async {
    final directory = await Directory.systemTemp.createTemp('lid_missing_');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (call) async => directory.path);
    try {
      await expectLater(
        LanguageIdentificationService().identify(List.filled(800, 0), [
          (start: 0, end: 1),
        ]),
        throwsStateError,
      );
    } finally {
      messenger.setMockMethodCallHandler(channel, null);
      await directory.delete(recursive: true);
    }
  });
}
