// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../app_controller.dart';
import '../services/providers.dart';
import '../services/ytdlp_service.dart';
import '../theme.dart';
import 'widgets.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.controller});

  final LumareelController controller;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool? _ffmpegReady;
  bool? _ytdlpReady;
  bool? _whisperReady;
  bool? _cloudReady;
  String? _modelName;

  @override
  void initState() {
    super.initState();
    _refreshTools();
  }

  Future<void> _refreshTools() async {
    final ffmpeg = await YtDlpService.ffmpegPath();
    final ytdlp = await YtDlpService.executable();
    final whisper = await WhisperCppAsrProvider.discover();
    final cloud = OpenAiCompatibleTranslationProvider.fromEnvironment();
    if (!mounted) return;
    setState(() {
      _ffmpegReady = ffmpeg != null;
      _ytdlpReady = ytdlp != null;
      _whisperReady = whisper != null;
      _modelName = whisper == null ? null : p.basename(whisper.modelPath);
      _cloudReady = cloud.isAvailable;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  children: [
                    LPanel(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.shield_outlined,
                                size: 18,
                                color: LColors.mint,
                              ),
                              const SizedBox(width: 8),
                              const Text(
                                '本地优先',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const Spacer(),
                              const LTag(
                                label: '默认开启',
                                color: LColors.mint,
                                dot: true,
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            '媒体文件、播放进度、字幕与设置只保存在本机。需要联网时再明确选择操作。',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: LColors.muted,
                              height: 1.65,
                            ),
                          ),
                          const SizedBox(height: 12),
                          _SettingRow(
                            title: '字幕叠加',
                            subtitle: '显示已加载的字幕；关闭后保留字幕文件',
                            trailing: Switch.adaptive(
                              value: c.subtitlesEnabled,
                              activeTrackColor: LColors.lime,
                              activeThumbColor: const Color(0xFF11170B),
                              onChanged: c.hasMedia
                                  ? (_) => c.toggleSubtitles()
                                  : null,
                            ),
                          ),
                          const Divider(height: 20, color: LColors.line),
                          _SettingRow(
                            title: '自动加载同目录字幕',
                            subtitle: '打开视频时查找同名 .srt / .zh.srt / .dual.srt',
                            trailing: Switch.adaptive(
                              value: c.autoLoadSubtitles,
                              activeTrackColor: LColors.lime,
                              activeThumbColor: const Color(0xFF11170B),
                              onChanged: (value) =>
                                  c.setAutoLoadSubtitles(value),
                            ),
                          ),
                          const Divider(height: 20, color: LColors.line),
                          _SettingRow(
                            title: '继续上次播放位置',
                            subtitle: '打开媒体时从上次进度继续；关闭则从头播放',
                            trailing: Switch.adaptive(
                              value: c.resumePlayback,
                              activeTrackColor: LColors.lime,
                              activeThumbColor: const Color(0xFF11170B),
                              onChanged: (value) => c.setResumePlayback(value),
                            ),
                          ),
                          const Divider(height: 20, color: LColors.line),
                          _SettingRow(
                            title: '自动连播',
                            subtitle: '剧集或视频列表播放结束后自动播放下一项',
                            trailing: Switch.adaptive(
                              value: c.autoNext,
                              activeTrackColor: LColors.lime,
                              activeThumbColor: const Color(0xFF11170B),
                              onChanged: (value) => c.setAutoNext(value),
                            ),
                          ),
                          const Divider(height: 20, color: LColors.line),
                          _SettingRow(
                            title: '剪贴板视频链接监听',
                            subtitle: '复制视频链接后，在应用右下角弹出播放提示',
                            trailing: Switch.adaptive(
                              value: c.clipboardMonitoring,
                              activeTrackColor: LColors.lime,
                              activeThumbColor: const Color(0xFF11170B),
                              onChanged: (value) =>
                                  c.setClipboardMonitoring(value),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    LPanel(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.build_outlined,
                                size: 18,
                                color: LColors.lime,
                              ),
                              const SizedBox(width: 8),
                              const Text(
                                '工具与快捷键',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const Spacer(),
                              LButton(
                                label: '重新检测',
                                icon: Icons.refresh_rounded,
                                height: 28,
                                kind: LButtonKind.quiet,
                                onTap: _refreshTools,
                              ),
                              const SizedBox(width: 6),
                              LButton(
                                label: '打开工具目录',
                                icon: Icons.folder_open_rounded,
                                height: 28,
                                kind: LButtonKind.quiet,
                                onTap: c.openToolsFolder,
                              ),
                            ],
                          ),
                          const SizedBox(height: 11),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              _ToolStatus(
                                label: 'ffmpeg',
                                detail: '截图 / 预览 / 录制',
                                ready: _ffmpegReady,
                              ),
                              _ToolStatus(
                                label: 'yt-dlp',
                                detail: '解析 / 下载',
                                ready: _ytdlpReady,
                              ),
                              _ToolStatus(
                                label: 'Whisper 本地识别',
                                detail: _modelName ?? '未检测到模型',
                                ready: _whisperReady,
                              ),
                              _ToolStatus(
                                label: '云端翻译',
                                detail: _cloudReady == true
                                    ? '已配置 API Key'
                                    : '未配置环境变量',
                                ready: _cloudReady,
                              ),
                            ],
                          ),
                          const Divider(height: 22, color: LColors.line),
                          const Text(
                            '快捷键（播放页与极简模式）',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: LColors.muted,
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              _KeyHint(keys: 'R', label: '开始 / 停止录制'),
                              _KeyHint(keys: 'S', label: '截图当前帧'),
                              _KeyHint(keys: 'M', label: '添加书签'),
                              _KeyHint(keys: '[ / ]', label: '字幕延迟 ±0.1s'),
                              _KeyHint(keys: 'T', label: '播放工具面板'),
                              _KeyHint(keys: 'K', label: '书签面板'),
                              _KeyHint(keys: 'P', label: '迷你置顶小窗'),
                              _KeyHint(keys: 'B', label: '极简全屏 / 退出'),
                              _KeyHint(keys: 'L', label: '剧集列表'),
                              _KeyHint(
                                keys: 'Ctrl+Shift+Space',
                                label: '快速打开链接',
                              ),
                              _KeyHint(keys: 'Esc', label: '退出极简 / 关闭弹层'),
                            ],
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            '工具位于应用数据目录的 tools/（ffmpeg、yt-dlp、whisper.cpp 与模型）；云端翻译读取 LUMAREEL_OPENAI_API_KEY / BASE_URL / MODEL。能力提供方组件包与模型管理将在后续阶段接入。',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: LColors.muted2,
                              height: 1.55,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  children: [
                    LPanel(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.videocam_outlined,
                                size: 18,
                                color: LColors.lime,
                              ),
                              const SizedBox(width: 8),
                              const Text(
                                '截图与录制',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const Spacer(),
                              const LTag(
                                label: '文档 / Lumareel',
                                color: LColors.muted,
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          _SettingRow(
                            title: '截图包含字幕',
                            subtitle: '把当前已加载的字幕烧录进 PNG 截图',
                            trailing: Switch.adaptive(
                              value: c.screenshotWithSubtitles,
                              activeTrackColor: LColors.lime,
                              activeThumbColor: const Color(0xFF11170B),
                              onChanged: (value) =>
                                  c.setScreenshotWithSubtitles(value),
                            ),
                          ),
                          const Divider(height: 20, color: LColors.line),
                          _SettingRow(
                            title: '录制默认格式',
                            subtitle: 'MP4 保留音频；GIF 无音频（最长建议 30 秒）',
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _SettingPill(
                                  label: 'MP4',
                                  selected: c.recordingFormat == 'mp4',
                                  onTap: () => c.setRecordingFormat('mp4'),
                                ),
                                const SizedBox(width: 5),
                                _SettingPill(
                                  label: 'GIF',
                                  selected: c.recordingFormat == 'gif',
                                  onTap: () => c.setRecordingFormat('gif'),
                                ),
                              ],
                            ),
                          ),
                          const Divider(height: 20, color: LColors.line),
                          _SettingRow(
                            title: '录制烧录字幕',
                            subtitle: '录制片段时把当前字幕烧录进视频',
                            trailing: Switch.adaptive(
                              value: c.recordSubtitles,
                              activeTrackColor: LColors.lime,
                              activeThumbColor: const Color(0xFF11170B),
                              onChanged: (value) => c.setRecordSubtitles(value),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              LButton(
                                label: '截图文件夹',
                                icon: Icons.photo_library_outlined,
                                height: 30,
                                kind: LButtonKind.quiet,
                                onTap: c.openScreenshotsFolder,
                              ),
                              const SizedBox(width: 6),
                              LButton(
                                label: '录制文件夹',
                                icon: Icons.folder_open_rounded,
                                height: 30,
                                kind: LButtonKind.quiet,
                                onTap: c.openRecordingsFolder,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    LPanel(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.desktop_windows_outlined,
                                size: 18,
                                color: LColors.lime,
                              ),
                              const SizedBox(width: 8),
                              const Text(
                                '窗口与托盘',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const Spacer(),
                              LTag(
                                label: c.trayReady ? '托盘图标已启用' : '托盘不可用',
                                color: c.trayReady
                                    ? LColors.mint
                                    : LColors.muted,
                                dot: c.trayReady,
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          _SettingRow(
                            title: '最小化到托盘',
                            subtitle: '点击最小化时隐藏到系统托盘；单击托盘图标恢复窗口',
                            trailing: Switch.adaptive(
                              value: c.minimizeToTray,
                              activeTrackColor: LColors.lime,
                              activeThumbColor: const Color(0xFF11170B),
                              onChanged: (value) => c.setMinimizeToTray(value),
                            ),
                          ),
                          const Divider(height: 20, color: LColors.line),
                          _SettingRow(
                            title: '关闭时最小化到托盘',
                            subtitle: '点关闭按钮不退出；从托盘菜单选择「退出 Lumareel」才结束进程',
                            trailing: Switch.adaptive(
                              value: c.closeToTray,
                              activeTrackColor: LColors.lime,
                              activeThumbColor: const Color(0xFF11170B),
                              onChanged: (value) => c.setCloseToTray(value),
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            '托盘图标使用 Lumareel 自己的图标；右键托盘图标可选择显示、播放 / 暂停或退出。',
                            style: TextStyle(
                              fontSize: 11,
                              color: LColors.muted2,
                              height: 1.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    LPanel(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.info_outline_rounded,
                                size: 18,
                                color: LColors.muted,
                              ),
                              const SizedBox(width: 8),
                              const Text(
                                '关于 Lumareel',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          const _InfoLine(
                            label: '版本',
                            value: '0.12.0 · 睡眠与迷你窗',
                          ),
                          const _InfoLine(
                            label: 'Flutter',
                            value: '3.50.4 / Dart 3.14.4',
                          ),
                          const _InfoLine(
                            label: '播放引擎',
                            value: 'media_kit 2.0.1 · libmpv',
                          ),
                          const _InfoLine(
                            label: '本地存储',
                            value: 'SQLite · lumareel.sqlite',
                          ),
                          const _InfoLine(
                            label: '平台',
                            value: 'Windows 优先 · macOS 已预留',
                          ),
                          const _InfoLine(
                            label: '许可证',
                            value: '见 THIRD_PARTY_NOTICES.md',
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            '本地/在线播放、字幕工坊、书签与字幕样式、媒体库、视频列表与剧集、下载、播放工具、剪贴板与快速打开、极简全屏、悬停帧预览、录制片段、系统托盘、睡眠定时与迷你置顶小窗均已接入。',
                            style: TextStyle(
                              fontSize: 12,
                              color: LColors.muted2,
                              height: 1.6,
                            ),
                          ),
                          const SizedBox(height: 10),
                          LButton(
                            label: '回到播放',
                            icon: Icons.play_arrow_rounded,
                            height: 30,
                            kind: LButtonKind.quiet,
                            onTap: () => c.setSection(AppSection.player),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({
    required this.title,
    required this.subtitle,
    required this.trailing,
  });

  final String title;
  final String subtitle;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(fontSize: 12, color: LColors.muted2),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        trailing,
      ],
    );
  }
}

class _SettingPill extends StatelessWidget {
  const _SettingPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? LColors.limeSoft : LColors.panelSoft,
      borderRadius: BorderRadius.circular(7),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: selected
                  ? LColors.lime.withValues(alpha: 0.22)
                  : LColors.line,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? LColors.lime : LColors.muted,
            ),
          ),
        ),
      ),
    );
  }
}

class _ToolStatus extends StatelessWidget {
  const _ToolStatus({
    required this.label,
    required this.detail,
    required this.ready,
  });

  final String label;
  final String detail;
  final bool? ready;

  @override
  Widget build(BuildContext context) {
    final color = ready == null
        ? LColors.muted2
        : ready!
        ? LColors.mint
        : LColors.amber;
    final status = ready == null
        ? '检测中…'
        : ready!
        ? '已就绪'
        : '未检测到';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: LColors.panelSoft,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: LColors.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$label · $status',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: LColors.text,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                detail,
                style: const TextStyle(fontSize: 11, color: LColors.muted2),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _KeyHint extends StatelessWidget {
  const _KeyHint({required this.keys, required this.label});

  final String keys;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(
            color: const Color(0xFF121417),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: LColors.line),
          ),
          child: Text(
            keys,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: LColors.muted,
              fontFamily: 'monospace',
            ),
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: const TextStyle(fontSize: 11.5, color: LColors.muted),
        ),
      ],
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 68,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12, color: LColors.muted2),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 12, color: LColors.muted),
            ),
          ),
        ],
      ),
    );
  }
}
