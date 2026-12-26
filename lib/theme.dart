// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';

/// Lumareel design tokens shared by the Flutter UI and the HTML prototype.
abstract final class LColors {
  static const bg = Color(0xFF080B0A);
  static const window = Color(0xFF0B100E);
  static const sidebar = Color(0xFF0C110F);
  static const panel = Color(0xFF111715);
  static const panelAlt = Color(0xFF151C19);
  static const panelSoft = Color(0xFF0E1412);
  static const line = Color(0x14FFFFFF);
  static const lineStrong = Color(0x26FFFFFF);
  static const text = Color(0xFFF4F1E8);
  static const muted = Color(0xFF9AA39D);
  static const muted2 = Color(0xFF69746F);
  static const lime = Color(0xFFD4FF6A);
  static const limeSoft = Color(0x1AD4FF6A);
  static const mint = Color(0xFF7FE3C0);
  static const mintSoft = Color(0x147FE3C0);
  static const amber = Color(0xFFF0C279);
  static const amberSoft = Color(0x1AF0C279);
  static const danger = Color(0xFFFF8B80);
  static const blue = Color(0xFF8DC5FF);
}

const String kDisplayFont = 'Georgia';

ThemeData lumareelTheme() {
  final base = ThemeData(
    brightness: Brightness.dark,
    useMaterial3: true,
    scaffoldBackgroundColor: LColors.bg,
    colorScheme: const ColorScheme.dark(
      primary: LColors.lime,
      onPrimary: Color(0xFF11170B),
      secondary: LColors.mint,
      onSecondary: Color(0xFF07130F),
      surface: LColors.panel,
      onSurface: LColors.text,
      error: LColors.danger,
      onError: Color(0xFF270B08),
      outline: LColors.lineStrong,
    ),
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    hoverColor: Colors.white10,
    dividerColor: LColors.line,
  );

  final textTheme = base.textTheme
      .apply(bodyColor: LColors.text, displayColor: LColors.text)
      .copyWith(
        bodyLarge: const TextStyle(fontSize: 14, height: 1.45, color: LColors.text),
        bodyMedium: const TextStyle(fontSize: 13, height: 1.45, color: LColors.text),
        bodySmall: const TextStyle(fontSize: 11.5, height: 1.45, color: LColors.muted),
        labelSmall: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: LColors.muted),
      );

  return base.copyWith(
    textTheme: textTheme,
    sliderTheme: base.sliderTheme.copyWith(
      trackHeight: 3.5,
      activeTrackColor: LColors.lime,
      inactiveTrackColor: const Color(0x38FFFFFF),
      secondaryActiveTrackColor: const Color(0x24FFFFFF),
      thumbColor: LColors.lime,
      overlayColor: LColors.lime.withValues(alpha: 0.12),
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6, elevation: 0, pressedElevation: 0),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
      trackShape: const RoundedRectSliderTrackShape(),
      showValueIndicator: ShowValueIndicator.never,
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: WidgetStateProperty.all(6),
      radius: const Radius.circular(99),
      thumbColor: WidgetStateProperty.all(const Color(0x38FFFFFF)),
      crossAxisMargin: 2,
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 550),
      decoration: BoxDecoration(
        color: const Color(0xFF1A2320),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: LColors.lineStrong),
      ),
      textStyle: const TextStyle(fontSize: 11, color: LColors.text),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
    ),
  );
}

String formatClock(Duration duration, {bool alwaysHours = false}) {
  final total = duration.inMilliseconds < 0 ? 0 : duration.inMilliseconds;
  final seconds = total ~/ 1000;
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  final s = seconds % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  if (alwaysHours || h > 0) return '${two(h)}:${two(m)}:${two(s)}';
  return '${two(m)}:${two(s)}';
}
