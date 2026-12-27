/// Three-state playback loop mode, cycled from the player controls:
/// off → list loop → single-video repeat → off.
enum PlaybackLoopMode { off, list, single }

extension PlaybackLoopModeInfo on PlaybackLoopMode {
  PlaybackLoopMode get next => switch (this) {
    PlaybackLoopMode.off => PlaybackLoopMode.list,
    PlaybackLoopMode.list => PlaybackLoopMode.single,
    PlaybackLoopMode.single => PlaybackLoopMode.off,
  };

  String get label => switch (this) {
    PlaybackLoopMode.off => '不循环',
    PlaybackLoopMode.list => '列表循环',
    PlaybackLoopMode.single => '单视频循环',
  };

  String get shortLabel => switch (this) {
    PlaybackLoopMode.off => '不循环',
    PlaybackLoopMode.list => '列表',
    PlaybackLoopMode.single => '单视频',
  };

  String get description => switch (this) {
    PlaybackLoopMode.off => '当前视频播完暂停，不自动播放下一集',
    PlaybackLoopMode.list => '当前视频播完自动下一集，最后一集回到第一集',
    PlaybackLoopMode.single => '当前视频播完自动从头重播，不切到下一集',
  };

  /// Tooltip for the single cycle button (describes current mode + next mode).
  String get cycleTooltip => switch (this) {
    PlaybackLoopMode.off => '不循环：播完暂停（点击切换为列表循环）',
    PlaybackLoopMode.list => '列表循环：播完自动下一集（点击切换为单视频循环）',
    PlaybackLoopMode.single => '单视频循环：当前视频播完自动重播（点击切换为不循环）',
  };
}
