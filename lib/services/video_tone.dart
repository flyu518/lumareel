/// Five-axis picture tone controls mapped 1:1 to libmpv's native video
/// equalizer properties. Values use mpv's -100..100 scale with 0 = neutral.
class VideoToneSettings {
  const VideoToneSettings({
    this.brightness = 0,
    this.contrast = 0,
    this.saturation = 0,
    this.gamma = 0,
    this.hue = 0,
  });

  final int brightness;
  final int contrast;
  final int saturation;
  final int gamma;
  final int hue;

  static const VideoToneSettings neutral = VideoToneSettings();

  bool get isNeutral =>
      brightness == 0 &&
      contrast == 0 &&
      saturation == 0 &&
      gamma == 0 &&
      hue == 0;

  VideoToneSettings copyWith({
    int? brightness,
    int? contrast,
    int? saturation,
    int? gamma,
    int? hue,
  }) {
    return VideoToneSettings(
      brightness: brightness ?? this.brightness,
      contrast: contrast ?? this.contrast,
      saturation: saturation ?? this.saturation,
      gamma: gamma ?? this.gamma,
      hue: hue ?? this.hue,
    );
  }

  VideoToneSettings normalized() => VideoToneSettings(
    brightness: brightness.clamp(-100, 100),
    contrast: contrast.clamp(-100, 100),
    saturation: saturation.clamp(-100, 100),
    gamma: gamma.clamp(-100, 100),
    hue: hue.clamp(-100, 100),
  );

  Map<String, dynamic> toMap() => {
    'brightness': brightness,
    'contrast': contrast,
    'saturation': saturation,
    'gamma': gamma,
    'hue': hue,
  };

  static int _read(Object? raw) {
    if (raw is num) return raw.round().clamp(-100, 100);
    return int.tryParse('${raw ?? ''}'.trim())?.clamp(-100, 100) ?? 0;
  }

  factory VideoToneSettings.fromMap(Object? raw) {
    if (raw is! Map) return VideoToneSettings.neutral;
    return VideoToneSettings(
      brightness: _read(raw['brightness']),
      contrast: _read(raw['contrast']),
      saturation: _read(raw['saturation']),
      gamma: _read(raw['gamma']),
      hue: _read(raw['hue']),
    );
  }

  /// Properties for `NativePlayer.setProperty`. Values are decimal strings;
  /// libmpv accepts the same range for brightness/contrast/saturation/gamma/hue.
  Map<String, String> toMpvProperties() => {
    'brightness': '$brightness',
    'contrast': '$contrast',
    'saturation': '$saturation',
    'gamma': '$gamma',
    'hue': '$hue',
  };

  @override
  bool operator ==(Object other) =>
      other is VideoToneSettings &&
      other.brightness == brightness &&
      other.contrast == contrast &&
      other.saturation == saturation &&
      other.gamma == gamma &&
      other.hue == hue;

  @override
  int get hashCode => Object.hash(brightness, contrast, saturation, gamma, hue);

  @override
  String toString() =>
      'VideoToneSettings(b=$brightness, c=$contrast, s=$saturation, g=$gamma, h=$hue)';
}

class VideoTonePreset {
  const VideoTonePreset({
    required this.id,
    required this.label,
    required this.settings,
  });

  final String id;
  final String label;
  final VideoToneSettings settings;
}

/// Self-developed presets derived from the five mpv-native axes (not copied
/// from any third-party presets or LUTs).
const List<VideoTonePreset> videoTonePresets = [
  VideoTonePreset(
    id: 'original',
    label: '原片',
    settings: VideoToneSettings.neutral,
  ),
  VideoTonePreset(
    id: 'soft',
    label: '柔和',
    settings: VideoToneSettings(
      brightness: 2,
      contrast: -6,
      saturation: -8,
      gamma: 6,
    ),
  ),
  VideoTonePreset(
    id: 'vivid',
    label: '鲜明',
    settings: VideoToneSettings(contrast: 8, saturation: 16),
  ),
  VideoTonePreset(
    id: 'high_contrast',
    label: '高对比',
    settings: VideoToneSettings(brightness: -2, contrast: 18, saturation: 6),
  ),
  VideoTonePreset(
    id: 'cinematic',
    label: '电影',
    settings: VideoToneSettings(
      brightness: -2,
      contrast: 12,
      saturation: -6,
      gamma: 4,
    ),
  ),
];

String? videoTonePresetIdFor(VideoToneSettings settings) {
  for (final preset in videoTonePresets) {
    if (preset.settings == settings) return preset.id;
  }
  return null;
}

String videoToneSummary(VideoToneSettings settings) {
  if (settings.isNeutral) return '原片';
  final parts = <String>[];
  void add(String label, int value) {
    if (value == 0) return;
    parts.add('$label ${value > 0 ? '+' : ''}$value');
  }

  add('亮度', settings.brightness);
  add('对比度', settings.contrast);
  add('饱和度', settings.saturation);
  add('Gamma', settings.gamma);
  add('色相', settings.hue);
  return parts.join(' · ');
}
