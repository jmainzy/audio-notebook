import 'package:audionotebook/model/voice_segment.dart';
import 'package:audionotebook/ui/audio_page/segment_card.dart';
import 'package:audionotebook/ui/audio_page/segment_list.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('record button inserts after its card and disables while busy', (
    tester,
  ) async {
    final playback = ValueNotifier(Duration.zero);
    final insertedAt = <int>[];
    var selections = 0;
    final segments = [
      Segment(index: 0, start: 0, end: 1, text: 'First'),
      Segment(index: 1, start: 1, end: 2, text: 'Last'),
    ];

    Widget list({required bool recording}) => MaterialApp(
      home: Scaffold(
        body: FragmentList(
          fragments: segments,
          playbackNotifier: playback,
          onSelect: (_) => selections++,
          onJumpTo: (_) {},
          onDoubleTap: (_) {},
          onCapture: (_) {},
          onClear: (_) {},
          onDelete: (_) {},
          onExport: (_, _, _) {},
          onTextChanged: (_, _) {},
          onNotesChanged: (_, _) {},
          onLanguageChanged: (_, _) {},
          onAddComment: insertedAt.add,
          onRerunAsr: null,
          isRecordingComment: recording,
        ),
      ),
    );

    await tester.pumpWidget(list(recording: false));
    await tester.pumpAndSettle();
    final cards = find.byType(SegmentCard);
    final buttons = find.byTooltip('Insert voice recording');
    expect(cards, findsNWidgets(2));
    expect(buttons, findsNWidgets(2));
    for (var i = 0; i < 2; i++) {
      final card = tester.getRect(cards.at(i));
      final button = tester.getRect(buttons.at(i));
      expect(button.center.dx, greaterThan(card.center.dx));
      expect(button.center.dy, greaterThan(card.center.dy));
      await tester.tap(buttons.at(i), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
    }
    expect(insertedAt, [1, 2]);
    expect(selections, 0);

    await tester.pumpWidget(list(recording: true));
    await tester.pumpAndSettle();
    final recordButtons = find.byWidgetPredicate(
      (widget) =>
          widget is IconButton && widget.tooltip == 'Insert voice recording',
    );
    for (final button in tester.widgetList<IconButton>(recordButtons)) {
      expect(button.onPressed, isNull);
    }
    await tester.tap(buttons.first, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(insertedAt, [1, 2]);

    await tester.pumpWidget(const SizedBox.shrink());
    playback.dispose();
  });

  testWidgets('record button leaves notes editable', (tester) async {
    final notes = <String>[];
    var recordings = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SegmentCard(
            segment: Segment(index: 0, start: 0, end: 1, notes: 'Note'),
            isPlaying: false,
            isSelected: false,
            onTap: () {},
            onDoubleTap: () {},
            onTextChanged: (_) {},
            onNotesChanged: notes.add,
            onLanguageChanged: (_) {},
            onDelete: () {},
            onExport: () {},
            onAddComment: () => recordings++,
            onRerunAsr: null,
          ),
        ),
      ),
    );
    await tester.tap(find.text('Note'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Updated note');
    await tester.tap(find.byTooltip('Insert voice recording'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(notes, ['Updated note']);
    expect(recordings, 1);
  });
}
