# Lumareel 架构说明

> 面向当前第一阶段竖切片，同时固定后续「能力提供方 + 可选组件包」的演进方向。

## 1. 当前代码结构

```text
main.dart                入口：绑定初始化、media_kit、window_manager、命令行打开文件
app_controller.dart      唯一状态源：播放、进度、字幕、媒体库、设置、持久化
theme.dart               设计 token 与全局主题
  models/                  MediaItem、SubtitleCue、Bookmark、AudioTrackOption、VideoList/Series、DownloadTask
  services/
  subtitle_parser.dart   SRT 解析、同目录字幕发现
  series_parser.dart     S01E01 / 第3集 / EP03 剧集文件名识别
  series_grouping.dart   剧集标题解析（剧名 + 集号），供媒体库 / 下载页按剧集合并
  resolver_rule_examples.dart 应用内规则示例模板（htmlRegex / player_aaaa 风格 / ninePlayData 风格，均通过规则包校验）
  lumareel_database.dart SQLite 持久化（媒体、设置、视频列表、剧集）
  ytdlp_service.dart     yt-dlp 定位、解析、格式构建、进度行解析、工具/下载目录
  web_playback_resolver.dart 网页播放解析提供方（MediaResolverProvider）、调度器、JSON 规则包、选集识别与状态
  playback_buffer.dart   进度条已播放 / 已下载 / 已缓冲比例计算
  providers.dart         ASR / 翻译 Provider 接口，whisper.cpp、OpenAI 兼容 ASR（/audio/transcriptions）与 OpenAI 兼容翻译适配器
  local_translation.dart 本地翻译运行时 / 模型发现、启动与停止 llama-server
  local_translation_installer.dart 可选一键安装 llama-server 运行时与翻译 GGUF（进度 / 取消 / 解压）
  subtitle_formatter.dart SRT / 双语格式化与语言标签
  subtitle_filter.dart   环境音 / >> 标记清理、原文触发式术语修正与提示词 guidance 纯函数
  subtitle_profile_store.dart 私人场景优化 JSON 配置加载、校验与目录脚手架
  subtitle_pipeline.dart  ffmpeg 抽音 → ASR → 翻译 → SRT 导出流水线
  subtitle_layout.dart   字幕底部锚定 / 画面黑边内缩 / 位置迁移纯函数
  playback_loop_mode.dart 三态循环枚举（不循环 / 列表循环 / 单视频循环）与文案
  recording.dart         ffmpeg 录制片段参数构建（MP4/GIF、字幕烧录）与安全文件名
  subtitle_timing.dart   字幕延迟换算与延迟标签格式化
  sleep_timer.dart       睡眠定时剩余时间格式化
  secret_store.dart      云端密钥安全存储（Windows DPAPI / macOS Keychain / 文件回退）
  library_filter.dart    媒体库搜索/筛选/排序纯函数与中文标签
  player_gestures.dart   鼠标滚轮音量换算
  tool_manager.dart      yt-dlp / ffmpeg / Whisper 模型下载、SHA-256 校验、状态与删除
ui/
  app_shell.dart         标题栏、侧边栏、页头、页面路由
  player_page.dart       播放舞台、字幕定位、控制条、字幕列表、文件信息、迷你置顶小窗
  subtitle_overlay.dart  字幕描边渲染组件（无背景卡片，内容定高）
  subtitle_profile_dialog.dart 字幕优化配置管理弹窗（卡片、导入导出删除、说明与示例）
  library_page.dart      媒体库卡片与空状态
  lists_page.dart        视频列表 / 剧集页
  downloads_page.dart    链接解析、格式选择、下载队列
  studio_page.dart       字幕任务创建、可搜索视频筛选、优化配置选择、Provider 状态与任务队列
  player_tools.dart      截图、片头片尾设置与 A-B 循环面板
  bookmarks_dialog.dart  书签与时间标记面板（添加/编辑/删除/跳转）
  tool_manager_dialog.dart 工具与模型管理面板（状态、下载进度、取消、删除）
  web_resolver_dialog.dart 网页播放解析管理弹窗（内置 / 规则提供方、启停、优先级、导入删除、测试 URL）
  url_resolve_flow.dart  URL 解析交互流程（顶部固定状态条、单集 / 多集 / 列表 / 失败弹窗、导入剧集）
  quick_open.dart        快速打开链接弹窗（剪贴板粘贴 / 解析）
  batch_download_dialog.dart 批量下载集数范围选择弹窗（默认当前集起 10 集 / 全部 / 当前集）
  library_series_dialog.dart 媒体库剧集卡的按集分集弹窗
  resolver_guide_dialog.dart 网页解析规则说明与示例弹窗（复制 JSON / 保存为规则文件）
  dialogs.dart           新建列表、加入列表、剧集抽屉、列表详情
  settings_page.dart     本地优先开关、截图/录制默认行为、工具就绪状态、快捷键与关于
  widgets.dart           按钮、标签、海报绘制等基础组件
assets/
  fonts/                 Noto Sans SC Regular/Medium/Bold 与 OFL 许可证
  icon/                  Lumareel 1024px 图标源文件与 64px 托盘图标
tool/                    工具下载、图标生成、Windows 打包与安装脚本
packaging/               便携版说明模板
```

### 数据流

- `LumareelController` 持有唯一的 `Player` / `VideoController`；所有页面只读它、通过方法修改它。
- 播放位置来自 `player.stream.position`；时长来自 `player.stream.duration`。
- `openPath()` 会先查媒体库，不存在则创建 `MediaItem`；打开媒体时同步尝试加载字幕。
- 字幕来源优先级：`MediaItem.subtitlePath` → 同目录 sidecar（`.dual.srt` → `.zh.srt` → `.srt` → `.en.srt`）。
- 位置每 3 秒写入一次；暂停、切视频、关闭窗口时也会刷新；启动时自动打开最近视频并停在原位置（不自动播放）。
- 数据写入 `getApplicationSupportDirectory()` 下的 `lumareel.sqlite`（Windows 为 `%APPDATA%\com.lumareel\lumareel\lumareel.sqlite`）。
- 自动连播由控制器内的播放队列驱动：从剧集抽屉、剧集页或视频列表播放时建立队列；普通打开带剧集标记的文件时自动以该剧集为队列。
- 下载由控制器协调：`enqueueDownload()` 写入 SQLite 队列；同一时刻只运行一个 yt-dlp 子进程；解析 `--progress-template` 更新进度；完成后把输出文件加入媒体库。暂停通过结束进程实现，继续时利用 yt-dlp 的 `--continue` 断点续传。
- 在线播放与网页解析：`YtDlpService.resolve()` / `directUrl()` 先走 yt-dlp，失败后交给 `WebPlaybackResolver`（抓页 → 按启用提供方优先级调度 → 注解提供方、选集与系列名）。远程 `MediaItem(isRemote)` 会写入媒体库并持久化进度 / 标题 / 时长；`currentRemoteSourceUrl` 保存原始网页地址，`currentRemoteStreamUrl` 保存本次解析出的直链；远程下载、加入视频列表、列表循环与导入的网页选集均可用。
- yt-dlp 解析到的 URL playlist 由 `DownloadsPage` 勾选加入下载队列；网页播放页的多集列表则由 `ui/url_resolve_flow.dart` 的多集弹窗选择只播放当前集或导入为远程视频列表 + 远程媒体库条目，导入不自动下载。
- 字幕工坊以 Provider 接口组织：本地 `WhisperCppAsrProvider` 调用 tools 目录里的 whisper.cpp，`OpenAiCompatibleTranslationProvider` 通过环境变量配置；`SubtitlePipeline` 可独立测试（测试用模拟 Provider + 真实 ffmpeg）。产物写入视频同目录的 `*.lumareel*.srt`，完成后写回 `media.subtitle_path` 并加载。
- 播放工具由 `LumareelController` 持有：片头片尾存 `media_segments`；位置监听里执行自动跳过与 A-B 循环（循环优先）；截图调用 ffmpeg 抓取当前时间帧到文档目录。
- 剪贴板监听：控制器用 `pasteboard` 约每 0.85 秒读取文本，提取首个 URL 后设置 `clipboardUrl`，AppShell 右下角渲染建议卡片；忽略 / 解析后去重。快速打开、建议卡片与下载页「解析格式」共用固定顶部解析状态；快捷打开与建议卡片经 `resolveUrlForPlayback()` 在解析完成后按单集 / 多集 / 列表 / 失败弹窗处理，确认播放或导入并播放后才切到播放页。
- 极简模式：`LumareelController.minimalMode` 控制 AppShell 走独立分支（仅 `PlayerPage(minimal: true)`），并通过 window_manager 切换全屏；`Esc` / 退出按钮恢复。
- 本地识别工具：`tools/` 内放置 whisper-cli.exe、whisper.dll、ggml*.dll、ggml-tiny.bin；`WhisperCppAsrProvider` 通过 `-m -f -osrt -of` 输出 SRT 并解析为分段。`--transcribe <video>` 命令行走和应用内 Studio 相同的控制器/流水线，便于真实识别验收。
- 悬停帧预览：`LumareelController.previewFrameAt(seconds)` 用 ffmpeg 异步抽帧，输出到 `getApplicationSupportDirectory()/previews/<path hash>/frame_<秒>.jpg`，进行中的请求去重；`player_page.dart` 的 `_TimelineScrubber`（LayoutBuilder + MouseRegion + GestureDetector）负责悬停映射时间、90ms 防抖、内存缓存与预览卡片，替换了原 Slider，支持点击与拖动跳转。
- 播放头与重建范围：位置流更新 `position` 后只递增 `playheadTick`（`ValueNotifier<int>`，约 10Hz），不再 `notifyListeners()`；只有播放页、页头、侧栏“当前播放”和 REC 指示监听 `playheadTick`，标题栏/侧栏/其他页面不随播放刷新。`_VideoHost` 缓存 `Video` widget 实例，播放头更新不会重建视频面；时间轴拖动状态保存在 `_PlayerControlsState`，拖动时不触发抽帧，松手才 seek。`AppShell` 的 `_WindowMoveListener` 在窗口移动时维持拖动抑制（220ms 按下回退 / 260ms 移动停止续期），期间不发送 UI 通知，结束后统一刷新。
- 字幕渲染：`_openMedia` 打开媒体后调用 `setSubtitleTrack(SubtitleTrack.no())` 关闭 mpv 原生 sidecar 字幕，统一由 Flutter 的 `_SubtitleOverlay` 渲染（位于控制条上方 `bottom: 190`）；同目录字幕发现受设置 `autoLoadSubtitles` 控制。
- 界面主题：`theme.dart` 使用中性炭黑/深灰 surfaces 与柔和腾讯浅蓝单点强调（`LColors.accent` `#6FBAFF`、`accentSoft`、`accentStrong`、`onAccent`）；`fontFamily: NotoSansSC`（`assets/fonts/` 内 Regular/Medium/Bold，`assets/fonts/OFL.txt`），`kDisplayFont = Noto Serif SC` 仅用于空舞台大标题。标题栏/迷你窗使用 `LumareelMark`（蓝底白播放）；应用与托盘图标由 `tool/generate_icon.py` 生成（应用图标保留开口环+播放，托盘图标简化为蓝底白色播放以适配 16–20px）。
- 设置持久化：`app_settings` 增加 `autoLoadSubtitles`、`resume`、`screenshotSubtitles`；录制相关的 `recordFormat`、`recordSubtitles` 一并保存。`SettingsPage` 初始化时异步检测 ffmpeg、yt-dlp、whisper.cpp/模型与云端翻译环境变量。
- Windows 打包：`tool/package_windows.ps1` 读取 pubspec 版本，复制 Release 目录、`THIRD_PARTY_NOTICES.md`、字体 OFL、`fetch_tools.ps1`、安装脚本与便携说明到 `build/package/Lumareel-<version>-windows-x64`，再调用 Inno Setup 6 的 `ISCC.exe` 编译 `tool/lumareel_installer.iss` 生成 `dist/Lumareel-<version>-windows-x64-setup.exe`（失败/不可用时警告并跳过，支持 `-NoInstaller`），并用 `tar.exe -a` 生成 `dist/Lumareel-<version>-windows-x64-portable.zip`（支持 `-NoZip`）。安装程序默认按当前用户安装到 `{autopf}\Lumareel`、创建开始菜单/可选桌面快捷方式、安装后启动、保留用户数据卸载；可选 `fileassoc` 任务在 HKA 注册 `Applications\lumareel.exe`、`Lumareel.VideoFile` ProgID 与 9 种扩展名的 `OpenWithProgids`（不改默认关联，卸载清理）。安装向导在 `[Languages]` 中同时声明 `chinese`（`packaging/ChineseSimplified.isl`，Inno Setup 官方语言文件）与 `english`（`compiler:Default.isl`）；`ShowLanguageDialog=no` 时由 Inno Setup 按 Windows 显示语言自动选择，中文系统默认中文，其他系统回退英文，也可用 `/LANG=english` / `/LANG=chinese` 覆盖；`[CustomMessages]` 按语言提供附加任务与文件关联说明。`tool/sign_windows.ps1` 提供基于 signtool 的可选 Authenticode 签名（指纹或 PFX + 时间戳，仓库不含证书）。`Runner.rc` 的 CompanyName/ProductName 保持 `com.lumareel`/`lumareel`，避免 path_provider 数据目录漂移；FileDescription/版权与窗口标题使用 Lumareel。
- 录制片段：`startRecording()` 记录当前播放位置，`stopRecording()` 取当前播放位置作为终点并交给 `exportClip()`；`RecordingPlan` 生成 ffmpeg 参数（H.264/AAC MP4 或调色板 GIF，可选 libass 字幕烧录，以字幕目录为工作目录避免盘符转义）。产物写入「文档 / Lumareel / Recordings」。`recording` / `recordingBusy` 状态驱动标题栏与极简模式的全局 REC 指示；快捷键 R/S/B/L 仅在播放页（或极简模式）绑定。`--record-clip` 命令行复用同一导出器。
- 书签：`bookmarks` 表（`id`、`media_path` 外键级联、`time_ms`、`note`、`created_at`）由 `LumareelDatabase.loadBookmarks / upsertBookmark / deleteBookmark` 管理；`_openMedia` 载入当前媒体书签，`addBookmark()` 默认取当前字幕文本作为备注，`M` 快捷键、工具面板与 `bookmarks_dialog.dart` 均可管理；`_TimelineScrubber` 在对应时间位置绘制暖砂色标记。
- 字幕延迟与样式：`activeCue` 使用 `subtitleLookupMs(position, subtitleDelayMs)`（正延迟=字幕晚出现）；`subtitleFontSize`、`subtitlePosition`（0–100，按舞台高度自适应，避免窗口模式高位置时裁切）、`subtitleOutline` 传给 `_SubtitleOverlay`；滑块拖动通过 `previewSubtitleFontSize/Position` 只递增 `playheadTick` 做实时预览，`saveSubtitleStyle()` 在松手时保存；`[` / `]` 每次调整延迟 0.1 秒。设置键：`subtitleDelayMs`、`subtitleFontSize`、`subtitlePosition`、`subtitleOutline`。
- 工具面板（`player_tools.dart`）现在限高可滚动，包含截图、录制片段、字幕显示、书签、片头片尾与 A-B 循环；快捷键扩展为 R / S / M / [ / ] / B / L（播放页与极简模式）。
- 系统托盘：`LumareelController` 混入 `TrayListener`，`_initTray()` 把 `assets/icon/tray_icon.png` 写入应用数据目录 `icons/` 后调用 `trayManager.setIcon / setToolTip / setContextMenu`；菜单项为 `show` / `toggle_play` / `exit`。设置键 `minimizeToTray`（默认 true）与 `closeToTray`（默认 false）：`minimizeWindow()` 按开关隐藏到托盘或调用系统最小化；`handleCloseRequest()` 在 `closeToTray` 时隐藏窗口并返回 true；`showMainWindow()` 恢复/显示/聚焦；`quitFromTray()` 走 `shutdown()` 释放托盘并关闭窗口。`--tray-smoke` 自动验证托盘就绪、最小化隐藏、恢复、关闭到托盘与退出流程。
- 睡眠定时：`startSleepTimer()` 用每秒 `Timer.periodic` 刷新 `sleepEndsAt` 并在到点时 `_triggerSleep()` 暂停播放；`setSleepAtEnd()` 设置 `sleepAtEnd`，在 `_handleCompleted()` 自动连播前拦截并暂停；`cancelSleepTimer()` 清空；标题栏/极简/迷你窗显示 `_SleepIndicator`（点击取消），工具面板提供 15/30/60/90 分钟与“当前视频播完”按钮；`--sleep-smoke` 自动验证到点暂停。
- 迷你置顶小窗：`setMiniMode(true)` 记录窗口大小/位置/置顶状态并保存原最小尺寸，退出全屏/最大化后设置最小尺寸 320×180、`setAlwaysOnTop(true)`、`440×280` 并将位置夹到屏幕内；退出时恢复大小/位置/置顶与最小尺寸 1180×720。`AppShell` 的 `miniMode` 分支渲染 `MiniPlayerPage` 并绑定 Esc/P/R/S/M；`--mini-smoke` 验证窗口状态往返，`--mini` 用于启动迷你界面截图。
- 音轨与逐帧：控制器订阅 `player.stream.tracks` 把音轨映射为 `AudioTrackOption(id,label,details)`，`selectedAudioTrackId` 跟随 `player.stream.track`；`selectAudioTrack(id)` 从 `player.state.tracks.audio` 找目标并调用 `player.setAudioTrack`。`stepFrame(direction)` 先暂停并稍等位置刷新，读取 mpv `container-fps`（默认 30fps）得到帧间隔，再用 `seekTo` 精确移动 ±1 帧；`seekByMilliseconds` 提供 ±0.1 秒微调；`, / .` 快捷键与工具面板按钮触发。`--audio-smoke` / `--frame-smoke` 提供真实验证。
- 云端翻译配置：`SecretStore` 在 Windows 通过 FFI 调用 `crypt32.dll` 的 `CryptProtectData / CryptUnprotectData`（附带固定 entropy，当前用户作用域、禁止 UI），把密文写入应用数据目录 `secrets/<key>.bin`；macOS 通过 `/usr/bin/security` 读写 Keychain；其他平台回退为 base64 文件。控制器 `init` 读取 `cloudBaseUrl/cloudModel` 设置和密钥（无保存密钥时回退 `LUMAREEL_OPENAI_API_KEY`）；`saveCloudConfig()` 写安全存储与设置，`clearCloudApiKey()` 删除密钥并回退环境变量，`testCloudConnection()` 用 `cloudTranslator.testConnection()` 发送最小 chat 请求；`_runSubtitleTask` 与 Studio 状态均使用 `cloudTranslator` / `cloudTranslationReady`。`--cloud-smoke` 自动验证安全存储读写、密钥不以明文出现在密文文件或 SQLite、失败测试与清除流程。
- 媒体库搜索/筛选/排序：`filterAndSortLibrary()` 对 `libraryItems` 做多关键词标题/文件名匹配、字幕状态（有/无字幕）、观看状态（观看中/未开始）、时长区间（<10 / 10–60 / >60 分钟）过滤与 5 种排序；控制器保存 `libraryFilter`、`libraryDurationFilter`、`librarySort` 到 `app_settings`，`libraryQuery` 仅保留在会话内；`LibraryPage` 为 StatefulWidget，搜索框 + 排序 PopupMenu + `LFilterChip` 筛选条 + 无结果空状态；海报 variant 使用媒体在完整库中的原始索引保持稳定。
- 鼠标交互：`_Stage` 用 `Listener(onPointerSignal)` 捕获 `PointerScrollEvent`，调用 `adjustVolumeByScroll()`（离散滚轮事件一格 ±0.05，触控板小增量累积到 40 后按 `volumeAfterNotch()` 步进并夹在 0–1）调节音量；`GestureDetector` 在视频层处理单击 `togglePlay`、双击 `setMinimalMode(!minimal)` 与 `onSecondaryTapDown` 打开 `_showStageContextMenu()`（`showMenu`，深色圆角菜单，包含播放/截图/录制/书签/书签面板/A-B/工具/剧集/极简/迷你/设置入口，操作复用控制器与现有弹窗）。
- 工具与模型管理：`ToolManager` 在应用数据目录 `tools/` 中检查/安装/删除组件；`install` 使用 `HttpClient` 流式下载并通过回调汇报进度，`isCancelled` 支持取消；yt-dlp 校验 GitHub `SHA2-256SUMS`，ffmpeg 校验 gyan.dev `.sha256` 后以 `tar.exe` 解压并运行 `ffmpeg -version` 验证，Whisper tiny 模型按固定 SHA-256 校验；`crypto` 计算哈希。控制器维护 `toolJobRunning/toolJobId/toolJobProgress/toolJobMessage/toolJobError`（进度通知约 120ms 节流），安装/删除后调用 `YtDlpService.resetCache()` 清理路径缓存；`tool_manager_dialog.dart` 用 `ListenableBuilder` 显示进度与结果，设置页关闭面板后重新检测状态；`--tools-smoke` 自动验证模型重下与校验。
- 解析/下载依赖的 `yt-dlp.exe`、`ffmpeg.exe`、`ffprobe.exe` 放在应用数据目录 `tools/`（Windows 为 `%APPDATA%\com.lumareel\lumareel\tools\`），不进入仓库；可用 `tool/fetch_tools.ps1` 重新获取。
- macOS 适配：`macos/Podfile` 补齐（platform 12.0）；`DebugProfile/Release.entitlements` 关闭 App Sandbox 并保留网络权限；`Info.plist` 声明视频文档类型；`AppDelegate.swift` / `MainFlutterWindow.swift` 通过 `MethodChannel("lumareel/open_files")` 把 Finder 打开文件事件转发到 Dart（启动前事件排队，Dart 端调用 `getPendingFiles` 后交给 `controller.openPath()`）；窗口统一使用 `TitleBarStyle.hidden`，不再调用 `setAsFrameless()`（Windows 保留 DWM 合成框，macOS 隐藏系统标题栏）；`YtDlpService.ffmpegPath()` 支持 PATH 回退；Whisper 发现同时识别无 `.exe` 名称。完整构建、签名与验收步骤见 [MACOS.md](MACOS.md)。
- A-B 步骤条与长按倍速：`_PlayerControls` 在 `loopAms != null` 时渲染 `_LoopStepBar`（A 芯片、设 B 点 / B 芯片、提示、拖动调整与清除）；`_Stage` 字幕位置在 A-B 步骤条显示时增加 `loopExtra = 34` 避让；`_TimelineScrubber` 绘制 A/B 竖线与区间底色。0.27.0 起进入 `loopEditing` 时隐藏步骤条、显示内联调整条并把字幕避让提高到 82，时间轴切换为 64px 高并叠放可拖动的 A/B 手柄。控制器 `startSpeedHold()/endSpeedHold()` 在长按期间把播放速率设为 2.0 并在释放后恢复原值（不持久化、`cycleSpeed` 长按期间忽略），`holdingSpeed` 驱动播放画面与迷你小窗顶部的「2.0× 快进中」芯片；`GestureDetector` 绑定 `onLongPressStart/End/Cancel`，`_openMedia` 会清理未结束的长按状态。
- 窗口拖动与刷新抑制：`ui/window_drag_region.dart` 用 `Listener.onPointerDown` 在左键按下时立即调用 `beginWindowDrag()` 和 `windowManager.startDragging()`，不再等待 Flutter `onPanStart` 阈值；内部按 380ms/14px 自行识别双击并回调最大化（标题栏）或退出迷你小窗（迷你标题栏）。`LumareelController.beginWindowDrag()` 立即置 `_windowDragging` 并设置 220ms 回退定时器；`noteWindowMove()` 对每个 `onWindowMove` 事件重新置位并续期 260ms；`endWindowDrag()` 恢复并执行一次 `playheadTick++` + `_notify()`。拖动期间 `_notify()` 与位置流中的 `playheadTick` 递增都被抑制，避免移动窗口时界面反复重建/刷新。迷你小窗的恢复按钮放在 `WindowDragRegion` 之外，避免被拖动监听吞掉点击。0.24.0 还移除了 Windows 上对 `setAsFrameless()` 的调用：强制剥离 DWM 合成框会导致拖动过程中视频纹理部分帧丢失；仅使用 `TitleBarStyle.hidden` 隐藏标题栏即可保留自定义无边框外观，同时由 DWM 稳定合成移动中的窗口与视频画面。
- 悬停与光标：`LButton`、`LFilterChip`、`MiniIconButton`、所有 `InkWell` 均显式设置 `mouseCursor: SystemMouseCursors.click`（禁用态为 `basic`）；舞台与迷你舞台的点击层用 `MouseRegion` 显示手型；标题栏拖动区域保持默认箭头。`_LibraryCard` 为 StatefulWidget：`MouseRegion` 驱动 `AnimatedScale(1.022)`、`AnimatedContainer` 蓝色描边/阴影/提亮、封面上浮与居中播放浮层，悬停时才显示移除按钮；GridView 增加 4px 内边距容纳放大。
- 音量静音：控制器新增 `volumeMuted` 与 `_volumeBeforeMute`；`toggleMute()` 静音时只把播放器音量设为 0，`volume` 与持久化值不变；再次点击把播放器恢复到 `_volumeBeforeMute`。`setVolume()`/滚轮会同步更新 `_volumeBeforeMute` 并解除静音；加载到旧版本保存的 0 时视为已静音。
- 托盘图标缓存：`_initTray()` 每次启动都将 `assets/icon/tray_icon.png` 覆盖写入 `%APPDATA%\com.lumareel\lumareel\icons\tray_icon.png` 后再调用 `setIcon`，避免旧资源一直残留。
- 播放页信息架构（0.25.0）：`PlayerPage` 使用 `Row` 布局：左侧占满的 `_Stage`，右侧 320px 的 `_PlayerSidePanel`（默认打开，可由底部「选集」按钮或侧栏关闭按钮切换）。侧栏顶部显示当前剧集/视频名称、信息按钮与收起按钮，下方是剧集选集（当前剧集）或当前视频列表/媒体库播放列表，并提供「全部剧集 / 剧集目录」入口；点击条目调用 `playSeriesEpisode()` / `openPath()`。`app_shell.dart` 在 `AppSection.player` 时隐藏 `_PageHeader`，侧栏移除 `_LocalCard`/`_StorageSummary`。原 `_SubtitleCard` 与 `_FileCard` 改由 `showSubtitleDialog()` / `showVideoInfoDialog()` 按需以弹窗展示（用 `Listenable.merge([controller, controller.playheadTick])` 刷新）；底部控制栏只保留播放/进度/音量/字幕弹窗/播放工具/选集/倍速/迷你/极简。`dialogs.dart` 的 `showSeriesDirectory()` 绘制全部剧集抽屉（无剧集时显示命名提示）；右键菜单与 `Ctrl/Cmd+O` 提供打开本地视频等入口。
- 音量与在线跳转（0.25.0）：media_kit 的 `Player.setVolume` 使用 0–100 标度，`playerVolumeFromNormalized()` 将应用内 0–1 音量映射到 0–100，并在初始化、`setVolume()`、静音恢复时统一使用；`--volume-smoke` 验证播放器真实状态音量。`playClipboardSuggestion()` 与 `openQuickUrl()` 为旧入口（0.34.0 起界面不再调用）；`ui/url_resolve_flow.dart` 的 `resolveUrlForPlayback()` 保持当前页面并在标题栏下显示 `controller.resolvingUrl` 状态条，结果确认后再由 `playRemoteUrl()` 切入播放页。
- 0.26.0 交互补充：`MiniPlayerPage` 改为 StatefulWidget，鼠标移出后 2 秒/初始 3 秒自动隐藏顶栏与控制层（`AnimatedOpacity` + `IgnorePointer`），移入或移动时显示；底部新增可拖动进度 `Slider`（`_dragValue` 本地拖动态，松手 `seekToFraction`）、音量图标与 `Slider`，`Listener.onPointerSignal` 支持滚轮调音量；字幕底部间距随控制层显隐变化。`currentRemoteSourceUrl` 保存在线播放的原始网页 URL，右侧栏/底部控制/右键菜单的「下载当前视频」调用 `showDownloadForUrlFlow()`（`downloads_page.dart`，复用格式选择弹窗并关闭其「在线播放」按钮）加入下载队列。`assignMediaToSeries()` 支持手动新建/选择/移出剧集并更新 `media.series_id/season_number/episode_number`，`showSeriesMembershipDialog()` 提供媒体库卡片悬停、右键菜单与信息弹窗入口。
- 0.27.0 A-B 时间轴内联编辑：`LumareelController` 新增 `loopEditing`、`_loopABeforeEdit` / `_loopBBeforeEdit`，以及 `beginLoopEditing()`、`updateLoopDraft()`、`commitLoopEditing()`、`cancelLoopEditing()`；进入编辑时暂停播放并按 `initialLoopDraft()` 生成或保留 A/B 草稿，`updateLoopDraft()` 用 `clampLoopA()` / `clampLoopB()` 保持 A 早于 B 至少 300ms。`_PlayerControls` 在编辑态显示 `_LoopInlineEditorBar`（A/B 精确到 0.1 秒、区间长度、A = 当前 / B = 当前 / 取消 / 完成），`_TimelineScrubber` 高度增至 64px 并叠加 `LoopTimelineHandles`（`ui/loop_timeline.dart`）；手柄拖动会暂停播放、更新草稿、以 60ms 节流调用 `seekTo()` 实时预览画面，并复用 `_HoverFramePreview` 显示拖动位置的帧预览与 `A/B · mm:ss.d` 标签；手柄悬停或点击也可预览/跳到对应时间点。`commitLoopEditing()` 在播放位置位于区间外时跳到 A 点并开启循环，`cancelLoopEditing()` 恢复进入前的 A/B 点；`openMedia()`、切换媒体与清除循环都会重置编辑状态。原 `ui/loop_range_dialog.dart`（双滑块弹窗）已删除。`services/loop_range.dart` 中的 `LoopDraft`、`initialLoopDraft()`、`clampLoopA()`、`clampLoopB()` 与 `formatClockTenths()` 均有单元测试，`LoopTimelineHandles` 有拖动组件测试。
- 0.28.0 下载、真实封面与视频设置：下载侧新增 `services/download_utils.dart`，以 `normalizeDownloadUrl()` / `findDuplicateDownloadTask()` 阻止同地址重复入队，`downloadTaskForUrl()` 驱动播放页下载按钮的状态图标与“查看下载页”行为；格式弹窗支持自定义 `saveName`，`enqueueDownload()` 记录 `ext` 与 `watchable = !option.requiresFfmpeg`。`_startDownload()` 使用稳定的 `fileBase` + 扩展名模板：单文件任务加 `--no-part` 并提前写入确定性的 `partialPath`，续传、边下边看和完成归档共用同一路径；进度模板保持纯 ASCII，输出文件通过 `after_move` 或 `_findDownloadOutput()`（按 `fileBase` 匹配）定位，避免 Windows 控制台编码导致 UTF-8 stdout 中断。完成时 `_finalizeDownloadPath()` 应用当前标题，若正在播放该文件则跳过改名并把临时 `MediaItem` 升级为正式媒体库条目；`playDownloadingTask()` 用 `MediaItem.transient` 打开正在写入的文件（不写数据库、书签和字幕，失败时回到下载页提示）；当 mpv 读到当前已写入数据的末尾触发 `completed` 时，`_handleCompleted()` 识别临时下载条目并调用 `_resumePartialPlayback()`：等待至少 384 KB 新数据后重新 `player.open()`、回退 300ms 续播，直到任务完成或失败；`renameDownloadTask()` 支持进行中任务改名（完成时生效）和已完成任务改名（重命名文件并经事务更新数据库）；`LumareelDatabase.renameMediaPath()` 同步 media、video_list_items、bookmarks、media_segments、subtitle_tasks。封面侧新增 `services/media_cover.dart`（`MediaCoverService`，ffmpeg 抽帧、默认 duration/2、ffprobe 探测时长、covers/<hash>_<ms>.jpg 与 picker 预览缓存）、`ui/media_cover.dart`（实际帧 + 旧海报回退，`coverRevision` 驱动刷新）与 `ui/cover_picker_dialog.dart`（滑块预览、当前画面、恢复默认、保存）；`media.cover_ms` 与下载任务新列由 `_ensureColumn()` 自动补列（user_version 7）。视频设置侧新增 `ui/media_settings_dialog.dart` 统一入口（媒体库卡片常驻齿轮、播放页侧栏齿轮、右键菜单、视频列表卡片/行），集中管理封面、书签、视频列表、剧集分组、播放与移除；`bookmarks_dialog.dart` 支持传入 `MediaItem`，对非当前视频按时间输入添加书签并用 `openPathAt()` 打开跳转。视频列表详情由 `ui/video_list_detail_dialog.dart` 重做，支持真实封面卡片 / 列表两种视图、每项视频设置 / 移出与播放全部；媒体库、视频列表概览、剧集卡片和侧栏当前播放均改用 `MediaCover`。新增 `--cover-smoke`、`--series-smoke`、`--download-smoke` 与 `--ui-shot`，通过 `LUMAREEL_DB_PATH`、`LUMAREEL_DOWNLOADS_DIR` 隔离环境，使用根 `RepaintBoundary` 在应用内截图。
- 0.29.0 片头片尾继承、字幕归位、列表封面、循环与单实例：`LumareelDatabase.hasSegments()` 区分已保存与默认值；`models/playback_segments.dart` 的 `segmentFallbackCandidates()` 给出回退顺序（前一集优先，再按剧集顺序）；`LumareelController` 在 `_openMedia()` 中优先加载当前视频自有的片头片尾，缺失时从 `_inheritedSegmentSource()` 找同剧集其它已保存视频并只作为临时继承（`segmentsInherited` / `segmentsInheritedFrom`，不写 DB），`segmentsFor()` / `inheritedSegmentsSourceFor()` 供视频设置与弹窗展示，`saveSegmentsFor()` 将继承值转为当前视频的自有设置，`resetSegmentsFor()` 清除自有设置并在本次会话停用继承（`_segmentInheritanceDisabled`）。`ui/segments_dialog.dart` 提供统一片头片尾编辑（当前位置取点、跳过开关、保存到本视频/不使用继承），播放页右键与播放工具面板改为打开同一弹窗；`ui/media_settings_dialog.dart` 新增「片头与片尾」「字幕」入口。字幕弹窗逻辑抽取到 `ui/subtitle_dialog.dart`（`showSubtitleDialog`、`_SubtitleCard`、`_CueRow`），并新增 `showMediaSubtitleDialog()` 与控制器 `importSubtitleFor()` / `clearSubtitleFor()`，让非当前视频也能导入、替换或移除字幕挂载；字幕样式、延迟、字号仍是全局偏好。封面侧新增 `progressFrameMsFor()` 与 `MediaCoverService.progressFrameFor()`：`MediaCover` 对正在观看的视频改用进度对应帧（30 秒内 1 秒、更长 5 秒缓存桶），未播放/已播完恢复设定封面，设置页封面预览禁用进度帧。视频列表卡片与详情卡片改为整图封面 + 半透明渐变遮罩；播放页右侧选集行、剧集抽屉、全部剧集目录与已完成下载卡片均使用 `MediaCover` 缩略图。列表循环：`services/playlist_queue.dart` 的 `playlistAdvanceOrder()` 计算无回绕/回绕顺序，控制器以 `loopPlaylist` 取代 `autoNext`（读取旧设置兼容），`_advanceQueue(wrap:)`、`queuedNextItem`、`_handleCompleted()` 实现自动下一集、首尾循环与关闭后播完暂停，`_replayCurrent()` 处理单项列表；播放页底部、迷你小窗、右键菜单、设置页和剧集抽屉提供开关。单实例：`main.dart` 在普通启动时绑定 127.0.0.1:47831，后续启动把 `{type: open, path}` 或 `{type: activate}` 发给旧实例并 `exit(0)`，旧实例 `_listenForSingleInstance()` 打开视频、退出极简/迷你模式并唤出窗口；带开关或隔离数据库的自动化启动不启用单实例。录制保护：`_recordingTargetPath` / `_pendingOpenAfterRecording` 让保存期间打开目标录制文件的请求排队，`exportClip()` 成功后在现有窗口自动打开；`openPath()` 在用户打开其它文件时取消待处理请求。新增 `--playlist-loop-smoke`，并扩充 `--series-smoke` 验证片头片尾继承、`--ui-shot` 新增 `player / segments / media-subtitle / lists` 目标。
- 0.30.0 远程媒体库与黑屏恢复加固：远程 `MediaItem.path` 改为保存原始网页 URL，`playRemoteUrl()` 通过 `_remoteMediaForUrl()`（`normalizeDownloadUrl` 规范化）复用/新建媒体库条目并 `upsertMedia`，`_openMedia()` 新增临时 `streamUrl`（记录在 `currentRemoteStreamUrl`，`currentRemoteSourceUrl` 仍为可下载的原始网页 URL）；从媒体库/视频列表打开时 `_openPathInternal()` 识别 `isRemote` 并调用 `_openRemoteItem()` 重新解析直链。远程播放进度与标题/时长通过 `_persistMedia()`（不再跳过远程）持久化；`_tryAssignSeries()` 与 `assignMediaToSeries()` 拒绝远程条目（下载后可分组）。队列可用性统一由 `_isPathPlayable()` 判断（远程条目或存在的本地文件），`playVideoList()`、`_advanceQueue()`、`queuedNextItem` 因此支持远程视频列表与列表循环。`takeScreenshot()`、`exportClip()` 与 `previewFrameAt()` 对远程输入使用 `currentRemoteStreamUrl` 或重新解析的直链；mpv 对不可 seek HTTP 流的 `force-seekable` 提示不再显示为错误横幅。UI：播放页左上角 `_GlassChip` 显示「远程」/「本地」，媒体库 `_PosterBadge` 显示「远程」与来源域名，视频列表详情 `_mediaMeta` 与右侧选集条目前缀「远程」；`showMediaSettingsDialog()` 支持远程条目：主按钮与「下载到本地」入口调用 `showDownloadForUrlFlow()`，`_SettingsTile.enabled=false` 的片头片尾、字幕、书签、剧集与封面帧统一降透明度 + 锁图标并在点击时提示需下载到本地，加入视频列表保持可用；播放页右键、侧栏、视频信息弹窗同步提供远程设置与下载入口。黑屏恢复：`VideoController` 使用 `VideoControllerConfiguration(hwdec: 'auto-safe')`；`_openMedia()` 递增 `videoSurfaceRevision`，`_Stage` / `MiniPlayerPage` 以 `current.path + videoSurfaceRevision` 作为 `_VideoHost` key 重新挂载视频视图；`reloadCurrentMedia()` 保持位置与播放状态重新打开当前媒体，绑定右键「重新加载当前视频」与 `F5`；单实例 `_listenForSingleInstance()` 改为先退出极简/迷你并 `showMainWindow()` 再 `openPath()`；保留录制保存期间的打开排队逻辑。新增 `--remote-smoke` 与 `--ui-shot remote-player / remote-settings`。

- 0.31.0 播放中冻结缩略图与列表循环队列同步：`services/media_cover.dart` 新增 `displayedProgressFrameMs(...)`，当前项正在播放时返回 `frozenMs`（进入播放时已显示的进度帧，没有则为 null → 设定封面），其余情况继续走 `progressFrameMsFor()`；`ui/media_cover.dart` 保存 `_progressMs`，播放中进度桶变化不再触发 `_load()`，暂停 / 切走 / 播完 / 重新加载后才更新。队列侧：`_setQueueForItem()` 按「剧集 → 首个包含当前项的 video list → 整个媒体库（最近播放顺序）」建立 `_playQueue` / `_queueIndex` 并记录 `_queueListId`，替换原先仅处理剧集的 `_setQueueForSeries()`；`_openPathInternal(seedQueue:)`、`playRemoteUrl()`、`init()` 恢复、剧集增删改与列表归属变更（`setMediaLists` / `removeFromVideoList` / `deleteVideoList`）都会同步队列，`playPlaylistItem()` 保留侧栏点击前的队列顺序，`_handleCompleted()` 在队列意外缺失时会按当前媒体重建后再推进。`ui/player_page.dart` 的 `_PlayerSidePanel` 改用 `queuedItems` 与 `activeQueueList` 展示当前队列（列表自身顺序，不再因最近播放重排），点击条目改为 `playPlaylistItem()`。新增 `--cover-freeze-smoke`（对比播放 / 暂停截图）与 `--loop-context-smoke`（媒体库回退、侧栏点击、从媒体库打开列表成员的循环）。

- 0.32.0 上一集 / 下一集：`services/playlist_queue.dart` 新增 `playlistPreviousOrder()`（无回绕时只返回更早的索引；回绕时按「更早项 → 更晚项逆序 → 当前项」排列）。控制器新增 `queuedPreviousItem`、`hasPlaybackQueue` 与 `_stepQueue(direction)`：`_stepQueue` 复用当前活动队列，跳过当前索引、不可播放条目和重复路径，沿方向移动后以 `_openPathInternal(..., seedQueue: false)` 打开目标；与 `_advanceQueue()` 不同，它不清零当前媒体进度，`_openMedia()` 会先 `_syncCurrentPosition()` / `_persistMedia()` 保存再切换，因此切回上一项可续播。`playNextInQueue()` 与新增的 `playPreviousInQueue()` 调用 `_stepQueue`，边界按 `loopPlaylist` 决定回绕或返回 false 并提示对应文案；单项队列不会重播当前。`ui/player_page.dart` 的 `_PlayerControls` 在后退 / 前进外侧加入 `skip_previous_rounded` / `skip_next_rounded` 常驻按钮（`_TransportButton.onTap` 允许为 null，由 `MiniIconButton` 自动显示禁用态），移除原先仅播完时出现的「下一集」主按钮；右键菜单加入上一项 / 下一项条目并支持禁用态，`app_shell.dart` 在播放页与极简模式绑定 `PageUp` / `PageDown`。新增 `--queue-nav-smoke`。

- 0.33.0 启动 / 表面黑屏、极简全屏控件、方向键、网页解析与缓冲进度：启动恢复路径在 `init()` 记录 `_startupVideoWarmupPath`；`_VideoHostState.initState` 调用 `onVideoSurfaceMounted()`，当启动恢复或同一 `videoSurfaceRevision` 下重新挂载视频表面（普通 / 极简 / 迷你切换）时，通过 post-frame 的 `_reopenCurrentForVideoSurface()` 按当前位置与播放状态重开当前媒体（`_lastVideoSurfaceRevision` 判定重挂；保留 A-B 区间、队列不重建，本地走 `_openMedia`，远程走 `_openRemoteItem`）。极简全屏由 `AppShell` 的 `_MinimalPlaybackView` 接管：`ValueNotifier<bool> _chromeVisible` 经 `PlayerPage.chromeVisible` → `_Stage` 控制底部 `_PlayerControls` 的透明度 / IgnorePointer，`MouseRegion` 根据指针位置与 2.8s 静止 / 0.42s 移出定时器显示或隐藏底部控件、右上角关闭按钮与下载状态胶囊；不再渲染常驻「极简模式」药丸，录制 / 睡眠指示仍固定显示；`_MinimalPlaybackView` 内部复用 `_WindowMoveListener`、`PlayerPage(minimal: true)`、`_SleepIndicator` / `_RecordingIndicator`。方向键在 `app_shell.dart` 的 mini / minimal / normal 三套 `CallbackShortcuts` 中绑定 `arrowLeft/Right` → `seekBy(±10)`、`arrowUp/Down` → `adjustVolumeByStep(±1)`（`volumeAfterNotch` 5% 步进）；播放页与迷你进度 / 音量 `Slider` 使用 `FocusNode(canRequestFocus:false, skipTraversal:true)` 避免抢走方向键。网页兜底：新增 `services/web_playback_resolver.dart`（`WebPlaybackResolver.resolve`：HttpClient 抓页、简单 `document.cookie` 挑战重试、`ninePlayData` 的 `ninePlaybackRequest` POST、`player_aaaa` / `player_data` 的 `resolveFromHtml`、60s 内存缓存）；`YtDlpService.resolve/directUrl` 在 yt-dlp 失败后调用兜底，`resolve` 用解析出的 HLS 再取格式并把 `resolvedUrl` 放进 `ResolvedInfo`；`DownloadTask.resolvedUrl` 与 SQLite `resolved_url`（user_version 8）持久化，`_startDownload()` 用 `YtDlpService.refreshDownloadUrl()` 刷新签名直链后再传给 yt-dlp；下载页 / `--download` / 快速打开调用处传递 `resolvedUrl`。缓冲进度：控制器新增 `buffered`（监听 `player.stream.buffer`，500ms 节流）与 `currentPartialDownload`；`services/playback_buffer.dart` 的 `downloadedRatioFor()` 返回本地=1、边下边看=任务字节进度、远程=mpv 缓冲终点/总时长；`_TimelineScrubber` 在背景轨道与已播放浅蓝条之间绘制灰色缓冲 / 已下载条；`WatchDownloadChip` 在普通播放页顶栏（及极简全屏控件可见时）显示下载百分比与约缓存时间。新增 `--startup-resume-smoke`、`--minimal-chrome-smoke`、`--web-smoke`，并扩充 `--download-smoke` 记录观看时下载进度与截图。

- 0.34.0 网页解析提供方、规则包、远程选集与下载联动：`services/web_playback_resolver.dart` 现以 `MediaResolverProvider`（`id / name / version / defaultPriority / builtIn / filePath / supports / resolve`）组织；`WebPlaybackResolver` 负责 `_fetchPage`（HttpClient、Cookie 挑战、http/https 限制、4 MB 上限、响应体 25s 超时、网络异常 / 5xx 短暂重试）、`_sendRequest`（同源才带页面 Cookie、只允许 http/https）、60s `_cache` 与 `loadCatalog`（内置 `NinePlayDataProvider` / `PlayerConfigProvider` + `resolvers/*.json` 规则包）。`WebPlaybackRulePack` 校验并执行 `match`（hosts / pathRegex / htmlContains）与 `extract`（`htmlRegex` / `jsonScript` / `postJson`），可选 `episodes.htmlLinks`；规则状态（enabled / priority）写入规则目录 `.state.json`，`setProviderEnabled / setProviderPriority / importRulePack / removeRulePack / reloadCatalog` 均由设置页 `ui/web_resolver_dialog.dart` 调用；`LUMAREEL_RESOLVERS_DIR` 可覆盖目录。`WebPlaybackSource` 增加 `providerId / providerName / seriesTitle / episodes`；内置与规则提取均附带集数列表；`_loadRemoteEpisodes()` 在 `playRemoteUrl` / `_openRemoteItem` 后异步加载当前远程页选集，写入 `remoteEpisodes / remoteSeriesTitle` 并把 `_playQueue` 设为集数 URL 队列；`playRemoteEpisode()` 解析目标集后带着 `streamUrl` 调 `playRemoteUrl`；`importRemoteSeries()` 复用已有远程 `MediaItem` 并创建远程视频列表。`ui/player_page.dart` 的 `_PlayerSidePanel` 在远程选集模式下渲染 `_RemoteEpisodeSelector`（每页 100 集分页签、5 列序号网格、当前高亮并自动翻页）。解析交互：`ui/url_resolve_flow.dart` 的 `resolveUrlForPlayback()` 用 `controller.beginUrlResolve / endUrlResolve` 驱动 `AppShell` 标题栏下的 `_UrlResolveBar`，`YtDlpService.resolve` 后按结果弹窗：单集（播放）、多集（只播放当前集 / 导入并播放）、yt-dlp 列表（去下载页）、失败（关闭 / 重试）；`quick_open.dart` 与剪贴板建议卡片改用该流程。下载联动：控制器新增 `currentDownloadTask`（本地边下边看或当前远程 URL 的下载任务）；`WatchDownloadChip` 区分远程下载文案；`_startDownload()` 完成归档后调用 `_switchToDownloadedFileIfWatching()`，当播放器仍停留在同一远程 URL 时替换 `_playQueue` 对应项并以 `_openPathInternal(..., seedQueue: false, startAtMs: resumeMs)` 切到本地文件，保留播放状态 / A-B 区间，随后设置「已切换到本地文件」提示；下载页对暂不可播放的活动任务显示「完成后可播放 / 准备中」。`--resolve-flow-smoke` 自动驱动实际弹窗流程，`--resolver-rules-smoke` / `--download-remote-smoke` / 扩展后的 `--web-smoke` 分别覆盖规则包、下载切换与选集切换。

- 0.35.0 远程点击保护、刷新恢复、批量下载与剧集合并：`LumareelController._isCurrentRemoteSource()` 在 `error == null && currentRemoteStreamUrl` 存在且 URL 一致时判定“当前正常播放的远程源”；`_openPathInternal` 的远程分支、`playRemoteUrl()` 与 `playRemoteEpisode()` 先检查该条件，命中则只 `setSection(player)` 后返回，避免重复解析 / 重开导致缓冲丢失；`_openRemoteItem` 仍保留用于明确重开（F5、刷新、视频表面重挂、完成下载切换）。新增 `refreshCurrentRemote({automatic, resumeAtMs})`：保存位置 / 播放状态 / A-B 区间，调用 `WebPlaybackResolver.invalidate()` 后再经 `_openRemoteItem(..., resolveLabel:)` 重新解析；成功后等待 `_resumed && position > 0` 再恢复 A-B 并提示。`_errorSub` 对远程播放错误（跳过 `force-seekable`；若 500ms 后画面位置仍前进则视为非致命）与 `_handleCompleted()` 中远程流早于 `duration - 5s` 结束的情况触发自动刷新；每地址每分钟最多 2 次（`_remoteAutoRefreshTimes`），手动刷新失败后 2 秒内抑制自动重试。`reloadCurrentMedia()` 的远程分支改为走 `refreshCurrentRemote()`。下载侧：`showDownloadForCurrentRemote()` → `showDownloadForUrlFlow(resolvedStreamUrl:)` → `YtDlpService.resolveKnownStream()` 直接用当前流构造单选项格式（不再请求页面）；`showDownloadForUrlFlow` 的失败改为 `showUrlFlowErrorDialog` 持续错误框 + 重试，已有任务只提示、不切页；`DownloadTask` 新增 `resolvePage`（持久化，`download_tasks.resolve_page`，`user_version = 9`）与内存态 `resolvedAtMs`；`_startDownload()` 对 50 秒内新解析的 `resolvedUrl` 直接复用，过期 / 重启后 / 失败重试（`resumeDownload()` 将 failed 的 `resolvedAtMs` 置 0）才刷新；`resolvePage` 任务在 worker 开始时调用 `WebPlaybackResolver.resolve(task.url)` 懒解析，当前集可带当前流地址。批量下载：`enqueueRemoteEpisodes()` 按集号升序创建 `resolvePage = true` 任务（可选 `createdAtMs` 保证顺序，`silent` 抑制逐条提示），`ui/batch_download_dialog.dart` 提供范围选择与快捷按钮；`ui/player_page.dart` 远程选集标题行新增「批量下载」按钮与远程刷新按钮。剧集合并：`services/series_grouping.dart` 的 `parseEpisodeTitle()` 解析「剧名 + 第N集」；媒体库用 `libraryGroupSeries`（持久化设置）把本地 `seriesId` 或同标题前缀的 2+ 条折叠为 `_LibrarySeriesCard`，点击打开 `ui/library_series_dialog.dart` 按集号排序分集；下载页用 `_DownloadSeriesCard` 把同剧多集任务折叠为汇总卡并可展开原始 `_DownloadTaskCard`；两者都只改变呈现，不改动数据归属。

- 0.36.0 未下载远程合并、剧集详情与并发下载：媒体库 `_groupKey()` 在 `seriesId` 之后、标题解析之前增加「网页解析导入」视频列表成员判断（`list.description.startsWith('网页解析导入') && list.paths.contains(item.path)` → `import:<listId>`），`_groupTitle()` 优先使用列表标题；`parseEpisodeTitle()` 改为匹配标题中任意「第N集 / 第N话」（允许站点后缀）并清理标题前缀末尾分隔符；`playRemoteUrl()` 对导入列表中的远程条目不覆盖其结构化标题，`importRemoteSeries()` 复用已有列表时把被改写的标题恢复为 `剧集名 · 第N集`。`library_series_dialog.dart` 新增 `missingEpisodeNumbers()` 缺集摘要（最小–最大集号之间的空号按区间显示），标题改为「剧集详情」并按 `episodeNumber` / 标题集号排序；`lists_page.dart` 的 `_SeriesCard` 点击改为打开该详情弹窗，右侧播放按钮保留直接播放。并发下载：控制器用 `_downloadProcesses`（任务 id → Process）与 `_startingDownloadIds` 取代单进程字段，`_scheduleDownloads()` 按 `downloadConcurrency`（1–4）补充领取最早的 queued 任务；`_releaseDownloadStart()` / `_downloadStartAborted()` 处理解析阶段暂停、取消与退出，`pauseDownload` 只 kill 对应进程、`cancelDownload` 按任务移除或标取消，`shutdown` 遍历所有运行中进程置暂停并 kill；`YtDlpService.buildDownloadArgs()` 始终加 `--continue`，按 `watchable` 加 `--no-part`，`downloadFragments`（1–8）>1 时加 `--concurrent-fragments N`；设置页新增「下载并发」面板（`setDownloadConcurrency` / `setDownloadFragments`，持久化为 `downloadConcurrency` / `downloadFragments`）。普通 MP4 仍是单连接；HLS / DASH 仅并发分片。

- 0.37.0 规则说明、示例与导出：新增 `services/resolver_rule_examples.dart`，定义 3 个可复制的 `ResolverRuleExample` 模板（`example.html-regex`：htmlRegex + htmlLinks；`example.player-config`：player_aaaa 风格 jsonScript + 选集；`example.nine-play`：ninePlayData 风格 postJson），全部仅匹配演示域名并由单元测试校验可被 `WebPlaybackRulePack.fromJson` 解析。新增 `ui/resolver_guide_dialog.dart`，由 `web_resolver_dialog.dart` 的「说明与示例」按钮打开：展示四步流程、字段速查、内置与示例对应关系；每个模板支持 `Clipboard.setData` 复制与 `getSaveLocation` 保存为 `.json`。`WebPlaybackResolver.exportRulePack(id, targetPath)` 复制自定义规则文件（内置提供方抛出 `WebPlaybackException`，提示查看示例）；管理弹窗的自定义规则行新增导出按钮，内置行不显示。`batch_download_dialog.dart` 的 `showBatchDownloadDialog(concurrency:)` 与并发提示改为读取当前 `controller.downloadConcurrency`，修复设置为 2–4 时弹窗仍显示“同一时间只下载 1 个任务”的文案错误（worker 调度逻辑未变）。`--resolver-rules-smoke` 增加导出成功与内置导出拒绝断言，`--ui-shot resolver-guide` 用于说明弹窗截图。

- 0.37.1 首次从媒体库点击播放修复：根因是 `_openMedia()` 在 `player.open(play: autoplay)` 后将 `playing` 置为 `false`，依赖 mpv 异步 `playing` 事件再置 true；而启动时恢复媒体留下的 `_startupVideoWarmupPath` 会让首次从媒体库点击被恢复视频时触发 `_reopenCurrentForVideoSurface()`，若重开在异步事件前读取 `playing`，会以暂停状态重开。修复：`_openMedia()` 按请求设置 `playing = autoplay`（打开失败 catch 中重置 false）；`onVideoSurfaceMounted()` 增加 `firstSurfaceMount = _lastVideoSurfaceRevision == null`，当首次挂载且 `current != null` 时也触发 `_reopenCurrentForVideoSurface()`，与启动恢复 / 模式切换重挂共用同一恢复路径。新增 `--library-first-play-smoke`（隔离库放入两个本地样片，以 `--section library` 启动，分别模拟点击被恢复视频与另一个视频，校验首次点击即播放、位置推进与无错误）；`--queue-nav-smoke`、`--startup-resume-smoke`、`--minimal-chrome-smoke` 回归通过。

- 0.37.2 来源地址保留：`MediaItem` 增加 `sourceUrl`（`copyWith` / `toJson` / `fromJson`）；`LumareelDatabase` 的 `media` 表增加 `source_url TEXT`，启动时 `_ensureColumn` 迁移旧库并把 `user_version` 升到 10；`loadMedia` / `upsertMedia` 读写该列。控制器新增 `_sourceUrlForTask()`，在下载完成创建或更新本地媒体时从 `DownloadTask.url` 写入来源地址；`init()` 读取已完成下载任务后回填仍缺失 `sourceUrl` 的本地媒体。`player_page.dart` 的 `showVideoInfoDialog` / `_FileCard` 高度调到 600，本地媒体显示「路径」与 `_SourceAddressPanel`（「来源地址」，可选中、复制），远程媒体隐藏路径行并显示「远程地址」（当前远程源 URL）。`library_series_dialog.dart` 分集行增加来源主机显示与完整地址 Tooltip；`downloads_page.dart` 的 `_DownloadTaskCard` 显示来源主机并提供复制任务 URL 的链接按钮。
- 0.37.3 本地字幕免云端：新增 `services/subtitle_mode.dart` 定义 `subtitleOriginalOnly`、`defaultSubtitleTargetLanguage`、`effectiveSubtitleTargetLanguage` 与 `subtitleNeedsTranslation`；`SubtitleTask.targetLanguage` / `useTranslation` 改为可变，便于回退后落库。`StudioPage` 在无云端密钥时默认 `仅识别原文`、禁用其它翻译目标语言并说明本地 Whisper 与云端 API 的分工；`startSubtitleJob()`、`_runSubtitleTask()`、`retrySubtitleTask()` 在缺少云端翻译密钥但请求了翻译时改为仅识别原文并提示。测试新增 `subtitle_mode` 回退断言；`--subtitle-local-smoke` 以本地人声样片验证无云端环境可完成识别并挂载 SRT。
- 0.37.4 解析复用、右侧剧集合并与保存文件直达：
  - 表面恢复与返回播放：`_reopenCurrentForVideoSurface()` 的远程分支若 `currentRemoteStreamUrl` 非空，改为 `_openMedia(..., switchSection: false, streamUrl: 现有流)`，不再调用 `_openRemoteItem()` 重新解析（无流地址才回退）；`_openRemoteItem()` 仍是手动刷新 / 失败自动刷新 / 切集时的解析入口。新增 `_skipNextSurfaceRecovery` 与 `_returnToPlayerKeepingRemoteStream()`：`_openPathInternal` 远程当前分支、`playRemoteUrl()` 与 `playRemoteEpisode()` 检测到当前健康源时设置标记并切回播放页，`onVideoSurfaceMounted()` 消费标记并跳过同一次恢复（首次挂载除外，首次挂载会走复用现有流的恢复）；`playRemoteUrl()` 的当前源判断移到 `setSection` 之前，并新增公开 `isPlayingRemoteSource()` / `returnToCurrentPlayer()` 供快速打开流程与媒体库剧集详情使用。`resolveUrlForPlayback()` 若 URL 正是当前健康远程源则直接回到播放，不再进入解析。
  - 解析直链复用：`ResolvedInfo` 新增 `playUrl`。`YtDlpService.resolve()` 在 yt-dlp 单集解析成功后调用 `_directUrlWithYtDlp()` 预先准备直链（失败则留空），网页规则回退分支与 `resolveKnownStream()` 也填充 `playUrl`。`url_resolve_flow.dart` 单集弹窗与 `downloads_page.dart` 在线播放依次使用 `source?.streamUrl ?? info.playUrl ?? info.resolvedUrl`；播放页表面恢复复用当前流。手动刷新（`refreshCurrentRemote`）与播放失败自动刷新仍经 `_openRemoteItem` 重新解析。`--web-smoke` 增加 `LUMAREEL_WEB_LIBRARY_RETURN` 分支与 `--resolve-flow-smoke` 增加 `singleResolvingAfterTap` 轮询，验证返回不解析与解析后播放不再解析。
  - 右侧列表合并：共享分组函数集中到 `services/series_grouping.dart`：`MediaSeriesEntry`（item / group）、`mediaSeriesGroupKey()`（`seriesId` → 「网页解析导入」列表 → 标题解析）、`mediaSeriesGroupTitle()`、`hasGroupableMediaSeries()` 与 `buildGroupedMediaEntries()`（支持 `group` 与 `sortEpisodes`）；`library_page.dart` 的 `_groupKey` / `_groupTitle` / `_buildEntries` 改为调用共享实现。`player_page.dart` 新增 `_SidePanelPlaylist` + `_SidePanelSeriesHeader`：通用播放列表（当前不是单一本地剧集且不显示远程选集网格）按共享规则折叠为可展开剧集分组，保持队列原顺序（`sortEpisodes: false`），当前所在分组默认展开，其余默认折叠；当前剧集分集列表与远程集号网格路径不变。
  - 保存文件快捷入口：控制器增加 `noticeFilePath` / `noticeFileActionLabel`、`lastScreenshotPath`，`_setNotice()` 支持文件路径与动作标签并在清空时一并重置；`takeScreenshot()` / `exportClip()` 成功后分别调用带 `filePath` 的通知。新增 `openNoticeFile()`、`revealNoticeFile()`、`openSavedFile()`（视频进播放器，图片交系统查看器）与 `revealSavedFile()`（Windows `explorer.exe /select,`）。`player_page.dart` 的 `_MessageBanner` 支持可点击消息与操作按钮 / 文件夹图标；`player_tools.dart` 新增 `_SavedFileRow`，在「最近截图」「最近录制」中复用；`--saved-file-smoke` 验证通知字段、文件存在与最近截图保留。
  - 测试与截图：新增 `buildGroupedMediaEntries` 的 series / import / title 分组、组内顺序与关闭分组断言（共 81 项）；`--ui-shot` 新增 `player-queue`、`studio` 目标，配合 `video-info` / `downloads` 验证新界面。

- 0.37.5 片头片尾两点式相对时长与切回播放不刷新：
  - 片头片尾模型：`PlaybackSegments` 新增 `outroDurationMs`（片尾最后 N 秒；0 表示继续使用绝对 `outroStartMs` / `outroEndMs`）。`hasOutro` 覆盖时长模式与旧的绝对模式；`resolvedOutroStartMs(videoDurationMs)` / `resolvedOutroEndMs(videoDurationMs)` 按当前视频总时长解析片尾范围（时长模式返回 `max(0, total - N)` 到 `total`）；`outroEndMs == 0` 在绝对模式下表示“到视频结尾”。`_applyPlayerTools()` 用解析后的片尾起止与不超过总时长的片头终点判断跳过；`_inheritedSegmentsFrom()` 为继承设置做旧绝对值的时长适配（靠近原片尾的终点改按目标结尾，超过目标时长夹取），`segmentsFor()` 和 `_openMedia()` 均使用它。SQLite `media_segments.outro_duration_ms`（`user_version = 11`，`_ensureColumn` 迁移），`loadSegments` / `saveSegments` 读写该列。
  - 选点界面：新增 `ui/segments_timeline.dart` 的 `SegmentTimelinePicker`（头 / 尾两个可拖动手柄、片头 / 片尾色带、当前播放竖线、点击 / 拖动进度条 seek 回调、拖动时互不越界）；`segments_dialog.dart` 默认两点模式，字段为「片头时长」（从 00:00 起）与「片尾时长」（最后 N 秒），并保留「高级四点」切换与原有四段字段。保存两点模式时写入 `introStartMs = 0`、`introEndMs = 前 N 秒`、`outroDurationMs = 最后 N 秒`、`outroEndMs = 0`，并同步 `outroStartMs`；高级模式保存 `outroDurationMs = 0`，片尾终点等于总时长时存 0（to-end）；已有自定义片头起点或非片尾终点会自动进入高级模式。`--ui-shot segments` 默认种子改为两点相对时长，可用 `LUMAREEL_SEGMENTS_ADVANCED=1` 查看高级布局；新增 `--segments-skip-smoke` 真实验证前 2 秒 / 最后 3 秒跳过。
  - 切回 / 重复点击不刷新：新增 `_canKeepCurrentPlayback`（非临时、`error == null`、`!loading`，远程还需当前流地址）与 `_isCurrentLocalSource()`（`p.equals` 当前本地路径且健康）；`_returnToPlayerKeepingRemoteStream()` 更名为 `_returnToPlayerKeepingCurrentPlayback()` 并在当前远程 / 本地点击中复用；`_openPathInternal()` 在远程分支之后新增当前本地视频提前返回；`setSection()` 在从其它 tab 切回 `player`、当前健康且 `_lastVideoSurfaceRevision == videoSurfaceRevision` 时设置 `_skipNextSurfaceRecovery`；`onVideoSurfaceMounted()` 的跳过条件由“仅远程”改为 `!_firstSurfaceMount && _canKeepCurrentPlayback`，暂停状态也保留画面。首次启动挂载、模式切换与失败 / 手动刷新路径未改。`--same-playback-smoke` 验证本地播放 / 暂停 / 同一视频点击的 revision 不变与画面截图；`--web-smoke` 的 `LUMAREEL_WEB_LIBRARY_RETURN` 分支追加 tabs 切回验证与截图。
  - 小窗结束 / 睡眠状态：控制器新增 `playbackEnded` 与 `sleepPaused`。`_handleCompleted()` 在 `sleepAtEnd` 分支和最终自然结束分支置 `playbackEnded = true`（循环推进 / 部分下载续播 / 自动刷新提前返回时不置）；`_triggerSleep()` 置 `sleepPaused = true`；`_openMedia()`、`_replayCurrent()`、`togglePlay()` 的继续播放分支、`seekTo()` 清除两个标志。`ui/player_page.dart` 新增 `_PlaybackNoticeChip`（主播放器顶部提示条 + 重播 / 继续播放按钮）与 `_MiniPlaybackNotice`（迷你小窗深色遮罩，覆盖最后一帧，提供重播 / 继续播放与恢复主窗口），`MiniPlayerPage` 在 `playbackEnded || sleepPaused` 时显示遮罩；`AppShell` 仍保留顶部恢复按钮与底部控制栏。`--mini-end-smoke` 在迷你小窗实测自然播完、重播、1 秒睡眠定时暂停与继续播放，并截图确认遮罩。
  - 极简全屏遮罩：`_Stage.build` 把原常驻的上下可读性 `DecoratedBox` 提取为 `readabilityGradient`；当 `chromeVisible != null`（极简全屏）时包在 `ValueListenableBuilder<bool>` + `AnimatedOpacity(180ms)` 中，控件隐藏则整层淡出；普通播放页 `chromeVisible == null`，渐变与常驻控件一起保留。这样进度条 / 标题可读性与纯画面亮度不再矛盾。`--minimal-chrome-smoke` 的 `minimal_chrome_visible` / `minimal_chrome_hidden` 截图用于复核。
  - 字幕完成时序修正：`_runSubtitleTask` 的 `onStage` 忽略 pipeline 在返回前提前发出的 `SubtitleStage.completed`，等 `pipeline.run` 返回并写入 `originalPath / translatedPath / dualPath` 后再统一置 `completed`、落库、挂载与提示；避免 UI 或冒烟在文件路径尚未写入时看到“已完成但无字幕”。`--subtitle-local-smoke` 复验 `originalPathExists=true`、`subtitleAttached=true`。
  - 测试与版本：`test/core_test.dart` 共 83 项（新增相对片尾时长跨视频时长解析、旧 `media_segments` 迁移默认 `outro_duration_ms = 0`、`SegmentTimelinePicker` 双点拖动 / 边界夹取 / 点击跳转的 widget 测试）；主程序版本号 0.37.5+43。

- 0.37.6 主进度条片头片尾内联编辑与本地离线翻译：
  - 真实时间轴选点：控制器新增 `segmentEditing` 与草稿 `segmentDraftIntroEndMs` / `segmentDraftOutroDurationMs` / `segmentDraftSkipIntro` / `segmentDraftSkipOutro`，以及 `beginSegmentEditing({initial})`（暂停、从当前设置或弹窗草稿建立相对时长草稿）、`updateSegmentDraft()`（互不重叠夹取与跳过开关）、`commitSegmentEditing()`（保存为 `introStartMs=0`、片头时长、`outroDurationMs`、`outroEndMs=0` 的两点相对值）、`cancelSegmentEditing()`。`_applyPlayerTools()` 在 `segmentEditing` 时停用自动跳过，避免预览播放被旧设置打断；`_openMedia()` 清理编辑状态；`beginLoopEditing()` 会先结束内联片头尾编辑。
  - 播放页 UI：`_PlayerControls` 在 `segmentEditing` 时显示 `_SegmentInlineEditorBar` 与 `_SegmentInlineTimeline`（真实时间轴，不是弹窗里的简化条）。`_SegmentInlineTimeline` 渲染「头 / 尾」手柄、片头/片尾色带、播放线；悬停与拖动使用 `previewFrameAt` + `_HoverFramePreview` 显示真实帧缩略图，拖动同时 `seekTo` 真实播放器并暂停自动播放；预览浮层上移到内联条上方避免遮住按钮。`_SegmentInlineEditorBar` 提供片头前/片尾最后时长、跳过开关、精确时间…、取消、保存；「精确时间…」把草稿带入 `showSegmentsDialog(initial:)`。
  - 弹窗与入口：`showSegmentsDialog` 移除 `SegmentTimelinePicker` 静态进度条，仅保留精确时长/高级四点输入和「在进度条上选点」按钮；`beginSegmentsInline()` 可在非当前视频上先暂停打开再进入内联。播放页右键「片头片尾」、播放工具「在进度条上选点」、视频设置「片头与片尾」改为进入内联；旧 `ui/segments_timeline.dart` 和对应 widget 测试删除。`--segments-inline-smoke` 用合成 PointerDown/Move/Up 验证手柄拖动、悬停帧预览与保存。
  - 本地翻译服务：新增 `services/local_translation.dart`。`discoverLocalTranslationAssets()` 依次检查 `LUMAREEL_LLAMA_SERVER` / `LUMAREEL_LLAMA_MODEL`、Lumareel `tools/`、`%LOCALAPPDATA%/Programs/Transub Player/data/advanced-llm` 等路径，优先 `translategemma` GGUF（4B Q4 优先）；`LocalLlamaServer` 在空闲本地端口启动 `llama-server -m <model> --host 127.0.0.1 --port <port> -c 4096 -ngl <99/40/20/0> -a hymt`（TranslateGemma 追加 `--no-jinja --chat-template gemma`），轮询 `/v1/models` 健康检查，失败逐级降 ngl，`stop()` 结束子进程。它只复用本机已安装运行时/模型，不下载、不打包、不复制 Transub 代码。
  - Provider 与控制器：`OpenAiCompatibleTranslationProvider` 增加 `local` 模式：无 API Key 即可用、跳过 Authorization 头、每批最多 20 行 / 1800 字符、逐批调用并合并；新增 `cleanTranslationContent()`（移除 think 块与 markdown 围栏）与 `parseTranslatedBatch()`（严格解析 JSON 数组并校验数量）。控制器新增 `_localLlamaServer`、`localTranslationAssets`、`localTranslationEnabled`（默认 true）、`localTranslationReady`、`translationReady`、`translationEngineLabel`、`_ensureLocalTranslator()`、`testLocalTranslationConnection()`、`setLocalTranslationEnabled()`；`init()` 自动探测资产，`shutdown()` 停止由本应用启动的 llama-server；`startSubtitleJob()` / `_runSubtitleTask()` / `retrySubtitleTask()` 改用 `translationReady` 并在本地模式调用 `_ensureLocalTranslator()`，失败给出明确错误；本地资产缺失且云端未启用时仍回退仅识别原文。
  - 界面：设置页顶部新增本地翻译面板（启用开关、资产状态/路径/来源、测试、重新检测），云端面板标为备用；字幕工坊按 `translationReady` 启用目标语言，本地就绪时默认简体中文；`--ui-shot` 新增 `translation-settings`，`--subtitle-local-translate-smoke` 验证真实离线翻译，`--subtitle-local-smoke` 在关闭本地翻译的库验证原文回退。
  - 测试与版本：`test/core_test.dart` 共 84 项（新增本地 provider 无 Key 可用性、思维块 / markdown 清理与 JSON 数组解析测试）；主程序版本号 0.37.6+44。

- 0.37.7 本地翻译一键安装、三态循环、字幕筛选与字幕定位修复：
  - 安装器：新增 `services/local_translation_installer.dart`。`installLocalTranslationBundle({onProgress, isCancelled, installRoot})` 下载 llama.cpp b12921 Vulkan x64 运行时 zip 与 TranslateGemma 4B Q4_K_M GGUF（默认 Hugging Face，失败回退 hf-mirror.com），运行时解压到 `<root>/runtime/`，模型写到 `<root>/models/`；使用 `.partial` 临时文件、取消异常 `LocalTranslationInstallCanceled`、最小体积校验，测试覆盖 `LUMAREEL_LOCAL_LLM_INSTALL_ROOT` / `LUMAREEL_LOCAL_LLM_RUNTIME_URL` / `LUMAREEL_LOCAL_LLM_MODEL_URL` / `LUMAREEL_LOCAL_LLM_ALLOW_SMALL`。默认根目录 `<tools>/local-translate`（与 Whisper DLL 隔离）；`local_translation.dart` 的发现顺序加入安装根与 `LUMAREEL_LOCAL_LLM_INSTALL_ROOT`，`LUMAREEL_LOCAL_LLM_IGNORE_EXTERNAL=1` 时跳过外部运行时（模拟干净机器）。控制器新增 `localInstallRunning` / `localInstallStage` / `localInstallPercent` / `localInstallError`、`installLocalTranslation()` 与 `cancelLocalTranslationInstall()`；设置页显示「一键安装本地翻译（约 2.5 GB）」/「暂不安装」、进度条与取消按钮，成功后自动启用并保存。
  - 三态循环：新增 `services/playback_loop_mode.dart`（`PlaybackLoopMode.off/list/single` 与 `next` / `label` / `shortLabel` / `description` / `cycleTooltip`）。控制器 `loopMode` 默认 `off`；`loopPlaylist` 变为兼容 getter（仅列表循环为 true），保留 `setLoopPlaylist` / `toggleLoopPlaylist`，新增 `setLoopMode` / `cycleLoopMode`；`_handleCompleted()` 按 single 重播当前 → list 自动下一项 / 回绕 → off 停在结尾处理；手动队列 `playlistAdvanceOrder` / `playlistPreviousOrder` 仅列表循环回绕；读取旧库时以 `loopMode` 为准（缺失则为 off），保存 `loopMode` 并继续写兼容 `loopPlaylist` / `autoNext`。播放页底栏与右键菜单、迷你小窗、剧集抽屉、设置页统一三态显示与说明。
  - 字幕工坊：`StudioPage` 的视频选择改为 `_MediaFilterSelector`（`DropdownMenu<String>`，`enableFilter` / `enableSearch` / `requestFocusOnTap`，条目显示 `片名 · 文件名`），初始化与用户选择同步 `controller.studioSelectedPath`；控制器新增 `openStudioForMedia()`（拒绝远程 / 临时条目，设置预选并切到字幕工坊）。播放页字幕弹窗、非当前视频字幕弹窗与视频设置的字幕摘要新增「生成字幕」入口。
  - 字幕布局与渲染：新增 `services/subtitle_layout.dart`：`subtitlePositionLayoutVersion = 2`、`defaultSubtitlePosition = 0`、`loadSubtitlePosition()` 将旧默认 20 迁移到 0 并保留其它显式值、`subtitleVideoTopInset()` 按 `BoxFit.contain` 计算画面黑边、`subtitleBottomOffset()` 计算字幕底部偏移（扣除黑边、仅在控制栏 / 编辑条遮住画面时抬升、0–100 线性到顶部保留区）。新增 `ui/subtitle_overlay.dart`：`SubtitleOverlay` 内容定高、白字 + `PaintingStyle.stroke` 圆角黑色描边 + 柔和投影、无背景底板，双语副行约 68% 字号。控制器订阅 `player.stream.width/height` 提供 `videoAspectRatio`，保存 `subtitlePositionVersion`。`_Stage` 与 `MiniPlayerPage` 使用 `subtitleBottomOffset`、`ValueListenableBuilder(chromeVisible)` 和 `AnimatedPadding`；移除了旧 `_SubtitleOverlay` 的 `Center`（它导致滑块实际调“中心”、默认浮在画面中部，并随台词行数变化上下跳动）。
  - 本地翻译容错：`OpenAiCompatibleTranslationProvider` 本地批次降为 8 行 / 900 字符；`_translateBatch` 在整批解析失败时递归二分成更小批次（depth ≤ 4），仍失败则逐行调用 `_translateSingleLine`；`_requestTranslation` 统一处理 HTTP 错误、超时（本地 240 秒）与 OpenAI Chat Completions 响应解析；`parseTranslatedBatch` 兼容对象包裹数组、`think` 块与 markdown 围栏；新增 `cleanSingleTranslation()` 清理单行译文的前缀与多余引号。
  - 验证与版本：`flutter analyze` 0；`test/core_test.dart` 共 90 项（新增三态循环 1 项、字幕布局 5 项：迁移 / 黑边内缩 / 线性与底部锚定 / 控件遮挡抬升 / 组件不同行数底边固定，并扩充本地翻译解析断言）；新增 `--local-translation-install-smoke`、`--loop-mode-smoke`、`--ui-shot tools` 与 `--mini-end-smoke` 的 `LUMAREEL_SHOT_PATH_MINI` / `LUMAREEL_SHOT_PATH_MINI_CLEAN` 截图入口；最终构建通过 `--local-translation-install-smoke`、`--loop-mode-smoke`、`--subtitle-local-translate-smoke`、`--subtitle-local-smoke`、`--segments-inline-smoke`、`--queue-nav-smoke`、`--minimal-chrome-smoke`、`--mini-end-smoke` 与 `--ui-shot studio/player/tools`；主程序版本号 0.37.7+45。

- 0.37.8 字幕错开排队、脏字幕清理、私人场景优化与长文件名省略：
  - 双线调度：控制器把原来的 `_subtitleWorking` 拆为 `_subtitleRecognizing` 与 `_subtitleTranslating`，`_scheduleSubtitleJobs()` 同时填充识别槽和翻译槽；识别槽取最早的 `queued` 任务，翻译槽取最早的 `waitingTranslation` 任务。识别 worker 完成 ffmpeg 抽音 + Whisper + 原文 SRT 后，有翻译需求的任务进入 `waitingTranslation` 并释放识别槽，因此翻译当前任务时下一条任务会开始抽音 / 识别；仅原文任务在识别完成后直接 `exporting → completed`，不等待翻译槽。翻译槽始终最多 1 条，避免同时启动两个 llama-server 请求；翻译顺序按 `createdAt` FIFO。任务 ID 改为 `st-<ms>-<seq>` 避免同一毫秒创建冲突；`SubtitleStage` 新增 `waitingTranslation`，UI 显示「待翻译」与时钟图标，队列头提示「识别 / 翻译错开排队」。
  - 管线拆分与复用：`SubtitlePipeline` 拆为 `recognize(videoPath)`（抽音 → ASR → 写出清洗后的原文 SRT，返回 `SubtitleRecognitionResult`）与 `translateAndExport(recognition, videoPath)`（翻译 → 清洗译文 → 翻译替换 / 术语 remap → 导出译文 / 双语 SRT）；`run()` 仍保留完整序列供单任务调用 / 旧测试使用。控制器 `_recognizedSubtasks` 缓存识别结果；`loadRecognizedSubtitle()` 在重试、翻译 worker 取任务或应用重启后从已写出的原文 SRT 恢复，跳过 Whisper。本地翻译启动在识别期间由 `_prewarmLocalTranslator()` 预热（与抽音 / ASR 重叠；`LocalLlamaServer.ensureReady()` 自带并发去重）。`_completeSubtitleTask()` / `_failSubtitleTask()` 统一写库、挂载字幕与失败状态；翻译失败保留原文路径与缓存以便重试。
  - 脏字幕过滤：新增 `services/subtitle_filter.dart`，提供 `cleanSubtitleText()`、`filterSubtitleSegments()`、`filterSubtitleCues()`、`applySubtitleTermRemaps()`、`subtitleTranslationGuidance()`。基础清理移除 `[]/()/（）/【】/［］/{}` 注释、`>>/＞＞` 说话人标记、`♪♫♬♩🎵🎶` 音符，丢弃清理后无字母 / 数字 / CJK 的行及整行已知环境音短语（`MUSIC`、`BLANK_AUDIO`、`无音频`、`静音` 等），同时保留普通对白标点；清洗后的原文在 `recognize()` 写入，翻译输入与译文输出再次清洗；`loadSubtitleFile()` / `findSidecarSubtitle()` 接受当前 profile，对已有 / 导入 SRT 在内存中应用基础清理与 strip / drop / noise（不改写源文件）。
  - 私人场景优化配置：新增 `services/subtitle_profile_store.dart`。`loadSubtitleProfileCatalog()` 读取 `<app support>/subtitle_profiles/*.json`（`LUMAREEL_SUBTITLE_PROFILES_DIR` 覆盖，测试用临时目录），始终返回内置 `builtin.default`「默认清理」，再按文件名排序加载用户配置；自动创建目录、`README.txt` 与 `example-profile.json.example`。`SubtitleOptimizationProfile` 支持 `stripPatterns` / `dropPatterns`（RegExp）、`noisePhrases`、`sourceReplacements` / `translationReplacements`（`pattern` / `replacement` / 可选 `caseSensitive`）、`promptSuffix` 与 `glossary`（`source` / `target` / `aliases`）。无效 JSON、重复 id、`builtin.` 保留前缀、非法正则、类型错误会跳过该配置并记录到 `issues`；不执行任何代码。控制器新增 `subtitleProfiles` / `subtitleProfileId` / `subtitleProfileIssues` / `activeSubtitleProfile`、`setSubtitleProfile()`（保存并重新加载当前字幕）、`reloadSubtitleProfiles()`、`openSubtitleProfileFolder()`；设置持久化键 `subtitleProfile`。
  - Provider 与 prompt / glossary：`TranslationProvider.translate()` 新增可选 `promptSuffix`；`OpenAiCompatibleTranslationProvider` 的 `translate → _translateBatch → _translateSingleLine → _requestTranslation` 全程透传并追加到 system prompt。`subtitleTranslationGuidance()` 把 profile 的 `promptSuffix` 与 glossary 编译成单段紧凑的 `翻译要求：… 术语：…`——真机探针表明冗长多行英文说明会被本地 TranslateGemma 在逐行回退时回显，紧凑单段形式不泄漏；同时译文在清洗后经 `applySubtitleTermRemaps()` 做原文触发的别名 / 原文术语替换（ASCII 词按整词边界、CJK 按子串匹配），作为确定性兜底。
  - 长文件名省略：`subtitle_dialog.dart` 的已加载文件名标签改为 `_SubtitleTrackTag`（`Tooltip` 完整名称 + `Flexible` + 单行省略）；`player_page.dart` 的 `_GlassChip` 新增 `truncate` 选项（`Flexible` + 省略），顶部「字幕 · 文件名」胶囊用 `Flexible` 包裹，避免超长字幕名覆盖状态胶囊或弹窗按钮。
  - 验证与版本：`flutter analyze` 0；`test/core_test.dart` 共 94 项（新增双阶段管线识别 / 翻译拆分与原文复用 1 项、字幕过滤 2 项、私人 JSON 配置与规则 1 项；覆盖 strip / drop / noise / 原文与译文替换 / promptSuffix / glossary 原文触发 / 无效规则跳过）。`--subtitle-pipeline-smoke`（3 个语音样片，预热本地模型并启用 `private.scene`）：`overlapSeen=true`、`waitingTranslationSeen=true`、`twoTranslationsAtOnce=false`、3/3 完成，任务阶段约 27.4 秒（未预热同 3 任务约 57.5 秒）；原文替换 / 译文替换 / glossary 生效且无提示词回显。`--ui-shot subtitle-dialog` 验证长文件名省略与旧 SRT 过滤（6 条中保留 2 条）；`--ui-shot studio` 验证优化配置行；`--subtitle-local-translate-smoke` 与 `--subtitle-local-smoke` 回归通过。主程序版本号 0.37.8+46。

- 0.37.9 分阶段私人 JSON 配置与按文件名自动匹配：
  - JSON schema v2：保持「一个场景一个 JSON」，新增 `match.filenameKeywords` / `match.priority` 与 `stages.recognize` / `stages.translate` / `stages.postTranslate` 三阶段分组。`_parseProfile()` 先读阶段映射（字段缺失时回退到顶层 v1 扁平字段），再解析各阶段规则：recognize 对应 `stripPatterns` / `dropPatterns` / `noisePhrases` / `sourceReplacements`，translate 对应 `promptSuffix` / `glossary`，postTranslate 对应 `translationReplacements`；`version` 接受 1 / 2。目录 README.txt 与 example-profile.json.example 更新为 v2 示例；同一场景的阶段仍写在同一文件，避免跨文件顺序 / 合并问题。
  - 自动场景匹配：`SubtitleOptimizationProfile` 新增 `filenameKeywords`（小写）与 `priority`；新增纯函数 `matchSubtitleProfileByFilename(profiles, mediaPath)`：对媒体 basename 小写做关键词包含匹配，忽略内置配置与无关键词配置，多条命中取 priority 最大者，同优先级按 catalog 顺序（JSON 文件名排序）先到先得，未命中返回 null。控制器新增 `subtitleProfileAutoId = 'auto'`、`_subtitleProfileById()`、`subtitleProfileForPath(mediaPath)`；`subtitleProfileId` 默认改为 auto，读取旧设置时若保存了具体 profile id 则维持手选，启动 / 刷新时若手选 id 已不存在则回退 auto。`activeSubtitleProfile` 在 auto 模式下按当前媒体解析；`_loadSubtitleFor()`、`importSubtitleFor()`、识别 / 翻译 pipeline 与 `loadRecognizedSubtitle()` 均使用 `subtitleProfileForPath()` 解析各自媒体路径，防止切换当前视频导致错配或跨任务使用错误规则。
  - 界面：字幕工坊「优化配置」下拉新增「自动匹配场景（按文件名）」，按当前所选视频显示「自动匹配为 …」或「未命中文件名关键词，使用默认清理」；手动选具体配置仍优先。`--ui-shot studio` 可分别截取命中与未命中说明。
  - 测试与版本：`test/core_test.dart` 仍为 94 项（扩展私人配置测试，增加 v2 分阶段 / match 解析、v1 顶层关键词兼容、v2 规则生效、`matchSubtitleProfileByFilename` 命中 / 未命中 / 优先级验证）；`--subtitle-pipeline-smoke`（DB `subtitleProfile=auto`、v2 配置关键词 `pipeline_`）显示 `subtitleProfileSelection=auto`、`subtitleProfile=private.scene`、`overlapSeen=true`、3/3 完成、阶段耗时约 20.4 秒；`--subtitle-local-translate-smoke` / `--subtitle-local-smoke` / `--ui-shot subtitle-dialog` / `--ui-shot studio` 通过；主程序版本号 0.37.9+47。

- 0.37.10 字幕工作台、任务模型快照、翻译引擎快切与配置管理：
  - 任务模型快照：`SubtitleTask` 新增 `asrModel` / `translatorModel` / `optimizationProfile`；`lumareel_database.dart` 为 `subtitle_tasks` 增加 `asr_model` / `translator_model` / `optimization_profile` 列并将 `PRAGMA user_version` 提升到 12（旧库由 `_ensureColumn` 自动迁移）。`startSubtitleJob()` 写入计划模型与匹配配置；`_runSubtitleRecognition()` 记录实际 Whisper 模型并更新优化配置；`_runSubtitleTranslation()` 在解析出翻译器后写入实际本地 GGUF 或云端 `model（host）`，仅原文任务写「仅识别原文」；`_completeSubtitleTask()` / `_failSubtitleTask()` 保留快照。设置页 / 任务卡不依赖当前全局配置回显历史模型。
  - 引擎快切：控制器已有 `localTranslationEnabled` / `setLocalTranslationEnabled()`（本地开启时只走 `_ensureLocalTranslator()`，关闭时才走 `cloudTranslator`；关闭时停止本应用启动的 llama-server）。字幕工坊新增「翻译引擎：本地模型 / 云端 API」按钮组，按 `localTranslationAssets != null` 与 `cloudTranslationReady` 决定可用性并给出费用 / 配置提示；设置页开关文案同步说明也可在字幕工坊切换。
  - Studio 工作台：顶部说明收敛为当前识别 / 翻译模型与费用；优化配置行改为“自动匹配 / 手动结果 + 管理优化配置”；队列头新增 `clearCompletedSubtitleTasks()` 的「清理已完成」（只删任务记录，不删 SRT）；`_TaskCard` 增加 `_TaskMetaChip` 显示识别模型、翻译模型、优化配置快照，长文本悬停可看完整内容。
  - 配置管理弹窗：新增 `ui/subtitle_profile_dialog.dart`，`showSubtitleProfileDialog()` 列出自动匹配 / 默认清理 / 私人配置卡片（关键词、优先级、阶段规则数量），提供使用、导入（`importSubtitleProfile()` 校验后复制到配置目录，拒绝重复 id / 同名文件）、导出（`exportSubtitleProfile()` 原样复制用户 JSON，内置配置拒绝）、删除（`removeSubtitleProfile()` 删除 JSON，需确认）、刷新、打开目录；`showSubtitleProfileGuideDialog()` 展示阶段字段与 `subtitleProfileExampleTemplate`，支持复制 JSON / 保存示例为 JSON / 打开配置目录。字幕工坊与设置页均有入口。
  - 测试与版本：`flutter analyze` 0；`test/core_test.dart` 共 95 项（新增私人配置导入 / 导出 / 删除与重复拦截测试 1 项；任务表回读补充模型 / 配置字段断言）。`--subtitle-pipeline-smoke` 验证任务快照：`firstAsrModel=本地 Whisper · ggml-tiny.bin`、`firstTranslatorModel=本地 · translategemma-4b-it-Q4_K_M.gguf`、`firstOptimizationProfile=私人测试场景`，`overlapSeen=true`、3/3 完成（约 19.9 秒）；`--ui-shot studio / subtitle-profiles / subtitle-profile-guide` 校验界面；`--subtitle-local-translate-smoke`（约 8 秒）通过；主程序版本号 0.37.10+48。

- 0.37.11 云端识别（OpenAI 兼容 ASR）与识别 / 翻译双引擎切换：
  - Provider：`providers.dart` 新增 `OpenAiCompatibleAsrProvider`（`id=openai-asr`、`isLocal=false`）。`transcribe()` 读取音频字节（上限 25 MB），向 `{normalizeOpenAiBaseUrl(baseUrl)}/audio/transcriptions` 发送 `multipart/form-data`：`model`、`response_format`、`file`（按扩展名设置 audio/mpeg 或 audio/wav），携带 `Authorization: Bearer`（API Key 为空时不发）。先请求 `verbose_json`，用 `_parseCloudAsrBody()` 解析 `segments[].start/end/text`（秒转毫秒），兼容 `data` / `result` / `transcription` 包裹与纯 SRT 文本；若返回 400 / 415 / 422 或缺少时间戳则改用 `srt` 重试；对 401 / 403 / 404 / 5xx、缺少时间戳、空分段、超限、网络/超时给出明确中文错误。
  - 音频路径：`SubtitlePipeline.recognize()` 根据 `recognizer.isLocal` 决定抽音格式——本地 Whisper 仍用 16 kHz 单声道 WAV；云端 ASR 用 16 kHz 单声道 32 kbps MP3（`libmp3lame`），使常见时长低于 25 MB 上限；临时文件仍在结束时删除。识别 worker 根据 `localAsrEnabled` 选择 `cloudAsr` 或 `WhisperCppAsrProvider`，并把实际模型写入 `SubtitleTask.asrModel`。
  - 配置与界面：控制器新增 `localAsrEnabled`、`cloudAsrBaseUrl`（空 = 复用 `cloudBaseUrl`）、`cloudAsrModel`（默认 `whisper-1`）、`effectiveCloudAsrBaseUrl`、`cloudAsrReady`、`cloudAsr`、`setLocalAsrEnabled()`；`saveCloudConfig()` 增加可选 `asrBaseUrl` / `asrModel` 并保存设置键；`startSubtitleJob()` 记录计划 ASR 模型；识别 worker 实际开始时更新。设置页「云端翻译与识别（OpenAI 兼容）」新增 ASR Base URL / 模型字段；字幕工坊顶部新增「识别引擎：本地 Whisper / 云端 ASR」按钮（与翻译引擎并列），按本地 Whisper 是否可用 / `cloudAsrReady` 决定启用与提示；默认 `localAsrEnabled=true`，只有切到云端才会上传音频并计费。
  - 测试与版本：`test/core_test.dart` 共 98 项（新增云端 ASR provider 2 项：真实回环 HTTP multipart + verbose_json 解析、verbose_json 被拒后 srt 回退；新增流水线云端 MP3 抽音测试 1 项；其余 95 项回归）。最终构建用本地 mock ASR server + 隔离 APPDATA + 环境变量测试 Key 复验 `--subtitle-pipeline-smoke`：3 次 `/v1/audio/transcriptions` 请求，multipart 含 `audio.mp3` / `mock-whisper` / `verbose_json`，`firstAsrModel=云端 ASR · mock-whisper（127.0.0.1）`、本地翻译模型、3/3 完成、`overlapSeen=true`、`twoTranslationsAtOnce=false`；本地 ASR 回归 3/3 完成且 `firstAsrModel=本地 Whisper · ggml-tiny.bin`；`--ui-shot studio` 校验双引擎行；未调用真实云端 / 未使用真实 Key。主程序版本号 0.37.11+49。

## 2. 能力提供方（Provider）与可选组件包（Pack）

用户已确认的方向：字幕/语音识别、大模型、下载等能力可以**选择性安装或替换**，但不要把所有东西都做成不受控的任意代码插件。

### 2.1 分层

| 层 | 内容 | 状态 |
| --- | --- | --- |
| 核心 | 播放（libmpv）、媒体库、列表、进度、字幕渲染、任务调度、SQLite | 内置，保持稳定 |
| 能力提供方 | 语音识别、翻译、链接解析 / 下载、后续可能的字幕源 | 语音识别 / 翻译已有 `AsrProvider` / `TranslationProvider` 与本地 / 云端适配器；网页解析 0.34.0 已落地 `MediaResolverProvider` + 内置 + JSON 规则包；下载仍由核心统一协调 yt-dlp |
| 组件包 | 模型、运行时（ffmpeg、whisper.cpp、llama.cpp、加速库）、词库 | 清单驱动，安装 / 校验 / 卸载 / 替换 |
| 外部代码插件（后期） | 第三方进程实现的 Provider | 尚未实现；计划为 JSON-RPC 子进程，受控安装，默认不自动启用 |

### 2.2 接口草案

```dart
// 解析视频链接与可用格式
abstract class MediaResolver {
  String get id;
  Future<ResolvedMedia> resolve(String url);
}

// 下载任务（或由核心统一包装 yt-dlp）
abstract class DownloadProvider {
  String get id;
  Future<DownloadHandle> start(DownloadRequest request);
}

// 语音识别：输入音频，输出带时间戳的片段
abstract class AsrProvider {
  String get id;
  Future<TranscriptResult> transcribe(TranscribeRequest request);
}

// 翻译：输入字幕片段与上下文，输出译文片段
abstract class TranslationProvider {
  String get id;
  Future<TranslationResult> translate(TranslationRequest request);
}
```

每个任务保存自己的 Provider 选择；支持失败回退、重试、取消。云端 Provider 的 API 密钥由核心持有（系统钥匙串），不直接交给外部插件进程。

> 0.34.0 已落地的网页解析接口为 `MediaResolverProvider`（见 `services/web_playback_resolver.dart`）：内置提供方以 Dart 实现，第三方扩展以 JSON 规则包声明匹配与提取（`htmlRegex` / `jsonScript` / `postJson`、可选 `htmlLinks` 选集），不加载外部代码；规则 schema、启用状态、优先级、安全边界与示例见 [RESOLVER_RULES.md](RESOLVER_RULES.md)。上述 `MediaResolver` / `DownloadProvider` 仍是后续接口的规划草案。

### 2.3 组件包 manifest 草案

```json
{
  "id": "whisper-turbo",
  "type": "model",
  "version": "1.0.0",
  "platforms": ["windows-x64", "macos-arm64"],
  "sizeBytes": 1600000000,
  "sha256": "<checksum>",
  "license": "MIT",
  "provider": "asr.whisper.local",
  "minAppVersion": "0.2.0"
}
```

安装器负责下载、SHA 校验、解压、记录安装位置、卸载与版本回滚；缺包时在任务处给出明确的安装引导。

### 2.4 为什么暂不做「任意插件商店」

- Flutter Release 是 AOT 编译，无法安全热加载任意 Dart 代码；
- 第三方进程拥有与用户相同的文件/网络/录屏权限，需要签名、权限说明、来源校验与隔离；
- 外部插件 API 兼容与支持成本高，且会拖慢核心播放体验。

因此分阶段：

1. **现在**：Provider 接口 + 内置本地/云端适配器 + 组件包 manifest / 校验 / 安装管理；
2. **随后**：外部进程 Provider 协议（JSON-RPC over stdio / 本地 IPC）+ 一个官方示例；
3. **以后**：可选目录 / 社区插件 / 沙箱与签名体系。

## 3. 下一阶段需要改动的点

- 将外部进程 Provider 协议（JSON-RPC over stdio / 本地 IPC）与一个官方示例落地；声明式规则包继续作为不需要执行代码的轻量扩展方式，并把规则包导入 / 更新纳入来源、版本、签名 / 校验管理。
- 继续完善 `ProviderRegistry` 与 `PackManager`，优先用 manifest 安装本地模型 / 运行时，而非捆绑进基础安装包。
- 视需要将 `LumareelController` 中的播放 / 下载 / 解析流程拆分为更小的服务（如 `PlaybackSession`），降低控制器体积。
- 远程导入的视频列表后续可增加分页 / 搜索与批量维护；下载 Provider 接口尚未抽象，仍由核心统一调度 yt-dlp。
- 为 `windows/CMakeLists.txt` 的安装前缀兼容代码保留注释；后续升级 Flutter 时可以再验证是否仍需要。

## 4. 已知技术注意点

- Windows 无边框窗口使用 `window_manager` 的兼容 API（`legacy.dart`），因为它能稳定处理拖拽 / 最大化；后续可迁移到 nativeapi 新接口。
- 首次构建在 CMake 3.30 + Flutter 3.50 组合下可能把安装前缀默认成 `C:/Program Files/<app>`，已在 `windows/CMakeLists.txt` 里增加兜底修复。
- media_kit 首次构建会下载 libmpv 与 ANGLE：网络不稳定时 CMake 里的 `file(DOWNLOAD)` 没有重试；如失败可手动把 `ANGLE.7z` / `mpv-dev-*.7z` 放到 `build/windows/x64/` 并校验 MD5。
- 下载队列自 0.36.0 起支持 1–4 个并发任务（`_downloadProcesses` / `downloadConcurrency`）；退出时遍历运行中任务置暂停并终止进程，活动任务在下次启动显示为暂停；播放位置每 3 秒及暂停时写入 SQLite。下载任务为 SQLite 持久队列，网页解析直链与 yt-dlp 视频列表均已接入，下载完成若仍停留在同一远程 URL 会自动切到本地并保留来源地址；yt-dlp 与 ffmpeg 下载失败时会在任务卡片显示 stderr 摘要。
