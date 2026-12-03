import 'dart:async';
import 'dart:io';

import 'package:audionotebook/model/audio_item.dart';
import 'package:audionotebook/model/voice_segment.dart';
import 'package:audionotebook/ui/audio_page/audio_page.dart';
import 'package:audionotebook/ui/audio_page/audio_page_manager.dart';
import 'package:audionotebook/utils/pipeline_control.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _TestManager extends AudioPageManager {
  final completion = Completer<void>();
  int? segmentIndex;

  @override
  Future<void> loadAudio(String filepath) async {}

  @override
  Future<void> transcribeSegment(int index, {PipelineControl? control}) async {
    segmentIndex = index;
    value = value.copyWith(isTranscribing: true);
    try {
      await completion.future;
    } finally {
      value = value.copyWith(isTranscribing: false);
    }
  }
}

void main() {
  testWidgets('rerun shows progress and reports transcription errors', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final manager = _TestManager();
    addTearDown(manager.dispose);
    manager.value = manager.value.copyWith(
      audioPath: '/recording.wav',
      audioDuration: const Duration(seconds: 10),
      fragments: [Segment(index: 0, start: 1, end: 4, text: 'Original')],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: AudioDetailPage(
          pageManager: manager,
          entry: AudioItem(
            file: File('/recording.wav'),
            createdAt: DateTime(2026),
            duration: const Duration(seconds: 10),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byTooltip('Rerun ASR'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(manager.segmentIndex, 0);
    expect(find.text('Transcribing segment'), findsOneWidget);

    manager.completion.completeError(StateError('ASR unavailable'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Transcription failed:'), findsOneWidget);
    expect(find.text('Original'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
