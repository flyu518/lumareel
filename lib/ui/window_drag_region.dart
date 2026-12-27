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
  });

  final LumareelController controller;
  final Widget child;
  final VoidCallback? onDoubleTap;

  @override
  State<WindowDragRegion> createState() => _WindowDragRegionState();
}

class _WindowDragRegionState extends State<WindowDragRegion> {
  static const _doubleTapWindow = Duration(milliseconds: 380);
  static const _doubleTapSlop = 14.0;

  DateTime? _lastDownAt;
  Offset? _lastDownPosition;

  void _handlePointerDown(PointerDownEvent event) {
    if (event.buttons != kPrimaryButton) return;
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
      onPointerUp: (_) => widget.controller.endWindowDrag(),
      onPointerCancel: (_) => widget.controller.endWindowDrag(),
      child: widget.child,
    );
  }
}
