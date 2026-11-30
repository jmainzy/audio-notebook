import 'dart:io';

import 'package:audionotebook/services/library_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('stores unique paths in a tsv and survives odd characters', () async {
    final dir = await Directory.systemTemp.createTemp('library_test_');
    try {
      final library = LibraryService(directory: dir);
      expect(await library.load(), isNull);
      await library.add('/a/one.wav');
      await library.add('/a/tab\tname\\x.wav');
      await library.add('/a/one.wav');
      expect(await library.load(), ['/a/one.wav', '/a/tab\tname\\x.wav']);
      final lines = await File('${dir.path}/library.tsv').readAsLines();
      expect(lines.first, 'path\tadded_at');
      expect(lines, hasLength(3));
      await library.remove('/a/one.wav');
      expect(await library.load(), ['/a/tab\tname\\x.wav']);
    } finally {
      await dir.delete(recursive: true);
    }
  });
}
