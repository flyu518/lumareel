/// The special target-language value that means "transcribe only, do not
/// translate". Local Whisper can always produce this output without any cloud
/// API; cloud translation is only needed for the other target languages.
const String subtitleOriginalOnly = '仅识别原文';
const String subtitleDefaultTranslatedTarget = '简体中文';

String defaultSubtitleTargetLanguage({required bool cloudReady}) =>
    cloudReady ? subtitleDefaultTranslatedTarget : subtitleOriginalOnly;

String effectiveSubtitleTargetLanguage(
  String requested, {
  required bool cloudReady,
}) {
  final target = requested.trim();
  if (target.isEmpty || target == subtitleOriginalOnly) {
    return subtitleOriginalOnly;
  }
  return cloudReady ? target : subtitleOriginalOnly;
}

bool subtitleNeedsTranslation(String targetLanguage) =>
    targetLanguage.trim() != subtitleOriginalOnly;
