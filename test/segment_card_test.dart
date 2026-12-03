import 'package:audionotebook/model/voice_segment.dart';
import 'package:audionotebook/ui/audio_page/segment_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget card(Segment segment, ValueChanged<String> onNotesChanged) {
    return MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            SegmentCard(
              segment: segment,
              isPlaying: false,
              isSelected: false,
              onTap: () {},
              onTextChanged: (_) {},
              onNotesChanged: onNotesChanged,
              onLanguageChanged: (_) {},
              onDelete: () {},
              onExport: () {},
              onAddComment: () {},
              onRerunAsr: null,
            ),
            TextField(),
          ],
        ),
      ),
    );
  }

  Finder notesField() => find.descendant(
    of: find.byType(SegmentCard),
    matching: find.byType(TextField),
  );

  testWidgets('empty notes expand with focus and save on blur', (tester) async {
    final saved = <String>[];
    var segment = Segment(index: 0, start: 0, end: 1);
    await tester.pumpWidget(card(segment, saved.add));

    expect(find.byTooltip('Add notes'), findsOneWidget);
    expect(notesField(), findsNothing);
    await tester.tap(find.byTooltip('Add notes'));
    await tester.pumpAndSettle();
    expect(notesField(), findsOneWidget);
    expect(tester.widget<TextField>(notesField()).focusNode!.hasFocus, isTrue);

    await tester.enterText(notesField(), 'A note');
    await tester.tap(find.byType(TextField).last);
    await tester.pumpAndSettle();
    expect(saved, ['A note']);
    expect(notesField(), findsOneWidget);

    segment = Segment(index: 0, start: 0, end: 1, notes: 'A note');
    await tester.pumpWidget(card(segment, saved.add));
    await tester.tap(notesField());
    await tester.enterText(notesField(), '');
    await tester.pump();
    expect(notesField(), findsOneWidget);
    await tester.tap(find.byType(TextField).last);
    await tester.pumpAndSettle();
    expect(saved, ['A note', '']);
    expect(find.byTooltip('Add notes'), findsOneWidget);

    segment = Segment(index: 0, start: 0, end: 1);
    await tester.pumpWidget(card(segment, saved.add));
    await tester.tap(find.byTooltip('Add notes'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField).last);
    await tester.pumpAndSettle();
    expect(saved, ['A note', '']);
    expect(find.byTooltip('Add notes'), findsOneWidget);

    await tester.tap(find.byTooltip('Add notes'));
    await tester.pumpAndSettle();
    await tester.enterText(notesField(), 'Draft');
    await tester.pumpWidget(const SizedBox.shrink());
    expect(saved, ['A note', '', 'Draft']);
  });

  testWidgets('existing and externally updated notes stay visible', (
    tester,
  ) async {
    final saved = <String>[];
    await tester.pumpWidget(
      card(Segment(index: 0, start: 0, end: 1, notes: 'Existing'), saved.add),
    );
    expect(find.text('Existing'), findsOneWidget);
    expect(find.byTooltip('Add notes'), findsNothing);

    await tester.pumpWidget(
      card(Segment(index: 0, start: 0, end: 1), saved.add),
    );
    expect(find.byTooltip('Add notes'), findsOneWidget);
    await tester.pumpWidget(
      card(Segment(index: 0, start: 0, end: 1, notes: 'Updated'), saved.add),
    );
    expect(find.text('Updated'), findsOneWidget);
    expect(saved, isEmpty);
  });
}
