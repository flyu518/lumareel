// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';

/// Lumareel design tokens shared by the Flutter UI and the HTML prototype.
abstract final class LColors {
  // Neutral charcoal surfaces: close to black/grey streaming apps instead of
  // the earlier green-tinted dark theme.
  static const bg = Color(0xFF090A0C);
  static const window = Color(0xFF0D0E11);
  static const sidebar = Color(0xFF0F1013);
  static const panel = Color(0xFF16181B);
  static const panelAlt = Color(0xFF1D2024);
  static const panelSoft = Color(0xFF121417);
  static const line = Color(0x14FFFFFF);
  static const lineStrong = Color(0x29FFFFFF);
  static const text = Color(0xFFF3F4F2);
  static const muted = Color(0xFFA9AFB6);
  static const muted2 = Color(0xFF7E858D);
  // Soft Tencent-style light blue: used for primary actions, active states,
  // links and progress instead of the previous high-saturation lime.
  static const accent = Color(0xFF6FBAFF);
  static const accentSoft = Color(0x246FBAFF);
  static const accentStrong = Color(0xFF9AD4FF);
  static const onAccent = Color(0xFF081522);
  static const mint = Color(0xFF9FBEB2);
  static const mintSoft = Color(0x149FBEB2);
  static const amber = Color(0xFFE6BF87);
  static const amberSoft = Color(0x1AE6BF87);
  static const danger = Color(0xFFFF8F84);
  static const blue = Color(0xFF91C0F2);
}

const String kUiFont = 'NotoSansSC';
const List<String> kUiFontFallback = [
  'Segoe UI Variable',
  'Segoe UI',
  'Microsoft YaHei UI',
  'PingFang SC',
  'sans-serif',
];
const String kDisplayFont = 'Noto Serif SC';

ThemeData lumareelTheme() {
  final base = ThemeData(
    brightness: Brightness.dark,
    useMaterial3: true,
    fontFamily: kUiFont,
    fontFamilyFallback: kUiFontFallback,
    scaffoldBackgroundColor: LColors.bg,
    colorScheme: const ColorScheme.dark(
      primary: LColors.accent,
      onPrimary: LColors.onAccent,
      secondary: LColors.mint,
      onSecondary: Color(0xFF111316),
      surface: LColors.panel,
      onSurface: LColors.text,
      error: LColors.danger,
      onError: Color(0xFF26100D),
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
        bodyLarge: const TextStyle(
          fontSize: 15,
          height: 1.45,
          color: LColors.text,
        ),
        bodyMedium: const TextStyle(
          fontSize: 14,
          height: 1.45,
          color: LColors.text,
        ),
        bodySmall: const TextStyle(
          fontSize: 12.5,
          height: 1.45,
          color: LColors.muted,
        ),
        labelSmall: const TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: LColors.muted,
        ),
      );

  return base.copyWith(
    textTheme: textTheme,
    sliderTheme: base.sliderTheme.copyWith(
      trackHeight: 3.5,
      activeTrackColor: LColors.accent,
      inactiveTrackColor: const Color(0x38FFFFFF),
      secondaryActiveTrackColor: const Color(0x24FFFFFF),
      thumbColor: LColors.accent,
      overlayColor: LColors.accent.withValues(alpha: 0.12),
      thumbShape: const RoundSliderThumbShape(
        enabledThumbRadius: 6,
        elevation: 0,
        pressedElevation: 0,
      ),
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
        color: const Color(0xFF1F2226),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: LColors.lineStrong),
      ),
      textStyle: const TextStyle(fontSize: 12, color: LColors.text),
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

/// Formats a millisecond timestamp with tenths, e.g. `01:02.3`. Used while
/// dragging A/B loop points so small adjustments are visible.
String formatClockTenths(int milliseconds) {
  final total = milliseconds < 0 ? 0 : milliseconds;
  final seconds = total ~/ 1000;
  final tenths = (total ~/ 100) % 10;
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  final s = seconds % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  final base = h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  return '$base.$tenths';
}
