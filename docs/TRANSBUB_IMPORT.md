# 从 Transub Player 可读表格导入 Lumareel 私人优化配置

日期：2026-12-29
脚本：[`tool/import_transub_tables.py`](../tool/import_transub_tables.py)
相关文档：[`docs/TRANSBUB_OPTIMIZATION.md`](TRANSBUB_OPTIMIZATION.md)、[`packs/README.md`](../packs/README.md)

本文说明如何把本机 Transub Player 安装目录中**可读**的通用表格转换成 Lumareel v2 私人字幕优化配置。转换结果只写到用户显式指定的输出目录（或开发时的 `build/smoke_tables/` 冒烟目录），不复制二进制、LUT、shader、密封包或任何词表到仓库。

## 1. 范围与结论

脚本只处理下列两类可读表，以及用户**显式**通过 `--user-glossary` 提供的术语表：

| 来源 | 实际结构（本机核对） | 生成配置 |
|---|---|---|
| `Assets/ja-asr-general-fixes.json` | 数组，245 条 `{from, to}`，均为字符串 | `private.transub.asr-fixes-ja.json`，映射到 `stages.recognize.sourceReplacements` |
| `Assets/ja-name-zh-fixes.json` | 数组，37 条 `{ja: [str], zh: str, aliases: [str]}`；共 74 个 `ja` 词项、27 个 `aliases`（14 条带 aliases） | `private.transub.names-ja-zh.json`，映射到 `stages.translate.glossary`（默认/仅 `zh-Hans`） |
| `--user-glossary <path>` | 本机未发现已加载的用户术语表；脚本兼容数组/单对象/`entries` 等包装，见第 5 节 | `private.transub.user-glossary.json`（仅在显式提供且有可用规则时），映射到 `stages.postTranslate.translationReplacements` |

本机实际核对结果：

- 两个可读表的路径、JSON 形状、条目计数与 `docs/TRANSBUB_OPTIMIZATION.md` 一致；文件 SHA-256 也与报告记录一致。
- `data/settings.json` 的 `glossaryPath` 为空；未发现 `data/glossary.json` 或 `Assets/transub-glossary.json`。脚本**不读取** `settings.json`，也不会从 `glossaryPath` 自动加载任何文件。
- `Assets/domain-pack.seal` 未读取、未解密、未绕过。报告中的密封领域计数 **324 条日语域纠错、118 条训练 remap、8516 条域术语**不在本脚本转换范围；无法核实其逐条内容，也不将其声称为已转换。
- 可读 ASR 表中没有空条目、重复 `from`、正则元字符、首尾空白或 `$`；名称表中没有重复 `ja`/alias 冲突。原 ASR 表存在包含关系的词条按“长词在前”排列（70 对），脚本保留原顺序，避免短词先替换破坏长词。
- 2026-12-29 收尾时已在用户明确提供的本机配置目录 `%APPDATA%\com.lumareel\lumareel\subtitle_profiles\` 实际生成 `private.transub.asr-fixes-ja.json`（35,297 字节）与 `private.transub.names-ja-zh.json`（7,471 字节）；这两个文件属私人数据、不在仓库中。Lumareel 启动后仍需在字幕工坊「优化配置」里手动勾选启用（或让文件名关键词自动匹配），本脚本不会自动修改 Lumareel 设置。
- 除 `--dart-check` 的通用临时校验脚本外，转换过程只写 `--out-dir`；脚本拒绝把输出目录指向 Transub 安装目录或其子目录。

不能由此脚本转换的内容：

- 密封领域包里的日语纠错、训练 remap、领域术语与名称表；
- Transub 的译后 LLM 元话语/拒绝检测、漏译检测、目标语言脚本跳过等质量门禁；
- ASR 时间轴润色、VAD、视频增强、LUT、shader、字体或字幕渲染；
- 任何二进制中编码/Base64 形态的数据（本脚本不读取、不解码）。

因此，导入后的配置是**可审计的文本规则迁移**，不等同于 Transub Player + 密封领域包的完整行为。

## 2. 快速开始（PowerShell）

环境要求：Python 3.10+（本次在 Python 3.12.14 验证）；可选 Dart 3.14.4（用于 `--dart-check`）。脚本只依赖 Python 标准库。

```powershell
$root     = "$env:LOCALAPPDATA\Programs\Transub Player"
$profiles = "$env:APPDATA\com.lumareel\lumareel\subtitle_profiles"

# 1) 先做只读预览。使用独立预览目录可避免真实目录已有同名文件时的覆盖冲突。
python .\tool\import_transub_tables.py `
  --transub-root "$root" `
  --out-dir "$env:TEMP\lumareel-transub-preview" `
  --dry-run

# 2) 默认目标语言 zh-Hans：写入 ASR 包 + 名称包
python .\tool\import_transub_tables.py `
  --transub-root "$root" `
  --out-dir "$profiles"
```

说明：

- `--transub-root` 可省略，默认是 `%LOCALAPPDATA%\Programs\Transub Player`；若 `LOCALAPPDATA` 未设置则必须显式传入。
- `--out-dir` **必填**。脚本不会自动选择真实用户目录；上面的 `$profiles` 只是示例路径，只有你传入时才会写入。若你使用 `LUMAREEL_SUBTITLE_PROFILES_DIR` 覆盖配置目录，请把该目录显式传给 `--out-dir`。
- 首次运行前建议 `--dry-run`。dry-run 不创建目录、不写 JSON、不写备份，但会按真实运行同样的规则检查覆盖冲突；若预览目录已有目标文件且未传 `--force`，dry-run 会以退出码 1 报告“需要 `--force`”。
- 若目标已存在，默认失败且不写任何文件；确认覆盖时加 `--force`，并建议加 `--backup`：

```powershell
python .\tool\import_transub_tables.py `
  --transub-root "$root" `
  --out-dir "$profiles" `
  --force --backup
```

- 导入用户术语表（必须显式传入，脚本不会猜路径）：

```powershell
python .\tool\import_transub_tables.py `
  --out-dir "$profiles" `
  --user-glossary "D:\private\user-glossary.json" `
  --force --backup
```

- 可选 Dart 规则级校验（Dart 不在 `PATH` 时可用 `DART` 指定可执行文件）：

```powershell
$env:DART = "C:\path\to\flutter\bin\cache\dart-sdk\bin\dart.exe"
python .\tool\import_transub_tables.py `
  --out-dir "$env:TEMP\lumareel-transub-preview" `
  --dry-run --dart-check
```

## 3. 命令行参数

| 参数 | 默认 | 说明 |
|---|---|---|
| `--transub-root DIR` | `%LOCALAPPDATA%\Programs\Transub Player` | Transub 安装根；只读。仅在根下按已知文件名查找 `Assets/…`、`data/…`，不扫描任意 JSON。 |
| `--out-dir DIR` | **无，必填** | 输出目录；不存在时在真正写入阶段创建，dry-run 不创建。拒绝位于 Transub 根内或其子目录的路径。 |
| `--target-lang LANG` | `zh-Hans` | `zh-Hans` / `zh-Hant` / `en` / `ja`；大小写及 `_` 形式会归一化。适用性见第 4 节。 |
| `--id-prefix PREFIX` | `private.transub` | 合法字符 `[A-Za-z0-9._-]`，不能以 `builtin.` 开头。生成 id：`PREFIX.asr-fixes-ja`、`PREFIX.names-ja-zh`、`PREFIX.user-glossary`。文件名始终为 `<id>.json`。 |
| `--backup` | 关 | 覆盖已有同名目标文件前，把原文件复制为 `<文件名>.bak-<YYYYMMDD-HHMMSS>`（同秒重名追加 `-1`、`-2`…）。单独使用不会覆盖；需与 `--force` 搭配。 |
| `--force` | 关 | 允许覆盖同名目标文件。不处理“其它文件名中已存在同 id”的冲突（见第 7 节）。 |
| `--dry-run` | 关 | 只读取/转换/校验并模拟冲突检查，不写入输出或备份。 |
| `--user-glossary PATH` | 未提供 | 显式提供用户术语表；只有传入时读取。不会从 `settings.json` 的 `glossaryPath` 自动加载。 |
| `--asr-fixes-file PATH` | 自动定位 | 覆盖通用 ASR 表路径；相对路径按当前工作目录解析。 |
| `--names-file PATH` | 自动定位 | 覆盖名称表路径；相对路径按当前工作目录解析。 |
| `--asr-case-sensitive` | 关（`false`） | 让 ASR 替换规则区分大小写；日文通常不需要。 |
| `--dart-check` | 关 | 尽力调用本地 Dart SDK 对每条替换规则做 `RegExp` 编译、字面匹配和零捕获组检查。Dart 不可用时在摘要中说明并跳过；Dart 报告失败时不写任何输出。 |

退出码：`0` 成功（包括因目标语言跳过名称表、用户术语表全部禁用而未生成该包）；`1` 校验失败、冲突/拒绝覆盖、找不到必需文件等；`2` 命令行用法错误。

摘要默认只输出来源路径、计数、跳过原因、输出/备份路径与校验结果，**不输出任何词条内容**；脚本没有打印词条内容的开关。

## 4. 输出包与字段映射

| 输出 | id / 文件名 | Lumareel 位置 | 映射 |
|---|---|---|---|
| 通用日语 ASR 修正 | `private.transub.asr-fixes-ja` / `private.transub.asr-fixes-ja.json` | `stages.recognize.sourceReplacements` | `pattern = escape(from)`；`replacement = to`（原样）；`caseSensitive` 默认 `false`，`--asr-case-sensitive` 时为 `true`；保留原表顺序。 |
| 名称/术语表 | `private.transub.names-ja-zh` / `private.transub.names-ja-zh.json` | `stages.translate.glossary` | `source = ja`（字符串自动包成数组，数组保持顺序并去重/去空）；`target = zh`；`aliases = aliases`（去重/去空，可为空数组）。 |
| 用户术语表 | `private.transub.user-glossary` / `private.transub.user-glossary.json` | `stages.postTranslate.translationReplacements` | 每个别名生成一条规则：`pattern = escape(alias)`，`replacement = canonical`，`caseSensitive` 按条目映射；详见第 5 节。 |

公共字段：

- `version: 2`；`id` 满足 `[A-Za-z0-9._-]+` 且不以 `builtin.` 开头；文件名严格等于 `<id>.json`。
- `match.filenameKeywords` 为空数组，`match.priority` 为 `60`。因此这些包**不会**参与按文件名的自动匹配，默认只在你于「管理优化配置」中手动启用时生效；需要自动匹配时可自行编辑关键词。
- 输出使用 UTF-8、两空格缩进、`ensure_ascii=False`、LF 换行，末尾保留换行符；中文与日文词条不会变成 `\uXXXX` 转义（仅 JSON 必须转义的字符如引号、反斜杠、换行会按 JSON 规则转义）。
- `description` 固定注明来源、映射方式与适用限制，不写入本机绝对路径或用户目录。

### 4.1 目标语言适用性

| `--target-lang` | ASR 包 | 名称包 | 用户术语表（若显式提供） |
|---|---|---|---|
| `zh-Hans`（默认） | 生成 | 生成 | 生成（若有可用规则），并提示核对语言 |
| `zh-Hant` | 生成 | 跳过，不读取 | 仍生成（若有可用规则），并警告核对语言 |
| `en` | 生成 | 跳过，不读取 | 仍生成（若有可用规则），并警告核对语言 |
| `ja` | 生成 | 跳过，不读取 | 仍生成（若有可用规则），并警告核对语言 |

原因与取舍：

- ASR 表修正是**源侧**的日语识别文本，不依赖翻译目标语言，所有目标语言都生成；若原文字幕不是日语，它通常不会命中，但启用前仍应自行判断。
- 名称表是 `ja -> zh`，源表只有 `zh` 字段，没有简/繁标记，脚本按简体中文处理。不做简繁转换，因此 `zh-Hant` 也不生成；`en`/`ja` 同样跳过。跳过时摘要会说明原因并标记“未读取”。
- 用户术语表没有目标语言元数据，无法判断适用性。脚本在显式提供时仍按原样生成，以保证可导入非中文用户表；但会对非 `zh-Hans` 目标给出警告。若 `canonical`/`aliases` 与当前译文语言不一致，**不要启用该包**。
- `--target-lang` 只是导入时的生成策略。Lumareel 的 `glossary`/`translationReplacements` 本身没有语言字段；导入后若切换翻译目标语言，需要自行在「管理优化配置」中停用不适用的包。

## 5. 用户术语表（显式提供）

仅在命令行传入 `--user-glossary <path>` 时读取该文件。脚本不会读取 `settings.json`、不会按 `glossaryPath` 查找、不会扫描用户目录。本机没有已加载的用户术语表，因此实际 Transub 导出文件的格式未能验证；脚本对以下形状做了兼容：

1. 顶层条目数组：`[{...}, ...]`；
2. 单个条目对象：`{"canonical": "...", "aliases": [...], ...}`；
3. 包装对象：`{"entries": [...]}`，也识别 `"glossary"` / `"terms"` 数组包装（这些数组键必须唯一；包装中的其它元数据忽略）。

字段映射与跳过规则：

| 字段 | 处理 |
|---|---|
| `canonical` | 必填字符串；去首尾空白后须非空。缺失/非字符串 → 条目跳过（`invalid_canonical`/`empty_canonical`）。包含 `$0`/`${0}`/全零数字反向引用 → 条目跳过（`unsupported_replacement`）。 |
| `aliases` | 可为字符串（包成单元素）或字符串数组；逐项去首尾空白、去空、去重。缺失/`null` 或清洗后为空 → 条目跳过（`empty_aliases`）；数组含非字符串 → 条目跳过（`invalid_aliases`）。等于 `canonical` 的别名不生成规则（`alias_noop`）。 |
| `caseSensitive` | 可选布尔。显式 `true`/`false` 原样映射；**缺省为 `true`**，沿用 Lumareel 解析器对缺失 `caseSensitive` 的默认值，避免对拉丁别名做意外的宽匹配；非布尔 → 条目跳过。 |
| `enabled` | 可选布尔。缺省为 `true`；显式 `false` → 条目跳过（`enabled_false`），不生成任何规则；非布尔 → 条目跳过（`invalid_enabled`）。 |

### 5.1 为什么选择 `postTranslate.translationReplacements`

Transub 用户术语表的 `canonical`/`aliases` 语义是“把变体/误写规范成标准写法”。Lumareel 的 `translate.glossary` 是**原文触发**的：只有原文命中 `source` 时才会改译文，不适合作“任意位置都修正”的全局规范化；而 `translationReplacements` 支持 `caseSensitive`，最接近这一语义。因此本脚本把它映射为**独立**的 `postTranslate.translationReplacements` 包，不与名称表合并，避免场景包语义混乱。

取舍与限制：

- 这是**译后**的全局字面替换，不检查原文是否出现；可能替换到不该替换的普通词。短别名或大小写不敏感别名更容易误伤。
- Lumareel 没有逐条 `enabled` 开关；导入时已丢弃 `enabled=false` 条目。要临时停用某条，需要删除/编辑规则并重载配置。
- Lumareel 没有“目标语言”元数据字段，用户术语表也没有；因此脚本只能提示核对，不能自动判断适用性。
- 规则按别名长度**从长到短**输出（同长度保持输入顺序），以降低短别名抢先匹配长别名的风险；这与名称表 `glossary` 运行时优先较长候选的做法一致。
- 为避免全局替换把已经正确的 canonical 文本再次改写，脚本会丢弃会命中 canonical 文本的别名规则：
  - 若别名（按其 `caseSensitive` 规则）会命中任何其它规则的 `canonical`，该规则跳过（`canonical_overlap`）；
  - 若会命中自己的 `canonical`（例如 `a -> Alpha`），也跳过；唯一例外是大小写不敏感且别名与 canonical 仅大小写不同（例如 `upper -> UPPER`），因为替换回自身是无操作。
  - 冲突按规则逐条移除并重新检查，可能因此跳过部分本来想保留的规则；摘要会给出计数。这是保守策略，避免产生难以排查的串写。
- 同一别名（精确相同，或任一规则大小写不敏感且忽略大小写后相同）映射到不同 canonical 时，后出现的规则跳过（`alias_rule_conflict`）；映射到相同 canonical 的重复别名跳过（`alias_duplicate`）。
- 某条目全部规则被跳过 → 条目计入 `no_usable_rule`。若最终没有任何可用规则，**不生成** `user-glossary` 包，但其它包仍正常处理，退出码为 0；摘要会显示 `[user-glossary] 跳过（未生成）` 及计数。
- 该包是否启用由用户在 Lumareel 中决定；脚本不会自动启用任何包。

如果更希望“原文触发”的方式，可手工把用户词表改写为 `translate.glossary`；但需要自行处理原文触发条件、目标语言与 `aliases` 语义，本脚本不自动双向映射。

## 6. 转义、`$` 反向引用与 Dart 校验

### 6.1 `pattern` 的字面量转义

- 脚本不是把 `from` 直接写进 JSON，而是做 Dart/ECMAScript 字面量转义：
  - 正则元字符 `^ $ \ . * + ? ( ) [ ] { } |` 前加反斜杠；
  - 控制字符（`< 0x20`、`0x7F`）写成 `\xHH`；行分隔符 U+2028/U+2029 写成 `\uXXXX`；
  - **首尾空白**写成 `\uXXXX`（如半角空格 → `\u0020`，全角空格 → `\u3000`）。这是因为 Lumareel 解析器会对 `pattern` 执行 `.trim()`；若不这样处理，首尾空白会被裁掉。真实 ASR 表没有首尾空白，但合成测试覆盖了该情况。
  - 连字符、`#`、`&`、`~`、`/` 等在字符类外不具备特殊含义的字符保持可读原样。
- 与直接 `re.escape` 的差别：Python `re.escape` 可能转义非必要字符，且对某些控制字符会生成反斜杠加实际换行等对 Dart 不友好的形式。脚本使用专门的 Dart 字面量转义函数；Python 只用于预检，不把它当作 Dart 校验。
- 生成的正则**没有捕获组**，并通过 Python `re.compile(...).fullmatch(原词)` 与 `.groups == 0` 自检。`caseSensitive` 交给 Dart `RegExp` 的选项，不写进 pattern。
- 真实 ASR 表不含正则元字符；即使未来 Transub 表格含 `.`、`*`、`(`、`$` 等字符，也会被当作普通文字匹配，而不是正则语法。

### 6.2 `replacement` 与 `$`

生成规则保持 `replacement` 原样，不经过 Python 的替换转义，也不把 `to`/`canonical` 当作 Dart 反向引用模板来解析。Lumareel 的实际实现（`lib/services/subtitle_filter.dart` 的 `_replaceWithBackreferences`）行为如下：

1. `replacement` 不含 `$`：直接按普通字符串替换。
2. 含 `$`：只识别 `$<数字>` 与 `${<数字>}`；超出捕获组数量的数字引用保持字面量；`$0` / `${0}` / 全零数字会解析为**整段匹配** `group(0)`；`$$` 不会被还原为单个 `$`。

结合本脚本生成规则的**零捕获组**：

- `$1`、`${1}`、`$$`、单独的 `$`、`abc$xyz` 等都会按字面保留（数字索引超过 0 个捕获组，Dart 返回原 token）。
- `$0`、`${0}`、`$00`、`X$0Y` 等会命中整段匹配，导致字面 `$` 丢失。因此，凡 `to`（ASR）或 `canonical`（用户术语表）包含此类 token 的条目会被跳过，并计入 `unsupported_replacement`；脚本不尝试把 `$0` 改写成别的形式，因为 Lumareel 没有可用于表示字面 `$0` 的通用转义。
- 生成规则切勿手工加入捕获组：一旦存在捕获组，`$1` 等就会被解释为反向引用，而不再字面保留。

本次已用真实 `cleanSubtitleText` 验证：零捕获组时 `$1` 保持为字面 `$1`，`$0` 返回整段匹配（见第 8 节）。

### 6.3 校验顺序与 Dart 兼容性

写入前依次执行：

1. 读取并解析表；转换条目并统计跳过；
2. 校验结构：顶层/阶段字段集合、类型、空值；`version == 2`；`id` 正则且非 `builtin.`；文件名与 id 对应；
3. Python `re.compile` 预检、零捕获组检查、每个 pattern 的 `fullmatch(原词)` 自检；
4. JSON 序列化往返（`json.loads(json.dumps(...))`）一致性检查，确保是合法 JSON 且无 `NaN`/`Infinity`；
5. 可选 `--dart-check`：把生成规则（pattern、原词、caseSensitive）经 stdin 传给一段仅含通用代码的临时 Dart 脚本，用 Dart `RegExp` 编译并验证首次匹配覆盖整个原词、`groupCount == 0`；
6. 检查输出目录、已有目标文件、同 id 冲突与 `--force`/`--backup` 策略；
7. 真正写入（dry-run 在此返回）。

**限制说明：**

- Python `re` 与 Dart `RegExp` 并非同一引擎；`re.compile` 只是保守预检，不能单独证明 Dart 全量兼容。
- `--dart-check` 是规则级校验，不实例化完整 Lumareel 配置，也不等于 Lumareel 加载器全量校验；Dart 不可用时只打印警告并继续（退出码仍为 0）。Lumareel 在加载时还会再做一次完整解析和 Dart 正则编译，并以加载器的跳过/问题提示为准。
- 脚本生成的是受限字面量规则（无捕获组、无字符类、无前瞻、仅字面量与简单转义），因此保守性较高。

## 7. 覆盖、备份、dry-run 与写入策略

### 7.1 默认拒绝覆盖

真正写入前会：

- 扫描 `--out-dir` 下直接子级的 `*.json`（只读顶层 `id`，不输出内容），检查是否已有其它文件占用待生成的 id；
- 检查每个目标 `<id>.json` 是否存在。

以下情况默认失败，且**不写入任何文件**（即使其它包本来可以写入）：

- 目标文件已存在，且未加 `--force`；
- 目标路径是目录；
- 计划 id 已被**其它文件名**的 JSON 占用。

`--force` 的边界：

- 只覆盖**同名目标文件**（`<id>.json`）。
- 若同一 id 出现在另一个文件名中，即使 `--force` 也拒绝。脚本不会删除、改名或覆盖无关文件；请在确认后手动处理该冲突文件。
- 覆盖同名文件时若原文件是别的 id，脚本不会额外警告；`--backup` 可保留原内容，请自行确认。

### 7.2 `--force` 与 `--backup`

- 只传 `--backup`、不传 `--force`：目标已存在时仍然失败，且不会创建备份。
- `--force --backup`：先为每个已存在的同名目标创建备份，再替换。备份名为：
  - `private.transub.asr-fixes-ja.json.bak-20261229-120000`
  - 同一秒内重名时追加 `-1`、`-2`…
- 备份文件**不以 `.json` 结尾**，因此不会被 Lumareel 当作配置加载；但它仍包含明文词条，敏感性与原配置相同，验证完成后请自行妥善保存/清理。
- 没有备份的 `--force` 覆盖不可恢复；重要配置请同时使用 `--backup`。
- 新生成文件与备份都只在 `--out-dir` 中产生。

### 7.3 `--dry-run`

- 不创建 `--out-dir`，不写 JSON、不写备份。
- 执行与真实运行相同的转换、校验和冲突检查；若真实运行会因目标已存在而失败，dry-run 也会以退出码 1 报告，并提示需要 `--force`。要预览“覆盖并备份”的计划，使用 `--dry-run --force --backup`，仍不会写入任何内容。
- 如果使用 `--dart-check`，会在系统临时目录创建一个**只含通用校验代码**的 `.dart` 脚本，规则经 stdin 传入，不把词条写入临时文件；结束后清理临时目录。若不使用 `--dart-check`，dry-run 不会创建任何文件（包括临时文件）。

### 7.4 写入步骤

- 先为所有待写文件生成临时 `.tmp` 文件（放在 `--out-dir` 内，后缀不是 `.json`），`fsync` 后回读 JSON 并验证与内存中的配置一致；
- 若需要备份，先复制已有目标文件；
- 再用 `os.replace` 逐个替换目标文件。

限制：多文件写入不是全量事务。若第二个文件替换失败，第一个文件可能已经更新；由于备份是预先创建的，可用备份恢复。发生失败时脚本返回退出码 1，已生成的 `.tmp` 会被清理。

## 8. 跳过与计数

摘要中的条目计数满足 `读取 = 转换 + 跳过`（脚本内部断言检查）；用户术语表的规则级跳过单独列出，不混入条目数。

### 8.1 ASR 表

- 保留原表顺序；`from` 完全相同的条目**先出现的保留**，后续条目跳过（`duplicate_source`）。
- 跳过原因：非对象条目 `invalid_entry`；`from`/`to` 非字符串 `invalid_types`；空/全空白源词 `empty_source`；空/全空白目标 `empty_target`；`from == to` 的 `noop`；重复 `from`；替换文本含 `$0` 系列 `unsupported_replacement`。
- 原表顺序具有实际意义：本机表中有 70 对包含关系，全部为较长词条排在较短词条之前；保留顺序可避免短词先替换破坏长词。若未来表含捕获组语义或依赖特殊顺序，需人工复核。
- ASR 规则在 Lumareel 中只作用于**新生成/重试**任务的识别原文，不重写已有字幕显示，也不处理时间轴。

### 8.2 名称表

- `ja` 可以是字符串或字符串数组；数组内按顺序去重/去空，数组项不是字符串则整条跳过。
- `zh` 必须是非空字符串；`aliases` 可为字符串/字符串数组，缺失或 `null` 视为空数组；含非字符串则整条跳过。
- 跳过原因：`invalid_entry`、`invalid_source`、`empty_source`、`invalid_target`、`empty_target`、`invalid_aliases`；同一 `ja` 词项已映射到相同 target 的后续条目记为 `duplicate`，映射到不同 target 的记为 `source_conflict`；同一 alias 已映射到不同 target 的后续条目记为 `alias_conflict`。均保留先出现的条目。
- 本机名称表无重复源词、alias 冲突或空项，因此 37 条全部转换。
- Lumareel 的 `translate.glossary` 只在某句**原文**包含该条目的 `source` 词项时触发，然后在译文中把 `aliases`/原文词项替换为 `target`；它不会脱离原文触发而全局改写译文。ASCII 词项按整词边界匹配，其他文字按子串匹配。`target` 与 `aliases` 必须使用当前目标语言的写法；不要在非 `zh-Hans` 目标下启用本包。
- 运行时 `glossary` 对每个条目的候选（`aliases` + `source`）按长度从长到短替换，避免短别名破坏长别名；脚本保持表内顺序与列表顺序。

### 8.3 用户术语表

- 条目级跳过：`invalid_entry`、`invalid_enabled`、`enabled_false`、`invalid_canonical`、`empty_canonical`、`unsupported_replacement`、`invalid_case_sensitive`、`invalid_aliases`、`empty_aliases`、`no_usable_alias`、`no_usable_rule`。
- 规则级跳过：`alias_noop`、`alias_duplicate`、`alias_rule_conflict`、`canonical_overlap`。规则级跳过只表示该别名没生成规则；同一 entry 若还有其它可用别名，仍计为转换成功的条目。
- 若用户表全部 `enabled=false`，摘要显示 `读取 n，转换 0，跳过 n`、`enabled=false n`，不生成 `user-glossary` 包，其它包照常处理，退出码 0。

## 9. 导入 Lumareel 与 `packs/av` 的关系

### 9.1 导入步骤

1. 先退出或保留 Lumareel 运行均可；把生成的 JSON 写到 `%APPDATA%\com.lumareel\lumareel\subtitle_profiles\`（或用 `--out-dir` 指向你在用的配置目录）。
2. 在 Lumareel 打开「字幕工坊」→「优化配置」行 →「管理优化配置」。
   - 直接复制进目录后，点弹窗中的**刷新**；
   - 或在弹窗点**导入**，用文件选择器逐个导入生成的 JSON（导入后会自动启用并追加到已选包列表）。
3. 由于生成包的 `match.filenameKeywords` 为空，自动匹配不会命中它们。请在「管理优化配置」中手动启用需要的包（可同时启用多个包叠加）。
4. 目标语言为 `zh-Hans` 且确实需要名称纠错时再启用 `names-ja-zh`；使用其它目标语言时不要启用它。启用用户术语表前，确认其语言与当前译文一致。
5. 修改 JSON 后点**刷新**；Lumareel 会重新解析并在有问题时于「优化配置」行/管理弹窗提示。无效 JSON、重复 id、非法正则等会被加载器跳过。

建议首次只启用 ASR 包，或先启用 ASR + 少量风格包做短片段对比，再逐步启用名称表/用户术语表；多个涉及 `glossary` 的包同时启用时，Lumareel 会在组合时按启用顺序合并，后启用包的术语目标覆盖先启用包，并在冲突时给出诊断提示。替换规则按包启用顺序执行，冲突只提示不阻止。

### 9.2 与 `packs/av` 的关系

- `packs/av/` 中的 19 个包是仓库内的**通用模板**，不含真实私有词表，也不由本脚本修改；脚本输出的是用户本机的**私人包**，不应提交到仓库或 `packs/av/`。
- 两类包可以叠加：例如 `av.cleanup-base` 的通用清理/提示词 + 本脚本生成的 ASR 包 + 名称包；Lumareel 会按自动匹配与手动启用顺序组合。ASR 包的 `sourceReplacements` 和 `packs/av` 中多为空 replacements 的模板通常不直接冲突；若叠加其它带 replacement 的包，规则会按顺序执行，需检查诊断。
- `av.names-actors` 是带 `【占位】` 的术语模板；启用真实名称包时注意它与占位条目的 glossary 冲突，或先删除占位条目。
- `packs/av` 的通用领域氛围提示词、清理规则不能替代密封领域包中的 8516 域术语、324 域纠错或 118 条 trained remap；本脚本同样不能。不要把导入后的效果宣传为“完整复刻 Transub”。

## 10. 验证记录

环境：Windows x64；Python 3.12.14；Dart 3.14.4；Flutter 3.50.4；Transub Player 安装于 `%LOCALAPPDATA%\Programs\Transub Player`。以下均不输出词条内容。

### 10.1 真实可读表的只读 dry-run

命令（在仓库根目录）：

```powershell
$env:DART = "<你的 Flutter 安装目录>\bin\cache\dart-sdk\bin\dart.exe"
python .\tool\import_transub_tables.py `
  --dry-run --dart-check `
  --out-dir .\build\smoke_tables\out
```

结果（退出码 0，未写入任何输出/备份，`build\smoke_tables\out` 未被创建）：

| 项目 | 读取 | 转换 | 跳过 | 生成内容 |
|---|---:|---:|---:|---|
| `Assets/ja-asr-general-fixes.json` | 245 | 245 | 0 | 245 条 `sourceReplacements`，`caseSensitive=false`，保留原顺序 |
| `Assets/ja-name-zh-fixes.json` | 37 | 37 | 0 | 37 条 glossary（74 个 source 词项，27 个 aliases，14 条带 aliases） |
| 用户术语表 | — | — | — | 本机未发现/未加载；未提供 `--user-glossary`，未生成 |

- 摘要包含：“将写入 2 个配置（dry-run 未写入）”。
- Dart RegExp 校验：通过（245 条替换规则均编译成功、整词字面匹配、零捕获组）。
- `data/settings.json` 的 `glossaryPath` 为空；脚本未读取 `settings.json`、`domain-pack.seal`、日志、缓存、模型或预览数据。

### 10.2 真实转储的运行时验证（仅 build 冒烟目录）

为验证 Lumareel 实际加载结果，本次另外在 `build\smoke_tables\out\` 生成过 2 个真实转换 JSON（该目录在 `.gitignore` 的 `/build/` 下），随后用实际 `loadSubtitleProfileCatalog()`、`cleanSubtitleText()`、`applySubtitleTermRemaps()` 验证；验证后已删除真实转储，未提交。

| 检查 | 结果 |
|---|---|
| 加载器 | `issues = 0`；3 个配置 = 内置 `builtin.default` + 2 个生成包；无用户术语表包 |
| ASR 规则数量 / 字面匹配 | 245 / 245 条生成 pattern 均在加载后的 `RegExp` 中整词匹配原 `from`，`groupCount = 0`，`isCaseSensitive = false` |
| ASR 运行时行为 | 对每条规则单独调用真实 `cleanSubtitleText()`：245 条与预期一致，0 条不一致 |
| 名称表映射 | 37 条 `termRemaps`；`sourceTerms` 74 个、`aliases` 27 个，逐条与源表一致 |
| 名称表运行时行为 | 对 74 个 source 词项 + 27 个 alias 共 101 次调用真实 `applySubtitleTermRemaps()`：101 次均得到对应 `target` |
| `$` 语义 | 零捕获组 + `replacement=$1` → 字面 `$1`；`replacement=$0` → 原整段匹配（证实需跳过 `$0` 条目） |
| 输出文件 | UTF-8、无 BOM、LF 换行、JSON 可解析；仅含 `private.transub.*` 两个文件 |

本次真实数据检查还确认：ASR 表无空项、重复 `from`、正则元字符、`$` 或首尾空白，名称表无重复/跨条冲突；因此实际导入没有触发跳过。

### 10.3 合成样例自测（不提交）

临时自测位于 `build/smoke_tables/`（不提交，不修改 `test/`），使用完全合成的 JSON，不含真实词表。运行：

```powershell
$env:DART = "<你的 Flutter 安装目录>\bin\cache\dart-sdk\bin\dart.exe"
python -B .\build\smoke_tables\selftest_import_transub_tables.py -v
```

覆盖并全部通过（14 项测试，含 Dart 校验；无 Dart 时相关断言检查“跳过”提示）：

- 转义：`.` `*` `+` `?` `(` `)` `[` `]` `{` `}` `|` `^` `$` `\`；首尾空白、换行/制表符、`$1` 字面替换、`$0`/`${00}` 条目跳过；
- JSON/字段/ID/文件名校验与真实样例的计数/摘要不含词条内容；
- dry-run 不创建目录/不写文件；已有目标时模拟覆盖策略；
- 默认拒绝覆盖、`--backup` 单独不覆盖、`--force --backup` 先备份且备份名不以 `.json` 结尾、手动改动目标后再次覆盖生成新备份、旧备份保留；
- 同名目标被其它文件占用同 id 时，`--force` 也拒绝且不改其它文件；
- `--target-lang` 的 `zh-Hans`/`zh-Hant`/`en`/`ja` 策略、名称表跳过与“未读取”、`zh-hans` 归一化、非法值退出码 2；
- 用户术语表的 `canonical`/`aliases`/`caseSensitive`（缺省 `true`）/`enabled=false`、重复别名/映射冲突/链式 canonical 冲突、别名命中自身/其它 canonical 的保守跳过、大小写-only 自映射保留、字符串 aliases、单条目对象与 `{entries:[...]}` 包装；
- 不自动读取 `settings.json` 的 `glossaryPath`；全部 `enabled=false` 不生成空包；
- 参数/预检失败（缺少 `--out-dir`、非法 `--id-prefix`、输出目录位于 Transub 内、找不到表/用户表/格式不支持）不写任何文件；
- `--asr-case-sensitive` 与 `--asr-fixes-file`/`--names-file` 覆盖路径。

## 11. 安全与隐私提示

- **输出即私人数据**：生成的 JSON 与 `.bak-*` 备份包含明文真实名称/术语，可能具有敏感性。只写入自己的 `subtitle_profiles` 或临时/build 冒烟目录；不要放进公开仓库、云同步目录、截图或工单。开发时即使 `build/` 被 `.gitignore` 忽略，也不要把真实转换结果留在共享工作区；本次验证后已清理真实转储。
- **不提交词表**：`packs/av` 只保留通用模板与占位词；本脚本没有把任何真实表内容写入仓库。自测脚本只含合成样例，且不提交。
- **不读取私密路径**：脚本不会自动读取 `settings.json`、`glossaryPath`、日志、缓存、模型、预览或 `domain-pack.seal`；用户术语表仅在显式传 `--user-glossary` 时读取。请在命令行/终端历史中也避免暴露不希望被记录的私人路径。
- **不输出内容**：默认摘要只含计数和路径。可选 `--dart-check` 将规则经 stdin 传给本机 Dart 进程，临时脚本只含通用校验代码；若使用外部终端录屏/日志，仍请注意命令行参数（尤其是 `--user-glossary` 路径）本身可能被记录。
- **只读 Transub**：脚本拒绝把 `--out-dir` 放在 Transub 安装目录内；不复制/修改 Transub 的二进制、LUT、shader、密封包；不尝试解密或绕过 `domain-pack.seal`。
- **合法合规**：只处理你有权处理的内容；遵守当地法律、平台条款与同意规则。本工具只做格式转换，不对词表内容或翻译质量作背书。

## 12. 已知限制与后续建议

1. **密封内容缺失**：324 条日语域纠错、118 条训练 remap、8516 条域术语及密封名称/演员词表无法转换；本脚本不能替代领域词库。需要时请使用你有权使用的私人词表在 Lumareel 中自行维护。
2. **目标语言**：名称包仅 `zh-Hans`；不做简繁转换。用户术语表与 Lumareel 的替换规则无语言元数据，非中文目标下生成的用户包需自行确认能否启用。
3. **用户术语表实际形状未验证**：本机没有已加载的用户术语表；`entries`/`glossary`/`terms` 包装兼容属于保守支持，若你的导出格式不同，脚本会明确报错而不会猜测/误读。可先 `--dry-run`。
4. **全局替换的固有风险**：用户术语表的 `translationReplacements` 是字面量全局替换，不是语义匹配；脚本的冲突/重叠跳过只能降低风险，不能保证不误伤普通词。重要术语建议小样验证，或改用 `translate.glossary` 手工配置。
5. **运行时边界**：Lumareel 的替换发生在内置括号/符号清理之后；若未来 ASR 表的 `from`/`to` 含 `[]()`、`【】`、`♪`、`>>` 等会被内置清理的字符，规则可能不命中或表现不同。本次真实表不含这些字符。替换规则只作用于新生成/重试任务，不重新处理旧字幕显示；glossary 只在原文触发时生效。
6. **顺序与覆盖**：ASR 表保留原顺序，不自动按长度排序；若未来表改变包含关系顺序，需人工复核。用户术语表按长度降序输出并做 canonical 命中跳过。Lumareel 无逐条 enabled 开关；需停用条目时请编辑/删除 JSON 并刷新。
7. **验证层级**：脚本提供 JSON/字段/ID/Python 预检与可选的规则级 Dart 校验；完整加载与运行时行为仍以 Lumareel 自身校验为准。本次已用真实加载器验证当前数据，但未来版本/格式变化需重新跑测试。
8. **写入原子性**：多文件写入不是全事务；失败时可能已替换部分目标。覆盖前使用 `--backup`，并检查摘要。
9. **无翻译质量评测**：脚本不调用 LLM，不验证术语命中率、误伤率或最终翻译质量；也不转换提示词工程、译后质量门禁、音视频/时间轴功能。

后续若 Transub 更新了可读表路径或结构，可先用 `--asr-fixes-file` / `--names-file` 指定新路径并用 `--dry-run` 验证；若字段结构改变，脚本会以明确的格式错误停止，而不是静默生成错误规则。
