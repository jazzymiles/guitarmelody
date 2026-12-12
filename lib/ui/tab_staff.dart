import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../l10n/app_strings.dart';
import '../models/chord_diagram.dart';
import '../models/tab_score.dart';
import 'fretboard.dart';
import 'palette.dart';

export 'fretboard.dart';

const _minimumEventSpacing = 34.0;
const _playheadAnchorRatio = 0.24;

double _measureDuration(List<TabEvent> events, double measureQuarterBeats) =>
    math.max(
      measureQuarterBeats,
      events.last.beat + events.last.duration - events.first.beat,
    );

int _coincidentEvents(List<TabEvent> events, [int? throughIndex]) {
  var count = 0;
  for (var i = 1; i <= (throughIndex ?? events.length - 1); i++) {
    if (events[i].beat == events[i - 1].beat) count++;
  }
  return count;
}

double _minimumBarWidth(List<TabEvent> events, double measureQuarterBeats) {
  if (events.isEmpty) return 164;
  var shortestGap = double.infinity;
  for (var i = 1; i < events.length; i++) {
    final gap = events[i].beat - events[i - 1].beat;
    if (gap > 0) shortestGap = math.min(shortestGap, gap);
  }
  final timedWidth = shortestGap.isFinite
      ? _measureDuration(events, measureQuarterBeats) /
            shortestGap *
            _minimumEventSpacing
      : 0.0;
  return math.max(
    164,
    38 + timedWidth + _coincidentEvents(events) * _minimumEventSpacing,
  );
}

class _TimelineGeometry {
  _TimelineGeometry(this.score, double viewportWidth) {
    final totalBars = score.measureCount.clamp(1, 50000);
    final defaultBarW = math.max(176.0, (viewportWidth - 96) / 3.6);
    leadIn = math.max(64.0, viewportWidth * _playheadAnchorRatio);

    final byMeasure = <int, List<TabEvent>>{};
    for (var i = 0; i < score.events.length; i++) {
      byMeasure
          .putIfAbsent(score.events[i].measure, () => [])
          .add(score.events[i]);
    }

    var cursorX = leadIn;
    barLeft = List<double>.filled(totalBars + 1, cursorX);
    barWidths = List<double>.filled(totalBars, defaultBarW);
    for (var m = 1; m <= totalBars; m++) {
      barLeft[m - 1] = cursorX;
      final events = byMeasure[m] ?? const <TabEvent>[];
      final w = math.max(
        defaultBarW,
        _minimumBarWidth(events, score.measureQuarterBeats),
      );
      barWidths[m - 1] = w;
      cursorX += w;
    }
    barLeft[totalBars] = cursorX;

    eventPositions = List<double>.filled(score.events.length, leadIn);
    for (var i = 0; i < score.events.length; i++) {
      final event = score.events[i];
      final m = event.measure.clamp(1, totalBars);
      final events = byMeasure[m] ?? <TabEvent>[event];
      final firstBeat = events.first.beat;
      final duration = _measureDuration(events, score.measureQuarterBeats);
      final duplicateWidth = _coincidentEvents(events) * _minimumEventSpacing;
      final localIdx = events.indexOf(event);
      final duplicateOffset =
          (localIdx > 0 ? _coincidentEvents(events, localIdx) : 0) *
          _minimumEventSpacing;
      final bw = barWidths[m - 1];
      final usable = math.max(24.0, bw - 38 - duplicateWidth);
      eventPositions[i] =
          barLeft[m - 1] +
          24 +
          ((event.beat - firstBeat) / duration).clamp(0.0, 1.0) * usable +
          duplicateOffset;
    }

    final lastAnchorX = eventPositions.isEmpty ? cursorX : eventPositions.last;
    totalWidth = math.max(
      cursorX + 56.0,
      lastAnchorX + viewportWidth * (1.0 - _playheadAnchorRatio),
    );
    tailOut = totalWidth - cursorX;
  }

  final TabScore score;
  late final double leadIn;
  late final double tailOut;
  late final double totalWidth;
  late final List<double> barLeft;
  late final List<double> barWidths;
  late final List<double> eventPositions;

  double eventX(int index) => eventPositions.isEmpty
      ? leadIn
      : eventPositions[index.clamp(0, eventPositions.length - 1)];

  int closestEventIndex(double worldX) {
    if (eventPositions.isEmpty) return 0;
    var bestIdx = 0;
    var bestDist = (eventPositions[0] - worldX).abs();
    for (var i = 1; i < eventPositions.length; i++) {
      final d = (eventPositions[i] - worldX).abs();
      if (d < bestDist) {
        bestDist = d;
        bestIdx = i;
      }
    }
    return bestIdx;
  }
}

class _ScrollbarMetrics {
  const _ScrollbarMetrics({
    required this.railTop,
    required this.hitTop,
    required this.trackLeft,
    required this.trackRight,
    required this.trackTop,
    required this.trackHeight,
    required this.thumbLeft,
    required this.thumbWidth,
    required this.maxScroll,
  });

  factory _ScrollbarMetrics.compute({
    required _TimelineGeometry geo,
    required double viewportWidth,
    required double canvasHeight,
    required double scrollOffset,
    required bool emphasized,
  }) {
    const railHeight = 22.0;
    final railTop = math.max(0.0, canvasHeight - railHeight);
    final hitTop = math.max(0.0, canvasHeight - 26.0);
    final trackHeight = emphasized ? 13.0 : 11.0;
    final trackTop = railTop + (railHeight - trackHeight) / 2;
    final trackLeft = _TabRibbonPainter.leftGutter + 8.0;
    final trackRight = math.max(trackLeft + 48.0, viewportWidth - 12.0);
    final trackWidth = trackRight - trackLeft;
    final maxScroll = math.max(0.0, geo.totalWidth - viewportWidth);

    final double thumbWidth;
    final double thumbLeft;
    if (maxScroll <= 0.5) {
      thumbWidth = trackWidth;
      thumbLeft = trackLeft;
    } else {
      final minThumb = math.min(64.0, trackWidth * 0.4);
      thumbWidth = (viewportWidth / geo.totalWidth * trackWidth).clamp(
        minThumb,
        trackWidth,
      );
      final travel = math.max(0.0, trackWidth - thumbWidth);
      final ratio = (scrollOffset / maxScroll).clamp(0.0, 1.0);
      thumbLeft = trackLeft + ratio * travel;
    }

    return _ScrollbarMetrics(
      railTop: railTop,
      hitTop: hitTop,
      trackLeft: trackLeft,
      trackRight: trackRight,
      trackTop: trackTop,
      trackHeight: trackHeight,
      thumbLeft: thumbLeft,
      thumbWidth: thumbWidth,
      maxScroll: maxScroll,
    );
  }

  final double railTop;
  final double hitTop;
  final double trackLeft;
  final double trackRight;
  final double trackTop;
  final double trackHeight;
  final double thumbLeft;
  final double thumbWidth;
  final double maxScroll;

  double get trackWidth => trackRight - trackLeft;
  double get thumbTravel => math.max(0.0, trackWidth - thumbWidth);
  bool get isScrollable => maxScroll > 0.5 && trackWidth > 40;

  Rect get trackRect =>
      Rect.fromLTWH(trackLeft, trackTop, trackWidth, trackHeight);
  Rect get thumbRect =>
      Rect.fromLTWH(thumbLeft, trackTop, thumbWidth, trackHeight);

  bool containsHit(Offset pos) =>
      pos.dy >= hitTop && pos.dx >= trackLeft - 10 && pos.dx <= trackRight + 10;

  bool containsThumb(Offset pos) =>
      containsHit(pos) &&
      pos.dx >= thumbLeft - 4 &&
      pos.dx <= thumbLeft + thumbWidth + 4;

  double scrollOffsetForThumbLeft(double desiredThumbLeft) {
    if (!isScrollable || thumbTravel <= 0.5) return 0.0;
    final ratio = ((desiredThumbLeft - trackLeft) / thumbTravel).clamp(
      0.0,
      1.0,
    );
    return ratio * maxScroll;
  }
}

enum _DragInteraction {
  none,
  panTab,
  panScrollbar,
  dragLoopStart,
  dragLoopEnd,
  createLoop,
}

class TabStaff extends StatefulWidget {
  const TabStaff({
    super.key,
    required this.score,
    required this.index,
    required this.accent,
    required this.onSeek,
    this.loop = false,
    this.loopStart = 0,
    this.loopEnd = 0,
    this.onLoopChanged,
    this.matched = const {},
    this.matchedIndices,
    this.showProgress = false,
    this.showChordHighlights = true,
    this.height = 234,
  });

  final TabScore score;
  final int index;
  final Color accent;
  final ValueChanged<int> onSeek;
  final bool loop;
  final int loopStart;
  final int loopEnd;
  final void Function(bool enabled, {int? start, int? end})? onLoopChanged;
  final Set<int> matched;
  final Set<int>? matchedIndices;
  final bool showProgress;
  final bool showChordHighlights;
  final double height;

  @override
  State<TabStaff> createState() => _TabStaffState();
}

class _TabStaffState extends State<TabStaff>
    with SingleTickerProviderStateMixin {
  late final AnimationController _glide;
  double _scrollOffset = 0.0;
  double _glideFrom = 0.0;
  double _glideTo = 0.0;

  String? _trackedScoreId;
  double _lastViewportWidth = 800;
  _TimelineGeometry? _cachedGeometry;

  _DragInteraction _dragMode = _DragInteraction.none;
  Offset? _pointerDownLocalPos;
  int _pointerButtons = 0;
  bool _pointerStartedInScrollbar = false;
  double _scrollbarGrabOffset = 0.0;
  double _panStartScroll = 0.0;
  double _panStartLocalX = 0.0;
  int _loopAnchorIndex = 0;
  Offset _lastDragLocalPos = Offset.zero;
  Offset? _hoverPos;
  Timer? _edgeScrollTimer;

  @override
  void initState() {
    super.initState();
    _glide =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 200),
        )..addListener(() {
          final t = Curves.easeOutCubic.transform(_glide.value);
          setState(() {
            _scrollOffset = _glideFrom + (_glideTo - _glideFrom) * t;
          });
        });
  }

  @override
  void didUpdateWidget(covariant TabStaff oldWidget) {
    super.didUpdateWidget(oldWidget);
    final score = widget.score;
    final scoreChanged =
        oldWidget.score.id != score.id ||
        oldWidget.score.selectedTrackIndex != score.selectedTrackIndex;
    if (scoreChanged || !identical(oldWidget.score, score)) {
      _cachedGeometry = _TimelineGeometry(score, _lastViewportWidth);
    }
    if (scoreChanged || oldWidget.index != widget.index) {
      _trackedScoreId = score.id;
      if (_dragMode == _DragInteraction.none && _cachedGeometry != null) {
        final target = _targetScrollForIndex(
          _cachedGeometry!,
          widget.index,
          _lastViewportWidth,
        );
        _animateScrollTo(target, immediate: scoreChanged);
      }
    }
  }

  @override
  void dispose() {
    _edgeScrollTimer?.cancel();
    _glide.dispose();
    super.dispose();
  }

  double _maxScroll(_TimelineGeometry geo, double viewportWidth) =>
      math.max(0.0, geo.totalWidth - viewportWidth);

  double _targetScrollForIndex(
    _TimelineGeometry geo,
    int targetIdx,
    double viewportWidth,
  ) {
    final anchor = viewportWidth * _playheadAnchorRatio;
    return (geo.eventX(targetIdx) - anchor).clamp(
      0.0,
      _maxScroll(geo, viewportWidth),
    );
  }

  void _animateScrollTo(double nextOffset, {bool immediate = false}) {
    if (immediate || (nextOffset - _scrollOffset).abs() < 1.5) {
      _glide.stop();
      _scrollOffset = nextOffset;
      return;
    }
    _glideFrom = _scrollOffset;
    _glideTo = nextOffset;
    _glide.forward(from: 0.0);
  }

  (double, double)? _loopHandleWorldBounds(_TimelineGeometry geo) {
    if (!widget.loop || widget.score.events.isEmpty) return null;
    final s = widget.loopStart.clamp(0, widget.score.events.length - 1);
    final e = widget.loopEnd.clamp(s, widget.score.events.length - 1);
    final leftX = geo.eventX(s) - 18;
    final rightX = geo.eventX(e) + 18;
    return (leftX, math.max(leftX + 28, rightX));
  }

  void _applyLoopDragAt(
    double localX,
    _TimelineGeometry geo,
    double viewportWidth,
  ) {
    final cb = widget.onLoopChanged;
    if (cb == null || widget.score.events.isEmpty) return;
    final worldX = _scrollOffset + localX.clamp(0.0, viewportWidth);
    final hovered = geo.closestEventIndex(worldX);

    switch (_dragMode) {
      case _DragInteraction.dragLoopStart:
        final end = widget.loopEnd.clamp(0, widget.score.events.length - 1);
        final nextStart = math.min(hovered, end);
        cb(true, start: nextStart, end: end);
      case _DragInteraction.dragLoopEnd:
        final start = widget.loopStart.clamp(0, widget.score.events.length - 1);
        final nextEnd = math.max(hovered, start);
        cb(true, start: start, end: nextEnd);
      case _DragInteraction.createLoop:
        final s = math.min(_loopAnchorIndex, hovered);
        final e = math.max(_loopAnchorIndex, hovered);
        cb(true, start: s, end: e);
      case _DragInteraction.panTab:
      case _DragInteraction.panScrollbar:
      case _DragInteraction.none:
        break;
    }
  }

  void _updateEdgeAutoScroll(_TimelineGeometry geo, double viewportWidth) {
    final isLoopDrag =
        _dragMode == _DragInteraction.dragLoopStart ||
        _dragMode == _DragInteraction.dragLoopEnd ||
        _dragMode == _DragInteraction.createLoop;
    if (!isLoopDrag) {
      _edgeScrollTimer?.cancel();
      _edgeScrollTimer = null;
      return;
    }
    const edgeZone = 48.0;
    final dx = _lastDragLocalPos.dx;
    if (dx < edgeZone || dx > viewportWidth - edgeZone) {
      _edgeScrollTimer ??= Timer.periodic(const Duration(milliseconds: 16), (
        _,
      ) {
        if (!mounted) return;
        final curDx = _lastDragLocalPos.dx;
        var velocity = 0.0;
        if (curDx < edgeZone) {
          velocity = -((edgeZone - curDx) / edgeZone).clamp(0.2, 1.5) * 14.0;
        } else if (curDx > _lastViewportWidth - edgeZone) {
          velocity =
              ((curDx - (_lastViewportWidth - edgeZone)) / edgeZone).clamp(
                0.2,
                1.5,
              ) *
              14.0;
        }
        if (velocity == 0.0) return;
        final g = _cachedGeometry;
        if (g == null) return;
        final next = (_scrollOffset + velocity).clamp(
          0.0,
          _maxScroll(g, _lastViewportWidth),
        );
        if ((next - _scrollOffset).abs() > 0.2) {
          setState(() {
            _scrollOffset = next;
          });
          _applyLoopDragAt(curDx, g, _lastViewportWidth);
        }
      });
    } else {
      _edgeScrollTimer?.cancel();
      _edgeScrollTimer = null;
    }
  }

  void _beginHorizontalDragIfReady(
    Offset currentPos,
    _TimelineGeometry geo,
    double viewportWidth,
    double canvasHeight,
  ) {
    if (_dragMode != _DragInteraction.none || _pointerStartedInScrollbar) {
      return;
    }
    final origin = _pointerDownLocalPos ?? currentPos;
    final dx = currentPos.dx - origin.dx;
    final dy = currentPos.dy - origin.dy;
    if (dx.abs() < 3.0 || dx.abs() < dy.abs()) return;

    _glide.stop();

    // Secondary/middle mouse button or Option-drag pans the tablature.
    final altPressed =
        (_pointerButtons & (kSecondaryMouseButton | kMiddleMouseButton)) != 0;
    if (altPressed ||
        widget.onLoopChanged == null ||
        widget.score.events.isEmpty) {
      _dragMode = _DragInteraction.panTab;
      _panStartScroll = _scrollOffset;
      _panStartLocalX = origin.dx;
      return;
    }

    // Grabbing existing A or B loop boundary handles anywhere along their vertical line.
    final bounds = _loopHandleWorldBounds(geo);
    if (bounds != null && origin.dy < canvasHeight - 26) {
      final aScreenX = bounds.$1 - _scrollOffset;
      final bScreenX = bounds.$2 - _scrollOffset;
      if ((origin.dx - aScreenX).abs() <= 14) {
        _dragMode = _DragInteraction.dragLoopStart;
        _applyLoopDragAt(currentPos.dx, geo, viewportWidth);
        return;
      }
      if ((origin.dx - bScreenX).abs() <= 14) {
        _dragMode = _DragInteraction.dragLoopEnd;
        _applyLoopDragAt(currentPos.dx, geo, viewportWidth);
        return;
      }
    }

    // Dragging horizontally directly in the tablature draws an A–B loop!
    _dragMode = _DragInteraction.createLoop;
    _loopAnchorIndex = geo.closestEventIndex(
      _scrollOffset + origin.dx.clamp(44.0, viewportWidth),
    );
    _applyLoopDragAt(currentPos.dx, geo, viewportWidth);
  }

  @override
  Widget build(BuildContext context) {
    final colors = StudioColors(context);
    final score = widget.score;
    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 800.0;
        final widthChanged = (_lastViewportWidth - viewportWidth).abs() > 0.5;
        if (_cachedGeometry == null ||
            !identical(_cachedGeometry!.score, score) ||
            widthChanged) {
          _cachedGeometry = _TimelineGeometry(score, viewportWidth);
          _lastViewportWidth = viewportWidth;
        }
        final geo = _cachedGeometry!;

        if (_trackedScoreId == null) {
          _trackedScoreId = score.id;
          _scrollOffset = _targetScrollForIndex(
            geo,
            widget.index,
            viewportWidth,
          );
        } else if (widthChanged &&
            _dragMode == _DragInteraction.none &&
            !_glide.isAnimating) {
          _scrollOffset = _targetScrollForIndex(
            geo,
            widget.index,
            viewportWidth,
          );
        } else {
          _scrollOffset = _scrollOffset.clamp(
            0.0,
            _maxScroll(geo, viewportWidth),
          );
        }

        final noteScale = MediaQuery.textScalerOf(
          context,
        ).scale(1.0).clamp(1.0, 1.42);
        final scaledHeight = widget.height * (0.85 + 0.15 * noteScale);

        final baseScrollbar = _ScrollbarMetrics.compute(
          geo: geo,
          viewportWidth: viewportWidth,
          canvasHeight: scaledHeight,
          scrollOffset: _scrollOffset,
          emphasized: false,
        );
        final isDraggingScrollbar = _dragMode == _DragInteraction.panScrollbar;
        final isHoveringScrollbar =
            _hoverPos != null && baseScrollbar.containsHit(_hoverPos!);
        final scrollbar = _ScrollbarMetrics.compute(
          geo: geo,
          viewportWidth: viewportWidth,
          canvasHeight: scaledHeight,
          scrollOffset: _scrollOffset,
          emphasized: isDraggingScrollbar || isHoveringScrollbar,
        );

        final loopBounds = _loopHandleWorldBounds(geo);
        var hoverCursor = SystemMouseCursors.basic;
        if (isDraggingScrollbar) {
          hoverCursor = SystemMouseCursors.grabbing;
        } else if (_hoverPos != null && scrollbar.containsHit(_hoverPos!)) {
          hoverCursor = scrollbar.isScrollable
              ? (scrollbar.containsThumb(_hoverPos!)
                    ? SystemMouseCursors.grab
                    : SystemMouseCursors.click)
              : SystemMouseCursors.basic;
        } else if (_hoverPos != null && loopBounds != null) {
          final aScreenX = loopBounds.$1 - _scrollOffset;
          final bScreenX = loopBounds.$2 - _scrollOffset;
          if ((_hoverPos!.dx - aScreenX).abs() <= 12 ||
              (_hoverPos!.dx - bScreenX).abs() <= 12) {
            hoverCursor = SystemMouseCursors.resizeLeftRight;
          }
        }

        final painter = _TabRibbonPainter(
          score: score,
          english: context.isEnglish,
          geo: geo,
          scrollOffset: _scrollOffset,
          viewportWidth: viewportWidth,
          index: widget.index,
          colors: colors,
          accent: widget.accent,
          onSeek: widget.onSeek,
          loop: widget.loop,
          loopBounds: loopBounds,
          matched: widget.matched,
          matchedIndices: widget.matchedIndices,
          showProgress: widget.showProgress,
          showChordHighlights: widget.showChordHighlights,
          scrollbar: scrollbar,
          scrollbarHovered: isHoveringScrollbar,
          scrollbarDragging: isDraggingScrollbar,
          noteScale: noteScale,
        );

        return MouseRegion(
          cursor: hoverCursor,
          onHover: (e) {
            final next = e.localPosition;
            final prevInBar =
                _hoverPos != null && baseScrollbar.containsHit(_hoverPos!);
            final nextInBar = baseScrollbar.containsHit(next);
            if (_hoverPos == null ||
                prevInBar != nextInBar ||
                (_hoverPos! - next).distance > 2) {
              setState(() => _hoverPos = next);
            }
          },
          onExit: (_) => setState(() => _hoverPos = null),
          child: Listener(
            onPointerDown: (event) {
              final pos = event.localPosition;
              _pointerDownLocalPos = pos;
              _pointerButtons = event.buttons;
              _pointerStartedInScrollbar = scrollbar.containsHit(pos);
              if (_pointerStartedInScrollbar &&
                  (event.buttons == 0 ||
                      (event.buttons & kPrimaryMouseButton) != 0)) {
                _glide.stop();
                if (scrollbar.isScrollable) {
                  setState(() {
                    _dragMode = _DragInteraction.panScrollbar;
                    if (scrollbar.containsThumb(pos)) {
                      _scrollbarGrabOffset = pos.dx - scrollbar.thumbLeft;
                    } else {
                      _scrollbarGrabOffset = scrollbar.thumbWidth / 2;
                      _scrollOffset = scrollbar.scrollOffsetForThumbLeft(
                        pos.dx - _scrollbarGrabOffset,
                      );
                    }
                  });
                }
              }
            },
            onPointerMove: (event) {
              if (_dragMode == _DragInteraction.panScrollbar) {
                final activeBar = _ScrollbarMetrics.compute(
                  geo: geo,
                  viewportWidth: viewportWidth,
                  canvasHeight: scaledHeight,
                  scrollOffset: _scrollOffset,
                  emphasized: true,
                );
                if (activeBar.isScrollable) {
                  final nextOffset = activeBar.scrollOffsetForThumbLeft(
                    event.localPosition.dx - _scrollbarGrabOffset,
                  );
                  if ((nextOffset - _scrollOffset).abs() > 0.05) {
                    setState(() {
                      _scrollOffset = nextOffset;
                    });
                  }
                }
              }
            },
            onPointerUp: (_) {
              if (_dragMode == _DragInteraction.panScrollbar) {
                setState(() {
                  _dragMode = _DragInteraction.none;
                });
              }
            },
            onPointerCancel: (_) {
              if (_dragMode == _DragInteraction.panScrollbar) {
                setState(() {
                  _dragMode = _DragInteraction.none;
                });
              }
              _pointerStartedInScrollbar = false;
            },
            onPointerSignal: (signal) {
              if (signal is PointerScrollEvent) {
                final delta = signal.scrollDelta.dx != 0
                    ? signal.scrollDelta.dx
                    : signal.scrollDelta.dy;
                if (delta != 0) {
                  _glide.stop();
                  setState(() {
                    _scrollOffset = (_scrollOffset + delta).clamp(
                      0.0,
                      _maxScroll(geo, viewportWidth),
                    );
                  });
                }
              }
            },
            child: Semantics(
              container: true,
              explicitChildNodes: true,
              label: context.tr(
                'Табулатура. Перетаскивайте мышкой для выделения петли A–B.',
                'Tablature. Drag across the tab to set an A–B loop.',
              ),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (details) {
                  if (_pointerStartedInScrollbar ||
                      scrollbar.containsHit(details.localPosition)) {
                    _pointerStartedInScrollbar = false;
                    return;
                  }
                  if (score.events.isEmpty) return;
                  final pos = details.localPosition;
                  // Clicking the × badge at the right end of an active A–B bar clears loop.
                  final bounds = _loopHandleWorldBounds(geo);
                  if (bounds != null &&
                      widget.onLoopChanged != null &&
                      pos.dy <= 30) {
                    final clearScreenX = bounds.$2 - _scrollOffset + 20;
                    if ((pos.dx - clearScreenX).abs() <= 14) {
                      widget.onLoopChanged!(false);
                      return;
                    }
                  }
                  final worldX = _scrollOffset + pos.dx;
                  widget.onSeek(geo.closestEventIndex(worldX));
                },
                onHorizontalDragStart: (details) {
                  if (_pointerStartedInScrollbar ||
                      _dragMode == _DragInteraction.panScrollbar) {
                    return;
                  }
                  final pos = details.localPosition;
                  _lastDragLocalPos = pos;
                  _beginHorizontalDragIfReady(
                    pos,
                    geo,
                    viewportWidth,
                    scaledHeight,
                  );
                },
                onHorizontalDragUpdate: (details) {
                  if (_pointerStartedInScrollbar ||
                      _dragMode == _DragInteraction.panScrollbar) {
                    return;
                  }
                  final pos = details.localPosition;
                  _lastDragLocalPos = pos;
                  if (_dragMode == _DragInteraction.none) {
                    _beginHorizontalDragIfReady(
                      pos,
                      geo,
                      viewportWidth,
                      scaledHeight,
                    );
                  }
                  if (_dragMode == _DragInteraction.panTab) {
                    final dx = pos.dx - _panStartLocalX;
                    setState(() {
                      _scrollOffset = (_panStartScroll - dx).clamp(
                        0.0,
                        _maxScroll(geo, viewportWidth),
                      );
                    });
                  } else if (_dragMode != _DragInteraction.none) {
                    _applyLoopDragAt(pos.dx, geo, viewportWidth);
                    _updateEdgeAutoScroll(geo, viewportWidth);
                  }
                },
                onHorizontalDragEnd: (_) {
                  _edgeScrollTimer?.cancel();
                  _edgeScrollTimer = null;
                  if (_dragMode != _DragInteraction.panScrollbar) {
                    _dragMode = _DragInteraction.none;
                  }
                  _pointerDownLocalPos = null;
                  _pointerButtons = 0;
                  _pointerStartedInScrollbar = false;
                },
                onHorizontalDragCancel: () {
                  _edgeScrollTimer?.cancel();
                  _edgeScrollTimer = null;
                  if (_dragMode != _DragInteraction.panScrollbar) {
                    _dragMode = _DragInteraction.none;
                  }
                  _pointerDownLocalPos = null;
                  _pointerButtons = 0;
                  _pointerStartedInScrollbar = false;
                },
                child: ClipRect(
                  child: CustomPaint(
                    size: Size(viewportWidth, scaledHeight),
                    painter: painter,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TabRibbonPainter extends CustomPainter {
  _TabRibbonPainter({
    required this.score,
    required this.english,
    required this.geo,
    required this.scrollOffset,
    required this.viewportWidth,
    required this.index,
    required this.colors,
    required this.accent,
    required this.onSeek,
    required this.loop,
    required this.loopBounds,
    required this.matched,
    required this.matchedIndices,
    required this.showProgress,
    required this.showChordHighlights,
    required this.scrollbar,
    this.scrollbarHovered = false,
    this.scrollbarDragging = false,
    this.noteScale = 1.0,
  }) : matchedMask = _computeMatchedMask(
         score: score,
         index: index,
         showProgress: showProgress,
         matched: matched,
         matchedIndices: matchedIndices,
       );

  final TabScore score;
  final bool english;
  final _TimelineGeometry geo;
  final double scrollOffset;
  final double viewportWidth;
  final int index;
  final StudioColors colors;
  final Color accent;
  final ValueChanged<int> onSeek;
  final bool loop;
  final (double, double)? loopBounds;
  final Set<int> matched;
  final Set<int>? matchedIndices;
  final bool showProgress;
  final bool showChordHighlights;
  final _ScrollbarMetrics scrollbar;
  final bool scrollbarHovered;
  final bool scrollbarDragging;
  final double noteScale;
  final int matchedMask;

  static const leftGutter = 44.0;
  static const rulerHeight = 26.0;
  static const chordLaneY = 36.0;
  static const topStringY = 54.0;
  static const stringGap = 22.0;

  static int _computeMatchedMask({
    required TabScore score,
    required int index,
    required bool showProgress,
    required Set<int> matched,
    required Set<int>? matchedIndices,
  }) {
    if (!showProgress || index < 0 || index >= score.events.length) return 0;
    final event = score.events[index];
    var mask = 0;
    for (var i = 0; i < event.notes.length && i < 30; i++) {
      if (event.isNoteMatched(
        i,
        matchedMidis: matched,
        matchedIndices: matchedIndices,
      )) {
        mask |= 1 << i;
      }
    }
    return mask;
  }

  bool _isNoteMatched(int noteIdx) =>
      showProgress && noteIdx < 30 && (matchedMask & (1 << noteIdx)) != 0;

  void _label(
    Canvas canvas,
    String text,
    Offset center,
    Color color, {
    double size = 12,
    bool bold = false,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: '.AppleSystemUIFont',
          color: color,
          fontSize: size * noteScale,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
          fontFeatures: tabularFigures,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      center - Offset(painter.width / 2, painter.height / 2),
    );
  }

  void _drawStrokeIndicator(
    Canvas canvas,
    double screenX,
    TabEvent event,
    bool isActive,
  ) {
    final stroke = event.stroke;
    if (event.notes.isEmpty || stroke == StrokeKind.none) return;
    final bottomY = topStringY + 5 * stringGap + 21.5;
    if (event.suggestedStroke) {
      _label(
        canvas,
        '*',
        Offset(screenX + 8, bottomY - 2),
        colors.muted,
        size: 10,
      );
    }

    if (event.notes.length >= 2 && stroke != StrokeKind.arpeggio) {
      // Bold, unmistakable vector strum arrow (Бой ↓ / ↑)
      final arrowColor = isActive
          ? colors.accentText(accent)
          : colors.muted.withValues(alpha: 0.85);
      final paint = Paint()
        ..color = arrowColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.65
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      final top = bottomY - 5.5;
      final bot = bottomY + 5.5;
      canvas.drawLine(Offset(screenX, top), Offset(screenX, bot), paint);
      final head = Path();
      if (stroke == StrokeKind.up) {
        head
          ..moveTo(screenX - 3.6, top + 3.8)
          ..lineTo(screenX, top)
          ..lineTo(screenX + 3.6, top + 3.8);
      } else {
        head
          ..moveTo(screenX - 3.6, bot - 3.8)
          ..lineTo(screenX, bot)
          ..lineTo(screenX + 3.6, bot - 3.8);
      }
      canvas.drawPath(head, paint);
    } else if (stroke == StrokeKind.arpeggio) {
      final wavePaint = Paint()
        ..color = isActive ? colors.accentText(accent) : colors.muted
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round;
      final wave = Path()
        ..moveTo(screenX - 2, bottomY - 5)
        ..quadraticBezierTo(screenX + 2.5, bottomY - 2.5, screenX, bottomY)
        ..quadraticBezierTo(
          screenX - 2.5,
          bottomY + 2.5,
          screenX + 2,
          bottomY + 5,
        );
      canvas.drawPath(wave, wavePaint);
    } else {
      // Crisp vector picking cue: staple (П) for down-pick, wedge (V) for up-pick
      final pickPaint = Paint()
        ..color = colors.muted.withValues(alpha: isActive ? 0.9 : 0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.35
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      final p = Path();
      if (stroke == StrokeKind.up) {
        p
          ..moveTo(screenX - 3.2, bottomY - 3.0)
          ..lineTo(screenX, bottomY + 3.2)
          ..lineTo(screenX + 3.2, bottomY - 3.0);
      } else {
        p
          ..moveTo(screenX - 3.2, bottomY + 3.0)
          ..lineTo(screenX - 3.2, bottomY - 3.0)
          ..lineTo(screenX + 3.2, bottomY - 3.0)
          ..lineTo(screenX + 3.2, bottomY + 3.0);
      }
      canvas.drawPath(p, pickPaint);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final staffBottom = topStringY + 5 * stringGap;

    // 1. Top interactive A–B Loop & Measure Ruler background
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, rulerHeight),
      Paint()..color = colors.surfaceSubtle.withValues(alpha: 0.65),
    );
    canvas.drawLine(
      Offset(0, rulerHeight),
      Offset(size.width, rulerHeight),
      Paint()..color = colors.line,
    );

    // 2. Active A–B Loop region & draggable handles [A] and [B]
    if (loop && loopBounds != null) {
      final aScreen = loopBounds!.$1 - scrollOffset;
      final bScreen = loopBounds!.$2 - scrollOffset;
      final clampedLeft = aScreen.clamp(leftGutter, size.width);
      final clampedRight = bScreen.clamp(leftGutter, size.width);
      if (clampedRight > clampedLeft) {
        canvas.drawRect(
          Rect.fromLTWH(
            clampedLeft,
            0,
            clampedRight - clampedLeft,
            staffBottom + 16,
          ),
          Paint()..color = accent.withValues(alpha: colors.dark ? 0.09 : 0.06),
        );
        canvas.drawRect(
          Rect.fromLTWH(
            clampedLeft,
            0,
            clampedRight - clampedLeft,
            rulerHeight,
          ),
          Paint()..color = accent.withValues(alpha: colors.dark ? 0.24 : 0.16),
        );
      }

      void drawHandle(double hx, String tag) {
        if (hx < leftGutter - 16 || hx > size.width + 16) return;
        canvas.drawLine(
          Offset(hx, 0),
          Offset(hx, staffBottom + 14),
          Paint()
            ..color = accent
            ..strokeWidth = 2,
        );
        final flagRect = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(hx, 13), width: 20, height: 18),
          const Radius.circular(5),
        );
        canvas.drawRRect(flagRect, Paint()..color = accent);
        _label(
          canvas,
          tag,
          Offset(hx, 13),
          readableForeground(accent),
          size: 10.5,
          bold: true,
        );
      }

      drawHandle(aScreen, 'A');
      drawHandle(bScreen, 'B');
      if (bScreen + 20 < size.width - 6 && bScreen > leftGutter) {
        _label(
          canvas,
          '×',
          Offset(bScreen + 20, 13),
          colors.muted,
          size: 12,
          bold: true,
        );
      }
    }

    // 3. Horizontal 6 guitar string lines (WCAG >= 3:1 musical grid contrast)
    for (var s = 0; s < 6; s++) {
      final y = topStringY + s * stringGap;
      canvas.drawLine(
        Offset(leftGutter, y),
        Offset(size.width, y),
        Paint()
          ..color = colors.staffLine
          ..strokeWidth = .95 + s * .14,
      );
    }

    // 4. Measure barlines & numbers in visible window
    final visibleMinWorld = scrollOffset - 80;
    final visibleMaxWorld = scrollOffset + viewportWidth + 80;
    final aScreenPos = loop && loopBounds != null
        ? loopBounds!.$1 - scrollOffset
        : null;
    final bScreenPos = loop && loopBounds != null
        ? loopBounds!.$2 - scrollOffset
        : null;
    for (var b = 0; b < geo.barLeft.length; b++) {
      final worldBarX = geo.barLeft[b];
      if (worldBarX < visibleMinWorld || worldBarX > visibleMaxWorld) continue;
      final sx = worldBarX - scrollOffset;
      if (sx >= leftGutter - 2) {
        canvas.drawLine(
          Offset(sx, topStringY - 4),
          Offset(sx, staffBottom + 4),
          Paint()
            ..color = colors.staffLine
            ..strokeWidth = 1.15,
        );
        if (b < geo.barWidths.length) {
          final labelX = sx + 14;
          final blockedByHandle =
              (aScreenPos != null && (labelX - aScreenPos).abs() < 22) ||
              (bScreenPos != null && (labelX - bScreenPos).abs() < 28);
          if (!blockedByHandle) {
            _label(
              canvas,
              '${b + 1}'.padLeft(2, '0'),
              Offset(labelX, 13),
              colors.muted,
              size: 10.5,
              bold: true,
            );
          }
        }
      }
    }

    // 5. Events: unobtrusive chord highlights, playhead cursor, fret digits, and stroke arrows
    String? resolveChord(TabEvent ev) =>
        ev.chordName ??
        (ev.notes.length >= 3 ? ChordAnalyzer.inferChordName(ev.notes) : null);

    for (var i = 0; i < score.events.length; i++) {
      final worldX = geo.eventX(i);
      if (worldX < visibleMinWorld || worldX > visibleMaxWorld) continue;
      final x = worldX - scrollOffset;
      if (x < leftGutter - 14) continue;

      final event = score.events[i];
      final isActive = i == index;
      final isChord = event.notes.length >= 2;

      // Unobtrusive toggleable chord highlight & chord symbol (shown at chord changes / bar starts)
      if (showChordHighlights) {
        if (isChord && !isActive) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(x - 13, topStringY - 12, 26, stringGap * 5 + 24),
              const Radius.circular(7),
            ),
            Paint()
              ..color = colors.ink.withValues(
                alpha: colors.dark ? 0.045 : 0.03,
              ),
          );
        }
        final chordLabel = resolveChord(event);
        final prevEvent = i > 0 ? score.events[i - 1] : null;
        final prevChord = prevEvent != null ? resolveChord(prevEvent) : null;
        final isNewChordOrMeasure =
            prevEvent == null ||
            prevEvent.measure != event.measure ||
            prevChord != chordLabel;
        if (chordLabel != null &&
            chordLabel.isNotEmpty &&
            (isNewChordOrMeasure || isActive)) {
          _label(
            canvas,
            chordLabel,
            Offset(x, chordLaneY),
            isActive
                ? colors.accentText(accent)
                : colors.muted.withValues(alpha: 0.88),
            size: 10.5,
            bold: true,
          );
        }
      }

      // Active playhead column highlight
      if (isActive) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x - 15, topStringY - 15, 30, stringGap * 5 + 30),
            const Radius.circular(9),
          ),
          Paint()..color = accent.withValues(alpha: colors.dark ? .18 : .13),
        );
        canvas.drawLine(
          Offset(x, rulerHeight),
          Offset(x, topStringY - 15),
          Paint()
            ..color = accent.withValues(alpha: 0.65)
            ..strokeWidth = 1.5,
        );
      }

      // Vertical connector stem on chords so simultaneous notes read as one block
      if (event.notes.length >= 2) {
        final strings = event.notes.map((n) => n.string);
        final minS = strings.reduce(math.min);
        final maxS = strings.reduce(math.max);
        canvas.drawLine(
          Offset(x, topStringY + (minS - 1) * stringGap),
          Offset(x, topStringY + (maxS - 1) * stringGap),
          Paint()
            ..color = isActive ? accent.withValues(alpha: 0.55) : colors.line
            ..strokeWidth = 1.4,
        );
      }

      if (event.notes.isEmpty) {
        _label(
          canvas,
          '–',
          Offset(x, topStringY + 2.5 * stringGap),
          colors.muted,
          size: 18,
        );
      }

      for (var nIdx = 0; nIdx < event.notes.length; nIdx++) {
        final note = event.notes[nIdx];
        final y = topStringY + (note.string - 1) * stringGap;
        final isNoteDone = isActive && _isNoteMatched(nIdx);
        final badgeColor = isNoteDone
            ? colors.success
            : isActive
            ? accent
            : colors.paper;
        final textColor = isNoteDone
            ? readableForeground(colors.success)
            : isActive
            ? readableForeground(accent)
            : i < index
            ? colors.muted
            : colors.ink;

        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(x, y), width: 23, height: 22),
            const Radius.circular(6),
          ),
          Paint()..color = badgeColor,
        );
        _label(
          canvas,
          '${note.fret}',
          Offset(x, y),
          textColor,
          bold: i >= index,
          size: 14.5,
        );
      }

      _drawStrokeIndicator(canvas, x, event, isActive);
    }

    // 6. Pinned left tuning gutter mask so scrolling notes never bleed over E4..E2 labels
    canvas.drawRect(
      Rect.fromLTWH(
        0,
        rulerHeight + 1,
        leftGutter - 2,
        size.height - rulerHeight,
      ),
      Paint()..color = colors.paper,
    );
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, leftGutter - 2, rulerHeight),
      Paint()..color = colors.surfaceSubtle.withValues(alpha: 0.85),
    );
    _label(
      canvas,
      'A–B',
      const Offset(leftGutter / 2, 13),
      loop ? colors.accentText(accent) : colors.muted,
      size: 9.5,
      bold: true,
    );
    for (var s = 0; s < 6; s++) {
      _label(
        canvas,
        midiNoteName(score.tuning[s]),
        Offset(leftGutter / 2, topStringY + s * stringGap),
        colors.muted,
        size: 10,
      );
    }

    // 7. Always-visible, full-width horizontal tablature scrollbar rail
    if (scrollbar.trackWidth > 40) {
      canvas.drawRect(
        Rect.fromLTWH(
          0,
          scrollbar.railTop,
          size.width,
          size.height - scrollbar.railTop,
        ),
        Paint()
          ..color = colors.surfaceSubtle.withValues(
            alpha: colors.dark ? 0.36 : 0.45,
          ),
      );
      canvas.drawLine(
        Offset(0, scrollbar.railTop),
        Offset(size.width, scrollbar.railTop),
        Paint()..color = colors.line.withValues(alpha: 0.75),
      );

      final trackRadius = Radius.circular(scrollbar.trackHeight / 2);
      final trackRRect = RRect.fromRectAndRadius(
        scrollbar.trackRect,
        trackRadius,
      );
      canvas.drawRRect(
        trackRRect,
        Paint()
          ..color = colors.surfaceSubtle.withValues(
            alpha: colors.dark ? 0.92 : 0.95,
          ),
      );
      canvas.drawRRect(
        trackRRect,
        Paint()
          ..color = colors.line
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0,
      );

      final thumbColor = !scrollbar.isScrollable
          ? colors.staffLine.withValues(alpha: 0.35)
          : scrollbarDragging
          ? accent
          : scrollbarHovered
          ? colors.muted
          : colors.staffLine.withValues(alpha: colors.dark ? 0.88 : 0.82);

      final thumbRRect = RRect.fromRectAndRadius(
        scrollbar.thumbRect,
        trackRadius,
      );
      canvas.drawRRect(thumbRRect, Paint()..color = thumbColor);

      if (scrollbar.isScrollable && scrollbar.thumbWidth >= 26) {
        final gripColor =
            (scrollbarDragging ? readableForeground(accent) : colors.paper)
                .withValues(alpha: scrollbarDragging ? 0.78 : 0.72);
        final gripPaint = Paint()
          ..color = gripColor
          ..strokeWidth = 1.35
          ..strokeCap = StrokeCap.round;
        final cx = scrollbar.thumbRect.center.dx;
        final cy = scrollbar.thumbRect.center.dy;
        final halfH = (scrollbar.trackHeight * 0.24).clamp(2.0, 3.4);
        for (final dx in const [-3.6, 0.0, 3.6]) {
          canvas.drawLine(
            Offset(cx + dx, cy - halfH),
            Offset(cx + dx, cy + halfH),
            gripPaint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TabRibbonPainter oldDelegate) =>
      !identical(oldDelegate.score, score) ||
      !identical(oldDelegate.geo, geo) ||
      oldDelegate.scrollOffset != scrollOffset ||
      oldDelegate.viewportWidth != viewportWidth ||
      oldDelegate.index != index ||
      oldDelegate.colors.dark != colors.dark ||
      oldDelegate.accent != accent ||
      oldDelegate.loop != loop ||
      oldDelegate.loopBounds != loopBounds ||
      oldDelegate.matchedMask != matchedMask ||
      oldDelegate.showProgress != showProgress ||
      oldDelegate.scrollbarHovered != scrollbarHovered ||
      oldDelegate.scrollbarDragging != scrollbarDragging ||
      oldDelegate.noteScale != noteScale ||
      oldDelegate.showChordHighlights != showChordHighlights;

  String _describeEvent(TabEvent event) {
    final bar = english ? 'Bar' : 'Такт';
    final notes = describeTabNotes(event.notes, english: english);
    final stroke = switch (event.stroke) {
      StrokeKind.none => '',
      StrokeKind.down => english ? 'Downstroke' : 'Удар вниз',
      StrokeKind.up => english ? 'Upstroke' : 'Удар вверх',
      StrokeKind.arpeggio => english ? 'Arpeggio' : 'Арпеджио',
    };
    if (event.notes.isEmpty || stroke.isEmpty) {
      return '$bar ${event.measure}. $notes';
    }
    final hint = event.suggestedStroke
        ? (english ? 'Suggestion. ' : 'Подсказка. ')
        : '';
    return '$bar ${event.measure}. $hint$stroke. $notes';
  }

  @override
  SemanticsBuilderCallback get semanticsBuilder => (Size size) {
    final items = <CustomPainterSemantics>[];
    for (var i = 0; i < score.events.length; i++) {
      final sx = geo.eventX(i) - scrollOffset;
      if (sx < leftGutter - 15 || sx > size.width + 15) continue;
      items.add(
        CustomPainterSemantics(
          rect: Rect.fromLTWH(sx - 15, topStringY - 15, 30, stringGap * 5 + 30),
          properties: SemanticsProperties(
            textDirection: TextDirection.ltr,
            button: true,
            selected: i == index,
            label: _describeEvent(score.events[i]),
            onTap: () => onSeek(i),
          ),
        ),
      );
    }
    return items;
  };

  @override
  bool shouldRebuildSemantics(covariant _TabRibbonPainter oldDelegate) =>
      oldDelegate.english != english ||
      !identical(oldDelegate.score, score) ||
      !identical(oldDelegate.geo, geo) ||
      oldDelegate.scrollOffset != scrollOffset ||
      oldDelegate.viewportWidth != viewportWidth ||
      oldDelegate.index != index;
}
