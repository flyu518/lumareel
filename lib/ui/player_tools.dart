// ignore_for_file: deprecated_member_use

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../app_controller.dart';
import '../models/bookmark.dart';
import '../services/playback_extras.dart';
import '../services/sleep_timer.dart';
import '../services/subtitle_timing.dart';
import '../services/video_tone.dart';
import '../theme.dart';
import 'bookmarks_dialog.dart';
import 'playback_extras_dialog.dart';
import 'segments_dialog.dart';
import 'video_tone_dialog.dart';
import 'draggable_dialog.dart';
import 'widgets.dart';

String _fmtMs(int ms) {
  final total = ms < 0 ? 0 : ms ~/ 1000;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '${two(h)}:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

Future<void> showPlayerToolsDialog(
  BuildContext context,
  LumareelController controller,
) async {
  final media = controller.current;
  if (media == null) {
    controller.setSection(AppSection.player);
    return;
  }
  final hostContext = context;

  await showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setState) {
          return DraggableDialog(
            backgroundColor: LColors.panel,
            insetPadding: const EdgeInsets.all(24),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: const BorderSide(color: LColors.line),
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 520,
                maxHeight: (MediaQuery.sizeOf(context).height - 80).clamp(
                  360.0,
                  780.0,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.tune_rounded,
                              size: 18,
                              color: LColors.accent,
                            ),
                            const SizedBox(width: 7),
                            const Text(
                              '播放工具',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const Spacer(),
                            MiniIconButton(
                              icon: Icons.close_rounded,
                              tooltip: '关闭',
                              onTap: () => Navigator.of(dialogContext).pop(),
                              size: 28,
                              iconSize: 17,
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          media.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: LColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: LColors.line),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 15),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _QuickToneSection(
                            controller: controller,
                            onOpenPanel: () {
                              Navigator.of(dialogContext).pop();
                              unawaited(
                                showVideoToneDialog(hostContext, controller),
                              );
                            },
                            onChanged: () {
                              if (dialogContext.mounted) setState(() {});
                            },
                          ),
                          const Divider(height: 22, color: LColors.line),
                          if (controller.lastScreenshotPath != null) ...[
                            _SavedFileRow(
                              icon: Icons.image_outlined,
                              label: '最近截图',
                              path: controller.lastScreenshotPath!,
                              actionLabel: '查看',
                              onOpen: () => controller.openSavedFile(
                                controller.lastScreenshotPath!,
                              ),
                              onReveal: () => controller.revealSavedFile(
                                controller.lastScreenshotPath!,
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],
                          Row(
                            children: [
                              LButton(
                                label: '截图当前帧',
                                icon: Icons.photo_camera_outlined,
                                height: 34,
                                kind: LButtonKind.primary,
                                onTap: () async {
                                  Navigator.of(dialogContext).pop();
                                  await controller.takeScreenshot();
                                },
                              ),
                              const SizedBox(width: 8),
                              const Expanded(
                                child: Text(
                                  '保存为 PNG 到「文档 / Lumareel / Screenshots」；当前帧位置与画面同步。',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: LColors.muted2,
                                    height: 1.45,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              const Text(
                                '录制片段',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 7),
                              LTag(
                                label: controller.recording
                                    ? '录制中'
                                    : controller.recordingBusy
                                    ? '保存中'
                                    : '当前视频流',
                                color: controller.recording
                                    ? _recCoral
                                    : controller.recordingBusy
                                    ? _recCalm
                                    : LColors.muted,
                                dot: controller.recording,
                              ),
                              const Spacer(),
                              _FormatChip(
                                label: 'MP4',
                                selected: controller.recordingFormat == 'mp4',
                                onTap: () {
                                  controller.setRecordingFormat('mp4');
                                  setState(() {});
                                },
                              ),
                              const SizedBox(width: 5),
                              _FormatChip(
                                label: 'GIF',
                                selected: controller.recordingFormat == 'gif',
                                onTap: () {
                                  controller.setRecordingFormat('gif');
                                  setState(() {});
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 9),
                          Row(
                            children: [
                              _RecordActionButton(
                                recording: controller.recording,
                                busy: controller.recordingBusy,
                                onTap: () async {
                                  Navigator.of(dialogContext).pop();
                                  if (controller.recording) {
                                    await controller.stopRecording();
                                  } else {
                                    await controller.startRecording();
                                  }
                                },
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  controller.recording
                                      ? '正在录制，停止后保存到「文档 / Lumareel / Recordings」。'
                                      : '从当前播放位置录到停止位置，保持播放即可；停止后自动保存。',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: LColors.muted2,
                                    height: 1.45,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 7),
                          Row(
                            children: [
                              _ToggleChip(
                                label: controller.hasSubtitles
                                    ? '烧录当前字幕'
                                    : '烧录当前字幕（未加载）',
                                value: controller.recordSubtitles,
                                onChanged: (value) {
                                  controller.setRecordSubtitles(value);
                                  setState(() {});
                                },
                              ),
                              const SizedBox(width: 8),
                              MiniIconButton(
                                icon: Icons.folder_open_rounded,
                                tooltip: '打开录制文件夹',
                                onTap: () => controller.openRecordingsFolder(),
                                size: 28,
                                iconSize: 15,
                              ),
                              const SizedBox(width: 5),
                              const Expanded(
                                child: Text(
                                  'MP4 保留音频；GIF 无音频。录制前请保持播放。',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: LColors.muted2,
                                    height: 1.45,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (controller.recordingError != null) ...[
                            const SizedBox(height: 7),
                            Text(
                              controller.recordingError!,
                              style: const TextStyle(
                                fontSize: 12,
                                color: _recCoral,
                              ),
                            ),
                          ],
                          if (controller.recordingOutputPath != null &&
                              !controller.recording &&
                              !controller.recordingBusy) ...[
                            const SizedBox(height: 7),
                            _SavedFileRow(
                              icon: Icons.movie_creation_outlined,
                              label: '最近录制',
                              path: controller.recordingOutputPath!,
                              actionLabel: '播放',
                              onOpen: () => controller.openSavedFile(
                                controller.recordingOutputPath!,
                              ),
                              onReveal: () => controller.revealSavedFile(
                                controller.recordingOutputPath!,
                              ),
                            ),
                          ],
                          const Divider(height: 22, color: LColors.line),
                          Row(
                            children: [
                              const Text(
                                '字幕样式与延迟',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 7),
                              LTag(
                                label: formatSubtitleDelay(
                                  controller.subtitleDelayMs,
                                ),
                                color: controller.subtitleDelayMs == 0
                                    ? LColors.muted
                                    : LColors.mint,
                                dot: controller.subtitleDelayMs != 0,
                              ),
                              const Spacer(),
                              _ToggleChip(
                                label: '描边',
                                value: controller.subtitleOutline,
                                onChanged: (value) {
                                  controller.setSubtitleOutline(value);
                                  setState(() {});
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              const SizedBox(
                                width: 38,
                                child: Text(
                                  '延迟',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: LColors.muted,
                                  ),
                                ),
                              ),
                              MiniIconButton(
                                icon: Icons.remove_rounded,
                                tooltip: '字幕提前 0.1 秒',
                                onTap: () {
                                  controller.adjustSubtitleDelay(-100);
                                  setState(() {});
                                },
                                size: 28,
                                iconSize: 16,
                              ),
                              SizedBox(
                                width: 58,
                                child: Text(
                                  formatSubtitleDelay(
                                    controller.subtitleDelayMs,
                                  ),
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
                                icon: Icons.add_rounded,
                                tooltip: '字幕延后 0.1 秒',
                                onTap: () {
                                  controller.adjustSubtitleDelay(100);
                                  setState(() {});
                                },
                                size: 28,
                                iconSize: 16,
                              ),
                              const SizedBox(width: 6),
                              LButton(
                                label: '归零',
                                height: 28,
                                kind: LButtonKind.quiet,
                                onTap: controller.subtitleDelayMs == 0
                                    ? null
                                    : () {
                                        controller.resetSubtitleDelay();
                                        setState(() {});
                                      },
                              ),
                              const Spacer(),
                              Text(
                                controller.hasSubtitles ? '实时生效' : '未加载字幕',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: LColors.muted2,
                                ),
                              ),
                            ],
                          ),
                          _ToolSliderRow(
                            label: '字号',
                            value: controller.subtitleFontSize.clamp(
                              16.0,
                              44.0,
                            ),
                            min: 16,
                            max: 44,
                            divisions: 28,
                            valueLabel:
                                '${controller.subtitleFontSize.round()}px',
                            onChanged: (value) {
                              controller.previewSubtitleFontSize(value);
                              setState(() {});
                            },
                            onChangeEnd: (value) async {
                              controller.previewSubtitleFontSize(value);
                              await controller.saveSubtitleStyle();
                            },
                          ),
                          _ToolSliderRow(
                            label: '位置',
                            value: controller.subtitlePosition.clamp(
                              0.0,
                              100.0,
                            ),
                            min: 0,
                            max: 100,
                            divisions: 20,
                            valueLabel: _subtitlePositionLabel(
                              controller.subtitlePosition,
                            ),
                            onChanged: (value) {
                              controller.previewSubtitlePosition(value);
                              setState(() {});
                            },
                            onChangeEnd: (value) async {
                              controller.previewSubtitlePosition(value);
                              await controller.saveSubtitleStyle();
                            },
                          ),
                          const Text(
                            '字幕样式、延迟和字号是全局播放偏好；位置 0% 贴近画面底部（默认），100% 靠上，拖动即时生效。延迟 +0.5s 表示字幕晚 0.5 秒出现，[ / ] 每次调整 0.1 秒。字幕文件与轨道则在播放页字幕按钮或「视频设置 → 字幕」中管理。',
                            style: TextStyle(
                              fontSize: 11,
                              color: LColors.muted2,
                              height: 1.45,
                            ),
                          ),
                          const Divider(height: 22, color: LColors.line),
                          Row(
                            children: [
                              const Icon(
                                Icons.audiotrack_rounded,
                                size: 17,
                                color: LColors.muted,
                              ),
                              const SizedBox(width: 6),
                              const Text(
                                '音轨',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 7),
                              LTag(
                                label: controller.audioTracks.isEmpty
                                    ? '无可用音轨'
                                    : '${controller.audioTracks.length} 条',
                                color: controller.audioTracks.length > 1
                                    ? LColors.mint
                                    : LColors.muted,
                                dot: controller.audioTracks.length > 1,
                              ),
                              const Spacer(),
                              if (controller.audioTracks.length > 1)
                                const Text(
                                  '切换立即生效',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: LColors.muted2,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          if (controller.audioTracks.isEmpty)
                            const Text(
                              '当前媒体没有可切换的音轨；多音轨 MKV / MP4 会显示在这里。',
                              style: TextStyle(
                                fontSize: 11,
                                color: LColors.muted2,
                                height: 1.45,
                              ),
                            )
                          else
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final track in controller.audioTracks)
                                  _FormatChip(
                                    label: track.displayName,
                                    selected:
                                        controller.selectedAudioTrackId ==
                                        track.id,
                                    onTap: () async {
                                      await controller.selectAudioTrack(
                                        track.id,
                                      );
                                      if (dialogContext.mounted) {
                                        setState(() {});
                                      }
                                    },
                                  ),
                              ],
                            ),
                          const SizedBox(height: 6),
                          Text(
                            controller.currentAudioTrackRemembered
                                ? '已记住此视频上次选择的音轨；再次打开或重新加载时会自动恢复（仅本地媒体）。'
                                : '多音轨视频选择一次后会自动记住，下次打开或重新加载时恢复；远程 / 临时下载不写入记忆。',
                            style: const TextStyle(
                              fontSize: 11,
                              color: LColors.muted2,
                              height: 1.45,
                            ),
                          ),
                          const Divider(height: 22, color: LColors.line),
                          Row(
                            children: [
                              const Icon(
                                Icons.graphic_eq_rounded,
                                size: 17,
                                color: LColors.muted,
                              ),
                              const SizedBox(width: 6),
                              const Text(
                                '音频延迟与响度',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 7),
                              LTag(
                                label: formatAudioDelayMs(
                                  controller.audioDelayMs,
                                ),
                                color: controller.audioDelayMs == 0
                                    ? LColors.muted
                                    : LColors.mint,
                                dot: controller.audioDelayMs != 0,
                              ),
                              const Spacer(),
                              const Text(
                                '全局偏好',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: LColors.muted2,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              const SizedBox(
                                width: 38,
                                child: Text(
                                  '延迟',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: LColors.muted,
                                  ),
                                ),
                              ),
                              MiniIconButton(
                                key: const ValueKey('audio-delay-minus'),
                                icon: Icons.remove_rounded,
                                tooltip: '音频提前 0.1 秒（声音更早）',
                                onTap: () async {
                                  await controller.adjustAudioDelay(-100);
                                  if (dialogContext.mounted) setState(() {});
                                },
                                size: 28,
                                iconSize: 16,
                              ),
                              SizedBox(
                                width: 64,
                                child: Text(
                                  formatAudioDelayMs(controller.audioDelayMs),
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
                                key: const ValueKey('audio-delay-plus'),
                                icon: Icons.add_rounded,
                                tooltip: '音频延后 0.1 秒（声音更晚）',
                                onTap: () async {
                                  await controller.adjustAudioDelay(100);
                                  if (dialogContext.mounted) setState(() {});
                                },
                                size: 28,
                                iconSize: 16,
                              ),
                              const SizedBox(width: 6),
                              LButton(
                                key: const ValueKey('audio-delay-reset'),
                                label: '归零',
                                height: 28,
                                kind: LButtonKind.quiet,
                                onTap: controller.audioDelayMs == 0
                                    ? null
                                    : () async {
                                        await controller.resetAudioDelay();
                                        if (dialogContext.mounted) {
                                          setState(() {});
                                        }
                                      },
                              ),
                              const Spacer(),
                              const Text(
                                '正值 = 声音更晚',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: LColors.muted2,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(
                                width: 38,
                                child: Padding(
                                  padding: EdgeInsets.only(top: 5),
                                  child: Text(
                                    '响度',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: LColors.muted,
                                    ),
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Wrap(
                                  spacing: 5,
                                  runSpacing: 6,
                                  children: [
                                    for (final mode in ReplayGainMode.values)
                                      _FormatChip(
                                        label: mode.label,
                                        selected:
                                            controller.replayGainMode == mode,
                                        onTap: () async {
                                          await controller.setReplayGainMode(
                                            mode,
                                          );
                                          if (dialogContext.mounted) {
                                            setState(() {});
                                          }
                                        },
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              const Padding(
                                padding: EdgeInsets.only(top: 4),
                                child: Text(
                                  'ReplayGain',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: LColors.muted2,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            '音频延迟与字幕延迟相互独立；正值让声音更晚，负值更早。ReplayGain 仅对带响度标签的文件生效，不分析、不上传；开启时自动限制增益削波，应用音量与静音逻辑不变。',
                            style: TextStyle(
                              fontSize: 11,
                              color: LColors.muted2,
                              height: 1.45,
                            ),
                          ),
                          const Divider(height: 22, color: LColors.line),
                          Row(
                            children: [
                              const Icon(
                                Icons.speed_rounded,
                                size: 17,
                                color: LColors.muted,
                              ),
                              const SizedBox(width: 6),
                              const Text(
                                '播放速度',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 7),
                              LTag(
                                label: formatPlaybackSpeed(controller.speed),
                                color: controller.speed == 1.0
                                    ? LColors.muted
                                    : LColors.accent,
                                dot: controller.speed != 1.0,
                              ),
                              const Spacer(),
                              LButton(
                                key: const ValueKey('tools-speed-panel'),
                                label: '倍速面板…',
                                icon: Icons.open_in_new_rounded,
                                height: 28,
                                onTap: () {
                                  Navigator.of(dialogContext).pop();
                                  unawaited(
                                    showSpeedDialog(hostContext, controller),
                                  );
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final preset in const [
                                0.5,
                                0.75,
                                1.0,
                                1.25,
                                1.5,
                                2.0,
                                2.5,
                                3.0,
                              ])
                                _FormatChip(
                                  label: formatPlaybackSpeed(preset),
                                  selected:
                                      (controller.speed - preset).abs() < 0.005,
                                  onTap: () async {
                                    await controller.setSpeed(preset);
                                    if (dialogContext.mounted) setState(() {});
                                  },
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            '底栏倍速按钮仍按原 0.75 / 1.0 / 1.25 / 1.5 / 2.0 循环；长按画面 2× 后松开恢复原速；倍速面板支持 0.25×–3.0× 细调。',
                            style: TextStyle(
                              fontSize: 11,
                              color: LColors.muted2,
                              height: 1.45,
                            ),
                          ),
                          const Divider(height: 22, color: LColors.line),
                          Row(
                            children: [
                              const Icon(
                                Icons.slow_motion_video_rounded,
                                size: 17,
                                color: LColors.muted,
                              ),
                              const SizedBox(width: 6),
                              const Text(
                                '逐帧与精确跳转',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const Spacer(),
                              const Text(
                                '逐帧会自动暂停',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: LColors.muted2,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              LButton(
                                label: '-1 帧',
                                icon: Icons.chevron_left_rounded,
                                height: 30,
                                onTap: () async {
                                  await controller.stepFrame(-1);
                                  if (dialogContext.mounted) setState(() {});
                                },
                              ),
                              LButton(
                                label: '+1 帧',
                                icon: Icons.chevron_right_rounded,
                                height: 30,
                                onTap: () async {
                                  await controller.stepFrame(1);
                                  if (dialogContext.mounted) setState(() {});
                                },
                              ),
                              LButton(
                                label: '-0.1 秒',
                                height: 30,
                                kind: LButtonKind.quiet,
                                onTap: () async {
                                  await controller.seekByMilliseconds(-100);
                                  if (dialogContext.mounted) setState(() {});
                                },
                              ),
                              LButton(
                                label: '+0.1 秒',
                                height: 30,
                                kind: LButtonKind.quiet,
                                onTap: () async {
                                  await controller.seekByMilliseconds(100);
                                  if (dialogContext.mounted) setState(() {});
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          const Text(
                            '快捷键 , / . 每次后退 / 前进一帧；±0.1 秒用于精确微调。',
                            style: TextStyle(
                              fontSize: 11,
                              color: LColors.muted2,
                              height: 1.45,
                            ),
                          ),
                          const Divider(height: 22, color: LColors.line),
                          Row(
                            children: [
                              const Icon(
                                Icons.list_alt_rounded,
                                size: 17,
                                color: LColors.muted,
                              ),
                              const SizedBox(width: 6),
                              const Text(
                                '章节',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 7),
                              LTag(
                                label: controller.chapters.isEmpty
                                    ? '无章节'
                                    : '${controller.chapters.length} 章',
                                color: controller.chapters.isEmpty
                                    ? LColors.muted
                                    : LColors.mint,
                                dot: controller.chapters.isNotEmpty,
                              ),
                              const Spacer(),
                              LButton(
                                key: const ValueKey('tools-chapters-panel'),
                                label: '章节面板…',
                                icon: Icons.open_in_new_rounded,
                                height: 28,
                                onTap: () {
                                  Navigator.of(dialogContext).pop();
                                  unawaited(
                                    showChaptersDialog(hostContext, controller),
                                  );
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              LButton(
                                key: const ValueKey('tools-chapter-previous'),
                                label: '上一章',
                                icon: Icons.skip_previous_rounded,
                                height: 28,
                                kind: LButtonKind.quiet,
                                onTap: () async {
                                  await controller.goToPreviousChapter();
                                  if (dialogContext.mounted) setState(() {});
                                },
                              ),
                              const SizedBox(width: 4),
                              LButton(
                                key: const ValueKey('tools-chapter-next'),
                                label: '下一章',
                                icon: Icons.skip_next_rounded,
                                height: 28,
                                kind: LButtonKind.quiet,
                                onTap: () async {
                                  await controller.goToNextChapter();
                                  if (dialogContext.mounted) setState(() {});
                                },
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: ValueListenableBuilder<int>(
                                  valueListenable: controller.playheadTick,
                                  builder: (_, _, _) {
                                    final chapters = controller.chapters;
                                    if (chapters.isEmpty) {
                                      return const Text(
                                        '当前视频没有内嵌章节',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: LColors.muted2,
                                        ),
                                      );
                                    }
                                    final current = controller.currentChapter;
                                    return Text(
                                      current == null
                                          ? '尚未进入第一章'
                                          : '当前：${current.displayTitle}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: LColors.muted,
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            '有内嵌章节的 MKV / MP4 会自动读取并在时间轴显示刻度；点击章节跳转，不会自动跳过，也不影响 A-B 与片头片尾。',
                            style: TextStyle(
                              fontSize: 11,
                              color: LColors.muted2,
                              height: 1.45,
                            ),
                          ),
                          const Divider(height: 22, color: LColors.line),
                          Row(
                            children: [
                              const Text(
                                '书签',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 7),
                              LTag(
                                label: controller.bookmarks.isEmpty
                                    ? '暂无'
                                    : '${controller.bookmarks.length} 个',
                                color: controller.bookmarks.isEmpty
                                    ? LColors.muted
                                    : LColors.mint,
                                dot: controller.bookmarks.isNotEmpty,
                              ),
                              const Spacer(),
                              LButton(
                                label:
                                    '在 ${_fmtMs(controller.position.inMilliseconds)} 添加',
                                icon: Icons.bookmark_add_outlined,
                                height: 30,
                                onTap: media.isRemote
                                    ? null
                                    : () async {
                                        final created = await controller
                                            .addBookmark();
                                        if (created != null &&
                                            dialogContext.mounted) {
                                          setState(() {});
                                        }
                                      },
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  controller.bookmarks.isEmpty
                                      ? '在进度条上留下标记，之后可随时跳回；按 M 也可快速添加。'
                                      : '最近书签（按时间排序）· 点击时间或播放按钮跳转',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: LColors.muted2,
                                    height: 1.45,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              LButton(
                                label: '书签面板',
                                icon: Icons.bookmarks_outlined,
                                height: 28,
                                kind: LButtonKind.quiet,
                                onTap: () {
                                  Navigator.of(dialogContext).pop();
                                  showBookmarksDialog(hostContext, controller);
                                },
                              ),
                            ],
                          ),
                          if (controller.bookmarks.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            for (final bookmark in controller.bookmarks.take(4))
                              _MiniBookmarkRow(
                                bookmark: bookmark,
                                onJump: () {
                                  Navigator.of(dialogContext).pop();
                                  controller.seekToBookmark(bookmark);
                                },
                                onDelete: () async {
                                  await controller.deleteBookmark(bookmark.id);
                                  if (dialogContext.mounted) setState(() {});
                                },
                              ),
                            if (controller.bookmarks.length > 4)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  '还有 ${controller.bookmarks.length - 4} 个书签，打开书签面板查看全部。',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: LColors.muted2,
                                  ),
                                ),
                              ),
                          ],
                          const Divider(height: 22, color: LColors.line),
                          Row(
                            children: [
                              const Icon(
                                Icons.bedtime_outlined,
                                size: 17,
                                color: LColors.blue,
                              ),
                              const SizedBox(width: 7),
                              const Text(
                                '睡眠定时',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 7),
                              if (controller.sleepActive)
                                LTag(
                                  label: controller.sleepAtEnd
                                      ? '播完暂停'
                                      : formatSleepRemaining(
                                          controller.sleepRemaining ??
                                              Duration.zero,
                                        ),
                                  color: LColors.blue,
                                  dot: true,
                                ),
                              const Spacer(),
                              if (controller.sleepActive)
                                LButton(
                                  label: '取消定时',
                                  height: 28,
                                  kind: LButtonKind.quiet,
                                  onTap: () {
                                    controller.cancelSleepTimer();
                                    setState(() {});
                                  },
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final minutes in const [15, 30, 60, 90])
                                LButton(
                                  label: '$minutes 分钟',
                                  height: 30,
                                  kind: LButtonKind.quiet,
                                  onTap: () {
                                    controller.startSleepTimer(
                                      Duration(minutes: minutes),
                                    );
                                    setState(() {});
                                  },
                                ),
                              LButton(
                                label: '当前视频播完',
                                height: 30,
                                kind: controller.sleepAtEnd
                                    ? LButtonKind.primary
                                    : LButtonKind.quiet,
                                onTap: () {
                                  controller.setSleepAtEnd();
                                  setState(() {});
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          const Text(
                            '到时间后自动暂停；倒计时显示在标题栏，点击即可取消。选择「当前视频播完」会在本片结束时暂停，不自动连播。',
                            style: TextStyle(
                              fontSize: 11,
                              color: LColors.muted2,
                              height: 1.45,
                            ),
                          ),
                          const Divider(height: 22, color: LColors.line),
                          Row(
                            children: [
                              const Text(
                                '片头与片尾',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 7),
                              const LTag(label: '按视频单独保存', color: LColors.mint),
                              const Spacer(),
                              LButton(
                                label: '在进度条上选点',
                                icon: Icons.timeline_rounded,
                                height: 30,
                                tooltip: '关闭弹窗，在播放页真实进度条上拖动两个点并预览画面',
                                onTap: () {
                                  Navigator.of(dialogContext).pop();
                                  unawaited(
                                    beginSegmentsInline(controller, media),
                                  );
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          Text(
                            controller.inheritedSegmentsSourceFor(media) != null
                                ? '当前临时继承同剧集第 ${controller.inheritedSegmentsSourceFor(media)!.episodeNumber ?? '?'} 集，不会保存到本视频；点「在进度条上选点」可预览画面、保存或停用继承。'
                                : '片头片尾按视频单独保存；同剧集未保存的视频会临时继承已保存的设置，不会写入这些视频。',
                            style: const TextStyle(
                              fontSize: 11,
                              color: LColors.muted2,
                              height: 1.45,
                            ),
                          ),
                          const Divider(height: 22, color: LColors.line),
                          Row(
                            children: [
                              const Text(
                                'A-B 循环',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                controller.loopAms == null
                                    ? '未设置'
                                    : (controller.loopBms == null
                                          ? 'A ${_fmtMs(controller.loopAms!)} · 待设 B 点'
                                          : '${_fmtMs(controller.loopAms!)} → ${_fmtMs(controller.loopBms!)}'),
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: LColors.muted,
                                ),
                              ),
                              const Spacer(),
                              LButton(
                                label: '时间轴调整',
                                icon: Icons.tune_rounded,
                                height: 30,
                                tooltip: '关闭面板后在播放页时间轴上拖动 A / B 点',
                                onTap: () {
                                  Navigator.of(context).pop();
                                  unawaited(controller.beginLoopEditing());
                                },
                              ),
                              const SizedBox(width: 5),
                              LButton(
                                label: '设 A 点',
                                height: 30,
                                onTap: () {
                                  controller.setLoopPointA();
                                  setState(() {});
                                },
                              ),
                              const SizedBox(width: 5),
                              LButton(
                                label: '设 B 点',
                                height: 30,
                                onTap: () {
                                  controller.setLoopPointB();
                                  setState(() {});
                                },
                              ),
                              const SizedBox(width: 5),
                              LButton(
                                label: '清除',
                                height: 30,
                                kind: LButtonKind.quiet,
                                onTap: controller.loopAms == null
                                    ? null
                                    : () {
                                        controller.clearLoop();
                                        setState(() {});
                                      },
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          const Text(
                            '「时间轴调整」会在播放页底部时间轴显示 A / B 两个可拖动标记，拖动时画面和帧预览实时跟随。A-B 循环优先于片头片尾自动跳过：播放到 B 点会回到 A 点，直到你点「清除」。',
                            style: TextStyle(
                              fontSize: 11,
                              color: LColors.muted2,
                              height: 1.45,
                            ),
                          ),
                          const Divider(height: 22, color: LColors.line),
                          Row(
                            children: [
                              const Icon(
                                Icons.monitor_heart_outlined,
                                size: 17,
                                color: LColors.muted,
                              ),
                              const SizedBox(width: 6),
                              const Text(
                                '播放与性能诊断',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const Spacer(),
                              LButton(
                                key: const ValueKey('tools-diagnostics'),
                                label: '查看诊断…',
                                icon: Icons.open_in_new_rounded,
                                height: 28,
                                onTap: () {
                                  Navigator.of(dialogContext).pop();
                                  unawaited(
                                    showPlaybackDiagnosticsDialog(
                                      hostContext,
                                      controller,
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            '只读查看当前 libmpv 的硬解、像素格式、HDR、丢帧、帧率与近似首帧耗时；复制内容不含路径或标题，不改变播放设置。',
                            style: TextStyle(
                              fontSize: 11,
                              color: LColors.muted2,
                              height: 1.45,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

/// Quick picture-tone access inside the playback tools panel. Presets save to
/// the current video so users can flip between looks and compare while tools
/// remains open; the full dialog is still one click away for 9-axis sliders,
/// LUT import and global scope.
class _QuickToneSection extends StatefulWidget {
  const _QuickToneSection({
    required this.controller,
    required this.onOpenPanel,
    required this.onChanged,
  });

  final LumareelController controller;
  final VoidCallback onOpenPanel;
  final VoidCallback onChanged;

  @override
  State<_QuickToneSection> createState() => _QuickToneSectionState();
}

class _QuickToneSectionState extends State<_QuickToneSection> {
  bool _showingOriginal = false;

  LumareelController get controller => widget.controller;

  void _toggleCompare(VideoToneSettings displayTone) {
    if (displayTone.isNeutral) return;
    final next = !_showingOriginal;
    setState(() => _showingOriginal = next);
    if (next) {
      unawaited(controller.previewVideoTone(VideoToneSettings.neutral));
    } else {
      unawaited(controller.applyCurrentVideoTone());
    }
  }

  void _stopCompare() {
    if (!_showingOriginal) return;
    _showingOriginal = false;
    unawaited(controller.applyCurrentVideoTone());
  }

  @override
  void dispose() {
    if (_showingOriginal) {
      _showingOriginal = false;
      unawaited(controller.applyCurrentVideoTone());
    }
    super.dispose();
  }

  Future<void> _applyPreset(
    VideoTonePreset preset,
    VideoToneSettings base,
  ) async {
    if (_showingOriginal) setState(() => _showingOriginal = false);
    await controller.saveVideoTone(
      quickTonePresetFor(preset, base),
      global: false,
    );
    widget.onChanged();
  }

  Future<void> _followGlobal() async {
    if (_showingOriginal) setState(() => _showingOriginal = false);
    await controller.resetVideoToneForScope(global: false);
    widget.onChanged();
  }

  void _openFullPanel() {
    _stopCompare();
    widget.onOpenPanel();
  }

  @override
  Widget build(BuildContext context) {
    final active = controller.activeVideoTone;
    final guardedHdr =
        controller.currentVideoIsHdr &&
        controller.videoToneHdrGuard &&
        !controller.currentVideoHasToneOverride;
    final displayTone = guardedHdr ? VideoToneSettings.neutral : active;
    final showingOriginal = _showingOriginal && !displayTone.isNeutral;
    final presetId = videoTonePresetIdFor(displayTone);
    VideoTonePreset? currentPreset;
    if (presetId != null) {
      for (final preset in videoTonePresets) {
        if (preset.id == presetId) {
          currentPreset = preset;
          break;
        }
      }
    }
    final presetLabel = displayTone.isNeutral
        ? '原片'
        : (currentPreset?.label ?? '自定义');
    final scopeLabel = controller.currentVideoHasToneOverride ? '此视频' : '全局默认';
    final lutPath = displayTone.lutPath.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.gradient_rounded, size: 17, color: LColors.accent),
            const SizedBox(width: 6),
            const Text(
              '画面优化',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 7),
            LTag(
              label: showingOriginal ? '原片预览' : presetLabel,
              color: showingOriginal
                  ? LColors.amber
                  : (displayTone.isNeutral ? LColors.muted : LColors.accent),
              dot: showingOriginal || !displayTone.isNeutral,
            ),
            const SizedBox(width: 5),
            LTag(label: scopeLabel, color: LColors.muted),
            if (controller.currentVideoIsHdr) ...[
              const SizedBox(width: 5),
              const LTag(label: 'HDR', color: LColors.amber, dot: true),
            ],
            const Spacer(),
            LButton(
              key: const ValueKey('tools-tone-open'),
              label: '完整面板…',
              height: 28,
              onTap: _openFullPanel,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final preset in videoTonePresets)
              _FormatChip(
                key: ValueKey('tools-tone-${preset.id}'),
                label: preset.label,
                selected: presetId == preset.id,
                onTap: () => _applyPreset(
                  preset,
                  guardedHdr ? VideoToneSettings.neutral : active,
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            LButton(
              key: const ValueKey('tools-tone-compare'),
              label: displayTone.isNeutral
                  ? '当前已是原片'
                  : (showingOriginal ? '恢复影调' : '对比原片'),
              height: 28,
              kind: showingOriginal ? LButtonKind.primary : LButtonKind.ghost,
              tooltip: displayTone.isNeutral
                  ? '当前没有应用影调；先点上方预设后再对比原片'
                  : (showingOriginal ? '恢复当前已保存的影调' : '临时显示未调色的原片，再点一次恢复当前影调'),
              onTap: displayTone.isNeutral
                  ? null
                  : () => _toggleCompare(displayTone),
            ),
            const SizedBox(width: 6),
            LButton(
              key: const ValueKey('tools-tone-follow-global'),
              label: '跟随全局',
              height: 28,
              kind: LButtonKind.quiet,
              tooltip: controller.currentVideoHasToneOverride
                  ? '清除此视频独立影调，重新跟随全局默认'
                  : '当前已跟随全局默认',
              onTap: controller.currentVideoHasToneOverride
                  ? _followGlobal
                  : null,
            ),
            const Spacer(),
            const Text(
              '预设保存为「此视频」',
              style: TextStyle(fontSize: 10.8, color: LColors.muted2),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          displayTone.isNeutral
              ? '当前已是原片；先点上方预设，再点「对比原片」查看未调色原片与已调色画面的区别。'
              : (showingOriginal
                    ? '正在预览原片；点「恢复影调」回到当前已保存影调，关闭面板也会自动恢复。'
                    : '点「对比原片」临时查看未调色原片，再点「恢复影调」返回当前画面；不会改动已保存设置。'),
          style: const TextStyle(
            fontSize: 10.8,
            color: LColors.muted2,
            height: 1.45,
          ),
        ),
        if (lutPath.isNotEmpty) ...[
          const SizedBox(height: 5),
          Row(
            children: [
              const Icon(
                Icons.auto_awesome_motion_rounded,
                size: 13,
                color: LColors.muted2,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  '当前 LUT：${p.basename(lutPath)} · ${displayTone.lutStrength}%',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10.8, color: LColors.muted2),
                ),
              ),
              const SizedBox(width: 6),
              const Text(
                '在完整面板更换 / 移除',
                style: TextStyle(fontSize: 10.8, color: LColors.muted2),
              ),
            ],
          ),
        ],
        if (!displayTone.isNeutral && currentPreset == null) ...[
          const SizedBox(height: 4),
          Text(
            '当前自定义：${videoToneSummary(displayTone)}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 10.8,
              color: LColors.muted,
              height: 1.4,
            ),
          ),
        ],
        const SizedBox(height: 5),
        Text(
          guardedHdr
              ? 'HDR 保护开启：全局影调不会自动应用；点上方预设会保存为「此视频」独立覆盖。当前仅原生 5 轴生效，实时滤镜 / LUT 因兼容性暂时停用。'
              : '预设一键保存到「此视频」；「跟随全局」清除此视频覆盖。当前仅原生 5 轴（亮度 / 对比度 / 饱和度 / Gamma / 色相）生效，实时滤镜 / LUT 因兼容性暂时停用；细调请点「完整面板…」。',
          style: const TextStyle(
            fontSize: 11,
            color: LColors.muted2,
            height: 1.45,
          ),
        ),
      ],
    );
  }
}

/// A compact, clickable row for the most recently saved screenshot or clip.
/// Lets the user reopen the file or reveal it in Explorer without navigating
/// to the settings folders.
class _SavedFileRow extends StatelessWidget {
  const _SavedFileRow({
    required this.icon,
    required this.label,
    required this.path,
    required this.actionLabel,
    required this.onOpen,
    required this.onReveal,
  });

  final IconData icon;
  final String label;
  final String path;
  final String actionLabel;
  final VoidCallback onOpen;
  final VoidCallback onReveal;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(9, 4, 4, 4),
      decoration: BoxDecoration(
        color: LColors.panelSoft,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: LColors.line),
      ),
      child: Row(
        children: [
          Icon(icon, size: 14, color: LColors.muted),
          const SizedBox(width: 6),
          Expanded(
            child: Tooltip(
              message: path,
              waitDuration: const Duration(milliseconds: 350),
              child: Text(
                '$label：${p.basename(path)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11.5, color: LColors.muted),
              ),
            ),
          ),
          LButton(
            label: actionLabel,
            height: 24,
            kind: LButtonKind.quiet,
            tooltip: path,
            onTap: onOpen,
          ),
          MiniIconButton(
            icon: Icons.folder_open_rounded,
            tooltip: '在文件夹中显示',
            onTap: onReveal,
            size: 24,
            iconSize: 14,
          ),
        ],
      ),
    );
  }
}

class _ToggleChip extends StatelessWidget {
  const _ToggleChip({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: value ? LColors.accentSoft : LColors.panelSoft,
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        onTap: () => onChanged(!value),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: value
                  ? LColors.accent.withValues(alpha: 0.22)
                  : LColors.line,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                value
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 13,
                color: value ? LColors.accent : LColors.muted2,
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  color: value ? LColors.accent : LColors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

const Color _recCalm = Color(0xFFD8D1B8);
const Color _recCoral = Color(0xFFDE958C);

class _FormatChip extends StatelessWidget {
  const _FormatChip({
    super.key,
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
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: selected
                  ? LColors.accent.withValues(alpha: 0.22)
                  : LColors.line,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: selected ? LColors.accent : LColors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecordActionButton extends StatelessWidget {
  const _RecordActionButton({
    required this.recording,
    required this.busy,
    required this.onTap,
  });

  final bool recording;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: recording ? const Color(0xFF3A1B19) : const Color(0xFF241716),
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        mouseCursor: busy ? SystemMouseCursors.basic : SystemMouseCursors.click,
        onTap: busy ? null : onTap,
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: _recCoral.withValues(alpha: 0.45)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy)
                const SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: _recCoral,
                  ),
                )
              else
                Icon(
                  recording
                      ? Icons.stop_rounded
                      : Icons.fiber_manual_record_rounded,
                  size: 14,
                  color: _recCoral,
                ),
              const SizedBox(width: 6),
              Text(
                busy ? '正在保存…' : (recording ? '停止并保存' : '开始录制'),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: recording ? const Color(0xFFF6DAD5) : _recCoral,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _subtitlePositionLabel(double position) {
  if (position <= 33) return '靠下';
  if (position >= 66) return '靠上';
  return '居中';
}

class _ToolSliderRow extends StatelessWidget {
  const _ToolSliderRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.valueLabel,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String valueLabel;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 38,
          child: Text(
            label,
            style: const TextStyle(fontSize: 12, color: LColors.muted),
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              activeTrackColor: LColors.accent,
              inactiveTrackColor: const Color(0x38FFFFFF),
              thumbColor: LColors.accent,
              overlayColor: LColors.accent.withValues(alpha: 0.12),
              thumbShape: const RoundSliderThumbShape(
                enabledThumbRadius: 6,
                elevation: 0,
                pressedElevation: 0,
              ),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
              showValueIndicator: ShowValueIndicator.never,
            ),
            child: Slider(
              value: value,
              min: min,
              max: max,
              divisions: divisions,
              onChanged: onChanged,
              onChangeEnd: onChangeEnd,
            ),
          ),
        ),
        SizedBox(
          width: 42,
          child: Text(
            valueLabel,
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontSize: 11.5,
              color: LColors.muted,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

class _MiniBookmarkRow extends StatelessWidget {
  const _MiniBookmarkRow({
    required this.bookmark,
    required this.onJump,
    required this.onDelete,
  });

  final Bookmark bookmark;
  final VoidCallback onJump;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final hasNote = bookmark.note.trim().isNotEmpty;
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.fromLTRB(7, 2, 2, 2),
      decoration: BoxDecoration(
        color: LColors.panelSoft,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: LColors.line),
      ),
      child: Row(
        children: [
          InkWell(
            mouseCursor: SystemMouseCursors.click,
            onTap: onJump,
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
              child: Text(
                _fmtMs(bookmark.timeMs),
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFFE8E2D0),
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              hasNote ? bookmark.note : '未命名书签',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: hasNote ? LColors.text : LColors.muted2,
              ),
            ),
          ),
          MiniIconButton(
            icon: Icons.play_arrow_rounded,
            tooltip: '跳转到书签',
            onTap: onJump,
            size: 26,
            iconSize: 16,
            color: LColors.accent,
          ),
          MiniIconButton(
            icon: Icons.close_rounded,
            tooltip: '删除书签',
            onTap: onDelete,
            size: 26,
            iconSize: 14,
          ),
        ],
      ),
    );
  }
}
