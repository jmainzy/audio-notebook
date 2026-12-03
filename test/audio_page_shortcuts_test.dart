import 'dart:io';

import 'package:audionotebook/model/audio_item.dart';
import 'package:audionotebook/model/voice_segment.dart';
import 'package:audionotebook/ui/audio_page/audio_page.dart';
import 'package:audionotebook/ui/audio_page/audio_page_manager.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _TestManager extends AudioPageManager {
  int playbackToggles = 0;
  String? savedText;
  String? savedNotes;

  @override
  Future<void> loadAudio(String filepath) async {}

  @override
  Future<void> togglePlayback() async => playbackToggles++;

  @override
  void updateFragmentText(int index, String text) => savedText = text;

  @override
  void updateFragmentNotes(int index, String notes) => savedNotes = notes;
}

void main() {
  testWidgets('space controls playback only when not editing text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final manager = _TestManager();
    addTearDown(manager.dispose);
    manager.value = manager.value.copyWith(
      audioPath: '/recording.wav',
      audioDuration: const Duration(seconds: 10),
      fragments: [
        Segment(index: 0, start: 1, end: 4, text: 'Spoken', notes: 'Existing'),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.macOS),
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

    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    expect(manager.playbackToggles, 1);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(manager.playbackToggles, 1);

    await tester.tap(find.byType(TextField), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
      isTrue,
    );
    expect(await tester.sendKeyDownEvent(LogicalKeyboardKey.space), isFalse);
    expect(await tester.sendKeyRepeatEvent(LogicalKeyboardKey.space), isFalse);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(text: 'Some notes'),
    );
    await tester.pump();
    expect(find.text('Some notes'), findsOneWidget);
    expect(manager.playbackToggles, 1);

    await tester.tap(find.text('Spoken'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(manager.savedNotes, 'Some notes');
    expect(await tester.sendKeyDownEvent(LogicalKeyboardKey.space), isFalse);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(text: 'Spoken words'),
    );
    await tester.pump();
    expect(find.text('Spoken words'), findsOneWidget);
    expect(manager.playbackToggles, 1);

    await tester.tap(find.text('recording.wav'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(manager.savedText, 'Spoken words');
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    expect(manager.playbackToggles, 2);

    manager.value = manager.value.copyWith(isRecordingComment: true);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    expect(manager.playbackToggles, 2);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
