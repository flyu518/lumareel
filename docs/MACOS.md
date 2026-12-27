# macOS 兼容性与构建说明

> 状态：macOS 端配置已补齐并做静态审查，但**尚未在 Mac 实机上执行 `pod install`、构建、运行、签名与公证**。本文件记录已完成的改动、构建步骤和实机验收清单。

## 1. 已完成的 macOS 兼容改造

| 项目 | 改动 |
| --- | --- |
| CocoaPods | 补齐 `macos/Podfile`（`platform :osx, '12.0'`），与 Xcode 工程的 `MACOSX_DEPLOYMENT_TARGET = 12.0` 一致。 |
| App Sandbox | `DebugProfile.entitlements` / `Release.entitlements` 关闭 `com.apple.security.app-sandbox`，保留 `com.apple.security.network.client`；Debug 保留 `allow-jit` 与 `network.server`。原因：Lumareel 需要启动外部 `ffmpeg` / `yt-dlp` / `whisper-cli` 子进程、访问用户选择的任意磁盘媒体、调用 `/usr/bin/security` 读写 Keychain。 |
| Info.plist | 增加 `CFBundleDisplayName = Lumareel`、`LSApplicationCategoryType = public.app-category.video`、`NSHighResolutionCapable = true`，以及 9 种视频扩展名的 `CFBundleDocumentTypes`（Viewer / Alternate，不抢占默认播放器）。 |
| Finder 打开文件 | `AppDelegate.swift` 重写 `application(_:openFiles:)`，启动前收到的文件先入队；`MainFlutterWindow.swift` 创建 `FlutterMethodChannel("lumareel/open_files")`；Dart `main.dart` 启动后注册处理器并调用 `getPendingFiles`，将首个存在的文件交给 `controller.openPath()`。 |
| 窗口 | 各平台统一使用 `TitleBarStyle.hidden` 隐藏系统标题栏并保留自定义标题栏与窗口按钮；0.24.0 起 Windows 不再调用 `setAsFrameless()`（保留 DWM 合成框以修复拖动视频掉帧），macOS 行为不变。 |
| 外部工具查找 | `YtDlpService.ffmpegPath()` 在 tools 目录/应用目录未找到时回退到 PATH（适配 Homebrew 的 `/opt/homebrew/bin` 或 `/usr/local/bin`）。`WhisperCppAsrProvider.discover()` 同时识别 `whisper-cli` / `whisper` / `main`（无 `.exe`）与 Windows 的 `.exe` 名称。 |
| 工具与模型管理 | `ToolManager` 在 macOS 上只支持自动下载 Whisper tiny 模型（`~/Library/Application Support/com.lumareel.lumareel/tools/ggml-tiny.bin`）；`yt-dlp` / `ffmpeg` 需通过 Homebrew 或手动放入 tools/PATH。Whisper 本地运行时需从源码构建并放入 tools。 |
| 云端翻译密钥 | `SecretStore` 在 macOS 使用 `/usr/bin/security` 读写 Keychain（`find-generic-password` / `add-generic-password` / `delete-generic-password`，service `com.lumareel.lumareel.lumareel_openai_api_key`，account `lumareel`）。沙盒关闭后该子进程方式可用；尚未在 Mac 上实测。 |
| 托盘与窗口 | 继续使用 `window_manager` 0.7.2 / `tray_manager` 0.9.2（nativeapi FFI 实现）；托盘图标路径为应用数据目录 `icons/tray_icon.png`，`isTemplate: false`、`iconSize: 18`。 |
| 图标与元数据 | `macos/Runner/Assets.xcassets/AppIcon.appiconset` 已替换为 Lumareel 图标（16–1024）；`AppInfo.xcconfig` 的 `PRODUCT_NAME = Lumareel`、`PRODUCT_BUNDLE_IDENTIFIER = com.lumareel.lumareel`、版权为 Lumareel。 |

## 2. 构建前置

- macOS 12 Monterey 或更新（Intel / Apple Silicon）
- Xcode（含 Command Line Tools）与 CocoaPods
- Flutter 3.50.4 / Dart 3.14.4
- 首次构建需联网下载 CocoaPods 依赖（`media_kit` 的 libmpv、`file_selector_macos`、`pasteboard` 等）

```bash
flutter --version
pod --version
```

## 3. 构建与运行

```bash
flutter pub get
cd macos
pod install
cd ..
flutter build macos --release
open build/macos/Build/Products/Release/Lumareel.app
```

说明：

- `flutter build macos` 会重新生成 `macos/Flutter/GeneratedPluginRegistrant.swift`、`Generated.xcconfig` 与 `Flutter/ephemeral`；`macos/Podfile` 已补齐，`pod install` 由 Flutter 构建流程自动调用，也可手动执行。
- 如果 Xcode 报签名错误：在 Xcode 打开 `macos/Runner.xcworkspace`，为 Runner 选择自己的 Team，或使用 `xcodebuild` 传入 `DEVELOPMENT_TEAM`。
- 调试运行：`flutter run -d macos`。

## 4. 外部工具（macOS）

任选其一：

```bash
# Homebrew 安装 ffmpeg / yt-dlp（应用会通过 PATH 找到）
brew install ffmpeg yt-dlp

# 或放入应用 tools 目录：
# ~/Library/Application Support/com.lumareel.lumareel/tools/{ffmpeg,ffprobe,yt-dlp}
```

Whisper 本地识别：

1. 设置 → 工具与快捷键 →「管理工具」→ 下载 Whisper tiny 模型（`ggml-tiny.bin`，支持 macOS 自动下载）；
2. 从 [whisper.cpp](https://github.com/ggml-org/whisper.cpp) 构建 `whisper-cli`（CMake `-DWHISPER_BUILD_EXAMPLES=ON`），把 `whisper-cli` 以及所在目录的 `libwhisper*.dylib` / `libggml*.dylib` 放到 tools 目录，并 `chmod +x whisper-cli`；
3. 或通过环境变量 `LUMAREEL_WHISPER` 与 `LUMAREEL_WHISPER_MODEL` 指定绝对路径。

输出位置：

- 数据与工具：`~/Library/Application Support/com.lumareel.lumareel/`（SQLite、tools、previews、icons、secrets 占位；由 `path_provider` 决定）
- 截图/录制：`~/Documents/Lumareel/Screenshots`、`~/Documents/Lumareel/Recordings`
- 下载：`~/Downloads/Lumareel`

## 5. 签名与公证（待在有证书的 Mac 上执行）

当前仓库**不包含 Developer ID 证书，也未完成公证**。参考步骤：

```bash
# 1) 构建后对 app 内嵌套的 dylib/framework 由内向外签名，或使用 --deep 快速验证
codesign --force --deep --options runtime \
  --sign "Developer ID Application: <Team Name> (<TEAMID>)" \
  build/macos/Build/Products/Release/Lumareel.app
# 2) 打包并提交公证
ditto -c -k --keepParent build/macos/Build/Products/Release/Lumareel.app Lumareel.zip
xcrun notarytool submit Lumareel.zip --keychain-profile "<profile>" --wait
xcrun stapler staple build/macos/Build/Products/Release/Lumareel.app
spctl -a -vv build/macos/Build/Products/Release/Lumareel.app
```

注意：Lumareel 关闭了 App Sandbox，因此适用于 Developer ID 直接分发，**不可直接提交 Mac App Store**（需重新设计沙盒、helper 进程与 security-scoped bookmarks）。正式分发前还需确认随包分发的 libmpv 等组件的签名与许可证要求。

## 6. Mac 实机验收清单（尚未执行）

- [ ] `pod install` 与 `flutter build macos --release` 成功
- [ ] 应用启动、媒体播放（libmpv）与音量/进度/字幕
- [ ] 自定义标题栏拖动、最小化/关闭到托盘、托盘图标与菜单、极简全屏、迷你小窗
- [ ] Finder 右键「打开方式」/ `open -a Lumareel <file>` 能加载视频
- [ ] 设置页工具检测、Whisper 模型下载、云端翻译 Keychain 读写
- [ ] 截图/录制/下载输出到正确的 macOS 目录
- [ ] 签名、公证、Gatekeeper 校验

## 7. 已知风险

- Swift 的 `openFiles` 转发与 `FlutterMethodChannel` 尚未在 Xcode 中编译验证。
- `tray_manager` / `window_manager` 基于 `nativeapi` 的 macOS 原生库行为、托盘图标外观与菜单尚未实机确认。
- `SecretStore` 的 `/usr/bin/security` 方式依赖未沙盒环境；若后续启用沙盒，需改为应用内 Keychain API（`SecItemAdd` 等）。
- `CFBundleTypeExtensions` 属于较旧的文件类型声明方式（仍被系统支持）；如需更严格可改为 `UTImportedTypeDeclarations` + `LSItemContentTypes`。
- 自动下载仅覆盖 Whisper tiny 模型；yt-dlp / ffmpeg 需手动安装（Windows 端支持应用内自动下载与校验）。
