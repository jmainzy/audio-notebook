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

String saveTranscriptTsv(List<Segment> segments) {
  String field(String value) => value.contains(RegExp(r'[\t\r\n"]'))
      ? '"${value.replaceAll('"', '""')}"'
      : value;

  final b = StringBuffer('start\tend\tlanguage\ttext\tnotes\n');
  for (final s in segments.where((segment) => !segment.isComment)) {
    b.writeln(
      '${s.start.toStringAsFixed(3)}\t${s.end.toStringAsFixed(3)}\t'
      '${s.language.name}\t${field(s.text)}\t${field(s.notes)}',
    );
  }
  return b.toString();
}

/// Reads a file written by [saveTranscriptTsv].
List<Segment> parseTranscriptTsv(String contents) {
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var quoted = false;
  var fieldStarted = false;
  void endField() {
    row.add(field.toString());
    field.clear();
    fieldStarted = false;
  }

  void endRow() {
    endField();
    rows.add(row);
    row = <String>[];
  }

  for (var i = 0; i < contents.length; i++) {
    final c = contents[i];
    if (quoted) {
      if (c != '"') {
        field.write(c);
      } else if (i + 1 < contents.length && contents[i + 1] == '"') {
        field.write('"');
        i++;
      } else {
        quoted = false;
      }
    } else if (c == '"' && !fieldStarted) {
      quoted = true;
      fieldStarted = true;
    } else if (c == '\t') {
      endField();
    } else if (c == '\n' || c == '\r') {
      if (c == '\r' && i + 1 < contents.length && contents[i + 1] == '\n') i++;
      endRow();
    } else {
      field.write(c);
      fieldStarted = true;
    }
  }
  if (fieldStarted || field.isNotEmpty || row.isNotEmpty) endRow();

  final segments = <Segment>[];
  for (final r in rows.skip(1)) {
    if (r.length < 2) continue;
    final start = double.tryParse(r[0]);
    final end = double.tryParse(r[1]);
    if (start == null || end == null) continue;
    segments.add(
      Segment(
        index: segments.length,
        start: start,
        end: end,
        language: SegmentLanguage.values.firstWhere(
          (l) => r.length > 2 && l.name == r[2],
          orElse: () => SegmentLanguage.unlabeled,
        ),
        text: r.length > 3 ? r[3] : '',
        notes: r.length > 4 ? r[4] : '',
      ),
    );
  }
  return segments;
}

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
