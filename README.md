# Lumareel

> **本地优先的桌面视频播放器** — 中文界面，Windows 优先，macOS 同步兼容。

<img src="docs/screenshots/icon.png" width="72" alt="Lumareel 图标" />

Lumareel 是一个基于 Flutter 的桌面视频播放器：媒体、进度与字幕留在你的电脑上；字幕识别、翻译、下载与云端能力都作为可选的「能力提供方 / 组件包」接入，由你决定安装与使用。

## 界面预览

![播放页：视频优先，右侧「选集」栏显示名称、信息按钮与剧集/播放列表](docs/screenshots/player.png)

![字幕轨道弹窗：轨道列表、导入、显示与样式入口](docs/screenshots/subtitle_dialog.png)

![视频信息弹窗](docs/screenshots/video_info.png)

![剧集目录抽屉](docs/screenshots/series_directory.png)

![设置页：柔和浅蓝主题、中性炭黑配色、Noto Sans SC 字体与工具就绪状态](docs/screenshots/settings.png)

![字幕工坊：低饱和状态色，仅主操作保留浅蓝强调](docs/screenshots/studio.png)

![播放工具：字幕延迟/字号/位置/描边与书签](docs/screenshots/tools_dialog.png)

![书签与时间标记面板](docs/screenshots/bookmarks_dialog.png)

![系统托盘隐藏图标面板中的 Lumareel 图标](docs/screenshots/tray_overflow.png)

![迷你置顶小窗](docs/screenshots/mini_player.png)

![迷你小窗：鼠标离开后控制层自动隐藏，保持纯画面与字幕](docs/screenshots/mini_player_clean.png)

![手动剧集分组弹窗：来自不同位置的视频可归入同一剧集](docs/screenshots/series_membership.png)

![媒体库：搜索、筛选、排序与卡片悬停放大](docs/screenshots/library.png)

![播放画面右键快捷菜单](docs/screenshots/context_menu.png)

![工具与模型管理](docs/screenshots/tool_manager.png)

![A-B 循环步骤条与时间轴区间标记](docs/screenshots/ab_loop.png)

![A-B 时间轴内联调整：直接拖动 A / B 标记，画面与帧预览实时跟随](docs/screenshots/ab_editor.png)

![长按画面 2.0× 快进](docs/screenshots/long_press_speed.png)

![时间轴悬停帧预览](docs/screenshots/hover_preview.png)

![简体中文安装向导：欢迎页](docs/screenshots/installer_welcome.png)

## 当前进度

- [x] 完整功能方案与自查清单 — [docs/PRODUCT_PLAN.md](docs/PRODUCT_PLAN.md)
- [x] 可交互 HTML 设计原型 — [design/prototype/index.html](design/prototype/index.html)
- [x] Flutter 工程（Windows + macOS 运行器）
- [x] **第一阶段竖切片（Windows Release 已构建并实测）**
  - 打开本地视频，支持 MP4 / MKV / WebM / MOV 等（由 libmpv 解码）
  - 播放 / 暂停、±10 秒、进度拖动、倍速、音量与静音
  - SRT 自动查找同目录字幕（`视频名.srt`、`.zh.srt`、`.dual.srt`），手动导入 / 替换
  - 字幕叠加显示、字幕列表与点击跳转
  - 本地媒体库，记录时长、播放位置与字幕
  - 播放进度自动保存；退出重开自动停在上次位置
  - 自绘无边框标题栏、中文界面、深色电影感设计
- [x] **第二阶段（Windows Release 已构建并实测）**
  - SQLite 持久化（媒体、设置、视频列表、剧集、多列表归属）
  - 视频列表：新建、导入本地 M3U / JSON、删除、播放全部、移除条目
  - 「加入视频列表」选择器：当前视频可同时属于多个列表，也支持取消归属
  - 剧集：按文件名（`S01E01` / `第3集` / `EP03`）自动识别并归组
  - 剧集抽屉：显示集数、观看进度、点击切集、自动连播开关
  - 自动连播：当前集结束后按队列/剧集播放下一集；关闭时停在当前集并给出手动「下一集」按钮
- [x] **第三阶段（Windows Release 已构建并实测）**
  - 粘贴视频链接 → 本机 yt-dlp 解析标题、上传者、格式列表
  - 格式选择弹框：最佳画质（必要时自动合并音视频）与单文件清晰度
  - 持久下载队列：进度、速度、ETA、已下载/总量；暂停 / 继续 / 取消 / 移除 / 清空已完成
  - 下载完成后自动加入媒体库；保存到「下载 / Lumareel」
  - 下载任务写入 SQLite；应用重启后未完成任务变为已暂停，可继续
  - 命令行辅助：`lumareel.exe --download <url>`（解析并加入最佳格式）
- [x] **第四阶段（Windows Release 已构建并实测）**
  - 格式弹框新增「在线播放」：yt-dlp 解析直链后由播放器直接流式播放（不进入媒体库）
  - URL 视频列表识别：解析到 playlist 时弹出确认框，可勾选条目并批量加入下载队列
  - 命令行辅助：`lumareel.exe --play <url>`（解析单视频并直接在线播放）
- [x] **第五阶段（字幕工坊基础）**
  - Studio 页面：选择媒体、目标语言，一键创建异步字幕任务
  - Provider 接口：`AsrProvider`（本地 whisper.cpp 适配器）、`TranslationProvider`（仅原文 / OpenAI 兼容云端翻译）
  - 流水线：ffmpeg 抽音 → 识别 → 翻译 → 导出 `*.lumareel.srt` / `*.lumareel.zh.srt` / `*.lumareel.dual.srt`
  - 任务持久化到 SQLite；阶段进度（抽音/识别/翻译/导出）、失败原因、重试、移除、完成后在播放器加载
  - 自动把生成的字幕挂到对应媒体并立即显示
  - **真实本地识别已验证**：本机从源码构建 whisper.cpp（whisper-cli.exe + DLL）并从 hf-mirror 下载 `ggml-tiny.bin`；`--transcribe <video>` 通过 Studio 控制器真实识别并生成 `*.lumareel.srt`，写回媒体字幕路径
  - 字幕工坊采用低饱和配色：进行中暖砂、完成鼠尾草绿、失败柔珊瑚、排队中性灰；仅主操作保留强调色
- [x] **第六阶段（播放工具）**
  - 播放页右下「工具」面板：截图当前帧、片头片尾设置、A-B 循环
  - 截图通过 ffmpeg 截取当前播放位置，PNG 保存到「文档 / Lumareel / Screenshots」
  - 片头片尾按媒体持久化到 SQLite；可自动跳过片头/片尾；用当前播放时间填入
  - A-B 循环：设 A 点 / 设 B 点 / 清除；0.27.0 起可在播放时间轴上直接拖动 A / B 标记调整；循环优先于自动跳过
- [x] **第七阶段（剪贴板与快速打开）**
  - 应用运行时监听剪贴板：检测到新的 http/https 链接，在右下角弹出「检测到视频链接」卡片
  - 点击「在线播放」直接解析并播放；「忽略」后不重复提示；12 秒自动收起
  - 标题栏「快速打开」按钮 / `Ctrl+Shift+Space` 打开输入弹窗，支持从剪贴板粘贴
  - 剪贴板文字中提取首个 URL；只在本机识别，不保存剪贴板内容
- [x] **第八阶段（极简全屏与设置）**
  - 极简无边框模式：隐藏标题栏/侧栏/页头/下方卡片，画面铺满窗口；退出按钮与 `Esc` 返回
  - 播放器控制栏新增极简全屏按钮；进入时窗口切全屏
  - 设置页新增真实的「剪贴板视频链接监听」与「自动连播」开关，并持久化
- [x] **第十阶段（悬停帧预览）**
  - 播放页进度条自绘时间轴：悬停显示对应时间帧预览，支持点击跳转与拖动进度
  - 预览由 ffmpeg 按需抓取 240px 宽 JPEG（`-ss <秒> -frames:v 1 -vf scale=240:-2`），缓存到应用数据目录 `previews/<hash>/frame_<秒>.jpg`
  - 悬停 90ms 防抖、内存帧缓存、加载中 / 无预览占位、鼠标移出自动收起
- [x] **第十一阶段（录制片段）**
  - 工具面板新增「录制片段」：从当前播放位置录到停止位置，MP4 保留音频，GIF 无音频
  - 可选「烧录当前字幕」（MP4 / GIF 均支持 libass 烧录），格式与开关持久化
  - 标题栏与极简模式右上角全局 REC 红点计时 + 停止按钮；录制中切页仍可见
  - 保存到「文档 / Lumareel / Recordings」；工具面板可打开录制文件夹
  - 快捷键：`R` 开始/停止录制，`S` 截图，`B` 极简全屏，`L` 剧集（播放页及极简模式生效）
  - 命令行验收：`lumareel.exe --record-clip <video> <startSec> <endSec> [--gif] [--burn]`
- [x] **第十二阶段（界面重构、设置页与打包）**
  - 配色改为中性炭黑 / 深灰，去掉墨绿底；侧栏选中态改为中性底 + 细指示条，强调色只保留在主操作与少量强调
  - 引入内置 Noto Sans SC 三档字重（OFL），整体上调 201 处字号并提高次级文字对比度
  - 设置页重做：真实开关（字幕叠加 / 自动加载同目录字幕 / 继续上次位置 / 自动连播 / 剪贴板监听）、截图包含字幕、录制默认格式与字幕烧录、工具就绪状态、快捷键总览与关于信息
  - 播放与窗口拖动优化：播放头改用 `playheadTick` 局部刷新、视频控件缓存、标题栏/极简模式/播放页只在需要处监听；拖动窗口期间暂停界面通知，拖动结束恢复；时间轴拖动状态收进控制条并抑制拖动抽帧
  - 修复播放页重复字幕：关闭 mpv 原生字幕渲染，只保留可控的 Flutter 字幕层并上移到控制条上方
  - 新 Lumareel 应用图标（Windows 多尺寸 ICO + macOS 图标集），更新 Windows 文件描述与版权信息（保留旧 CompanyName/ProductName 以兼容已有数据与工具目录）
  - 新增 `tool/package_windows.ps1`、`tool/install_windows.ps1`、`THIRD_PARTY_NOTICES.md` 与便携版说明，产出一个 Windows x64 便携 ZIP
- [x] **第十三阶段（书签与字幕样式）**
  - 书签 / 时间标记：在工具面板或独立「书签与时间标记」面板中添加、编辑备注、删除、跳转；SQLite 新表 `bookmarks` 按媒体保存，删除媒体时级联清理
  - 按 `M` 在当前播放位置快速添加书签；备注留空时自动使用当前字幕文本；时间轴上以暖砂色小竖线标记
  - 字幕显示：延迟 `-30s ~ +30s`（±0.1s 按钮与 `[` / `]` 快捷键）、字号 `16–44px`、垂直位置（按舞台高度自适应的靠下/居中/靠上滑块）、描边开关；滑块实时预览，松手/按钮操作后持久化
  - 工具面板改为可滚动限高，新增「字幕显示」「书签」分区；快捷键新增 `M` 添加书签、`K` 书签面板、`T` 播放工具面板，设置页快捷键总览同步更新
- [x] **第十四阶段（系统托盘与窗口行为）**
  - 接入 `tray_manager`：运行期间显示 Lumareel 自己的托盘图标（`assets/icon/tray_icon.png`，写入应用数据目录后加载），左键恢复/聚焦窗口，右键菜单包含「显示 Lumareel / 播放·暂停 / 退出 Lumareel」
  - 设置页新增「窗口与托盘」卡片：最小化到托盘（默认开启）、关闭时最小化到托盘（默认关闭），状态标签显示托盘是否启用
  - 点击最小化时按设置隐藏到托盘或最小化到任务栏；关闭按钮在启用“关闭时最小化到托盘”时隐藏窗口而不退出，只能从托盘菜单退出
  - 托盘提示随窗口隐藏/恢复切换；退出/销毁时移除监听并释放托盘图标
  - 新增 `--tray-smoke` 自动化钩子验证托盘就绪、最小化隐藏、恢复显示、关闭到托盘与从托盘退出
- [x] **第十五阶段（睡眠定时与迷你置顶小窗）**
  - 睡眠定时：工具面板新增「睡眠定时」，支持 15 / 30 / 60 / 90 分钟与「当前视频播完」；到点自动暂停，标题栏显示倒计时并点击即可取消；选择“播完暂停”时结束当前视频后不自动连播
  - 迷你置顶小窗：播放控制栏新增画中画图标与 `P` 快捷键；切换为 440×280 置顶小窗，使用紧凑页面（标题栏/拖拽移动、字幕、后退 10s、播放暂停、前进 10s、时间、字幕开关）
  - 退出迷你小窗恢复原窗口大小、位置、置顶状态与最小尺寸；支持 Esc / P / 双击或右上角按钮恢复；录制与睡眠状态在小窗内同样可见
  - 自动化钩子：`--mini-smoke` 验证 `1440x900 → 440x280 置顶 → 恢复 1440x900 取消置顶`；`--mini` 打开迷你界面供截图；`--sleep-smoke` 验证定时到点真实暂停
- [x] **第十六阶段（音轨切换与逐帧步进）**
  - 音轨：监听 media_kit `tracks/track` 流，工具面板新增「音轨」分区列出全部音轨（标题 / 语言 / 编码）；点击即时切换并高亮当前音轨；覆盖常见语言代码（英语、中文、日语、韩语等）
  - 逐帧与精确跳转：`-1 帧` / `+1 帧`、`-0.1 秒` / `+0.1 秒` 按钮与 `,` / `.` 快捷键；逐帧前自动暂停，通过 mpv `container-fps` 获取帧率后精确 seek ±1 帧（不可用时回退 30fps / 33ms），避免 mpv `frame-back-step` 位置不回退的问题
  - 自动化钩子：`--audio-smoke` 在双音轨样片上确认真实切换；`--frame-smoke` 验证逐帧自动暂停与位置往返 `2877 → 2909 → 2875ms`
  - 新增多音轨测试样片 `build/demo/demo_multi_audio.mp4`（英语 / 中文两条 AAC 音轨，构建产物目录，不进入仓库）
- [x] **第十七阶段（云端翻译配置与安全存储）**
  - 设置页新增「云端翻译（OpenAI 兼容）」卡片：API Key（可切换显示/隐藏）、Base URL、模型、保存配置、测试连接、清除密钥与配置来源标签
  - API Key 通过 Windows DPAPI 按当前用户加密保存到 `%APPDATA%\com.lumareel\lumareel\secrets\lumareel_openai_api_key.bin`，不写入 SQLite；macOS 计划使用 Keychain CLI；未保存密钥时自动回退 `LUMAREEL_OPENAI_API_KEY` 环境变量
  - Base URL 与模型写入本地设置；`normalizeOpenAiBaseUrl` / `effectiveOpenAiModel` 统一默认值与边界
  - 「测试连接」发送最小 Chat Completions 请求验证地址、密钥与模型，失败显示 HTTP 状态或连接原因
  - 字幕工坊与后台翻译任务改为使用控制器中的持久化配置（`cloudTranslator`），状态标签同步显示云端是否已配置
  - `--cloud-smoke` 验证：保存后可从安全存储读回、密钥文件不是明文、SQLite 不含密钥、无效地址连接测试失败、清除后恢复未配置
- [x] **第十八阶段（Windows 安装程序）**
  - 新增 Inno Setup 6 脚本 `tool/lumareel_installer.iss`，`tool/package_windows.ps1` 自动调用本机 `ISCC.exe` 生成标准安装程序 `dist\Lumareel-<version>-windows-x64-setup.exe`
  - 安装程序：默认按当前用户安装到 `%LOCALAPPDATA%\Programs\Lumareel`，创建开始菜单快捷方式、可选桌面快捷方式、安装后启动项，使用 Lumareel 图标、版本信息与标准卸载项
  - 卸载保留 `%APPDATA%\com.lumareel\lumareel` 用户数据（媒体库、设置、密钥）以及截图/录制/下载文件
  - 真实验证：静默安装 exit 0 → 安装文件/开始菜单快捷方式/卸载注册表项/版本信息核对 → 安装版应用 `--tray-smoke` 通过 → 静默卸载 exit 0 → 安装目录/快捷方式/注册表清理、用户数据库保留
- [x] **第十九阶段（文件关联与签名准备）**
  - 安装程序新增可选任务「Add Lumareel to the Open with menu for common video files」：注册 `Applications\lumareel.exe`（SupportedTypes 9 种格式）、`Lumareel.VideoFile` ProgID 与对应扩展名的 `OpenWithProgids`
  - 不修改用户当前默认播放器（实测 `.mp4` 默认值保持 `TransubPlayer.mp4` 不变）；用户可在右键「打开方式」中选择 Lumareel；卸载时移除全部应用/ProgID/OpenWith 注册项
  - 新增 `tool/sign_windows.ps1`：可选 Authenticode 签名脚本，支持证书指纹或 PFX + 密码、SHA256 时间戳，默认签 Release exe 与 `dist\Lumareel-*-setup.exe`（仓库不包含证书）
  - 真实验证：9 个扩展名 `OpenWithProgids` 全部写入、默认关联未被修改、安装/卸载后注册表干净
- [x] **第二十阶段（媒体库搜索、筛选与排序）**
  - 媒体库新增搜索框：按标题或文件名匹配，忽略大小写，支持多个空格分隔关键词同时匹配
  - 筛选：字幕状态（全部 / 有字幕 / 无字幕）、观看状态（观看中 / 未开始）、时长区间（全部时长 / <10 分钟 / 10–60 分钟 / >60 分钟）
  - 排序：最近播放、最近添加、标题 A–Z、时长（长→短）、观看进度；筛选与排序写入本地设置跨重启保留，搜索词在本次会话内保留
  - 无匹配结果时显示空状态与「清除搜索与筛选」；筛选/排序变化时海报配色保持稳定（基于媒体原顺序）
  - 纯函数 `filterAndSortLibrary()` 与 4 项筛选/排序测试
- [x] **第二十一阶段（鼠标交互与右键菜单）**
  - 播放画面单击暂停/播放、双击进入/退出极简全屏
  - 右键画面弹出快捷菜单：播放/暂停、截图、开始/停止录制、添加书签、书签面板、设置/调整 A-B 点（时间轴内联拖动）、清除 A-B 循环、播放工具、剧集列表（有剧集时）、极简全屏、迷你小窗、快捷键与设置
  - 画面滚轮调节音量：每个离散滚轮事件约 ±5%，触控板小增量累积后按 5% 步进，限制在 0–100% 并提示当前音量；`volumeAfterNotch()` 纯函数与测试
  - 设置页「工具与快捷键」补充鼠标操作说明；工具菜单与弹窗沿用现有控制器方法，不重复实现逻辑
- [x] **第二十二阶段（应用内工具与模型管理）**
  - 设置页「工具与快捷键」新增「管理工具」入口；独立管理面板显示 yt-dlp、ffmpeg + ffprobe、Whisper tiny 模型、Whisper 本地运行时的安装状态、占用空间与路径
  - 支持在应用内下载 / 重新下载 / 删除 yt-dlp、ffmpeg、Whisper tiny 模型：显示字节进度与百分比、可取消；后台单任务，完成后自动刷新状态
  - SHA-256 校验：yt-dlp 读取 GitHub `SHA2-256SUMS`，ffmpeg 读取 gyan.dev 官方 `.sha256` 并校验 zip，Whisper tiny 模型按固定哈希校验；校验失败自动丢弃临时文件
  - 下载源：yt-dlp（GitHub）、ffmpeg essentials（gyan.dev）、Whisper tiny（hf-mirror）；whisper-cli.exe + DLL 需从源码构建或手动放置，面板提供「打开工具目录」
  - 纯函数与测试：`parseSha256FromSums()`、`sha256File()`、`formatToolBytes()`
  - `--tools-smoke` 真实应用验证：备份并删除本地模型 → 应用内从 hf-mirror 重新下载（74 MB）→ SHA-256 校验通过 → 状态恢复
- [x] **第二十三阶段（macOS 兼容性收口）**
  - 补齐 `macos/Podfile`（platform 12.0，与 Xcode 工程部署目标一致）
  - Debug/Release entitlements 关闭 App Sandbox（保留网络客户端与 Debug JIT/VM 服务权限），以支持外部 ffmpeg / yt-dlp / whisper-cli 子进程、任意媒体路径与 Keychain CLI
  - `Info.plist` 增加显示名、视频分类、高分屏与 9 种视频扩展名的文档类型（Viewer / Alternate，不抢占默认播放器）
  - `AppDelegate.swift` + `MainFlutterWindow.swift` + Dart `MethodChannel("lumareel/open_files")`：Finder / `open -a Lumareel <file>` 打开文件转发到 `controller.openPath()`，启动前事件排队
  - `main.dart` 当时在 Windows 调用 `setAsFrameless()`（0.24.0 起改为仅隐藏标题栏并保留 DWM 合成框，见第二十七阶段）；`ffmpegPath()` 增加 PATH 回退；Whisper 本地运行时发现同时支持 `whisper-cli` / `whisper` / `main`（无 `.exe`）与 Windows 名称
  - 新增 [docs/MACOS.md](docs/MACOS.md)：构建步骤、外部工具、Keychain、签名/公证参考与 Mac 实机验收清单
- [x] **第二十四阶段（A-B 步骤条与长按倍速）**
  - 设置 A 点后，播放控制条时间轴上方出现内联 A-B 步骤条：`A 时间` / `在此设 B 点`（或 `B 时间`）/ 操作提示 / `清除`；无需回到工具面板
  - 时间轴显示 A 点（浅蓝）与 B 点（鼠尾草）竖线，以及 A-B 区间高亮底色；字幕位置在步骤条出现时自动上移避让
  - 长按播放画面 2.0× 快进，松开或取消手势自动恢复原速度（不写入设置）；画面顶部显示「2.0× 快进中」；迷你小窗同样支持
  - 设置页鼠标提示与 Windows 说明同步更新
- [x] **第二十五阶段（简体中文安装向导与发布收尾）**
  - 安装向导接入 Inno Setup 官方简体中文语言文件 `packaging/ChineseSimplified.isl`，保留英文作为后备；按 Windows 显示语言自动选择，也可用 `/LANG=chinese` / `/LANG=english` 覆盖
  - 任务页说明、文件关联任务与“附加任务”分组本地化；中文安装模式选择、欢迎页、目标位置、附加任务页与退出确认均已实机截图验证；以 `/LANG=english` 验证了英文模式选择、欢迎页与附加任务页
  - A-B 循环补齐真实鼠标验收：A=00:05 / B=00:09 时位置在区间内回跳（07→05→08），点击步骤条「清除」后步骤条消失并继续播放到 00:12 / 00:14
  - 补充真实鼠标验收：滚轮音量、单击暂停/恢复、双击极简全屏 + Esc 恢复、时间轴悬停帧预览
  - 更新验证记录与限制说明，版本 0.22.0+22，重新构建安装程序、便携 ZIP 与演示媒体包
- [x] **第二十六阶段（浅蓝主题与交互打磨）**
  - 全站强调色从高饱和青柠替换为柔和的腾讯浅蓝：标题栏/迷你窗 logo、主按钮、页面小标题、滑块、开关、进度条、选中态与高亮统一换色；重绘应用图标、macOS 图标集与 Windows ICO
  - 重做托盘图标：蓝底白色播放的简化高对比图形，16–20px 下清晰可辨；托盘缓存改为每次启动从内置资源覆盖，修复旧图标长期残留的问题
  - 窗口拖动改为“按下即开始原生拖动”：去掉 Flutter 拖动手势阈值和延迟；窗口移动期间持续冻结播放头与整页通知，停止后统一刷新；修复慢速拖动中可能中途恢复刷新的问题
  - 所有可点击控件使用明确手型光标（主按钮、侧栏、筛选、排序、媒体卡片、关闭按钮、开关等）；媒体库卡片悬停时轻微放大、蓝色描边与阴影增强、出现播放浮层与移除按钮
  - 修复音量静音/恢复：静音不改变音量值，再次点击恢复静音前音量；实测 80% → 静音 → 80%，SQLite 始终保持 0.8
  - 刷新 README 主要截图（播放、设置、媒体库、字幕工坊、工具、书签、A-B、长按、悬停预览、托盘、迷你窗、安装向导）
- [x] **第二十七阶段（修复拖动时视频/界面闪断）**
  - 进一步定位到根因：Windows 上调用 `setAsFrameless()` 强制剥离 DWM 合成框后，拖动窗口期间视频纹理层在部分帧丢失/不同步（对运行中应用的 30fps 桌面复制录屏统计：199 帧中 19 帧视频层消失，仅剩 UI），表现为拖动时不断“刷新/闪断”
  - 修复：不再调用 `setAsFrameless()`，只通过 `TitleBarStyle.hidden` 隐藏系统标题栏，保留 Windows DWM 合成框；自定义标题栏、按下即拖动、双击最大化/还原、迷你小窗恢复按钮保持不变
  - 验证：0.24.0 标题栏 45 步慢速拖动窗口坐标与光标逐帧 1:1 同步，单击不位移，双击最大化到 `(-11,-11,3851,2099)` 再双击还原；托盘、迷你小窗、睡眠定时、双音轨、逐帧、云端密钥冒烟通过；Whisper 模型重下本轮遇到 hf-mirror HTTP 429 限流，已有模型备份恢复且 SHA-256 一致（前序轮次已真实验证下载成功）
  - 版本 0.24.0+24，重新打包安装程序、便携 ZIP 与安装版升级验证
- [x] **第二十八阶段（播放页重构与音量/跳转修复）**
  - 播放页改为腾讯式布局：视频舞台 + 可开合右侧「选集」栏（默认打开，底部「选集」按钮与侧栏关闭按钮切换）；侧栏顶部显示当前剧集/视频名称与「信息」按钮，下方为剧集选集或当前视频列表/媒体库播放列表，并提供「全部剧集 / 剧集目录」入口
  - 移除常驻页头（重复的“正在播放”标题、「导入字幕」「打开本地视频」按钮）以及底部「字幕轨道 / 当前文件」两张大卡片；视频舞台铺满左侧区域，字幕直接叠加在画面上
  - 侧栏移除常驻「本地优先」与「本地媒体库」统计卡；保留工作区导航、「当前播放」卡与设置
  - 底部控制栏只保留必要控制（播放/进度/音量/字幕/播放工具/选集/倍速/迷你/极简）；「视频下面的按钮」精简为图标并新增「选集」开关
  - 「字幕」弹窗：字幕轨道列表、点击句跳转、显示/隐藏、导入或替换 SRT、字幕样式与延迟设置入口
  - 「视频信息」弹窗：时长、上次位置、字幕、所属视频列表与文件路径；由右侧栏顶部信息按钮或右键菜单按需打开
  - 剧集目录：右侧栏有「全部剧集 / 剧集目录」入口，抽屉列出所有剧集与分集（可直接点击播放；无剧集时显示命名提示）；右键菜单与 `L` 快捷键也可打开
  - **修复音量**：media_kit 的 `setVolume` 使用 0–100 标度，应用内部 0–1 之前直接传入导致最大只有 1% 音量（几乎无声）；新增 `playerVolumeFromNormalized()` 映射并统一用于初始化、音量调节与静音恢复；`--volume-smoke` 验证播放器实际音量：80% → 80.0，静音 → 0.0，恢复 → 80.0
  - **修复剪贴板/快速打开跳转**：点击「在线播放」或开始解析链接时立即切换到播放页并显示解析提示，不再停留在原页面；播放列表型链接仍跳转下载页
  - 右键菜单新增「字幕轨道与样式」「视频信息」「剧集目录」「打开本地视频」；新增 `Ctrl+O` / `Cmd+O` 打开本地视频
  - 版本 0.25.0+25；真实鼠标验证右侧栏开合、剧集目录空态/有剧集、点击分集播放、字幕弹窗、视频信息弹窗与按钮入口，并重新截图；新增第 41 项单元测试
- [x] **第二十九阶段（小窗自动隐藏、URL 下载、手动剧集与 A-B 滑块）**
  - 字幕弹窗顶部操作按钮改为固定靠右（标题标签占据剩余宽度）
  - 迷你小窗：鼠标离开 2 秒后自动隐藏标题栏与控制层（无操作 3 秒后同样隐藏），保持纯画面 + 字幕；鼠标移入或移动时重新显示。新增可拖动进度条与时间、音量图标 + 滑块（支持滚轮调节音量），字幕在控制层显示时自动上移避让
  - 在线播放（复制 URL 播放）时，右侧选集栏、底部控制栏与右键菜单显示「下载当前视频」；记录原始网页 URL，点击后调用 yt-dlp 解析并在格式弹窗中选择下载，无需再次复制链接
  - 手动剧集分组：媒体库卡片悬停新增「加入视频列表」「加入剧集 / 剧集分组」按钮；右键菜单同步新增；「加入剧集」弹窗支持新建剧集或选择已有剧集、指定集数顺序、移出剧集；来自不同位置/文件名的视频可手动归为同一剧集
  - A-B 点设置：右键「设置 A-B 点…」、工具面板「拖动设置」与步骤条「调整」打开双滑块弹窗，直接拖动 A/B 两个滑块并「确定应用」，支持 A/B=当前位置、清除与范围校验（0.27.0 起改为播放页时间轴内联拖动，见第三十阶段）
  - 代码与文档命名保持通用，不包含任何特定领域字样；整理 `docs/PRODUCT_PLAN.md` 措辞
  - 版本 0.26.0+26；41 项测试与 volume-smoke 通过；真实鼠标验证迷你小窗自动隐藏/显示、进度拖动、音量滑块、字幕弹窗按钮右对齐、剧集分组弹窗与媒体库悬停按钮
- [x] **第三十阶段（A-B 点时间轴内联拖动）**
  - 去掉独立的 A-B 滑块弹窗；右键「设置 A-B 点…」、工具面板「时间轴调整」、步骤条「拖动调整」都会直接进入播放页内的 A-B 调整状态
  - 时间轴直接出现 A / B 两个可拖动标记与区间高亮：拖动时视频画面实时跳到对应位置，并显示该帧预览与精确到 0.1 秒的 A/B 时间；A / B 之间保持至少 0.3 秒间隔并限制在视频时长内
  - 调整条显示 A → B 与区间长度，提供「A = 当前」「B = 当前」「取消」（恢复原设置）「完成」（确认并开启循环）；进入调整时暂停播放，完成后若播放位置在区间外会自动跳到 A 点
  - 调整期间仍可点击时间轴定位播放位置；右键菜单显示「完成 A-B 调整」；旧的双滑块弹窗文件已移除
  - 新增 `services/loop_range.dart`（默认区间与 A/B 夹取纯函数）与 `ui/loop_timeline.dart`（可拖动 A / B 手柄组件）；新增循环区间单元/组件测试，测试总数 47
  - 验证：`flutter analyze` 0 问题；47 项测试通过；`--loop-smoke` 在真实播放器验证进入编辑、默认区间、A/B 夹取、完成/取消、区间外跳到 A、播放到 B 回跳 A；应用内截图确认内联调整条与时间轴手柄布局（未占用前台鼠标）
- [ ] 能力提供方 / 可选组件包与云端 ASR
- [ ] 代码签名、最终许可证确认与 macOS 实机验证/打包

## 快速开始

环境要求：

- Flutter 3.50.4+（Dart 3.14.4+）
- Visual Studio 2022 Build Tools，带「使用 C++ 的桌面开发」组件
- Windows 10/11 SDK（本机验证：10.0.22621.0）

```powershell
flutter pub get
flutter run -d windows
flutter build windows --release
```

本机 Flutter 安装在 `C:\Users\14545\flutter`，已加入用户 PATH。

Release 产物在 `build\windows\x64\runner\Release\lumareel.exe`。也可以把视频路径作为参数启动：

```powershell
.\build\windows\x64\runner\Release\lumareel.exe "D:\videos\demo.mp4"
```

### 打包 Windows（安装程序 + 便携版）

```powershell
# 构建 Release + 暂存目录 + Inno Setup 安装程序 + 便携 ZIP
pwsh -File tool\package_windows.ps1
# 复用已有 Release 构建（仍会重新生成安装程序与 ZIP）
pwsh -File tool\package_windows.ps1 -SkipBuild
# 只生成暂存目录和安装程序 / 只生成暂存目录和 ZIP
pwsh -File tool\package_windows.ps1 -SkipBuild -NoZip
pwsh -File tool\package_windows.ps1 -SkipBuild -NoInstaller
```

输出：

- 暂存目录：`build\package\Lumareel-0.27.0-windows-x64\`
- 安装程序：`dist\Lumareel-0.27.0-windows-x64-setup.exe`
- 便携压缩包：`dist\Lumareel-0.27.0-windows-x64-portable.zip`
- 演示媒体（随发布另附的测试样片）：`dist\Lumareel-demo-media.zip`（15 秒彩条测试片段 + 字幕 + 双音轨样片）

生成安装程序需要本机有 Inno Setup 6（`ISCC.exe` 在 PATH 中，或默认位于 `%LOCALAPPDATA%\Programs\Inno Setup 6` / `Program Files (x86)\Inno Setup 6`）；找不到时只跳过安装程序并给出警告，仍会生成便携 ZIP。安装程序默认按当前用户安装、卸载保留用户数据；安装向导提供简体中文与英文界面，按 Windows 显示语言自动选择（中文系统默认中文，其他系统回退英文，也可用 `/LANG=english` / `/LANG=chinese` 指定）。便携包默认不包含 ffmpeg / yt-dlp / whisper.cpp / 模型（见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)）；压缩包内提供 `tool\fetch_tools.ps1` 与 `Install-Lumareel.ps1`。个人便携备份可用 `-IncludeTools` 把本机 `tools\` 一起打进包。

### 当前本机数据位置

```text
%APPDATA%\com.lumareel\lumareel\lumareel.sqlite  # 媒体、视频列表、剧集、设置
%APPDATA%\com.lumareel\lumareel\tools\           # ffmpeg / yt-dlp / whisper.cpp / 模型
%APPDATA%\com.lumareel\lumareel\icons\           # 托盘图标缓存（tray_icon.png）
%APPDATA%\com.lumareel\lumareel\secrets\         # DPAPI 加密后的云端 API Key
文档\Lumareel\Screenshots\                       # 截图
文档\Lumareel\Recordings\                        # 录制片段
```

第一阶段的 JSON 存储已迁移到 SQLite；数据库访问集中在 `LumareelDatabase`。

## 测试与检查

```powershell
flutter analyze
flutter test
```

当前 47 项测试覆盖 SRT 解析、剧集文件名识别、SQLite 媒体/剧集/多列表/下载任务/字幕任务/片头片尾/书签、数据库重开、yt-dlp 格式/进度解析、剪贴板 URL 提取、字幕格式化、字幕延迟计算与格式化、睡眠定时剩余时间格式化、音轨显示名格式化、云端 Base URL/模型归一化与 Provider 就绪检查、媒体库多关键词搜索/状态筛选/时长筛选/5 种排序、滚轮音量换算与 media_kit 音量标度映射、A-B 循环默认区间与 A/B 夹取、十分之一秒时间戳格式化、时间轴 A/B 手柄拖动组件、工具校验文件解析/SHA-256/大小格式化、真实 ffmpeg 字幕流水线，以及录制参数构建与真实 MP4 / GIF / 字幕烧录导出。

Windows 实机已验证：`--tray-smoke`、`--mini-smoke`、`--sleep-smoke`、`--audio-smoke`、`--frame-smoke`、`--cloud-smoke`、`--tools-smoke`、`--record-clip` 与真实本地 Whisper 识别；真实鼠标/键盘事件覆盖右键菜单、A-B 循环（含回跳与清除）、长按 2×、滚轮音量、单击暂停/恢复、双击极简全屏、悬停帧预览；0.23.0 追加验证标题栏拖动（45 步慢速拖动窗口位置与光标 1:1 同步）、单击标题栏不位移、双击最大化/还原、迷你小窗拖动与恢复按钮、静音恢复原音量、手型光标与媒体库卡片悬停；0.24.0 修复拖动掉帧根因；0.25.0 验证播放页右侧选集栏开合、剧集目录（空态/有剧集/点击分集播放）、字幕弹窗、视频信息弹窗，`--volume-smoke` 验证播放器实际音量为 80.0 / 静音 0.0 / 恢复 80.0；安装程序完成静默安装/卸载、升级验证与中英文向导截图检查。0.26.0 验证小窗自动隐藏与进度/音量调整、下载当前视频、手动剧集分组等；0.27.0 用 `--loop-smoke` 与组件测试验证 A-B 时间轴内联拖动、取消恢复与回跳，构建版本 0.27.0+27。

## 当前限制与未验证项

- 在线视频列表目前是「勾选后加入下载队列」，自动创建本地剧集 / 视频列表尚未接入；能力提供方组件包市场与云端 ASR 尚未接入。
- 解析/下载依赖本机 `yt-dlp.exe`，高画质自动合并依赖 `ffmpeg.exe`。可通过设置页「管理工具」或 `tool\fetch_tools.ps1` 安装到 `%APPDATA%\com.lumareel\lumareel\tools\`，或加入 PATH。
- 本地字幕识别需要 `whisper-cli.exe`（whisper.cpp，连同 whisper.dll / ggml*.dll）与 `ggml-*.bin`；设置页可在 Windows 自动下载并校验 Whisper tiny 模型，whisper-cli.exe 仍需从源码构建或手动放置；macOS 仅支持自动下载 Whisper 模型，yt-dlp / ffmpeg 需手动安装。
- 工具与模型管理已验证真实应用内模型重新下载（74 MB）、SHA-256 校验、删除/恢复与状态刷新；管理面板通过真实左键点击打开并截图检查。yt-dlp 与 ffmpeg 的自动下载、ffmpeg 解压与下载取消未在本机完整重下（本机已安装），仅验证了状态快照、官方校验地址可达与代码路径。
- 云端翻译配置已通过 `--cloud-smoke` 验证 DPAPI 加密写入/读取/清除、密钥不落 SQLite 及测试连接失败路径；没有真实 API Key，因此未验证真实云端翻译成功响应（仅验证无 Key 与连接失败路径）。macOS Keychain 后备路径与设置页云端表单尚未人工点击验收。
- 录制是「当前播放视频流片段」而非桌面录屏；字幕烧录按原始 SRT 时间与默认样式，不包含延迟和字号设置。已用真实 `--record-clip` 导出验证 3 秒 H.264/AAC + 烧录字幕 MP4，并验证 GIF 导出；截图 / 录制 / 悬停帧预览依赖 ffmpeg。
- 剪贴板监听与快速打开为应用运行时轮询 + 应用内 `Ctrl+Shift+Space`，不是独立系统弹窗或系统级全局热键。
- 书签仅对本地媒体持久化，在线播放暂不支持保存；书签面板与工具面板已做截图和逻辑/数据库测试，尚未逐项做真实鼠标点击验收。媒体库搜索/筛选/排序的过滤逻辑有单元测试和实际截图，搜索框输入与下拉排序尚未做真实点击验收；标题搜索不检索字幕文本。
- 系统托盘已通过 `--tray-smoke` 验证隐藏/恢复/关闭到托盘，并用 UI Automation 与截图确认托盘图标出现在隐藏图标面板；托盘右键菜单点击未做人工验收。Windows 11 默认收进隐藏图标面板；macOS 托盘行为未实机验证。睡眠定时（到点真实暂停）与迷你小窗（尺寸/置顶/恢复）已通过 `--sleep-smoke` / `--mini-smoke` 验证；“播完暂停”分支未单独自动化测试。音轨切换与逐帧步进已通过 `--audio-smoke` / `--frame-smoke` 验证；音轨选择不跨重启保存，精确跳转提供 ±0.1 秒微调而非任意毫秒输入。
- 真实鼠标事件（Win32 鼠标注入 + 截图）已验证：右键快捷菜单、设 A 点 / 设 B 点、时间轴 A/B 标记与区间高亮、步骤条「清除」、循环回跳（A=00:05 / B=00:09 时位置在 05–09 间循环，清除后继续播放到 00:12 / 00:14）、长按 2× 与松开恢复（不修改持久化 speed）、滚轮音量（1.00→0.95→1.00）、单击暂停/恢复、双击进入极简全屏、Esc 恢复、时间轴悬停帧预览。工具面板、书签面板、设置页开关、托盘右键菜单、搜索/筛选/排序控件尚未逐项做真实鼠标点击验收；极简全屏中的完整鼠标/键盘交互与 macOS 对应行为未验证。
- Windows 安装程序已真实验证静默安装 → 安装版 `--tray-smoke` → 静默卸载、9 种视频格式的「打开方式」注册与卸载清理、中文安装向导界面（模式选择、欢迎页、目标位置、附加任务、退出确认）；以 `/LANG=english` 验证了英文主向导界面（模式选择与退出确认中的系统按钮由 Windows 提供，随系统语言显示）。安装包尚未做代码签名（SmartScreen 可能提示），`tool/sign_windows.ps1` 仅验证了无证书/缺少 PFX 的参数校验，尚未用真实证书签名；安装向导按 Windows 显示语言自动选择中/英文，未强制设置默认播放器、未注册右键菜单、卸载默认保留用户数据；macOS 安装包与公证尚未进行。
- 窗口边缘缩放的鼠标操作、桌面录屏与组件包市场尚未单独验收/实现；拖动窗口的通知抑制依赖 window_manager 的移动事件与 220ms/260ms 定时器。
- macOS 兼容配置已补齐并做静态校验（Podfile、entitlements、Info.plist 文档类型、Finder 打开文件转发、ffmpeg PATH 回退、Whisper 非 .exe 查找，详见 [docs/MACOS.md](docs/MACOS.md)），但尚未在 Mac 实机上执行 `pod install`、构建、运行、签名与公证；Swift 文件打开通道、nativeapi 窗口/托盘行为与 Keychain CLI 均需实机验证。
- 便携包与安装包未做代码签名，首次运行可能触发 SmartScreen；应用自身许可证待定，第三方组件与再分发注意点见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
- 窗口拖动手感与刷新抑制已在当前 150% 缩放、双显示器环境验证；未逐一测试所有 DPI 组合下的跨屏拖动。拖动期间播放头/字幕时钟会暂停更新，松开后恢复，这是为了避免移动窗口时界面抖动。0.24.0 通过保留 DWM 合成框修复视频纹理掉帧；本轮 Whisper 模型重下冒烟因 hf-mirror HTTP 429 限流未完成，模型备份已恢复并校验一致，前序轮次已验证下载成功。
- 静音状态只在本次运行中生效（音量值会跨重启保留）；旧版本曾把 0 写入音量设置，本版会将已保存的 0 视为静音，点击恢复为 100% 或重新拖动音量。媒体库卡片的悬停放大/播放浮层/移除按钮已截图与光标验证，移除按钮尚未单独点击验收。
- 当前仍是单窗口架构：播放页使用右侧「选集」栏 + 极简全屏（B）+ 迷你置顶小窗（P）覆盖选集与悬浮播放需求，未拆成独立播放窗口；剪贴板/快速打开改为解析前即切入播放页，具体在线解析结果仍取决于 yt-dlp 与网络。
- 0.26.0 的迷你小窗自动隐藏/进度拖动/音量滑块、字幕弹窗按钮右对齐、剧集分组弹窗与媒体库悬停按钮已用真实鼠标和截图验证；「下载当前视频」的在线解析链路因避免前台鼠标自动化未做最终点击回归（代码、静态分析与底层测试已覆盖），建议实际使用时留意。0.27.0 的 A-B 时间轴内联拖动已用 47 项测试、`--loop-smoke` 真实播放器验证与应用内截图确认；未用真实鼠标逐步拖拽手柄做录屏验证，手柄拖动组件测试与真实播放器状态验证均已覆盖。

## 目录

```text
lib/
  main.dart                 应用入口、窗口初始化、命令行打开
  app_controller.dart       播放 / 字幕 / 媒体库状态控制器
  theme.dart                颜色、字体与主题 token
  models/                   MediaItem、SubtitleCue
  services/                 SRT 解析、剧集识别、SQLite、yt-dlp 解析与下载辅助
  ui/                       应用壳、播放页、媒体库、视频列表/剧集、下载页、字幕工坊、设置页与弹框（含书签面板）
assets/fonts/               内置 Noto Sans SC 与 OFL 许可证
assets/icon/                Lumareel 图标源文件（1024px PNG）与 64px 托盘图标
tool/                       工具下载、图标生成、Windows 打包与安装脚本
packaging/                  便携版说明与 Inno Setup 中文语言文件
windows/ · macos/           Flutter 运行器
test/                       单元与控件测试
design/prototype/           HTML 原型与截图
docs/                       产品方案、架构与自查
```

## 文档

- [产品方案与功能清单](docs/PRODUCT_PLAN.md)
- [架构说明（含 Provider / 组件包方向）](docs/ARCHITECTURE.md)
- [macOS 兼容性与构建/签名说明](docs/MACOS.md)
- [原型使用说明](design/prototype/README.md)

## License

应用自身许可证待定，仓库目前暂未添加开源协议。随包与可选第三方组件的许可证说明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)，内置字体许可证见 [assets/fonts/OFL.txt](assets/fonts/OFL.txt)。
