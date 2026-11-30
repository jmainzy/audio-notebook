import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

const asrRequiredFiles = ['model.onnx', 'vocab.json', 'tokenizer_config.json'];

/// Installs a user-chosen ASR model folder into the app's own storage.
///
/// The sandboxed app can only read a picked folder during the current
/// session, so the files are copied to where transcription looks for them.
class ModelImportService {
  Future<String> get asrDirectory async =>
      path.join((await getApplicationSupportDirectory()).path, 'mms-asr');

  Future<bool> isInstalled() async {
    final directory = await asrDirectory;
    for (final name in asrRequiredFiles) {
      if (!await File(path.join(directory, name)).exists()) return false;
    }
    return true;
  }

  /// Returns the names of required files missing from [source].
  Future<List<String>> missingFiles(String source) async => [
    for (final name in asrRequiredFiles)
      if (!await File(path.join(source, name)).exists()) name,
  ];

  Future<void> importAsrModel(String source) async {
    final missing = await missingFiles(source);
    if (missing.isNotEmpty) {
      throw StateError('Missing ${missing.join(', ')} in $source.');
    }
    final target = await asrDirectory;
    final staging = Directory('$target.importing');
    if (await staging.exists()) await staging.delete(recursive: true);
    await staging.create(recursive: true);
    try {
      await for (final entity in Directory(source).list()) {
        if (entity is! File) continue;
        await entity.copy(path.join(staging.path, path.basename(entity.path)));
      }
      final old = Directory(target);
      if (await old.exists()) await old.delete(recursive: true);
      await staging.rename(target);
    } catch (_) {
      if (await staging.exists()) await staging.delete(recursive: true);
      rethrow;
    }
  }
}
