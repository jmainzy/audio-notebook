import 'dart:io';

import 'package:audionotebook/model/voice_segment.dart';
import 'package:audionotebook/services/language_name_settings.dart';
import 'package:audionotebook/ui/audio_page/segment_card.dart';
import 'package:audionotebook/ui/settings_dialog.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.flutter.io/path_provider');

  testWidgets('settings update open cards and retain other language labels', (
    tester,
  ) async {
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('language_ui_test_'),
    ))!;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => directory.path);
    addTearDown(() async {
      messenger.setMockMethodCallHandler(channel, null);
      await directory.delete(recursive: true);
    });

    await tester.runAsync(() => languageNameSettings.load());
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              Builder(
                builder: (context) => TextButton(
                  onPressed: () => showSettingsDialog(context),
                  child: const Text('Open settings'),
                ),
              ),
              SegmentCard(
                segment: Segment(
                  index: 0,
                  start: 0,
                  end: 1,
                  language: SegmentLanguage.mvskoke,
                ),
                isPlaying: false,
                isSelected: false,
                onTap: () {},
                onTextChanged: (_) {},
                onNotesChanged: (_) {},
                onLanguageChanged: (_) {},
                onDelete: () {},
                onExport: () {},
                onAddComment: null,
                onRerunAsr: null,
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('mvskoke'), findsOneWidget);

    await tester.tap(find.text('Open settings'));
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    final nameField = find.widgetWithText(TextField, 'Language name');
    await tester.enterText(nameField, ' ');
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.text('Enter a language name.'), findsOneWidget);
    expect(languageNameSettings.languageName.value, 'mvskoke');

    await tester.enterText(nameField, 'Muscogee');
    await tester.tap(find.text('Save'));
    for (
      var i = 0;
      i < 30 && find.text('Language name saved.').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.text('Language name saved.'), findsOneWidget);
    expect(languageNameSettings.languageName.value, 'Muscogee');
    expect(
      find.descendant(
        of: find.byType(SegmentCard),
        matching: find.text('Muscogee'),
      ),
      findsOneWidget,
    );

    await tester.runAsync(
      () => Directory('${directory.path}/language_settings.json.tmp').create(),
    );
    await tester.enterText(nameField, 'Another name');
    await tester.tap(find.text('Save'));
    for (
      var i = 0;
      i < 30 &&
          find
              .textContaining('Could not save language name:')
              .evaluate()
              .isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(
      find.textContaining('Could not save language name:'),
      findsOneWidget,
    );
    expect(languageNameSettings.languageName.value, 'Muscogee');

    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Muscogee'), findsOneWidget);
    await tester.tap(find.byType(DropdownButton<SegmentLanguage>));
    await tester.pumpAndSettle();
    expect(find.text('english'), findsOneWidget);
    expect(find.text('unlabeled'), findsOneWidget);
    expect(SegmentLanguage.mvskoke.name, 'mvskoke');

    final restarted = LanguageNameSettings(directory: directory);
    await tester.runAsync(() => restarted.load());
    expect(restarted.languageName.value, 'Muscogee');

    await tester.runAsync(
      () => Directory('${directory.path}/language_settings.json.tmp').delete(),
    );
    await tester.runAsync(() => languageNameSettings.save('Long name ' * 40));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<SegmentLanguage>));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('english'), findsOneWidget);
  });
}
