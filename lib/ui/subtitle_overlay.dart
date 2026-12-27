// ignore_for_file: deprecated_member_use

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/subtitle_cue.dart';

/// Renders one subtitle cue directly over the video, without a background card
/// or pill. The glyphs get a real rounded black stroke (with a soft drop
/// shadow) like a native libass renderer, so they stay readable on bright
/// scenes without looking pasted on.
///
/// The widget is deliberately content-sized: a parent that bottom-aligns it
/// keeps the **bottom edge** fixed while extra lines grow upward, so cues with
/// different line counts do not bounce up and down as playback advances.
class SubtitleOverlay extends StatelessWidget {
  const SubtitleOverlay({
    super.key,
    required this.cue,
    this.fontSize = 26,
    this.outline = true,
  });

  final SubtitleCue cue;
  final double fontSize;
  final bool outline;

  @override
  Widget build(BuildContext context) {
    final lines = cue.lines;
    if (lines.isEmpty) return const SizedBox.shrink();
    final secondarySize = math.max(11.0, fontSize * 0.68);
    final lineGap = math.max(2.0, fontSize * 0.08);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        for (var i = 0; i < lines.length; i++)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : lineGap),
            child: _OutlinedSubtitleLine(
              text: lines[i],
              fontSize: i == 0 ? fontSize : secondarySize,
              fontWeight: i == 0 ? FontWeight.w600 : FontWeight.w500,
              outline: outline,
            ),
          ),
      ],
    );
  }
}

class _OutlinedSubtitleLine extends StatelessWidget {
  const _OutlinedSubtitleLine({
    required this.text,
    required this.fontSize,
    required this.fontWeight,
    required this.outline,
  });

  final String text;
  final double fontSize;
  final FontWeight fontWeight;
  final bool outline;

  @override
  Widget build(BuildContext context) {
    final base = TextStyle(
      fontSize: fontSize,
      fontWeight: fontWeight,
      height: 1.3,
      letterSpacing: 0.2,
    );
    final softShadow = Shadow(
      color: Colors.black.withValues(alpha: 0.72),
      blurRadius: math.max(3.0, fontSize * 0.28),
      offset: Offset(0, math.max(1.0, fontSize * 0.09)),
    );
    if (!outline) {
      return Text(
        text,
        textAlign: TextAlign.center,
        style: base.copyWith(
          color: Colors.white,
          shadows: [
            softShadow,
            Shadow(
              color: Colors.black.withValues(alpha: 0.55),
              blurRadius: math.max(1.5, fontSize * 0.08),
              offset: const Offset(0, 1),
            ),
          ],
        ),
      );
    }
    final strokeWidth = math.max(2.2, fontSize * 0.16);
    final stroke = Text(
      text,
      textAlign: TextAlign.center,
      style: base.copyWith(
        foreground: Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xF20A0A0A),
      ),
    );
    final fill = Text(
      text,
      textAlign: TextAlign.center,
      style: base.copyWith(
        color: Colors.white,
        shadows: [softShadow],
      ),
    );
    return Stack(
      alignment: Alignment.center,
      children: [stroke, fill],
    );
  }
}
