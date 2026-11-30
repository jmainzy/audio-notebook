import 'dart:io';

import 'package:audionotebook/pipelines/asr_mms.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:audionotebook/model/voice_segment.dart';
import 'package:audionotebook/pipelines/asr_whisper.dart';
import 'package:audionotebook/utils/pipeline_control.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:wav/wav_file.dart';

class TranscriptionService {
  static const sampleRate = 16000;

  Future<String> get modelDirectory async =>
      path.join((await getApplicationSupportDirectory()).path, 'mms-asr');

  Future<File> prepareAudio(String audioPath) async {
    final directory = await Directory.systemTemp.createTemp('audio_notebook_');
    final output = File(path.join(directory.path, 'audio.wav'));
    try {
      final session = await FFmpegKit.executeWithArguments([
        '-y',
        '-i',
        audioPath,
        '-vn',
        '-ac',
        '1',
        '-ar',
        '$sampleRate',
        '-c:a',
        'pcm_s16le',
        output.path,
      ]);
      if (!ReturnCode.isSuccess(await session.getReturnCode())) {
        throw StateError(
          'Could not decode audio: ${await session.getOutput()}',
        );
      }
      return output;
    } catch (_) {
      await directory.delete(recursive: true);
      rethrow;
    }
  }

  Future<List<String>> transcribe(
    File audio,
    List<({double start, double end})> ranges, [
    List<SegmentLanguage>? languages,
    PipelineControl? control,
  ]) async {
    if (languages != null && languages.length != ranges.length) {
      throw ArgumentError('Each range needs a language.');
    }
    final results = List<String>.filled(ranges.length, '');
    final englishIndexes = [
      for (var i = 0; i < ranges.length; i++)
        if (languages?[i] == SegmentLanguage.english) i,
    ];
    final otherIndexes = [
      for (var i = 0; i < ranges.length; i++)
        if (languages?[i] != SegmentLanguage.english) i,
    ];
    final englishShare = englishIndexes.length / ranges.length;
    if (englishIndexes.isNotEmpty) {
      final samples = await _readSamples(audio);
      final chunks = [
        for (final i in englishIndexes) _slice(samples, ranges[i]),
      ];
      final support = (await getApplicationSupportDirectory()).path;
      final texts = await WhisperAsr(path.join(support, 'whisper-lid'))
          .transcribe(chunks, control: control?.scoped(0, englishShare));
      for (var j = 0; j < englishIndexes.length; j++) {
        results[englishIndexes[j]] = texts[j];
      }
    }
    if (otherIndexes.isNotEmpty) {
      final texts = await MmsAsr().transcribe(audio, [
        for (final i in otherIndexes) ranges[i],
      ], control: control?.scoped(englishShare, 1));
      for (var j = 0; j < otherIndexes.length; j++) {
        results[otherIndexes[j]] = texts[j];
      }
    }
    return results;
  }

  Future<List<double>> _readSamples(File audio) async {
    final wav = Wav.read(await audio.readAsBytes());
    if (wav.samplesPerSecond != sampleRate || wav.channels.length != 1) {
      throw const FormatException('Expected mono 16 kHz audio.');
    }
    return wav.channels.single;
  }

  List<double> _slice(List<double> samples, ({double start, double end}) r) {
    final start = (r.start * sampleRate).floor().clamp(0, samples.length);
    final end = (r.end * sampleRate).ceil().clamp(0, samples.length);
    if (end - start < 400) {
      throw StateError('A segment is too short for transcription.');
    }
    return samples.sublist(start, end);
  }
}

String decodeCtc(
  List<dynamic> logits,
  int classCount,
  Map<int, String> tokens,
  int blank,
) {
  if (classCount <= 0 || logits.length % classCount != 0) {
    throw const FormatException('Invalid CTC logits.');
  }
  final result = StringBuffer();
  int? previous;
  for (var frame = 0; frame < logits.length; frame += classCount) {
    var best = 0;
    for (var index = 1; index < classCount; index++) {
      if ((logits[frame + index] as num) > (logits[frame + best] as num)) {
        best = index;
      }
    }
    if (best != previous && best != blank) {
      final token = tokens[best];
      if (token == null) throw FormatException('Unknown token $best.');
      if (token == '|') {
        result.write(' ');
      } else if (!token.startsWith('[') && !token.startsWith('<')) {
        result.write(token);
      }
    }
    previous = best;
  }
  return result.toString().trim();
}
