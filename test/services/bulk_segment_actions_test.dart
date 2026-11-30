import 'dart:convert';
import 'dart:io';

import 'package:audionotebook/model/audio_item.dart';
import 'package:audionotebook/model/voice_segment.dart';
import 'package:audionotebook/ui/audio_page/audio_page.dart';
import 'package:audionotebook/ui/audio_page/audio_page_manager.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _TestManager extends AudioPageManager {
  @override
  Future<void> loadAudio(String filepath) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const audioPath = '/recording.wav';
  const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory directory;
  late _TestManager manager;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('segment_actions_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, (call) async => directory.path);
    manager = _TestManager();
    manager.value = manager.value.copyWith(
      audioPath: audioPath,
      audioDuration: const Duration(seconds: 10),
      selectedFragmentIndex: 0,
      focusedFragmentIndex: 0,
      fragments: [
        Segment(
          index: 0,
          start: 1,
          end: 4,
          text: 'Spoken words',
          notes: 'Keep this note',
          language: SegmentLanguage.mvskoke,
        ),
      ],
    );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, null);
    manager.dispose();
    await directory.delete(recursive: true);
  });

  testWidgets('menu actions require confirmation and save changes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: AudioDetailPage(
          pageManager: manager,
          entry: AudioItem(
            file: File(audioPath),
            createdAt: DateTime(2026),
            duration: const Duration(seconds: 10),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byTooltip('Segment actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear all transcriptions'));
    await tester.pumpAndSettle();
    expect(find.text('Clear all transcriptions?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(manager.value.fragments.single.text, 'Spoken words');

    await tester.tap(find.byTooltip('Segment actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear all transcriptions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear all'));
    await tester.pumpAndSettle();
    final segment = manager.value.fragments.single;
    expect(segment.text, isEmpty);
    expect(segment.notes, 'Keep this note');
    expect(segment.language, SegmentLanguage.mvskoke);
    expect(segment.start, 1);
    expect(segment.end, 4);
    final cacheFile = File('${directory.path}/segments.json');
    var cache = jsonDecode(await cacheFile.readAsString()) as Map;
    expect(cache[audioPath][0]['text'], '');

    await tester.tap(find.byTooltip('Segment actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete all segments'));
    await tester.pumpAndSettle();
    expect(find.text('Delete all segments?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(manager.value.fragments, hasLength(1));

    await tester.tap(find.byTooltip('Segment actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete all segments'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete all'));
    await tester.pumpAndSettle();
    expect(manager.value.fragments, isEmpty);
    expect(manager.value.selectedFragmentIndex, isNull);
    expect(manager.value.focusedFragmentIndex, isNull);
    cache = jsonDecode(await cacheFile.readAsString()) as Map;
    expect(cache[audioPath], isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  test('clear preserves comments and rejects stale or busy actions', () async {
    final comment = Segment(
      index: 1,
      start: -1,
      end: -1,
      text: 'Comment text',
      notes: 'Comment note',
      isComment: true,
      language: SegmentLanguage.comment,
      audioPath: '/comment.wav',
    );
    manager.value = manager.value.copyWith(
      fragments: [...manager.value.fragments, comment],
    );
    await expectLater(
      manager.deleteAllSegments('/other.wav'),
      throwsStateError,
    );
    manager.value = manager.value.copyWith(isTranscribing: true);
    await expectLater(
      manager.clearAllTranscriptions(audioPath),
      throwsStateError,
    );
    manager.value = manager.value.copyWith(isTranscribing: false);
    await manager.clearAllTranscriptions(audioPath);
    expect(manager.value.fragments[0].text, isEmpty);
    expect(manager.value.fragments[1], same(comment));
  });
}
