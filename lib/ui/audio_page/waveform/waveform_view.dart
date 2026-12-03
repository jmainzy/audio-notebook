import 'package:audionotebook/ui/audio_page/audio_page_manager.dart';
import 'package:audionotebook/ui/audio_page/audio_page_state.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:logger/logger.dart';

import 'waveform_painter.dart';

import 'dart:math' as math;

Logger logger = Logger();

class WaveformView extends StatefulWidget {
  final AudioPageManager controller;
  final AudioPageState state;
  final ScrollController scrollController;
  final ValueNotifier<Duration> playbackNotifier;

  const WaveformView({
    super.key,
    required this.controller,
    required this.state,
    required this.scrollController,
    required this.playbackNotifier,
  });

  @override
  State<WaveformView> createState() => _WaveformViewState();
}

class _WaveformViewState extends State<WaveformView> {
  int? _dragIndex;
  double? _createStart;
  double? _createEnd;
  bool _dragStart = true;
  static const double _hPadding = 40.0;
  SystemMouseCursor _cursor = SystemMouseCursors.basic;
  static const double _hoverThresholdPx = 10.0;
  bool _isPanZooming = false;

  @override
  void initState() {
    super.initState();
    logger.i("init waveform");
    widget.playbackNotifier.addListener(_autoScrollOnPlayback);
  }

  @override
  void didUpdateWidget(WaveformView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Only auto-center if the system changed focus via a double click
    if (oldWidget.state.focusedFragmentIndex !=
            widget.state.focusedFragmentIndex &&
        widget.state.focusedFragmentIndex != null) {
      final idx = widget.state.focusedFragmentIndex!;
      if (idx < widget.state.fragments.length) {
        _centerOnTime(widget.state.fragments[idx].start);
      }
    }
  }

  void _centerOnTime(double anchorTime) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!widget.scrollController.hasClients ||
          widget.state.audioDuration.inMilliseconds == 0) {
        return;
      }

      final viewportWidth = widget.scrollController.position.viewportDimension;
      final totalDuration = widget.state.audioDuration.inMilliseconds / 1000.0;
      final contentWidth = viewportWidth * widget.state.zoomLevel;

      final targetPixel =
          (anchorTime / totalDuration) * contentWidth + _hPadding;
      final centerOffset = targetPixel - (viewportWidth / 2);

      widget.scrollController.jumpTo(
        centerOffset.clamp(
          0.0,
          widget.scrollController.position.maxScrollExtent,
        ),
      );
    });
  }

  @override
  void dispose() {
    widget.playbackNotifier.removeListener(_autoScrollOnPlayback);
    super.dispose();
  }

  void _autoScrollOnPlayback() {
    if (!widget.scrollController.hasClients ||
        widget.state.audioDuration.inMilliseconds == 0) {
      return;
    }

    // Only auto-scroll if audio is actually playing
    if (!widget.state.isPlaying) return;

    final viewportWidth = widget.scrollController.position.viewportDimension;
    final totalDuration = widget.state.audioDuration.inMilliseconds / 1000.0;
    final contentWidth = viewportWidth * widget.state.zoomLevel;

    final currentSeconds =
        widget.playbackNotifier.value.inMilliseconds / 1000.0;

    // Playhead pixel relative strictly to the audio block
    final playheadContentPixel =
        (currentSeconds / totalDuration) * contentWidth;

    // TRUE absolute pixel position inside the ScrollView (accounting for the 40px left padding)
    final absolutePlayhead = playheadContentPixel + _hPadding;

    final currentScroll = widget.scrollController.offset;

    // If the playhead touches the right edge of the visible screen
    if (absolutePlayhead >= currentScroll + viewportWidth) {
      widget.scrollController.animateTo(
        // Scroll exactly to the content pixel. This makes the visual playhead
        // align perfectly with the 40px left padding boundary on the screen.
        playheadContentPixel.clamp(
          0.0,
          widget.scrollController.position.maxScrollExtent,
        ),
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    } else if (absolutePlayhead < currentScroll) {
      // If playhead jumped backwards out of view
      widget.scrollController.jumpTo(
        (absolutePlayhead - (viewportWidth * 0.5)).clamp(
          0.0,
          widget.scrollController.position.maxScrollExtent,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final wf = widget.state.waveform;
    if (wf == null) {
      return Center(
        child: Text(
          "Processing Waveform...",
          // style: Theme.of(context).typography.black,
        ),
      );
    }

    return LayoutBuilder(
      builder: (ctx, constraints) {
        final totalSec = widget.state.audioDuration.inMilliseconds / 1000.0;
        if (totalSec <= 0) return const SizedBox();

        final viewportWidth = constraints.maxWidth;
        final contentWidth = viewportWidth * widget.state.zoomLevel;
        final fullPainterWidth = contentWidth + (_hPadding * 2);

        // --- HELPER: Perfectly Anchored Exponential Zoom ---
        void applyZoom(double zoomIntensity, double viewportX) {
          if (zoomIntensity == 0) return;

          final currentZoom = widget.state.zoomLevel;

          // Exponential zoom ensures the visual scale change feels identical
          // whether you are at 1x or 100x zoom.
          final multiplier = math.exp(zoomIntensity);
          final newZoom = (currentZoom * multiplier).clamp(1.0, 500.0);

          if (newZoom != currentZoom) {
            // 1. Where exactly is the mouse hovering as a percentage of the audio?
            final absoluteX = widget.scrollController.offset + viewportX;
            final effectiveX = absoluteX - _hPadding;
            final hoverRatio = effectiveX / contentWidth;

            // 2. What will the dimensions be AFTER the zoom?
            final newContentWidth = viewportWidth * newZoom;
            final newEffectiveX = hoverRatio * newContentWidth;
            final newAbsoluteX = newEffectiveX + _hPadding;

            // 3. Calculate the offset required to keep that exact spot under the mouse
            final newScrollOffset = newAbsoluteX - viewportX;

            // 4. Predict the new max scroll extent manually so we can jump IMMEDIATELY
            final newMaxScrollExtent =
                (newContentWidth + (_hPadding * 2) - viewportWidth);

            // 5. Apply zoom and jump simultaneously! (No post-frame jitter)
            widget.controller.setZoom(newZoom);
            widget.scrollController.jumpTo(
              newScrollOffset.clamp(0.0, math.max(0.0, newMaxScrollExtent)),
            );
          }
        }

        // --- HELPER: Handles horizontal scrolling ---
        void applyScroll(double panDelta) {
          if (panDelta == 0 || !widget.scrollController.hasClients) return;
          final currentOffset = widget.scrollController.offset;
          widget.scrollController.jumpTo(
            (currentOffset + panDelta).clamp(
              0.0,
              widget.scrollController.position.maxScrollExtent,
            ),
          );
        }

        void handlePointerSignal(PointerSignalEvent event) {
          if (event is PointerScrollEvent) {
            // Claim wheel events before the scrollable can handle them twice.
            GestureBinding.instance.pointerSignalResolver.register(event, (_) {
              final keys = HardwareKeyboard.instance.logicalKeysPressed;
              final isControl =
                  keys.contains(LogicalKeyboardKey.controlLeft) ||
                  keys.contains(LogicalKeyboardKey.controlRight) ||
                  keys.contains(LogicalKeyboardKey.metaLeft) ||
                  keys.contains(LogicalKeyboardKey.metaRight);
              final isShift =
                  keys.contains(LogicalKeyboardKey.shiftLeft) ||
                  keys.contains(LogicalKeyboardKey.shiftRight);

              if (isShift) {
                final delta = event.scrollDelta.dy != 0
                    ? event.scrollDelta.dy
                    : event.scrollDelta.dx;
                applyScroll(delta);
              } else if (isControl) {
                // Negative dy means scrolling UP. We want wheel up = Zoom IN.
                final viewport = ctx.findRenderObject()! as RenderBox;
                final viewportX = viewport.globalToLocal(event.position).dx;
                applyZoom(-event.scrollDelta.dy * 0.01, viewportX);
              } else {
                final delta =
                    event.scrollDelta.dy.abs() > event.scrollDelta.dx.abs()
                    ? event.scrollDelta.dy
                    : event.scrollDelta.dx;
                applyScroll(-delta);
              }
            });
          }
        }

        return Listener(
          behavior: HitTestBehavior.opaque,

          // 2. MAC TRACKPADS (Two-finger swipe)
          onPointerPanZoomStart: (_) {
            _isPanZooming = true;
            // Force-drop any marker if user drops a 2nd finger to scroll
            if (_dragIndex != null) {
              setState(() {
                _dragIndex = null;
                _cursor = SystemMouseCursors.basic;
              });
            }
          },
          onPointerPanZoomEnd: (_) => _isPanZooming = false,
          onPointerPanZoomUpdate: (event) {
            final keys = HardwareKeyboard.instance.logicalKeysPressed;
            final isControl =
                keys.contains(LogicalKeyboardKey.controlLeft) ||
                keys.contains(LogicalKeyboardKey.controlRight) ||
                keys.contains(LogicalKeyboardKey.metaLeft) ||
                keys.contains(LogicalKeyboardKey.metaRight);

            // Vertical 2-finger swipe OR holding control = ZOOM
            if (isControl ||
                event.panDelta.dy.abs() > event.panDelta.dx.abs()) {
              // Negative dy means pushing fingers UP. We want up = Zoom IN.
              applyZoom(-event.panDelta.dy * 0.015, event.localPosition.dx);
            }
            // Horizontal 2-finger swipe = PAN
            else if (event.panDelta.dx.abs() > 0) {
              // Trackpad panDelta is inverted relative to scrollDelta
              applyScroll(-event.panDelta.dx);
            }
          },

          child: Scrollbar(
            controller: widget.scrollController,
            thumbVisibility: true,
            interactive: true,
            child: ScrollConfiguration(
              // Waveform drags edit segments; only the scrollbar should drag.
              behavior: ScrollConfiguration.of(context)
                  .copyWith(dragDevices: <PointerDeviceKind>{}),
              child: SingleChildScrollView(
                controller: widget.scrollController,
                scrollDirection: Axis.horizontal,
                child: Listener(
                  onPointerSignal: handlePointerSignal,
                  child: MouseRegion(
                    cursor: _cursor,
                    hitTestBehavior: HitTestBehavior.opaque,
                    onHover: (event) => _handleHover(
                      event.localPosition.dx,
                      contentWidth,
                      totalSec,
                    ),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (d) => _handleTap(
                        d.localPosition.dx,
                        contentWidth,
                        totalSec,
                      ),
                      onDoubleTapDown: (d) => _handleDoubleTap(
                        d.localPosition.dx,
                        contentWidth,
                        totalSec,
                      ),
                      onSecondaryTapDown: (d) => _handleRightClick(
                        d.localPosition.dx,
                        contentWidth,
                        totalSec,
                      ),
                      onHorizontalDragStart: (d) {
                        if (_isPanZooming) return;
                        _handleDragStart(
                          d.localPosition.dx,
                          contentWidth,
                          totalSec,
                        );
                      },
                      onHorizontalDragUpdate: (d) {
                        if (_isPanZooming) return;
                        if (_dragIndex != null) {
                          _handleDragUpdate(
                            d.localPosition.dx,
                            contentWidth,
                            totalSec,
                          );
                        } else if (_createStart != null) {
                          setState(() {
                            _createEnd = _pxToSeconds(
                              d.localPosition.dx,
                              contentWidth,
                              totalSec,
                            ).clamp(0.0, totalSec);
                          });
                        }
                      },
                      onHorizontalDragEnd: (_) {
                        if (_isPanZooming) return;
                        final cs = _createStart;
                        final ce = _createEnd;
                        if (cs != null && ce != null) {
                          widget.controller.addSegment(
                            cs < ce ? cs : ce,
                            cs < ce ? ce : cs,
                          );
                        }
                        setState(() {
                          _createStart = null;
                          _createEnd = null;
                          _dragIndex = null;
                          _cursor = SystemMouseCursors.basic;
                        });
                      },
                      child: Stack(
                        children: [
                          if (_createStart != null && _createEnd != null)
                            Positioned(
                              left:
                                  _hPadding +
                                  (_createStart! < _createEnd!
                                          ? _createStart!
                                          : _createEnd!) /
                                      totalSec *
                                      contentWidth,
                              width:
                                  (_createEnd! - _createStart!).abs() /
                                  totalSec *
                                  contentWidth,
                              top: 0,
                              bottom: 0,
                              child: ColoredBox(
                                color: Theme.of(context).colorScheme.primary
                                    .withValues(alpha: 0.3),
                              ),
                            ),
                          ValueListenableBuilder<Duration>(
                            valueListenable: widget.playbackNotifier,
                            builder: (context, currentPos, _) {
                              return CustomPaint(
                                size: Size(
                                  fullPainterWidth,
                                  constraints.maxHeight,
                                ),
                                painter: WaveformPainter(
                                  waveform: wf,
                                  fragments: widget.state.fragments,
                                  playbackPosSeconds:
                                      currentPos.inMilliseconds / 1000.0,
                                  totalSeconds: totalSec,
                                  zoomLevel: widget.state.zoomLevel,
                                  accentColor: Theme.of(context)
                                      .colorScheme
                                      .onSecondary,
                                  waveColor: Colors.grey,
                                  playheadColor: Colors.red,
                                  pinnedColor: Colors.green,
                                  contentWidth: contentWidth,
                                  padding: _hPadding,
                                  selectedFragmentIndex:
                                      widget.state.selectedFragmentIndex,
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _handleHover(double x, double contentWidth, double totalSec) {
    if (_dragIndex != null) {
      if (_cursor != SystemMouseCursors.resizeLeftRight) {
        setState(() => _cursor = SystemMouseCursors.resizeLeftRight);
      }
      return;
    }

    final hoverTime = _pxToSeconds(x, contentWidth, totalSec);
    int? hoveredIdx;

    for (final f in widget.state.fragments) {
      if (f.start < 0) continue;
      if (hoverTime >= f.start && hoverTime <= f.end) {
        hoveredIdx = f.index;
        break;
      }
    }
    widget.controller.setHoveredFragmentIndex(hoveredIdx);

    final double thresholdSeconds =
        (_hoverThresholdPx / contentWidth) * totalSec;
    bool isNearBoundary = false;

    for (final f in widget.state.fragments) {
      if (f.start < 0) continue;
      if ((f.start - hoverTime).abs() < thresholdSeconds ||
          (f.end - hoverTime).abs() < thresholdSeconds) {
        isNearBoundary = true;
        break;
      }
    }

    final newCursor = isNearBoundary
        ? SystemMouseCursors.resizeLeftRight
        : SystemMouseCursors.basic;

    if (_cursor != newCursor) {
      setState(() => _cursor = newCursor);
    }
  }

  void _handleSeek(double x, double contentWidth, double totalSec) {
    final clickedTime = _pxToSeconds(x, contentWidth, totalSec);
    if (clickedTime < 0 || clickedTime > totalSec) return;
    widget.controller.seekTo(
      Duration(milliseconds: (clickedTime * 1000).toInt()),
    );
  }

  void _handleTap(double x, double contentWidth, double totalSec) {
    final time = _pxToSeconds(x, contentWidth, totalSec);
    int? selectedIndex;
    if (time >= 0 && time <= totalSec) {
      for (final fragment in widget.state.fragments) {
        if (!fragment.isComment &&
            fragment.start >= 0 &&
            time >= fragment.start &&
            time < fragment.end) {
          selectedIndex = fragment.index;
          break;
        }
      }
    }
    widget.controller.selectFragment(selectedIndex);
    _handleSeek(x, contentWidth, totalSec);
  }

  void _handleDoubleTap(double x, double contentWidth, double totalSec) {
    for (final f in widget.state.fragments) {
      if (f.start < 0) continue;
      final fragStartPx = (f.start / totalSec) * contentWidth + _hPadding;
      final fragEndPx = (f.end / totalSec) * contentWidth + _hPadding;
      if (x >= fragStartPx && x <= fragEndPx) {
        widget.controller.toggleFragmentPin(f.index);
        return;
      }
    }
  }

  void _handleRightClick(double x, double contentWidth, double totalSec) {
    final time = _pxToSeconds(x, contentWidth, totalSec);
    final double thresholdSeconds =
        (_hoverThresholdPx / contentWidth) * totalSec;

    for (var f in widget.state.fragments) {
      if (f.start < 0) continue;
      if ((f.start - time).abs() < thresholdSeconds) {
        widget.controller.clearFragmentTiming(f.index);
        return;
      }
    }
  }

  void _handleDragStart(double x, double contentWidth, double totalSec) {
    final time = _pxToSeconds(x, contentWidth, totalSec);
    final pixelsPerSecond = contentWidth / totalSec;
    final thresholdSec = 15.0 / pixelsPerSecond;

    for (var f in widget.state.fragments) {
      if (f.start < 0) continue;

      if ((f.start - time).abs() < thresholdSec) {
        setState(() {
          _dragIndex = f.index;
          _dragStart = true;
        });
        return;
      }
      if ((f.end - time).abs() < thresholdSec) {
        setState(() {
          _dragIndex = f.index;
          _dragStart = false;
        });
        return;
      }
    }
    setState(() {
      _createStart = time.clamp(0.0, totalSec);
      _createEnd = _createStart;
    });
  }

  void _handleDragUpdate(double x, double contentWidth, double totalSec) {
    if (_dragIndex == null) return;
    final time = _pxToSeconds(x, contentWidth, totalSec).clamp(0.0, totalSec);
    final frag = widget.state.fragments.firstWhere(
      (f) => f.index == _dragIndex,
    );

    if (_dragStart) {
      widget.controller.updateFragment(_dragIndex!, time, frag.end);
    } else {
      widget.controller.updateFragment(_dragIndex!, frag.start, time);
    }
  }

  double _pxToSeconds(double x, double contentWidth, double totalSeconds) {
    final effectiveX = x - _hPadding;
    final pct = effectiveX / contentWidth;
    return (pct * totalSeconds);
  }
}
