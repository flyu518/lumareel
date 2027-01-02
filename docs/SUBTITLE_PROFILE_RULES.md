# 字幕优化配置规则（给用户和 AI 的参考）

Lumareel 的字幕优化配置是纯 JSON 文本，不执行脚本、不访问网络。配置只影响字幕识别后的清理 / 校对、翻译提示词、译文校正与润色风格，可手工编辑，也可交给外部 AI 生成；生成后必须在 Lumareel 中导入验证，并在实际视频上试听 / 对照字幕后再采用。

## 1. 最小要求

- 顶层是一个 JSON 对象；推荐 `version: 2`（`version: 1` 扁平写法仍兼容）。
- `id` 必填：由字母、数字、`.`、`_`、`-` 组成；不能为空，不能使用 `builtin.` 前缀。
- 一个场景一个 JSON，文件内按 `stages` 分成三个阶段。  
  `recognize` → 识别结果清理 / 识别后校对；`translate` → 翻译附加要求和术语；`postTranslate` → 译文正则校正和译后润色。
- 新配置请用英文键名、标准 JSON 双引号；不要把注释、Markdown 代码围栏或说明文字放进 JSON 文件。
- 只有 JSON 字段有效才说明可以导入；规则是否能改善字幕仍需实际测试。

## 2. 字段速查

| 字段 | 类型 | 作用 |
| --- | --- | --- |
| `version` | 数字 | 推荐 `2`；`1` 为旧扁平格式 |
| `id` | 字符串，必填 | 配置唯一标识；不含 `builtin.` 前缀 |
| `name` / `description` | 字符串，可选 | 管理层显示名与说明 |
| `match.filenameKeywords` | 字符串数组 | 自动匹配：媒体文件名（basename）是否包含关键词，不区分大小写；留空则只能手动选择 |
| `match.priority` | 数字 | 自动匹配时越大越优先；只影响自动匹配排序，不是命中保证 |
| `stages.recognize.stripPatterns` | 正则字符串数组 | 删除匹配到的文本，保留其余部分 |
| `stages.recognize.dropPatterns` | 正则字符串数组 | 匹配即删除整行 |
| `stages.recognize.noisePhrases` | 字符串数组 | 整行匹配时删除（用于环境音 / 噪音短语） |
| `stages.recognize.sourceReplacements` | 对象数组 | 原文正则替换：`{pattern, replacement, caseSensitive?}` |
| `stages.recognize.userPrompt` | 字符串 | 识别后校对的可选用户提示词；留空不调用该阶段 |
| `stages.translate.promptSuffix` | 字符串 | 翻译附加要求，追加到固定翻译提示词 |
| `stages.translate.glossary` | 对象数组 | 原文触发术语表：`{source: [...], target, aliases?: [...]}` |
| `stages.postTranslate.translationReplacements` | 对象数组 | 译文正则替换：`{pattern, replacement, caseSensitive?}` |
| `stages.postTranslate.userPrompt` | 字符串 | 译后润色的可选用户提示词；留空不调用该阶段 |

### 规则字段细节

- **正则**：使用 Dart / JavaScript 风格的正则字符串；JSON 中反斜杠必须转义，例如删除行首 `◆ ` 要写成 `"^◆\\s*"`，原文里的 `\d+` 在 JSON 写成 `\\d+`。`replacement` 支持 `$1` 这类反向引用。建议先用小样本验证，避免 `.*` 等过宽规则误删整行或导致正则性能问题。
- **strip / drop**：`stripPatterns` 只删匹配片段；`dropPatterns` 删整行。`dropPatterns` 在基础清理之后运行。
- **原句替换**：`sourceReplacements` 用于识别阶段的明确错字 / 专名修正；避免做普通的自由翻译或大段改句。
- **翻译要求**：`promptSuffix` 用于语气、风格、术语偏好等附加要求，不改变应用固定的全行 / 顺序 / 输出格式约束。
- **术语表**：`glossary.source` 是该术语在原文中出现的写法列表；`target` 是标准译名；`aliases` 是译文里已经出现或容易误出的错误写法，用于译后校正和提示。术语只在原文命中时触发；ASCII 源词按整词匹配，其他字符按子串匹配，不做词形还原。
- **译后替换**：`translationReplacements` 针对翻译结果修正；`caseSensitive` 缺省为 `false`，要区分大小写时显式写 `true`。
- **提示词**：`userPrompt` 只描述场景、语气、术语、校对重点；本地 4B 模型能力有限，可能忽略提示或格式异常（应用会校验行数 / 顺序 / 时间轴并回退）；云端 / 更强模型更可能遵循。重要的硬性术语修正请同时写进 `glossary` / 替换规则。

## 3. 完整示例

### 3.1 纯清理（可安全作为起点）

```json
{
  "version": 2,
  "id": "private.cleanup-demo",
  "name": "示例：清理台标与环境音",
  "description": "只做确定性文本清理，不调用额外提示词阶段。",
  "match": {
    "filenameKeywords": ["demo"],
    "priority": 10
  },
  "stages": {
    "recognize": {
      "stripPatterns": ["^◆\\s*"],
      "dropPatterns": ["^广告"],
      "noisePhrases": ["广告时间", "感谢收看"],
      "sourceReplacements": [
        {"pattern": "旧人名", "replacement": "标准人名", "caseSensitive": false}
      ]
    },
    "translate": {},
    "postTranslate": {
      "translationReplacements": [
        {"pattern": "旧译名", "replacement": "标准译名"}
      ]
    }
  }
}
```

### 3.2 翻译风格与术语

```json
{
  "version": 2,
  "id": "private.drama-style",
  "name": "示例：悬疑剧风格与术语",
  "description": "翻译提示词 + 原文触发术语表；实际效果取决于当前翻译模型。",
  "stages": {
    "recognize": {},
    "translate": {
      "promptSuffix": "这是悬疑剧的紧张对白：译文要口语、简短、保留悬念；不要解释剧情、不要堆砌语气词。",
      "glossary": [
        {
          "source": ["示例术语", "示例术语别名"],
          "target": "标准译名",
          "aliases": ["常见误译"]
        }
      ]
    },
    "postTranslate": {}
  }
}
```

### 3.3 校对与译后润色

```json
{
  "version": 2,
  "id": "private.prompt-polish",
  "name": "示例：校对与润色",
  "stages": {
    "recognize": {
      "userPrompt": "修正同音错词并补全标点；人名按专有名词写法统一；不要改变原句语气，也不要翻译。"
    },
    "translate": {
      "promptSuffix": "使用自然、口语化的字幕语气。"
    },
    "postTranslate": {
      "userPrompt": "这是悬疑剧的紧张对白：只做必要修正，保持原译文的口语和悬念；不要解释剧情，也不要增删信息。"
    }
  }
}
```

完整可修改的 starter 模板也在应用内「字幕优化配置 → 说明与示例」，可复制或另存为 JSON。应用目录首次创建时还会生成 `example-profile.json.example` 与 `README.txt`。

## 4. 导入与验证

1. 在 Lumareel 的「字幕工坊 → 优化配置 → 管理优化配置」中，点「说明与示例 / AI 配置说明」查看字段、提示词与模板；也可以直接把本文件粘贴给外部 AI。
2. 让 AI 按 [AI 生成提示词（可复制）](#5-ai-生成提示词可复制) 产出一个 JSON 对象；保存为 `.json` 后点「导入配置…」。如果不想保存文件，也可在 AI 配置说明中把 JSON 粘贴回来（需要配置有效、id 不重复）。
3. 导入会校验 JSON、版本、字段类型、正则、id 与重复项；有错误会直接显示原因。导入后可在管理员中关闭、删除或重新打开 JSON 调整。
4. 先用 1–2 条短视频试听 / 对照字幕，再决定是否启用；本地 4B 模型对自由文本提示能力有限。云端提示词优化可能会额外计费。

## 5. AI 生成提示词（可复制）

把下面整段当作给外部 AI 的提示，并在后面附上「视频类型 / 目标语言 / 已确定的专名 / 想清理的内容 / 不想要的行为」：

```text
你是 Lumareel 字幕优化配置生成器。请只输出一个合法 JSON 对象，不要输出解释或 Markdown 代码围栏。

要求：
1. 使用 version: 2；顶层包含唯一的 id（仅字母、数字、点、下划线和连字符，不能以 builtin. 开头）、name，可选 description。
2. 可写 match.filenameKeywords（字符串数组）与 match.priority（数字）；它们只影响按文件名自动匹配，不要写成目录路径或宽泛通配。
3. stages 只能包含 recognize、translate、postTranslate。
4. recognize 可用 stripPatterns、dropPatterns、noisePhrases（字符串数组）、sourceReplacements、userPrompt；
   translate 可用 promptSuffix、glossary；
   postTranslate 可用 translationReplacements、userPrompt。
   不要使用未列出的字段、脚本、注释或 HTML。
5. 正则和替换对象格式：
   - 正则字符串在 JSON 中必须双反斜杠，例如 "^◆\\s*"。
   - sourceReplacements / translationReplacements 是 {"pattern": "...", "replacement": "..."} 数组；可加 "caseSensitive": true/false。
   - glossary 是 {"source": ["原文写法"], "target": "标准译名", "aliases": ["常见误译"]} 数组。
6. userPrompt / promptSuffix 只写字幕校对、翻译或润色要求，不要要求输出字幕时间轴、解释、编号或 markdown。
7. 不要发明未确认的人名或术语；不确定的词用明确占位内容或从 glossary 省略。
8. 规则无法执行代码、不能访问网络，也不能替代识别 / 翻译模型；只给出配置，不要声称已测试或保证效果。

以下是我的需求：
- 视频类型 / 内容：<填写>
- 翻译目标语言：<填写>
- 必须保留或固定的术语 / 人名：<填写，可留空>
- 要删除的标签 / 套话 / 噪音：<填写>
- 风格与禁止行为：<填写>
- 是否需要识别后校对 / 译后润色：<填写>
```

## 6. 不是 AI 扩展的部分（限制）

- 这是 **让外部 AI 生成配置文件**，不是播放器里内置聊天 AI；Lumareel 不会调用 AI 来生成或执行这份配置。真正执行翻译 / 提示词优化仍是你当前选择的本地 llama-server 或你配置的云端 API。
- 配置不执行代码、不加载外部模型、不允许自定义 HTTP 请求，不是插件系统。
- 多个包可叠加；自动匹配按 `match.filenameKeywords`（文件名 basename、大小写不敏感）匹配并优先高 `priority`；也可以手动选择配置。复杂冲突以管理弹窗提示为准。
- AI 生成的正则 / 提示词仍需在你的字幕样本上验证；没有签名或来源校验，只导入你自己信任的 JSON。
