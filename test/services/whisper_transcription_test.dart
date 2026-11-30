import 'package:audionotebook/pipelines/asr_whisper.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('decodes byte-level BPE tokens', () {
    final tokens = {1: 'ĠHello', 2: 'Ġworld', 3: 'Ã©'};
    expect(decodeWhisperTokens([1, 2, 3], tokens), 'Hello worldé');
    expect(() => decodeWhisperTokens([9], tokens), throwsFormatException);
  });
}
