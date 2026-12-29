/// Playback preference and diagnostic helpers (0.37.17).
///
/// These are pure Dart models so persistence, chapter navigation and speed
/// labels can be unit tested without a running libmpv instance.
library;

/// ReplayGain modes exposed by mpv. [mpvValue] is passed to the `replaygain`
/// property; unknown persisted values fall back to [off].
enum ReplayGainMode { off, track, album }

extension ReplayGainModeX on ReplayGainMode {
  String get label => switch (this) {
    ReplayGainMode.off => '关闭',
    ReplayGainMode.track => '曲目',
    ReplayGainMode.album => '专辑',
  };

  String get mpvValue => switch (this) {
    ReplayGainMode.off => 'no',
    ReplayGainMode.track => 'track',
    ReplayGainMode.album => 'album',
  };

  String get description => switch (this) {
    ReplayGainMode.off => '不根据文件内的响度标签调整音量',
    ReplayGainMode.track => '按当前文件的曲目 ReplayGain 标签调整',
    ReplayGainMode.album => '按专辑 ReplayGain 标签调整',
  };
}

ReplayGainMode replayGainModeFromSetting(Object? raw) {
  final value = '${raw ?? ''}'.trim().toLowerCase();
  for (final mode in ReplayGainMode.values) {
    if (mode.name == value || mode.mpvValue == value) return mode;
  }
  return ReplayGainMode.off;
}

/// Per-video audio track preference. `trackId` is tried first; `language` /
/// `title` are fallbacks when a container renumbers its tracks; `order` is the
/// 0-based position among non-auto audio tracks.
class AudioTrackMemory {
  const AudioTrackMemory({
    required this.trackId,
    this.language = '',
    this.title = '',
    this.order = 0,
  });

  final String trackId;
  final String language;
  final String title;
  final int order;

  AudioTrackMemory normalized() => AudioTrackMemory(
    trackId: trackId.trim(),
    language: language.trim(),
    title: title.trim(),
    order: order < 0 ? 0 : order,
  );

  Map<String, Object?> toMap() => {
    'trackId': trackId,
    'language': language,
    'title': title,
    'order': order,
  };

  factory AudioTrackMemory.fromMap(Object? raw) {
    if (raw is! Map) return const AudioTrackMemory(trackId: '');
    final order = raw['order'];
    return AudioTrackMemory(
      trackId: '${raw['trackId'] ?? ''}'.trim(),
      language: '${raw['language'] ?? ''}'.trim(),
      title: '${raw['title'] ?? ''}'.trim(),
      order: order is num ? order.toInt().clamp(0, 1000).toInt() : 0,
    ).normalized();
  }

  @override
  bool operator ==(Object other) =>
      other is AudioTrackMemory &&
      other.trackId == trackId &&
      other.language == language &&
      other.title == title &&
      other.order == order;

  @override
  int get hashCode => Object.hash(trackId, language, title, order);

  @override
  String toString() =>
      'AudioTrackMemory(trackId: $trackId, language: $language, title: $title, order: $order)';
}

/// One embedded chapter reported by mpv (`chapter-list/N/title` and `/time`).
class PlaybackChapter {
  const PlaybackChapter({
    required this.index,
    required this.title,
    required this.timeMs,
  });

  final int index;
  final String title;
  final int timeMs;

  String get displayTitle {
    final cleaned = title.trim();
    return cleaned.isEmpty ? '第 ${index + 1} 章' : cleaned;
  }

  @override
  bool operator ==(Object other) =>
      other is PlaybackChapter &&
      other.index == index &&
      other.title == title &&
      other.timeMs == timeMs;

  @override
  int get hashCode => Object.hash(index, title, timeMs);

  @override
  String toString() =>
      'PlaybackChapter(index: $index, title: $title, timeMs: $timeMs)';
}

/// Index of the chapter active at [positionMs], or -1 when empty/not yet
/// reached (e.g. the first chapter starts after position 0).
int chapterIndexAt(List<PlaybackChapter> chapters, int positionMs) {
  var current = -1;
  for (var i = 0; i < chapters.length; i++) {
    if (chapters[i].timeMs <= positionMs) {
      current = i;
    } else {
      break;
    }
  }
  return current;
}

/// The next chapter after [positionMs]; when before the first chapter this
/// returns the first one, and at/after the last it returns null.
PlaybackChapter? nextPlaybackChapter(
  List<PlaybackChapter> chapters,
  int positionMs,
) {
  if (chapters.isEmpty) return null;
  final index = chapterIndexAt(chapters, positionMs);
  final next = index < 0 ? 0 : index + 1;
  return next < chapters.length ? chapters[next] : null;
}

/// The chapter before the currently active one, or null at/before the first.
PlaybackChapter? previousPlaybackChapter(
  List<PlaybackChapter> chapters,
  int positionMs,
) {
  final index = chapterIndexAt(chapters, positionMs);
  if (index <= 0) return null;
  return chapters[index - 1];
}

/// Formats the global audio delay (mpv `audio-delay`, positive = sound later).
String formatAudioDelayMs(int ms) {
  if (ms == 0) return '0.0 s';
  final sign = ms > 0 ? '+' : '-';
  return '$sign${(ms.abs() / 1000).toStringAsFixed(1)} s';
}

/// Compact label such as `1.0x`, `0.75x` or `1.25x`.
String formatPlaybackSpeed(double speed) {
  final fixed = speed.toStringAsFixed(2);
  var trimmed = fixed.replaceFirst(RegExp(r'0+$'), '');
  if (trimmed.endsWith('.')) trimmed = '${trimmed}0';
  return '${trimmed}x';
}

/// Snapshot of current playback diagnostics read from libmpv. Does not contain
/// file paths, media titles, URLs or credentials.
class PlaybackDiagnostics {
  const PlaybackDiagnostics({
    this.hwdecCurrent = '',
    this.hwdecRequested = '',
    this.vo = '',
    this.pixelFormat = '',
    this.primaries = '',
    this.gamma = '',
    this.sigPeak = '',
    this.videoCodec = '',
    this.audioCodec = '',
    this.containerFps = '',
    this.estimatedVfFps = '',
    this.frameDrops = 0,
    this.decoderDrops = 0,
    this.width = 0,
    this.height = 0,
    this.audioChannels = 0,
    this.firstFrameMs,
    this.isHdr = false,
  });

  final String hwdecCurrent;
  final String hwdecRequested;
  final String vo;
  final String pixelFormat;
  final String primaries;
  final String gamma;
  final String sigPeak;
  final String videoCodec;
  final String audioCodec;
  final String containerFps;
  final String estimatedVfFps;
  final int frameDrops;
  final int decoderDrops;
  final int width;
  final int height;
  final int audioChannels;
  final int? firstFrameMs;
  final bool isHdr;

  String get resolution => width > 0 && height > 0 ? '$width×$height' : '未知';

  String _orDash(String value) => value.trim().isEmpty ? '—' : value.trim();

  /// Plain-text block suitable for pasting into an issue report.
  String toCopyText({String version = ''}) {
    final header = version.trim().isEmpty
        ? 'Lumareel 播放诊断'
        : 'Lumareel 播放诊断 · ${version.trim()}';
    return [
      header,
      '硬解：hwdec-current=${_orDash(hwdecCurrent)} · hwdec=${_orDash(hwdecRequested)} · VO=${_orDash(vo)}',
      '视频：$resolution · 编码=${_orDash(videoCodec)} · 像素格式=${_orDash(pixelFormat)} · 色彩=${_orDash(primaries)}/${_orDash(gamma)} · sig-peak=${_orDash(sigPeak)} · HDR=${isHdr ? '是' : '否'}',
      '帧率：容器=${_orDash(containerFps)} · 估算 vf=${_orDash(estimatedVfFps)} · 丢帧=$frameDrops · 解码丢帧=$decoderDrops',
      '首帧耗时（打开→首次上报画面尺寸，近似）：${firstFrameMs == null ? '—' : '$firstFrameMs ms'}',
      '音频：编码=${_orDash(audioCodec)} · 声道=${audioChannels > 0 ? audioChannels : '—'}',
      '说明：数值来自当前 libmpv；本文本不包含文件路径、标题、URL 或密钥。',
    ].join('\n');
  }
}
