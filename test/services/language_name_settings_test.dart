import 'dart:io';

import 'package:audionotebook/services/language_name_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('language_name_test_');
  });

  tearDown(() async {
    await directory.delete(recursive: true);
  });

  test('defaults, saves trimmed names, and loads them after restart', () async {
    final settings = LanguageNameSettings(directory: directory);
    await settings.load();
    expect(settings.languageName.value, 'mvskoke');

    await settings.save('  Mvskoke language  ');
    expect(settings.languageName.value, 'Mvskoke language');

    final restarted = LanguageNameSettings(directory: directory);
    await restarted.load();
    expect(restarted.languageName.value, 'Mvskoke language');
  });

  test('rejects empty names and leaves the saved value unchanged', () async {
    final settings = LanguageNameSettings(directory: directory);
    await settings.save('First');
    await expectLater(settings.save('  '), throwsArgumentError);
    expect(settings.languageName.value, 'First');
    final restarted = LanguageNameSettings(directory: directory);
    await restarted.load();
    expect(restarted.languageName.value, 'First');
  });

  test('surfaces invalid files and can retry loading after repair', () async {
    final file = File('${directory.path}/language_settings.json');
    await file.writeAsString('{"languageName":""}');
    final settings = LanguageNameSettings(directory: directory);
    await expectLater(settings.load(), throwsFormatException);
    await file.writeAsString('{"languageName":"Repaired"}');
    await settings.load();
    expect(settings.languageName.value, 'Repaired');
  });

  test('write failure does not change the live or saved name', () async {
    final settings = LanguageNameSettings(directory: directory);
    await settings.save('First');
    await Directory('${directory.path}/language_settings.json.tmp').create();
    await expectLater(
      settings.save('Second'),
      throwsA(isA<FileSystemException>()),
    );
    expect(settings.languageName.value, 'First');
    final restarted = LanguageNameSettings(directory: directory);
    await restarted.load();
    expect(restarted.languageName.value, 'First');
  });
}
