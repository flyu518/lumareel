# Third-party notices / 第三方组件说明

Lumareel 的应用源码目前未附带开源许可证（All rights reserved）；正式发布前请先确认应用自身的许可证。

本文件汇总随安装包分发或运行时使用的第三方组件。各组件的版权归其作者所有，并分别适用其自身许可证。

## 随便携包一起分发

| 组件 | 用途 | 许可证 / 说明 |
| --- | --- | --- |
| Flutter / Dart（含 Flutter engine、Material Icons） | UI 框架与运行时 | BSD-3-Clause；见 https://github.com/flutter/flutter/blob/master/LICENSE |
| media_kit / media_kit_video / media_kit_libs_windows_video | 播放引擎绑定与 Windows 原生库 | MIT（media_kit 包本身）；随包分发的 `libmpv-2.dll` 等原生组件来自 media_kit 的 libmpv 构建，libmpv 适用 LGPL-2.1+ / GPL-2.0+（取决于构建配置），其中 FFmpeg 库遵循 LGPL / GPL。再分发前请核对 media_kit 构建产物附带的许可证与源码获取义务。 |
| SQLite / `sqlite3` Dart 包 | 本地数据库 | SQLite 为 Public Domain；`sqlite3` 包为 MIT。 |
| window_manager / `nativeapi*` | 无边框窗口管理 | MIT。 |
| tray_manager / `nativeapi*` | 系统托盘图标、菜单与最小化到托盘 | MIT。 |
| `ffi` Dart 包 | Windows DPAPI 调用所需 FFI 内存/类型辅助 | BSD-3-Clause。 |
| `crypto` Dart 包 | 工具下载的 SHA-256 校验 | BSD-3-Clause。 |
| Inno Setup 6（仅安装程序构建时使用） | 生成 Windows 安装包 `Lumareel-*-setup.exe` | Inno Setup 为免费软件（见 https://jrsoftware.org/isinfo.php）；安装程序由 Inno Setup 编译器生成，应用本身不依赖 Inno Setup 运行时。 |
| Inno Setup 简体中文语言文件（`packaging/ChineseSimplified.isl`） | 安装 / 卸载向导中文本地化 | 来自 Inno Setup 官方仓库 `Files/Languages/ChineseSimplified.isl`，遵循 Inno Setup 许可证；仅在编译安装程序时使用，不随应用可执行文件分发。 |
| file_selector | 文件选择对话框 | BSD-3-Clause。 |
| path_provider / path | 应用数据与路径工具 | BSD-3-Clause / BSD-3-Clause。 |
| pasteboard | 剪贴板读取 | Apache License 2.0。 |
| cupertino_icons | 图标字体 | MIT。 |
| Noto Sans SC（Regular / Medium / Bold） | 界面字体（随应用打包，`assets/fonts/`） | SIL Open Font License 1.1；版权与完整许可证见 `assets/fonts/OFL.txt`，便携包中为 `OFL-NotoSansSC.txt`。 |

## 运行时可选工具（默认不在便携包内，由 `tool/fetch_tools.ps1` 单独下载或用户自行安装）

| 工具 | 用途 | 许可证 / 说明 |
| --- | --- | --- |
| yt-dlp.exe | 链接解析与下载 | Unlicense。 |
| ffmpeg.exe / ffprobe.exe | 抽音、抽帧、截图、录制片段、字幕烧录 | 由用户从 gyan.dev 下载的构建通常为 GPL；具体以下载来源的许可证为准。 |
| whisper.cpp（whisper-cli.exe、whisper.dll、ggml*.dll） | 本地语音识别 | MIT。需用户自行从 https://github.com/ggml-org/whisper.cpp 构建或放置预编译版本。 |
| ggml-tiny.bin | Whisper 本地模型 | 由 whisper.cpp 项目发布的模型文件；使用前请核对上游模型卡与许可证。 |
| OpenAI 兼容翻译 API | 可选云端字幕翻译 | 由用户在设置页配置（API Key 经 DPAPI / Keychain 安全存储）或通过 `LUMAREEL_OPENAI_*` 环境变量；服务条款由对应服务商决定。Lumareel 不内置任何 API Key。 |

## 使用边界

- 下载、截图与录制功能仅用于用户有权保存的内容；不绕过 DRM 或访问控制。
- 便携包默认不包含 ffmpeg / yt-dlp / whisper.cpp / 模型，避免违反再分发条款并控制包体大小。`tool/package_windows.ps1 -IncludeTools` 仅用于本机个人便携备份，请勿在未核对许可证的情况下对外分发。
- 如需正式对外发布，请补充本应用许可证、核对 libmpv/FFmpeg 构建的许可证文本与源码提供方式，并完成 Windows 代码签名 / macOS 公证。
