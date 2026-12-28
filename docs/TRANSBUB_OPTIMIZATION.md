# Transub Player 优化能力 REA 与 Lumareel 字幕优化包映射

日期：2026-12-29
范围：Transub Player 2.1.0 本机安装的只读静态分析；Lumareel 字幕优化 v2 JSON 包设计。
对象：`C:\Users\14545\AppData\Local\Programs\Transub Player`（只读；未修改、未写入）。

> 本文只记录**机制、结构、计数与映射关系**。不包含密钥、私有站点名、演员真名、成人内容细节或可复用的私有词表；不包含 Transub 的二进制、LUT、shader、密封包载荷或提示词全文。文中引用的短标识符/正则仅用于说明行为边界。

## 0. 结论摘要

1. Transub Player 的“优化”不是单一功能，而是四条相互独立的链路：
   - **字幕文本清洗**（`textSanitizeEnabled` / Sanitize）：日语错词修正、名称/术语替换、译后杂质清理（提示词回显、拒绝作答、漏译/错译、残留假名、重复发声、编号泄漏等）。
   - **翻译侧**：本地 Llama 运行时 + TranslateGemma 4B（可选 Murasaki 4B），通用/ACGN 专用提示词，目标语言脚本约束，领域词表与训练 remap，以及严格的译后校验/跳过逻辑。
   - **ASR 时间轴润色**（`asrTimingPolish`）：基于 WAV/窗口/词级时间戳的 cue 时间修正，与文本优化独立。
   - **画质/观感**：CAS 锐化 + 去色带 shader、RTX VSR、3D LUT、色彩滑块、场景色调跟随。这些与字幕 profile 无关。
2. **领域包确实存在且被运行时加载**：`Assets/domain-pack.seal`。本地运行日志显示域词库加载，并给出计数：**日语域纠错 324 · 训练 remap 118 · 域术语 8516 · 用户术语表 无**。`domain-pack.seal` 是 `TSDP` 密封高熵载荷（熵 7.9930 bits/byte），无法作为明文 JSON 读取；本次**没有尝试解密/绕过**。
3. 可读资产给出了词表与规则的真实形态：
   - `Assets/ja-asr-general-fixes.json`：245 条 `{from, to}` 日语 ASR 修正。
   - `Assets/ja-name-zh-fixes.json`：37 条 `{ja:[...], zh:"...", aliases:[...]}` 名称映射。
   - `TransubPlayer.dll` 内含 `GlossaryEntry`（`Canonical/Aliases/CaseSensitive/Enabled`）、`TrainedRule`（`JaIncludes/ZhFrom/ZhTo/Mode`）、`stripPatterns`-类清洗正则与提示词片段。
4. 映射到 Lumareel v2 JSON：**文本清理/提示词/术语表可以部分映射**；密封领域包内容、词表表格导入、译后 LLM 元话语/拒绝检测、目标语言脚本不符跳过、时间轴润色、画质增强**无法映射**。缺口见第 4、5 节。
5. 已按这些机制生成 19 个**通用模板**（不含 Transub 私有数据），见 `packs/av/` 与 `packs/README.md`；校验 917 项通过、0 失败。

## 1. 范围、合规与方法

### 1.1 REA 路线

- 已加载 `reverse-engineer-anything` 技能。
- 本次会话的 REA MCP 工具未注册；因此按技能的回退路径做**只读静态分析**（不修改 REA 配置、不安装引擎、不启动目标应用 UI）。
- 未绕过加密/签名/DRM/访问控制；未解密 `domain-pack.seal`；未读取/输出用户密钥；未访问网络；未运行 Transub。
- 工具：PowerShell/PE 头检查、`strings`、自写 Python UTF-16LE/UTF-8 字符串提取器、NativeAOT 字符串字面量长度前缀解析、`settings.json` 键名检查、本地运行日志脱敏读取、`ja-*.json` 只读解析；对 `TransubPlayer.Core.dll` 尝试过 .NET 反射（`Assembly.LoadFrom` + `GetTypes()`），因依赖加载失败未取得完整类型图，随后改用字符串/字面量提取。
- 环境：Windows x64；Dart 3.14.4 / Flutter SDK；本机 .NET runtime 8.0.7（无 SDK、无 `ilspycmd`/`ildasm`）。
- 证据边界：主 DLL 为 x64 原生 PE（无 CLI 头），无法得到 C# 源码级方法体；本文对流程顺序、分支条件的描述均标注为“观察/推断”。`offset` 为本次 build 的文件偏移，换版本会变。

### 1.2 产物与哈希（只读证据）

| 产物 | 大小 | SHA-256 |
|---|---|---|
| `TransubPlayer.dll` | 2,999,808 | `3d50ccd225109e96d3bfced50213a1e5889d5688baa66841be41da6c5b052048` |
| `TransubPlayer.Core.dll` | 122,368 | `8aea7d7deca7f31b24441cd915eaf16ab79a3ac0641ff68015c3a05998b197ac` |
| `Assets/domain-pack.seal` | 801,911 | `f72187b0a881202c88cd303ff0c2798fdcbcac9eff138a7196a7303280cba81a` |
| `Assets/ja-asr-general-fixes.json` | 21,837 | `3a1e3700248a25248f4ff5993cd786912313869c20dc6954130307aaa9f4db71` |
| `Assets/ja-name-zh-fixes.json` | 3,768 | `0a24185b8ef88630ecea5f3705f08a49e5e7b26d0fb1ea95d34d283e0d6d85dd` |

未将上述二进制、LUT、shader、密封载荷或私有数据复制到仓库；`data/luts`（6 个 `.cube`）与 `data/shaders/enhance-cas-*.glsl`（6 个）仅查看文件名/数量，未复制、未用于本任务。

### 1.3 `domain-pack.seal` 的可读性边界

- 文件头：ASCII `TSDP`；随后 2 个小端 u32 为 `version=1`、`payloadLength=801899`（与文件总长 801911 = 12 字节头 + 801899 载荷一致）。
- 载荷 Shannon 熵 **7.9930 bits/byte**，未发现可读 JSON 键/字符串标记；判定为加密/压缩或密封载荷。**未尝试解密**，也未寻找运行时密钥。
- 因此领域包内容只能从其他可读位置恢复：二进制中的文件名/字段名、UI 文案、加载日志计数。无法验证词条具体内容、排序与命中规则细节。

### 1.4 关键证据偏移（`TransubPlayer.dll` 除非另注）

| 偏移 | 观察 |
|---|---|
| `0x12a9cb` | `av-domain-glossary.json`、`av-actor-glossary.json`、`entries`、`jaAsrAdult`、`avDomain`、`avActor`、`mtRemaps`（字面量表） |
| `0x12ab48` | `domain-pack+general`、`mt-trained-remaps.json`，以及 `zhRemaps`、`enabled`、`zhFromB64`、`zhFrom`、`zhToB64`、`zhTo`、`mode`、`replace`、`jaIncludesB64`、`jaIncludes` 等字段名；随后为 Base64 形态数据（未解码、未复现） |
| `0x12cf2c` 附近 | 日文片尾套话、重复 token/短语/短单元的正则片段；其后为大段编码数据 |
| `0x1347be`–`0x135470` | 文本清洗正则块：编号泄漏、提示词回显/元话语、拒绝/漏译检测、残留假名与敬称、重复折叠、标点等 |
| `0x1375c1` | `transub-glossary.json`、`canonical`、`caseSensitive` |
| `0x13765b` | `GlossaryEntry`，相邻字段 `Canonical`、`Aliases`、`CaseSensitive`、`Enabled` |
| `0x1379xx`–`0x137dxx` | 目标语言脚本约束，如 Korean/Hangul、Brazilian Portuguese、Russian/Cyrillic、Simplified/Traditional Chinese |
| `0x137f7f` | `You are a professional … to … translator for subtitles.` 提示词骨架 |
| `0x138168` 附近 | ACGN/Murasaki 专用提示词（中日双语、日译中、轻小说/动画/游戏台词、按 `序号｜译文`、不合并/不编造人名） |
| `TransubPlayer.Core.dll` `0x1a84c` 附近 | `Translate … to …`、`Keep the same numbered lines (N|text)` 提示词片段 |
| 符号字符串 | `TextSanitizeEnabled`、`SanitizeMt`、`StripPromptLeak`、`PromptLeakMark`、`LooksLikeWrongTargetScript`、`ContainsScript`、`LooksLikeGlossaryDump`、`TryPolishFile`、`CueTimingPolishBridge`、`WavWindowTimingPolish` 等 |

### 1.5 运行日志与设置（只读、脱敏）

- `data\settings.json` 键值观察（不涉及密钥）：`textSanitizeEnabled=true`、`asrTimingPolish=auto`、`translateEnabled=true`、`translateTarget=zh`、`translateModelId=translategemma-4b-q4`、`language=auto`、`sourceLanguage=auto`、`glossaryPath` 为空、`tenVadEnabled` 等开关存在；`sceneToneEnabled=true`、`videoEnhance=enhance`、`rtxVsrEnabled=false`。未输出 `translateUrl`、`lanShare*`、`hfEndpoint` 等可能敏感的值。
- `data\logs\player.log` 的脱敏状态行多次出现：

  ```text
  字幕清洗：开 · 日语域纠错 324 · 训练 remap 118 · 域术语 8516 · 术语 无
  域词库 · <install>\Assets\domain-pack.seal
  ```

  说明：清洗默认开启；日语域纠错 324 条；训练 remap 118 条；域术语 8516 条；用户术语表未加载（“术语 无”）。未读取/输出用户媒体名、预览字幕或私密路径内容。
- 未在安装目录或用户配置中发现已加载的用户 glossary 文件（`glossaryPath` 为空，日志为“术语 无”）；因此没有读取任何私人词表。
- 安装目录下的 `data\preview` 属于用户运行缓存，未检查其内容；日志只取上述状态行与关键计数。

## 2. Transub “优化”机制拆解

### 2.1 字幕清洗（`textSanitizeEnabled` / Sanitize）

UI/资源字符串（英文与简体中文）表明这是“播放器侧轻量清洗”，且默认/推荐开启：

- `Light JA fix-ups and post-MT cleanup (recommended)`
- `Player-side light cleanup; production pipeline stays in Transub.`
- 中文：“改善日语错词与译后杂质”“轻量清洗；成片级请用 Transub。”
- 状态行模板：`Subtitle cleanup: on · {0} · {1}`；中文：“字幕清洗：开 · {0} · {1}”。
- 域词库未加载时还有“JA domain fixes {0} (domain pack not loaded — install Transub)”提示。

从可读资产、日志和正则块可确认的组成：

1. **ASR 字面纠错（日语）**
   - `ja-asr-general-fixes.json`：245 条 `{from, to}`，用于通用日语错听修正。
   - 域包内日语纠错：运行时计数 324 条（`jaAsrAdult` 对应域内日语纠错数组；名称暗示与成人向 AV 领域相关）。
   - 另有 UI 符号 `PreviewSanitizeNames`、`SanitizeNames`、`ApplyAvGlossary`，表明名称/术语校正与预览也属于清洗链路。
2. **名称/术语与敬称处理**
   - 用户术语表 `GlossaryEntry`：`Canonical`、`Aliases`、`CaseSensitive`、`Enabled`。可理解为“把别名/变体规范成 canonical”的全局术语表；具体应用阶段（原文/译文）未能完全恢复。
   - `ja-name-zh-fixes.json`：37 条 `ja`（源写法列表）→ `zh`（中文目标）+ `aliases`（常见错误中文写法），属于原文触发/别名修正的姓名表。
   - 二进制中可见日语敬称/边界正则：`(?:さん|くん|ちゃん|君|様|氏)`、`(?:さん|くん|ちゃん|君|様|氏)` 前后的空白/标点边界，以及“kana + 敬称（同学/小姐/先生…）”类模式。它们用于避免名称/敬称被错误合并或替换；具体匹配算法未完全恢复。
   - 域包还引用 `av-domain-glossary.json`、`av-actor-glossary.json`（8516 个域术语；演员表数量未在日志中单列），属于 AV 领域与演员/角色词表。
3. **译后杂质清洗（post-MT cleanup）**
   - `SanitizeMt`、`StripPromptLeak`、`PromptLeakMark` 符号与 `LooksLikeWrongTargetScript`/`ContainsScript`、UI 文本“翻译模型返回与目标语言不符的文本，已跳过”共同说明：译后会对模型输出做检测、剥离/跳过，而不仅是清洗 ASR。
   - 正则块 `0x1347be`–`0x135470` 中可辨认出几类规则（只做类别归纳）：
     - **提示词回显/元话语**：包含“将下面……翻译成中文”“根据以下术语表”“术语表（请统一使用）”“只输出译文”“不要编号”“不要解释”“翻译如下/译文如下”“翻译的行数是 N 行”“你是一个日译中字幕翻译……”“按汉化组习惯……”“严禁净化……”“忠实语气模式……”等特征片段，用于发现/剥离模型抄回提示词或解释。
     - **拒绝作答/漏译/错译/敷衍**：如“不得拒绝作答”“漏译/过短/错译/臆造/省略号”“语气词敷衍”“敷衍了事”等检测；其中包含面向成人向内容的忠实翻译约束/检测（具体词句不在此复述）。这些规则与重试/回退路径相关，但完整控制流未能还原。
     - **格式/残留**：插入到句中的 `1.` 编号（如 `1．` 紧邻 CJK/假名时删除）、译文行尾 `1.`、翻译中残留的假名/敬称模式、同一人称/敬称的重复，以及“标题/元信息”式回显。
     - **重复与噪音**：重复 token/短语/短单元的折叠正则，例如 `(\S{1,16})(?:[\s\u3000、，,]+?\1){3,}`、`(.{5,28}?)(?:[\s\u3000、，,]+?\1){2,}`、`([\u3040-\u30ff\u4e00-\u9fffA-Za-zぁ-んァ-ンー]{1,4})\1{4,}`、`(.)\1{5,}`，以及日文片尾套话（視聴ありがとうございました / チャンネル登録お願いします / 高評価よろしくお願いします 等）与标点/空白归一。
   - 这些正则表明 Transub 的“优化”很大程度上是**规则化后处理 + 质量门禁**，而非仅靠 prompt 的风格约束。部分正则的原文/译文适用阶段因字符串表被打包/合并无法逐一确认。
4. **可读但不可执行的内容**
   - 二进制字面量表中有 Base64 形态的 remap 数据（环境对部分片段做了自动脱敏）；本次没有解码、反混淆或复现这些数据。
   - 密封包内 324/8516/118 条数据的逐条内容不可读，无法确认是否全部为日语→中文、是否有显式/敏感词语，亦不能将其复制到本项目。

### 2.2 用户术语表与内置词表

- 设置项 `glossaryPath` 为空时，UI 提示为“空 = data/glossary.json 或本地 Transub”（即默认查找 `data/glossary.json` 或 `transub-glossary.json`）。本机 `glossaryPath` 为空且日志“术语 无”，没有加载用户词表。
- `SubtitleGlossaryStore`、`AvGlossaryLexicon`、`LooksLikeGlossaryDump`、`BundledJsonPaths` 等符号与 `transub-glossary.json` 说明存在“用户词表 + 内置词表”的加载逻辑；`LooksLikeGlossaryDump` 可能用于兼容外部导出的词表并自动识别结构，但其具体格式分支未能静态还原。
- 结构字段：`GlossaryEntry.Canonical/Aliases/CaseSensitive/Enabled` 与 JSON 字面量 `canonical`、`caseSensitive` 可直接读到。`enabled` 为逐条开关，`caseSensitive` 为逐条大小写控制。Lumareel 目前的 glossary 没有逐条 enabled/caseSensitive，也没有 canonical/alias 的独立对象。
- `TrainedRule`：`JaIncludes`、`ZhFrom`、`ZhTo`、`Mode`。与 `mt-trained-remaps.json` 中的 `zhRemaps`、`enabled`、`zhFromB64/zhFrom`、`zhToB64/zhTo`、`mode`（`replace`）、`jaIncludesB64/jaIncludes` 对应。运行时 118 条。形态是：当原文（或包含项）满足 `JaIncludes` 时，把译文/中文侧的 `ZhFrom` 替换为 `ZhTo`，`mode=replace`；`enabled` 控制条目开关。是否支持其它 mode 未能确认。
- 域包字段（由字面量推断）：`jaAsrAdult`、`avDomain`、`avActor`、`mtRemaps`；与文件名 `av-domain-glossary.json`、`av-actor-glossary.json`、`ja-asr-domain-fixes.json`、`mt-trained-remaps.json` 共同构成域资源。运行日志的 324/118/8516 与这些字段/文件对应；`avActor` 的独立计数未在日志出现。

### 2.3 翻译侧提示词

- 本地翻译模型：`translategemma-4b-it-Q4_K_M.gguf`（TranslateGemma 4B）与可选 Murasaki 4B IQ4_XS；安装包 `data/advanced-llm` 带 llama.cpp 运行时。设置中 `translateModelId=translategemma-4b-q4`。
- 通用提示词（按可读片段归纳，不逐字复制）：要求模型作为字幕译者，把编号行准确、自然地翻译；只输出译文/`index|translation` 格式，不解释、不合并行、不编造人名。`Core.dll` 的 MT 客户端另有 `Translate … to … . Keep the same numbered lines (N|text). Output only translations.` 片段，说明通用路由使用编号行协议。
- 目标语言守卫：观察到韩语（Hangul only）、巴西葡语（Latin/Brazilian）、俄语（Cyrillic）、简体中文（简体 only）、繁体中文（繁體 only）等专门约束；简/繁中文还各有“请使用简体中文，不要使用繁体。”“请使用繁体中文（繁體），不要使用简体。”等提示。部分目标语言（英/日/西等）是否有独立守卫未能确认。
- ACGN/Murasaki：中文提示词明确面向“中日双语 ACGN 翻译”、轻小说/动画/游戏台词、日译中；要求自然贴合二次元语境与人称、不输出 `thinking`/分析/解释、按 `序号｜译文` 严格输出、不合并不编造人名。它把源语言/目标语言写死了（日→中），属于模型专用提示词，不适合直接搬到多目标语言的 Lumareel 通用包。
- 成人向 AV 域：域包与清洗规则中有明显的“忠实、不净化、拒绝检测”强化（例如“严禁净化”“忠实语气模式”“按汉化组习惯”等作为检测/提示特征出现；具体完整提示词在密封资源或未完全恢复的字符串中）。因此其“优化”目标是**尽量保留原文信息、抵抗模型安全改写/拒绝、再剥除模型元话语**，而不是做保守的文学润色。该结论来自译后检测正则与状态/词表结构，未读取任何成人内容细节。

### 2.4 时间轴与音频

- `asrTimingPolish`（`auto/on/off`）、`CueTimingPolishBridge`、`WavWindowTimingPolish`、`TryPolishWindowCues`、`TimingPolishOptions`、`CueTimingPolish` 等表明存在基于 WAV 的 cue 时间轴润色。`engine.log` 有 `timing polish` 相关记录（约 9 条），与文本清洗分开。
- 设置存在 `tenVadEnabled`，安装含 `ten-vad`、`data/models/asr`、`data/advanced-llm` 等；VAD/识别与翻译是独立链路。文本 profile 无法替代音频侧 VAD/非语音过滤（这也是本任务第 7 项原则：不要把音频侧职责误塞给字幕文本规则）。

### 2.5 画质/场景色调（与字幕无关）

- `videoEnhance`：`off/light/enhance`，UI 描述为 CAS 锐化 + 去色带；放大时启用重采样/去带；动画/柔和片源自动调参。`data/shaders/enhance-cas-*.glsl` 提供 6 个 GLSL shader；另有 RTX VSR（`d3d11vpp` 等）、失败回退 `vf`（sharpen/deband）路径。
- LUT：内置/自定义 3D LUT（`.cube` 等）、强度 0–100（0 旁路、100 全量）、自动应用同名 sidecar、`lutAutoSidecar`。`data/luts` 有 6 个 `.cube`；`data/color-grades` 在本次检查时为空。
- 色彩滑块：brightness/contrast/saturation/gamma/hue/temperature/shadows/highlights/sharpness；场景色调（自然、鲜艳、电影、胶片、氛围、年代焕新、明亮、暖、冷、动画等偏好）可自动/跟随、强度分级、可回退。
- 这些是独立视频管线，**不属于字幕优化 profile 的映射范围**；本仓库没有复制其 LUT/shader/二进制，也没有为 Lumareel 新增画质功能。

## 3. Transub 与 Lumareel 的结构差异

| 维度 | Transub Player | Lumareel 当前实现（本次只读核对） |
|---|---|---|
| 配置形态 | 单个 `textSanitizeEnabled` + `glossaryPath` + 内置域包 + 模型/提示词硬编码 | `subtitleProfileIds` 有序多包；v2 JSON 阶段化字段 |
| 清理规则执行 | 内置域词库 + 内置 ASR 修正 + 译后正则/校验 | 内置清理（音效标签、`>>`、`♪`、噪音短语）→ profile strip/drop/noise/replacements → 内置纯发声过滤 → 固定提示词阶段 |
| 多包 | 未见用户可叠加多个配置的等价机制 | 自动匹配多包 + 手动启用多包；去重/合并/冲突诊断 |
| 术语表 | canonical/aliases/caseSensitive/enabled；另有 ASR from→to、名称表、trained remap（source-conditioned） | `glossary`（source 触发 → target；aliases 回替换）；`sourceReplacements` / `translationReplacements` 为全局正则 |
| 译后元话语/拒绝检测 | 有专门正则、`StripPromptLeak`、`PromptLeakMark`、目标脚本检测与跳过 | 固定 JSON 格式契约 + 条数/长度校验/回退；没有可配置的译后 LLM 元话语清理器 |
| 提示词 | 通用 + 目标语言守卫 + 模型专用 ACGN/域提示 | 固定系统提示词 + profile 的 `promptSuffix` / 识别校对 / 译后润色用户提示词；语言无关 |
| 画质/时间轴 | 内置增强、LUT、场景色调、时间轴润色 | 未在字幕 profile 中映射；本任务不涉及 |
| 数据可审计 | 域包密封；部分表内嵌 Base64/编码 | 纯 JSON，可读可 diff；无签名/加密/版本号 |

## 4. 映射到 Lumareel v2 JSON

Lumareel 的字段（本次核对）：

```text
version, id, name, description
match.filenameKeywords / match.priority
stages.recognize.{stripPatterns, dropPatterns, noisePhrases, sourceReplacements, userPrompt}
stages.translate.{promptSuffix, glossary}
stages.postTranslate.{translationReplacements, userPrompt}
```

| Transub 机制（证据） | Lumareel 字段 | 可映射程度 / 做法 | 缺口与注意事项 |
|---|---|---|---|
| `textSanitizeEnabled` 总开关（开/关） | 内置清理始终启用 + 启用本包；无单一“清洗开关” | 部分 | 不能关闭内置纯发声过滤；本包不能关闭内置清理；仅能选择是否叠加额外规则 |
| ASR `from→to`（通用 245 + 域 324） | `stages.recognize.sourceReplacements` | 部分：可人工把 `from` 作为 `pattern`、`to` 作为 `replacement`（注意正则元字符转义、`caseSensitive`） | 没有表格导入器；域表密封且未复制；只在新生成任务应用（旧字幕显示不重跑）；没有逐条 enabled；域表 324 条不可读 |
| 用户术语 `canonical/aliases/caseSensitive/enabled` | `stages.postTranslate.translationReplacements`（全局别名→规范名）或 `translate.glossary` | 部分 | `translationReplacements` 支持 `caseSensitive`，最接近“全局 canonical 化”；但没有 enabled 开关，需删除/停用条目；glossary 是原文触发，不适用于“任何行都修正” |
| `ja-name-zh-fixes` / 名称表 `{ja,zh,aliases}` | `stages.translate.glossary`（`source=ja`，`target=zh`，`aliases=aliases`） | 结构可映射（目标语言须一致） | 37 条未复制；Lumareel 无逐条大小写/开关；没有日语敬称边界抽取；target 只能是当前目标语言；无 dump 自动识别 |
| `av-domain-glossary.json`（8516）/ `av-actor-glossary.json`（数量未单列） | `glossary` / 替换规则 | 不可直接映射 | 密封且未解密/未复制；Lumareel 不内置 AV 词表；通用模板不能替代专业词表；请用户自行准备私人词表 |
| `mt-trained-remaps.json` / `TrainedRule`（`JaIncludes` 条件 + `ZhFrom→ZhTo` + `enabled` + `mode=replace`；118 条） | `glossary`（source=JaIncludes；target=ZhTo；aliases 含 ZhFrom）+ `translationReplacements` | 部分近似 | 需人工把 Base64/编码表转成明文；`JaIncludes` 若是正则/列表，Lumareel source 不支持正则；无 enabled/mode；无批量导入；编码数据未解码 |
| 译后提示词回显/拒绝/漏译/元话语检测（`StripPromptLeak`、`PromptLeakMark`、多组正则） | 无可配置字段；仅固定校验/回退 | 不可映射 | Lumareel 的固定系统提示词与 JSON 校验能防格式失控，但不能逐项识别“拒绝作答/漏译/元话语”；需要未来新增“译后输出净化/校验”能力，普通 profile 做不到 |
| 目标语言脚本检测/跳过（`LooksLikeWrongTargetScript`；“翻译模型返回与目标语言不符的文本，已跳过”） | 目标语言固定提示 + 译后模型保持目标语言；无显式脚本跳过 | 不可映射（行为不等价） | Lumareel 无逐行目标脚本检测/跳过配置；本包不能强制；依赖模型与系统提示 |
| 日文片尾套话、重复 token/短语、敬称重复、编号泄漏、残留假名、标点空白清洗 | `stripPatterns` / `dropPatterns` / `noisePhrases` / 提示词 | 部分 | strip 只能删文本、drop 只能整行；不能按捕获组折叠成一次（除非用 replacements + `$1`，当前已支持但本包未依赖）；本包保守地只做整行/明确标签清理；残留假名/编号清理未在包内做 |
| ASR 时间轴润色（`asrTimingPolish` 等） | 无 | 不可映射 | profile 不改时间轴；Lumareel 的时间轴由识别/字幕管线决定 |
| 视频增强/RTX VSR/LUT/色彩/场景色调 | 无 | 不可映射 | 属于视频管线，不是字幕 JSON；本任务不新增/未复制 LUT/shader |
| 目标语言专用提示（简/繁、韩、葡、俄等） | Lumareel 当前目标语言由翻译系统提示词处理 | 不需要映射 | 避免把源/目标语言写死在包内；本包全部语言无关；模型专用 ACGN 提示词也不套用 |
| Transub 的单机单配置 | Lumareel 多包叠加 + 三阶段提示词 | Lumareel 更灵活 | 多包带来的提示词膨胀/冲突不在 Transub 中出现；包间互补与诊断由 Lumareel 处理 |

### 4.1 关键不可映射缺口

1. **密封领域词库**（324/8516/118 条）的逐条内容、来源、顺序、命中与大小写规则。
2. **表格式 ASR 修正/名称/训练 remap 的自动导入**：Lumareel 只接受正则与 glossary 数组；没有 `json table → profile` 转换器、没有 Base64 解码/`enabled`/`mode`/正则 `JaIncludes`。
3. **译后 LLM 输出净化与质量门禁**：拒绝、漏译/过短/错译、元话语、提示词回显、残留假名、编号泄漏的检测/跳过。
4. **按目标脚本跳行**的机制。
5. **ASR 时间轴润色**与音频侧 VAD/非语音过滤。
6. **视频增强/LUT/场景色调**。
7. **模型专用提示词**（Murasaki/ACGN、不同目标语言 guard）的精确行为。

这些缺口未被“伪造”为本仓库能力；`packs/av` 只是可审计、可编辑的通用字幕优化模板，不宣称能达到 Transub + 域包的整体效果。

## 5. 生成的 19 个通用 AV 包与机制对应

| 包 | 对应 Transub 可读机制 | 在 Lumareel 的落点 | 说明 / 限制 |
|---|---|---|---|
| `av.cleanup-base` | 片尾套话/重复/CTA 清理 + 非语音标签；与域包 `Sanitize` 的“轻量清洗”定位近似 | 内置纯发声过滤 + 本包 `dropPatterns`/`noisePhrases` + 三阶段提示词 | 不复制域表；不删除单字短叹词；纯发声由内置过滤负责，避免两层阈值冲突 |
| `av.heavy` | 更激进的纯发声/重复清理（可选） | 基座规则 + 额外整行纯发声正则 + 提示词 | 可选；本包不删“嗯/唔”叠字，但内置过滤仍会按其规则处理；适合密集噪音素材 |
| `av.dialogue-consistent` | 术语/称呼一致性目标（Transub 主要靠词表 + 译后 remap） | 三阶段提示词 | 提示词按批次生效，不能保证跨整片；需要 glossary / names-actors 兜底 |
| `av.names-actors` | `GlossaryEntry` canonical/aliases + `ja-name-zh-fixes` 等名称表 | `translate.glossary`（3 条占位） | 目标语言专属；无真实姓名；需用户替换；不能替代 8516 域词表 |
| `av.bilingual` | 无完全对应（Transub 有双语输出但此包只调风格） | 提示词 | 不改变单语/双语导出；不绑定语言对 |
| `av.drama` / `av.romance` / `av.taboo` / `av.power-play` / `av.fantasy-roleplay` / `av.amateur-live` / `av.interview-bts` / `av.ensemble` / `av.anime-cg` | AV 域语境（域包存在）与题材常见语气；Transub 未暴露同等题材提示词 | 提示词（+ live/ensemble 少量整行标签清理） | 通用化、非露骨；题材建议不可当作 Transub 私有规则；ensemble 无说话人分离；amateur-live 额外清 LIVE/直播中/即将开始等叠层 |
| `av.same-sex` / `av.vintage` / `av.mature-family` / `av.fansub-style` / `av.multilang` | 无直接对应；补充 Lumareel 多目标语言与跨题材需要 | 提示词（fansub 仅文本，不含 ASS） | 可选；与主题包叠加；multilang 不限定语言对 |
| `packs/templates/term-overlay.example.json` | 用户术语表 canonical/aliases 思路 | 独立 glossary 覆盖包模板 | 仅占位；复制改名/改 id 后使用 |

**互补/冲突设计**：19 个包默认不包含 `sourceReplacements` / `translationReplacements`，除 `av.names-actors` 的 3 条占位术语外没有 glossary，因此包间不会产生术语/替换冲突；`cleanup-base` 与 `heavy` 共享的 CTA/水印/标签规则完全一致，叠加时被应用去重；`amateur-live` 的叠层标签与 `ensemble` 的嘈杂标签是互不重叠的独立规则。题材提示词之间可能语义张力（如 vintage vs amateur-live）；README 建议同一时间只启用 1 个主题 + 1–2 个相关补充。

## 6. 验证

校验脚本位于本次会话临时目录，不在仓库中；使用 Dart 3.14.4，并直接导入仓库当前 `package:lumareel/services/subtitle_filter.dart` 的真实合成/清理函数：

- 19 个 `packs/av/*.json`：JSON 解析、`version=2`、id 唯一/格式/非 `builtin.`、文件名=id、字段类型/空值、glossary 结构、noisePhrases 全小写、prompt 不含写死语言名、replacement 无 `$` 反向引用依赖、关键词跨包不重复——全部通过。
- 所有 `dropPatterns`/`stripPatterns` 在 Dart 中 `RegExp` 编译通过（46 条 drop、4 条 strip、128 条 noisePhrases、3 条 glossary 占位）。
- 行为样例：base/heavy/amateur-live/ensemble/names-actors 的保留与删除断言；单字“啊/嗯/うん/あん/うんうん”保留；“关注我/点赞/谢谢/请我吃饭”等不误删；“a a a a / pfft / hehe”等被基座保留，仅供 heavy 的激进规则处理；明显 CTA/署名/水印/标签被删。
- 组合：`base+heavy+drama+dialogue-consistent+names-actors+multilang` → `composite:...`，drop 26、strip 2、glossary 3、提示词带包名标签且去重、`diagnostics=0`。
- 合计 **917 项检查，0 失败**。模板 `packs/templates/term-overlay.example.json` 另做 JSON/schema/glossary 校验通过。
- 该验证是**静态规则与合成样例**验证；未运行真实视频、未调用 LLM 评测语气遵循度，也未做跨整片一致性/性能压测。

复验建议（如后续需要自动化）：把临时校验脚本迁入 `tool/`（本次范围未包含，故未提交），使用 `dart --packages=.dart_tool/package_config.json <script>` 或在 `flutter test` 中读取 `packs/av` 并调用 `cleanSubtitleText` / `composeSubtitleProfiles` 即可复现。不要修改现有测试数据来迎合包内容。

## 7. 风险、限制与后续建议

- **领域知识不可替代**：没有 8516 域词表/演员表，本包不能自动修正 AV 专有名词、演员名、作品名；`av.names-actors` 只有 3 条占位术语，需要用户替换为私人词表。
- **译后模型风险**：Lumareel 的提示词阶段是软约束，且多包合并会变长；本地 4B 模型更容易忽略/回显；云端会多计费。重要术语用 glossary/替换兜底，先小样验证。
- **提示词阶段不能删行**：不要通过 `userPrompt` 要求“删除纯噪音行/压缩行数”，会与固定系统提示词冲突；删除交给 `dropPatterns` 或内置过滤。本包已按此编写。
- **内置纯发声过滤会变化**：`av.cleanup-base` 依赖其处理叠字/长音/连续纯发声；若未来内置逻辑调整，基座不会自动补回纯发声正则；`av.heavy` 自带激进正则可作兜底。升级后建议复验样例。
- **音频侧与文本侧职责不同**：VAD、非语音过滤、时间轴润色不能由字幕 JSON 完成；文本规则也不应假装能“听完再判断”。
- **无说话人分离**：`av.ensemble` 只能依据文本线索，不能保证指代/说话人正确；不要用它生成说话人标签。
- **无 ASS 渲染**：`av.fansub-style` 只影响文本；字幕样式、特效、位置、字体需由播放器/字幕渲染链路解决。
- **关键词误匹配**：自动匹配是 basename 子串匹配，且关键词为模板；建议按自己的库裁剪/提高优先级，或只手动启用横切包。
- **隐私**：不要把真实站点名、演员真名、私人术语、用户词表、日志/截图提交到公开仓库；`packs/` 只保留通用模板与 `【占位】` 示例。共享配置前先替换/删除私人术语与元数据。
- **合规**：只处理有权处理的内容；遵守当地法律、平台条款与同意规则；模板不做内容合法性背书，也不规避任何限制。
- 本次 REA 未验证实际翻译质量、未对成人向内容作任何细节分析；所有成人向/AV 结论停留在“存在该领域包与相关清洗/提示词机制”层面。

## 8. 证据与产物边界清单

- 已读取：安装目录 `Assets/` 可见 JSON 与 `domain-pack.seal` 头部/熵；`data/settings.json` 键名与安全标量；`data/logs/player.log` / `engine.log` 的脱敏状态行与计数；`TransubPlayer.dll` / `TransubPlayer.Core.dll` 的只读字符串/字面量/PE 元数据。
- 未读取/未输出：用户密钥、站点/账号、成人内容细节、演员真名、用户媒体与缓存内容、任何解密后的域包内容；未复制二进制/LUT/shader/模型/词表。
- 工具输出中由运行环境自动脱敏的 URL/字符串片段在本文中未复现，也不应还原；请勿尝试从脱敏占位符恢复原值。
- 本报告中的“观察”指可直接在产物/日志/设置中看到的字符串、字段名、计数、哈希与文件结构；“推断”指根据符号与相邻字符串得到的流程/语义解释；未知项已在第 4 节列出。未做完整控制流/反编译，不能保证覆盖所有分支或所有版本。
