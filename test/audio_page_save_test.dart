import 'dart:io';

import 'package:audionotebook/model/audio_item.dart';
import 'package:audionotebook/model/voice_segment.dart';
import 'package:audionotebook/ui/audio_page/audio_page.dart';
import 'package:audionotebook/ui/audio_page/audio_page_manager.dart';
import 'package:audionotebook/utils/transcript_export.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _TestManager extends AudioPageManager {
  @override
  Future<void> loadAudio(String filepath) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const picker = MethodChannel('plugins.flutter.io/file_selector');
  late Directory directory;
  late _TestManager manager;
  String? pickedPath;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('transcript_save_');
    pickedPath = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(picker, (call) async {
          expect(call.method, 'getSavePath');
          return pickedPath;
        });
    manager = _TestManager();
    manager.value = manager.value.copyWith(
      audioPath: '/recording.wav',
      audioDuration: const Duration(seconds: 10),
      fragments: [
        Segment(index: 0, start: 1, end: 2),
        Segment(index: 1, start: -1, end: -1, text: 'Untimed'),
      ],
    );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(picker, null);
    manager.dispose();
    await directory.delete(recursive: true);
  });

  Future<void> openPage(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: AudioDetailPage(
          pageManager: manager,
          entry: AudioItem(
            file: File('/recording.wav'),
            createdAt: DateTime(2026),
            duration: const Duration(seconds: 10),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openSaveMenu(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Save transcription'));
    await tester.pumpAndSettle();
  }

  bool saveEnabled(WidgetTester tester) => tester
      .widget<PopupMenuItem>(
        find.ancestor(
          of: find.text('Save'),
          matching: find.byWidgetPredicate((widget) => widget is PopupMenuItem),
        ),
      )
      .enabled;

  test('TSV retains empty, untimed, and escaped text fields', () {
    final result = saveTranscriptTsv([
      Segment(index: 0, start: 1.25, end: 2.5),
      Segment(
        index: 1,
        start: -1,
        end: -1,
        text: ' a\t"b"\n ',
        notes: 'note\nline',
      ),
      Segment(index: 2, start: -1, end: -1, isComment: true),
    ]);
    expect(
      result,
      'start\tend\tlanguage\ttext\tnotes\n'
      '1.250\t2.500\tunlabeled\t\t\n'
      '-1.000\t-1.000\tunlabeled\t" a\t""b""\n "\t"note\nline"\n',
    );
  });

  testWidgets('Save As enables Save and cancellation preserves the path', (
    tester,
  ) async {
    await openPage(tester);
    await openSaveMenu(tester);
    expect(saveEnabled(tester), isFalse);
    await tester.tap(find.text('Save As...'));
    await tester.pumpAndSettle();
    await openSaveMenu(tester);
    expect(saveEnabled(tester), isFalse);

    pickedPath = '${directory.path}/recording.tsv';
    await tester.tap(find.text('Save As...'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      for (var i = 0; i < 100; i++) {
        await tester.pump();
        if (find.text('Saved to $pickedPath').evaluate().isNotEmpty) return;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    await tester.pumpAndSettle();
    final initialContents = await tester.runAsync(
      () => File(pickedPath!).readAsString(),
    );
    expect(initialContents, saveTranscriptTsv(manager.value.fragments));

    manager.value = manager.value.copyWith(
      fragments: [Segment(index: 0, start: 3, end: 4, text: 'Changed')],
    );
    pickedPath = null;
    await openSaveMenu(tester);
    expect(saveEnabled(tester), isTrue);
    await tester.tap(find.text('Save As...'));
    await tester.pumpAndSettle();
    await openSaveMenu(tester);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final file = File('${directory.path}/recording.tsv');
    await tester.runAsync(() async {
      for (var i = 0; i < 100; i++) {
        if ((await file.readAsString()).contains('Changed')) return;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    final updatedContents = await tester.runAsync(() => file.readAsString());
    expect(updatedContents, contains('3.000\t4.000\tunlabeled\tChanged\t'));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('failed Save As reports the error and does not enable Save', (
    tester,
  ) async {
    pickedPath = '${directory.path}/missing/recording.tsv';
    await openPage(tester);
    await openSaveMenu(tester);
    await tester.tap(find.text('Save As...'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      for (var i = 0; i < 100; i++) {
        await tester.pump();
        if (find.textContaining('Save failed:').evaluate().isNotEmpty) return;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    expect(find.textContaining('Save failed:'), findsOneWidget);
    await openSaveMenu(tester);
    expect(saveEnabled(tester), isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  test('TSV round-trips and remembered file is loaded on reopen', () async {
    const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, (call) async => directory.path);
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathChannel, null),
    );
    final original = [
      Segment(index: 0, start: 1.25, end: 2.5),
      Segment(
        index: 1,
        start: 3,
        end: 4,
        text: 'a\t"b"\nc',
        notes: 'n',
        language: SegmentLanguage.mvskoke,
      ),
    ];
    final tsv = '${directory.path}/t.tsv';
    await File(tsv).writeAsString(saveTranscriptTsv(original));

    await manager.setTranscriptionPath('/recording.wav', tsv);
    final reopened = _TestManager();
    addTearDown(reopened.dispose);
    reopened.value = reopened.value.copyWith(audioPath: '/recording.wav');
    await reopened.restoreTranscription('/recording.wav');

    expect(reopened.value.transcriptionPath, tsv);
    final loaded = reopened.value.fragments;
    expect(loaded, hasLength(2));
    expect(loaded[0].start, 1.25);
    expect(loaded[0].text, isEmpty);
    expect(loaded[1].text, 'a\t"b"\nc');
    expect(loaded[1].notes, 'n');
    expect(loaded[1].language, SegmentLanguage.mvskoke);
  });
}
