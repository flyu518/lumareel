class PlaybackSegments {
  PlaybackSegments({
    this.introStartMs = 0,
    this.introEndMs = 0,
    this.outroStartMs = 0,
    this.outroEndMs = 0,
    this.skipIntro = false,
    this.skipOutro = false,
  });

  int introStartMs;
  int introEndMs;
  int outroStartMs;
  int outroEndMs;
  bool skipIntro;
  bool skipOutro;

  bool get hasIntro => introEndMs > introStartMs;
  bool get hasOutro => outroEndMs > outroStartMs;

  Map<String, dynamic> toMap() => {
        'intro_start_ms': introStartMs,
        'intro_end_ms': introEndMs,
        'outro_start_ms': outroStartMs,
        'outro_end_ms': outroEndMs,
        'skip_intro': skipIntro ? 1 : 0,
        'skip_outro': skipOutro ? 1 : 0,
      };

  factory PlaybackSegments.fromMap(Map<String, dynamic> map) => PlaybackSegments(
        introStartMs: (map['intro_start_ms'] as int?) ?? 0,
        introEndMs: (map['intro_end_ms'] as int?) ?? 0,
        outroStartMs: (map['outro_start_ms'] as int?) ?? 0,
        outroEndMs: (map['outro_end_ms'] as int?) ?? 0,
        skipIntro: (map['skip_intro'] as int? ?? 0) == 1,
        skipOutro: (map['skip_outro'] as int? ?? 0) == 1,
      );
}
