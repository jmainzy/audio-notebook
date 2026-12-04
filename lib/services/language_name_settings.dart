import 'dart:convert';
import 'dart:io';

import 'package:audionotebook/model/voice_segment.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

final languageNameSettings = LanguageNameSettings();

class LanguageNameSettings {
  LanguageNameSettings({this.directory});

  static final defaultName = SegmentLanguage.mvskoke.label;
  final Directory? directory;
  final ValueNotifier<String> _languageName = ValueNotifier(defaultName);
  Future<void>? _loading;
  bool _loaded = false;

  ValueListenable<String> get languageName => _languageName;

  Future<File> get _file async {
    final base = directory ?? await getApplicationSupportDirectory();
    await base.create(recursive: true);
    return File(path.join(base.path, 'language_settings.json'));
  }

  Future<void> load() {
    if (_loaded) return Future.value();
    return _loading ??= _read().then(
      (name) {
        _languageName.value = name;
        _loaded = true;
      },
      onError: (Object error, StackTrace stack) {
        _loading = null;
        Error.throwWithStackTrace(error, stack);
      },
    );
  }

  Future<String> _read() async {
    final file = await _file;
    if (!await file.exists()) return defaultName;
    final data = jsonDecode(await file.readAsString());
    if (data is! Map ||
        data['languageName'] is! String ||
        (data['languageName'] as String).trim().isEmpty) {
      throw const FormatException('Invalid language name settings.');
    }
    return (data['languageName'] as String).trim();
  }

  Future<void> save(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw ArgumentError('Enter a language name.');
    await load();
    final file = await _file;
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode({'languageName': trimmed}));
    await temp.rename(file.path);
    _languageName.value = trimmed;
  }
}
