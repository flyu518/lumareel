// ignore_for_file: deprecated_member_use

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// The two draggable handles of an A-B loop range.
enum LoopHandle { a, b }

/// Draggable A/B handles rendered directly over the player timeline while the
/// inline A-B editor is active. The widget is intentionally stateless with
/// respect to the loop range: dragging reports millisecond positions through
/// callbacks and the controller clamps/persists the draft.
class LoopTimelineHandles extends StatefulWidget {
  const LoopTimelineHandles({
    super.key,
    required this.width,
    required this.height,
    required this.trackTop,
    required this.totalMs,
    required this.aMs,
    required this.bMs,
    this.onHandleTap,
    this.onHandleDragStart,
    this.onHandleDragUpdate,
    this.onHandleDragEnd,
    this.onHandleHoverStart,
    this.onHandleHoverEnd,
  });

  final double width;
  final double height;
  final double trackTop;
  final int totalMs;
  final int? aMs;
  final int? bMs;
  final ValueChanged<LoopHandle>? onHandleTap;
  final ValueChanged<LoopHandle>? onHandleDragStart;
  final void Function(LoopHandle handle, int milliseconds)? onHandleDragUpdate;
  final ValueChanged<LoopHandle>? onHandleDragEnd;
  final ValueChanged<LoopHandle>? onHandleHoverStart;
  final ValueChanged<LoopHandle>? onHandleHoverEnd;

  @override
  State<LoopTimelineHandles> createState() => _LoopTimelineHandlesState();
}

class _LoopTimelineHandlesState extends State<LoopTimelineHandles> {
  LoopHandle? _dragging;
  int? _dragStartMs;
  double _dragDx = 0;

  int? _msFor(LoopHandle handle) =>
      handle == LoopHandle.a ? widget.aMs : widget.bMs;

  void _start(LoopHandle handle, DragStartDetails details) {
    final ms = _msFor(handle);
    if (ms == null) return;
    setState(() {
      _dragging = handle;
      _dragStartMs = ms;
      _dragDx = 0;
    });
    widget.onHandleDragStart?.call(handle);
  }

  void _update(LoopHandle handle, DragUpdateDetails details) {
    if (_dragging != handle || _dragStartMs == null) return;
    if (widget.width <= 0 || widget.totalMs <= 0) return;
    _dragDx += details.delta.dx;
    final deltaMs = (_dragDx / widget.width * widget.totalMs).round();
    widget.onHandleDragUpdate?.call(handle, _dragStartMs! + deltaMs);
  }

  void _finish(LoopHandle handle) {
    if (_dragging != handle) return;
    setState(() {
      _dragging = null;
      _dragStartMs = null;
      _dragDx = 0;
    });
    widget.onHandleDragEnd?.call(handle);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.width <= 0 || widget.totalMs <= 0) {
      return const SizedBox.shrink();
    }
    final children = <Widget>[];
    if (widget.aMs != null) {
      children.add(_buildHandle(LoopHandle.a, widget.aMs!));
    }
    if (widget.bMs != null) {
      children.add(_buildHandle(LoopHandle.b, widget.bMs!));
    }
    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: Stack(clipBehavior: Clip.none, children: children),
    );
  }

  Widget _buildHandle(LoopHandle handle, int ms) {
    final isA = handle == LoopHandle.a;
    final color = isA ? LColors.accent : LColors.mint;
    final ratio = (ms / widget.totalMs).clamp(0.0, 1.0).toDouble();
    final centerX = ratio * widget.width;
    const boxWidth = 28.0;
    final left = (centerX - boxWidth / 2)
        .clamp(0.0, math.max(0.0, widget.width - boxWidth))
        .toDouble();
    final stemLeft =
        (centerX - left - 1.0).clamp(0.0, boxWidth - 2.0).toDouble();
    final pillLeft = (stemLeft - 11.0).clamp(0.0, boxWidth - 24.0).toDouble();
    final active = _dragging == handle;
    final stemHeight = math.max(0.0, widget.trackTop + 3 - 20);
    return Positioned(
      left: left,
      top: 0,
      width: boxWidth,
      height: widget.height,
      child: Semantics(
        label: isA ? 'A 点，左右拖动调整循环起点' : 'B 点，左右拖动调整循环终点',
        value: formatClockTenths(ms),
        child: MouseRegion(
          cursor: SystemMouseCursors.resizeLeftRight,
          onEnter: (_) => widget.onHandleHoverStart?.call(handle),
          onExit: (_) => widget.onHandleHoverEnd?.call(handle),
          child: GestureDetector(
            key: ValueKey(isA ? 'loop-handle-a' : 'loop-handle-b'),
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.onHandleTap?.call(handle),
            onHorizontalDragStart: (details) => _start(handle, details),
            onHorizontalDragUpdate: (details) => _update(handle, details),
            onHorizontalDragEnd: (_) => _finish(handle),
            onHorizontalDragCancel: () => _finish(handle),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: stemLeft,
                  top: 20,
                  width: 2,
                  height: stemHeight,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(2),
                      boxShadow: [
                        BoxShadow(
                          color: color.withValues(alpha: active ? 0.65 : 0.32),
                          blurRadius: active ? 10 : 5,
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  left: pillLeft,
                  top: 0,
                  width: 24,
                  height: 22,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: active ? 0.9 : 0.4),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: color.withValues(alpha: active ? 0.55 : 0.3),
                          blurRadius: active ? 16 : 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      isA ? 'A' : 'B',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: LColors.onAccent,
                        height: 1,
                      ),
                    ),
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
