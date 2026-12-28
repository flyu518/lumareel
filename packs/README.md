# Lumareel AV 字幕优化私有包

这里是 19 个**通用 AV 字幕优化模板**（version 2 JSON），覆盖清理基座、跨行一致性、人名模板、双语风格，以及 10 个题材包和 5 个可选补充包。它们是彼此独立、可单独导入的纯 JSON：只包含正则、整行短语与提示词，不执行代码，不携带模型、LUT、shader、词表数据库或任何第三方二进制/私有数据。

> 这些包是通用模板，不是 Transub Player 私有词表或提示词的复制品，也不包含任何真实站点名、演员真名、私人术语或露骨词表。`av.names-actors` 和 `templates/term-overlay.example.json` 只有带 `【占位】` 的演示条目；使用前请替换成你自己的私人词表，并且不要把私人内容提交到公开仓库。分析报告见 [TRANSBUB_OPTIMIZATION.md](../docs/TRANSBUB_OPTIMIZATION.md)。

## 包清单（19 个）

| 层 | ID / 文件 | 名称 | 默认优先级 | 自动匹配关键词 | 作用 |
|---|---|---|---|---|---|
| A 横切 | [av.cleanup-base](av/av.cleanup-base.json) | AV 通用清理基座 | 100 | 无（手动） | 清理整行 CTA/片尾套话/广告水印/署名/URL/账号等；非语音标签；保守提示词。纯发声的叠字/长音/连续多词由应用内置过滤处理。 |
| A 横切 | [av.dialogue-consistent](av/av.dialogue-consistent.json) | AV 跨行一致性（术语/称呼/人名） | 80 | 无（手动） | 统一人名、术语、称谓、敬称与自称口径；提醒称呼随关系变化。 |
| A 横切 | [av.names-actors](av/av.names-actors.json) | AV 人名固定译名模板（角色/演员/作品） | 70 | 无（手动） | 3 条 `【占位】` 术语模板；用户填自己的角色/演员/作品固定译名。 |
| A 横切 | [av.bilingual](av/av.bilingual.json) | AV 双语与保留原文风格 | 60 | 无（手动） | 双语显示时的简洁译文与必要保留原文关键词；不改变导出模式。 |
| B 题材 | [av.drama](av/av.drama.json) | AV 剧情/叙事向 | 50 | 剧情/drama/ドラマ 等 | 潜台词、情绪层次、克制口语，避免解释过度。 |
| B 题材 | [av.romance](av/av.romance.json) | AV 恋爱/情感向 | 50 | romance/恋爱/恋愛 等 | 含蓄、有分寸、保留试探与暧昧，不甜腻不直白化。 |
| B 题材 | [av.taboo](av/av.taboo.json) | AV 禁忌/背德题材 | 50 | taboo/禁忌/禁断 等 | 保留紧张与潜台词，不说教、不猎奇加戏、不擅自净化。 |
| B 题材 | [av.power-play](av/av.power-play.json) | AV 权力关系/命令与服从 | 50 | power-play/支配/命令 等 | 命令、请求、服从/反抗的语气层级与称呼一致。 |
| B 题材 | [av.fantasy-roleplay](av/av.fantasy-roleplay.json) | AV 奇幻/Cosplay/角色扮演 | 50 | fantasy/cosplay/角色扮演 等 | 设定名词、称号、技能名与口癖统一，保留仪式感/中二感。 |
| B 题材 | [av.amateur-live](av/av.amateur-live.json) | AV 业余感/直播/自拍 | 50 | amateur/livestream/直播/素人 等 | 即兴、碎片化、对镜头说话的口语感；额外清理 LIVE/直播中/即将开始等叠层标签。 |
| B 题材 | [av.interview-bts](av/av.interview-bts.json) | AV 访谈/幕后/花絮 | 50 | interview/幕后/making 等 | 保留问答关系、第一人称、停顿与口语感，不书面化、不合并问答。 |
| B 题材 | [av.ensemble](av/av.ensemble.json) | AV 多人/群像对白 | 50 | ensemble/共演/群像/多人 等 | 无说话人分离，仅靠称呼/敬称/指代与上下文一致；额外清 crowd/chatter 标签。 |
| B 题材 | [av.anime-cg](av/av.anime-cg.json) | AV 动画/CG/二次元 | 50 | anime/3dcg/アニメ/动漫 等 | 保留口癖、称呼与夸张反应；拟声自然化；不添加颜文字/特效标记。 |
| B 题材 | [av.heavy](av/av.heavy.json) | AV 重型清理与密集噪音 | 90 | heavy/hardcore/重口/過激 等 | 基座清理 + 更激进的整行纯发声正则（可选）；本包额外规则不删“嗯/唔”叠字，但内置纯发声过滤仍按自身规则处理。 |
| C 补充 | [av.same-sex](av/av.same-sex.json) | AV 同性/百合/耽美（可选） | 46 | same-sex/百合/同性 等 | 称呼、代词、关系阶段与反刻板化口径。 |
| C 补充 | [av.vintage](av/av.vintage.json) | AV 复古/老片（可选） | 46 | vintage/retro/昭和/复古 等 | 年代贴合的用词与称呼，避免现代网络语/违和梗，不过度仿古。 |
| C 补充 | [av.mature-family](av/av.mature-family.json) | AV 家庭/成熟关系（可选） | 46 | stepmother/熟女/人妻/家族 等 | 亲属称谓、长辈晚辈语气与关系一致，避免关系错译、说教、猎奇化。 |
| C 补充 | [av.fansub-style](av/av.fansub-style.json) | AV 粉丝字幕风格（可选，纯文本） | 44 | fansub/字幕组/汉化/精校 等 | 纯文本风格：简洁、口语、术语统一；不生成 ASS 特效/样式/排版。 |
| C 补充 | [av.multilang](av/av.multilang.json) | AV 多语言混说（可选） | 42 | multilingual/多语言/口译/翻译官 等 | 保留原文语言分布与语码转换，只翻译需要翻译的片段，不猜译。 |

关键词只是**模板**：自动匹配只看媒体文件名（basename）小写包含，不索引目录、标题或字幕内容；请按自己的命名习惯增删。每个包的完整关键词都在对应 JSON 的 `match.filenameKeywords` 中。

可选模板：[templates/term-overlay.example.json](templates/term-overlay.example.json)（私人术语覆盖，复制改名后使用，不计入 19 个包）。

## 快速开始

### 方式 A：应用内导入

1. 打开 Lumareel，进入「字幕工坊 → 优化配置 → 管理优化配置」（设置页也有入口）。
2. 点「导入配置…」，选择 `packs/av/` 下的一个或多个 JSON（需要逐个导入）。
3. 导入成功后会校验并复制为 `<id>.json` 到私人配置目录，并自动启用；**导入不会停用已启用的其他包**，新导入的包会追加到手动启用列表末尾。重复 id、同名文件、JSON 语法/字段/正则错误会被拒绝并提示。
4. 在「管理优化配置」里可以继续启用/取消启用其他包，点「刷新」可重新读取手动改过的 JSON；编辑提示词时点卡片上的「编辑翻译附加要求 / 识别后校对 / 译后润色提示词」（会把该 JSON 重排为 2 空格缩进，其余字段保留）。
5. 导出：私人包卡片上的「导出」会另存原始 JSON 文件（保留你在磁盘上的格式）。内置「默认清理」不是文件，不能导出；要导出模板请用「说明与示例」或直接复制本目录文件。

### 方式 B：直接复制文件

Windows 私人配置目录：

```text
%APPDATA%\com.lumareel\lumareel\subtitle_profiles\
```

- 可在资源管理器地址栏粘贴 `%APPDATA%` 后逐层进入；目录不存在时先启动一次应用，或在「管理优化配置」点「打开配置目录」。
- 把需要的 `*.json` 复制进去（建议文件名与 `id` 一致，如 `av.cleanup-base.json`）。重名文件/重复 id/非法配置会在「管理优化配置」显示问题并跳过，不影响其他包。
- 复制后在界面点「刷新」或重启应用。默认首次加载会生成 `README.txt` 与 `example-profile.json.example`，不要覆盖它们。
- 可用环境变量 `LUMAREEL_SUBTITLE_PROFILES_DIR` 指向别的目录（便携/测试用）；应用内导入的包也会写到该目录。
- 私人配置目录不在仓库里；本目录的 `packs/av/*.json` 只是模板源。不要把私人目录提交到 Git，也不要提交真实站点名、演员表、用户术语或截图。

### 自动匹配还是手动叠加？

- **自动匹配（按文件名）**：在「管理优化配置」启用「自动匹配场景」；所有 `filenameKeywords` 非空且命中的包会**全部**按 `priority` 降序叠加，同优先级按 JSON 文件名排序。未命中任何包时只运行内置清理。
- **手动启用**：勾选具体包（可多个）；它们按**启用顺序**追加在自动匹配包之后执行。横切包（cleanup-base / dialogue-consistent / names-actors / bilingual）默认关键词为空，只能手动启用，避免被通用词误触发。
- 自动匹配和手动启用可以同时使用；同一个包重复出现只保留一次。自动匹配包总是在显式启用的包之前执行。

## 多包叠加语义（与当前实现一致）

内置清理与纯发声过滤始终生效，不需要包；在此基础上按以下顺序合成：

1. **执行顺序**：先自动匹配命中包（`priority` 降序、同优先级文件名序），再按手动启用顺序追加；默认清理不参与合成但始终在规则链最前面。导入会把新包追加到手动列表末尾。
2. **清理规则**：`stripPatterns`（删除匹配文本，替换为空格）与 `dropPatterns`（整行丢弃）按包顺序执行；完全相同的模式去重。
3. **替换规则**：`sourceReplacements` / `translationReplacements` 按包顺序依次执行；同一模式在不同包中替换结果不同时，界面显示「叠加提示」，后启用的包更晚生效、最终覆盖前者。
4. **noisePhrases**：整个集合合并（并集）；匹配在清理与替换之后，按整行、忽略大小写匹配。
5. **glossary**：合并；同一源词（忽略大小写）在不同包中译法不同时，以后启用的包为准，较早的 target 会加入 `aliases` 参与译后替换，并在「叠加提示」中报告冲突。相同 target 的重复条目会去重。
6. **提示词**：非空的 `translate.promptSuffix`、`recognize.userPrompt`、`postTranslate.userPrompt` 分别按包顺序合并，每条前加 `【包名】` 标签，内容完全相同的提示词去重；`description` 也会按「包名：描述」合并（只作界面/提示词上下文说明）。
7. **纯发声过滤**：在所有规则之后，应用内置的保守检测会再次检查整行纯发声；例如单字“啊/嗯/うん”保留，叠字/长音/连续多个纯发声会被丢弃。**任何包都不能关闭内置清理或纯发声过滤。**
8. **提示词不删除行**：提示词阶段的固定系统提示词要求等长、同序、不合并/拆分/丢弃行，并保持目标语言；`userPrompt` 只能给场景、语气、术语与修改重点，不能覆盖硬规则。因此整行清理（广告、CTA、纯噪音等）必须由 `dropPatterns` 或内置过滤完成，提示词只负责行内语义/重复压缩与用词。

### 调整顺序

- 自动匹配包：改 `priority`（越大越靠前）；同优先级按 JSON 文件名排序；也可直接改关键词。
- 手动启用包：当前界面**没有拖拽排序**；按期望顺序逐个勾选即可，先勾的在前。已在列表中的包，取消启用再重新启用会排到手动列表末尾；导入的包也追加到末尾。自动匹配包始终排在手动包之前。
- 要精确控制多包顺序，也可把几个包合并成一个 JSON（注意规则与提示词顺序）；不建议为了顺序问题改应用代码。

### 修改冲突包

- 先看「管理优化配置」的「叠加提示（n）」：悬停可看完整内容，里面会写明冲突字段、模式/术语、前后包名与最终生效者。
- **术语冲突**（同一源词译法不同）：找到提示里的两个包，改其中一个包的 `glossary`（改 `target`/`aliases`/`source`），或停用其中一个；如果确实需要覆盖，保留两个包并让目标包**更晚启用**即可（自动匹配下则调整关键词/优先级使目标包更靠后生效），冲突会作为提示保留。
- **替换冲突**（同一正则在两包中 replacement 不同）：把其中一个包的同模式规则改成不同 pattern（或把规则合并到更晚启用的包）；后启用者更晚执行并覆盖前者。
- 改完 JSON 后点「刷新」；无效正则/类型错误会让整个文件被跳过并显示问题，所以建议每次只改一个包。
- 本仓库 19 个包默认**没有 source/translation replacements、没有 glossary 冲突**（只有 names-actors 的 3 条占位术语），设计上尽量互补；冲突主要来自你后来添加的私人词表。提示词也可能互相叠加成较长文本，若模型遵循变差，先减少启用包数。

## 推荐组合

不要一次启用全部 19 个：主题提示词可能互相拉扯（例如 vintage 的“避免现代语”与 amateur-live 的“即时口语”），合并后的提示词也会变长，本地小模型更容易忽略或回显部分指令。建议：

- **基础**：`av.cleanup-base`（或 `av.heavy`，两者相同规则自动去重）。
- **一个主题材**：按作品选 `av.drama` / `av.romance` / `av.taboo` / `av.power-play` / `av.fantasy-roleplay` / `av.amateur-live` / `av.interview-bts` / `av.ensemble` / `av.anime-cg` 中的一个。
- **补充**：最多再选 1–2 个真正相关的补充包，例如 `av.same-sex` + `av.romance`、`av.vintage` + `av.drama`、`av.mature-family` + `av.dialogue-consistent`、`av.fansub-style` + `av.bilingual`、`av.multilang` + `av.dialogue-consistent`。
- **专名**：需要固定人名/演员名/作品名时，先替换 `av.names-actors` 的占位术语再启用；它和 `av.dialogue-consistent` 互补（一个提供词表兜底，一个给一致性口径）。
- `av.heavy` 只建议用于整片纯发声/重复很多、且你确认保留规则可接受的素材；它与 `av.cleanup-base` 叠加安全（相同模式去重），但会多出更激进的纯发声正则。对白密集、短叹词有意义的作品优先用基座或仅依赖内置过滤。

## 提示词与模型注意事项

- 提示词是**软约束**：固定系统提示词与输出校验只能保证条数、顺序、目标语言与明显长度异常，不保证模型完全遵循语气、术语或称呼要求；`promptSuffix` 与 `userPrompt` 可能被本地小模型忽略、部分遵循或回显。重要术语请用 `glossary` / 替换规则兜底（本包仅 names-actors 带占位 glossary，其余需你自行添加）。
- 三个提示词阶段分别是：`stages.translate.promptSuffix`（追加到翻译系统提示词，参与风格/术语指导）、`stages.recognize.userPrompt`（识别后校对）、`stages.postTranslate.userPrompt`（译后润色）。`userPrompt` 留空则不调用对应 LLM 阶段；本包 19 个文件的提示词都为非空，启用任一带提示词的包就会让对应阶段生效（具体以当前版本的任务管线为准）。
- 提示词阶段跟随当前翻译引擎：仅需要翻译的任务会运行；识别校对只在重新识别（不复用已识别原文）时运行；云端会在翻译之外增加 1–2 次 chat 请求并可能额外计费；本地会额外耗时。具体以应用「说明与示例」和当前版本行为为准。
- 合并多个包后提示词会带 `【包名】` 前缀并变长（每个包通常 1–2 句）；本地 4B 模型对长提示更易忽略/回显，建议先只启用 2–3 个包，在 1–2 条短视频上对比效果，再逐步增加。
- 所有包的提示词都用“源语言 / 目标语言 / 原文 / 译文 / 自然口语字幕”等通用表述，不写死源语言或目标语言；目标语言由 Lumareel 当前的字幕目标语言设置与翻译系统提示词决定。
- 本包中的识别校对与译后润色提示词都不要求模型删行、空行、合并或改写语言；纯删除动作只发生在 `dropPatterns` 与内置过滤中。请自行添加 `userPrompt` 时也保持这一点，否则会与固定系统提示词冲突。

## 私人词表与术语

- `glossary` 条目格式：`{"source": ["源语言写法", "别名", "其他语言写法"], "target": "目标语言标准写法", "aliases": ["目标语言常见误译"]}`。`source` 必须是字符串或字符串数组；`target` 非空；`aliases` 可选。
- **target 和 aliases 是目标语言专属的**：如果目标语言从简体中文切到繁體中文、English、日本語、한국어，需要为每种目标语言准备各自的 target/aliases（复制包、改 id 与术语即可）。`source` 可以混合多语言写法与缩写，方便同一行原文以不同语言出现时触发。
- Lumareel 的 glossary 是**原文触发**的：只有原文行包含 `source` 中任一项时，才会在译文里把 `aliases`/`source` 替换成 `target`，并自动生成紧凑术语提示；ASCII 源词按整词匹配，其他按子串匹配，不做词形还原或语义判断。因此：
  - 想修正**所有**译文中都出现的错译（不论原文行是否提到），用 `postTranslate.translationReplacements`（带 `caseSensitive`）或 `sourceReplacements`；它们会作用于每行，且只在生成任务时生效（旧字幕显示时不会重跑替换）。
  - 想让术语触发更稳，把常见别名/异体写法都放进 `source`；把常见错误译法放进 `aliases`。
- 替换的 `replacement` 支持 `$1` / `${1}` 反向引用（当前版本已支持）；本包 19 个文件都不使用反向引用，方便在旧版本/其他构建上工作。Dart `RegExp` 语法；`dropPatterns`/`stripPatterns` 默认区分大小写（本包英文规则已显式写成 `[Xx]` 大小写类，所以看起来较长）；替换规则可用 `caseSensitive: false`。
- **避免 target 包含 source 或 alias 作为子串**：译后术语替换会按候选词长度依次替换，若 target 里又包含某个 source/alias，可能被再次替换而导致重复（例如占位目标不要写成 source 的前缀扩展）。`av.names-actors` 的占位示例已避开这一点；自定义时请留意。
- 模板：`packs/templates/term-overlay.example.json` 是合法的 v2 配置，复制到私人目录后改文件名与唯一 `id`，替换 `【占位】` 即可作为独立的术语覆盖包；也可以直接把术语加到某个已有包的 `glossary`。
- **隐私**：真实站点名、演员真名、角色/作品私人译名、用户词表、日志、截图都不要提交到公开仓库；本仓库只保留通用模板和 `【占位】` 示例。Transub 的私有词表、密封包、LUT、shader 等资产没有也不应复制进本仓库。

## 清理边界与能力说明

- **纯发声/拟声**：应用内置过滤始终执行，保留单字“啊/嗯/うん”等短对白，去除叠字、长音与连续纯发声（具体以当前 `subtitle_filter.dart` 为准）。`av.cleanup-base` 不再重复添加纯发声删除正则，只补充非语音标签（heavy breathing / panting / 喘ぎ声 等）、CTA、片尾套话、广告水印、署名、URL/账号与提示词；`av.heavy` 额外带更激进的整行纯发声正则（可选）。这避免与内置过滤重复、也避免两层阈值互相冲突。
- **音频侧**：文本规则不替代 VAD/非语音过滤/音频清洗；纯音乐、环境声、无法被转写为文字的喘息/叫声应优先由音频侧处理。基座/重型包都只是文本侧补充，不能保证“听不到的声音一定被删”或“有效的短叹词一定保留”。
- **多人/群像**：当前没有说话人分离（diarization），`av.ensemble` 的称呼/指代处理依赖文本线索（敬称、自称、问答配对、上下文），不能可靠判断“每句是谁说的”；它不会给每行添加说话人标签。需要说话人标签时请用外部带 diarization 的工具或人工处理。
- **双语**：`av.bilingual` 只影响译文风格与保留原文关键词的方式，不生成双语文件、不改变单语/双语导出模式；若应用已把原文和译文分列，译文不应再整句重复原文。
- **粉丝字幕风格**：`av.fansub-style` 只调文本（简洁、口语、术语统一），不生成、不解析、不渲染 ASS 特效/样式/字体/位置/颜色；也不会改变 Lumareel 的导出格式。请勿在 `userPrompt` 里要求模型输出 ASS 标签，固定系统提示词也要求纯 JSON 字符串数组。
- **题材包**：不改变剧情事实、人物关系与原文直白度；只做语气、称呼、术语与润色指导。若题材包之间的建议冲突（如一包要求“保留古语”、另一包要求“即时网络口语”），请只启用最相关的一个或按作品语境修改提示词。
- **自动匹配**：按文件名子串匹配，不理解语义；`group`、`party`、`boss`、`heavy`、`interview`、`documentary` 等关键词可能误命中同类题材的其他视频，请按自己的命名习惯裁剪关键词 / 调整优先级，或改用关键词为空的横切包手动叠加。

## 当前限制与兼容性

- `version: 2`；字段与当前解析器一致：`id, name, description, match.filenameKeywords, match.priority, stages.recognize.{stripPatterns, dropPatterns, noisePhrases, sourceReplacements, userPrompt}, stages.translate.{promptSuffix, glossary}, stages.postTranslate.{translationReplacements, userPrompt}`。无未知顶层字段。
- 所有 `id` 唯一、符合 `^[A-Za-z0-9._-]+$`、不以 `builtin.` 开头；文件名与 id 一致。
- 不使用签名/密封/版本校验/自动更新/市场/模型下载；纯 JSON 文本规则，无代码执行、无外部 HTTP。
- 配置解析失败、重复 id、非法正则/类型会被跳过并在界面提示；同 id 的包不会互相覆盖。
- 自动匹配只作用于文件名（basename），不索引目录/标题/字幕内容；横切包默认没有关键词，因此不会自动命中。
- 提示词阶段依赖当前翻译引擎；不使用翻译（仅识别原文）的任务不运行提示词阶段；旧字幕回放显示时只应用内置清理与 strip/drop/noise（不重跑 replacements / glossary 替换），新生成任务才会应用全部规则。
- 本包的英文清理正则较长（为兼容不使用内联大小写标志的实现）；如果你在低性能设备上处理极长字幕，可删掉暂时不用的规则或只保留基座。
- 正则行为以 Dart `RegExp` 为准；本包仅使用 Dart 支持的常用特性（无 lookbehind；有向前查找与 `\1` 回引用于纯发声整行匹配，均在当前解析器中验证可编译）。

## 校验记录

在 Dart 3.14.4（Flutter SDK 自带）下，使用仓库当前 `composeSubtitleProfiles`、`cleanSubtitleText`、`applySubtitleTermRemaps` 做了只读校验（脚本不在仓库内）：

- 19 个 JSON：全部 JSON 语法合法、version=2、id 唯一/格式合法/不以 builtin. 开头、文件名=id、字段类型与空值约束通过。
- 全部 cleanup 正则（46 条 dropPatterns + 4 条 stripPatterns；3 个包共 128 条 noisePhrases；3 条占位 glossary）在 Dart 中均可编译；无 replacement 反向引用依赖。
- 合成样例验证（base/heavy/amateur-live/ensemble/names-actors + 6 包叠加）：单字“啊/嗯/うん”等保留，明确 CTA/署名/水印/标签删除；“关注我/点赞/谢谢”等不误删；base+heavy 相同模式去重；6 包合成的 glossary=3、strip=2、drop=26，`diagnostics=0`；术语占位替换与来源触发通过。
- 校验合计 917 项检查，0 失败。完整校验记录与说明见 `docs/TRANSBUB_OPTIMIZATION.md`。

## 合规与免责声明

- 仅处理你有权处理的内容，并遵守所在地法律、平台条款与同意规则；这些模板不规避、不替代任何法律/平台/年龄限制，也不对内容合法性或准确性作背书。
- 这些包是私人字幕文本优化模板，不构成对任何第三方产品、词表或服务的复制、授权或关联；Transub 的分析仅用于理解通用优化机制，详见 `docs/TRANSBUB_OPTIMIZATION.md`。
- 机器翻译与提示词润色可能出错；发布前请人工校对，尤其是人名、术语、称呼、敏感语境与事实信息。
