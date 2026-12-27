import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'subtitle_filter.dart';

/// Result of loading the built-in cleanup profile plus private JSON profiles
/// from the subtitle profile directory.
class SubtitleProfileCatalog {
  const SubtitleProfileCatalog({required this.profiles, required this.issues});

  final List<SubtitleOptimizationProfile> profiles;
  final List<String> issues;
}

/// Directory for private scenario profiles. Defaults to
/// `<application support>/subtitle_profiles`; `LUMAREEL_SUBTITLE_PROFILES_DIR`
/// overrides it (handy for tests and portable layouts).
Future<Directory> subtitleProfileDirectory() async {
  final override = (Platform.environment['LUMAREEL_SUBTITLE_PROFILES_DIR'] ?? '')
      .trim();
  Directory dir;
  if (override.isNotEmpty) {
    dir = Directory(override);
  } else {
    final support = await getApplicationSupportDirectory();
    dir = Directory(p.join(support.path, 'subtitle_profiles'));
  }
  if (!await dir.exists()) await dir.create(recursive: true);
  await _ensureScaffold(dir);
  return dir;
}

const String _profileReadme = r'''Lumareel 字幕优化配置（私人 / 场景）
====================================

把本文件同级的 *.json 文件放进此目录，然后在「字幕工坊 → 优化配置」点刷新即可加载。
配置只包含正则和文本规则，不执行代码。默认清理（环境音标签、>> 标记、♪ 音符）始终生效，所选配置在默认清理之后叠加。

JSON 字段（version 固定为 1）：
{
  "version": 1,
  "id": "my-scene",               // 必填：字母 / 数字 / . _ -，不要用 builtin. 前缀
  "name": "我的场景配置",          // 可选：显示在下拉框
  "description": "场景说明",       // 可选
  "stripPatterns": ["^◆\\s*"],     // 可选：匹配到的文本从每行中删除（正则）
  "dropPatterns": ["^广告", "订阅"],// 可选：匹配到的整行删除（正则）
  "noisePhrases": ["广告时间"],     // 可选：整行完全等于这些短语时删除（不区分大小写）
  "sourceReplacements": [           // 可选：应用于识别出的原文字幕
    {"pattern": "错误人名", "replacement": "正确人名", "caseSensitive": false}
  ],
  "translationReplacements": [      // 可选：应用于译文
    {"pattern": "错误译名", "replacement": "正确译名"}
  ],
  "promptSuffix": "使用自然、口语化的语气；涉及专有名词时优先使用约定译名。", // 可选：追加到翻译提示词的场景风格说明
  "glossary": [                    // 可选：仅在原文提到 source 时纠正译文中的术语
    {
      "source": ["原文人名", "原文别名"],
      "target": "标准译名",
      "aliases": ["错误译名", "残留原文"]
    }
  ]
}

说明：
- stripPatterns / dropPatterns / replacements 使用 Dart 正则；replacement 支持 $1 反向引用。
- dropPatterns 在基础清理（去掉 []、()、（）、【】、>>、♪）之后匹配。
- promptSuffix 会附加到翻译系统提示词里，用于场景语气、术语偏好等；不会改变「只返回译文 / JSON 数组」的输出格式要求。
- glossary 是「原文触发」的术语表：只有当该句原文包含 source 中任意一项时，才把译文里的 aliases / source 替换成 target；比全局替换更安全，适合人名、专有名词、场景术语。若模型已正确使用 target，不会被破坏。
- 场景示例：成人内容标记清理、专业领域术语、固定译名 / 人名纠正等；不同场景可各建一个 JSON，在字幕工坊下拉切换。
- 修改配置后点「优化配置」旁的刷新按钮；当前字幕会重新加载应用新规则。
- 无效配置（JSON 语法、重复 id、非法正则等）会被跳过，并在优化配置行显示问题提示，不影响其他配置。
- 新生成的字幕文件直接使用过滤后的文本；已有旧字幕在加载显示时也应用基础清理与 strip / drop / noise 规则（替换规则用于新生成或重试的任务）。
''';

const String _profileExample = r'''{
  "version": 1,
  "id": "my-scene",
  "name": "我的场景配置",
  "description": "示例：额外清理场景标记，并统一专有名词与译名。",
  "stripPatterns": ["^◆\\s*"],
  "dropPatterns": ["^广告"],
  "noisePhrases": ["广告时间", "感谢收看"],
  "sourceReplacements": [
    {"pattern": "旧人名", "replacement": "标准人名", "caseSensitive": false}
  ],
  "translationReplacements": [
    {"pattern": "旧译名", "replacement": "标准译名"}
  ],
  "promptSuffix": "Use a natural, conversational subtitle tone. Keep terminology consistent with the glossary.",
  "glossary": [
    {
      "source": ["原文术语", "原文别名"],
      "target": "标准译名",
      "aliases": ["错误译名", "残留原文"]
    }
  ]
}
''';

Future<void> _ensureScaffold(Directory dir) async {
  try {
    final readme = File(p.join(dir.path, 'README.txt'));
    if (!await readme.exists()) await readme.writeAsString(_profileReadme);
    final example = File(p.join(dir.path, 'example-profile.json.example'));
    if (!await example.exists()) {
      await example.writeAsString(_profileExample);
    }
  } catch (_) {
    // A read-only directory should not prevent loading built-in / existing
    // profiles; individual file errors are reported by the loader.
  }
}

/// Loads built-in cleanup plus every `*.json` profile in [directory] (or the
/// default profile directory). Invalid files are skipped and reported in
/// [SubtitleProfileCatalog.issues] rather than breaking other profiles.
Future<SubtitleProfileCatalog> loadSubtitleProfileCatalog({
  Directory? directory,
}) async {
  final issues = <String>[];
  final profiles = <SubtitleOptimizationProfile>[subtitleDefaultProfile];
  Directory dir;
  try {
    dir = directory ?? await subtitleProfileDirectory();
  } catch (exception) {
    issues.add('无法打开字幕优化配置目录：$exception');
    return SubtitleProfileCatalog(profiles: profiles, issues: issues);
  }
  List<FileSystemEntity> entries;
  try {
    entries = await dir.list().toList();
  } catch (exception) {
    issues.add('无法读取字幕优化配置目录：$exception');
    return SubtitleProfileCatalog(profiles: profiles, issues: issues);
  }
  entries.sort((a, b) => a.path.compareTo(b.path));
  final seen = <String>{subtitleDefaultProfileId};
  for (final entity in entries) {
    if (entity is! File || !entity.path.toLowerCase().endsWith('.json')) {
      continue;
    }
    final fileName = p.basename(entity.path);
    try {
      final raw = jsonDecode(await entity.readAsString());
      if (raw is! Map<String, dynamic>) {
        issues.add('$fileName：顶层必须是 JSON 对象');
        continue;
      }
      final profile = _parseProfile(raw, fileName, issues);
      if (profile == null) continue;
      if (seen.contains(profile.id)) {
        issues.add('$fileName：id「${profile.id}」与已有配置重复');
        continue;
      }
      seen.add(profile.id);
      profiles.add(profile);
    } catch (exception) {
      issues.add('$fileName：$exception');
    }
  }
  return SubtitleProfileCatalog(profiles: profiles, issues: issues);
}

SubtitleOptimizationProfile? _parseProfile(
  Map<String, dynamic> raw,
  String fileName,
  List<String> issues,
) {
  final version = raw['version'];
  if (version != null && version != 1) {
    issues.add('$fileName：不支持的 version（当前只支持 1）');
    return null;
  }
  final id = (raw['id']?.toString() ?? '').trim();
  if (id.isEmpty ||
      !RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(id) ||
      id.startsWith('builtin.')) {
    issues.add('$fileName：id 为空、含非法字符或使用了保留前缀 builtin.');
    return null;
  }
  final name = (raw['name']?.toString() ?? '').trim();
  final description = (raw['description']?.toString() ?? '').trim();
  final stripPatterns = _compilePatterns(
    raw['stripPatterns'],
    'stripPatterns',
    fileName,
    issues,
  );
  if (stripPatterns == null) return null;
  final dropPatterns = _compilePatterns(
    raw['dropPatterns'],
    'dropPatterns',
    fileName,
    issues,
  );
  if (dropPatterns == null) return null;
  final noisePhrases = _parseNoisePhrases(
    raw['noisePhrases'],
    fileName,
    issues,
  );
  if (noisePhrases == null) return null;
  final sourceReplacements = _parseReplacements(
    raw['sourceReplacements'],
    'sourceReplacements',
    fileName,
    issues,
  );
  if (sourceReplacements == null) return null;
  final translationReplacements = _parseReplacements(
    raw['translationReplacements'],
    'translationReplacements',
    fileName,
    issues,
  );
  if (translationReplacements == null) return null;
  final termRemaps = _parseGlossary(raw['glossary'], fileName, issues);
  if (termRemaps == null) return null;
  return SubtitleOptimizationProfile(
    id: id,
    name: name.isEmpty ? id : name,
    description: description,
    stripPatterns: stripPatterns,
    dropPatterns: dropPatterns,
    noisePhrases: noisePhrases,
    sourceReplacements: sourceReplacements,
    translationReplacements: translationReplacements,
    translationPromptSuffix: (raw['promptSuffix']?.toString() ?? '').trim(),
    termRemaps: termRemaps,
  );
}

List<RegExp>? _compilePatterns(
  Object? value,
  String field,
  String fileName,
  List<String> issues,
) {
  if (value == null) return const [];
  if (value is! List) {
    issues.add('$fileName：$field 必须是字符串数组');
    return null;
  }
  final patterns = <RegExp>[];
  for (final entry in value) {
    if (entry is! String || entry.trim().isEmpty) {
      issues.add('$fileName：$field 只能包含非空字符串');
      return null;
    }
    try {
      patterns.add(RegExp(entry));
    } on FormatException catch (exception) {
      issues.add('$fileName：$field 中的正则无效（$entry）：${exception.message}');
      return null;
    }
  }
  return patterns;
}

Set<String>? _parseNoisePhrases(
  Object? value,
  String fileName,
  List<String> issues,
) {
  if (value == null) return const {};
  if (value is! List) {
    issues.add('$fileName：noisePhrases 必须是字符串数组');
    return null;
  }
  final phrases = <String>{};
  for (final entry in value) {
    if (entry is! String) {
      issues.add('$fileName：noisePhrases 只能包含字符串');
      return null;
    }
    final trimmed = entry.trim();
    if (trimmed.isNotEmpty) phrases.add(trimmed.toLowerCase());
  }
  return phrases;
}

List<SubtitleReplacement>? _parseReplacements(
  Object? value,
  String field,
  String fileName,
  List<String> issues,
) {
  if (value == null) return const [];
  if (value is! List) {
    issues.add('$fileName：$field 必须是对象数组');
    return null;
  }
  final rules = <SubtitleReplacement>[];
  for (final entry in value) {
    if (entry is! Map) {
      issues.add('$fileName：$field 的每一项都必须是对象');
      return null;
    }
    final pattern = (entry['pattern']?.toString() ?? '').trim();
    final replacement = entry['replacement']?.toString() ?? '';
    if (pattern.isEmpty) {
      issues.add('$fileName：$field 中存在空的 pattern');
      return null;
    }
    final caseSensitiveValue = entry['caseSensitive'];
    final caseSensitive = caseSensitiveValue is bool
        ? caseSensitiveValue
        : true;
    try {
      rules.add(
        SubtitleReplacement(
          pattern: RegExp(pattern, caseSensitive: caseSensitive),
          replacement: replacement,
        ),
      );
    } on FormatException catch (exception) {
      issues.add('$fileName：$field 中的正则无效（$pattern）：${exception.message}');
      return null;
    }
  }
  return rules;
}

List<SubtitleTermRemap>? _parseGlossary(
  Object? value,
  String fileName,
  List<String> issues,
) {
  if (value == null) return const [];
  if (value is! List) {
    issues.add('$fileName：glossary 必须是对象数组');
    return null;
  }
  final remaps = <SubtitleTermRemap>[];
  for (final entry in value) {
    if (entry is! Map) {
      issues.add('$fileName：glossary 的每一项都必须是对象');
      return null;
    }
    final target = (entry['target']?.toString() ?? '').trim();
    if (target.isEmpty) {
      issues.add('$fileName：glossary 中存在空的 target');
      return null;
    }
    final sources = <String>[];
    final rawSource = entry['source'];
    if (rawSource is String) {
      final term = rawSource.trim();
      if (term.isNotEmpty) sources.add(term);
    } else if (rawSource is List) {
      for (final item in rawSource) {
        if (item is! String) {
          issues.add('$fileName：glossary[].source 只能包含字符串');
          return null;
        }
        final term = item.trim();
        if (term.isNotEmpty) sources.add(term);
      }
    } else {
      issues.add('$fileName：glossary[].source 必须是字符串或字符串数组');
      return null;
    }
    if (sources.isEmpty) {
      issues.add('$fileName：glossary 中存在空的 source');
      return null;
    }
    final aliases = <String>[];
    final rawAliases = entry['aliases'];
    if (rawAliases != null) {
      if (rawAliases is! List) {
        issues.add('$fileName：glossary[].aliases 必须是字符串数组');
        return null;
      }
      for (final item in rawAliases) {
        if (item is! String) {
          issues.add('$fileName：glossary[].aliases 只能包含字符串');
          return null;
        }
        final alias = item.trim();
        if (alias.isNotEmpty) aliases.add(alias);
      }
    }
    remaps.add(
      SubtitleTermRemap(
        sourceTerms: sources,
        target: target,
        aliases: aliases,
      ),
    );
  }
  return remaps;
}
