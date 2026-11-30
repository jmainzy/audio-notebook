import 'package:flutter_test/flutter_test.dart';

import 'package:audionotebook/main.dart';
import 'package:audionotebook/model/voice_segment.dart';

void main() {
  test('updates segment timing', () {
    final segment = Segment(index: 0, start: 1, end: 2);

    segment.setTiming(start: 1.5, end: 2.5);

    expect(segment.start, 1.5);
    expect(segment.end, 2.5);
  });

  testWidgets('loads recordings from the example_audio folder', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MyApp());
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Your recordings'), findsOneWidget);
    expect(find.text('Morning Birds, Tulsa'), findsNothing);
    expect(find.text('AUDIO NOTEBOOK'), findsOneWidget);
  });
}
