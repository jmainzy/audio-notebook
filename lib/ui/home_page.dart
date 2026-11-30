import 'dart:io';

import 'package:audionotebook/ui/audio_page/audio_page.dart';
import 'package:audionotebook/model/audio_item.dart';
import 'package:audionotebook/ui/audio_page/audio_page_manager.dart';
import 'package:audionotebook/services/library_service.dart';
import 'package:audionotebook/utils/reveal.dart';
import 'package:audionotebook/utils/utils.dart';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:just_audio/just_audio.dart';

const supportedAudioExtensions = {
  '.mp3',
  '.m4a',
  '.wav',
  '.aac',
  '.flac',
  '.ogg',
  '.opus',
};

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

Future<Directory> audioDirectory() async {
  final home =
      Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
  return Directory('${home ?? Directory.current.path}/example_audio');
}

bool _isSupportedAudio(String filePath) {
  final dot = filePath.lastIndexOf('.');
  final extension = dot == -1 ? '' : filePath.substring(dot).toLowerCase();
  return supportedAudioExtensions.contains(extension);
}

final _library = LibraryService();

/// Loads the library, seeding it from ~/example_audio the first time.
Future<List<AudioItem>> loadAudioEntries() async {
  var paths = await _library.load();
  if (paths == null) {
    final directory = await audioDirectory();
    paths = [
      if (await directory.exists())
        for (final file in directory.listSync().whereType<File>())
          if (_isSupportedAudio(file.path)) file.path,
    ];
    await _library.save(paths);
  }
  final files = [
    for (final p in paths)
      if (File(p).existsSync()) File(p),
  ]..sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));

  final entries = <AudioItem>[];
  for (final file in files) {
    final player = AudioPlayer();
    try {
      final duration = await player.setFilePath(file.path);
      if (duration != null) {
        entries.add(
          AudioItem(
            file: file,
            createdAt: file.statSync().modified,
            duration: duration,
          ),
        );
      }
    } catch (_) {
      // Keep unreadable files out of the list rather than breaking the screen.
    } finally {
      await player.dispose();
    }
  }
  return entries;
}

class _HomePageState extends State<HomePage> {
  late Future<List<AudioItem>> _entries;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  void _refresh() async {
    _entries = loadAudioEntries();
    setState(() {});
  }

  Future<void> _addFile() async {
    final file = await openFile(
      acceptedTypeGroups: [
        XTypeGroup(
          label: 'Audio',
          extensions: [
            for (final e in supportedAudioExtensions) e.substring(1),
          ],
        ),
      ],
      confirmButtonText: 'Add to library',
    );
    if (file == null) return;
    try {
      await _library.add(file.path);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not add file: $error')));
    }
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(24, 28, 24, 12),
              sliver: SliverToBoxAdapter(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'AUDIO NOTEBOOK',
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(
                                  letterSpacing: 2.2,
                                  color: const Color(0xff8e8175),
                                  fontWeight: FontWeight.bold,
                                ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Your recordings',
                            style: Theme.of(context).textTheme.headlineMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xff292521),
                                ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: _addFile,
                      tooltip: 'Add audio file',
                      icon: const Icon(Icons.add),
                    ),
                    // IconButton(
                    //   onPressed: _refresh,
                    //   tooltip: 'Refresh recordings',
                    //   icon: const Icon(Icons.refresh),
                    // ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
              sliver: SliverToBoxAdapter(
                child: FutureBuilder<List<AudioItem>>(
                  future: _entries,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Padding(
                        padding: EdgeInsets.only(top: 48),
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }
                    if (snapshot.hasError) {
                      return const _EmptyState(
                        message: 'Could not read the library.',
                      );
                    }
                    final entries = snapshot.data ?? [];
                    if (entries.isEmpty) {
                      return const _EmptyState(
                        message: 'Tap + to add an audio file.',
                      );
                    }
                    return Column(
                      children: [
                        for (final entry in entries)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _AudioListItem(
                              entry: entry,
                              onRemoved: _refresh,
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 48),
    child: Center(
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: const TextStyle(fontFamily: 'Arial', color: Color(0xff887b70)),
      ),
    ),
  );
}

class _AudioListItem extends StatelessWidget {
  const _AudioListItem({required this.entry, required this.onRemoved});
  final AudioItem entry;
  final VoidCallback onRemoved;

  Future<void> _showMenu(BuildContext context, Offset position) async {
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy,
        position.dx,
        position.dy,
      ),
      items: const [
        PopupMenuItem(value: 'reveal', child: Text('Show in Finder')),
        PopupMenuItem(value: 'remove', child: Text('Remove from library')),
      ],
    );
    if (choice == 'reveal') {
      try {
        await revealInFileManager(entry.file.path);
      } catch (error) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open Finder: $error')),
        );
      }
    } else if (choice == 'remove') {
      await _library.remove(entry.file.path);
      onRemoved();
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onSecondaryTapUp: (details) => _showMenu(context, details.globalPosition),
      child: Material(
        color: Colors.white.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => AudioDetailPage(
                entry: entry,
                pageManager: AudioPageManager(),
              ),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: const Color(0xffd97757).withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(Icons.graphic_eq, color: Color(0xffd97757)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.title,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Color(0xff292521),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        entry.filename,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Arial',
                          fontSize: 12,
                          color: Color(0xff887b70),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '${formatDate(context, entry.createdAt)}  ·  ${formatTime(context, entry.createdAt)}',
                        style: const TextStyle(
                          fontFamily: 'Arial',
                          fontSize: 12,
                          color: Color(0xff887b70),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  formatDuration(entry.duration),
                  style: const TextStyle(
                    fontFamily: 'Arial',
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Color(0xff887b70),
                  ),
                ),
                const Icon(Icons.chevron_right, color: Color(0xffb4a79b)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
