import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

/// The user's list of audio files, stored as `library.tsv` (path, added time).
class LibraryService {
  LibraryService({this.directory});

  /// Where `library.tsv` lives; defaults to the app support directory.
  final Directory? directory;
  static const _header = 'path\tadded_at';

  Future<File> get file async {
    final base = directory ?? await getApplicationSupportDirectory();
    await base.create(recursive: true);
    return File(path.join(base.path, 'library.tsv'));
  }

  /// Returns the saved paths, or null if no library has been written yet.
  Future<List<String>?> load() async {
    final library = await file;
    if (!await library.exists()) return null;
    final paths = <String>[];
    for (final line in (await library.readAsLines()).skip(1)) {
      if (line.trim().isEmpty) continue;
      final value = _unescape(line.split('\t').first);
      if (value.isNotEmpty) paths.add(value);
    }
    return paths;
  }

  Future<void> save(List<String> paths, {Map<String, String>? addedAt}) async {
    final now = DateTime.now().toIso8601String();
    final rows = [
      _header,
      for (final p in paths) '${_escape(p)}\t${addedAt?[p] ?? now}',
    ];
    final library = await file;
    final temp = File('${library.path}.tmp');
    await temp.writeAsString('${rows.join('\n')}\n');
    await temp.rename(library.path);
  }

  /// Adds [filePath] unless it is already in the library.
  Future<void> add(String filePath) async {
    final paths = await load() ?? [];
    if (paths.contains(filePath)) return;
    await save([...paths, filePath], addedAt: await _addedAt());
  }

  Future<void> remove(String filePath) async {
    final paths = await load() ?? [];
    await save(
      paths.where((p) => p != filePath).toList(),
      addedAt: await _addedAt(),
    );
  }

  Future<Map<String, String>> _addedAt() async {
    final library = await file;
    if (!await library.exists()) return {};
    return {
      for (final line in (await library.readAsLines()).skip(1))
        if (line.split('\t').length > 1)
          _unescape(line.split('\t').first): line.split('\t')[1],
    };
  }

  static String _escape(String value) => value
      .replaceAll('\\', '\\\\')
      .replaceAll('\t', '\\t')
      .replaceAll('\n', '\\n')
      .replaceAll('\r', '\\r');

  static String _unescape(String value) => value.replaceAllMapped(
    RegExp(r'\\(.)'),
    (m) => switch (m[1]) {
      't' => '\t',
      'n' => '\n',
      'r' => '\r',
      _ => m[1]!,
    },
  );
}
