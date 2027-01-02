/// Public copy for the in-app guides (kept versioned with the source so the
/// guides never need a network connection to open or refresh).
class AiHelpCopy {
  const AiHelpCopy._();

  /// Short instruction copied into an external AI along with the schema and
  /// request details. The actual schema-like bullet points are in the full
  /// guide so a user can copy once and paste into a chat.
  static const String genericOpening =
      '你是 Lumareel 配置生成器。请只输出一个合法 JSON 对象，不要解释，不要输出 Markdown 代码围栏。';
}

class ResolverAiGuide {
  const ResolverAiGuide._();

  static const String docTitle = '网页解析规则：给 AI 的说明';
  static const String docIntro =
      '这份说明用于让外部 AI 生成 Lumareel 网页解析规则。规则只声明页面匹配方式和提取方式，不执行脚本、不读取本地文件。生成后请在 Lumareel 的「网页播放解析 → 导入规则包」或「粘贴 JSON 导入」中验证，并用「测试 URL」确认真实结果。';

  /// Complete prompt that a non-coder can copy and paste to their own AI,
  /// followed by a short description of their target site.
  static const String copyPrompt = '''你是 Lumareel 网页解析规则生成器。请根据我提供的网站页面信息，只输出一个合法 JSON 对象，不要解释，不要输出 Markdown 代码围栏。

规则限制：
1. id 必填，由字母、数字、点、下划线和连字符组成，长度 2–64，不能以 builtin. 开头。
2. name、version 可选；priority 为 1–999（数字越大越先尝试）；enabled 为 true/false，可选。
3. match 必须包含 hosts、pathRegex、htmlContains 至少一项。hosts 支持精确域名与 *.example.com；pathRegex 匹配 路径?查询；htmlContains 是页面必须出现的文本。不要匹配所有页面。
4. extract.mode 只可三选一：
   - htmlRegex：{pattern, group?}，从 HTML 正则提取直链。
   - jsonScript：{scriptId, path, encryptPath?, titlePath?}，从内嵌 JSON / JS 变量读取直链；encryptPath 非 0 会被拒绝。
   - postJson：{scriptId, endpointKey?, endpoint?, episodeKey?, body?, responsePath?, titlePath?}，读取内嵌配置后 POST 播放接口。endpointKey 默认 playbackEndpoint，responsePath 默认 data.streams.main。
5. episodes 可选，目前只支持 {mode: "htmlLinks", hrefRegex, numberGroup?}，扫描页面链接生成选集；不需要选集就省略 episodes。
6. JSON 字符串里的反斜杠必须双写，正则要用 JavaScript/Dart 风格。不要写注释、自定义请求头、登录流程、WAF 绕过或脚本。规则只允许 http/https。
7. 无法确认的字段请省略，不要编造页面不存在的接口；如果你不能确定，告诉我还需要查看 HTML 的哪一部分。

以下是我的网站信息：
- 目标网站 / 页面 URL：<填写>
- 页面 HTML 中播放器或播放地址的样子（可粘贴相关片段）：<填写>
- 播放地址是：直接出现在 HTML / 内嵌 JSON 配置 / 需要 POST 接口 / 不确定
- 是否需要识别选集列表：<是 / 否>
- 是否要求登录或验证码：<是 / 否>
- 其他说明：<填写>
''';

  static const String fieldNotes = '''字段速查
- match：hosts、pathRegex、htmlContains，至少填写一项；pathRegex 匹配「路径?查询」。
- extract.mode：htmlRegex（pattern + group）、jsonScript（scriptId + path）、postJson（scriptId + endpoint / endpointKey + responsePath）。
- episodes：目前只支持 htmlLinks（hrefRegex + numberGroup）。
- priority：1–999，越大越先尝试。非法 JSON / 正则会在导入时或加载列表中显示原因。
- htmlRegex 模式开启忽略大小写与 dotAll；最终地址须为 http/https 且是支持的媒体类型或包含 m3u8。
- 不支持：脚本、登录流程、复杂 WAF、加密播放配置、自定义请求头。''';

  static const String copySteps =
      '把「复制 AI 提示词」整段粘给外部 AI，在末尾填入你的页面信息。AI 给出 JSON 后：点「粘贴 JSON 导入」，或保存为 .json 再用「导入规则包」。示例只匹配 example.com，改好站点再启用。';
}

class SubtitleAiGuide {
  const SubtitleAiGuide._();

  static const String docTitle = '字幕优化配置：给 AI 的说明';
  static const String docIntro =
      '这份说明用于让外部 AI 生成 Lumareel 字幕优化配置。配置是纯 JSON 文本规则和提示词，不执行代码、不访问网络；它不能替代识别或翻译模型。生成后请在「字幕优化配置 → 粘贴 JSON 导入 / 导入配置」中校验，并用 1–2 条短视频对比字幕效果后再采用。';

  static const String copyPrompt =
      '''你是 Lumareel 字幕优化配置生成器。请根据我的需求，只输出一个合法 JSON 对象，不要解释，不要输出 Markdown 代码围栏。

要求：
1. 使用 "version": 2；顶层包含唯一 id（仅字母、数字、点、下划线和连字符，不能以 builtin. 开头）、name，可选 description。
2. 可写 match.filenameKeywords（字符串数组）和 match.priority（数字）。关键词只匹配媒体文件名（basename，不区分大小写），不是标题或字幕内容。
3. stages 只允许包含 recognize、translate、postTranslate。
   - recognize 可用 stripPatterns、dropPatterns、noisePhrases（字符串数组）、sourceReplacements、userPrompt。
   - translate 可用 promptSuffix、glossary。
   - postTranslate 可用 translationReplacements、userPrompt。
   不要使用未列出的字段、脚本、注释或 HTML。
4. 正则与替换对象的写法：
   - 正则在 JSON 字符串中要双反斜杠，例如 "^◆\\\\s*"。
   - sourceReplacements / translationReplacements 是 {"pattern": "...", "replacement": "..."} 数组，可加 caseSensitive。
   - glossary 是 {"source": ["原文写法"], "target": "标准译名", "aliases": ["常见误译"]} 数组。
5. userPrompt / promptSuffix 只写字幕校对、翻译、润色风格与术语要求，不要要求输出字幕时间轴、解释、编号或 Markdown。
6. 不要编造未确认的人名或术语；不确定的术语请省略或写成明确占位，不要虚构事实。
7. 规则无法执行代码或访问网络；只输出配置，不要声称已经测试或保证效果。

我的需求：
- 视频类型 / 内容：<填写>
- 目标语言：<填写>
- 要保留或固定的专名 / 术语：<填写，可留空>
- 要删除的标签 / 套话 / 噪音：<填写>
- 语气风格与禁止行为：<填写>
- 是否需要识别后校对 / 译后润色：<填写>
''';

  static const String fieldNotes = '''字段速查
- recognize：stripPatterns（删匹配片段）、dropPatterns（删整行）、noisePhrases（整行噪音短语）、sourceReplacements（原文替换）、userPrompt（识别后校对提示词）。
- translate：promptSuffix（附加到翻译提示词）、glossary（source 命中才触发；target 是标准译名，aliases 是常见误译）。
- postTranslate：translationReplacements（译文替换）、userPrompt（译后润色提示词）。
- userPrompt / promptSuffix 是软约束；固定系统提示词会保护行数、顺序与时间轴，但本地小模型可能忽略自由文本要求。
- 一个场景一个 JSON；可启用多个包叠加。没有执行代码 / 自定义 HTTP / 外部模型加载。''';

  static const String copySteps =
      '点「复制 AI 提示词」把字段要求和 JSON 结构发给外部 AI，替换末尾的需求占位。把 AI 返回的 JSON 粘到「粘贴 JSON 导入」，或保存为 .json 后点「导入配置…」。你仍需要在「新建提示词配置」或编辑器里填写 / 调整提示词，不要直接粘贴进播放器作为聊天内容。';
}
