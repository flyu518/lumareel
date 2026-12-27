class PlaybackSegments {
  PlaybackSegments({
    this.introStartMs = 0,
    this.introEndMs = 0,
    this.outroStartMs = 0,
    this.outroEndMs = 0,
    this.outroDurationMs = 0,
    this.skipIntro = false,
    this.skipOutro = false,
  });

  int introStartMs;
  int introEndMs;
  int outroStartMs;
  int outroEndMs;
  /// Length of the outro measured from the end of the video (e.g. last 30s).
  /// 0 means absolute outroStartMs / outroEndMs are used. This relative value
  /// keeps "skip the last N seconds" correct across episodes of any duration.
  int outroDurationMs;
  bool skipIntro;
  bool skipOutro;

  bool get hasIntro => introEndMs > introStartMs;
  /// An [outroEndMs] of 0 means "to the end of whichever video is playing".
  /// This keeps inherited settings valid across episodes with different
  /// durations; older positive values remain supported.
  bool get hasOutro =>
      outroDurationMs > 0 ||
      outroEndMs > outroStartMs ||
      (outroEndMs == 0 && outroStartMs > 0);

  /// Resolves the outro start for a concrete video. A positive
  /// [outroDurationMs] counts back from the end, so different episode durations
  /// do not need different settings. Older absolute values remain supported.
  int resolvedOutroStartMs(int videoDurationMs) {
    if (outroDurationMs > 0) {
      if (videoDurationMs <= 0) return 0;
      final start = videoDurationMs - outroDurationMs;
      return start < 0 ? 0 : start;
    }
    return outroStartMs;
  }

  /// Resolves the outro end for a concrete video. A stored 0 means the video's
  /// end, so a saved / inherited "skip to the end" follows different durations.
  int resolvedOutroEndMs(int videoDurationMs) {
    if (outroDurationMs > 0) return videoDurationMs > 0 ? videoDurationMs : 0;
    if (outroEndMs > 0) return outroEndMs;
    return videoDurationMs > 0 ? videoDurationMs : 0;
  }

  Map<String, dynamic> toMap() => {
        'intro_start_ms': introStartMs,
        'intro_end_ms': introEndMs,
        'outro_start_ms': outroStartMs,
        'outro_end_ms': outroEndMs,
        'outro_duration_ms': outroDurationMs,
        'skip_intro': skipIntro ? 1 : 0,
        'skip_outro': skipOutro ? 1 : 0,
      };

  factory PlaybackSegments.fromMap(Map<String, dynamic> map) => PlaybackSegments(
        introStartMs: (map['intro_start_ms'] as int?) ?? 0,
        introEndMs: (map['intro_end_ms'] as int?) ?? 0,
        outroStartMs: (map['outro_start_ms'] as int?) ?? 0,
        outroEndMs: (map['outro_end_ms'] as int?) ?? 0,
        outroDurationMs: (map['outro_duration_ms'] as int?) ?? 0,
        skipIntro: (map['skip_intro'] as int? ?? 0) == 1,
        skipOutro: (map['skip_outro'] as int? ?? 0) == 1,
      );
}

/// Orders the other episodes of a series for intro/outro fallback.
///
/// Previous episodes come first (closest to the current one), followed by the
/// remaining episodes in series order. Used so an unsaved episode inherits the
/// previous episode's saved intro/outro during binge-watching.
List<String> segmentFallbackCandidates(
  List<String> episodePaths,
  String currentPath,
) {
  final index = episodePaths.indexOf(currentPath);
  if (index < 0) {
    return [
      for (final path in episodePaths)
        if (path != currentPath) path,
    ];
  }
  return [
    for (var i = index - 1; i >= 0; i--) episodePaths[i],
    for (var i = index + 1; i < episodePaths.length; i++) episodePaths[i],
  ];
}
