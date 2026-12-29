import '../models/subtitle_cue.dart';
import 'subtitle_formatter.dart';

/// Subtitle filtering and text optimization shared by the recognition pipeline,
/// translation and subtitle loading.
///
/// The built-in pass removes Whisper's non-speech annotations such as
/// `[Music]`, `[BLANK_AUDIO]`, `(applause)`, music symbols (`♪`) and
/// speaker-change markers (`>>`). Sending those to a translator wastes time
/// and creates duplicated noise such as `[音乐] · [MUSIC]`.
///
/// A [SubtitleOptimizationProfile] can add private, scenario-specific regex
/// rules (for example adult-content cleanup or proper-noun normalization).
/// Profiles are plain JSON; no code is executed.

class SubtitleReplacement {
  const SubtitleReplacement({required this.pattern, required this.replacement});

  final RegExp pattern;
  final String replacement;
}

/// Source-gated terminology remap. When the recognized source line mentions
/// any of [sourceTerms], wrong variants in the translation ([aliases] and the
/// source terms themselves) are replaced with [target]. This mirrors a
/// name/terminology fix table without rewriting unrelated lines.
class SubtitleTermRemap {
  const SubtitleTermRemap({
    required this.sourceTerms,
    required this.target,
    this.aliases = const [],
  });

  final List<String> sourceTerms;
  final String target;
  final List<String> aliases;
}

class SubtitleOptimizationProfile {
  const SubtitleOptimizationProfile({
    required this.id,
    required this.name,
    this.description = '',
    this.filenameKeywords = const [],
    this.priority = 0,
    this.stripPatterns = const [],
    this.dropPatterns = const [],
    this.noisePhrases = const {},
    this.sourceReplacements = const [],
    this.translationReplacements = const [],
    this.translationPromptSuffix = '',
    this.recognizeUserPrompt = '',
    this.postTranslateUserPrompt = '',
    this.termRemaps = const [],
    this.builtin = false,
    this.sourcePath,
  });

  final String id;
  final String name;
  final String description;

  /// Lower-cased filename keywords used when the user selects automatic
  /// scene matching. Empty means the profile is only selectable manually.
  final List<String> filenameKeywords;

  /// Higher priority wins when multiple profiles match the same filename.
  final int priority;

  /// Extra patterns removed from every line (after the built-in cleanup).
  final List<RegExp> stripPatterns;

  /// Lines matching any of these patterns are removed entirely.
  final List<RegExp> dropPatterns;

  /// Whole-line noise phrases (case-insensitive) in addition to the built-in
  /// list. Useful for scenario-specific stock phrases.
  final Set<String> noisePhrases;

  /// Regex replacements applied to recognized (source) subtitle text.
  final List<SubtitleReplacement> sourceReplacements;

  /// Regex replacements applied to translated subtitle text.
  final List<SubtitleReplacement> translationReplacements;

  /// Extra instructions appended to the translation system prompt (tone,
  /// style, terminology hints). Blank for the built-in profile.
  final String translationPromptSuffix;

  /// Custom user prompt for the optional LLM proofreading stage after
  /// recognition and before writing / translating the original subtitles.
  /// The system prompt and line-preserving JSON contract are fixed by the app.
  final String recognizeUserPrompt;

  /// Custom user prompt for the optional LLM polish stage after translation.
  /// The system prompt enforces line count, order, target language and minimal
  /// edits; this text only guides style, tone and terminology.
  final String postTranslateUserPrompt;

  /// Source-gated terminology fixes applied after translation.
  final List<SubtitleTermRemap> termRemaps;

  bool get hasAnyPromptStage =>
      recognizeUserPrompt.trim().isNotEmpty ||
      postTranslateUserPrompt.trim().isNotEmpty;

  final bool builtin;

  /// Original JSON file on disk for user profiles (null for the built-in
  /// profile). Export copies this file verbatim so comments-free formatting and
  /// regex escaping stay exactly as the user wrote them.
  final String? sourcePath;
}

const String subtitleDefaultProfileId = 'builtin.default';

/// Special selection value: automatically choose a profile whose
/// [SubtitleOptimizationProfile.filenameKeywords] match the media filename.
const String subtitleProfileAutoId = 'auto';

/// Applies a batch enable / disable selection to the ordered enabled-pack list.
/// Existing order is preserved; newly enabled ids are appended. Disabling keeps
/// at least [subtitleDefaultProfileId] so the list never becomes empty.
List<String> batchUpdateEnabledSubtitleProfiles(
  List<String> current,
  Iterable<String> selected, {
  required bool enabled,
}) {
  final next = <String>[];
  for (final raw in current) {
    final id = raw.trim();
    if (id.isEmpty || next.contains(id)) continue;
    next.add(id);
  }
  if (enabled) {
    for (final raw in selected) {
      final id = raw.trim();
      if (id.isEmpty || next.contains(id)) continue;
      next.add(id);
    }
  } else {
    final remove = selected
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    next.removeWhere(remove.contains);
    if (next.isEmpty) next.add(subtitleDefaultProfileId);
  }
  return next;
}

/// Merges an ordered list of private optimization profiles into one effective
/// profile. The built-in cleanup always runs separately and is not repeated
/// here. A single profile is returned unchanged so existing behavior stays
/// identical; multiple profiles are combined in order:
/// - strip / drop / replacement rules run in profile order;
/// - noise phrases are unioned;
/// - glossary conflicts keep the later pack's target (the earlier target is
///   added as an alias so the post-pass can replace it) and are reported in
///   [diagnostics];
/// - prompts are merged in order, labelled by pack name and de-duplicated.
SubtitleOptimizationProfile composeSubtitleProfiles(
  Iterable<SubtitleOptimizationProfile> profiles, {
  List<String>? diagnostics,
}) {
  final ordered = <SubtitleOptimizationProfile>[];
  final seenIds = <String>{};
  for (final profile in profiles) {
    if (profile.builtin) continue;
    if (!seenIds.add(profile.id)) continue;
    ordered.add(profile);
  }
  if (ordered.isEmpty) return subtitleDefaultProfile;
  if (ordered.length == 1) return ordered.first;

  final strip = <RegExp>[];
  final stripSeen = <String>{};
  final drop = <RegExp>[];
  final dropSeen = <String>{};
  final noise = <String>{};
  final keywords = <String>[];
  final keywordSeen = <String>{};
  final descriptions = <String>[];
  final termRemaps = <SubtitleTermRemap>[];
  final sourceReplacements = <SubtitleReplacement>[];
  final translationReplacements = <SubtitleReplacement>[];
  final sourceReplacementSeen = <String, String>{};
  final translationReplacementSeen = <String, String>{};
  final suffixes = <String>[];
  final suffixSeen = <String>{};
  final recognizePrompts = <String>[];
  final recognizeSeen = <String>{};
  final postPrompts = <String>[];
  final postSeen = <String>{};
  var maxPriority = 0;

  String patternKey(RegExp pattern) =>
      '${pattern.pattern}|${pattern.isCaseSensitive}|${pattern.isMultiLine}|${pattern.isDotAll}';

  void addReplacement(
    List<SubtitleReplacement> target,
    Map<String, String> seen,
    SubtitleReplacement rule,
    String field,
    String packName,
  ) {
    final key = patternKey(rule.pattern);
    final previous = seen[key];
    if (previous != null && previous != rule.replacement) {
      diagnostics?.add(
        '替换冲突（$field）：模式「${rule.pattern.pattern}」在不同包中替换结果不同；按启用顺序依次执行，后启用的「$packName」更晚生效。',
      );
    }
    seen[key] = rule.replacement;
    target.add(rule);
  }

  for (final profile in ordered) {
    if (profile.priority > maxPriority) maxPriority = profile.priority;
    final description = profile.description.trim();
    if (description.isNotEmpty) {
      descriptions.add('${profile.name}：$description');
    }
    for (final pattern in profile.stripPatterns) {
      if (stripSeen.add(patternKey(pattern))) strip.add(pattern);
    }
    for (final pattern in profile.dropPatterns) {
      if (dropSeen.add(patternKey(pattern))) drop.add(pattern);
    }
    noise.addAll(profile.noisePhrases);
    for (final keyword in profile.filenameKeywords) {
      final normalized = keyword.trim().toLowerCase();
      if (normalized.isNotEmpty && keywordSeen.add(normalized)) {
        keywords.add(normalized);
      }
    }
    for (final rule in profile.sourceReplacements) {
      addReplacement(
        sourceReplacements,
        sourceReplacementSeen,
        rule,
        'sourceReplacements',
        profile.name,
      );
    }
    for (final rule in profile.translationReplacements) {
      addReplacement(
        translationReplacements,
        translationReplacementSeen,
        rule,
        'translationReplacements',
        profile.name,
      );
    }
    for (final remap in profile.termRemaps) {
      final target = remap.target.trim();
      if (target.isEmpty || remap.sourceTerms.isEmpty) continue;
      final aliases = <String>{...remap.aliases};
      for (final existing in termRemaps) {
        final existingTarget = existing.target.trim();
        if (existingTarget == target) continue;
        final overlap = <String>[];
        for (final existingTerm in existing.sourceTerms) {
          final normalized = existingTerm.trim().toLowerCase();
          if (normalized.isEmpty) continue;
          if (remap.sourceTerms.any(
            (term) => term.trim().toLowerCase() == normalized,
          )) {
            overlap.add(existingTerm);
          }
        }
        if (overlap.isEmpty) continue;
        if (existingTarget.isNotEmpty) aliases.add(existingTarget);
        diagnostics?.add(
          '术语冲突：${overlap.join(' / ')} 在较早启用的包中译为「$existingTarget」，在「${profile.name}」中译为「$target」；以后者为准。',
        );
      }
      final merged = SubtitleTermRemap(
        sourceTerms: remap.sourceTerms,
        target: target,
        aliases: aliases
            .map((alias) => alias.trim())
            .where((alias) => alias.isNotEmpty && alias != target)
            .toList(),
      );
      final duplicate = termRemaps.any((existing) {
        if (existing.target.trim() != target) return false;
        if (existing.sourceTerms.length != remap.sourceTerms.length) {
          return false;
        }
        final left = existing.sourceTerms.map((e) => e.trim()).toSet();
        final right = remap.sourceTerms.map((e) => e.trim()).toSet();
        return left.length == right.length && left.containsAll(right);
      });
      if (!duplicate) termRemaps.add(merged);
    }
    final suffix = profile.translationPromptSuffix.trim();
    if (suffix.isNotEmpty && suffixSeen.add(suffix)) {
      suffixes.add('【${profile.name}】$suffix');
    }
    final recognize = profile.recognizeUserPrompt.trim();
    if (recognize.isNotEmpty && recognizeSeen.add(recognize)) {
      recognizePrompts.add('【${profile.name}】$recognize');
    }
    final post = profile.postTranslateUserPrompt.trim();
    if (post.isNotEmpty && postSeen.add(post)) {
      postPrompts.add('【${profile.name}】$post');
    }
  }
  final names = ordered.map((profile) => profile.name).join(' + ');
  final ids = ordered.map((profile) => profile.id).join('+');
  return SubtitleOptimizationProfile(
    id: 'composite:$ids',
    name: names,
    description: descriptions.join('；'),
    filenameKeywords: keywords,
    priority: maxPriority,
    stripPatterns: strip,
    dropPatterns: drop,
    noisePhrases: noise,
    sourceReplacements: sourceReplacements,
    translationReplacements: translationReplacements,
    translationPromptSuffix: suffixes.join('\n'),
    recognizeUserPrompt: recognizePrompts.join('\n'),
    postTranslateUserPrompt: postPrompts.join('\n'),
    termRemaps: termRemaps,
  );
}

/// The always-on base cleanup. It is also listed as the default selectable
/// profile; user profiles add their rules on top of this pass.
const SubtitleOptimizationProfile subtitleDefaultProfile =
    SubtitleOptimizationProfile(
      id: subtitleDefaultProfileId,
      name: '默认清理',
      description: '移除 [音乐]、[无音频] 等环境音标签、♪ 音符与 >> 说话人标记；可在「打开优化配置目录」放入私人 JSON 场景配置，按文件名自动匹配或手动切换，为不同场景叠加清理与专有名词规则。',
      builtin: true,
    );

/// Exact whole-line non-speech phrases that Whisper sometimes emits without
/// brackets (for example `MUSIC` or `BLANK_AUDIO`).
const Set<String> _noiseOnlyPhrases = {
  'music',
  'applause',
  'laughter',
  'laughing',
  'silence',
  'blank_audio',
  'blank audio',
  'no audio',
  'inaudible',
  'sound',
  'noise',
  'cheering',
  'music playing',
  'background music',
  '音乐',
  '音乐声',
  '掌声',
  '笑声',
  '无音频',
  '静音',
  '背景音乐',
  '噪音',
  '环境音',
};

final RegExp _annotationPattern = RegExp(
  r'\[[^\]]*\]|\([^)]*\)|（[^）]*）|【[^】]*】|［[^］]*］|\{[^}]*\}',
);
final RegExp _speakerMarkerPattern = RegExp(r'[>＞]{2,}');
final RegExp _musicSymbolPattern = RegExp(r'[♪♫♬♩🎵🎶]', unicode: true);
final RegExp _spacePattern = RegExp(r'[ \t\u00A0]+');
final RegExp _separatorPattern = RegExp(r'[ \t]*[·•|][ \t]*');
final RegExp _edgeSeparatorPattern = RegExp(
  r'^[\s·•|,，、;；:：]+|[\s·•|,，、;；:：]+$',
);
final RegExp _spaceBeforeCjkPunctuation = RegExp(r'\s+([，。！？；：、])');
final RegExp _speechCharPattern = RegExp(
  r'[A-Za-z0-9\u00C0-\u02AF\u0370-\u052F\u0590-\u06FF\u0900-\u09FF\u0E00-\u0E7F\u3040-\u30FF\u3400-\u9FFF\uAC00-\uD7AF]',
);
final RegExp _vocalizationPunctuation = RegExp(
  r'''[\s.,!?;:…~～\-—、。，！？；：·「」『』“”"'()（）\[\]【】♪♫♬♩]+''',
);
final RegExp _vocalizationLatinPattern = RegExp(
  r'^(?:a+h+|o+h+|u+h+|e+h+|m+|n+g*h*|h+a+h*|h+u+h*|u+n+g+h*|u+g+h+|a+g+h+|h+y+u+|(?:ha)+h*)$',
);
final Set<String> _vocalizationLatinTokens = {
  'ah',
  'aah',
  'ahh',
  'ahhh',
  'oh',
  'ooh',
  'ohh',
  'ohhh',
  'uh',
  'uhh',
  'uhhh',
  'hmm',
  'hmmm',
  'hm',
  'mmm',
  'mm',
  'hn',
  'hnn',
  'ng',
  'ngh',
  'ugh',
  'ungh',
  'agh',
  'argh',
  'eh',
  'ehh',
  'ehhh',
  'ha',
  'haa',
  'haah',
  'hah',
  'hahh',
  'huh',
  'huhh',
  'huu',
  'hyu',
  'nya',
  'nyu',
  'nyo',
  'chuu',
  'kuu',
  'suu',
  'fuu',
  'guh',
  'uhn',
  'aan',
  'aann',
  'aau',
  'aaah',
  'oou',
  'uuh',
};
const Set<String> _vocalizationCjkChars = {
  'あ',
  'ぁ',
  'ん',
  'っ',
  'は',
  'ふ',
  'う',
  'ぅ',
  'お',
  'ぉ',
  'え',
  'ぇ',
  'く',
  'す',
  'ひ',
  'ち',
  'ゅ',
  'ア',
  'ァ',
  'ン',
  'ッ',
  'ハ',
  'フ',
  'ウ',
  'ゥ',
  'オ',
  'ォ',
  'エ',
  'ェ',
  'ク',
  'ス',
  'ヒ',
  'チ',
  'ュ',
  'ー',
  '啊',
  '嗯',
  '唔',
  '哈',
  '呼',
  '呜',
  '嘶',
  '哦',
  '噢',
  '呃',
  '额',
  '唉',
  '아',
  '앙',
  '음',
  '흐',
  '하',
  '으',
};
const Set<String> _vocalizationCjkExceptions = {
  'うん',
  'ウン',
  'うんうん',
  'ウンウン',
  'あん',
  'アン',
};
const Set<String> _vocalizationProlongedCjk = {
  'ぁ',
  'ぃ',
  'ぅ',
  'ぇ',
  'ぉ',
  'ー',
  'ァ',
  'ィ',
  'ゥ',
  'ェ',
  'ォ',
  'ャ',
  'ュ',
  'ョ',
};

bool _isVocalizationToken(String token) {
  if (token.isEmpty) return false;
  if (_vocalizationLatinTokens.contains(token)) return true;
  if (_vocalizationCjkExceptions.contains(token)) return false;
  final runes = token.runes.map(String.fromCharCode).toList();
  if (runes.every(_vocalizationCjkChars.contains)) {
    // A single CJK vocalisation token is allowed when it is the whole line
    // (e.g. "啊？" / "嗯。"); the caller decides whether a single-token line is
    // clearly extended/repeated before dropping it.
    return true;
  }
  if (token.length < 3) return false;
  if (RegExp(r'^([a-z])\1{2,}$').hasMatch(token)) return true;
  return _vocalizationLatinPattern.hasMatch(token);
}

/// Conservative detector for lines made up only of moans / breathing /
/// screaming / laughter-like vocalisations. Short ambiguous interjections
/// (`啊`, `嗯`, `ah`, `oh`) are kept; a single extended token (`ahh`, `mmm`,
/// `はぁ`) or two or more pure vocalisation tokens are dropped.
bool _isPureVocalizationNoise(String text) {
  final normalized = text
      .toLowerCase()
      .replaceAll(_vocalizationPunctuation, ' ')
      .trim();
  if (normalized.isEmpty) return false;
  final tokens = normalized.split(RegExp(r'\s+'));
  if (tokens.isEmpty) return false;
  if (!tokens.every(_isVocalizationToken)) return false;
  if (tokens.length >= 2) return true;
  final single = tokens.first;
  if (_vocalizationCjkExceptions.contains(single)) return false;
  if (single.length >= 3 &&
      (_vocalizationLatinTokens.contains(single) ||
          _vocalizationLatinPattern.hasMatch(single) ||
          RegExp(r'^([a-z])\1{2,}$').hasMatch(single))) {
    return true;
  }
  final runes = single.runes.map(String.fromCharCode).toList();
  if (runes.isNotEmpty && runes.every(_vocalizationCjkChars.contains)) {
    final counts = <String, int>{};
    for (final rune in runes) {
      counts[rune] = (counts[rune] ?? 0) + 1;
    }
    final prolonged = runes.any(_vocalizationProlongedCjk.contains);
    return prolonged || counts.values.any((count) => count >= 2);
  }
  return false;
}

/// Cleans one subtitle segment / line:
/// - removes bracketed / parenthesized annotations (`[音乐]`, `(applause)`, …);
/// - removes speaker-change markers (`>>`, `＞＞`);
/// - removes music symbols (`♪`, `🎵`, …);
/// - applies the active profile's strip / drop / replacement rules;
/// - drops lines that contain no letters / numbers / CJK after cleanup;
/// - drops lines that are only a known non-speech phrase (e.g. `MUSIC`).
///
/// Normal dialogue keeps its punctuation (`Hello.` stays `Hello.`), and a line
/// with both speech and an annotation keeps the speech
/// (`[Music] Hello` → `Hello`).
///
/// [translated] selects `translationReplacements` instead of
/// `sourceReplacements`. [applyReplacements] is false for display-only cleanup
/// of old / imported files, where only stripping / dropping should happen.
String cleanSubtitleText(
  String raw, {
  SubtitleOptimizationProfile? profile,
  bool translated = false,
  bool applyReplacements = true,
}) {
  final cleanedLines = <String>[];
  for (final rawLine in raw.split(RegExp(r'\r?\n'))) {
    var text = rawLine
        .replaceAll(_annotationPattern, ' ')
        .replaceAll(_speakerMarkerPattern, ' ')
        .replaceAll(_musicSymbolPattern, ' ');
    if (profile != null) {
      for (final pattern in profile.stripPatterns) {
        text = text.replaceAll(pattern, ' ');
      }
      var dropped = false;
      for (final pattern in profile.dropPatterns) {
        if (pattern.hasMatch(text)) {
          dropped = true;
          break;
        }
      }
      if (dropped) continue;
      if (applyReplacements) {
        final replacements = translated
            ? profile.translationReplacements
            : profile.sourceReplacements;
        for (final rule in replacements) {
          text = _replaceWithBackreferences(
            text,
            rule.pattern,
            rule.replacement,
          );
        }
      }
    }
    text = text
        .replaceAll(_separatorPattern, ' ')
        .replaceAll(_spacePattern, ' ')
        .trim();
    text = text.replaceAll(_edgeSeparatorPattern, '').trim();
    text = text.replaceAll(_spaceBeforeCjkPunctuation, r'$1').trim();
    if (text.isEmpty || !_speechCharPattern.hasMatch(text)) continue;
    final normalized = text.toLowerCase();
    if (_noiseOnlyPhrases.contains(normalized)) continue;
    if (profile != null && profile.noisePhrases.contains(normalized)) {
      continue;
    }
    if (_isPureVocalizationNoise(text)) continue;
    cleanedLines.add(text);
  }
  return cleanedLines.join('\n');
}

String _replaceWithBackreferences(
  String input,
  RegExp pattern,
  String replacement,
) {
  if (!replacement.contains(r'$')) {
    return input.replaceAll(pattern, replacement);
  }
  return input.replaceAllMapped(pattern, (match) {
    return replacement.replaceAllMapped(RegExp(r'\$\{(\d+)\}|\$(\d+)'), (
      token,
    ) {
      final index = int.tryParse(token.group(1) ?? token.group(2) ?? '');
      if (index == null || index < 0 || index > match.groupCount) {
        return token.group(0)!;
      }
      return match.group(index) ?? '';
    });
  });
}

/// Cleans ASR segments and drops cues that contained only noise / annotations.
List<SubtitleSegment> filterSubtitleSegments(
  Iterable<SubtitleSegment> segments, {
  SubtitleOptimizationProfile? profile,
}) {
  final cleaned = <SubtitleSegment>[];
  for (final segment in segments) {
    final text = cleanSubtitleText(segment.text, profile: profile);
    if (text.isEmpty) continue;
    cleaned.add(
      SubtitleSegment(
        startMs: segment.startMs,
        endMs: segment.endMs,
        text: text,
      ),
    );
  }
  return cleaned;
}

/// Cleans cues loaded from an existing / imported SRT so old files and user
/// subtitles also stop showing noise-only rows. Timings of kept cues are not
/// changed. Replacements are applied only during generation, not again on
/// display, to avoid touching manually edited subtitles.
List<SubtitleCue> filterSubtitleCues(
  Iterable<SubtitleCue> cues, {
  SubtitleOptimizationProfile? profile,
}) {
  final cleaned = <SubtitleCue>[];
  for (final cue in cues) {
    final text = cleanSubtitleText(
      cue.text,
      profile: profile,
      applyReplacements: false,
    );
    if (text.isEmpty) continue;
    cleaned.add(
      SubtitleCue(startMs: cue.startMs, endMs: cue.endMs, text: text),
    );
  }
  return cleaned;
}

bool _isAsciiWord(String term) =>
    RegExp(r"^[A-Za-z][A-Za-z0-9_'’\-]*$").hasMatch(term);

/// True when [source] mentions [term]. ASCII words use word boundaries so a
/// short name does not match inside a longer word; CJK / other terms use a
/// straightforward substring check.
bool subtitleSourceMentionsTerm(String source, String term) {
  final needle = term.trim();
  if (needle.isEmpty || source.isEmpty) return false;
  if (_isAsciiWord(needle)) {
    return RegExp(
      r'\b' + RegExp.escape(needle) + r'\b',
      caseSensitive: false,
    ).hasMatch(source);
  }
  return source.contains(needle);
}

/// Applies [remaps] to [translated] only when the matching source segment
/// mentions the remap's source term. Longer variants are replaced first so a
/// short alias cannot break a longer one. A remap's [SubtitleTermRemap.target]
/// is kept as-is; if no listed alias/source term appears, the text is unchanged.
String applySubtitleTermRemaps(
  String translated,
  String source,
  Iterable<SubtitleTermRemap> remaps,
) {
  var text = translated;
  for (final remap in remaps) {
    final target = remap.target.trim();
    if (target.isEmpty) continue;
    if (!remap.sourceTerms.any(
      (term) => subtitleSourceMentionsTerm(source, term),
    )) {
      continue;
    }
    final candidates =
        <String>{...remap.aliases, ...remap.sourceTerms}
            .map((item) => item.trim())
            .where((item) => item.isNotEmpty && item != target)
            .toList()
          ..sort((a, b) => b.length.compareTo(a.length));
    for (final wrong in candidates) {
      if (_isAsciiWord(wrong)) {
        text = text.replaceAll(
          RegExp(r'\b' + RegExp.escape(wrong) + r'\b', caseSensitive: false),
          target,
        );
      } else {
        text = text.replaceAll(wrong, target);
      }
    }
  }
  return text;
}

/// Builds the optional translation guidance for [profile]: a free-form style
/// suffix plus a compact preferred-terminology list derived from [termRemaps].
/// Returned text is appended to the translator's system prompt as one compact
/// paragraph; verbose multi-line instructions tend to be echoed by small local
/// models (TranslateGemma), while this compact form (and the post-translation
/// remap below) stays reliable.
String subtitleTranslationGuidance(SubtitleOptimizationProfile? profile) {
  if (profile == null) return '';
  final parts = <String>[];
  final suffix = profile.translationPromptSuffix.trim();
  if (suffix.isNotEmpty) parts.add(suffix);
  if (profile.termRemaps.isNotEmpty) {
    final terms = <String>[];
    for (final remap in profile.termRemaps) {
      final target = remap.target.trim();
      if (target.isEmpty || remap.sourceTerms.isEmpty) continue;
      terms.add('${remap.sourceTerms.join(' / ')} => $target');
    }
    if (terms.isNotEmpty) parts.add('术语：${terms.join('；')}。');
  }
  if (parts.isEmpty) return '';
  return '翻译要求：${parts.join(' ')}';
}
