import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audionotebook/model/voice_segment.dart';
import 'package:audionotebook/services/transcription_service.dart';
import 'package:audionotebook/ui/audio_page/audio_page_manager.dart';
import 'package:audionotebook/utils/pipeline_control.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _TranscriptionService extends TranscriptionService {
  final started = Completer<void>();
  final result = Completer<List<String>>();
  List<({double start, double end})>? ranges;
  List<SegmentLanguage>? languages;
  File? decoded;

  @override
  Future<File> prepareAudio(String audioPath) async {
    final directory = await Directory.systemTemp.createTemp('segment_asr_');
    decoded = await File('${directory.path}/audio.wav').writeAsString('');
    return decoded!;
  }

  @override
  Future<List<String>> transcribe(
    File audio,
    List<({double start, double end})> ranges, [
    List<SegmentLanguage>? languages,
    PipelineControl? control,
  ]) {
    this.ranges = ranges;
    this.languages = languages;
    started.complete();
    return result.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory support;
  late _TranscriptionService service;
  late AudioPageManager manager;

  setUp(() async {
    support = await Directory.systemTemp.createTemp('segment_asr_support_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => support.path);
    service = _TranscriptionService();
    manager = AudioPageManager(transcriptionService: service);
    manager.value = manager.value.copyWith(
      audioPath: '/recording.wav',
      fragments: [
        Segment(index: 0, start: 0, end: 1, text: 'Keep'),
        Segment(
          index: 1,
          start: 1.25,
          end: 2.5,
          text: 'Old text',
          notes: 'Keep note',
          language: SegmentLanguage.english,
          audioPath: 'segment.wav',
        ),
      ],
    );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    manager.dispose();
    await support.delete(recursive: true);
  });

  test('replaces only the selected segment and persists the result', () async {
    final first = manager.value.fragments.first;
    final operation = manager.transcribeSegment(1);
    await service.started.future;
    expect(manager.value.isTranscribing, isTrue);
    expect(service.ranges, [(start: 1.25, end: 2.5)]);
    expect(service.languages, [SegmentLanguage.english]);

    service.result.complete(['New text']);
    await operation;

    final updated = manager.value.fragments[1];
    expect(manager.value.fragments.first, same(first));
    expect(updated.text, 'New text');
    expect(updated.notes, 'Keep note');
    expect(updated.language, SegmentLanguage.english);
    expect(updated.audioPath, 'segment.wav');
    expect((updated.index, updated.start, updated.end), (1, 1.25, 2.5));
    expect(manager.value.isTranscribing, isFalse);
    expect(await service.decoded!.parent.exists(), isFalse);
    final cache = jsonDecode(
      await File('${support.path}/segments.json').readAsString(),
    ) as Map<String, dynamic>;
    expect(cache['/recording.wav'][0]['text'], 'Keep');
    expect(cache['/recording.wav'][1]['text'], 'New text');
    expect(cache['/recording.wav'][1]['notes'], 'Keep note');
  });

  test('does not overwrite a segment edited while ASR is running', () async {
    final operation = manager.transcribeSegment(1);
    await service.started.future;
    final current = manager.value.fragments;
    manager.value = manager.value.copyWith(
      fragments: [
        current.first,
        Segment(index: 1, start: 1.25, end: 2.5, text: 'Manual edit'),
      ],
    );
    final assertion = expectLater(operation, throwsStateError);
    service.result.complete(['Stale result']);
    await assertion;
    expect(manager.value.fragments[1].text, 'Manual edit');
    expect(manager.value.isTranscribing, isFalse);
    expect(await service.decoded!.parent.exists(), isFalse);
  });

  test('cancellation leaves the original text intact', () async {
    final control = PipelineControl();
    final operation = manager.transcribeSegment(1, control: control);
    await service.started.future;
    control.cancel();
    final assertion = expectLater(operation, throwsA(isA<PipelineCancelled>()));
    service.result.complete(['Cancelled result']);
    await assertion;
    expect(manager.value.fragments[1].text, 'Old text');
    expect(manager.value.isTranscribing, isFalse);
    expect(await service.decoded!.parent.exists(), isFalse);
  });

  test('ASR failure leaves the original text intact', () async {
    final operation = manager.transcribeSegment(1);
    await service.started.future;
    final assertion = expectLater(operation, throwsStateError);
    service.result.completeError(StateError('ASR failed'));
    await assertion;
    expect(manager.value.fragments[1].text, 'Old text');
    expect(manager.value.isTranscribing, isFalse);
    expect(await service.decoded!.parent.exists(), isFalse);
  });

  test('timing changes invalidate the pending result', () async {
    final operation = manager.transcribeSegment(1);
    await service.started.future;
    manager.value.fragments[1].setTiming(start: 1.5, end: 2.5);
    final assertion = expectLater(operation, throwsStateError);
    service.result.complete(['Stale result']);
    await assertion;
    expect(manager.value.fragments[1].text, 'Old text');
    expect(manager.value.isTranscribing, isFalse);
  });

  test('rejects invalid and busy segments without starting ASR', () async {
    manager.value = manager.value.copyWith(
      fragments: [Segment(index: 0, start: -1, end: -1)],
    );
    await expectLater(manager.transcribeSegment(0), throwsStateError);
    manager.value = manager.value.copyWith(isTranscribing: true);
    await expectLater(manager.transcribeSegment(0), throwsStateError);
    manager.value = manager.value.copyWith(
      isTranscribing: false,
      fragments: [Segment(index: 0, start: 0, end: 1, isComment: true)],
    );
    await expectLater(manager.transcribeSegment(0), throwsStateError);
    await expectLater(manager.transcribeSegment(1), throwsRangeError);
    expect(service.started.isCompleted, isFalse);
  });
}
