// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../app_controller.dart';
import '../app_version.dart';
import '../services/playback_extras.dart';
import '../services/playback_loop_mode.dart';
import '../services/providers.dart';
import '../services/subtitle_audio.dart';
import '../services/video_tone.dart';
import '../services/ytdlp_service.dart';
import '../theme.dart';
import 'playback_extras_dialog.dart';
import 'subtitle_profile_dialog.dart';
import 'tool_manager_dialog.dart';
import 'video_tone_dialog.dart';
import 'web_resolver_dialog.dart';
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
  String? _modelName;
  late final TextEditingController _cloudKeyController;
  late final TextEditingController _cloudBaseController;
  late final TextEditingController _cloudModelController;
  late final TextEditingController _cloudAsrBaseController;
  late final TextEditingController _cloudAsrModelController;
  bool _obscureCloudKey = true;

  @override
  void initState() {
    super.initState();
    final controller = widget.controller;
    _cloudKeyController = TextEditingController();
    _cloudBaseController = TextEditingController(text: controller.cloudBaseUrl);
    _cloudModelController = TextEditingController(text: controller.cloudModel);
    _cloudAsrBaseController = TextEditingController(
      text: controller.cloudAsrBaseUrl,
    );
    _cloudAsrModelController = TextEditingController(
      text: controller.cloudAsrModel,
    );
    _refreshTools();
  }

  @override
  void dispose() {
    _cloudKeyController.dispose();
    _cloudBaseController.dispose();
    _cloudModelController.dispose();
    _cloudAsrBaseController.dispose();
    _cloudAsrModelController.dispose();
    super.dispose();
  }

  Future<void> _saveCloud() async {
    await widget.controller.saveCloudConfig(
      apiKey: _cloudKeyController.text,
      baseUrl: _cloudBaseController.text,
      model: _cloudModelController.text,
      asrBaseUrl: _cloudAsrBaseController.text,
      asrModel: _cloudAsrModelController.text,
    );
    if (!mounted) return;
    _cloudKeyController.clear();
    _cloudBaseController.text = widget.controller.cloudBaseUrl;
    _cloudModelController.text = widget.controller.cloudModel;
    _cloudAsrBaseController.text = widget.controller.cloudAsrBaseUrl;
    _cloudAsrModelController.text = widget.controller.cloudAsrModel;
    setState(() {});
  }

  Future<void> _testCloud() async {
    await _saveCloud();
    if (!mounted) return;
    await widget.controller.testCloudConnection();
    if (mounted) setState(() {});
  }

  Future<void> _clearCloud() async {
    await widget.controller.clearCloudApiKey();
    if (!mounted) return;
    _cloudKeyController.clear();
    setState(() {});
  }

  Future<void> _refreshTools() async {
    final ffmpeg = await YtDlpService.ffmpegPath();
    final ytdlp = await YtDlpService.executable();
    final whisper = await WhisperCppAsrProvider.discover();
    if (!mounted) return;
    setState(() {
      _ffmpegReady = ffmpeg != null;
      _ytdlpReady = ytdlp != null;
      _whisperReady = whisper != null;
      _modelName = whisper == null ? null : p.basename(whisper.modelPath);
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
                                Icons.translate_rounded,
                                size: 18,
                                color: LColors.accent,
                              ),
                              const SizedBox(width: 8),
                              const Text(
                                '本地翻译（离线）',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 8),
                              const LTag(
                                label: 'llama.cpp + GGUF',
                                color: LColors.muted,
                              ),
                              const Spacer(),
                              LTag(
                                label: c.localTranslationReady
                                    ? '已找到模型'
                                    : '未找到模型',
                                color: c.localTranslationReady
                                    ? LColors.mint
                                    : LColors.amber,
                                dot: true,
                              ),
                            ],
                          ),
                          const SizedBox(height: 7),
                          const LInfoDisclosure(
                            label: '说明',
                            text: '识别用本地 Whisper；翻译用本机 llama-server 加载翻译 GGUF（优先复用已安装的 Transub Player 的 TranslateGemma 4B，也可把运行时与模型放入 Lumareel tools/）。识别与翻译都在本机完成，不调用云端 API。',
                          ),
                          const SizedBox(height: 9),
                          if (c.localInstallRunning) ...[
                            Row(
                              children: [
                                Expanded(
                                  child: LinearProgressIndicator(
                                    value: c.localInstallPercent,
                                    minHeight: 6,
                                    backgroundColor: const Color(0x33FFFFFF),
                                    color: LColors.accent,
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  c.localInstallPercent == null
                                      ? ''
                                      : '${(c.localInstallPercent! * 100).round()}%',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: LColors.muted,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    c.localInstallStage ?? '正在安装本地翻译…',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: LColors.muted,
                                    ),
                                  ),
                                ),
                                LButton(
                                  label: '取消安装',
                                  height: 28,
                                  kind: LButtonKind.quiet,
                                  onTap: c.cancelLocalTranslationInstall,
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                          ] else if (c.localTranslationEnabled &&
                              !c.localTranslationReady) ...[
                            Container(
                              padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
                              decoration: BoxDecoration(
                                color: LColors.panelSoft,
                                borderRadius: BorderRadius.circular(9),
                                border: Border.all(color: LColors.line),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    '未找到本地翻译模型。可以选择不安装：继续用本地 Whisper 只识别原文，或关闭本地翻译使用云端；也可以一键安装 llama-server 运行时 + TranslateGemma 4B 翻译模型（约 2.5 GB）。',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: LColors.muted,
                                      height: 1.45,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      LButton(
                                        key: const ValueKey(
                                          'local-translate-install',
                                        ),
                                        label: '一键安装本地翻译',
                                        icon: Icons.download_rounded,
                                        height: 32,
                                        kind: LButtonKind.primary,
                                        tooltip: '下载 llama-server 运行时（约 50 MB）和 TranslateGemma 4B 模型（约 2.5 GB）到 Lumareel tools/local-translate',
                                        onTap: () async {
                                          await c.installLocalTranslation();
                                          if (mounted) setState(() {});
                                        },
                                      ),
                                      const SizedBox(width: 6),
                                      LButton(
                                        key: const ValueKey(
                                          'local-translate-skip',
                                        ),
                                        label: '暂不安装',
                                        icon: Icons.close_rounded,
                                        height: 32,
                                        kind: LButtonKind.quiet,
                                        tooltip: '不下载模型；可继续仅识别原文，或在下方配置云端翻译',
                                        onTap: () async {
                                          await c.setLocalTranslationEnabled(
                                            false,
                                          );
                                          if (mounted) setState(() {});
                                        },
                                      ),
                                      const SizedBox(width: 8),
                                      const Expanded(
                                        child: Text(
                                          '安装完全可选，不影响本地识别。',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            color: LColors.muted2,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            if (c.localInstallError != null) ...[
                              const SizedBox(height: 6),
                              Text(
                                '上次安装失败：${c.localInstallError}',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: LColors.danger,
                                ),
                              ),
                            ],
                            const SizedBox(height: 9),
                          ],
                          Row(
                            children: [
                              Switch.adaptive(
                                value: c.localTranslationEnabled,
                                activeTrackColor: LColors.accent,
                                activeThumbColor: LColors.onAccent,
                                onChanged: (value) async {
                                  await c.setLocalTranslationEnabled(value);
                                  if (mounted) setState(() {});
                                },
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  c.localTranslationEnabled
                                      ? '已启用：字幕翻译使用本地模型（也可在字幕工坊快速切换）'
                                      : '已关闭：字幕翻译使用云端 API（也可在字幕工坊快速切换）',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: LColors.muted,
                                  ),
                                ),
                              ),
                              LButton(
                                label: '测试本地翻译',
                                icon: Icons.wifi_tethering_rounded,
                                height: 32,
                                onTap: c.localTesting
                                    ? null
                                    : () async {
                                        await c
                                            .testLocalTranslationConnection();
                                        if (mounted) setState(() {});
                                      },
                              ),
                              const SizedBox(width: 6),
                              LButton(
                                label: '重新检测',
                                icon: Icons.refresh_rounded,
                                height: 32,
                                kind: LButtonKind.quiet,
                                onTap: c.localTesting
                                    ? null
                                    : () async {
                                        await c.refreshLocalTranslation();
                                        if (mounted) setState(() {});
                                      },
                              ),
                              if (c.localTesting) ...[
                                const SizedBox(width: 8),
                                const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: LColors.accent,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          if (c.localTranslationEnabled) ...[
                            const SizedBox(height: 8),
                            _LocalPathRow(
                              label: '运行时',
                              value:
                                  c.localTranslationServerPath ??
                                  '未找到 llama-server.exe',
                              muted: c.localTranslationServerPath == null,
                            ),
                            const SizedBox(height: 4),
                            _LocalPathRow(
                              label: '翻译模型',
                              value:
                                  c.localTranslationModelPath ?? '未找到 GGUF 模型',
                              muted: c.localTranslationModelPath == null,
                            ),
                            if (c.localTranslationSourceLabel != null) ...[
                              const SizedBox(height: 4),
                              _LocalPathRow(
                                label: '来源',
                                value: c.localTranslationSourceLabel!,
                                muted: false,
                              ),
                            ],
                          ],
                          if (c.localTranslationEnabled) ...[
                            const Divider(height: 20, color: LColors.line),
                            _SettingRow(
                              title: '本地翻译并行批次',
                              subtitle: '默认 1；2 / 4 仅对多批较长字幕可能提速，需要 llama-server 并行槽位，显存/内存占用会增加；下次本地翻译任务生效（已实测后默认值见说明）',
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  for (final value in const [1, 2, 4]) ...[
                                    _SettingPill(
                                      label: '$value',
                                      selected:
                                          c.localTranslationConcurrency ==
                                          value,
                                      onTap: () async {
                                        await c.setLocalTranslationConcurrency(
                                          value,
                                        );
                                        if (mounted) setState(() {});
                                      },
                                    ),
                                    if (value != 4) const SizedBox(width: 5),
                                  ],
                                ],
                              ),
                            ),
                            _SettingRow(
                              title: '本地提示词优化',
                              subtitle: '开启时本地翻译会运行识别校对 / 译后润色，质量更好但耗时明显增加；关闭后只做翻译与规则清理，速度更快；云端翻译不受影响',
                              trailing: Switch.adaptive(
                                value: c.localPromptOptimizationEnabled,
                                activeTrackColor: LColors.accent,
                                activeThumbColor: LColors.onAccent,
                                onChanged: (value) async {
                                  await c.setLocalPromptOptimizationEnabled(
                                    value,
                                  );
                                  if (mounted) setState(() {});
                                },
                              ),
                            ),
                          ],
                          if (c.localTestMessage != null) ...[
                            const SizedBox(height: 7),
                            Text(
                              c.localTestMessage!,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: c.localTestOk == true
                                    ? LColors.mint
                                    : c.localTestOk == false
                                    ? LColors.danger
                                    : LColors.muted,
                              ),
                            ),
                          ],
                          const SizedBox(height: 7),
                          const LInfoDisclosure(
                            label: '说明',
                            text: '首次翻译或测试会启动本地模型（可能需要几十秒加载）；退出应用时会结束由 Lumareel 启动的 llama-server。也可用环境变量 LUMAREEL_LLAMA_SERVER / LUMAREEL_LLAMA_MODEL 指定路径。',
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
                              activeTrackColor: LColors.accent,
                              activeThumbColor: LColors.onAccent,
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
                              activeTrackColor: LColors.accent,
                              activeThumbColor: LColors.onAccent,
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
                              activeTrackColor: LColors.accent,
                              activeThumbColor: LColors.onAccent,
                              onChanged: (value) => c.setResumePlayback(value),
                            ),
                          ),
                          const Divider(height: 20, color: LColors.line),
                          _SettingRow(
                            title: '循环播放',
                            subtitle:
                                '${c.loopMode.label}：${c.loopMode.description}',
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (final mode in PlaybackLoopMode.values) ...[
                                  _SettingPill(
                                    label: mode.shortLabel,
                                    selected: c.loopMode == mode,
                                    onTap: () => c.setLoopMode(mode),
                                  ),
                                  if (mode != PlaybackLoopMode.single)
                                    const SizedBox(width: 5),
                                ],
                              ],
                            ),
                          ),
                          const Divider(height: 20, color: LColors.line),
                          _SettingRow(
                            title: '剪贴板视频链接监听',
                            subtitle: '复制视频链接后，在应用右下角弹出播放提示',
                            trailing: Switch.adaptive(
                              value: c.clipboardMonitoring,
                              activeTrackColor: LColors.accent,
                              activeThumbColor: LColors.onAccent,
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
                                Icons.graphic_eq_rounded,
                                size: 18,
                                color: LColors.accent,
                              ),
                              const SizedBox(width: 8),
                              const Text(
                                '播放与声音',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const Spacer(),
                              const LTag(label: '全局偏好', color: LColors.muted),
                            ],
                          ),
                          const SizedBox(height: 8),
                          _SettingRow(
                            title: '音频延迟',
                            subtitle: '口型 / 声音不同步时微调：正值让声音更晚，负值更早；与字幕延迟独立；切换视频与重启后保持。',
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                MiniIconButton(
                                  key: const ValueKey(
                                    'settings-audio-delay-minus',
                                  ),
                                  icon: Icons.remove_rounded,
                                  tooltip: '音频提前 0.1 秒',
                                  onTap: () async {
                                    await c.adjustAudioDelay(-100);
                                    if (mounted) setState(() {});
                                  },
                                  size: 28,
                                  iconSize: 16,
                                ),
                                SizedBox(
                                  width: 60,
                                  child: Text(
                                    formatAudioDelayMs(c.audioDelayMs),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                                MiniIconButton(
                                  key: const ValueKey(
                                    'settings-audio-delay-plus',
                                  ),
                                  icon: Icons.add_rounded,
                                  tooltip: '音频延后 0.1 秒',
                                  onTap: () async {
                                    await c.adjustAudioDelay(100);
                                    if (mounted) setState(() {});
                                  },
                                  size: 28,
                                  iconSize: 16,
                                ),
                                const SizedBox(width: 4),
                                LButton(
                                  key: const ValueKey(
                                    'settings-audio-delay-reset',
                                  ),
                                  label: '归零',
                                  height: 28,
                                  kind: LButtonKind.quiet,
                                  onTap: c.audioDelayMs == 0
                                      ? null
                                      : () async {
                                          await c.resetAudioDelay();
                                          if (mounted) setState(() {});
                                        },
                                ),
                              ],
                            ),
                          ),
                          const Divider(height: 20, color: LColors.line),
                          _SettingRow(
                            title: '按文件响度标签自动调整音量（ReplayGain）',
                            subtitle: '仅对带 ReplayGain / R128 标签的文件生效，不分析音频、不上传；开启时启用 replaygain-clip 限制增益削波；不改变应用音量与静音逻辑。',
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (final mode in ReplayGainMode.values) ...[
                                  _SettingPill(
                                    label: mode.label,
                                    selected: c.replayGainMode == mode,
                                    onTap: () async {
                                      await c.setReplayGainMode(mode);
                                      if (mounted) setState(() {});
                                    },
                                  ),
                                  if (mode != ReplayGainMode.values.last)
                                    const SizedBox(width: 5),
                                ],
                              ],
                            ),
                          ),
                          const Divider(height: 20, color: LColors.line),
                          _SettingRow(
                            title: '播放与性能诊断',
                            subtitle: '查看当前视频的硬解、像素格式、HDR、帧率、丢帧与近似首帧耗时；复制内容不含文件路径、标题或链接。',
                            trailing: LButton(
                              key: const ValueKey('settings-diagnostics-open'),
                              label: '查看诊断…',
                              icon: Icons.monitor_heart_outlined,
                              height: 28,
                              onTap: () =>
                                  showPlaybackDiagnosticsDialog(context, c),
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
                                Icons.gradient_rounded,
                                size: 18,
                                color: LColors.accent,
                              ),
                              const SizedBox(width: 8),
                              const Text(
                                '影调（画面）',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const Spacer(),
                              LButton(
                                key: const ValueKey('settings-tone-open'),
                                label: '编辑全局影调…',
                                icon: Icons.tune_rounded,
                                height: 28,
                                onTap: () => showVideoToneDialog(
                                  context,
                                  c,
                                  globalOnly: true,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '当前全局默认：${videoToneSummary(c.videoToneGlobal)}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: LColors.text,
                            ),
                          ),
                          const SizedBox(height: 4),
                          const LInfoDisclosure(
                            label: '说明',
                            text: '使用 libmpv 原生 5 轴（亮度 / 对比度 / 饱和度 / Gamma / 色相），不改变硬解路径；实时滤镜 / LUT 因兼容性暂时停用。每个视频可在播放页右键 →「画面优化（影调 / LUT）…」单独设置，视频独立设置优先于全局。默认关闭（原片）。',
                          ),
                          const SizedBox(height: 8),
                          _SettingRow(
                            title: 'HDR 保护',
                            subtitle: '默认开启：检测到 HDR 视频时不自动应用全局影调；可在影调面板切到「此视频」显式保存覆盖。关闭后全局影调也会用于 HDR 视频（未做 HDR 实机校验，请自行对比）',
                            trailing: Switch.adaptive(
                              value: c.videoToneHdrGuard,
                              activeTrackColor: LColors.accent,
                              activeThumbColor: LColors.onAccent,
                              onChanged: (value) async {
                                await c.setVideoToneHdrGuard(value);
                                if (mounted) setState(() {});
                              },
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
                                color: LColors.accent,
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
                                label: '管理工具',
                                icon: Icons.build_circle_outlined,
                                height: 28,
                                onTap: () async {
                                  await showToolsManagerDialog(
                                    context,
                                    widget.controller,
                                  );
                                  if (mounted) await _refreshTools();
                                },
                              ),
                              const SizedBox(width: 6),
                              LButton(
                                label: '重新检测',
                                icon: Icons.refresh_rounded,
                                height: 28,
                                kind: LButtonKind.quiet,
                                onTap: _refreshTools,
                              ),
                              const SizedBox(width: 6),
                              LButton(
                                label: '工具目录',
                                icon: Icons.folder_open_rounded,
                                height: 28,
                                kind: LButtonKind.quiet,
                                onTap: widget.controller.openToolsFolder,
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
                                label: '翻译',
                                detail: c.translationEngineLabel,
                                ready: c.translationReady,
                              ),
                            ],
                          ),
                          const Divider(height: 22, color: LColors.line),
                          const Text(
                            '快捷键（播放页、极简全屏与小窗）',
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
                              _KeyHint(keys: 'Space', label: '播放 / 暂停'),
                              _KeyHint(keys: '← / →', label: '后退 / 前进 10 秒'),
                              _KeyHint(keys: '↑ / ↓', label: '音量加 / 减 5%'),
                              _KeyHint(keys: ', / .', label: '逐帧后退 / 前进'),
                              _KeyHint(keys: '[ / ]', label: '字幕延迟 ±0.1s'),
                              _KeyHint(keys: 'T', label: '播放工具面板'),
                              _KeyHint(keys: 'K', label: '书签面板'),
                              _KeyHint(keys: 'P', label: '迷你置顶小窗'),
                              _KeyHint(keys: 'B', label: '极简全屏 / 退出'),
                              _KeyHint(keys: 'L', label: '剧集列表'),
                              _KeyHint(
                                keys: 'PageUp / PageDown',
                                label: '上一集 / 下一集（列表为上一项 / 下一项）',
                              ),
                              _KeyHint(
                                keys: 'Ctrl+Shift+Space',
                                label: '快速打开链接',
                              ),
                              _KeyHint(keys: 'Esc', label: '退出极简 / 关闭弹层'),
                              _KeyHint(keys: 'Enter', label: '显示极简全屏 / 小窗控件'),
                            ],
                          ),
                          const SizedBox(height: 8),
                          const LInfoDisclosure(
                            label: '说明',
                            text: '鼠标：双击画面进入 / 退出极简全屏（小窗双击返回主窗口）· 小窗按住画面拖动窗口、拖动边角改大小 · 长按画面 2× 快进 · 右键画面打开快捷菜单 · 滚轮调节音量 · 单击画面暂停 / 播放。字幕 CC：左键显示 / 隐藏，右键 / 长按打开轨道与样式；循环按钮：左键切换，右键 / 长按直接选择循环方式。',
                          ),
                          const SizedBox(height: 10),
                          const LInfoDisclosure(
                            label: '说明',
                            text: '工具位于应用数据目录的 tools/（ffmpeg、yt-dlp、whisper.cpp 与模型；本地翻译可复用已安装的 Transub Player 的 llama-server + TranslateGemma，或放入相同 tools/）；云端翻译可在上方配置，或读取 LUMAREEL_OPENAI_API_KEY / BASE_URL / MODEL。网页解析规则包位于 resolvers/，在下方管理。',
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
                                Icons.auto_fix_high_rounded,
                                size: 18,
                                color: LColors.accent,
                              ),
                              const SizedBox(width: 8),
                              const Text(
                                '字幕优化配置',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const Spacer(),
                              LButton(
                                label: '管理优化配置',
                                icon: Icons.tune_rounded,
                                height: 28,
                                onTap: () => showSubtitleProfileDialog(
                                  context,
                                  widget.controller,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '当前启用：${c.activeSubtitleProfile.name} · ${c.subtitleProfiles.length} 个配置',
                            style: const TextStyle(
                              fontSize: 12,
                              color: LColors.text,
                            ),
                          ),
                          const SizedBox(height: 4),
                          const LInfoDisclosure(
                            label: '说明',
                            text: '一个场景一个 JSON，按识别 / 翻译 / 译后三阶段配置；支持多包叠加（内置清理最先，自动匹配命中的包按 priority 降序叠加，手动包按顺序追加）、按文件名关键词自动匹配、导入 / 导出与删除。私人配置可填写「识别后校对」和「译后润色」的用户提示词：系统提示词固定要求等长同序 JSON 数组、不增删行、不改时间轴；提示词阶段跟随当前翻译引擎，云端会额外计费，失败时保留优化前文本。',
                          ),
                          const Divider(height: 20, color: LColors.line),
                          _SettingRow(
                            title: '字幕识别音频优化',
                            subtitle: '抽音时进行降噪、动态压缩与峰值限制，尽量保持人声清晰；只影响字幕识别输入，不改原视频。默认「人声优先」；可关闭或改「轻量」；无法真正分离重叠人声',
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (final mode
                                    in SubtitleAudioEnhanceMode.values) ...[
                                  _SettingPill(
                                    label: subtitleAudioEnhanceLabel(mode),
                                    selected:
                                        c.subtitleAudioEnhanceMode == mode,
                                    onTap: () async {
                                      await c.setSubtitleAudioEnhanceMode(mode);
                                      if (mounted) setState(() {});
                                    },
                                  ),
                                  if (mode !=
                                      SubtitleAudioEnhanceMode.values.last)
                                    const SizedBox(width: 5),
                                ],
                              ],
                            ),
                          ),
                          const Divider(height: 20, color: LColors.line),
                          _SettingRow(
                            title: '长音频分段识别',
                            subtitle: '仅本地 Whisper 且约 10 分钟以上生效：分段抽取 16k WAV 并行识别并按时间戳合并，可减少超长视频等待；分界处可能有极少重复/截断；云端 ASR 仍受 25MB 限制',
                            trailing: Switch.adaptive(
                              value: c.longAudioChunkingEnabled,
                              activeTrackColor: LColors.accent,
                              activeThumbColor: LColors.onAccent,
                              onChanged: (value) async {
                                await c.setLongAudioChunkingEnabled(value);
                                if (mounted) setState(() {});
                              },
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
                                Icons.extension_outlined,
                                size: 18,
                                color: LColors.accent,
                              ),
                              const SizedBox(width: 8),
                              const Text(
                                '网页播放解析',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const Spacer(),
                              LButton(
                                label: '管理解析提供方',
                                icon: Icons.tune_rounded,
                                height: 28,
                                onTap: () => showWebResolverDialog(
                                  context,
                                  widget.controller,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          const LInfoDisclosure(
                            label: '说明',
                            text: 'yt-dlp 不支持的自定义播放页，会按优先级尝试内置提供方与 resolvers/ 目录中的 JSON 规则包；规则包只做声明式匹配与提取，不执行代码。可管理启停、优先级、导入 / 删除规则包并测试 URL。',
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
                                Icons.download_for_offline_outlined,
                                size: 18,
                                color: LColors.accent,
                              ),
                              const SizedBox(width: 8),
                              const Text(
                                '下载并发',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const Spacer(),
                              LTag(
                                label: c.downloadConcurrency > 1
                                    ? '同时 ${c.downloadConcurrency} 个任务'
                                    : '逐个下载',
                                color: LColors.muted,
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          const LInfoDisclosure(
                            label: '说明',
                            text: '暂停 / 继续沿用 yt-dlp 断点续传；同时下载的任务会共享带宽。普通 MP4 单文件仍是单连接，多段并行需要外部下载器，目前未接入。',
                          ),
                          const SizedBox(height: 6),
                          _SettingRow(
                            title: '同时下载任务数',
                            subtitle: '1 = 按顺序逐个下载；2–4 可同时下载多个任务 / 剧集',
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (final value in const [1, 2, 3, 4]) ...[
                                  _SettingPill(
                                    label: '$value',
                                    selected: c.downloadConcurrency == value,
                                    onTap: () =>
                                        c.setDownloadConcurrency(value),
                                  ),
                                  if (value != 4) const SizedBox(width: 5),
                                ],
                              ],
                            ),
                          ),
                          const Divider(height: 20, color: LColors.line),
                          _SettingRow(
                            title: 'HLS / DASH 分片并发数',
                            subtitle:
                                '仅 HLS / DASH 分段流生效，对普通 MP4 无影响；下次开始 / 继续的任务生效',
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (final value in const [1, 2, 4, 8]) ...[
                                  _SettingPill(
                                    label: value == 1 ? '关' : '$value',
                                    selected: c.downloadFragments == value,
                                    onTap: () => c.setDownloadFragments(value),
                                  ),
                                  if (value != 8) const SizedBox(width: 5),
                                ],
                              ],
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
                                Icons.cloud_outlined,
                                size: 18,
                                color: LColors.accent,
                              ),
                              const SizedBox(width: 8),
                              const Text(
                                '云端翻译与识别（OpenAI 兼容）',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 8),
                              const LTag(
                                label: 'OpenAI 兼容',
                                color: LColors.muted,
                              ),
                              const Spacer(),
                              LTag(
                                label: c.cloudTranslationReady
                                    ? '已配置 · ${c.cloudKeySourceLabel}'
                                    : '未配置',
                                color: c.cloudTranslationReady
                                    ? LColors.mint
                                    : LColors.amber,
                                dot: true,
                              ),
                            ],
                          ),
                          const SizedBox(height: 7),
                          const LInfoDisclosure(
                            label: '说明',
                            text: '这里的 API Key / Base URL 同时供云端翻译与云端识别使用；字幕工坊顶部可分别切换「翻译引擎」和「识别引擎」。只有明确选择云端引擎时才会调用云端并计费。API Key 保存在系统安全存储（Windows DPAPI / macOS Keychain），不写入 SQLite；未保存时回退到 LUMAREEL_OPENAI_API_KEY 环境变量。',
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _cloudKeyController,
                            obscureText: _obscureCloudKey,
                            style: const TextStyle(fontSize: 12.5),
                            decoration:
                                _cloudFieldDecoration(
                                  c.cloudTranslationReady
                                      ? 'API Key 已配置（${c.cloudKeySourceLabel}），留空保持不变'
                                      : 'API Key（sk-...）',
                                ).copyWith(
                                  suffixIcon: IconButton(
                                    icon: Icon(
                                      _obscureCloudKey
                                          ? Icons.visibility_outlined
                                          : Icons.visibility_off_outlined,
                                      size: 17,
                                    ),
                                    tooltip: _obscureCloudKey
                                        ? '显示 API Key'
                                        : '隐藏 API Key',
                                    onPressed: () => setState(
                                      () =>
                                          _obscureCloudKey = !_obscureCloudKey,
                                    ),
                                  ),
                                ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: TextField(
                                  controller: _cloudBaseController,
                                  style: const TextStyle(fontSize: 12.5),
                                  decoration: _cloudFieldDecoration(
                                    'Base URL，例如 https://api.openai.com/v1',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                flex: 2,
                                child: TextField(
                                  controller: _cloudModelController,
                                  style: const TextStyle(fontSize: 12.5),
                                  decoration: _cloudFieldDecoration(
                                    '模型，例如 gpt-4o-mini',
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: TextField(
                                  controller: _cloudAsrBaseController,
                                  style: const TextStyle(fontSize: 12.5),
                                  decoration: _cloudFieldDecoration(
                                    'ASR Base URL（可选，留空复用上方 Base URL）',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                flex: 2,
                                child: TextField(
                                  controller: _cloudAsrModelController,
                                  style: const TextStyle(fontSize: 12.5),
                                  decoration: _cloudFieldDecoration(
                                    'ASR 模型，例如 whisper-1',
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          const LInfoDisclosure(
                            label: '说明',
                            text: '云端识别使用 OpenAI 兼容 POST /audio/transcriptions，模型需支持返回分段时间戳（如 whisper-1 / whisper-large-v3）。识别引擎在字幕工坊顶部切换；只在选择「云端 ASR」时上传音频并按服务商计费。',
                          ),
                          const SizedBox(height: 9),
                          Row(
                            children: [
                              LButton(
                                label: '保存配置',
                                icon: Icons.save_outlined,
                                height: 32,
                                kind: LButtonKind.primary,
                                onTap: _saveCloud,
                              ),
                              const SizedBox(width: 6),
                              LButton(
                                label: '测试连接',
                                icon: Icons.wifi_tethering_rounded,
                                height: 32,
                                onTap: c.cloudTesting ? null : _testCloud,
                              ),
                              const SizedBox(width: 6),
                              LButton(
                                label: '清除密钥',
                                icon: Icons.key_off_outlined,
                                height: 32,
                                kind: LButtonKind.quiet,
                                onTap: c.cloudTranslationReady
                                    ? _clearCloud
                                    : null,
                              ),
                              const Spacer(),
                              if (c.cloudTesting)
                                const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: LColors.accent,
                                  ),
                                ),
                            ],
                          ),
                          if (c.cloudTestMessage != null) ...[
                            const SizedBox(height: 7),
                            Text(
                              c.cloudTestMessage!,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: c.cloudTestOk == true
                                    ? LColors.mint
                                    : c.cloudTestOk == false
                                    ? LColors.danger
                                    : LColors.muted,
                              ),
                            ),
                          ],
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
                                Icons.videocam_outlined,
                                size: 18,
                                color: LColors.accent,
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
                              activeTrackColor: LColors.accent,
                              activeThumbColor: LColors.onAccent,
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
                              activeTrackColor: LColors.accent,
                              activeThumbColor: LColors.onAccent,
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
                                color: LColors.accent,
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
                              activeTrackColor: LColors.accent,
                              activeThumbColor: LColors.onAccent,
                              onChanged: (value) => c.setMinimizeToTray(value),
                            ),
                          ),
                          const Divider(height: 20, color: LColors.line),
                          _SettingRow(
                            title: '关闭时最小化到托盘',
                            subtitle: '点关闭按钮不退出；从托盘菜单选择「退出 Lumareel」才结束进程',
                            trailing: Switch.adaptive(
                              value: c.closeToTray,
                              activeTrackColor: LColors.accent,
                              activeThumbColor: LColors.onAccent,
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
                            value:
                                '$lumareelVersionShort · 极简全屏按钮统一切换进入 / 退出、与 Esc 一致；顶栏提示改为「本地播放模式」（仅说明本地播放，不代表工具 / 模型就绪）',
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
                            value: 'Windows 已实测 · macOS 配置就绪（未实机）',
                          ),
                          const _InfoLine(
                            label: '许可证',
                            value: '见 THIRD_PARTY_NOTICES.md',
                          ),
                          const SizedBox(height: 8),
                          const LInfoDisclosure(
                            label: '说明',
                            text: '本地/在线播放、字幕工坊（本地 Whisper 识别 + 本地 llama-server 翻译 / 云端翻译）、书签与字幕样式、音轨切换与逐帧步进、媒体库搜索筛选与排序、右键快捷菜单与鼠标手势、A-B 步骤条与长按倍速、工具与模型下载管理、视频列表与剧集、下载、播放工具、剪贴板与快速打开、极简全屏、悬停帧预览、录制片段、系统托盘、睡眠定时、迷你置顶小窗、Windows 安装程序（简体中文 / 英文向导）与视频文件“打开方式”注册均已接入。',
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

class _SettingRow extends StatefulWidget {
  const _SettingRow({
    required this.title,
    required this.subtitle,
    required this.trailing,
  });

  final String title;
  final String subtitle;
  final Widget trailing;

  @override
  State<_SettingRow> createState() => _SettingRowState();
}

class _SettingRowState extends State<_SettingRow> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final hasSubtitle = widget.subtitle.trim().isNotEmpty;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      widget.title,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  if (hasSubtitle) ...[
                    const SizedBox(width: 3),
                    Tooltip(
                      message: _expanded ? '收起说明' : '查看说明',
                      child: Material(
                        color: Colors.transparent,
                        borderRadius: BorderRadius.circular(6),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          mouseCursor: SystemMouseCursors.click,
                          onTap: () => setState(() => _expanded = !_expanded),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 2,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _expanded
                                      ? Icons.expand_less_rounded
                                      : Icons.info_outline_rounded,
                                  size: 13,
                                  color: _expanded
                                      ? LColors.accent
                                      : LColors.muted2,
                                ),
                                const SizedBox(width: 2),
                                Text(
                                  _expanded ? '收起' : '说明',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: _expanded
                                        ? LColors.accent
                                        : LColors.muted2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              if (hasSubtitle && _expanded) ...[
                const SizedBox(height: 4),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                  decoration: BoxDecoration(
                    color: LColors.panelSoft,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: LColors.line),
                  ),
                  child: Text(
                    widget.subtitle,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: LColors.muted2,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 10),
        widget.trailing,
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
      color: selected ? LColors.accentSoft : LColors.panelSoft,
      borderRadius: BorderRadius.circular(7),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        onTap: onTap,
        child: Container(
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: selected
                  ? LColors.accent.withValues(alpha: 0.22)
                  : LColors.line,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? LColors.accent : LColors.muted,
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

InputDecoration _cloudFieldDecoration(String hint) => InputDecoration(
  hintText: hint,
  hintStyle: const TextStyle(fontSize: 12, color: LColors.muted2),
  filled: true,
  fillColor: const Color(0xFF121417),
  isDense: true,
  contentPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 11),
  suffixIconConstraints: const BoxConstraints(minWidth: 34, minHeight: 32),
  border: OutlineInputBorder(
    borderRadius: BorderRadius.circular(9),
    borderSide: const BorderSide(color: LColors.line),
  ),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(9),
    borderSide: const BorderSide(color: LColors.line),
  ),
  focusedBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(9),
    borderSide: BorderSide(color: LColors.accent.withValues(alpha: 0.5)),
  ),
);

class _LocalPathRow extends StatelessWidget {
  const _LocalPathRow({
    required this.label,
    required this.value,
    required this.muted,
  });

  final String label;
  final String value;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 64,
          child: Text(
            label,
            style: const TextStyle(fontSize: 11.5, color: LColors.muted2),
          ),
        ),
        Expanded(
          child: Tooltip(
            message: value,
            waitDuration: const Duration(milliseconds: 350),
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontFamily: 'monospace',
                color: muted ? LColors.muted2 : LColors.muted,
              ),
            ),
          ),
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
