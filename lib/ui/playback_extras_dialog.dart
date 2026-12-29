// ignore_for_file: deprecated_member_use

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_controller.dart';
import '../app_version.dart';
import '../services/playback_extras.dart';
import '../theme.dart';
import 'draggable_dialog.dart';
import 'widgets.dart';

const List<double> playbackSpeedPresets = [
  0.25,
  0.5,
  0.75,
  1.0,
  1.25,
  1.5,
  1.75,
  2.0,
  2.5,
  3.0,
];

String _fmtChapterTime(int ms) {
  final total = ms < 0 ? 0 : ms ~/ 1000;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  String two(int value) => value.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

Widget _dialogFrame({
  required BuildContext context,
  required IconData icon,
  required String title,
  required Widget body,
  Widget? trailing,
  double maxWidth = 480,
}) {
  return DraggableDialog(
    backgroundColor: LColors.panel,
    insetPadding: const EdgeInsets.all(24),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: const BorderSide(color: LColors.line),
    ),
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: maxWidth,
        maxHeight: (MediaQuery.sizeOf(context).height - 96).clamp(360.0, 720.0),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 15),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: LColors.accent),
                const SizedBox(width: 7),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 8),
                ?trailing,
                const Spacer(),
                MiniIconButton(
                  icon: Icons.close_rounded,
                  tooltip: '关闭',
                  onTap: () => Navigator.of(context).pop(),
                  size: 28,
                  iconSize: 17,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Flexible(child: body),
          ],
        ),
      ),
    ),
  );
}

/// Compact speed panel. The bottom-bar speed button still cycles the classic
/// presets on tap; this panel is available from its context menu / long press,
/// the player tools dialog and the right-click menu.
Future<void> showSpeedDialog(
  BuildContext context,
  LumareelController controller,
) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final speed = controller.speed.clamp(0.25, 3.0).toDouble();
          return _dialogFrame(
            context: dialogContext,
            icon: Icons.speed_rounded,
            title: '播放速度',
            trailing: LTag(
              label: formatPlaybackSpeed(speed),
              color: speed == 1.0 ? LColors.muted : LColors.accent,
              dot: speed != 1.0,
            ),
            body: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 3,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 6,
                            ),
                            overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 12,
                            ),
                            activeTrackColor: LColors.accent,
                            inactiveTrackColor: LColors.line,
                            thumbColor: LColors.accent,
                          ),
                          child: Slider(
                            value: speed,
                            min: 0.25,
                            max: 3.0,
                            divisions: 55,
                            onChanged: (value) =>
                                controller.setSpeed(value, persist: false),
                            onChangeEnd: (value) => controller.setSpeed(value),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 54,
                        child: Text(
                          formatPlaybackSpeed(speed),
                          textAlign: TextAlign.right,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final preset in playbackSpeedPresets)
                        LButton(
                          key: ValueKey('speed-preset-$preset'),
                          label: formatPlaybackSpeed(preset),
                          height: 30,
                          kind: (speed - preset).abs() < 0.005
                              ? LButtonKind.primary
                              : LButtonKind.ghost,
                          onTap: () => controller.setSpeed(preset),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    '0.25×–3.0×，保持音调（mpv 默认行为）。底栏倍速按钮仍按 0.75 / 1.0 / 1.25 / 1.5 / 2.0 循环；长按画面 2× 后松开恢复原速度；A-B 循环与字幕延迟不受影响。',
                    style: TextStyle(
                      fontSize: 11,
                      color: LColors.muted2,
                      height: 1.5,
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

/// Embedded chapter list with current highlight and previous/next controls.
Future<void> showChaptersDialog(
  BuildContext context,
  LumareelController controller,
) {
  return showDialog<void>(
    context: context,
    builder: (_) => _ChaptersDialog(controller: controller),
  );
}

class _ChaptersDialog extends StatefulWidget {
  const _ChaptersDialog({required this.controller});

  final LumareelController controller;

  @override
  State<_ChaptersDialog> createState() => _ChaptersDialogState();
}

class _ChaptersDialogState extends State<_ChaptersDialog> {
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_reload());
  }

  Future<void> _reload() async {
    if (mounted) setState(() => _loading = true);
    await widget.controller.refreshCurrentChapters();
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        final chapters = c.chapters;
        final currentIndex = c.currentChapterIndex;
        final current = c.currentChapter;
        final media = c.current;
        return _dialogFrame(
          context: context,
          icon: Icons.list_alt_rounded,
          title: '章节',
          trailing: LTag(
            label: _loading
                ? '读取中'
                : chapters.isEmpty
                ? '无章节'
                : '${chapters.length} 章',
            color: chapters.isEmpty ? LColors.muted : LColors.mint,
            dot: chapters.isNotEmpty,
          ),
          body: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (media != null)
                Text(
                  media.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: LColors.muted),
                ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      chapters.isEmpty
                          ? '当前视频没有内嵌章节；打开带章节的 MKV / MP4 后会自动读取。'
                          : (current == null
                                ? '尚未进入第一章 · ${_fmtChapterTime(c.position.inMilliseconds)}'
                                : '当前：${current.displayTitle} · ${_fmtChapterTime(c.position.inMilliseconds)}'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: chapters.isEmpty ? LColors.muted2 : LColors.text,
                        height: 1.4,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  MiniIconButton(
                    icon: Icons.refresh_rounded,
                    tooltip: '重新读取章节',
                    onTap: _loading ? null : _reload,
                    size: 28,
                    iconSize: 15,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  LButton(
                    key: const ValueKey('chapter-previous'),
                    label: '上一章',
                    icon: Icons.skip_previous_rounded,
                    height: 30,
                    onTap: c.previousChapter == null
                        ? null
                        : () async {
                            await c.goToPreviousChapter();
                          },
                  ),
                  const SizedBox(width: 6),
                  LButton(
                    key: const ValueKey('chapter-next'),
                    label: '下一章',
                    icon: Icons.skip_next_rounded,
                    height: 30,
                    onTap: c.nextChapter == null
                        ? null
                        : () async {
                            await c.goToNextChapter();
                          },
                  ),
                  const Spacer(),
                  const Text(
                    '跳转沿用现有 seek',
                    style: TextStyle(fontSize: 10.5, color: LColors.muted2),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (_loading && chapters.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                )
              else if (chapters.isNotEmpty)
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 330),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: chapters.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 5),
                      itemBuilder: (context, index) {
                        final chapter = chapters[index];
                        final selected = index == currentIndex;
                        return Material(
                          color: selected
                              ? LColors.accentSoft
                              : LColors.panelSoft,
                          borderRadius: BorderRadius.circular(9),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            mouseCursor: SystemMouseCursors.click,
                            onTap: () async {
                              await c.goToChapter(chapter);
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(9),
                                border: Border.all(
                                  color: selected
                                      ? LColors.accent.withValues(alpha: 0.28)
                                      : LColors.line,
                                ),
                              ),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 28,
                                    child: Text(
                                      '${index + 1}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : FontWeight.w400,
                                        color: selected
                                            ? LColors.accent
                                            : LColors.muted2,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: Text(
                                      chapter.displayTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: selected
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                        color: selected
                                            ? LColors.accent
                                            : LColors.text,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    _fmtChapterTime(chapter.timeMs),
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: LColors.muted,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                  if (selected) ...[
                                    const SizedBox(width: 6),
                                    const Icon(
                                      Icons.play_arrow_rounded,
                                      size: 14,
                                      color: LColors.accent,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              const SizedBox(height: 9),
              const Text(
                '章节只读，不写入媒体文件；点击跳转到章节起点（实际落点可能受关键帧影响）；不会自动跳过章节，也不改变 A-B 循环与片头片尾。',
                style: TextStyle(
                  fontSize: 10.8,
                  color: LColors.muted2,
                  height: 1.45,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

Future<void> showPlaybackDiagnosticsDialog(
  BuildContext context,
  LumareelController controller,
) {
  return showDialog<void>(
    context: context,
    builder: (_) => _PlaybackDiagnosticsDialog(controller: controller),
  );
}

class _PlaybackDiagnosticsDialog extends StatefulWidget {
  const _PlaybackDiagnosticsDialog({required this.controller});

  final LumareelController controller;

  @override
  State<_PlaybackDiagnosticsDialog> createState() =>
      _PlaybackDiagnosticsDialogState();
}

class _PlaybackDiagnosticsDialogState
    extends State<_PlaybackDiagnosticsDialog> {
  PlaybackDiagnostics? _diagnostics;
  bool _loading = true;
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    final result = await widget.controller.readPlaybackDiagnostics();
    if (!mounted) return;
    setState(() {
      _diagnostics = result;
      _loading = false;
      _copied = false;
    });
  }

  Future<void> _copy() async {
    final diagnostics = _diagnostics;
    if (diagnostics == null) return;
    await Clipboard.setData(
      ClipboardData(text: diagnostics.toCopyText(version: lumareelVersion)),
    );
    if (mounted) setState(() => _copied = true);
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 78,
            child: Text(
              label,
              style: const TextStyle(fontSize: 11.5, color: LColors.muted2),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: const TextStyle(
                fontSize: 12,
                color: LColors.text,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = _diagnostics;
    return _dialogFrame(
      context: context,
      icon: Icons.monitor_heart_outlined,
      title: '播放与性能诊断',
      maxWidth: 520,
      trailing: LTag(
        label: _copied ? '已复制' : '只读',
        color: _copied ? LColors.mint : LColors.muted,
        dot: _copied,
      ),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_loading && d == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            else if (d != null) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
                decoration: BoxDecoration(
                  color: LColors.panelSoft,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: LColors.line),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _row(
                      '硬解',
                      '${d.hwdecCurrent.isEmpty ? '—' : d.hwdecCurrent}（请求：${d.hwdecRequested.isEmpty ? '—' : d.hwdecRequested}）',
                    ),
                    _row(
                      '输出',
                      'VO ${d.vo.isEmpty ? '—' : d.vo} · ${d.resolution} · ${d.pixelFormat.isEmpty ? '—' : d.pixelFormat}',
                    ),
                    _row(
                      '色彩 / HDR',
                      '${d.primaries.isEmpty ? '—' : d.primaries} / ${d.gamma.isEmpty ? '—' : d.gamma} · sig-peak ${d.sigPeak.isEmpty ? '—' : d.sigPeak} · HDR ${d.isHdr ? '是' : '否'}',
                    ),
                    _row(
                      '编码',
                      '视频 ${d.videoCodec.isEmpty ? '—' : d.videoCodec} · 音频 ${d.audioCodec.isEmpty ? '—' : d.audioCodec} · ${d.audioChannels > 0 ? '${d.audioChannels} 声道' : '声道 —'}',
                    ),
                    _row(
                      '帧率 / 丢帧',
                      '容器 ${d.containerFps.isEmpty ? '—' : d.containerFps} · 估算 vf ${d.estimatedVfFps.isEmpty ? '—' : d.estimatedVfFps} · 丢帧 ${d.frameDrops} · 解码丢帧 ${d.decoderDrops}',
                    ),
                    _row(
                      '首帧耗时',
                      d.firstFrameMs == null
                          ? '—（播放后测量）'
                          : '${d.firstFrameMs} ms（近似：打开→首次上报画面尺寸）',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              SelectableText(
                d.toCopyText(version: lumareelVersion),
                style: const TextStyle(
                  fontSize: 10.8,
                  color: LColors.muted2,
                  height: 1.5,
                  fontFamily: 'Consolas',
                ),
              ),
              const SizedBox(height: 4),
            ] else
              const Text(
                '未能读取诊断信息。',
                style: TextStyle(fontSize: 12, color: LColors.muted),
              ),
            const SizedBox(height: 10),
            const Text(
              '诊断只读、不改变硬解/画质设置；复制内容不含文件路径、标题、URL 或密钥。未播放视频时部分字段为空，请先播放再点刷新。',
              style: TextStyle(
                fontSize: 10.8,
                color: LColors.muted2,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                LButton(
                  key: const ValueKey('diagnostics-refresh'),
                  label: '刷新',
                  icon: Icons.refresh_rounded,
                  height: 30,
                  kind: LButtonKind.quiet,
                  onTap: _loading ? null : _load,
                ),
                const SizedBox(width: 6),
                LButton(
                  key: const ValueKey('diagnostics-copy'),
                  label: _copied ? '已复制' : '复制诊断信息',
                  icon: _copied ? Icons.check_rounded : Icons.copy_rounded,
                  height: 30,
                  onTap: d == null || _loading ? null : _copy,
                ),
                const Spacer(),
                LButton(
                  label: '关闭',
                  height: 30,
                  kind: LButtonKind.quiet,
                  onTap: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
