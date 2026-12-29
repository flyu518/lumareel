// ignore_for_file: deprecated_member_use

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// Drop-in replacement for Material [Dialog] that can be dragged aside so the
/// video behind it stays visible while adjusting picture settings. A slim grip
/// is drawn at the top center; double-click the grip to re-center. The offset is
/// clamped so the dialog stays on screen.
class DraggableDialog extends StatefulWidget {
  const DraggableDialog({
    super.key,
    this.backgroundColor,
    this.elevation,
    this.insetPadding = const EdgeInsets.symmetric(
      horizontal: 40,
      vertical: 24,
    ),
    this.shape,
    this.clipBehavior = Clip.antiAlias,
    this.child,
    this.dismissOnTapOutside = true,
  });

  final Color? backgroundColor;
  final double? elevation;
  final EdgeInsets insetPadding;
  final ShapeBorder? shape;
  final Clip clipBehavior;
  final Widget? child;
  final bool dismissOnTapOutside;

  @override
  State<DraggableDialog> createState() => _DraggableDialogState();
}

class _DraggableDialogState extends State<DraggableDialog> {
  Offset _offset = Offset.zero;
  final GlobalKey _contentKey = GlobalKey();

  void _reset() {
    if (_offset == Offset.zero || !mounted) return;
    setState(() => _offset = Offset.zero);
  }

  void _drag(DragUpdateDetails details) {
    final screen = MediaQuery.sizeOf(context);
    final box = _contentKey.currentContext?.findRenderObject();
    final size = box is RenderBox && box.hasSize
        ? box.size
        : const Size(520, 600);
    final maxDx = math.max(0.0, (screen.width - size.width) / 2 - 8);
    final maxDy = math.max(0.0, (screen.height - size.height) / 2 - 8);
    final next = Offset(
      (_offset.dx + details.delta.dx).clamp(-maxDx, maxDx).toDouble(),
      (_offset.dy + details.delta.dy).clamp(-maxDy, maxDy).toDouble(),
    );
    if (next == _offset) return;
    setState(() => _offset = next);
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final inset = widget.insetPadding;
    final maxWidth = math.max(200.0, screen.width - inset.horizontal);
    final maxHeight = math.max(160.0, screen.height - inset.vertical);
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: EdgeInsets.zero,
      child: Stack(
        children: [
          if (widget.dismissOnTapOutside)
            Positioned.fill(
              child: GestureDetector(
                key: const ValueKey('draggable-dialog-barrier'),
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.of(context).maybePop(),
                child: const SizedBox.expand(),
              ),
            ),
          Align(
            alignment: Alignment.center,
            child: Transform.translate(
              offset: _offset,
              child: Material(
                color: widget.backgroundColor ?? LColors.panel,
                elevation: widget.elevation ?? 0,
                shape:
                    widget.shape ??
                    RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                clipBehavior: widget.clipBehavior,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: maxWidth,
                    maxHeight: maxHeight,
                  ),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      KeyedSubtree(
                        key: _contentKey,
                        child: widget.child ?? const SizedBox.shrink(),
                      ),
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: 18,
                        child: Center(
                          child: Tooltip(
                            message: '按住拖动弹框 · 双击回中',
                            child: MouseRegion(
                              cursor: SystemMouseCursors.move,
                              child: GestureDetector(
                                key: const ValueKey('draggable-dialog-handle'),
                                behavior: HitTestBehavior.opaque,
                                onDoubleTap: _reset,
                                onPanUpdate: _drag,
                                child: SizedBox(
                                  width: 78,
                                  height: 18,
                                  child: Center(
                                    child: Container(
                                      width: 36,
                                      height: 4,
                                      decoration: BoxDecoration(
                                        color: LColors.muted2.withValues(
                                          alpha: 0.5,
                                        ),
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
