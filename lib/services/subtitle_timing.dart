/// Converts the playback position into the timestamp used to look up cues.
///
/// A positive delay means subtitles appear later: at playback position 10.0s
/// with a +0.5s delay we look up cues at 9.5s.
int subtitleLookupMs(int positionMs, double delayMs) =>
    positionMs - delayMs.round();

/// Human-readable delay label, e.g. `+0.5s`, `-0.1s`, `0.0s`.
String formatSubtitleDelay(double delayMs) {
  final ms = delayMs.round();
  if (ms == 0) return '0.0s';
  final sign = ms > 0 ? '+' : '-';
  return '$sign${(ms.abs() / 1000).toStringAsFixed(1)}s';
}
