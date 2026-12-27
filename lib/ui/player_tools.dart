// ignore_for_file: deprecated_member_use

import 'dart:async';

import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../models/bookmark.dart';
import '../models/playback_segments.dart';
import '../services/sleep_timer.dart';
import '../services/subtitle_timing.dart';
import '../theme.dart';
import 'bookmarks_dialog.dart';
import 'widgets.dart';

String _fmtMs(int ms) {
  final total = ms < 0 ? 0 : ms ~/ 1000;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '${two(h)}:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

int? _parseMs(String raw) {
  final text = raw.trim().replaceAll('：', ':').replaceAll('，', ':');
  if (text.isEmpty) return null;
  final parts = text.split(':');
  if (parts.length == 1) {
    final sec = int.tryParse(parts[0]);
    return sec == null ? null : sec * 1000;
  }
  if (parts.length == 2) {
    final m = int.tryParse(parts[0]);
    final s = int.tryParse(parts[1]);
    if (m == null || s == null || s < 0 || s >= 60) return null;
    return (m * 60 + s) * 1000;
  }
  if (parts.length == 3) {
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final s = int.tryParse(parts[2]);
    if (h == null ||
        m == null ||
        s == null ||
        m < 0 ||
        m >= 60 ||
        s < 0 ||
        s >= 60) {
      return null;
    }
    return (h * 3600 + m * 60 + s) * 1000;
  }
  return null;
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
  final introStart = TextEditingController(
    text: _fmtMs(controller.segments.introStartMs),
  );
  final introEnd = TextEditingController(
    text: _fmtMs(controller.segments.introEndMs),
  );
  final outroStart = TextEditingController(
    text: _fmtMs(controller.segments.outroStartMs),
  );
  final outroEnd = TextEditingController(
    text: _fmtMs(controller.segments.outroEndMs),
  );
  var skipIntro = controller.segments.skipIntro;
  var skipOutro = controller.segments.skipOutro;
  String? error;

  await showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setState) {
          Future<void> fillCurrent(TextEditingController target) async {
            target.text = _fmtMs(controller.position.inMilliseconds);
          }

          Future<void> saveSegments() async {
            if (media.isRemote) {
              setState(() => error = '在线播放暂不支持保存片头片尾（仅本次播放可应用）');
            }
            final a = _parseMs(introStart.text);
            final b = _parseMs(introEnd.text);
            final c = _parseMs(outroStart.text);
            final d = _parseMs(outroEnd.text);
            if (a == null || b == null || c == null || d == null) {
              setState(() => error = '时间格式请使用 mm:ss（例如 00:18）');
              return;
            }
            final durationMs = controller.duration.inMilliseconds;
            if (b < a || d < c || (b > a && b <= 0) || (d > c && d <= 0)) {
              setState(() => error = '开始时间必须早于结束时间');
              return;
            }
            if (durationMs > 0 && (b > durationMs || d > durationMs)) {
              setState(() => error = '时间不能超过视频时长');
              return;
            }
            if (b > c && a < b && c < d) {
              setState(() => error = '片头结束不能晚于片尾开始');
              return;
            }
            setState(() => error = null);
            await controller.saveCurrentSegments(
              PlaybackSegments(
                introStartMs: a,
                introEndMs: b,
                outroStartMs: c,
                outroEndMs: d,
                skipIntro: skipIntro,
                skipOutro: skipOutro,
              ),
            );
            if (dialogContext.mounted) Navigator.of(dialogContext).pop();
          }

          Widget fieldRow({
            required String label,
            required TextEditingController start,
            required TextEditingController end,
          }) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Row(
                children: [
                  SizedBox(
                    width: 36,
                    child: Text(
                      label,
                      style: const TextStyle(
                        fontSize: 12,
                        color: LColors.muted,
                      ),
                    ),
                  ),
                  _TimeField(
                    controller: start,
                    onPickCurrent: () => fillCurrent(start),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      '→',
                      style: TextStyle(fontSize: 11.5, color: LColors.muted2),
                    ),
                  ),
                  _TimeField(
                    controller: end,
                    onPickCurrent: () => fillCurrent(end),
                  ),
                  const Spacer(),
                  const Text(
                    'mm:ss',
                    style: TextStyle(fontSize: 11, color: LColors.muted2),
                  ),
                ],
              ),
            );
          }

          return Dialog(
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
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 15),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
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
                      const SizedBox(height: 12),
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
                      const Divider(height: 22, color: LColors.line),
                      Row(
                        children: [
                          const Text(
                            '字幕显示',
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
                              formatSubtitleDelay(controller.subtitleDelayMs),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                fontFeatures: [FontFeature.tabularFigures()],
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
                        value: controller.subtitleFontSize.clamp(16.0, 44.0),
                        min: 16,
                        max: 44,
                        divisions: 28,
                        valueLabel: '${controller.subtitleFontSize.round()}px',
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
                        value: controller.subtitlePosition.clamp(0.0, 100.0),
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
                        '延迟 +0.5s 表示字幕晚 0.5 秒出现；[ / ] 每次调整 0.1 秒。字号与位置会实时预览并记住。',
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
                                    controller.selectedAudioTrackId == track.id,
                                onTap: () async {
                                  await controller.selectAudioTrack(track.id);
                                  if (dialogContext.mounted) setState(() {});
                                },
                              ),
                          ],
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
                          const LTag(label: '按媒体记住', color: LColors.mint),
                          const Spacer(),
                          Text(
                            media.isRemote ? '在线播放不持久化' : '自动跳过',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: LColors.muted2,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 9),
                      fieldRow(label: '片头', start: introStart, end: introEnd),
                      fieldRow(label: '片尾', start: outroStart, end: outroEnd),
                      Row(
                        children: [
                          _ToggleChip(
                            label: '自动跳过片头',
                            value: skipIntro,
                            onChanged: (value) =>
                                setState(() => skipIntro = value),
                          ),
                          const SizedBox(width: 8),
                          _ToggleChip(
                            label: '自动跳过片尾',
                            value: skipOutro,
                            onChanged: (value) =>
                                setState(() => skipOutro = value),
                          ),
                        ],
                      ),
                      if (error != null) ...[
                        const SizedBox(height: 7),
                        Text(
                          error!,
                          style: const TextStyle(
                            fontSize: 12,
                            color: LColors.danger,
                          ),
                        ),
                      ],
                      const SizedBox(height: 9),
                      Row(
                        children: [
                          LButton(
                            label: '重置',
                            icon: Icons.restart_alt_rounded,
                            height: 31,
                            kind: LButtonKind.quiet,
                            onTap: () async {
                              await controller.resetCurrentSegments();
                              if (dialogContext.mounted) {
                                Navigator.of(dialogContext).pop();
                              }
                            },
                          ),
                          const Spacer(),
                          LButton(
                            label: '保存片头片尾',
                            icon: Icons.check_rounded,
                            height: 32,
                            kind: LButtonKind.primary,
                            onTap: saveSegments,
                          ),
                        ],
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
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      );
    },
  );

  introStart.dispose();
  introEnd.dispose();
  outroStart.dispose();
  outroEnd.dispose();
}

class _TimeField extends StatelessWidget {
  const _TimeField({required this.controller, required this.onPickCurrent});

  final TextEditingController controller;
  final VoidCallback onPickCurrent;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 58,
          height: 30,
          child: TextField(
            controller: controller,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
            decoration: InputDecoration(
              filled: true,
              fillColor: const Color(0xFF121417),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 5,
                vertical: 8,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(7),
                borderSide: const BorderSide(color: LColors.line),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(7),
                borderSide: const BorderSide(color: LColors.line),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(7),
                borderSide: BorderSide(
                  color: LColors.accent.withValues(alpha: 0.5),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 3),
        MiniIconButton(
          icon: Icons.my_location_rounded,
          tooltip: '用当前播放时间填入',
          onTap: onPickCurrent,
          size: 26,
          iconSize: 13,
        ),
      ],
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
