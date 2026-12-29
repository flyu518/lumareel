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

/// One ffmpeg extraction plan for long-audio recognition. [includeMs] is the
/// part of the chunk whose timeline is assigned to this chunk; the remainder
/// ([lengthMs] - [includeMs], non-last chunks only) is read-ahead overlap so
/// Whisper has context around the boundary. The next chunk starts at
/// `startMs + includeMs`, so starts are contiguous without duplicated starts.
class AudioChunkPlan {
  const AudioChunkPlan({
    required this.index,
    required this.startMs,
    required this.lengthMs,
    required this.includeMs,
    required this.isLast,
  });

  final int index;
  final int startMs;
  final int lengthMs;
  final int includeMs;
  final bool isLast;
}

List<AudioChunkPlan> buildAudioChunkPlans({
  required int durationMs,
  required int chunkSeconds,
  required int overlapSeconds,
}) {
  if (durationMs <= 0) return const [];
  final chunkMs = (chunkSeconds.clamp(1, 3600)) * 1000;
  final overlapMs = (overlapSeconds.clamp(0, 10)) * 1000;
  final plans = <AudioChunkPlan>[];
  var startMs = 0;
  var index = 0;
  while (startMs < durationMs) {
    final remaining = durationMs - startMs;
    // Absorb a tiny trailing fragment into the final chunk instead of creating
    // a sub-second chunk (e.g. WAV headers/padding making 4.0s look like 4.001s).
    final toleranceMs = overlapMs < 250 ? 250 : overlapMs;
    final isLast = remaining <= chunkMs + toleranceMs;
    final includeMs = isLast ? remaining : chunkMs;
    final lengthMs = isLast
        ? remaining
        : (chunkMs + overlapMs < remaining ? chunkMs + overlapMs : remaining);
    plans.add(
      AudioChunkPlan(
        index: index,
        startMs: startMs,
        lengthMs: lengthMs,
        includeMs: includeMs,
        isLast: isLast,
      ),
    );
    startMs += includeMs;
    index++;
  }
  return plans;
}

/// Approximate duration of a 16 kHz mono 16-bit PCM WAV file. The pipeline and
/// unit tests only use this to decide whether long-audio chunking is needed.
int wavDurationMsFromBytes(int byteLength) {
  final dataBytes = (byteLength - 44).clamp(0, 1 << 50);
  return (dataBytes * 1000 / 32000).round();
}
