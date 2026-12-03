import 'dart:io';

import 'package:audionotebook/model/audio_item.dart';
import 'package:audionotebook/model/voice_segment.dart';
import 'package:audionotebook/ui/audio_page/audio_page.dart';
import 'package:audionotebook/ui/audio_page/audio_page_manager.dart';
import 'package:audionotebook/ui/audio_page/segment_card.dart';
import 'package:audionotebook/ui/audio_page/waveform/waveform_painter.dart';
import 'package:audionotebook/ui/audio_page/waveform/waveform_view.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_waveform/just_waveform.dart';
import 'package:material_ui/material_ui.dart';

class _TestManager extends AudioPageManager {
  Duration? seekPosition;

  @override
  Future<void> loadAudio(String filepath) async {}

  @override
  void seekTo(Duration position) => seekPosition = position;

  @override
  void playSegment(int index) {}
}

void main() {
  late _TestManager manager;

  setUp(() {
    manager = _TestManager();
    manager.value = manager.value.copyWith(
      waveform: Waveform(
        version: 1,
        flags: 0,
        sampleRate: 1,
        samplesPerPixel: 1,
        length: 1,
        data: [0, 0],
      ),
      audioDuration: const Duration(seconds: 10),
      zoomLevel: 1,
      fragments: [
        Segment(
          index: 0,
          start: 1,
          end: 3,
          text: 'Spoken',
          notes: 'Translation',
        ),
        Segment(index: 1, start: 5, end: 7, text: 'Second'),
      ],
    );
  });

  tearDown(() => manager.dispose());

  Future<void> showPage(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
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
  }

  testWidgets('Delete removes the selected list segment once', (tester) async {
    await showPage(tester);
    await tester.tapAt(
      tester.getTopLeft(find.byType(SegmentCard).first) + const Offset(5, 5),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(manager.value.selectedFragmentIndex, 0);
    expect(
      tester.widget<SegmentCard>(find.byType(SegmentCard).first).isSelected,
      isTrue,
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(manager.value.fragments, hasLength(2));

    manager.value = manager.value.copyWith(isReadOnly: true);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    expect(manager.value.fragments, hasLength(2));
    manager.value = manager.value.copyWith(isReadOnly: false);
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.delete);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.delete);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.delete);
    expect(manager.value.fragments.single.text, 'Second');
    expect(manager.value.fragments.single.index, 0);
    expect(manager.value.selectedFragmentIndex, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('waveform selection is visible and Backspace removes it', (
    tester,
  ) async {
    await showPage(tester);
    final bounds = tester.getRect(find.byType(WaveformView));
    Future<void> clickTime(double seconds) async {
      await tester.tapAt(
        Offset(
          bounds.left + 40 + bounds.width * seconds / 10,
          bounds.center.dy,
        ),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
    }

    await clickTime(5.5);
    expect(manager.seekPosition!.inMilliseconds, closeTo(5500, 1));
    expect(manager.value.selectedFragmentIndex, 1);
    expect(
      tester.widget<SegmentCard>(find.byType(SegmentCard).last).isSelected,
      isTrue,
    );
    final painter = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.painter)
        .whereType<WaveformPainter>()
        .single;
    expect(painter.selectedFragmentIndex, 1);

    await clickTime(4);
    expect(manager.value.selectedFragmentIndex, isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    expect(manager.value.fragments, hasLength(2));

    await clickTime(5.5);
    await tester.tapAt(
      Offset(bounds.left + 10, bounds.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(manager.value.selectedFragmentIndex, isNull);
    await clickTime(5.5);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    expect(manager.value.fragments.single.text, 'Spoken');
    expect(manager.value.selectedFragmentIndex, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Delete and Backspace edit text instead of deleting a segment', (
    tester,
  ) async {
    await showPage(tester);
    manager.selectFragment(0);
    await tester.pump();

    for (final (label, key, edited) in [
      ('Translation', LogicalKeyboardKey.backspace, 'Translatio'),
      ('Spoken', LogicalKeyboardKey.delete, 'Spoke'),
    ]) {
      await tester.tap(find.text(label), kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: label,
          selection: TextSelection.collapsed(
            offset: key == LogicalKeyboardKey.backspace
                ? label.length
                : label.length - 1,
          ),
        ),
      );
      await tester.pump();
      await tester.sendKeyEvent(key);
      await tester.pump();
      expect(manager.value.fragments, hasLength(2));
      expect(find.text(edited), findsOneWidget);
      await tester.tap(
        find.text('recording.wav'),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
    }
    expect(manager.value.fragments.first.notes, 'Translatio');
    expect(manager.value.fragments.first.text, 'Spoke');
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
