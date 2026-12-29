/// Post-translation quality gate for subtitle lines.
///
/// Inspired by the categories observed in Transub Player (prompt leakage,
/// meta talk, refusal, numbered output, extreme repetition and target-script
/// mismatch), but implemented independently and conservatively. The gate runs
/// before the existing subtitle cleaning / term-remap passes; an empty result
/// tells the pipeline to fall back to the source line.
class TranslationQualityResult {
  const TranslationQualityResult({
    required this.text,
    this.promptLeak = false,
    this.refusal = false,
    this.wrongScript = false,
    this.numberingCleaned = false,
    this.repetitionCleaned = false,
  });

  final String text;
  final bool promptLeak;
  final bool refusal;
  final bool wrongScript;
  final bool numberingCleaned;
  final bool repetitionCleaned;

  bool get hadIssue =>
      promptLeak ||
      refusal ||
      wrongScript ||
      numberingCleaned ||
      repetitionCleaned;
}

final List<RegExp> _refusalPatterns = [
  RegExp(
    r'^(?:抱歉|对不起|很遗憾|不好意思)[^。！？\n]{0,30}(?:无法|不能|不便|拒绝)[^。！？\n]{0,40}(?:翻译|协助|提供|完成|处理|满足)[^。！？\n]{0,24}[。.!！]?$',
    caseSensitive: false,
  ),
  RegExp(
    r'^(?:我(?:是|作为)[^。\n]{0,12}(?:AI|人工智能|语言模型)[^。！？\n]{0,60})[。.!！]?$',
    caseSensitive: false,
  ),
  RegExp(
    r'^(?:I(?:\s+am|’m|\u2019m|\u0027m)?\s+sorry|I\s+apologize|I\s+can(?:\u2019t|\u0027t|not)|I\s+am\s+unable|As\s+an\s+AI|I(?:\s+am|’m|\u2019m|\u0027m)?\s+(?:a|an)\s+(?:AI|language\s+model))[^.!\n]{0,120}(?:translate|assist|help|comply|provide|do\s+that)?[.!]?$',
    caseSensitive: false,
  ),
];

final List<RegExp> _promptLeakPatterns = [
  RegExp(
    r'^(?:以下是|下面是|这是)?(?:翻译|译文|翻译结果|中文翻译|简体中文翻译|繁體中文翻譯|日本語訳|translation|translations)(?:如下|结果)?\s*[:：]\s*',
    caseSensitive: false,
  ),
  RegExp(
    r'^(?:根据|按照|依据)(?:以下|上述)?(?:术语表|词汇表)[^。！？\n:：]{0,40}[:：]\s*',
    caseSensitive: false,
  ),
  RegExp(
    r'^(?:here\s+(?:is|are)\s+(?:the\s+)?(?:translation|translations|translated\s+(?:text|subtitles?))|translated\s+text|output)\s*[:：]\s*',
    caseSensitive: false,
  ),
  RegExp(
    r'^(?:(?:sure|okay|of\s+course)[,，!！]?\s*)?here\s+(?:is|are)\s+(?:the\s+)?(?:translation|translations|translated\s+(?:text|subtitles?))\s*[:：]\s*',
    caseSensitive: false,
  ),
  RegExp(r'^(?:只输出译文|只输出翻译|只返回译文|不要编号|不要解释|不要添加说明)[。.!！:：\s]*'),
  RegExp(r'^(?:翻译的行数是|行数|备注|附注|说明|注)\s*[:：]\s*'),
];

final RegExp _metaOnlyPattern = RegExp(
  r'^[^。！？\n]{0,100}(?:只输出译文|不要编号|不要解释|不要添加说明|翻译如下|译文如下|根据以下术语表|严格按.*(?:JSON|格式)|翻译的行数是|按汉化组习惯|忠实语气模式|严禁净化)[^。！？\n]{0,40}[。.!！]?$',
  caseSensitive: false,
);

final RegExp _trailingNotePattern = RegExp(
  r'\s*[（(【\[][^）)】\]]{0,100}(?:注|说明|备注|术语|译文|翻译|Note|Translation)[^）)】\]]{0,100}[）)】\]]\s*$',
  caseSensitive: false,
);

/// Conservative script heuristic used only to reject obviously wrong-language
/// output (e.g. an English target receiving a Chinese sentence). Short strings
/// or mixed proper nouns are not rejected.
bool looksLikeWrongTargetScript(String text, String targetLanguage) {
  final chars = RegExp(r'[A-Za-z\u3040-\u30ff\u3400-\u9fff\uac00-\ud7af]')
      .allMatches(text)
      .map((match) => match.group(0)!)
      .toList();
  if (chars.length < 4) return false;
  var latin = 0;
  var kana = 0;
  var cjk = 0;
  var hangul = 0;
  for (final char in chars) {
    final code = char.runes.first;
    if (code >= 0x30 && code <= 0x7A) {
      latin++;
    } else if (code >= 0x3040 && code <= 0x30FF) {
      kana++;
    } else if (code >= 0x3400 && code <= 0x9FFF) {
      cjk++;
    } else if (code >= 0xAC00 && code <= 0xD7AF) {
      hangul++;
    }
  }
  final total = chars.length;
  final target = targetLanguage.trim().toLowerCase();
  if (target.contains('english')) {
    return (cjk + kana + hangul) / total > 0.6;
  }
  if (target.contains('中文') || target.contains('chinese')) {
    return (kana + hangul) / total > 0.5 || latin / total > 0.85;
  }
  if (target.contains('日本語') || target.contains('japanese')) {
    return (kana + cjk) == 0 && latin / total > 0.85;
  }
  if (target.contains('한국어') || target.contains('korean')) {
    return hangul == 0 && latin / total > 0.85;
  }
  return false;
}

/// Cleans a translated line and reports whether a quality issue was found.
/// Returns an empty [text] for refusal / wrong-script output so the pipeline
/// can fall back to the source line; other issues are stripped in place.
TranslationQualityResult sanitizeTranslationOutput(
  String raw, {
  required String targetLanguage,
}) {
  final original = raw.trim();
  if (original.isEmpty) return const TranslationQualityResult(text: '');
  if (_refusalPatterns.any((pattern) => pattern.hasMatch(original))) {
    return const TranslationQualityResult(text: '', refusal: true);
  }
  var working = original;
  var promptLeak = false;
  for (var pass = 0; pass < 3; pass++) {
    var changed = false;
    for (final pattern in _promptLeakPatterns) {
      final next = working.replaceFirst(pattern, '').trim();
      if (next != working) {
        working = next;
        promptLeak = true;
        changed = true;
        break;
      }
    }
    if (!changed) break;
  }
  final withoutNote = working.replaceFirst(_trailingNotePattern, '').trim();
  if (withoutNote != working) {
    working = withoutNote;
    promptLeak = true;
  }
  if (working.isNotEmpty && _metaOnlyPattern.hasMatch(working)) {
    return TranslationQualityResult(text: '', promptLeak: true);
  }
  if (working.isEmpty) {
    return TranslationQualityResult(text: '', promptLeak: promptLeak);
  }

  var numberingCleaned = false;
  final withoutNumbering = working.replaceFirst(
    RegExp(r'^\s*(?:\d{1,3}\s*[.、．:：)）]|[-*•]\s+)\s*'),
    '',
  );
  if (withoutNumbering != working && withoutNumbering.trim().isNotEmpty) {
    working = withoutNumbering.trim();
    numberingCleaned = true;
  }

  var repetitionCleaned = false;
  String collapse(String input, RegExp pattern) {
    final next = input.replaceAllMapped(pattern, (match) {
      final group = match.group(1);
      return group ?? match.group(0)!;
    });
    if (next != input) repetitionCleaned = true;
    return next;
  }

  working = collapse(
    working,
    RegExp(r'(\S{1,16})(?:[\s\u3000、，,]+\1){3,}', unicode: true),
  );
  working = collapse(
    working,
    RegExp(r'(.{5,28}?)(?:[\s\u3000、，,]+\1){2,}', unicode: true),
  );
  working = collapse(
    working,
    RegExp(r'([\u3040-\u30ff\u4e00-\u9fffA-Za-z])\1{4,}', unicode: true),
  );
  working = working.trim();

  if (working.isEmpty) {
    return TranslationQualityResult(
      text: '',
      promptLeak: promptLeak,
      numberingCleaned: numberingCleaned,
      repetitionCleaned: repetitionCleaned,
    );
  }
  if (looksLikeWrongTargetScript(working, targetLanguage)) {
    return TranslationQualityResult(
      text: '',
      promptLeak: promptLeak,
      wrongScript: true,
      numberingCleaned: numberingCleaned,
      repetitionCleaned: repetitionCleaned,
    );
  }
  return TranslationQualityResult(
    text: working,
    promptLeak: promptLeak,
    numberingCleaned: numberingCleaned,
    repetitionCleaned: repetitionCleaned,
  );
}
