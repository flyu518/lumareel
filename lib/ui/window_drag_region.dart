// window_manager's 0.5-compatible API is still the simplest stable path for a
// custom frameless title bar; it is isolated to the shell/drag helper.
// ignore_for_file: deprecated_member_use

import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/legacy.dart' as wm;

import '../app_controller.dart';

/// A title-bar region that starts a native window drag on mouse-down instead
/// of waiting for Flutter's pan gesture threshold.
///
/// Starting the drag immediately (like a real title bar) removes the initial
/// dead zone/jump and avoids gesture-arena interference while the OS move loop
/// owns the pointer. Double-click is recognized manually so it still toggles
/// maximize / exits the mini player.
class WindowDragRegion extends StatefulWidget {
  const WindowDragRegion({
    super.key,
    required this.controller,
    required this.child,
    this.onDoubleTap,
    this.ignoreButtons = false,
    this.dragSurface = false,
  });

  final LumareelController controller;
  final Widget child;
  final VoidCallback? onDoubleTap;

  /// True when a control (button / slider) sits inside this region and must
  /// keep receiving clicks instead of starting a native window drag.
  final bool ignoreButtons;

  /// For immersive windows without a visible title bar: drag starts after the
  /// pointer moves beyond a small threshold, so a normal click (play / pause)
  /// and double-click (restore) still reach the underlying gesture.
  final bool dragSurface;

  @override
  State<WindowDragRegion> createState() => _WindowDragRegionState();
}

class _WindowDragRegionState extends State<WindowDragRegion> {
  static const _doubleTapWindow = Duration(milliseconds: 380);
  static const _doubleTapSlop = 14.0;

  DateTime? _lastDownAt;
  Offset? _lastDownPosition;
  Offset? _downPosition;
  bool _dragging = false;

  void _handlePointerMove(PointerMoveEvent event) {
    if (event.buttons != kPrimaryButton || _downPosition == null || _dragging) {
      return;
    }
    final moved = (event.position - _downPosition!).distance;
    if (moved < 6) return;
    _dragging = true;
    widget.controller.beginWindowDrag();
    unawaited(wm.windowManager.startDragging());
  }

  void _release(PointerEvent event) {
    _downPosition = null;
    _dragging = false;
    widget.controller.endWindowDrag();
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (event.buttons != kPrimaryButton) return;
    if (widget.ignoreButtons) return;
    if (widget.dragSurface) {
      _downPosition = event.position;
      return;
    }
    final now = DateTime.now();
    final lastAt = _lastDownAt;
    final lastPosition = _lastDownPosition;
    if (lastAt != null &&
        lastPosition != null &&
        now.difference(lastAt) <= _doubleTapWindow &&
        (event.position - lastPosition).distance <= _doubleTapSlop) {
      _lastDownAt = null;
      _lastDownPosition = null;
      widget.onDoubleTap?.call();
      return;
    }
    _lastDownAt = now;
    _lastDownPosition = event.position;
    widget.controller.beginWindowDrag();
    unawaited(wm.windowManager.startDragging());
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _handlePointerDown,
      onPointerMove: widget.dragSurface ? _handlePointerMove : null,
      onPointerUp: _release,
      onPointerCancel: _release,
      child: widget.child,
    );
  }
}
