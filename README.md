# Lumareel

> **本地优先的桌面视频播放器** — 中文界面，Windows 优先，macOS 同步兼容。

Lumareel 是一个基于 Flutter 的桌面视频播放器：媒体、进度与字幕留在你的电脑上；字幕识别、翻译、下载与云端能力都作为可选的「能力提供方 / 组件包」接入，由你决定安装与使用。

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
- [ ] 第二阶段：视频列表 / 剧集列表、SQLite 持久化、添加列表选择器
- [ ] 第三阶段：URL 解析与下载队列（yt-dlp）
- [ ] 第四阶段：异步字幕工坊与能力提供方 / 可选组件包
- [ ] 第五阶段：工具（截图 / 录屏 / A-B / 书签 / 片头片尾）、系统集成与打包
- [ ] macOS 实机验证与打包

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

### 当前本机数据位置

```text
%APPDATA%\com.lumareel\lumareel\library.json   # 媒体库、进度、字幕路径
%APPDATA%\com.lumareel\lumareel\settings.json  # 音量、倍速、字幕开关
```

第一阶段用 JSON 持久化，接口隔离在 `LibraryStore` 中；后续会迁移到 SQLite。

## 测试与检查

```powershell
flutter analyze
flutter test
```

当前测试覆盖 SRT 解析（BOM、CRLF、多行、HTML 清理、乱序）、媒体库/设置读写、损坏数据回退、以及海报绘制控件渲染。

## 当前限制

- 本阶段只接入本地播放、字幕、媒体库与续播；链接、下载、字幕工坊和 Provider 组件包是后续阶段。
- 无边框窗口的边缘缩放、系统托盘、全局快捷键、录屏与图片预览尚未实现。
- macOS 运行器已生成，但尚未在 Mac 上构建验证。
- 许可证待定；正式打包前需确认 ffmpeg / libmpv / 模型的再分发要求。

## 目录

```text
lib/
  main.dart                 应用入口、窗口初始化、命令行打开
  app_controller.dart       播放 / 字幕 / 媒体库状态控制器
  theme.dart                颜色、字体与主题 token
  models/                   MediaItem、SubtitleCue
  services/                 SRT 解析、JSON 本地存储
  ui/                       应用壳、播放页、媒体库、路线图、设置与海报绘制
windows/ · macos/           Flutter 运行器
test/                       单元与控件测试
design/prototype/           HTML 原型与截图
docs/                       产品方案、架构与自查
```

## 文档

- [产品方案与功能清单](docs/PRODUCT_PLAN.md)
- [架构说明（含 Provider / 组件包方向）](docs/ARCHITECTURE.md)
- [原型使用说明](design/prototype/README.md)

## License

待定。仓库目前暂未添加开源协议；在确认 libmpv / ffmpeg 的打包方式以及模型许可证前，不建议直接复用 MIT。
