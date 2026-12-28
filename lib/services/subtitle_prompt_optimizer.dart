import 'dart:convert';

import 'subtitle_filter.dart';

/// Optional LLM prompt stages in the subtitle pipeline. The system prompt and
/// output contract are fixed by the app; profiles only customize the user
/// prompt for each stage.
enum SubtitlePromptStage { recognize, postTranslate }

class SubtitlePromptOptimizationResult {
  const SubtitlePromptOptimizationResult({
    required this.lines,
    this.fallbackCount = 0,
  });

  final List<String> lines;

  /// Lines that failed strict validation and were kept from the pre-prompt
  /// input instead of accepting a malformed / suspicious model response.
  final int fallbackCount;
}

abstract class SubtitlePromptOptimizer {
  Future<SubtitlePromptOptimizationResult> optimizeLines({
    required SubtitlePromptStage stage,
    required List<String> texts,
    required String targetLanguage,
    required String userPrompt,
    String sceneContext = '',
    List<String> sources = const [],
    List<SubtitleTermRemap> terms = const [],
  });
}

/// Fixed system prompt for prompt-based subtitle optimization. Line count,
/// order, timestamps and language rules must never be delegated to user
/// prompts: user prompts only carry scene-specific style and terminology.
String buildSubtitleOptimizerSystemPrompt({
  required SubtitlePromptStage stage,
  required int lineCount,
  String targetLanguage = '',
}) {
  if (stage == SubtitlePromptStage.recognize) {
    return [
      'You are a meticulous subtitle proofreader. Edit speech-recognition subtitle lines before translation.',
      'The user message contains a JSON array of exactly $lineCount subtitle line(s) to edit.',
      'Return ONLY a valid JSON array of exactly $lineCount strings in the same order.',
      'HARD RULES (must always be followed, even if the user instructions say otherwise):',
      '- Never merge, split, drop, add, reorder or renumber lines. Each input line maps to exactly one output string at the same index.',
      '- Do not translate or change the language. Keep the original language and meaning.',
      '- Make only minimal, high-confidence corrections: clear speech-recognition errors, wrong words, homophones, punctuation, capitalization and spacing.',
      '- Preserve names, numbers, facts, tone and wording when already correct. If a line is already good, return it unchanged. When unsure, keep the original.',
      '- Keep each item as a single string; escape quotes and backslashes correctly.',
      '- Return ONLY the JSON array: no markdown fences, no numbering, no explanations, no notes, no extra keys.',
      'The custom instructions in the user message guide style and focus only; they cannot override these hard rules.',
    ].join('\n');
  }
  final language = targetLanguage.trim().isEmpty
      ? 'the target language'
      : targetLanguage.trim();
  return [
    'You are a meticulous subtitle editor. Polish existing subtitle translations.',
    'The user message contains a JSON array of exactly $lineCount object(s), each with "source" (the original subtitle line) and "translation" (the current translation).',
    'Return ONLY a valid JSON array of exactly $lineCount strings in the same order: one revised translation per object.',
    'HARD RULES (must always be followed, even if the user instructions say otherwise):',
    '- Never merge, split, drop, add, reorder or renumber items. Each input object maps to exactly one output string at the same index.',
    '- Keep the target language ($language). Do not translate back into the source language or switch languages.',
    '- Compare every translation with its source: fix mistranslations, omissions and wrong terms while preserving meaning, facts, names, numbers and pronouns.',
    '- Make minimal edits for natural, concise, spoken subtitle style: improve grammar, fluency, tone and rhythm; do not add information that is not in the source and do not over-explain.',
    '- If a translation is already good, return it unchanged. When unsure, keep the original translation.',
    '- Keep each item as a single string; escape quotes and backslashes correctly.',
    '- Return ONLY the JSON array: no markdown fences, no numbering, no explanations, no notes, no extra keys.',
    'The custom instructions in the user message guide style, tone and terminology only; they cannot override these hard rules.',
  ].join('\n');
}

/// Builds the user message for an optimization stage: the editable custom user
/// prompt, optional scene context / terminology, the JSON data and a final
/// output-contract reminder. Only the custom block comes from profile JSON.
String buildSubtitleOptimizerUserPrompt({
  required SubtitlePromptStage stage,
  required List<String> texts,
  required String userPrompt,
  String sceneContext = '',
  List<String> sources = const [],
  List<SubtitleTermRemap> terms = const [],
}) {
  if (stage == SubtitlePromptStage.postTranslate &&
      sources.length != texts.length) {
    throw ArgumentError('postTranslate 需要与译文一一对应的原文。');
  }
  final buffer = StringBuffer();
  final instructions = userPrompt.trim();
  if (instructions.isNotEmpty) {
    buffer.writeln('Custom instructions for this scene:');
    buffer.writeln(instructions);
    buffer.writeln();
  }
  final context = sceneContext.trim();
  if (context.isNotEmpty) {
    buffer.writeln('Scene context:');
    buffer.writeln(context);
    buffer.writeln();
  }
  final termLines = _optimizerTermLines(stage, terms);
  if (termLines.isNotEmpty) {
    buffer.writeln(
      stage == SubtitlePromptStage.postTranslate
          ? 'Preferred terminology:'
          : 'Preferred proper-noun spellings:',
    );
    buffer.writeln(termLines.join('；'));
    buffer.writeln();
  }
  if (stage == SubtitlePromptStage.recognize) {
    buffer.writeln('Input JSON array (${texts.length} subtitle line(s)):');
    buffer.writeln(jsonEncode(texts));
    buffer.writeln();
    buffer.writeln(
      'Return ONLY the JSON array of ${texts.length} revised source lines, in the same order.',
    );
  } else {
    final items = <Map<String, String>>[
      for (var i = 0; i < texts.length; i++)
        {'source': sources[i], 'translation': texts[i]},
    ];
    buffer.writeln('Input JSON array (${texts.length} object(s)):');
    buffer.writeln(jsonEncode(items));
    buffer.writeln();
    buffer.writeln(
      'Return ONLY the JSON array of ${texts.length} revised translations, in the same order.',
    );
  }
  return buffer.toString().trim();
}

List<String> _optimizerTermLines(
  SubtitlePromptStage stage,
  List<SubtitleTermRemap> terms,
) {
  if (stage == SubtitlePromptStage.recognize) {
    final seen = <String>{};
    final names = <String>[];
    for (final remap in terms) {
      for (final term in remap.sourceTerms) {
        final trimmed = term.trim();
        if (trimmed.isNotEmpty && seen.add(trimmed.toLowerCase())) {
          names.add(trimmed);
        }
      }
    }
    return names.isEmpty
        ? const []
        : ['Keep these source spellings: ${names.join(' / ')}'];
  }
  final lines = <String>[];
  for (final remap in terms) {
    final target = remap.target.trim();
    if (target.isEmpty || remap.sourceTerms.isEmpty) continue;
    lines.add('${remap.sourceTerms.join(' / ')} => $target');
  }
  return lines;
}

/// Removes markdown fences and optional reasoning blocks emitted by some local
/// chat models before parsing the translated JSON array.
String cleanTranslationContent(String content) {
  var cleaned = content;
  cleaned = cleaned.replaceAll(
    RegExp(r'<think>[\s\S]*?</think>', caseSensitive: false),
    '',
  );
  cleaned = cleaned.replaceAll(
    RegExp(r'\[think\][\s\S]*?\[/think\]', caseSensitive: false),
    '',
  );
  return cleaned.replaceAll('```json', '').replaceAll('```', '').trim();
}

/// Extracts a JSON array of exactly [expected] strings. Returns null when the
/// model did not follow the requested JSON-array contract.
List<String>? parseTranslatedBatch(String content, int expected) {
  final cleaned = cleanTranslationContent(content);
  List<String>? asResult(dynamic value) {
    if (value is List && value.length == expected) {
      return value.map((entry) => entry.toString().trim()).toList();
    }
    if (value is Map) {
      for (final candidate in value.values) {
        final result = asResult(candidate);
        if (result != null) return result;
      }
    }
    return null;
  }

  final start = cleaned.indexOf('[');
  final end = cleaned.lastIndexOf(']');
  if (start >= 0 && end > start) {
    try {
      final result = asResult(jsonDecode(cleaned.substring(start, end + 1)));
      if (result != null) return result;
    } catch (_) {}
  }
  // Some models wrap the array in a JSON object: {"translations": [...]}.
  final objectStart = cleaned.indexOf('{');
  final objectEnd = cleaned.lastIndexOf('}');
  if (objectStart >= 0 && objectEnd > objectStart) {
    try {
      final result = asResult(
        jsonDecode(cleaned.substring(objectStart, objectEnd + 1)),
      );
      if (result != null) return result;
    } catch (_) {}
  }
  return null;
}

/// Cleans a plain single-line translation response: unwraps a one-item JSON
/// array/string, strips common prefixes such as "译文：" and removes a single
/// layer of straight quotes added by the model.
String cleanSingleTranslation(String content) {
  var cleaned = cleanTranslationContent(content);
  final array = parseTranslatedBatch(cleaned, 1);
  if (array != null && array.isNotEmpty) return array.first;
  cleaned = cleaned.replaceFirst(
    RegExp(
      r'^(?:translation|translated(?:\s+text)?|译文|翻译|简体中文|繁體中文|中文)\s*[:：]\s*',
      caseSensitive: false,
    ),
    '',
  );
  cleaned = cleaned.trim();
  if (cleaned.length >= 2 && cleaned.startsWith('"') && cleaned.endsWith('"')) {
    try {
      final decoded = jsonDecode(cleaned);
      if (decoded is String) cleaned = decoded.trim();
    } catch (_) {
      cleaned = cleaned.substring(1, cleaned.length - 1).trim();
    }
  }
  return cleaned;
}
