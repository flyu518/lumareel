// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';

import '../theme.dart';

String _segClock(int ms) {
  final total = ms < 0 ? 0 : ms ~/ 1000;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '${two(h)}:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

enum _SegHandle { intro, outro }

/// Two draggable points on a progress-bar-like track for intro/outro setup.
///
/// The left handle is the end of the intro (measured from the start of the
/// video), and the right handle is the start of the outro. The dialog converts
/// the right handle into "last N seconds". Keeping the selection in these two
/// positions means users never need to know the total duration to set a fixed
/// intro/outro length. The widget is stateless with respect to the values:
/// dragging reports new millisecond positions through [onChanged].
class SegmentTimelinePicker extends StatefulWidget {
  const SegmentTimelinePicker({
    super.key,
    required this.totalMs,
    required this.introEndMs,
    required this.outroStartMs,
    required this.onChanged,
    this.currentMs,
    this.onSeek,
  });

  final int totalMs;
  final int introEndMs;
  final int outroStartMs;
  final int? currentMs;
  final void Function(int introEndMs, int outroStartMs) onChanged;
  final ValueChanged<int>? onSeek;

  @override
  State<SegmentTimelinePicker> createState() => _SegmentTimelinePickerState();
}

class _SegmentTimelinePickerState extends State<SegmentTimelinePicker> {
  _SegHandle? _dragging;
  int _dragStartMs = 0;
  double _dragDx = 0;

  void _start(_SegHandle handle, int ms) {
    setState(() {
      _dragging = handle;
      _dragStartMs = ms;
      _dragDx = 0;
    });
  }

  void _update(_SegHandle handle, double dx, double width) {
    if (_dragging != handle || width <= 0 || widget.totalMs <= 0) return;
    _dragDx += dx;
    final deltaMs = (_dragDx / width * widget.totalMs).round();
    final target = _dragStartMs + deltaMs;
    if (handle == _SegHandle.intro) {
      final maxIntro = widget.outroStartMs.clamp(0, widget.totalMs).toInt();
      final next = target.clamp(0, maxIntro).toInt();
      if (next != widget.introEndMs) widget.onChanged(next, widget.outroStartMs);
    } else {
      final minOutro = widget.introEndMs.clamp(0, widget.totalMs).toInt();
      final next = target.clamp(minOutro, widget.totalMs).toInt();
      if (next != widget.outroStartMs) widget.onChanged(widget.introEndMs, next);
    }
  }

  void _finish(_SegHandle handle) {
    if (_dragging != handle) return;
    setState(() {
      _dragging = null;
      _dragDx = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final total = widget.totalMs;
        if (total <= 0) {
          return Container(
            height: 64,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: LColors.panelSoft,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: LColors.line),
            ),
            child: const Text(
              '正在读取视频时长，请稍候…',
              style: TextStyle(fontSize: 11.5, color: LColors.muted),
            ),
          );
        }
        final intro = widget.introEndMs.clamp(0, total).toInt();
        final outro = widget.outroStartMs.clamp(intro, total).toInt();
        final introX = intro / total * width;
        final outroX = outro / total * width;
        final current = widget.currentMs;
        final currentX = current == null
            ? null
            : (current.clamp(0, total) / total * width).toDouble();
        const trackTop = 46.0;
        const trackHeight = 6.0;
        return SizedBox(
          height: 84,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 0,
                top: 0,
                child: Text(
                  '片头：前 ${_segClock(intro)}',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: LColors.amber,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Positioned(
                right: 0,
                top: 0,
                child: Text(
                  '片尾：最后 ${_segClock(total - outro)}',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: LColors.mint,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: trackTop,
                height: trackHeight,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0x3DFFFFFF),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              if (intro > 0)
                Positioned(
                  left: 0,
                  width: introX,
                  top: trackTop - 3,
                  height: trackHeight + 6,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: LColors.amber.withValues(alpha: 0.44),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              if (outro > intro)
                Positioned(
                  left: introX,
                  width: (outroX - introX).clamp(0.0, width),
                  top: trackTop,
                  height: trackHeight,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: LColors.accent.withValues(alpha: 0.30),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
              if (outro < total)
                Positioned(
                  left: outroX,
                  width: (width - outroX).clamp(0.0, width),
                  top: trackTop - 3,
                  height: trackHeight + 6,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: LColors.mint.withValues(alpha: 0.40),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              if (widget.onSeek != null)
                Positioned(
                  left: 0,
                  right: 0,
                  top: trackTop - 16,
                  height: 40,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      key: const ValueKey('segment-timeline-track'),
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (details) {
                        final ratio = (details.localPosition.dx / width).clamp(
                          0.0,
                          1.0,
                        );
                        widget.onSeek!((ratio * total).round());
                      },
                      onHorizontalDragUpdate: (details) {
                        final ratio = (details.localPosition.dx / width).clamp(
                          0.0,
                          1.0,
                        );
                        widget.onSeek!((ratio * total).round());
                      },
                    ),
                  ),
                ),
              if (currentX != null)
                Positioned(
                  left: (currentX - 1).clamp(0.0, width - 2),
                  top: trackTop - 9,
                  width: 2,
                  height: 24,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xE6FFFFFF),
                        borderRadius: BorderRadius.circular(2),
                        boxShadow: const [
                          BoxShadow(color: Color(0x66000000), blurRadius: 4),
                        ],
                      ),
                    ),
                  ),
                ),
              _handle(
                key: const ValueKey('segment-handle-intro'),
                handle: _SegHandle.intro,
                centerX: introX,
                width: width,
                color: LColors.amber,
                label: '头',
                semantics: '片头结束点，左右拖动设置片头时长',
                ms: intro,
              ),
              _handle(
                key: const ValueKey('segment-handle-outro'),
                handle: _SegHandle.outro,
                centerX: outroX,
                width: width,
                color: LColors.mint,
                label: '尾',
                semantics: '片尾开始点，左右拖动设置片尾最后时长',
                ms: outro,
              ),
              Positioned(
                left: 0,
                top: 66,
                child: Text(
                  '片头从 00:00 开始',
                  style: TextStyle(
                    fontSize: 10.5,
                    color: LColors.muted2,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Positioned(
                right: 0,
                top: 66,
                child: Text(
                  '片尾到 ${_segClock(total)} 结束',
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: LColors.muted2,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _handle({
    required Key key,
    required _SegHandle handle,
    required double centerX,
    required double width,
    required Color color,
    required String label,
    required String semantics,
    required int ms,
  }) {
    const boxWidth = 30.0;
    final left = (centerX - boxWidth / 2).clamp(0.0, width - boxWidth);
    final active = _dragging == handle;
    return Positioned(
      left: left,
      top: 16,
      width: boxWidth,
      height: 46,
      child: Semantics(
        label: semantics,
        value: _segClock(ms),
        child: MouseRegion(
          cursor: SystemMouseCursors.resizeLeftRight,
          child: GestureDetector(
            key: key,
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (_) => _start(handle, ms),
            onHorizontalDragUpdate: (details) =>
                _update(handle, details.delta.dx, width),
            onHorizontalDragEnd: (_) => _finish(handle),
            onHorizontalDragCancel: () => _finish(handle),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: boxWidth / 2 - 1,
                  top: 20,
                  width: 2,
                  height: 24,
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
                  left: 3,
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
                      label,
                      style: const TextStyle(
                        fontSize: 11,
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
