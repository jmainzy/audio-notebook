import 'package:audionotebook/ui/progress_dialog.dart';

import 'dart:core';

import 'package:audionotebook/model/audio_item.dart';
import 'package:audionotebook/ui/audio_page/audio_page_manager.dart';
import 'package:audionotebook/ui/audio_page/audio_page_state.dart';
import 'package:audionotebook/ui/audio_page/segment_list.dart';
import 'package:audionotebook/ui/audio_page/waveform/waveform_view.dart';
import 'package:audionotebook/utils/dimens.dart';
import 'package:audionotebook/utils/utils.dart';

import 'dart:io';

import 'package:audionotebook/utils/transcript_export.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:logger/web.dart';
import 'package:path/path.dart' as path;

Logger logger = Logger();

enum _SegmentAction { deleteAll, clearTranscriptions }

enum _SaveAction { save, saveAs }

class AudioDetailPage extends StatefulWidget {
  const AudioDetailPage({
    super.key,
    required this.pageManager,
    required this.entry,
  });
  final AudioPageManager pageManager;
  final AudioItem entry;

  @override
  State<AudioDetailPage> createState() => _AudioDetailPageState();
}

class _AudioDetailPageState extends State<AudioDetailPage> {
  Object? _error;
  int? sampleRate;
  final ScrollController _waveScroll = ScrollController();
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    widget.pageManager.loadAudio(widget.entry.file.path);
  }

  @override
  void didUpdateWidget(covariant AudioDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageManager.value.audioPath !=
        widget.pageManager.value.audioPath) {
      widget.pageManager.loadAudio(widget.entry.file.path);
    }
  }

  Future<void> _confirmSegmentAction(_SegmentAction action) async {
    final audioPath = widget.pageManager.value.audioPath;
    if (audioPath == null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final deleteAll = action == _SegmentAction.deleteAll;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          deleteAll ? 'Delete all segments?' : 'Clear all transcriptions?',
        ),
        content: Text(
          deleteAll
              ? 'This removes all segments, transcriptions, notes, and comments. '
                    'This cannot be undone.'
              : 'This removes the transcription text from every segment. '
                    'Segment timing, labels, notes, and comments will be kept. '
                    'This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(deleteAll ? 'Delete all' : 'Clear all'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      if (deleteAll) {
        await widget.pageManager.deleteAllSegments(audioPath);
      } else {
        await widget.pageManager.clearAllTranscriptions(audioPath);
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update segments: $error')),
      );
    }
  }

  static const _savePanel = MethodChannel('audionotebook/save_panel');

  Future<void> _save(_SaveAction action) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final manager = widget.pageManager;
    final audioPath = manager.value.audioPath;
    if (audioPath == null) return;
    setState(() => _isSaving = true);
    try {
      var target = manager.value.transcriptionPath;
      if (action == _SaveAction.saveAs) {
        final location = await getSaveLocation(
          acceptedTypeGroups: [
            const XTypeGroup(label: 'TSV', extensions: ['tsv']),
          ],
          suggestedName: '${path.basenameWithoutExtension(audioPath)}.tsv',
          canCreateDirectories: true,
        );
        if (location == null) return;
        target = location.path;
        if (path.extension(target).toLowerCase() != '.tsv') {
          throw const FormatException('Choose a filename ending in .tsv.');
        }
      }
      if (target == null) {
        throw StateError('Choose a transcription file with Save As first.');
      }
      if (!mounted ||
          widget.pageManager != manager ||
          manager.value.audioPath != audioPath) {
        return;
      }
      final contents = saveTranscriptTsv(manager.value.fragments);
      await File(target).writeAsString(contents);
      if (!mounted ||
          widget.pageManager != manager ||
          manager.value.audioPath != audioPath) {
        return;
      }
      await manager.setTranscriptionPath(audioPath, target);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Saved to $target')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Save failed: $error')));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _rerunSegmentAsr(int index) async {
    FocusManager.instance.primaryFocus?.unfocus();
    try {
      await runWithProgress(
        context,
        title: 'Transcribing segment',
        task: (control) =>
            widget.pageManager.transcribeSegment(index, control: control),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Transcription failed: $error')));
    }
  }

  Future<void> _export() async {
    final state = widget.pageManager.value;
    final audioPath = state.audioPath ?? '';
    final base = audioPath
        .split('/')
        .last
        .replaceFirst(RegExp(r'\.[^.]*$'), '');
    final messenger = ScaffoldMessenger.of(context);
    try {
      final picked = await _savePanel.invokeMapMethod<String, String>('save', {
        'baseName': base,
        'formats': [
          for (final f in ExportFormat.values)
            {'label': '${f.label} (.${f.extension})', 'ext': f.extension},
        ],
      });
      if (picked == null) return;
      final path = picked['path']!;
      final format = ExportFormat.values.firstWhere(
        (f) => f.extension == picked['ext'],
      );
      await File(path).writeAsString(
        exportTranscript(format, state.fragments, audioPath: audioPath),
      );
      messenger.showSnackBar(SnackBar(content: Text('Exported to $path')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Export failed: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    // Keep keyboard focus on this page when an editor is unfocused.
    return FocusScope(
      skipTraversal: true,
      onKeyEvent: (_, event) {
        final keyboard = HardwareKeyboard.instance;
        final isSpace = const SingleActivator(LogicalKeyboardKey.space)
            .accepts(event, keyboard);
        final isDelete =
            const SingleActivator(LogicalKeyboardKey.delete)
                .accepts(event, keyboard) ||
            const SingleActivator(LogicalKeyboardKey.backspace)
                .accepts(event, keyboard);
        if (!isSpace && !isDelete) {
          return KeyEventResult.ignored;
        }
        final focused = FocusManager.instance.primaryFocus?.context;
        final typing =
            focused?.findAncestorWidgetOfExactType<EditableText>() != null ||
            focused?.widget is EditableText;
        if (typing) {
          // Space goes to the platform; deletion also needs Flutter's text shortcuts.
          return isSpace
              ? KeyEventResult.skipRemainingHandlers
              : KeyEventResult.ignored;
        }
        if (isDelete) {
          final state = widget.pageManager.value;
          final index = state.selectedFragmentIndex;
          if (index == null ||
              index < 0 ||
              index >= state.fragments.length ||
              state.isReadOnly) {
            return KeyEventResult.ignored;
          }
          if (event is! KeyRepeatEvent) {
            widget.pageManager.deleteFragment(index);
          }
          return KeyEventResult.handled;
        }
        if (!widget.pageManager.value.isRecordingComment &&
            event is! KeyRepeatEvent) {
          widget.pageManager.togglePlayback();
        }
        return KeyEventResult.handled;
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            leading: IconButton(
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.arrow_back),
            ),
            title: Text(
              entry.title,
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            actions: [
              ValueListenableBuilder<AudioPageState>(
                valueListenable: widget.pageManager,
                builder: (context, state, _) => PopupMenuButton<_SaveAction>(
                  tooltip: 'Save transcription',
                  icon: const Icon(Icons.save),
                  enabled: state.audioPath != null && !_isSaving,
                  onSelected: _save,
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: _SaveAction.save,
                      enabled: state.transcriptionPath != null,
                      child: const Text('Save'),
                    ),
                    const PopupMenuItem(
                      value: _SaveAction.saveAs,
                      child: Text('Save As...'),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Export transcriptions (.tsv, .srt, .eaf)',
                icon: const Icon(Icons.ios_share),
                onPressed: _export,
              ),
              const SizedBox(width: 8),
            ],
          ),
          body: Padding(
            padding: EdgeInsets.fromLTRB(
              Dimens.marginLarge,
              Dimens.marginShort,
              Dimens.marginLarge,
              Dimens.marginLarge * 2,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      entry.filename,
                      style: const TextStyle(
                        fontFamily: 'Arial',
                        color: Color(0xff887b70),
                      ),
                    ),
                    Text(
                      '  •  ',
                      style: const TextStyle(
                        fontFamily: 'Arial',
                        color: Color(0xff887b70),
                      ),
                    ),
                    Text(
                      '${formatDate(context, entry.createdAt)}  ·  ${formatTime(context, entry.createdAt)}',
                      style: const TextStyle(
                        fontFamily: 'Arial',
                        color: Color(0xff887b70),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: Dimens.marginLarge),
                Expanded(
                  child: ValueListenableBuilder<AudioPageState>(
                    valueListenable: widget.pageManager,
                    builder: (context, state, _) {
                      // final position = snapshot.data ?? Duration.zero;
                      return Column(
                        children: [
                          Row(
                            children: [
                              Align(
                                alignment: Alignment.centerLeft,
                                child: FilledButton.icon(
                                  onPressed:
                                      state.isSegmenting || state.isTranscribing
                                      ? null
                                      : () async {
                                          try {
                                            await runWithProgress(
                                              context,
                                              title: 'Detecting segments',
                                              task: (control) => widget
                                                  .pageManager
                                                  .detectSegments(
                                                    control: control,
                                                  ),
                                            );
                                          } catch (error) {
                                            if (!context.mounted) return;
                                            ScaffoldMessenger.of(
                                              context,
                                            ).showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  'Speech detection failed: $error',
                                                ),
                                              ),
                                            );
                                          }
                                        },
                                  label: const Text('Detect Segments'),
                                ),
                              ),
                              SizedBox(width: Dimens.marginShort),
                              FilledButton.icon(
                                onPressed:
                                    state.isTranscribing || state.isSegmenting
                                    ? null
                                    : () async {
                                        try {
                                          await runWithProgress(
                                            context,
                                            title: 'Transcribing',
                                            task: (control) => widget
                                                .pageManager
                                                .transcribe(control: control),
                                          );
                                        } catch (error) {
                                          if (!context.mounted) return;
                                          ScaffoldMessenger.of(
                                            context,
                                          ).showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                'Transcription failed: $error',
                                              ),
                                            ),
                                          );
                                        }
                                      },
                                label: Text(
                                  state.isTranscribing
                                      ? 'Transcribing...'
                                      : 'Transcribe',
                                ),
                              ),
                              const Spacer(),
                              PopupMenuButton<_SegmentAction>(
                                tooltip: 'Segment actions',
                                enabled:
                                    state.audioPath != null &&
                                    state.fragments.isNotEmpty &&
                                    !state.isReadOnly &&
                                    !state.isSegmenting &&
                                    !state.isTranscribing &&
                                    !state.isRecordingComment,
                                icon: const Icon(Icons.more_vert),
                                onSelected: _confirmSegmentAction,
                                itemBuilder: (context) => const [
                                  PopupMenuItem(
                                    value: _SegmentAction.deleteAll,
                                    child: Text('Delete all segments'),
                                  ),
                                  PopupMenuItem(
                                    value: _SegmentAction.clearTranscriptions,
                                    child: Text('Clear all transcriptions'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            height: 160,
                            child: Container(
                              width: double.infinity,
                              padding: EdgeInsets.symmetric(
                                vertical: Dimens.marginShort,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xffd97757)
                                    .withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(
                                  Dimens.circleRadius,
                                ),
                              ),
                              child: WaveformView(
                                controller: widget.pageManager,
                                state: state,
                                scrollController: _waveScroll,
                                playbackNotifier:
                                    widget.pageManager.playbackPosition,
                              ),
                            ),
                          ),
                          SizedBox(height: Dimens.marginShort),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                formatDuration(
                                  widget.pageManager.playbackPosition.value,
                                ),
                                style: const TextStyle(
                                  fontFamily: 'Arial',
                                  fontSize: 12,
                                  color: Color(0xff887b70),
                                ),
                              ),
                              const Spacer(),
                              Text(
                                formatDuration(entry.duration),
                                style: const TextStyle(
                                  fontFamily: 'Arial',
                                  fontSize: 12,
                                  color: Color(0xff887b70),
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: Dimens.marginShort),
                          // Expanded(child: _segmentList()),
                          Expanded(
                            child: FragmentList(
                              fragments: state.fragments,
                              playbackNotifier:
                                  widget.pageManager.playbackPosition,
                              selectedIndex: state.selectedFragmentIndex,
                              onSelect: widget.pageManager.selectFragment,
                              onTextChanged:
                                  widget.pageManager.updateFragmentText,
                              onNotesChanged:
                                  widget.pageManager.updateFragmentNotes,
                              onLanguageChanged:
                                  widget.pageManager.updateFragmentLanguage,
                              onAddComment:
                                  widget.pageManager.beginCommentRecording,
                              onRerunAsr:
                                  state.audioPath != null &&
                                      !state.isReadOnly &&
                                      !state.isSegmenting &&
                                      !state.isTranscribing &&
                                      !state.isRecordingComment
                                  ? _rerunSegmentAsr
                                  : null,
                              isRecordingComment: state.isRecordingComment,
                              onCapture: (i) => widget.pageManager
                                  .captureFragmentTiming(context, i),
                              onClear: widget.pageManager.clearFragmentTiming,
                              onDelete: widget.pageManager.deleteFragment,
                              onJumpTo: (idx) {
                                widget.pageManager.exitFocusMode();
                                final frag = state.fragments[idx];
                                if (!state.isPlaying) {
                                  widget.pageManager.playSegment(idx);
                                  return;
                                }
                                widget.pageManager.seekTo(
                                  Duration(
                                    milliseconds: (frag.start * 1000).ceil(),
                                  ),
                                );
                              },
                              onDoubleTap: (idx) {
                                widget.pageManager.enterFocusMode(idx);
                              },
                              onExport: (int id, double start, double end) {
                                widget.pageManager
                                    .exportClip(start, end)
                                    .then(
                                      (String outPath) => {
                                        if (mounted)
                                          {
                                            ScaffoldMessenger.of(
                                              context,
                                            ).showSnackBar(
                                              SnackBar(
                                                content: RichText(
                                                  text: TextSpan(
                                                    // style: defaultStyle,
                                                    children: <TextSpan>[
                                                      TextSpan(
                                                        text:
                                                            'Clip saved to $outPath ',
                                                      ),
                                                      TextSpan(
                                                        text: 'Show',
                                                        style: TextStyle(
                                                          color: Colors.blue,
                                                        ),
                                                        recognizer:
                                                            TapGestureRecognizer()
                                                              ..onTap = () {
                                                                widget
                                                                    .pageManager
                                                                    .openNativeFileManager(
                                                                      outPath,
                                                                    );
                                                              },
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),
                                          },
                                      },
                                    );
                              },
                            ),
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Text('Play Mode: '),
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: DropdownButton<PlaybackMode>(
                                    value: state.playbackMode,
                                    isDense: true,
                                    icon: Container(),
                                    items: PlaybackMode.values
                                        .map(
                                          (mode) => DropdownMenuItem(
                                            value: mode,
                                            child: Text(
                                              switch (mode) {
                                                PlaybackMode.fullRecording =>
                                                  'Full Recording',
                                                PlaybackMode.segments =>
                                                  'Segments',
                                                PlaybackMode.transcribed =>
                                                  'Transcribed',
                                              },
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodyMedium,
                                            ),
                                          ),
                                        )
                                        .toList(),
                                    onChanged: (mode) {
                                      if (mode != null) {
                                        widget.pageManager.setPlaybackMode(
                                          mode,
                                        );
                                      }
                                    },
                                  ),
                                ),
                              ),
                              Container(
                                decoration: BoxDecoration(
                                  color: state.isRecordingComment
                                      ? Colors.red.shade700
                                      : const Color(0xff292521),
                                  borderRadius: BorderRadius.circular(32),
                                ),
                                child: IconButton(
                                  onPressed: state.audioPath == null
                                      ? null
                                      : state.isRecordingComment
                                      ? widget.pageManager.stopCommentRecording
                                      : widget.pageManager.togglePlayback,
                                  tooltip: state.isRecordingComment
                                      ? 'Stop comment recording'
                                      : state.isPlaying
                                      ? 'Pause recording'
                                      : 'Play recording',
                                  icon: Icon(
                                    state.isRecordingComment
                                        ? Icons.stop
                                        : state.isPlaying
                                        ? Icons.pause
                                        : Icons.play_arrow,
                                    color: Colors.white,
                                    size: 30,
                                  ),
                                ),
                              ),
                              const Expanded(child: SizedBox()),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text(
                      'This file could not be loaded.',
                      style: TextStyle(
                        fontFamily: 'Arial',
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // Widget _segmentList() {
  //   if (_voiceSegments.isEmpty) {
  //     return const Center(
  //       child: Text(
  //         'Detected segments will appear here.',
  //         style: TextStyle(fontFamily: 'Arial', color: Color(0xff887b70)),
  //       ),
  //     );
  //   }

  //   if (_noteControllers.length != _voiceSegments.length) {
  //     for (final controller in _noteControllers) {
  //       controller.dispose();
  //     }
  //     _noteControllers = [
  //       for (var index = 0; index < _voiceSegments.length; index++)
  //         TextEditingController(),
  //     ];
  //   }

  //   return ListView.separated(
  //     itemCount: _voiceSegments.length,
  //     padding: EdgeInsets.zero,
  //     separatorBuilder: (_, _) => const SizedBox(height: 10),
  //     itemBuilder: (context, index) {
  //       final segment = _voiceSegments[index];
  //       final start = Duration(
  //         milliseconds: (segment.start * widget.entry.duration.inMilliseconds)
  //             .round(),
  //       );
  //       final end = Duration(
  //         milliseconds: (segment.end * widget.entry.duration.inMilliseconds)
  //             .round(),
  //       );
  //       return _SegmentCard(
  //         index: index,
  //         segment: segment,
  //         samples: _audioData!,
  //         noteController: _noteControllers[index],
  //         start: start,
  //         end: end,
  //         onTap: () => _player.seek(start),
  //       );
  //     },
  //   );
  // }
}
