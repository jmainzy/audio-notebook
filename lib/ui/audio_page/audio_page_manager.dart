import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audionotebook/model/voice_segment.dart';
import 'package:audionotebook/services/audio_service.dart';
import 'package:audionotebook/pipelines/language_id.dart';
import 'package:audionotebook/services/transcription_service.dart';
import 'package:audionotebook/ui/audio_page/audio_page_state.dart';
import 'package:audionotebook/utils/audio_utils.dart';
import 'package:audionotebook/pipelines/vad.dart';
import 'package:audionotebook/utils/pipeline_control.dart';
import 'package:audionotebook/utils/transcript_export.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:file_saver/file_saver.dart';
import 'package:material_ui/material_ui.dart';
import 'package:logger/logger.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as path;
import 'package:record/record.dart';
import 'package:wav/wav_file.dart';

Logger logger = Logger();

class AudioPageManager extends ValueNotifier<AudioPageState> {
  final AudioService _audioService = AudioService();
  final TranscriptionService _transcriptionService;
  final LanguageId _languageService = LanguageId();
  final playbackPosition = ValueNotifier(Duration.zero);
  // final asrController = WhisperController();
  bool _segmentPlaybackActive = false;
  int _segmentPlaybackGeneration = 0;
  int? _commentInsertIndex;
  Future<void> _saveQueue = Future<void>.value();

  AudioPageManager({TranscriptionService? transcriptionService})
    : _transcriptionService = transcriptionService ?? TranscriptionService(),
      super(AudioPageState(zoomLevel: 10.0)) {
    _audioService.positionStream.listen((pos) {
      playbackPosition.value = pos;
    });
    _audioService.stateStream.listen((s) {
      value = value.copyWith(isPlaying: _segmentPlaybackActive || s.playing);
    });
  }

  Future<void> loadAudio(String filepath) async {
    try {
      final duration = await _audioService.load(filepath);
      value = value.copyWith(
        audioPath: filepath,
        audioDuration: duration,
        fragments: const [],
        clearSelection: true,
        clearTranscriptionPath: true,
      );
      await _restoreSegments(filepath);
      await restoreTranscription(filepath);
      _generateWaveform(filepath);
    } catch (error) {
      // if (mounted) setState(() => _error = error);
    }
  }

  Future<void> _generateWaveform(String audioPath) async {
    final progressStream = await AudioUtils.generateWaveform(audioPath);
    progressStream?.listen((event) {
      if (event.waveform != null) {
        value = value.copyWith(waveform: event.waveform);
      }
    });
  }

  Future<void> detectSegments({
    String? decodedAudioPath,
    PipelineControl? control,
  }) async {
    value = value.copyWith(isSegmenting: true);
    File? decoded;
    try {
      final audioPath = value.audioPath;
      if (audioPath == null) return;

      control?.check();
      if (decodedAudioPath == null) {
        control?.report(0, label: 'Preparing audio');
        decoded = await _transcriptionService.prepareAudio(audioPath);
      }
      final bytes = await File(decodedAudioPath ?? decoded!.path).readAsBytes();
      final wav = Wav.read(bytes);
      if (wav.samplesPerSecond != vadSampleRate || wav.channels.length != 1) {
        throw const FormatException('Expected mono 16 kHz audio.');
      }
      final audioData = wav.channels[0];
      control?.report(0.1, label: 'Detecting speech');
      final detected = await detectVoiceSegments(
        audioData,
        wav.samplesPerSecond,
        control: control?.scoped(0.1, 0.5),
      );
      if (value.audioPath != audioPath) {
        throw StateError('The recording changed during speech detection.');
      }
      final durationSeconds = value.audioDuration.inMilliseconds / 1000.0;
      // VAD returns normalized positions; the waveform painter uses seconds.
      final segments = [
        for (var index = 0; index < detected.length; index++)
          Segment(
            index: index,
            start: detected[index].start * durationSeconds,
            end: detected[index].end * durationSeconds,
            text: detected[index].text,
          ),
      ];
      value = value.copyWith(fragments: segments, clearSelection: true);
      await _saveSegments(audioPath, segments, rethrowOnError: true);
      if (segments.isEmpty) return;

      final timings = [
        for (final segment in segments)
          (start: segment.start, end: segment.end),
      ];
      control?.report(0.5, label: 'Identifying languages');
      final languages = await _languageService.identify(audioData, [
        for (final segment in detected)
          (start: segment.start, end: segment.end),
      ], control: control?.scoped(0.5, 1));
      if (value.audioPath != audioPath) {
        throw StateError('The recording changed during language detection.');
      }
      final fragments = List<Segment>.from(value.fragments);
      for (var index = 0; index < segments.length; index++) {
        final segment = segments[index];
        final currentIndex = fragments.indexOf(segment);
        if (currentIndex < 0 ||
            segment.start != timings[index].start ||
            segment.end != timings[index].end) {
          continue;
        }
        fragments[currentIndex] = Segment(
          index: segment.index,
          start: segment.start,
          end: segment.end,
          text: segment.text,
          notes: segment.notes,
          language: languages[index],
          isComment: segment.isComment,
          audioPath: segment.audioPath,
        );
      }
      value = value.copyWith(fragments: fragments);
      await _saveSegments(audioPath, fragments, rethrowOnError: true);
    } finally {
      try {
        if (decoded != null) await decoded.parent.delete(recursive: true);
      } finally {
        value = value.copyWith(isSegmenting: false);
      }
    }
  }

  Future<File> _segmentsCacheFile() async {
    final directory = await getApplicationSupportDirectory();
    await directory.create(recursive: true);
    return File(path.join(directory.path, 'segments.json'));
  }

  Future<void> _restoreSegments(String audioPath) async {
    try {
      final cacheFile = await _segmentsCacheFile();
      if (!await cacheFile.exists()) return;

      final cache = jsonDecode(await cacheFile.readAsString());
      final stored = cache[audioPath];
      if (stored is! List) return;

      final segments = stored
          .whereType<Map>()
          .map(
            (item) => Segment(
              index: item['index'] as int,
              start: (item['start'] as num).toDouble(),
              end: (item['end'] as num).toDouble(),
              text: item['text'] as String? ?? '',
              notes: item['notes'] as String? ?? '',
              language: SegmentLanguage.values.firstWhere(
                (language) => language.name == item['language'],
                orElse: () => SegmentLanguage.unlabeled,
              ),
              isComment: item['isComment'] as bool? ?? false,
              audioPath: item['audioPath'] as String?,
            ),
          )
          .toList();
      value = value.copyWith(fragments: segments);
    } catch (error) {
      logger.w('Could not restore saved segments: $error');
    }
  }

  Future<File> _transcriptionPathsFile() async {
    final directory = await getApplicationSupportDirectory();
    await directory.create(recursive: true);
    return File(path.join(directory.path, 'transcription_paths.json'));
  }

  Future<Map<String, dynamic>> _readTranscriptionPaths() async {
    final file = await _transcriptionPathsFile();
    if (!await file.exists()) return {};
    final decoded = jsonDecode(await file.readAsString());
    return decoded is Map ? Map<String, dynamic>.from(decoded) : {};
  }

  /// Remembers [transcriptionPath] as the transcription file for [audioPath].
  Future<void> setTranscriptionPath(
    String audioPath,
    String transcriptionPath,
  ) async {
    if (value.audioPath == audioPath) {
      value = value.copyWith(transcriptionPath: transcriptionPath);
    }
    try {
      final paths = await _readTranscriptionPaths();
      paths[audioPath] = transcriptionPath;
      await (await _transcriptionPathsFile()).writeAsString(jsonEncode(paths));
    } catch (error) {
      logger.w('Could not remember transcription path: $error');
    }
  }

  /// Loads segments from the remembered transcription file, if any.
  Future<void> restoreTranscription(String audioPath) async {
    try {
      final transcriptionPath =
          (await _readTranscriptionPaths())[audioPath] as String?;
      if (transcriptionPath == null || value.audioPath != audioPath) return;
      value = value.copyWith(transcriptionPath: transcriptionPath);
      final file = File(transcriptionPath);
      if (!await file.exists()) return;
      final parsed = parseTranscriptTsv(await file.readAsString());
      if (value.audioPath != audioPath) return;
      // Recorded comments are not stored in the TSV, so keep them.
      final segments = [
        ...parsed,
        for (final comment in value.fragments.where((s) => s.isComment))
          Segment(
            index: parsed.length,
            start: comment.start,
            end: comment.end,
            text: comment.text,
            notes: comment.notes,
            language: comment.language,
            isComment: true,
            audioPath: comment.audioPath,
          ),
      ];
      value = value.copyWith(fragments: segments, clearSelection: true);
      await _saveSegments(audioPath, segments);
    } catch (error) {
      logger.w('Could not load transcription file: $error');
    }
  }

  Future<void> _saveSegments(
    String audioPath,
    List<Segment> segments, {
    bool rethrowOnError = false,
  }) {
    final save = _saveQueue.then(
      (_) =>
          _writeSegments(audioPath, segments, rethrowOnError: rethrowOnError),
    );
    _saveQueue = save.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return save;
  }

  Future<void> _writeSegments(
    String audioPath,
    List<Segment> segments, {
    required bool rethrowOnError,
  }) async {
    try {
      final cacheFile = await _segmentsCacheFile();
      final cache = <String, dynamic>{};
      if (await cacheFile.exists()) {
        final existing = jsonDecode(await cacheFile.readAsString());
        if (existing is Map) {
          cache.addAll(Map<String, dynamic>.from(existing));
        }
      }
      cache[audioPath] = [
        for (final segment in segments)
          {
            'index': segment.index,
            'start': segment.start,
            'end': segment.end,
            'text': segment.text,
            'notes': segment.notes,
            'language': segment.language.name,
            'isComment': segment.isComment,
            'audioPath': segment.audioPath,
          },
      ];
      await cacheFile.writeAsString(jsonEncode(cache));
    } catch (error) {
      logger.w('Could not save segments: $error');
      if (rethrowOnError) rethrow;
    }
  }

  Future<void> transcribe({PipelineControl? control}) async {
    if (value.isTranscribing || value.isReadOnly) return;
    final audioPath = value.audioPath;
    if (audioPath == null) throw StateError('No audio file is loaded.');
    value = value.copyWith(isTranscribing: true);
    File? decoded;
    try {
      control?.report(0, label: 'Preparing audio');
      decoded = await _transcriptionService.prepareAudio(audioPath);
      control?.check();
      if (value.fragments.isEmpty) {
        await detectSegments(
          decodedAudioPath: decoded.path,
          control: control?.scoped(0.05, 0.3),
        );
        control?.check();
      }
      final pending = value.fragments
          .where(
            (segment) =>
                !segment.isComment &&
                segment.text.trim().isEmpty &&
                segment.start >= 0 &&
                segment.end > segment.start,
          )
          .toList();
      if (pending.isEmpty) {
        throw StateError('No empty timed segments to transcribe.');
      }
      final timings = [
        for (final segment in pending) (start: segment.start, end: segment.end),
      ];
      control?.report(0.3, label: 'Transcribing');
      final results = await _transcriptionService.transcribe(decoded, timings, [
        for (final segment in pending) segment.language,
      ], control?.scoped(0.3, 1));
      if (value.audioPath != audioPath) {
        throw StateError('The recording changed during transcription.');
      }
      final fragments = List<Segment>.from(value.fragments);
      for (var i = 0; i < pending.length; i++) {
        final segment = pending[i];
        final index = fragments.indexOf(segment);
        if (index < 0 ||
            segment.start != timings[i].start ||
            segment.end != timings[i].end ||
            segment.text.trim().isNotEmpty) {
          continue;
        }
        fragments[index] = Segment(
          index: segment.index,
          start: segment.start,
          end: segment.end,
          text: results[i],
          notes: segment.notes,
          language: segment.language,
          isComment: segment.isComment,
          audioPath: segment.audioPath,
        );
      }
      value = value.copyWith(fragments: fragments, hasUnsavedChanges: true);
      await _saveSegments(audioPath, fragments, rethrowOnError: true);
    } finally {
      try {
        if (decoded != null) await decoded.parent.delete(recursive: true);
      } finally {
        value = value.copyWith(isTranscribing: false);
      }
    }
  }

  Future<void> transcribeSegment(int index, {PipelineControl? control}) async {
    if (value.isTranscribing ||
        value.isSegmenting ||
        value.isReadOnly ||
        value.isRecordingComment) {
      throw StateError('Transcription is not available right now.');
    }
    final audioPath = value.audioPath;
    if (audioPath == null) throw StateError('No audio file is loaded.');
    if (index < 0 || index >= value.fragments.length) {
      throw RangeError.index(index, value.fragments, 'index');
    }
    final segment = value.fragments[index];
    final start = segment.start;
    final end = segment.end;
    if (segment.isComment ||
        !start.isFinite ||
        !end.isFinite ||
        start < 0 ||
        end <= start) {
      throw StateError('The segment must have valid audio timing.');
    }

    value = value.copyWith(isTranscribing: true);
    File? decoded;
    try {
      control?.check();
      control?.report(0, label: 'Preparing audio');
      decoded = await _transcriptionService.prepareAudio(audioPath);
      control?.check();
      control?.report(0.3, label: 'Transcribing');
      final results = await _transcriptionService.transcribe(
        decoded,
        [(start: start, end: end)],
        [segment.language],
        control?.scoped(0.3, 1),
      );
      control?.check();
      if (results.length != 1) {
        throw StateError('Transcription returned an unexpected result count.');
      }
      if (value.audioPath != audioPath) {
        throw StateError('The recording changed during transcription.');
      }
      final fragments = List<Segment>.from(value.fragments);
      final currentIndex = fragments.indexOf(segment);
      if (value.isReadOnly ||
          currentIndex < 0 ||
          segment.start != start ||
          segment.end != end) {
        throw StateError('The segment changed during transcription.');
      }
      fragments[currentIndex] = Segment(
        index: segment.index,
        start: start,
        end: end,
        text: results.single,
        notes: segment.notes,
        language: segment.language,
        isComment: segment.isComment,
        audioPath: segment.audioPath,
      );
      value = value.copyWith(fragments: fragments, hasUnsavedChanges: true);
      await _saveSegments(audioPath, fragments, rethrowOnError: true);
    } finally {
      try {
        if (decoded != null) await decoded.parent.delete(recursive: true);
      } finally {
        value = value.copyWith(isTranscribing: false);
      }
    }
  }

  void selectFragment(int? index) {
    value = value.copyWith(
      selectedFragmentIndex: index,
      clearSelection: index == null,
    );
  }

  Future<void> deleteAllSegments(String audioPath) async {
    await _prepareBulkSegmentChange(audioPath);
    _checkBulkSegmentChange(audioPath);
    value = value.copyWith(
      fragments: const [],
      clearSelection: true,
      clearFocus: true,
      hasUnsavedChanges: true,
    );
    await _saveSegments(audioPath, const [], rethrowOnError: true);
  }

  Future<void> clearAllTranscriptions(String audioPath) async {
    await _prepareBulkSegmentChange(audioPath);
    _checkBulkSegmentChange(audioPath);
    final fragments = [
      for (final segment in value.fragments)
        if (segment.isComment || segment.text.isEmpty)
          segment
        else
          Segment(
            index: segment.index,
            start: segment.start,
            end: segment.end,
            notes: segment.notes,
            language: segment.language,
            isComment: segment.isComment,
            audioPath: segment.audioPath,
          ),
    ];
    value = value.copyWith(fragments: fragments, hasUnsavedChanges: true);
    await _saveSegments(audioPath, fragments, rethrowOnError: true);
  }

  void _checkBulkSegmentChange(String audioPath) {
    if (value.audioPath != audioPath ||
        value.isReadOnly ||
        value.isSegmenting ||
        value.isTranscribing ||
        value.isRecordingComment) {
      throw StateError('Segments cannot be changed right now.');
    }
  }

  Future<void> _prepareBulkSegmentChange(String audioPath) async {
    _checkBulkSegmentChange(audioPath);
    if (_segmentPlaybackActive) {
      _segmentPlaybackGeneration++;
      _segmentPlaybackActive = false;
      await _audioService.pause();
      _checkBulkSegmentChange(audioPath);
      value = value.copyWith(isPlaying: false);
    }
  }

  void deleteFragment(int index) {
    if (value.isReadOnly || index < 0 || index >= value.fragments.length) {
      return;
    }

    final remaining = List<Segment>.from(value.fragments)..removeAt(index);
    final fragments = [
      for (var newIndex = 0; newIndex < remaining.length; newIndex++)
        Segment(
          index: newIndex,
          start: remaining[newIndex].start,
          end: remaining[newIndex].end,
          text: remaining[newIndex].text,
          notes: remaining[newIndex].notes,
          language: remaining[newIndex].language,
          isComment: remaining[newIndex].isComment,
          audioPath: remaining[newIndex].audioPath,
        ),
    ];
    final selectedIndex = value.selectedFragmentIndex;
    final focusedIndex = value.focusedFragmentIndex;

    value = value.copyWith(
      fragments: fragments,
      hasUnsavedChanges: true,
      clearSelection: selectedIndex == index,
      selectedFragmentIndex: selectedIndex != null && selectedIndex > index
          ? selectedIndex - 1
          : selectedIndex,
      clearFocus: focusedIndex == index,
      focusedFragmentIndex: focusedIndex != null && focusedIndex > index
          ? focusedIndex - 1
          : focusedIndex,
    );

    final audioPath = value.audioPath;
    if (audioPath != null) unawaited(_saveSegments(audioPath, fragments));
  }

  void enterFocusMode(int index) {
    if (value.audioDuration.inMilliseconds == 0) return;

    final totalSeconds = value.audioDuration.inMilliseconds / 1000.0;
    final targetZoom = (totalSeconds / 10.0).clamp(1.0, 500.0);

    final startSeconds = value.fragments[index].start;

    seekTo(Duration(milliseconds: (startSeconds * 1000).ceil()));

    value = value.copyWith(zoomLevel: targetZoom, focusedFragmentIndex: index);
  }

  void exitFocusMode() {
    value = value.copyWith(clearFocus: true);
  }

  void setZoom(double z) {
    final clampedZoom = z.clamp(1.0, 500.0);
    value = value.copyWith(zoomLevel: clampedZoom);
    // _settings.setLastZoom(clampedZoom);
  }

  void setHoveredFragmentIndex(int? hoveredIdx) {}

  void seekTo(Duration d) => _audioService.seek(d);

  void setPlaybackMode(PlaybackMode mode) {
    value = value.copyWith(playbackMode: mode);
  }

  void beginCommentRecording(int insertIndex) {
    if (value.isRecordingComment) return;
    if (value.isPlaying) unawaited(togglePlayback());
    _commentInsertIndex = insertIndex;
    value = value.copyWith(isRecordingComment: true, isPlaying: false);
  }

  Future<void> stopCommentRecording() async {
    if (!value.isRecordingComment) return;

    final fragments = List<Segment>.from(value.fragments);
    final insertIndex = (_commentInsertIndex ?? fragments.length).clamp(
      0,
      fragments.length,
    );
    fragments.insert(
      insertIndex,
      Segment(
        index: insertIndex,
        start: -1,
        end: -1,
        language: SegmentLanguage.comment,
        isComment: true,
      ),
    );
    final reindexed = [
      for (var index = 0; index < fragments.length; index++)
        Segment(
          index: index,
          start: fragments[index].start,
          end: fragments[index].end,
          text: fragments[index].text,
          notes: fragments[index].notes,
          language: fragments[index].language,
          isComment: fragments[index].isComment,
          audioPath: fragments[index].audioPath,
        ),
    ];
    _commentInsertIndex = null;
    value = value.copyWith(
      fragments: reindexed,
      isRecordingComment: false,
      hasUnsavedChanges: true,
      selectedFragmentIndex: insertIndex,
    );

    final audioPath = value.audioPath;
    if (audioPath != null) await _saveSegments(audioPath, reindexed);
  }

  Future<void> togglePlayback() async {
    if (value.isPlaying) {
      if (_segmentPlaybackActive) {
        _segmentPlaybackGeneration++;
        _segmentPlaybackActive = false;
      }
      await _audioService.pause();
      value = value.copyWith(isPlaying: false);
    } else {
      switch (value.playbackMode) {
        case PlaybackMode.fullRecording:
          await _audioService.play();
        case PlaybackMode.segments:
        case PlaybackMode.transcribed:
          final segments = _segmentsForPlayback();
          if (segments.isEmpty) return;
          final generation = ++_segmentPlaybackGeneration;
          _segmentPlaybackActive = true;
          value = value.copyWith(isPlaying: true);
          unawaited(_playSegments(segments, generation));
      }
    }
  }

  /// Plays just one segment, if nothing is playing.
  void playSegment(int index) {
    if (value.isPlaying || index < 0 || index >= value.fragments.length) {
      return;
    }
    final segment = value.fragments[index];
    if (segment.start < 0 || segment.end <= segment.start) return;
    final generation = ++_segmentPlaybackGeneration;
    _segmentPlaybackActive = true;
    value = value.copyWith(isPlaying: true);
    unawaited(_playSegments([segment], generation));
  }

  /// Adds an empty segment spanning [start]–[end] seconds, in time order.
  void addSegment(double start, double end) {
    if (value.isReadOnly) return;
    final duration = value.audioDuration.inMilliseconds / 1000.0;
    final s = start.clamp(0.0, duration);
    final e = end.clamp(0.0, duration);
    if (e - s < 0.05) return;

    final fragments = List<Segment>.from(value.fragments);
    var insertIndex = fragments.length;
    for (var i = 0; i < fragments.length; i++) {
      if (!fragments[i].isComment &&
          fragments[i].start >= 0 &&
          fragments[i].start > s) {
        insertIndex = i;
        break;
      }
    }
    fragments.insert(
      insertIndex,
      Segment(index: insertIndex, start: s, end: e),
    );
    final reindexed = [
      for (var index = 0; index < fragments.length; index++)
        Segment(
          index: index,
          start: fragments[index].start,
          end: fragments[index].end,
          text: fragments[index].text,
          notes: fragments[index].notes,
          language: fragments[index].language,
          isComment: fragments[index].isComment,
          audioPath: fragments[index].audioPath,
        ),
    ];
    value = value.copyWith(
      fragments: reindexed,
      hasUnsavedChanges: true,
      selectedFragmentIndex: insertIndex,
    );
    final audioPath = value.audioPath;
    if (audioPath != null) unawaited(_saveSegments(audioPath, reindexed));
  }

  List<Segment> _segmentsForPlayback() {
    final segments = value.fragments.where((segment) {
      if (segment.start < 0 || segment.end <= segment.start) return false;
      if (value.playbackMode == PlaybackMode.transcribed) {
        return segment.text.trim().isNotEmpty ||
            segment.notes.trim().isNotEmpty;
      }
      return true;
    }).toList()..sort((first, second) => first.start.compareTo(second.start));
    return segments;
  }

  Future<void> _playSegments(List<Segment> segments, int generation) async {
    try {
      for (final segment in segments) {
        if (generation != _segmentPlaybackGeneration) break;

        final end = Duration(milliseconds: (segment.end * 1000).round());
        await _audioService.seek(
          Duration(milliseconds: (segment.start * 1000).round()),
        );
        if (generation != _segmentPlaybackGeneration) break;

        unawaited(_audioService.play());
        while (generation == _segmentPlaybackGeneration &&
            _audioService.position < end) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        if (generation != _segmentPlaybackGeneration) break;
        await _audioService.pause();
      }
    } catch (error) {
      logger.w('Segment playback stopped: $error');
    } finally {
      if (generation == _segmentPlaybackGeneration) {
        _segmentPlaybackActive = false;
        value = value.copyWith(isPlaying: false);
      }
    }
  }

  void toggleFragmentPin(int index) {}

  void clearFragmentTiming(int index) {
    if (value.isReadOnly) return;
    final frags = List<Segment>.from(value.fragments);
    final duration = value.audioDuration.inMilliseconds / 1000.0;

    Segment? prevTimed;
    for (int i = index - 1; i >= 0; i--) {
      if (frags[i].start >= 0) {
        prevTimed = frags[i];
        break;
      }
    }
    Segment? nextTimed;
    for (int i = index + 1; i < frags.length; i++) {
      if (frags[i].start >= 0) {
        nextTimed = frags[i];
        break;
      }
    }

    if (prevTimed != null) {
      double newEnd = nextTimed != null ? nextTimed.start : duration;
      prevTimed.setTiming(start: prevTimed.start, end: newEnd);
    }

    frags[index].setTiming(start: -1.0, end: -1.0);
    // frags[index].clearPinnedTiming();

    value = value.copyWith(fragments: frags, hasUnsavedChanges: true);
  }

  void updateFragment(int index, double newStart, double newEnd) {
    if (value.isReadOnly) return;
    final frags = List<Segment>.from(value.fragments);
    final duration = value.audioDuration.inMilliseconds / 1000.0;

    double s = newStart.clamp(0.0, duration);
    double e = newEnd.clamp(0.0, duration);

    if (e <= s + 0.01) {
      if (s != frags[index].start) {
        s = e - 0.01;
      } else {
        e = s + 0.01;
      }
    }

    frags[index].setTiming(start: s, end: e);

    // Segment? prevTimed;
    // for (int i = index - 1; i >= 0; i--) {
    //   if (frags[i].start >= 0) {
    //     prevTimed = frags[i];
    //     break;
    //   }
    // }
    // if (prevTimed != null) {
    //   double prevStart = prevTimed.start;
    //   if (prevStart > s) prevStart = s;
    //   prevTimed.setTiming(start: prevStart, end: s);
    // }

    // Segment? nextTimed;
    // for (int i = index + 1; i < frags.length; i++) {
    //   if (frags[i].start >= 0) {
    //     nextTimed = frags[i];
    //     break;
    //   }
    // }
    // if (nextTimed != null) {
    //   double nextEnd = nextTimed.end;
    //   if (nextEnd < e) nextEnd = e;
    //   nextTimed.setTiming(start: e, end: nextEnd);
    // }

    value = value.copyWith(fragments: frags, hasUnsavedChanges: true);
  }

  void updateFragmentText(int index, String text) {
    if (value.isReadOnly || index < 0 || index >= value.fragments.length) {
      return;
    }

    final fragments = List<Segment>.from(value.fragments);
    final fragment = fragments[index];
    fragments[index] = Segment(
      index: fragment.index,
      start: fragment.start,
      end: fragment.end,
      text: text,
      notes: fragment.notes,
      language: fragment.language,
      isComment: fragment.isComment,
      audioPath: fragment.audioPath,
    );
    value = value.copyWith(fragments: fragments, hasUnsavedChanges: true);

    final audioPath = value.audioPath;
    if (audioPath != null) unawaited(_saveSegments(audioPath, fragments));
  }

  void updateFragmentLanguage(int index, SegmentLanguage language) {
    if (value.isReadOnly || index < 0 || index >= value.fragments.length) {
      return;
    }

    final fragments = List<Segment>.from(value.fragments);
    final fragment = fragments[index];
    fragments[index] = Segment(
      index: fragment.index,
      start: fragment.start,
      end: fragment.end,
      text: fragment.text,
      notes: fragment.notes,
      language: language,
      isComment: fragment.isComment,
      audioPath: fragment.audioPath,
    );
    value = value.copyWith(fragments: fragments, hasUnsavedChanges: true);

    final audioPath = value.audioPath;
    if (audioPath != null) unawaited(_saveSegments(audioPath, fragments));
  }

  void updateFragmentNotes(int index, String notes) {
    if (value.isReadOnly || index < 0 || index >= value.fragments.length) {
      return;
    }

    final fragments = List<Segment>.from(value.fragments);
    final fragment = fragments[index];
    fragments[index] = Segment(
      index: fragment.index,
      start: fragment.start,
      end: fragment.end,
      text: fragment.text,
      notes: notes,
      language: fragment.language,
      isComment: fragment.isComment,
      audioPath: fragment.audioPath,
    );
    value = value.copyWith(fragments: fragments, hasUnsavedChanges: true);

    final audioPath = value.audioPath;
    if (audioPath != null) unawaited(_saveSegments(audioPath, fragments));
  }

  void captureFragmentTiming(BuildContext context, int i) {}

  Future<String> getWavClip(double start, double end) async {
    final audioPath = value.audioPath;
    if (audioPath == null) {
      throw StateError('No audio file is loaded');
    }
    if (!start.isFinite || !end.isFinite || end <= start) {
      throw ArgumentError('The clip end must be greater than its start');
    }

    final source = Wav.read(File(audioPath).readAsBytesSync());
    if (source.channels.isEmpty) {
      throw StateError('The audio file has no channels');
    }

    final outPath =
        '${Directory.systemTemp.path}/audio_clip_${DateTime.now().microsecondsSinceEpoch}.wav';

    var cmd =
        "-y -i \"$audioPath\" -vn -ss $start -to $end -ar 16k -ac 2 -b:a 96k -acodec copy $outPath";

    await FFmpegKit.execute(cmd);

    return outPath;
  }

  /// Parent folder of the last picked file, used as the saveAs starting point.
  // String? get _pickedDirectory {
  //   final path = _pickedFilePath;
  //   if (path == null) return null;
  //   final separator = path.lastIndexOf(RegExp(r'[/\\]'));
  //   return separator <= 0 ? null : path.substring(0, separator);
  // }

  void openNativeFileManager(String path) {
    if (Platform.isMacOS) {
      Process.run('open', ['-R', path]); // macOS Finder
    } else if (Platform.isWindows) {
      Process.run('explorer.exe', ['/select,', path]); // Windows Explorer
    }
  }

  Future<String> exportClip(double start, double end) async {
    // get clip as bytes
    final clipPath = await getWavClip(start, end);
    logger.i("writing temp file $clipPath");

    // saves do Downloads.
    // TODO: implement filepicker
    final outPath = await FileSaver.instance.saveFile(
      name: path.basename(clipPath),
      filePath: clipPath,
      // fileExtension: "wav",
      mimeType: MimeType.mp3,
    );

    logger.i("saved to $outPath");
    return outPath;
  }

  Future<void> startRecording() async {
    final record = AudioRecorder();
    // Check and request permission if needed
    if (await record.hasPermission()) {
      // Start recording to file
      await record.start(const RecordConfig(), path: 'aFullPath/myFile.m4a');
      // ... or to stream
      final stream = await record.startStream(
        const RecordConfig(encoder: AudioEncoder.pcm16bits),
      );
    }

    // Stop recording...
    final path = await record.stop();
    // ... or cancel it (and implicitly remove file/blob).
    await record.cancel();

    record.dispose(); // As always, don't forget this one.
  }
}
