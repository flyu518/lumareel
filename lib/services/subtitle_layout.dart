import 'dart:math' as math;

/// Version of the persisted subtitle-position scale.
///
/// v2 changed the slider from "centre of the space above a bottom padding"
/// (which floated around the middle and bounced with cue height) to a
/// bottom-anchored position measured inside the real video picture:
/// 0 = lowest (just above the controls / bottom of the picture),
/// 100 = highest (below the top of the picture).
const int subtitlePositionLayoutVersion = 2;

/// Default slider value: lowest position. The user can still move subtitles up
/// with the slider; 0 is what a normal player does by default.
const double defaultSubtitlePosition = 0;

/// Legacy default value saved by builds before layout v2.
const double _legacyDefaultSubtitlePosition = 20;

/// Reads the persisted subtitle position and migrates the legacy default (20)
/// when the saved settings predate layout v2. Any other saved value is kept as
/// the user's own choice; later saves write [subtitlePositionLayoutVersion].
double loadSubtitlePosition(Object? raw, {Object? layoutVersion}) {
  final value =
      (raw as num?)?.toDouble() ?? defaultSubtitlePosition;
  final version = (layoutVersion as num?)?.toInt() ?? 1;
  final migrated =
      version < subtitlePositionLayoutVersion &&
          (value - _legacyDefaultSubtitlePosition).abs() < 0.01
      ? defaultSubtitlePosition
      : value;
  return migrated.clamp(0.0, 100.0).toDouble();
}

/// Top inset of a `BoxFit.contain` video inside a stage of
/// [stageWidth] × [stageHeight]. When the video is letterboxed vertically the
/// bottom inset equals this value, so subtitles can sit inside the picture
/// instead of floating in the black bar.
double subtitleVideoTopInset({
  required double stageWidth,
  required double stageHeight,
  double? aspectRatio,
}) {
  if (stageWidth <= 0 ||
      stageHeight <= 0 ||
      aspectRatio == null ||
      !aspectRatio.isFinite ||
      aspectRatio <= 0) {
    return 0;
  }
  final fittedWidth = math.min(stageWidth, stageHeight * aspectRatio);
  final fittedHeight = fittedWidth / aspectRatio;
  return math.max(0.0, (stageHeight - fittedHeight) / 2);
}

/// Distance from the bottom edge of the stage to the **bottom edge** of the
/// subtitle block.
///
/// The block is bottom-anchored: when a cue wraps to another line, or a
/// bilingual cue gains its second line, only the top edge moves upward. The
/// bottom edge stays put between cues, which is what native subtitle renderers
/// do and what removes the old "bounce" as the timeline advances.
///
/// [position] 0..100 moves the block from its lowest position to its highest.
/// [controlsVisible] lifts subtitles only by the part of the control bar that
/// actually overlaps the video (in windowed mode the controls usually sit in
/// the letterbox below the picture, so subtitles stay inside the picture).
/// [editingExtra] is additional bottom chrome (intro/outro or A-B editing bar)
/// the subtitles should clear while low.
double subtitleBottomOffset({
  required double stageWidth,
  required double stageHeight,
  required double position,
  required bool controlsVisible,
  double? videoAspectRatio,
  double controlsClearance = 104,
  double bottomGapFraction = 0.032,
  double minBottomGap = 14,
  double topReserve = 72,
  double editingExtra = 0,
}) {
  final width = math.max(0.0, stageWidth);
  final height = math.max(0.0, stageHeight);
  final topInset = subtitleVideoTopInset(
    stageWidth: width,
    stageHeight: height,
    aspectRatio: videoAspectRatio,
  );
  final topLimit = math.max(0.0, height - topInset - topReserve);
  final chrome =
      (controlsVisible ? controlsClearance : 0.0) +
      math.max(0.0, editingExtra);
  final gap = math.max(minBottomGap, height * bottomGapFraction);
  final lowest = math.min(math.max(topInset, chrome) + gap, topLimit);
  final t = position.clamp(0.0, 100.0) / 100.0;
  return lowest + (topLimit - lowest) * t;
}
