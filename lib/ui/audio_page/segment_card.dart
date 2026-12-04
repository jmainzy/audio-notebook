import 'dart:async';

import 'package:audionotebook/model/voice_segment.dart';
import 'package:audionotebook/services/language_name_settings.dart';
import 'package:audionotebook/ui/audio_page/waveform/waveform_painter.dart';
import 'package:audionotebook/utils/audio_utils.dart';
import 'package:audionotebook/utils/dimens.dart';
import 'package:audionotebook/utils/utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:just_waveform/just_waveform.dart';

class SegmentCard extends StatefulWidget {
  const SegmentCard({
    super.key,
    required this.segment,
    required this.isPlaying,
    required this.isSelected,
    required this.onTap,
    required this.onTextChanged,
    required this.onNotesChanged,
    required this.onLanguageChanged,
    required this.onDelete,
    required this.onExport,
    required this.onAddComment,
    required this.onRerunAsr,
    this.onDoubleTap,
    this.onClear,
  });

  final Segment segment;
  final bool isPlaying;
  final bool isSelected;
  final VoidCallback onTap;
  final ValueChanged<String> onTextChanged;
  final ValueChanged<String> onNotesChanged;
  final ValueChanged<SegmentLanguage> onLanguageChanged;
  final VoidCallback onDelete;
  final VoidCallback onExport;
  final VoidCallback? onAddComment;
  final VoidCallback? onRerunAsr;
  final VoidCallback? onDoubleTap;
  final VoidCallback? onClear;

  @override
  State<SegmentCard> createState() => _SegmentCardState();
}

class _SegmentCardState extends State<SegmentCard> {
  late final TextEditingController _textController;
  late final TextEditingController _notesController;
  late final FocusNode _textFocusNode;
  late final FocusNode _notesFocusNode;
  bool _isEditingText = false;
  bool _isEditingNotes = false;

  @override
  void initState() {
    super.initState();
    _textController = TextEditingController(text: widget.segment.text);
    _notesController = TextEditingController(text: widget.segment.notes);
    _textFocusNode = FocusNode()..addListener(_handleTextFocusChange);
    _notesFocusNode = FocusNode()..addListener(_handleNotesFocusChange);
  }

  @override
  void didUpdateWidget(covariant SegmentCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isEditingText && oldWidget.segment.text != widget.segment.text) {
      _textController.text = widget.segment.text;
    }
    if (!_isEditingNotes && oldWidget.segment.notes != widget.segment.notes) {
      _notesController.text = widget.segment.notes;
    }
  }

  @override
  void dispose() {
    _textFocusNode
      ..removeListener(_handleTextFocusChange)
      ..dispose();
    if (_isEditingNotes && _notesController.text != widget.segment.notes) {
      widget.onNotesChanged(_notesController.text);
    }
    _notesFocusNode
      ..removeListener(_handleNotesFocusChange)
      ..dispose();
    _textController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  void _startEditingText() {
    setState(() => _isEditingText = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _isEditingText) _textFocusNode.requestFocus();
    });
  }

  void _handleTextFocusChange() {
    if (!_textFocusNode.hasFocus) _finishEditingText();
  }

  void _finishEditingText() {
    if (!_isEditingText) return;
    final text = _textController.text;
    setState(() => _isEditingText = false);
    widget.onTextChanged(text);
  }

  void _handleNotesFocusChange() {
    if (!_notesFocusNode.hasFocus) _finishEditingNotes();
  }

  void _startEditingNotes() {
    setState(() => _isEditingNotes = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _isEditingNotes) _notesFocusNode.requestFocus();
    });
  }

  void _finishEditingNotes() {
    if (!_isEditingNotes) return;
    setState(() => _isEditingNotes = false);
    if (_notesController.text != widget.segment.notes) {
      widget.onNotesChanged(_notesController.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        border: Border.all(
          color: widget.isSelected ? Colors.black : Colors.transparent,
          width: 2,
          // strokeAlign: BorderSide.strokeAlignOutside,
        ),
      ),
      child: Material(
        color: Theme.of(context).colorScheme.surfaceBright.withValues(
          alpha: widget.isSelected || widget.isPlaying ? 0.9 : 0.15,
        ),
        child: InkWell(
          onTap: widget.onTap,
          onDoubleTap: widget.onDoubleTap,
          focusColor: Colors.white10,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              Dimens.marginLarge,
              Dimens.marginShort,
              Dimens.marginLarge,
              Dimens.marginLarge,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: widget.segment.isComment
                                ? Row(
                                    children: [
                                      Icon(Icons.play_arrow),
                                      Expanded(
                                        child: MiniWaveform(
                                          audioPath: 'assets/sample.wav',
                                        ),
                                      ),
                                    ],
                                  )
                                : _isEditingText
                                ? TextField(
                                    controller: _textController,
                                    focusNode: _textFocusNode,
                                    minLines: 1,
                                    maxLines: 3,
                                    textCapitalization:
                                        TextCapitalization.sentences,
                                    decoration: const InputDecoration(
                                      hintText: '...',
                                      isDense: true,
                                      border: OutlineInputBorder(),
                                    ),
                                    onTapOutside: (_) =>
                                        _textFocusNode.unfocus(),
                                    onSubmitted: (_) =>
                                        _textFocusNode.unfocus(),
                                  )
                                : InkWell(
                                    onTap: _startEditingText,
                                    child: SizedBox(
                                      width: double.infinity,
                                      child: Text(
                                        widget.segment.text.isEmpty
                                            ? '...'
                                            : widget.segment.text,
                                        maxLines: 1,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodyMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.w500,
                                            ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                          ),
                          widget.segment.isComment
                              ? Text(
                                  'Comment',
                                  style: TextStyle(
                                    color: widget.segment.language.color,
                                    fontWeight: FontWeight.w700,
                                  ),
                                )
                              : Text(
                                  '${formatDuration(Duration(milliseconds: (widget.segment.start * 1000).round()))} - ${formatDuration(Duration(milliseconds: (widget.segment.end * 1000).round()))}',
                                  style: const TextStyle(
                                    fontFamily: 'Arial',
                                    fontSize: 12,
                                    color: Color(0xff887b70),
                                  ),
                                ),
                          if (!widget.segment.isComment)
                            IconButton(
                              tooltip: 'Rerun ASR',
                              onPressed: widget.onRerunAsr,
                              icon: const Icon(Icons.refresh, size: 18),
                            ),
                          if (!widget.segment.isComment)
                            IconButton(
                              tooltip: 'Export clip',
                              onPressed: widget.onExport,
                              icon: const Icon(Icons.download, size: 18),
                            ),
                          if (!widget.segment.isComment)
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 160),
                              child: ValueListenableBuilder<String>(
                                valueListenable:
                                    languageNameSettings.languageName,
                                builder: (context, languageName, _) =>
                                    DropdownButtonHideUnderline(
                                      child: DropdownButton<SegmentLanguage>(
                                        value: widget.segment.language,
                                        isDense: true,
                                        iconSize: 18,
                                        items: SegmentLanguage.values
                                            .where(
                                              (language) =>
                                                  language !=
                                                  SegmentLanguage.comment,
                                            )
                                            .map(
                                              (language) => DropdownMenuItem(
                                                value: language,
                                                child: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Container(
                                                      width: 10,
                                                      height: 10,
                                                      decoration: BoxDecoration(
                                                        color: language.color,
                                                        shape: BoxShape.circle,
                                                      ),
                                                    ),
                                                    const SizedBox(width: 6),
                                                    ConstrainedBox(
                                                      constraints:
                                                          const BoxConstraints(
                                                            maxWidth: 120,
                                                          ),
                                                      child: Text(
                                                        language ==
                                                                SegmentLanguage
                                                                    .mvskoke
                                                            ? languageName
                                                            : language.label,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: const TextStyle(
                                                          fontSize: 12,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            )
                                            .toList(),
                                        onChanged: (language) {
                                          if (language != null) {
                                            widget.onLanguageChanged(language);
                                          }
                                        },
                                      ),
                                    ),
                              ),
                            ),
                          IconButton(
                            tooltip: 'Delete segment',
                            onPressed: widget.onDelete,
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints.tightFor(
                              width: 32,
                              height: 32,
                            ),
                            icon: const Icon(Icons.close, size: 18),
                          ),
                        ],
                      ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: _isEditingNotes
                                ? TextField(
                                    controller: _notesController,
                                    focusNode: _notesFocusNode,
                                    minLines: 1,
                                    maxLines: 2,
                                    textCapitalization:
                                        TextCapitalization.sentences,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium,
                                    decoration: const InputDecoration(
                                      hintText: 'Notes',
                                      isDense: true,
                                      border: OutlineInputBorder(),
                                    ),
                                    onChanged: (_) => _isEditingNotes = true,
                                    onTapOutside: (_) =>
                                        _notesFocusNode.unfocus(),
                                    onSubmitted: (_) =>
                                        _notesFocusNode.unfocus(),
                                  )
                                : _notesController.text.isNotEmpty
                                ? InkWell(
                                    onTap: _startEditingNotes,
                                    child: Text(
                                      _notesController.text,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w300,
                                          ),
                                    ),
                                  )
                                : InkWell(
                                    onTap: _startEditingNotes,
                                    child: Text(
                                      "+                     ",
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w300,
                                          ),
                                    ),
                                  ),
                          ),
                          IconButton(
                            tooltip: 'Insert voice recording',
                            onPressed: widget.onAddComment,
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints.tightFor(
                              width: 32,
                              height: 32,
                            ),
                            icon: const Icon(Icons.mic, size: 20),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class MiniWaveform extends StatefulWidget {
  final String audioPath;
  const MiniWaveform({super.key, required this.audioPath});

  @override
  State<MiniWaveform> createState() => _MiniWaveformState();
}

class _MiniWaveformState extends State<MiniWaveform> {
  final ValueNotifier<Waveform?> _waveformNotifier = ValueNotifier(null);

  @override
  void initState() {
    super.initState();
    _loadWaveform();
  }

  Future<void> _loadWaveform() async {
    (await AudioUtils.generateWaveform(widget.audioPath))?.listen((progress) {
      _waveformNotifier.value = progress.waveform;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _waveformNotifier,
      builder: (BuildContext ctx, child) {
        if (_waveformNotifier.value == null) {
          return const SizedBox(height: 40, child: CircularProgressIndicator());
        }
        return SizedBox(
          height: 40,
          child: LayoutBuilder(
            builder: (ctx, constraints) {
              return CustomPaint(
                size: Size(constraints.maxWidth, constraints.maxHeight),
                painter: WaveformPainter(
                  waveform: _waveformNotifier.value!,
                  fragments: const [],
                  playbackPosSeconds: 0,
                  totalSeconds: 100,
                  zoomLevel: 1.0,
                  accentColor: Theme.of(context).colorScheme.onSecondary,
                  waveColor: Colors.grey,
                  playheadColor: Colors.transparent,
                  pinnedColor: Colors.green,
                  contentWidth: constraints.maxWidth,
                  padding: Dimens.marginShort,
                ),
              );
            },
          ),
        );
      },
    );
  }
}
