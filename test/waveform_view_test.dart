import 'package:audionotebook/ui/audio_page/audio_page_manager.dart';
import 'package:audionotebook/ui/audio_page/audio_page_state.dart';
import 'package:audionotebook/ui/audio_page/waveform/waveform_view.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_waveform/just_waveform.dart';
import 'package:material_ui/material_ui.dart';

class FakeAudioPageManager extends Fake implements AudioPageManager {
  double? zoom;
  final segments = <(double, double)>[];

  @override
  void setZoom(double value) => zoom = value;

  @override
  void setHoveredFragmentIndex(int? index) {}

  @override
  void addSegment(double start, double end) => segments.add((start, end));
}

void main() {
  testWidgets('mouse wheel and scrollbar navigate without changing editing', (
    tester,
  ) async {
    final controller = FakeAudioPageManager();
    final scrollController = ScrollController();
    final playbackNotifier = ValueNotifier(Duration.zero);
    final state = AudioPageState(
      waveform: Waveform(
        version: 1,
        flags: 0,
        sampleRate: 1,
        samplesPerPixel: 1,
        length: 1,
        data: [0, 0],
      ),
      audioDuration: const Duration(seconds: 10),
      zoomLevel: 2,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.macOS),
        home: Scaffold(
          body: WaveformView(
            controller: controller,
            state: state,
            scrollController: scrollController,
            playbackNotifier: playbackNotifier,
          ),
        ),
      ),
    );

    void scroll(Offset delta) {
      tester.binding.handlePointerEvent(
        PointerScrollEvent(
          position: tester.getCenter(find.byType(WaveformView)),
          scrollDelta: delta,
        ),
      );
    }

    scroll(const Offset(0, 100));
    expect(scrollController.offset, 100);
    expect(controller.zoom, isNull);

    scroll(const Offset(40, 0));
    expect(scrollController.offset, 140);
    expect(controller.zoom, isNull);

    scroll(const Offset(0, -200));
    expect(scrollController.offset, 0);

    scroll(Offset(0, scrollController.position.maxScrollExtent + 100));
    expect(scrollController.offset, scrollController.position.maxScrollExtent);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    scroll(const Offset(0, -10));
    expect(controller.zoom, greaterThan(state.zoomLevel));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);

    scrollController.jumpTo(0);
    await tester.pumpAndSettle();
    final bounds = tester.getRect(find.byType(WaveformView));
    final thumbStart = Offset(bounds.left + 100, bounds.bottom - 4);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: thumbStart);
    await mouse.down(thumbStart);
    await mouse.moveBy(const Offset(150, 0));
    await mouse.up();
    await tester.pumpAndSettle();
    final afterThumbDrag = scrollController.offset;
    expect(afterThumbDrag, greaterThan(0));
    expect(controller.segments, isEmpty);

    final thumbEnd = thumbStart + const Offset(150, 0);
    await mouse.down(thumbEnd);
    await mouse.moveBy(const Offset(-100, 0));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(scrollController.offset, lessThan(afterThumbDrag));
    expect(controller.segments, isEmpty);

    final waveformPoint = bounds.center;
    await mouse.down(waveformPoint);
    await mouse.moveBy(const Offset(80, 0));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(controller.segments, hasLength(1));
    await mouse.removePointer();

    scrollController.jumpTo(100);
    final trackpad = await tester.createGesture(
      kind: PointerDeviceKind.trackpad,
    );
    await trackpad.panZoomStart(waveformPoint);
    await trackpad.panZoomUpdate(waveformPoint, pan: const Offset(-50, 0));
    await trackpad.panZoomEnd();
    expect(scrollController.offset, 150);
    expect(controller.segments, hasLength(1));

    controller.zoom = null;
    await trackpad.panZoomStart(waveformPoint);
    await trackpad.panZoomUpdate(waveformPoint, pan: const Offset(0, -20));
    await trackpad.panZoomEnd();
    expect(controller.zoom, greaterThan(state.zoomLevel));

    await tester.pumpWidget(const SizedBox.shrink());
    scrollController.dispose();
    playbackNotifier.dispose();
  });
}
