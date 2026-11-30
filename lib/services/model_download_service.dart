import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

class ModelFile {
  const ModelFile(this.name, this.url, {this.sha256});

  final String name;
  final String url;

  /// Hex digest the download must match, when known.
  final String? sha256;
}

class DownloadableModel {
  const DownloadableModel(this.directory, this.files);

  /// Folder inside the application support directory.
  final String directory;
  final List<ModelFile> files;

  Future<String> get location async =>
      path.join((await getApplicationSupportDirectory()).path, directory);

  Future<bool> isInstalled() async {
    final base = await location;
    for (final file in files) {
      if (!await File(path.join(base, file.name)).exists()) return false;
    }
    return true;
  }

  /// Downloads every file, reporting overall progress from 0 to 1 when the
  /// server provides sizes. Partial downloads never replace an installed file.
  Future<void> download({void Function(double? progress)? onProgress}) async {
    final base = await location;
    await Directory(base).create(recursive: true);
    final client = http.Client();
    try {
      for (var i = 0; i < files.length; i++) {
        final file = files[i];
        final target = File(path.join(base, file.name));
        final partial = File('${target.path}.part');
        try {
          final response = await client.send(
            http.Request('GET', Uri.parse(file.url)),
          );
          if (response.statusCode != 200) {
            throw HttpException(
              'Download of ${file.name} failed (${response.statusCode}).',
            );
          }
          final total = response.contentLength;
          var received = 0;
          final sink = partial.openWrite();
          try {
            await for (final chunk in response.stream) {
              sink.add(chunk);
              received += chunk.length;
              onProgress?.call(
                total == null || total == 0
                    ? null
                    : (i + received / total) / files.length,
              );
            }
          } finally {
            await sink.close();
          }
          final expected = file.sha256;
          if (expected != null &&
              (await sha256.bind(partial.openRead()).first).toString() !=
                  expected) {
            throw HttpException('${file.name} failed its checksum.');
          }
          await partial.rename(target.path);
        } catch (_) {
          if (await partial.exists()) await partial.delete();
          rethrow;
        }
      }
    } finally {
      client.close();
    }
  }
}

const _whisperBase =
    'https://huggingface.co/onnx-community/whisper-tiny/resolve/main/';

/// Whisper tiny, used for language identification and English transcription.
const languageIdModel = DownloadableModel('whisper-lid', [
  ModelFile('encoder.onnx', '${_whisperBase}onnx/encoder_model_int8.onnx'),
  ModelFile('decoder.onnx', '${_whisperBase}onnx/decoder_model_int8.onnx'),
  ModelFile('vocab.json', '${_whisperBase}vocab.json'),
]);
