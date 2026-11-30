import 'package:audionotebook/model/voice_segment.dart';

enum ExportFormat {
  tsv('tsv', 'TSV'),
  srt('srt', 'SRT'),
  elan('eaf', 'ELAN');

  const ExportFormat(this.extension, this.label);
  final String extension;
  final String label;
}

String exportTranscript(
  ExportFormat format,
  List<Segment> segments, {
  String audioPath = '',
}) {
  final timed =
      segments
          .where((s) => !s.isComment && s.start >= 0 && s.end > s.start)
          .toList()
        ..sort((a, b) => a.start.compareTo(b.start));
  return switch (format) {
    ExportFormat.tsv => _tsv(timed),
    ExportFormat.srt => _srt(timed),
    ExportFormat.elan => _elan(timed, audioPath),
  };
}

String _clean(String s) => s.replaceAll(RegExp(r'[\t\r\n]+'), ' ').trim();

String _tsv(List<Segment> segs) {
  final b = StringBuffer('start\tend\tlanguage\ttext\tnotes\n');
  for (final s in segs) {
    b.writeln(
      '${s.start.toStringAsFixed(3)}\t${s.end.toStringAsFixed(3)}\t'
      '${s.language.name}\t${_clean(s.text)}\t${_clean(s.notes)}',
    );
  }
  return b.toString();
}

String _srtTime(double sec) {
  final ms = (sec * 1000).round();
  String p(int v, int w) => v.toString().padLeft(w, '0');
  return '${p(ms ~/ 3600000, 2)}:${p(ms ~/ 60000 % 60, 2)}:'
      '${p(ms ~/ 1000 % 60, 2)},${p(ms % 1000, 3)}';
}

String _srt(List<Segment> segs) {
  final b = StringBuffer();
  for (var i = 0; i < segs.length; i++) {
    b
      ..writeln(i + 1)
      ..writeln('${_srtTime(segs[i].start)} --> ${_srtTime(segs[i].end)}')
      ..writeln(segs[i].text.trim())
      ..writeln();
  }
  return b.toString();
}

String _xml(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String _elan(List<Segment> segs, String audioPath) {
  final b = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln(
      '<ANNOTATION_DOCUMENT AUTHOR="" DATE="${DateTime.now().toIso8601String()}" '
      'FORMAT="3.0" VERSION="3.0">',
    )
    ..writeln('  <HEADER MEDIA_FILE="" TIME_UNITS="milliseconds">')
    ..writeln(
      '    <MEDIA_DESCRIPTOR MEDIA_URL="file://${_xml(audioPath)}" '
      'MIME_TYPE="audio/x-wav" RELATIVE_MEDIA_URL=""/>',
    )
    ..writeln('  </HEADER>')
    ..writeln('  <TIME_ORDER>');
  for (var i = 0; i < segs.length; i++) {
    b
      ..writeln(
        '    <TIME_SLOT TIME_SLOT_ID="ts${2 * i + 1}" '
        'TIME_VALUE="${(segs[i].start * 1000).round()}"/>',
      )
      ..writeln(
        '    <TIME_SLOT TIME_SLOT_ID="ts${2 * i + 2}" '
        'TIME_VALUE="${(segs[i].end * 1000).round()}"/>',
      );
  }
  b
    ..writeln('  </TIME_ORDER>')
    ..writeln('  <TIER LINGUISTIC_TYPE_REF="default" TIER_ID="transcription">');
  for (var i = 0; i < segs.length; i++) {
    b
      ..writeln('    <ANNOTATION>')
      ..writeln(
        '      <ALIGNABLE_ANNOTATION ANNOTATION_ID="a${i + 1}" '
        'TIME_SLOT_REF1="ts${2 * i + 1}" TIME_SLOT_REF2="ts${2 * i + 2}">',
      )
      ..writeln(
        '        <ANNOTATION_VALUE>${_xml(segs[i].text.trim())}'
        '</ANNOTATION_VALUE>',
      )
      ..writeln('      </ALIGNABLE_ANNOTATION>')
      ..writeln('    </ANNOTATION>');
  }
  b
    ..writeln('  </TIER>')
    ..writeln(
      '  <LINGUISTIC_TYPE GRAPHIC_REFERENCES="false" '
      'LINGUISTIC_TYPE_ID="default" TIME_ALIGNABLE="true"/>',
    )
    ..writeln('</ANNOTATION_DOCUMENT>');
  return b.toString();
}
