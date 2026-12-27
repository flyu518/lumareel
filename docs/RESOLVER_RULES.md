# 网页播放解析提供方与规则包

Lumareel 0.34.0 起，网页兜底解析由「提供方（Provider）+ 声明式 JSON 规则包」组成：

- **内置提供方**：`builtin.nine-play`（网页播放接口 / `ninePlayData`，默认优先级 90）与 `builtin.player-config`（`player_aaaa` / `player_data` 直链，默认优先级 80）。
- **规则包**：放在 `%APPDATA%\com.lumareel\lumareel\resolvers\*.json` 的 JSON 文件。规则包只声明匹配与提取方式，**不会执行任何脚本或本地代码**。
- 调度器 `WebPlaybackResolver` 负责抓取页面、Cookie 挑战、缓存、超时重试与按优先级调度；`YtDlpService.resolve()` / `directUrl()` 仍然先走 yt-dlp，失败后才交给网页提供方。

> 规则包可以决定向哪个接口发起请求；请只导入来自可信来源的规则。当前不支持登录流程、复杂 WAF、加密播放配置、自定义请求头或任意脚本；外部进程插件（JSON-RPC 子进程）尚未实现。

## 1. 管理与调试

设置 → **网页播放解析** →「管理解析提供方」：

- 查看内置提供方与自定义规则包，启用 / 停用、调整优先级（1–999，数字越大越先尝试）；
- 导入规则包、删除规则包（二次确认，内置提供方只能停用）、打开规则目录、重新加载；
- **测试 URL**：输入网页地址，直接显示命中的提供方、标题、流地址主机、是否 HLS 以及识别到的集数；
- 无效规则会列在「加载有问题的规则文件」中，显示文件名与原因，不影响其他提供方。

启用状态与优先级覆写保存在规则目录的 `.state.json`；规则文件本身不修改。`LUMAREEL_RESOLVERS_DIR` 可覆盖规则目录（用于便携 / 自动化测试）。

### 应用内示例与导出

- 在管理弹窗点「说明与示例」可打开应用内指南：包含四步操作流程、字段速查，以及 3 个可直接复制的完整 JSON 模板：
  - `example.html-regex`：`htmlRegex` 提取直链 + `htmlLinks` 选集；
  - `example.player-config`：`player_aaaa` 风格的 `jsonScript` + 选集（对应内置 `builtin.player-config`）；
  - `example.nine-play`：`ninePlayData` 风格的 `postJson`（对应内置 `builtin.nine-play`）。
- 每个模板都有「复制 JSON」和「保存为规则文件…」按钮；保存后可直接修改并导入。模板只匹配 `example.com` 等演示域名，不会自动适配真实站点。
- 自定义规则包列表每行有导出按钮，可另存为 `.json`；内置提供方由代码实现，不能导出为规则文件，请参考上面的对应模板。
- 安装目录中的 `RESOLVER_RULES.md`（仓库 `docs/RESOLVER_RULES.md`）包含完整字段说明、安全边界与排查。

## 2. 规则文件结构

```json
{
  "id": "example.player",
  "name": "示例网页播放器",
  "version": "1.0.0",
  "priority": 60,
  "enabled": true,
  "match": {
    "hosts": ["example.com", "*.example.com"],
    "pathRegex": "^/video/\\d+$",
    "htmlContains": ["player_ok"]
  },
  "extract": {
    "mode": "htmlRegex",
    "pattern": "streamUrl\\s*=\\s*\"(https?://[^\"]+)\"",
    "group": 1
  },
  "episodes": {
    "mode": "htmlLinks",
    "hrefRegex": "/video/\\d+/(\\d+)",
    "numberGroup": 1
  }
}
```

字段说明：

| 字段 | 说明 |
| --- | --- |
| `id` | 必填，2–64 位字母、数字、`.`、`_`、`-`；不能以 `builtin.` 开头 |
| `name` | 显示名称，缺省为 `id` |
| `version` | 显示用版本号，缺省 `"1"` |
| `priority` | 默认优先级，1–999，缺省 50；设置页可覆写 |
| `enabled` | 默认是否启用，缺省 `true`；设置页可覆写 |
| `match.hosts` | 域名白名单；`example.com` 精确匹配，`*.example.com` 匹配自身与子域名 |
| `match.pathRegex` | 对 `路径?查询` 做不区分大小写的正则匹配 |
| `match.htmlContains` | 页面必须全部包含的标记文本 |
| `extract.mode` | `htmlRegex` / `jsonScript` / `postJson` |

`match` 至少需要 `hosts`、`pathRegex`、`htmlContains` 中的一项，避免误匹配所有页面。

## 3. 提取方式

### 3.1 `htmlRegex`：从 HTML 中正则提取

```json
"extract": {
  "mode": "htmlRegex",
  "pattern": "https?://[^\"\\s]+\\.m3u8[^\"\\s]*",
  "group": 0
}
```

- `pattern` 必填；不区分大小写并开启 `dotAll`；
- `group` 缺省 0（整个匹配），最大 20；
- 提取结果会做 `\/`、`\u0026`、`\u003d` 反转义，并相对于页面地址解析；
- 最终地址必须是 http/https，且路径以 `.m3u8` / `.mp4` / `.flv` / `.m4v` / `.webm` / `.mkv` / `.mov` / `.ts` 结尾或包含 `m3u8`。

### 3.2 `jsonScript`：从内嵌配置读取

```json
"extract": {
  "mode": "jsonScript",
  "scriptId": "player_cfg",
  "path": "url",
  "encryptPath": "encrypt",
  "titlePath": "title"
}
```

- `scriptId` 必填：`<script id="player_cfg" type="application/json">{...}</script>` 或形如 `var player_cfg = {...}` 的赋值；
- `path` 必填：点分隔的 JSON 路径（例如 `data.streams.main`）；
- `encryptPath` 可选：该值非 `0` / `"0"` / `false` 时拒绝解析；
- `titlePath` 可选：标题字段路径；否则使用页面 `<title>`。

### 3.3 `postJson`：读取内嵌配置后请求播放接口

```json
"extract": {
  "mode": "postJson",
  "scriptId": "ninePlayData",
  "endpointKey": "playbackEndpoint",
  "endpoint": "/api/videos/42/episodes/{ep}/playback",
  "episodeKey": "startEp",
  "body": {},
  "responsePath": "data.streams.main",
  "titlePath": "title"
}
```

- `scriptId` 必填；
- `endpointKey` 缺省 `playbackEndpoint`：先从这个 JSON 字段读取接口地址；为空时使用 `endpoint` 固定地址；
- 接口地址与请求体中可用 `{ep}` 或 `__EP__` 作为集数占位符；
- 集数优先取页面 URL 的 `?ep=` / `?n=` / `?episode=`、`/video/<id>/<集>/`，其次取 `episodeKey` 字段（缺省 `startEp`），再取 `current.n`，最后为 1；
- `body` 缺省 `{}`，可为 JSON 对象或字符串；
- `responsePath` 缺省 `data.streams.main`；
- 请求只允许 http/https；跨域接口不携带本应用 Cookie；页面抓取失败（网络异常或 5xx，404/410 除外）会短暂重试，接口 POST 不自动重试。

## 4. 可选：选集列表（`episodes`）

目前仅支持 `htmlLinks`：

```json
"episodes": {
  "mode": "htmlLinks",
  "hrefRegex": "/video/\\d+/(\\d+)",
  "numberGroup": 1
}
```

- 扫描页面中所有 `<a href="...">`；`href` 相对于页面地址解析，只保留 http/https；
- `hrefRegex` 会依次对完整 URL 与 URL 路径匹配，`numberGroup`（1–9，缺省 1）指定集号捕获组；
- 按集号去重、升序排列；`label` 生成 `第N集`；
- 超过 100 集时播放页右侧自动按 100 集分页签，只显示集号；
- 未配置 `episodes` 时只解析当前页面。

内置 `player_aaaa` 页面会自动按当前地址的数字结尾推导同结构链接（如 `/vodplay/6-1-1.html` → `/vodplay/6-1-2.html`），`ninePlayData` 直接读取 `eps` 数组。

## 5. 系列名与标题

- `seriesTitle`：规则模式取页面 `<h1>` 文本；没有 `<h1>` 时取 `<title>` 并去掉 `第N集` 后缀。
- `title`：页面 `<title>`；`jsonScript` / `postJson` 可用 `titlePath` 覆写。
- 导入多集时，视频列表标题使用 `seriesTitle`；没有时回退到当前标题。

## 6. 安全边界

- 规则包是声明式数据，不执行脚本，也不能读取本地文件；
- 页面抓取只允许 http/https，单个页面最多读取 4 MB；页面读取与接口请求有超时；
- 仅同源请求携带页面 Cookie（`Origin` 相同）；不发送用户云端 API Key 或本应用其他凭据；
- 规则包不能自定义 HTTP 请求头；
- 内置提供方只能停用不能删除；无效规则被跳过并显示原因；
- 规则包未做签名或来源校验，导入前请确认来源可信。

## 7. 排查

1. 在设置页「测试 URL」确认是否命中提供方；
2. 若显示「未找到匹配」：检查 `hosts` / `pathRegex` / `htmlContains` 是否匹配当前页面源码；
3. 若命中但提取失败：用浏览器查看页面源码中的播放器配置或直链形式，调整 `extract`；
4. 播放中地址失效：播放页右侧刷新按钮 / F5 会调用 `WebPlaybackResolver.invalidate()` 清除该地址缓存并重新解析（保持播放位置）；播放报错或远程流提前结束时也会自动刷新，每地址最多 2 次/分钟。正常点击当前正在播放的视频不会重新解析；
5. 若站点需要登录 / 验证码 / 复杂的反爬脚本：当前规则包不支持，可改用下载页或等待后续外部进程插件方案；
6. 规则文件 JSON 写错时，设置页会列出文件名与错误原因；修正后点击「重新加载」。
