import 'package:audionotebook/services/language_name_settings.dart';
import 'package:audionotebook/services/model_download_service.dart';
import 'package:audionotebook/services/model_import_service.dart';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

Future<void> showSettingsDialog(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const _SettingsDialog());

class _SettingsDialog extends StatefulWidget {
  const _SettingsDialog();

  @override
  State<_SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<_SettingsDialog> {
  final _service = ModelImportService();
  String? _location;
  bool? _installed;
  bool _importing = false;
  String? _message;
  bool? _lidInstalled;
  String? _downloading;
  double? _downloadProgress;
  String? _downloadMessage;
  late final TextEditingController _languageController;
  bool _languageReady = false;
  bool _savingLanguage = false;
  String? _languageMessage;

  @override
  void initState() {
    super.initState();
    _languageController = TextEditingController(
      text: languageNameSettings.languageName.value,
    );
    _loadLanguageName();
    _refresh();
  }

  @override
  void dispose() {
    _languageController.dispose();
    super.dispose();
  }

  Future<void> _loadLanguageName() async {
    try {
      await languageNameSettings.load();
      if (!mounted) return;
      setState(() {
        _languageController.text = languageNameSettings.languageName.value;
        _languageReady = true;
        _languageMessage = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _languageMessage = 'Could not load language name: $error');
    }
  }

  Future<void> _saveLanguageName() async {
    if (_savingLanguage || !_languageReady) return;
    if (_languageController.text.trim().isEmpty) {
      setState(() => _languageMessage = 'Enter a language name.');
      return;
    }
    setState(() {
      _savingLanguage = true;
      _languageMessage = null;
    });
    try {
      await languageNameSettings.save(_languageController.text);
      if (!mounted) return;
      setState(() {
        _languageController.text = languageNameSettings.languageName.value;
        _languageMessage = 'Language name saved.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _languageMessage = 'Could not save language name: $error');
    } finally {
      if (mounted) setState(() => _savingLanguage = false);
    }
  }

  Future<void> _refresh() async {
    final location = await _service.asrDirectory;
    final installed = await _service.isInstalled();
    final lid = await languageIdModel.isInstalled();
    if (!mounted) return;
    setState(() {
      _location = location;
      _installed = installed;
      _lidInstalled = lid;
    });
  }

  Future<void> _choose() async {
    final source = await getDirectoryPath(confirmButtonText: 'Use this folder');
    if (source == null || !mounted) return;
    setState(() {
      _importing = true;
      _message = null;
    });
    try {
      await _service.importAsrModel(source);
      _message = 'Model imported.';
    } catch (e) {
      _message = 'Import failed: $e';
    }
    if (!mounted) return;
    setState(() => _importing = false);
    await _refresh();
  }

  Future<void> _download(String name, DownloadableModel model) async {
    setState(() {
      _downloading = name;
      _downloadProgress = null;
      _downloadMessage = null;
    });
    try {
      await model.download(
        onProgress: (p) {
          if (mounted) setState(() => _downloadProgress = p);
        },
      );
      _downloadMessage = '$name downloaded.';
    } catch (e) {
      _downloadMessage = '$name download failed: $e';
    }
    if (!mounted) return;
    setState(() => _downloading = null);
    await _refresh();
  }

  Widget _downloadSection(
    String title,
    String description,
    DownloadableModel model,
    bool? installed,
  ) {
    final busy = _downloading != null || _importing;
    final active = _downloading == title;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(description),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: Text(
                installed == null
                    ? ''
                    : installed
                    ? 'Status: downloaded'
                    : 'Status: not downloaded',
              ),
            ),
            TextButton(
              onPressed: busy ? null : () => _download(title, model),
              child: Text(installed == true ? 'Download again' : 'Download'),
            ),
          ],
        ),
        if (active) LinearProgressIndicator(value: _downloadProgress),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final TextEditingController controller = TextEditingController();
    controller.text = _location ?? '';

    return PopScope(
      canPop: !_savingLanguage,
      child: AlertDialog(
        title: const Text('Settings'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _languageController,
                        enabled: _languageReady && !_savingLanguage,
                        decoration: const InputDecoration(
                          labelText: 'Language name',
                          helperText: 'Display name for Mvskoke labels',
                        ),
                        onSubmitted: (_) => _saveLanguageName(),
                      ),
                    ),
                    TextButton(
                      onPressed: _languageReady && !_savingLanguage
                          ? _saveLanguageName
                          : null,
                      child: const Text('Save'),
                    ),
                  ],
                ),
                if (_languageMessage != null) Text(_languageMessage!),
                if (!_languageReady && _languageMessage != null)
                  TextButton(
                    onPressed: _loadLanguageName,
                    child: const Text('Retry'),
                  ),
                const Divider(height: 32),
                Text(
                  'ASR model',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Choose the folder containing model.onnx, model.onnx_data',
                ),
                Row(
                  children: [
                    Expanded(child: TextField(controller: controller)),
                    TextButton(
                      onPressed: _importing ? null : _choose,
                      child: const Text('Choose folder…'),
                    ),
                  ],
                ),
                Text(
                  _installed == null
                      ? ''
                      : _installed!
                      ? 'Status: installed'
                      : 'Status: not installed',
                ),
                if (_message != null) ...[
                  const SizedBox(height: 8),
                  Text(_message!),
                ],
                if (_importing) ...[
                  const SizedBox(height: 12),
                  const LinearProgressIndicator(),
                ],
                const Divider(height: 32),
                _downloadSection(
                  'Language detection model',
                  'Whisper tiny (about 40 MB). Detects English and transcribes '
                      'English segments.',
                  languageIdModel,
                  _lidInstalled,
                ),
                if (_downloadMessage != null) ...[
                  const SizedBox(height: 8),
                  Text(_downloadMessage!),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _importing || _savingLanguage
                ? null
                : () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}
