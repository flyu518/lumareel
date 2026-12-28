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
          text = text.replaceAll(rule.pattern, rule.replacement);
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
    cleanedLines.add(text);
  }
  return cleanedLines.join('\n');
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
