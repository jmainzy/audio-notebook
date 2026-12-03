import 'package:audionotebook/model/voice_segment.dart';
import 'package:audionotebook/ui/audio_page/segment_list.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('rerun button targets its segment and respects availability', (
    tester,
  ) async {
    final playback = ValueNotifier(Duration.zero);
    final reruns = <int>[];
    var selections = 0;
    final fragments = [
      Segment(index: 0, start: 0, end: 1, text: 'First'),
      Segment(index: 1, start: -1, end: -1, text: 'Untimed'),
      Segment(index: 2, start: 2, end: 3, text: 'Last'),
    ];

    Widget list({required bool available}) => MaterialApp(
      home: Scaffold(
        body: FragmentList(
          fragments: fragments,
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
          onAddComment: (_) {},
          onRerunAsr: available ? reruns.add : null,
          isRecordingComment: false,
        ),
      ),
    );

    await tester.pumpWidget(list(available: true));
    await tester.pumpAndSettle();
    final buttons = find.byTooltip('Rerun ASR');
    final buttonWidgets = find.byWidgetPredicate(
      (widget) => widget is IconButton && widget.tooltip == 'Rerun ASR',
    );
    expect(buttons, findsNWidgets(3));
    final timestamp = tester.getRect(find.text('00:00 - 00:01'));
    final refresh = tester.getRect(buttons.first);
    final export = tester.getRect(find.byTooltip('Export clip').first);
    expect(refresh.left, greaterThanOrEqualTo(timestamp.right));
    expect(refresh.right, lessThanOrEqualTo(export.left));
    expect(
      tester.widgetList<IconButton>(buttonWidgets).elementAt(1).onPressed,
      isNull,
    );

    await tester.tap(buttons.last, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(reruns, [2]);
    expect(selections, 0);

    await tester.pumpWidget(list(available: false));
    await tester.pumpAndSettle();
    for (final button in tester.widgetList<IconButton>(buttonWidgets)) {
      expect(button.onPressed, isNull);
    }

    await tester.pumpWidget(const SizedBox.shrink());
    playback.dispose();
  });
}
