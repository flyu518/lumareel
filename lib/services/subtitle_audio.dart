/// Audio preparation options for subtitle recognition.
///
/// These filters make speech more likely to survive loud breathing / moaning /
/// screaming peaks by reducing low-frequency rumble, gently denoising and
/// compressing the dynamic range before a soft limiter. They cannot isolate
/// overlapping voices from loud non-speech vocalisations, but they improve
/// Whisper's input without altering the original video or saved files.
enum SubtitleAudioEnhanceMode { off, light, voice }

SubtitleAudioEnhanceMode subtitleAudioEnhanceModeFromSetting(Object? raw) {
  final value = raw?.toString().trim().toLowerCase() ?? '';
  return switch (value) {
    'off' || 'none' || '0' => SubtitleAudioEnhanceMode.off,
    'voice' || 'strong' || '2' => SubtitleAudioEnhanceMode.voice,
    _ => SubtitleAudioEnhanceMode.light,
  };
}

String subtitleAudioEnhanceLabel(SubtitleAudioEnhanceMode mode) {
  return switch (mode) {
    SubtitleAudioEnhanceMode.off => '关闭',
    SubtitleAudioEnhanceMode.light => '轻量',
    SubtitleAudioEnhanceMode.voice => '人声优先',
  };
}

/// ffmpeg `-af` filter chain, or an empty string when enhancement is off.
String subtitleAudioFilterChain(SubtitleAudioEnhanceMode mode) {
  return switch (mode) {
    SubtitleAudioEnhanceMode.off => '',
    SubtitleAudioEnhanceMode.light =>
      'highpass=f=80,lowpass=f=8000,'
          'acompressor=threshold=0.10:ratio=3:attack=10:release=150:makeup=1,'
          'alimiter=limit=0.95:attack=5:release=80:latency=1',
    SubtitleAudioEnhanceMode.voice =>
      'highpass=f=100,lowpass=f=7500,'
          'afftdn=nr=12:nf=-45,'
          'acompressor=threshold=0.06:ratio=4:attack=6:release=120:makeup=1.5,'
          'alimiter=limit=0.92:attack=5:release=60:latency=1',
  };
}
