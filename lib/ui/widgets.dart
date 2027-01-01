// ignore_for_file: deprecated_member_use

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

enum LButtonKind { primary, ghost, quiet }

/// The compact Lumareel brand mark used in the title bar and mini player.
/// Matches the light-blue app/tray icon: a soft blue tile with a white play
/// mark, so the in-app logo and the notification-area icon feel consistent.
class LumareelMark extends StatelessWidget {
  const LumareelMark({super.key, this.size = 28, this.radius = 9});

  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF7BC8FF), Color(0xFF3D90F1)],
        ),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: const Color(0x33FFFFFF)),
        boxShadow: [
          BoxShadow(
            color: LColors.accent.withValues(alpha: 0.22),
            blurRadius: size * 0.55,
            offset: Offset(0, size * 0.14),
          ),
        ],
      ),
      child: Icon(
        Icons.play_arrow_rounded,
        size: size * 0.74,
        color: Colors.white,
      ),
    );
  }
}

class LButton extends StatelessWidget {
  const LButton({
    super.key,
    required this.label,
    this.icon,
    this.onTap,
    this.kind = LButtonKind.ghost,
    this.height = 36,
    this.tooltip,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final LButtonKind kind;
  final double height;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final Color background;
    final Color foreground;
    final Border? border;
    switch (kind) {
      case LButtonKind.primary:
        background = LColors.accent;
        foreground = LColors.onAccent;
        border = null;
      case LButtonKind.ghost:
        background = const Color(0x0DFFFFFF);
        foreground = LColors.text;
        border = Border.all(color: LColors.line);
      case LButtonKind.quiet:
        background = Colors.transparent;
        foreground = LColors.muted;
        border = null;
    }

    final enabled = onTap != null;
    final content = Material(
      color: background,
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        mouseCursor: onTap != null
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onTap: onTap,
        hoverColor: kind == LButtonKind.primary
            ? const Color(0x22000000)
            : const Color(0x0FFFFFFF),
        highlightColor: Colors.transparent,
        child: Container(
          height: height,
          padding: EdgeInsets.symmetric(
            horizontal: kind == LButtonKind.quiet ? 9 : 13,
          ),
          decoration: BoxDecoration(
            border: border,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 15, color: foreground),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  color: foreground,
                  fontSize: 13,
                  fontWeight: kind == LButtonKind.primary
                      ? FontWeight.w700
                      : FontWeight.w500,
                  letterSpacing: 0.01,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final faded = Opacity(opacity: enabled ? 1 : 0.42, child: content);
    return tooltip == null ? faded : Tooltip(message: tooltip!, child: faded);
  }
}

/// Collapsible help text used to keep configuration screens compact. The
/// explanation is hidden behind a small "查看说明" button until tapped; tapping
/// again collapses it. [child] can be supplied instead of [text] for custom
/// detail content.
class LInfoDisclosure extends StatefulWidget {
  const LInfoDisclosure({
    super.key,
    this.label = '说明',
    this.text,
    this.child,
    this.defaultExpanded = false,
    this.textStyle,
    this.margin = EdgeInsets.zero,
  }) : assert(text != null || child != null);

  final String label;
  final String? text;
  final Widget? child;
  final bool defaultExpanded;
  final TextStyle? textStyle;
  final EdgeInsetsGeometry margin;

  @override
  State<LInfoDisclosure> createState() => _LInfoDisclosureState();
}

class _LInfoDisclosureState extends State<LInfoDisclosure> {
  late bool _expanded = widget.defaultExpanded;

  @override
  Widget build(BuildContext context) {
    final action = _expanded ? '收起${widget.label}' : '查看${widget.label}';
    return Padding(
      padding: widget.margin,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Tooltip(
            message: action,
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                mouseCursor: SystemMouseCursors.click,
                onTap: () => setState(() => _expanded = !_expanded),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 3,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _expanded
                            ? Icons.expand_less_rounded
                            : Icons.info_outline_rounded,
                        size: 14,
                        color: LColors.accent,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        action,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: LColors.accent,
                          fontWeight: FontWeight.w500,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (_expanded)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                decoration: BoxDecoration(
                  color: LColors.panelSoft,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: LColors.line),
                ),
                child: widget.text != null
                    ? Text(
                        widget.text!,
                        style:
                            widget.textStyle ??
                            const TextStyle(
                              fontSize: 11.5,
                              color: LColors.muted2,
                              height: 1.55,
                            ),
                      )
                    : widget.child!,
              ),
            ),
        ],
      ),
    );
  }
}

class LTag extends StatelessWidget {
  const LTag({
    super.key,
    required this.label,
    this.color = LColors.muted,
    this.dot = false,
  });

  final String label;
  final Color color;
  final bool dot;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot) ...[
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.02,
            ),
          ),
        ],
      ),
    );
  }
}

class LFilterChip extends StatelessWidget {
  const LFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? LColors.accentSoft : LColors.panelSoft,
      borderRadius: BorderRadius.circular(9),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: selected
                  ? LColors.accent.withValues(alpha: 0.24)
                  : LColors.line,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? LColors.accent : LColors.muted,
            ),
          ),
        ),
      ),
    );
  }
}

class LPanel extends StatelessWidget {
  const LPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 16,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: LColors.panel,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: LColors.line),
      ),
      padding: padding,
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

class MiniIconButton extends StatelessWidget {
  const MiniIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.menu,
    this.size = 30,
    this.iconSize = 16,
    this.color = LColors.muted,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;

  /// Optional menu wrapper. When supplied it wraps the finished button (with
  /// its own build context) and can add right click / long press affordances
  /// while keeping the tap target identical everywhere.
  final Widget Function(BuildContext context, Widget child)? menu;
  final double size;
  final double iconSize;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final menuBuilder = menu;
    Widget button = Material(
      color: Colors.transparent,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        mouseCursor: onTap != null
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onTap: onTap,
        hoverColor: const Color(0x18FFFFFF),
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(
            icon,
            size: iconSize,
            color: onTap == null ? LColors.muted2 : color,
          ),
        ),
      ),
    );
    if (tooltip != null) button = Tooltip(message: tooltip!, child: button);
    if (menuBuilder != null) {
      final innerButton = button;
      button = Builder(
        builder: (anchorContext) => menuBuilder(anchorContext, innerButton),
      );
    }
    return button;
  }
}

/// Original CSS-like poster artwork rendered in Flutter, so the app does not
/// need bundled image assets for the first slice.
class LumareelPoster extends StatelessWidget {
  const LumareelPoster({super.key, this.variant = 0, this.fit = BoxFit.cover});

  final int variant;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: LumareelPosterPainter(variant: variant),
      child: const SizedBox.expand(),
    );
  }
}

class LumareelPosterPainter extends CustomPainter {
  LumareelPosterPainter({required this.variant});

  final int variant;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.save();
    canvas.clipRect(rect);
    switch (variant % 4) {
      case 0:
        _paintNorth(canvas, size);
      case 1:
        _paintPaper(canvas, size);
      case 2:
        _paintGlass(canvas, size);
      default:
        _paintField(canvas, size);
    }
    // Soft bottom vignette shared by all artwork.
    final vignette = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.transparent, Colors.black.withValues(alpha: 0.35)],
        stops: const [0.55, 1],
      ).createShader(rect);
    canvas.drawRect(rect, vignette);
    canvas.restore();
  }

  void _paintNorth(Canvas canvas, Size s) {
    final w = s.width;
    final h = s.height;
    final sky = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFF07131E),
          Color(0xFF102B38),
          Color(0xFF3E4A4D),
          Color(0xFFA36049),
          Color(0xFFE39A61),
          Color(0xFFEEB27C),
        ],
        stops: [0, 0.34, 0.6, 0.76, 0.9, 1],
      ).createShader(Rect.fromLTWH(0, 0, w, h * 0.7));
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h * 0.7), sky);

    final sunCenter = Offset(w * 0.69, h * 0.41);
    final glow = Paint()
      ..shader = RadialGradient(
        colors: [
          const Color(0xFFFFF3C8),
          const Color(0xFFFFE09D),
          const Color(0x88FFB36D),
          const Color(0x00FF8A4D),
        ],
        stops: const [0, 0.24, 0.55, 1],
      ).createShader(Rect.fromCircle(center: sunCenter, radius: h * 0.42));
    canvas.drawCircle(sunCenter, h * 0.42, glow);
    canvas.drawCircle(
      sunCenter,
      h * 0.082,
      Paint()..color = const Color(0xFFFFE8B7),
    );

    final far = Path()
      ..moveTo(0, h * 0.52)
      ..lineTo(w * 0.09, h * 0.44)
      ..lineTo(w * 0.17, h * 0.49)
      ..lineTo(w * 0.26, h * 0.38)
      ..lineTo(w * 0.34, h * 0.47)
      ..lineTo(w * 0.43, h * 0.39)
      ..lineTo(w * 0.52, h * 0.485)
      ..lineTo(w * 0.61, h * 0.40)
      ..lineTo(w * 0.72, h * 0.49)
      ..lineTo(w * 0.82, h * 0.40)
      ..lineTo(w * 0.91, h * 0.48)
      ..lineTo(w, h * 0.42)
      ..lineTo(w, h * 0.66)
      ..lineTo(0, h * 0.66)
      ..close();
    canvas.drawPath(
      far,
      Paint()..color = const Color(0xFF1A2D38).withValues(alpha: 0.92),
    );

    final mid = Path()
      ..moveTo(0, h * 0.60)
      ..lineTo(w * 0.10, h * 0.51)
      ..lineTo(w * 0.20, h * 0.575)
      ..lineTo(w * 0.30, h * 0.46)
      ..lineTo(w * 0.39, h * 0.56)
      ..lineTo(w * 0.49, h * 0.48)
      ..lineTo(w * 0.59, h * 0.575)
      ..lineTo(w * 0.69, h * 0.505)
      ..lineTo(w * 0.79, h * 0.58)
      ..lineTo(w * 0.90, h * 0.49)
      ..lineTo(w, h * 0.55)
      ..lineTo(w, h * 0.69)
      ..lineTo(0, h * 0.69)
      ..close();
    canvas.drawPath(mid, Paint()..color = const Color(0xFF10252F));
    canvas.drawRect(
      Rect.fromLTWH(0, h * 0.66, w, h * 0.09),
      Paint()..color = const Color(0xFF091A21),
    );

    final water = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFFD69560),
          Color(0xFF435658),
          Color(0xFF162B33),
          Color(0xFF071014),
        ],
        stops: [0, 0.15, 0.42, 1],
      ).createShader(Rect.fromLTWH(0, h * 0.67, w, h * 0.33));
    canvas.drawRect(Rect.fromLTWH(0, h * 0.67, w, h * 0.33), water);

    final reflection = Paint()..color = const Color(0x88FFD193);
    for (var i = 0; i < 5; i++) {
      final y = h * (0.70 + i * 0.025);
      final width = w * (0.20 - i * 0.03);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(w * 0.69, y),
            width: width,
            height: math.max(1, h * 0.006),
          ),
          const Radius.circular(99),
        ),
        reflection
          ..color = const Color(0x88FFD193).withValues(alpha: 0.45 - i * 0.07),
      );
    }
    final mist = Paint()
      ..color = const Color(0x33FFE6C6)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.48, h * 0.67),
        width: w * 0.95,
        height: h * 0.06,
      ),
      mist,
    );

    final foreground = Path()
      ..moveTo(0, h)
      ..lineTo(0, h * 0.78)
      ..quadraticBezierTo(w * 0.18, h * 0.79, w * 0.32, h * 0.93)
      ..lineTo(w * 0.4, h)
      ..close();
    canvas.drawPath(foreground, Paint()..color = const Color(0xFF040C10));
    final foregroundRight = Path()
      ..moveTo(w, h)
      ..lineTo(w, h * 0.8)
      ..quadraticBezierTo(w * 0.78, h * 0.82, w * 0.66, h * 1.0)
      ..close();
    canvas.drawPath(foregroundRight, Paint()..color = const Color(0xFF040C10));
  }

  void _paintPaper(Canvas canvas, Size s) {
    final w = s.width;
    final h = s.height;
    final sky = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFF102633),
          Color(0xFF263E4A),
          Color(0xFF695C5D),
          Color(0xFF17191D),
        ],
      ).createShader(Offset.zero & s);
    canvas.drawRect(Offset.zero & s, sky);

    final moonGlow = Paint()
      ..shader =
          RadialGradient(
            colors: [
              const Color(0xFFF5E7CA),
              const Color(0x44F5E7CA),
              Colors.transparent,
            ],
            stops: const [0, 0.36, 1],
          ).createShader(
            Rect.fromCircle(
              center: Offset(w * 0.29, h * 0.33),
              radius: h * 0.34,
            ),
          );
    canvas.drawCircle(Offset(w * 0.29, h * 0.33), h * 0.34, moonGlow);
    canvas.drawCircle(
      Offset(w * 0.29, h * 0.33),
      h * 0.13,
      Paint()..color = const Color(0xFFF5E7CA),
    );
    canvas.drawCircle(
      Offset(w * 0.69, h * 0.56),
      h * 0.075,
      Paint()..color = const Color(0x99E5D4B5),
    );

    final hills = Path()
      ..moveTo(0, h)
      ..lineTo(0, h * 0.76)
      ..lineTo(w * 0.12, h * 0.68)
      ..lineTo(w * 0.24, h * 0.76)
      ..lineTo(w * 0.38, h * 0.60)
      ..lineTo(w * 0.52, h * 0.78)
      ..lineTo(w * 0.68, h * 0.55)
      ..lineTo(w * 0.82, h * 0.74)
      ..lineTo(w, h * 0.64)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(
      hills,
      Paint()..color = const Color(0xFF0A1317).withValues(alpha: 0.9),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, h * 0.86, w, h * 0.14),
      Paint()..color = const Color(0x99060B0E),
    );
  }

  void _paintGlass(Canvas canvas, Size s) {
    final w = s.width;
    final h = s.height;
    final sky = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFF0C3B42),
          Color(0xFF2D7E82),
          Color(0xFF9FB9AD),
          Color(0xFFD6B49C),
          Color(0xFF0D1C20),
          Color(0xFF091215),
        ],
        stops: [0, 0.45, 0.66, 0.74, 0.76, 1],
      ).createShader(Offset.zero & s);
    canvas.drawRect(Offset.zero & s, sky);
    final glow = Paint()
      ..color = const Color(0x66FFECC7)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 26);
    canvas.drawCircle(Offset(w * 0.78, h * 0.38), h * 0.20, glow);

    void sheet(
      double left,
      double top,
      double width,
      double height,
      double angle,
      Color borderColor,
      Color fill,
    ) {
      canvas.save();
      canvas.translate(w * left, h * top);
      canvas.rotate(angle);
      final r = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset.zero,
          width: w * width,
          height: h * height,
        ),
        const Radius.circular(8),
      );
      canvas.drawRRect(r, Paint()..color = fill);
      canvas.drawRRect(
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = borderColor,
      );
      canvas.restore();
    }

    sheet(
      0.36,
      0.42,
      0.24,
      0.40,
      -0.15,
      const Color(0x77EBFFF5),
      const Color(0x22DAFFF0),
    );
    sheet(
      0.64,
      0.46,
      0.15,
      0.29,
      0.19,
      const Color(0x55FFEFD6),
      const Color(0x14FFE9C8),
    );
    final bottom = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.transparent, Color(0xAA081115)],
      ).createShader(Rect.fromLTWH(0, h * 0.68, w, h * 0.32));
    canvas.drawRect(Rect.fromLTWH(0, h * 0.68, w, h * 0.32), bottom);
  }

  void _paintField(Canvas canvas, Size s) {
    final w = s.width;
    final h = s.height;
    final sky = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFF0D2A20),
          Color(0xFF234B37),
          Color(0xFF6E7E56),
          Color(0xFF101A13),
        ],
      ).createShader(Offset.zero & s);
    canvas.drawRect(Offset.zero & s, sky);
    final glow = Paint()
      ..shader =
          RadialGradient(
            colors: [
              const Color(0xDDE4FFA6),
              const Color(0x44E4FFA6),
              Colors.transparent,
            ],
            stops: const [0, 0.32, 1],
          ).createShader(
            Rect.fromCircle(
              center: Offset(w * 0.72, h * 0.30),
              radius: h * 0.28,
            ),
          );
    canvas.drawCircle(Offset(w * 0.72, h * 0.30), h * 0.28, glow);
    canvas.drawCircle(
      Offset(w * 0.72, h * 0.30),
      h * 0.06,
      Paint()..color = const Color(0xFFE7FFAD),
    );

    final hills = Path()
      ..moveTo(0, h)
      ..lineTo(0, h * 0.72)
      ..quadraticBezierTo(w * 0.22, h * 0.56, w * 0.44, h * 0.72)
      ..quadraticBezierTo(w * 0.68, h * 0.52, w, h * 0.7)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(
      hills,
      Paint()..color = const Color(0xFF0B1B14).withValues(alpha: 0.92),
    );

    final pine = Paint()
      ..color = const Color(0xFF08130E)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(1.2, w * 0.008);
    for (var i = 0; i < 14; i++) {
      final x = w * (0.06 + i * 0.068);
      final top = h * (0.38 + ((i * 37) % 23) / 100);
      canvas.drawLine(
        Offset(x, h * 0.9),
        Offset(x, top),
        pine..strokeWidth = math.max(1.0, w * 0.006),
      );
      canvas.drawLine(
        Offset(x, top + h * 0.08),
        Offset(x - w * 0.025, top + h * 0.16),
        pine,
      );
      canvas.drawLine(
        Offset(x, top + h * 0.06),
        Offset(x + w * 0.025, top + h * 0.15),
        pine,
      );
    }
  }

  @override
  bool shouldRepaint(covariant LumareelPosterPainter oldDelegate) =>
      oldDelegate.variant != variant;
}
