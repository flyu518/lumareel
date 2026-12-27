Lumareel 0.28.0 — Windows x64 安装版 / 便携版
====================================

Lumareel 是一个本地优先的桌面视频播放器：本地/在线播放、字幕叠加与同目录字幕、
媒体库、视频列表与剧集、yt-dlp 下载、异步字幕工坊、书签与字幕样式、截图、片段录制、
悬停帧预览、片头片尾跳过、A-B 循环、系统托盘、睡眠定时、迷你置顶小窗、音轨切换、逐帧步进、云端翻译配置、右键快捷菜单与鼠标手势、工具与模型下载管理、剪贴板链接提示、极简全屏和设置中心。

启动
----
1. 如果使用安装程序（Lumareel-0.28.0-windows-x64-setup.exe）：双击运行，按向导完成安装；默认按当前用户安装到 %LOCALAPPDATA%\Programs\Lumareel，并创建开始菜单快捷方式（桌面快捷方式与“打开方式”注册可在安装向导中勾选）。可在 Windows「设置 → 应用」或开始菜单卸载；卸载不会删除你的媒体库、设置、截图、录制与下载文件。
2. 便携版：直接双击 lumareel.exe 即可使用。
3. 也可以右键 Install-Lumareel.ps1，选择“使用 PowerShell 运行”，或在 PowerShell 中执行：
   powershell -ExecutionPolicy Bypass -File .\Install-Lumareel.ps1
   它会把应用复制到 %LOCALAPPDATA%\Programs\Lumareel 并创建开始菜单/桌面快捷方式。
   不想创建桌面快捷方式可加 -NoDesktopShortcut；不想手动双击可加 -Launch。

这个压缩包不包含 ffmpeg / yt-dlp / whisper.cpp / Whisper 模型
---------------------------------------------------------------
为了控制体积并遵守各组件的再分发条款，以下可选工具需要单独准备，统一放到：
  %APPDATA%\com.lumareel\lumareel\tools\

- 一键下载 ffmpeg、yt-dlp 与 Whisper tiny 模型：
    powershell -ExecutionPolicy Bypass -File .\tool\fetch_tools.ps1
- 本地字幕识别还需要 whisper-cli.exe（whisper.cpp），可自行从
  https://github.com/ggml-org/whisper.cpp 构建，或把可信的预编译版本与
  whisper.dll、ggml*.dll 一起放进上面的 tools 目录。
- 云端字幕翻译在应用的「设置 → 云端翻译」中配置（可选），也支持环境变量：
    LUMAREEL_OPENAI_API_KEY / LUMAREEL_OPENAI_BASE_URL / LUMAREEL_OPENAI_MODEL

安装向导语言
------------
- 安装 / 卸载向导提供简体中文与英文界面，按 Windows 显示语言自动选择；主向导页面使用对应语言，由 Windows 提供的部分系统按钮会随系统语言显示。
- 也可以用命令行强制指定：`Lumareel-0.28.0-windows-x64-setup.exe /LANG=english` 或 `/LANG=chinese`。

没有 ffmpeg 时：截图、悬停帧预览与片段录制不可用；没有 yt-dlp 时：链接解析与下载不可用。
本地播放、媒体库、视频列表、SRT 字幕与片头片尾/A-B 循环不依赖这些工具。

数据与输出位置
--------------
- 设置/媒体库/视频列表/下载与字幕任务/片头片尾：%APPDATA%\com.lumareel\lumareel\lumareel.sqlite
- 截图：文档\Lumareel\Screenshots
- 录制片段：文档\Lumareel\Recordings（MP4 保留音频，GIF 无音频；可烧录当前字幕）
- 下载文件：下载\Lumareel
- 托盘图标缓存：%APPDATA%\com.lumareel\lumareel\icons\tray_icon.png
- 云端翻译 API Key（DPAPI 加密）：%APPDATA%\com.lumareel\lumareel\secrets\lumareel_openai_api_key.bin

系统托盘
--------
- 运行期间任务栏托盘会出现 Lumareel 自己的图标（默认可能在隐藏图标面板里）。
- 左键单击托盘图标：恢复并聚焦窗口；右键菜单：显示 Lumareel / 播放或暂停 / 退出 Lumareel。
- 设置 → 窗口与托盘：
  - 最小化到托盘（默认开启）：点击最小化时隐藏窗口，进程继续运行；
  - 关闭时最小化到托盘（默认关闭）：点关闭按钮不退出，需从托盘菜单选择「退出 Lumareel」。

云端翻译（可选）
----------------
- 设置 → 云端翻译：填写 OpenAI 兼容接口的 API Key、Base URL（默认 https://api.openai.com/v1）与模型（默认 gpt-4o-mini）。
- API Key 使用 Windows DPAPI 按当前用户加密保存，不写入 SQLite；Base URL 与模型名保存在本地设置。
- 点击「测试连接」会先保存当前输入，再发送一个最小 chat 请求验证地址、密钥与模型；失败时会显示具体原因。
- 也支持环境变量：LUMAREEL_OPENAI_API_KEY / LUMAREEL_OPENAI_BASE_URL / LUMAREEL_OPENAI_MODEL；未保存密钥时自动回退。

工具与模型管理
--------------
- 设置 → 工具与快捷键 →「管理工具」：查看 yt-dlp、ffmpeg + ffprobe、Whisper tiny 模型与 Whisper 本地运行时的状态、占用空间与路径。
- 可对 yt-dlp、ffmpeg、Whisper tiny 模型执行下载 / 重新下载 / 删除；下载显示进度并可取消，完成后校验 SHA-256，校验失败会自动丢弃。
- 下载源：yt-dlp（GitHub SHA2-256SUMS）、ffmpeg essentials（gyan.dev 官方 .sha256）、Whisper tiny（hf-mirror，固定 SHA-256）。自动下载目前支持 Windows；其他平台请手动安装。
- whisper-cli.exe + DLL 需从 whisper.cpp 源码构建或手动放入 tools/；面板提供「打开工具目录」。

文件“打开方式”与签名
--------------------
- 安装程序提供可选任务「将 Lumareel 加入常见视频文件的“打开方式”菜单」，为 .mp4 / .mkv / .webm / .mov / .m4v / .avi / .ts / .flv / .wmv 注册 Lumareel.VideoFile 与 OpenWithProgids。
- 不会强制修改你当前默认播放器；首次使用请在视频文件上右键 →「打开方式」→ 选择 Lumareel（并可按需勾选始终使用）。卸载时会移除相关注册表项。
- 安装包尚未代码签名；仓库提供 tool\sign_windows.ps1（需要自备 Authenticode 证书）用于签名 Release exe 与 setup.exe。

说明：录制功能是“当前播放视频流的片段录制”（从当前播放位置录到停止位置），不是桌面录屏。

快捷键（播放页与极简模式）
--------------------------
  R              开始 / 停止录制
  S              截图当前帧
  M              在当前时间添加书签
  [ / ]          字幕延迟 -0.1s / +0.1s
  B              进入 / 退出极简全屏
  P              进入 / 退出迷你置顶小窗（Esc 也可退出）
  , / .          后退 / 前进一帧（会自动暂停）
  L              打开剧集列表
  Ctrl+Shift+Space  快速打开链接
  Esc            退出极简全屏 / 关闭弹层

鼠标操作（播放画面）
--------------------
  单击画面         暂停 / 播放
  双击画面         进入 / 退出极简全屏
  长按画面         2.0× 快进，松开恢复原速度
  右键画面         打开快捷菜单（播放、截图、录制、书签、A-B、工具、剧集、极简、迷你、设置）
  滚轮             调节音量（每格约 5%）
  音量图标         单击静音 / 再次单击恢复原音量（不改变音量值）
  标题栏           按住即拖动；双击最大化 / 还原

界面与交互
----------
- 强调色为柔和浅蓝（腾讯浅蓝风格），用于 logo、主按钮、页面小标题、滑块、开关与进度条。
- 媒体库卡片使用视频实际画面作为封面（默认取中间帧），右上角常驻「视频设置」齿轮；悬停时轻微放大，显示播放浮层与移除按钮。
- 标题栏拖动保留 Windows DWM 合成框（只隐藏系统标题栏），修复拖动时视频/界面掉帧刷新；双击标题栏仍可最大化/还原。
- 播放页采用视频 + 右侧「选集」栏布局：侧栏顶部显示当前名称与信息按钮，下方是剧集选集或播放列表；底部「选集」按钮可开合侧栏，字幕轨道/导入/样式在「字幕」弹窗，视频信息在侧栏信息按钮或右键菜单；不显示常驻页头、字幕/文件大卡片或侧栏本地优先卡片。
- 音量已修复为 media_kit 0–100 标度（80% 实际输出 80.0）；静音保留并恢复原音量。点击剪贴板建议「在线播放」会立即切换到播放页并开始解析。
- 迷你小窗：鼠标移出 2 秒后自动隐藏标题与控制层（保持干净播放），移入/移动时显示；支持拖动进度条、音量滑块/滚轮、字幕开关。字幕弹窗顶部按钮靠右对齐。
- 下载管理：同一地址不会重复加入；格式弹窗可先修改保存名称，每个任务可随时重命名；单文件格式可在下载过程中点「边下边看」（MP4 索引位于文件末尾时需等完成）；完成后的任务改名会同步磁盘文件和媒体库。
- 视频设置：媒体库卡片齿轮、播放页右侧栏齿轮或右键「视频设置…」可集中设置封面帧、书签与时间标记、加入视频列表、加入剧集 / 剧集分组；不同文件名与位置的视频可以手动归入同一剧集并指定集数顺序。
- 视频列表：点击列表打开封面卡片 / 列表两种展示的详情弹窗，每项可播放、打开视频设置或移出列表；列表卡片封面同样来自视频实际画面。
- A-B 循环改为在播放页时间轴上直接调整：右键「设置 A-B 点…」、工具面板「时间轴调整」或步骤条「拖动调整」进入后，时间轴出现 A / B 两个可拖动标记，拖动时视频画面与帧预览实时跟随；支持「A = 当前」「B = 当前」「取消」与「完成」。

界面与字体
----------
- 中性炭黑/深灰配色，柔和浅蓝只用于主操作与少量强调。
- 内置 Noto Sans SC 字体（SIL Open Font License 1.1，见 OFL-NotoSansSC.txt）。
- 版本信息：0.28.0+28。

许可证与安全提示
----------------
- 第三方组件说明见 THIRD_PARTY_NOTICES.md。
- 应用尚未进行代码签名，首次运行可能出现 Windows SmartScreen 提示；请只从可信来源获取本压缩包。
- 仅用于下载/录制你有权保存的内容；不绕过 DRM 或访问控制。
- macOS 运行器已保留，但尚未在 Mac 实机上构建与验证。
