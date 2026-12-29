/// Picture tone controls.
///
/// Five primary axes (brightness / contrast / saturation / gamma / hue) map
/// directly to libmpv video equalizer properties. Four optional axes
/// (temperature / highlights / shadows / sharpness) and a user-selected
/// `.cube` LUT are rendered through a self-built FFmpeg `lavfi` chain applied
/// as an mpv `vf` filter. All presets are original Lumareel parameters.
///
/// NOTE: the lavfi `vf` route is currently disabled. On real 1080p / H.264
/// files in this libmpv / media_kit build, applying any lavfi filter freezes
/// video and progress while audio keeps playing. The native five-axis path is
/// stable, so [videoToneRealtimeFiltersEnabled] is false and presets are
/// native-only until a GLSL / GPU route is implemented.
const bool videoToneRealtimeFiltersEnabled = false;

class VideoToneSettings {
  const VideoToneSettings({
    this.brightness = 0,
    this.contrast = 0,
    this.saturation = 0,
    this.gamma = 0,
    this.hue = 0,
    this.temperature = 0,
    this.highlights = 0,
    this.shadows = 0,
    this.sharpness = 0,
    this.lutPath = '',
    this.lutStrength = 100,
  });

  final int brightness;
  final int contrast;
  final int saturation;
  final int gamma;
  final int hue;
  final int temperature;
  final int highlights;
  final int shadows;
  final int sharpness;

  /// Absolute path to a user-imported `.cube` LUT; empty means no LUT.
  final String lutPath;
  final int lutStrength;

  static const VideoToneSettings neutral = VideoToneSettings();

  bool get usesLut => lutPath.trim().isNotEmpty && lutStrength > 0;

  bool get isNeutral =>
      brightness == 0 &&
      contrast == 0 &&
      saturation == 0 &&
      gamma == 0 &&
      hue == 0 &&
      temperature == 0 &&
      highlights == 0 &&
      shadows == 0 &&
      sharpness == 0 &&
      !usesLut;

  bool get hasNativeAxes =>
      brightness != 0 ||
      contrast != 0 ||
      saturation != 0 ||
      gamma != 0 ||
      hue != 0;

  bool get hasFilterAxes =>
      temperature != 0 ||
      highlights != 0 ||
      shadows != 0 ||
      sharpness != 0 ||
      usesLut;

  VideoToneSettings copyWith({
    int? brightness,
    int? contrast,
    int? saturation,
    int? gamma,
    int? hue,
    int? temperature,
    int? highlights,
    int? shadows,
    int? sharpness,
    String? lutPath,
    int? lutStrength,
  }) {
    return VideoToneSettings(
      brightness: brightness ?? this.brightness,
      contrast: contrast ?? this.contrast,
      saturation: saturation ?? this.saturation,
      gamma: gamma ?? this.gamma,
      hue: hue ?? this.hue,
      temperature: temperature ?? this.temperature,
      highlights: highlights ?? this.highlights,
      shadows: shadows ?? this.shadows,
      sharpness: sharpness ?? this.sharpness,
      lutPath: lutPath ?? this.lutPath,
      lutStrength: lutStrength ?? this.lutStrength,
    );
  }

  VideoToneSettings normalized() => VideoToneSettings(
    brightness: brightness.clamp(-100, 100),
    contrast: contrast.clamp(-100, 100),
    saturation: saturation.clamp(-100, 100),
    gamma: gamma.clamp(-100, 100),
    hue: hue.clamp(-100, 100),
    temperature: temperature.clamp(-100, 100),
    highlights: highlights.clamp(-100, 100),
    shadows: shadows.clamp(-100, 100),
    sharpness: sharpness.clamp(-100, 100),
    lutPath: lutPath.trim(),
    lutStrength: lutStrength.clamp(0, 100),
  );

  /// Effective settings for playback. While realtime filters are disabled,
  /// extra axes / LUT values are kept in the model for forward compatibility
  /// but never sent to mpv.
  VideoToneSettings forPlayback() {
    final normalized = this.normalized();
    if (videoToneRealtimeFiltersEnabled) return normalized;
    return normalized.copyWith(
      temperature: 0,
      highlights: 0,
      shadows: 0,
      sharpness: 0,
      lutPath: '',
      lutStrength: 100,
    );
  }

  Map<String, dynamic> toMap() => {
    'brightness': brightness,
    'contrast': contrast,
    'saturation': saturation,
    'gamma': gamma,
    'hue': hue,
    'temperature': temperature,
    'highlights': highlights,
    'shadows': shadows,
    'sharpness': sharpness,
    'lutPath': lutPath,
    'lutStrength': lutStrength,
  };

  static int _read(Object? raw) {
    if (raw is num) return raw.round().clamp(-100, 100);
    return int.tryParse('${raw ?? ''}'.trim())?.clamp(-100, 100) ?? 0;
  }

  factory VideoToneSettings.fromMap(Object? raw) {
    if (raw is! Map) return VideoToneSettings.neutral;
    final rawStrength = raw['lutStrength'];
    final strength = rawStrength is num
        ? rawStrength.round().clamp(0, 100)
        : int.tryParse('${rawStrength ?? ''}'.trim())?.clamp(0, 100) ?? 100;
    return VideoToneSettings(
      brightness: _read(raw['brightness']),
      contrast: _read(raw['contrast']),
      saturation: _read(raw['saturation']),
      gamma: _read(raw['gamma']),
      hue: _read(raw['hue']),
      temperature: _read(raw['temperature']),
      highlights: _read(raw['highlights']),
      shadows: _read(raw['shadows']),
      sharpness: _read(raw['sharpness']),
      lutPath: (raw['lutPath']?.toString() ?? '').trim(),
      lutStrength: strength,
    );
  }

  /// Properties for `NativePlayer.setProperty` on the five native axes.
  Map<String, String> toMpvProperties() => {
    'brightness': '$brightness',
    'contrast': '$contrast',
    'saturation': '$saturation',
    'gamma': '$gamma',
    'hue': '$hue',
  };

  bool hasSameAxes(VideoToneSettings other) =>
      other.brightness == brightness &&
      other.contrast == contrast &&
      other.saturation == saturation &&
      other.gamma == gamma &&
      other.hue == hue &&
      other.temperature == temperature &&
      other.highlights == highlights &&
      other.shadows == shadows &&
      other.sharpness == sharpness;

  @override
  bool operator ==(Object other) =>
      other is VideoToneSettings &&
      hasSameAxes(other) &&
      other.lutPath.trim() == lutPath.trim() &&
      other.lutStrength == lutStrength;

  @override
  int get hashCode => Object.hash(
    brightness,
    contrast,
    saturation,
    gamma,
    hue,
    temperature,
    highlights,
    shadows,
    sharpness,
    lutPath.trim(),
    lutStrength,
  );

  @override
  String toString() =>
      'VideoToneSettings(b=$brightness, c=$contrast, s=$saturation, g=$gamma, h=$hue, temp=$temperature, hi=$highlights, sh=$shadows, sharp=$sharpness, lut=$lutPath@$lutStrength)';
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

/// Self-developed presets (not copied from any third-party presets or LUTs).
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
    if (preset.settings.hasSameAxes(settings)) return preset.id;
  }
  return null;
}

/// One-tap preset used by the playback-tools quick tone section. Unlike the
/// full tone dialog (which preserves the current LUT for every preset), the
/// quick "原片" chip clears all axes and the LUT so it can be used as a true
/// neutral reference; other presets keep the current LUT / strength.
VideoToneSettings quickTonePresetFor(
  VideoTonePreset preset,
  VideoToneSettings current,
) {
  if (preset.id == 'original') return VideoToneSettings.neutral;
  return preset.settings
      .copyWith(lutPath: current.lutPath, lutStrength: current.lutStrength)
      .forPlayback();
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
  add('色温', settings.temperature);
  add('高光', settings.highlights);
  add('阴影', settings.shadows);
  add('锐化', settings.sharpness);
  if (settings.usesLut) {
    final pathParts = settings.lutPath
        .replaceAll('\\', '/')
        .split('/')
        .where((part) => part.isNotEmpty)
        .toList();
    final name = pathParts.isEmpty ? null : pathParts.last;
    parts.add('LUT ${name ?? '自定义'} ${settings.lutStrength}%');
  }
  return parts.join(' · ');
}

String _formatCurvePoint(double value) {
  final text = value.toStringAsFixed(3);
  final trimmed = text
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
  return trimmed.isEmpty ? '0' : trimmed;
}

/// Builds the FFmpeg `lavfi` graph for the optional axes + LUT. Returns an
/// empty string when only the five native axes (or nothing) are active.
/// The returned graph is passed to libmpv as `vf=lavfi=[<graph>]`; the LUT path
/// is copied safely into single quotes with forward slashes.
String videoToneFilterChain(VideoToneSettings settings) {
  final s = settings.normalized();
  final filters = <String>[];
  if (s.temperature != 0) {
    final kelvin = (6500 + s.temperature * 18).clamp(3500, 10000).round();
    filters.add('colortemperature=temperature=$kelvin:pl=0.5');
  }
  if (s.highlights != 0 || s.shadows != 0) {
    final low = s.shadows / 100.0;
    final high = s.highlights / 100.0;
    final p0 = _formatCurvePoint((low * 0.06).clamp(0.0, 0.16));
    final p25 = _formatCurvePoint((0.25 + low * 0.06).clamp(0.12, 0.40));
    final p75 = _formatCurvePoint((0.75 + high * 0.08).clamp(0.58, 0.90));
    final p100 = _formatCurvePoint((1.0 + high * 0.02).clamp(0.90, 1.0));
    filters.add("curves=master='0/$p0 0.25/$p25 0.5/0.5 0.75/$p75 1/$p100'");
  }
  if (s.sharpness != 0) {
    final amount = (s.sharpness / 100.0 * 1.2).clamp(-2.0, 5.0);
    filters.add('unsharp=5:5:${amount.toStringAsFixed(2)}:5:5:0');
  }
  final lut = s.lutPath.trim();
  if (lut.isNotEmpty && s.lutStrength > 0) {
    final escaped = lut.replaceAll('\\', '/').replaceAll("'", r"'\''");
    final lutFilter = "lut3d=file='$escaped':interp=tetrahedral";
    if (s.lutStrength >= 100) {
      filters.add(lutFilter);
      return filters.join(',');
    }
    final prefix = filters.isEmpty ? '' : '${filters.join(',')},';
    return '$prefix'
        'split=2[toneA][toneB];'
        '[toneB]$lutFilter[toneC];'
        '[toneA][toneC]blend=all_mode=normal:all_opacity=${(s.lutStrength / 100.0).toStringAsFixed(2)}';
  }
  return filters.join(',');
}

/// Conservative HDR detector from libmpv `video-params/*` values. Used only to
/// protect HDR sources from automatic global tone; explicit per-video tone is
/// still allowed.
bool mpvParamsIndicateHdr({String? primaries, String? gamma, String? sigPeak}) {
  final p = (primaries ?? '').toLowerCase();
  final g = (gamma ?? '').toLowerCase();
  if (p.contains('bt.2020') || p.contains('bt2020')) return true;
  if (g.contains('pq') || g.contains('hlg') || g.contains('smpte2084')) {
    return true;
  }
  final peak = double.tryParse((sigPeak ?? '').trim());
  return peak != null && peak.isFinite && peak > 1.05;
}
