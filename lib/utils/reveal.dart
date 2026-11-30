import 'dart:io';

/// Opens the platform file manager with [filePath] selected.
Future<void> revealInFileManager(String filePath) async {
  final ProcessResult result;
  if (Platform.isMacOS) {
    result = await Process.run('open', ['-R', filePath]);
  } else if (Platform.isWindows) {
    result = await Process.run('explorer', ['/select,', filePath]);
  } else {
    result = await Process.run('xdg-open', [File(filePath).parent.path]);
  }
  // explorer.exe reports 1 even on success.
  if (result.exitCode != 0 && !Platform.isWindows) {
    throw ProcessException(
      'open',
      [filePath],
      '${result.stderr}',
      result.exitCode,
    );
  }
}
