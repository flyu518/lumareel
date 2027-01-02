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

class SubtitleProfileException implements Exception {
  const SubtitleProfileException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Directory for private scenario profiles. Defaults to
/// `<application support>/subtitle_profiles`; `LUMAREEL_SUBTITLE_PROFILES_DIR`
/// overrides it (handy for tests and portable layouts).
Future<Directory> subtitleProfileDirectory() async {
  final override =
      (Platform.environment['LUMAREEL_SUBTITLE_PROFILES_DIR'] ?? '').trim();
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
一个场景一个 JSON；文件内按 stages 分为 recognize / translate / postTranslate 三个阶段。
配置只包含正则、文本与提示词，不执行代码。默认清理（环境音标签、>> 标记、♪ 音符）始终生效，再叠加匹配或选中的配置。
提示词阶段由当前翻译引擎的 LLM 执行：系统提示词固定要求逐行输出、不增删行、不改时间轴；userPrompt 只写场景化的风格 / 术语要求。提示词优化失败或输出不合格时会保留规则清理 / 润色前文本。

推荐结构（version 2）：
{
  "version": 2,
  "id": "my-scene",                 // 必填：字母 / 数字 / . _ -，不要用 builtin. 前缀
  "name": "我的场景配置",            // 可选：显示在下拉框
  "description": "场景说明",         // 可选
  "match": {                        // 可选：优化配置选「自动匹配场景」时按文件名关键词命中
    "filenameKeywords": ["关键词A", "keyword-b"],
    "priority": 10                  // 可选，越大越优先；同优先级按文件名排序先到先得
  },
  "stages": {
    "recognize": {                  // 识别后 / 写原文前
      "stripPatterns": ["^◆\\s*"],
      "dropPatterns": ["^广告", "订阅"],
      "noisePhrases": ["广告时间", "感谢收看"],
      "sourceReplacements": [
        {"pattern": "旧人名", "replacement": "标准人名", "caseSensitive": false}
      ],
      "userPrompt": "修正同音错词并补全标点；人名按专有名词写法统一；不要改变语气。"
    },
    "translate": {                  // 翻译提示词；glossary 同时用于译后校正
      "promptSuffix": "使用自然、口语化的字幕语气。",
      "glossary": [
        {"source": ["原文术语", "原文别名"], "target": "标准译名", "aliases": ["错误译名", "残留原文"]}
      ]
    },
    "postTranslate": {              // 译文清洗后
      "translationReplacements": [
        {"pattern": "旧译名", "replacement": "标准译名"}
      ],
      "userPrompt": "这是悬疑剧的紧张对白：译文要口语、简短、保留悬念；不要解释剧情，不要堆砌语气词。"
    }
  }
}

说明：
- 一个场景放一个 JSON；阶段在一个文件内用 stages 分组，不需要拆成多个 JSON。多个不同场景各建一个 JSON，通过自动匹配或下拉切换。
- 旧版扁平字段（version 1，直接把 stripPatterns / promptSuffix / glossary 等放顶层）仍然兼容；同一字段同时在顶层和阶段里出现时以阶段内为准。新配置建议用 version 2。
- 文件名自动匹配：在「优化配置」选择「自动匹配场景（按文件名）」，系统用文件名（不含目录）小写包含匹配 filenameKeywords；多个命中时取 priority 最大者，未命中用「默认清理」。手动选择某个具体配置时始终使用手选配置。
- stripPatterns / dropPatterns / replacements 使用 Dart 正则；replacement 支持 $1 反向引用。
- dropPatterns 在基础清理（去掉 []、()、（）、【】、>>、♪）之后匹配。
- promptSuffix 会附加到翻译系统提示词里，用于场景语气、术语偏好等；不会改变「只返回译文 / JSON 数组」的输出格式要求。
- glossary 是「原文触发」的术语表：只有当该句原文包含 source 中任意一项时，才把译文里的 aliases / source 替换成 target；同时自动生成的提示词会带上紧凑术语说明。
- recognize.userPrompt / postTranslate.userPrompt 是可选的自定义用户提示词；留空则该阶段不调用 LLM。系统提示词由应用固定：返回与输入等长、同顺序的 JSON 字符串数组，不合并 / 拆分 / 丢弃字幕行，不改时间戳，不额外解释；用户提示词只负责场景、语气、术语与修改重点。识别后校对只改清晰可辨的识别错误；译后润色会同时拿到原文与当前译文，只做必要修正，避免重写。
- 提示词阶段跟随当前翻译引擎（本地 llama-server 或云端 API）；仅需要翻译的任务会运行提示词阶段，云端会额外计费。本地 4B 模型可能忽略复杂提示或输出不合格式，此时对应行会保留优化前文本并在任务完成提示中说明回退；重要术语仍建议用 glossary / 替换规则兜底。
- 提示词是软约束：系统提示词与行数校验能防止合并、拆分、增删行和明显失控的改写，但不能保证模型一定完全遵循风格要求；建议先用一两条短视频对比效果，再逐步调整 userPrompt。
- 提示词写法：写清场景、受众、语气、术语和「不要做什么」，保持简短具体、避免与系统硬规则冲突。示例：「这是悬疑剧的紧张对白：译文要口语、简短、保留悬念；不要解释剧情，不要堆砌语气词；人名按术语表。」
- 修改配置后点「优化配置」旁的刷新按钮；当前字幕会重新加载应用新规则。
- 无效配置（JSON 语法、重复 id、非法正则、错误字段类型等）会被跳过，并在优化配置行显示问题提示，不影响其他配置。
- 新生成的字幕文件直接使用过滤后的文本；已有旧字幕在加载显示时也应用基础清理与 strip / drop / noise 规则（替换规则用于新生成或重试的任务）。
''';

/// Public starter template used by the in-app guide and the generated
/// example-profile.json.example file.
const String subtitleProfileExampleTemplate = r'''{
  "version": 2,
  "id": "my-scene",
  "name": "我的场景配置",
  "description": "示例：按文件名自动匹配场景，并在三个优化阶段分别配置规则。",
  "match": {
    "filenameKeywords": ["关键词A", "keyword-b"],
    "priority": 10
  },
  "stages": {
    "recognize": {
      "stripPatterns": ["^◆\\s*"],
      "dropPatterns": ["^广告"],
      "noisePhrases": ["广告时间", "感谢收看"],
      "sourceReplacements": [
        {"pattern": "旧人名", "replacement": "标准人名", "caseSensitive": false}
      ],
      "userPrompt": "修正同音错词并补全标点；人名按专有名词写法统一；不要改变语气。"
    },
    "translate": {
      "promptSuffix": "使用自然、口语化的字幕语气。",
      "glossary": [
        {
          "source": ["原文术语", "原文别名"],
          "target": "标准译名",
          "aliases": ["错误译名", "残留原文"]
        }
      ]
    },
    "postTranslate": {
      "translationReplacements": [
        {"pattern": "旧译名", "replacement": "标准译名"}
      ],
      "userPrompt": "这是悬疑剧的紧张对白：译文要口语、简短、保留悬念；不要解释剧情，不要堆砌语气词。"
    }
  }
}
''';

Future<void> _ensureScaffold(Directory dir) async {
  try {
    final readme = File(p.join(dir.path, 'README.txt'));
    if (!await readme.exists()) await readme.writeAsString(_profileReadme);
    final example = File(p.join(dir.path, 'example-profile.json.example'));
    if (!await example.exists()) {
      await example.writeAsString(subtitleProfileExampleTemplate);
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
      final profile = _parseProfile(
        raw,
        fileName,
        issues,
        sourcePath: entity.path,
      );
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
  List<String> issues, {
  String? sourcePath,
}) {
  final version = raw['version'];
  if (version != null && version != 1 && version != 2) {
    issues.add('$fileName：不支持的 version（当前支持 1 / 2）');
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

  // v2 groups rules into stages; v1 flat fields remain accepted. A field inside
  // a stage wins over the same top-level field.
  Map<String, dynamic> readStage(String stageName) {
    final stagesRaw = raw['stages'];
    if (stagesRaw == null) return const {};
    if (stagesRaw is! Map<String, dynamic>) {
      throw const FormatException('stages 必须是对象');
    }
    final value = stagesRaw[stageName];
    if (value == null) return const {};
    if (value is! Map<String, dynamic>) {
      throw FormatException('stages.$stageName 必须是对象');
    }
    return value;
  }

  Map<String, dynamic> recognizeStage;
  Map<String, dynamic> translateStage;
  Map<String, dynamic> postTranslateStage;
  try {
    recognizeStage = readStage('recognize');
    translateStage = readStage('translate');
    postTranslateStage = readStage('postTranslate');
  } on FormatException catch (exception) {
    issues.add('$fileName：${exception.message}');
    return null;
  }
  Object? pick(String field, Map<String, dynamic> stageMap) =>
      stageMap.containsKey(field) ? stageMap[field] : raw[field];

  final stripPatterns = _compilePatterns(
    pick('stripPatterns', recognizeStage),
    'stripPatterns',
    fileName,
    issues,
  );
  if (stripPatterns == null) return null;
  final dropPatterns = _compilePatterns(
    pick('dropPatterns', recognizeStage),
    'dropPatterns',
    fileName,
    issues,
  );
  if (dropPatterns == null) return null;
  final noisePhrases = _parseNoisePhrases(
    pick('noisePhrases', recognizeStage),
    fileName,
    issues,
  );
  if (noisePhrases == null) return null;
  final sourceReplacements = _parseReplacements(
    pick('sourceReplacements', recognizeStage),
    'sourceReplacements',
    fileName,
    issues,
  );
  if (sourceReplacements == null) return null;
  final translationReplacements = _parseReplacements(
    pick('translationReplacements', postTranslateStage),
    'translationReplacements',
    fileName,
    issues,
  );
  if (translationReplacements == null) return null;
  final termRemaps = _parseGlossary(
    pick('glossary', translateStage),
    fileName,
    issues,
  );
  if (termRemaps == null) return null;
  final promptSuffix = _parsePromptText(
    pick('promptSuffix', translateStage),
    'stages.translate.promptSuffix',
    fileName,
    issues,
  );
  if (promptSuffix == null) return null;
  final recognizeUserPrompt = _parsePromptText(
    recognizeStage['userPrompt'],
    'stages.recognize.userPrompt',
    fileName,
    issues,
  );
  if (recognizeUserPrompt == null) return null;
  final postTranslateUserPrompt = _parsePromptText(
    postTranslateStage['userPrompt'],
    'stages.postTranslate.userPrompt',
    fileName,
    issues,
  );
  if (postTranslateUserPrompt == null) return null;

  final rawMatch = raw['match'];
  Map<String, dynamic> matchMap = const {};
  if (rawMatch != null) {
    if (rawMatch is! Map<String, dynamic>) {
      issues.add('$fileName：match 必须是对象');
      return null;
    }
    matchMap = rawMatch;
  }
  final filenameKeywords = _parseStringList(
    matchMap['filenameKeywords'] ?? raw['filenameKeywords'],
    'match.filenameKeywords',
    fileName,
    issues,
  );
  if (filenameKeywords == null) return null;
  final rawPriority = matchMap['priority'] ?? raw['priority'];
  if (rawPriority != null && rawPriority is! num) {
    issues.add('$fileName：match.priority 必须是数字');
    return null;
  }
  final priority = (rawPriority as num?)?.toInt() ?? 0;

  return SubtitleOptimizationProfile(
    id: id,
    name: name.isEmpty ? id : name,
    description: description,
    filenameKeywords: [
      for (final keyword in filenameKeywords) keyword.toLowerCase(),
    ],
    priority: priority,
    stripPatterns: stripPatterns,
    dropPatterns: dropPatterns,
    noisePhrases: noisePhrases,
    sourceReplacements: sourceReplacements,
    translationReplacements: translationReplacements,
    translationPromptSuffix: promptSuffix,
    recognizeUserPrompt: recognizeUserPrompt,
    postTranslateUserPrompt: postTranslateUserPrompt,
    termRemaps: termRemaps,
    sourcePath: sourcePath,
  );
}

/// Returns every user profile whose filename keywords occur in the media
/// filename (case-insensitive), ordered by priority (higher first) and then by
/// catalog order (JSON file name). Used for multi-pack auto matching; an empty
/// list means the caller falls back to the built-in cleanup profile.
List<SubtitleOptimizationProfile> matchSubtitleProfilesByFilename(
  Iterable<SubtitleOptimizationProfile> profiles,
  String mediaPath,
) {
  final name = p.basename(mediaPath).toLowerCase();
  if (name.isEmpty) return const [];
  final matches = <(int, SubtitleOptimizationProfile)>[];
  var index = 0;
  for (final profile in profiles) {
    final order = index++;
    if (profile.builtin || profile.filenameKeywords.isEmpty) continue;
    var matched = false;
    for (final keyword in profile.filenameKeywords) {
      final needle = keyword.trim().toLowerCase();
      if (needle.isNotEmpty && name.contains(needle)) {
        matched = true;
        break;
      }
    }
    if (!matched) continue;
    matches.add((order, profile));
  }
  matches.sort((a, b) {
    final byPriority = b.$2.priority.compareTo(a.$2.priority);
    return byPriority != 0 ? byPriority : a.$1.compareTo(b.$1);
  });
  return [for (final entry in matches) entry.$2];
}

/// Picks the highest-priority user profile whose filename keywords occur in
/// the media filename (case-insensitive). Returns null when no profile matches
/// (the caller then uses the built-in cleanup profile). Ties keep the first
/// profile in catalog order, which is sorted by JSON file name.
SubtitleOptimizationProfile? matchSubtitleProfileByFilename(
  Iterable<SubtitleOptimizationProfile> profiles,
  String mediaPath,
) {
  final matches = matchSubtitleProfilesByFilename(profiles, mediaPath);
  return matches.isEmpty ? null : matches.first;
}

/// Copies an imported JSON profile into the private profile directory after
/// validating it with the same parser used at startup. Duplicate ids/files are
/// rejected. Returns the imported profile id.
Future<String> importSubtitleProfile(
  String sourcePath, {
  Directory? directory,
}) async {
  final source = File(sourcePath);
  if (!await source.exists()) {
    throw const SubtitleProfileException('找不到配置文件。');
  }
  final raw = await source.readAsString();
  return importSubtitleProfileJson(
    raw,
    directory: directory,
    fileName: p.basename(source.path),
  );
}

/// Imports an optimization profile from JSON pasted in the UI. The body uses
/// the same validation and duplicate checks as a file import, and is saved as
/// plain JSON under the private profile directory.
Future<String> importSubtitleProfileJson(
  String rawJson, {
  Directory? directory,
  String fileName = 'pasted-profile.json',
}) async {
  var normalized = rawJson.replaceAll('\uFEFF', '').trim();
  final fence = RegExp(
    r'^```(?:json)?\s*\n([\s\S]*?)\n```$',
    caseSensitive: false,
  ).firstMatch(normalized);
  if (fence != null) normalized = fence.group(1)!.trim();
  if (normalized.isEmpty) {
    throw const SubtitleProfileException('请先粘贴包含配置内容的 JSON。');
  }
  dynamic decoded;
  try {
    decoded = jsonDecode(normalized);
  } catch (exception) {
    throw SubtitleProfileException('JSON 解析失败：$exception');
  }
  if (decoded is! Map<String, dynamic>) {
    throw const SubtitleProfileException('配置顶层必须是 JSON 对象。');
  }
  final issues = <String>[];
  final profile = _parseProfile(decoded, fileName, issues);
  if (profile == null) {
    throw SubtitleProfileException(
      issues.isEmpty ? '配置内容无效。' : issues.join('；'),
    );
  }
  final dir = directory ?? await subtitleProfileDirectory();
  await dir.create(recursive: true);
  final catalog = await loadSubtitleProfileCatalog(directory: dir);
  if (catalog.profiles.any((existing) => existing.id == profile.id)) {
    throw SubtitleProfileException('已存在相同 id 的字幕优化配置：${profile.id}');
  }
  final safeName = profile.id.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  final target = File(p.join(dir.path, '$safeName.json'));
  if (await target.exists()) {
    throw SubtitleProfileException('优化配置目录中已存在同名文件：${p.basename(target.path)}');
  }
  await target.writeAsString(normalized, flush: true);
  return profile.id;
}

/// Exports a user profile to [targetPath], preserving the original JSON file.
/// Built-in cleanup and the virtual "auto" selector are not files and cannot be
/// exported.
Future<String> exportSubtitleProfile(
  String id,
  String targetPath, {
  Directory? directory,
}) async {
  final catalog = await loadSubtitleProfileCatalog(directory: directory);
  SubtitleOptimizationProfile? profile;
  for (final candidate in catalog.profiles) {
    if (candidate.id == id) profile = candidate;
  }
  if (profile == null) {
    throw SubtitleProfileException('未找到字幕优化配置：$id');
  }
  if (profile.builtin) {
    throw const SubtitleProfileException(
      '「默认清理」是内置规则，没有可导出的自定义 JSON；可在配置目录查看 example-profile.json.example 模板。',
    );
  }
  final sourcePath = profile.sourcePath;
  final source = sourcePath == null ? null : File(sourcePath);
  if (source == null || !await source.exists()) {
    throw const SubtitleProfileException('配置文件不存在或已被移动。');
  }
  final target = File(targetPath);
  if (!p.equals(p.canonicalize(source.path), p.canonicalize(target.path))) {
    await target.parent.create(recursive: true);
    await source.copy(target.path);
  }
  return target.path;
}

/// Deletes a user profile JSON file from the private profile directory. The
/// built-in default profile cannot be removed.
Future<String> removeSubtitleProfile(String id, {Directory? directory}) async {
  final catalog = await loadSubtitleProfileCatalog(directory: directory);
  SubtitleOptimizationProfile? profile;
  for (final candidate in catalog.profiles) {
    if (candidate.id == id) profile = candidate;
  }
  if (profile == null) {
    throw SubtitleProfileException('未找到字幕优化配置：$id');
  }
  if (profile.builtin) {
    throw const SubtitleProfileException('内置「默认清理」不能删除。');
  }
  final sourcePath = profile.sourcePath;
  if (sourcePath != null) {
    final source = File(sourcePath);
    if (await source.exists()) await source.delete();
  }
  return profile.id;
}

/// Saves the two optional user prompts into an existing private profile JSON
/// file. The file is reformatted as pretty JSON; all other fields (rules,
/// keywords, glossary) are preserved. An empty prompt removes the key.
Future<String> saveSubtitleProfilePrompts(
  String id, {
  required String recognizeUserPrompt,
  required String postTranslateUserPrompt,
  String? translationPromptSuffix,
  Directory? directory,
}) async {
  final catalog = await loadSubtitleProfileCatalog(directory: directory);
  SubtitleOptimizationProfile? profile;
  for (final candidate in catalog.profiles) {
    if (candidate.id == id) profile = candidate;
  }
  if (profile == null) {
    throw SubtitleProfileException('未找到字幕优化配置：$id');
  }
  if (profile.builtin) {
    throw const SubtitleProfileException('「默认清理」是内置规则，不能保存提示词；请新建或导入一个私人配置。');
  }
  final sourcePath = profile.sourcePath;
  if (sourcePath == null || !await File(sourcePath).exists()) {
    throw const SubtitleProfileException('配置文件不存在或已被移动。');
  }
  final decoded = jsonDecode(await File(sourcePath).readAsString());
  if (decoded is! Map<String, dynamic>) {
    throw const SubtitleProfileException('配置顶层必须是 JSON 对象。');
  }
  Object? stagesRaw = decoded['stages'];
  Map<String, dynamic> stages;
  if (stagesRaw == null) {
    stages = <String, dynamic>{};
    decoded['stages'] = stages;
  } else if (stagesRaw is Map<String, dynamic>) {
    stages = stagesRaw;
  } else {
    throw const SubtitleProfileException('stages 必须是对象。');
  }
  Map<String, dynamic> stageMap(String name) {
    final raw = stages[name];
    if (raw == null) {
      final created = <String, dynamic>{};
      stages[name] = created;
      return created;
    }
    if (raw is Map<String, dynamic>) return raw;
    throw SubtitleProfileException('stages.$name 必须是对象。');
  }

  void writePrompt(String stageName, String key, String value) {
    final stage = stageMap(stageName);
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      stage.remove(key);
    } else {
      stage[key] = trimmed;
    }
  }

  writePrompt('recognize', 'userPrompt', recognizeUserPrompt);
  if (translationPromptSuffix != null) {
    writePrompt('translate', 'promptSuffix', translationPromptSuffix);
  }
  writePrompt('postTranslate', 'userPrompt', postTranslateUserPrompt);
  final formatted = '${const JsonEncoder.withIndent('  ').convert(decoded)}\n';
  await File(sourcePath).writeAsString(formatted);
  return profile.id;
}

/// Creates a new private v2 profile that only carries optional prompt settings
/// (and optional filename matching keywords). Used by the in-app prompt editor
/// so users do not have to hand-write a JSON file before enabling prompts.
Future<String> createSubtitleProfileWithPrompts({
  required String name,
  required String recognizeUserPrompt,
  required String postTranslateUserPrompt,
  String translationPromptSuffix = '',
  List<String> filenameKeywords = const [],
  int priority = 0,
  Directory? directory,
}) async {
  final dir = directory ?? await subtitleProfileDirectory();
  await dir.create(recursive: true);
  final catalog = await loadSubtitleProfileCatalog(directory: dir);
  final existingIds = catalog.profiles.map((profile) => profile.id).toSet();
  final stamp = DateTime.now().millisecondsSinceEpoch;
  var id = 'private.prompts-$stamp';
  var seq = 1;
  while (existingIds.contains(id)) {
    id = 'private.prompts-$stamp-${seq++}';
  }
  final trimmedName = name.trim().isEmpty ? '我的提示词配置' : name.trim();
  final keywords = <String>[
    for (final keyword in filenameKeywords)
      if (keyword.trim().isNotEmpty) keyword.trim(),
  ];
  final stages = <String, dynamic>{};
  final recognize = recognizeUserPrompt.trim();
  if (recognize.isNotEmpty) {
    stages['recognize'] = {'userPrompt': recognize};
  }
  final translate = translationPromptSuffix.trim();
  if (translate.isNotEmpty) {
    stages['translate'] = {'promptSuffix': translate};
  }
  final postTranslate = postTranslateUserPrompt.trim();
  if (postTranslate.isNotEmpty) {
    stages['postTranslate'] = {'userPrompt': postTranslate};
  }
  final data = <String, dynamic>{
    'version': 2,
    'id': id,
    'name': trimmedName,
    'description': '由应用内提示词编辑创建；可在管理优化配置中继续修改或导出。',
    if (keywords.isNotEmpty)
      'match': {'filenameKeywords': keywords, 'priority': priority},
    'stages': stages,
  };
  final issues = <String>[];
  final parsed = _parseProfile(data, '$id.json', issues);
  if (parsed == null) {
    throw SubtitleProfileException(
      issues.isEmpty ? '提示词配置内容无效。' : issues.join('；'),
    );
  }
  final file = File(p.join(dir.path, '$id.json'));
  await file.writeAsString(
    '${const JsonEncoder.withIndent('  ').convert(data)}\n',
  );
  return id;
}

String? _parsePromptText(
  Object? value,
  String field,
  String fileName,
  List<String> issues,
) {
  if (value == null) return '';
  if (value is! String) {
    issues.add('$fileName：$field 必须是字符串');
    return null;
  }
  return value.trim();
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

List<String>? _parseStringList(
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
  final strings = <String>[];
  for (final entry in value) {
    if (entry is! String) {
      issues.add('$fileName：$field 只能包含字符串');
      return null;
    }
    final trimmed = entry.trim();
    if (trimmed.isNotEmpty) strings.add(trimmed);
  }
  return strings;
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
      SubtitleTermRemap(sourceTerms: sources, target: target, aliases: aliases),
    );
  }
  return remaps;
}
