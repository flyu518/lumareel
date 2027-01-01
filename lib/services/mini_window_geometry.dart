import 'dart:ui' show Offset, Rect, Size;

/// Where the small player window was last positioned and how large the viewer
/// left it. A standalone value object keeps clamping / persistence testable
/// without creating any native window.
class MiniWindowGeometry {
  const MiniWindowGeometry({
    required this.width,
    required this.height,
    required this.left,
    required this.top,
  });

  static const double defaultWidth = 440;
  static const double defaultHeight = 280;
  // The compact control row (bigger targets + episode navigation) needs this
  // much room; keeping the old 320×180 floor would clip the CC / more buttons.
  static const double minimumWidth = 400;
  static const double minimumHeight = 220;

  final double width;
  final double height;
  final double left;
  final double top;

  Size get size => Size(width, height);
  Offset get position => Offset(left, top);

  Map<String, dynamic> toMap() => {
    'width': width,
    'height': height,
    'left': left,
    'top': top,
  };

  static MiniWindowGeometry? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final width = (raw['width'] as num?)?.toDouble();
    final height = (raw['height'] as num?)?.toDouble();
    final left = (raw['left'] as num?)?.toDouble();
    final top = (raw['top'] as num?)?.toDouble();
    if (width == null ||
        height == null ||
        left == null ||
        top == null ||
        !width.isFinite ||
        !height.isFinite ||
        !left.isFinite ||
        !top.isFinite) {
      return null;
    }
    return MiniWindowGeometry(
      width: width,
      height: height,
      left: left,
      top: top,
    );
  }

  MiniWindowGeometry copyWith({
    double? width,
    double? height,
    double? left,
    double? top,
  }) => MiniWindowGeometry(
    width: width ?? this.width,
    height: height ?? this.height,
    left: left ?? this.left,
    top: top ?? this.top,
  );

  @override
  bool operator ==(Object other) =>
      other is MiniWindowGeometry &&
      other.width == width &&
      other.height == height &&
      other.left == left &&
      other.top == top;

  @override
  int get hashCode => Object.hash(width, height, left, top);

  /// Resolves the saved mini-window frame inside [workArea] (the speaker's
  /// usable desktop rectangle). The last size is preserved where it fits; a
  /// window restored onto a disconnected / smaller monitor is shrunk and moved
  /// so its edges and drag area stay reachable.
  MiniWindowGeometry fitTo(Rect workArea) {
    final maxWidth = workArea.width > minimumWidth
        ? workArea.width
        : minimumWidth;
    final maxHeight = workArea.height > minimumHeight
        ? workArea.height
        : minimumHeight;
    final fittedWidth = width.clamp(minimumWidth, maxWidth).toDouble();
    final fittedHeight = height.clamp(minimumHeight, maxHeight).toDouble();
    final left = this.left.clamp(workArea.left, workArea.right - fittedWidth);
    final top = this.top.clamp(workArea.top, workArea.bottom - fittedHeight);
    return MiniWindowGeometry(
      width: fittedWidth,
      height: fittedHeight,
      left: left.toDouble(),
      top: top.toDouble(),
    );
  }
}
