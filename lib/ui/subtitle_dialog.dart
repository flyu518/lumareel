// ignore_for_file: deprecated_member_use

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../app_controller.dart';
import '../models/media_item.dart';
import '../models/subtitle_cue.dart';
import '../theme.dart';
import 'player_tools.dart';
import 'draggable_dialog.dart';
import 'widgets.dart';
import '../services/playback_control_spec.dart';

Future<void> showSubtitleDialog(
  BuildContext context,
  LumareelController controller,
) async {
  if (controller.current == null) return;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => DraggableDialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(28),
      child: SizedBox(
        width: 760,
        height: 600,
        child: ListenableBuilder(
          listenable: Listenable.merge([controller, controller.playheadTick]),
          builder: (_, _) => _SubtitleCard(
            controller: controller,
            onClose: () => Navigator.of(dialogContext).pop(),
            onGenerate: () {
              final media = controller.current;
              Navigator.of(dialogContext).pop();
              if (media != null) controller.openStudioForMedia(media);
            },
            onSettings: () async {
              Navigator.of(dialogContext).pop();
              await Future<void>.delayed(const Duration(milliseconds: 180));
              if (context.mounted) {
                await showPlayerToolsDialog(context, controller);
              }
            },
          ),
        ),
      ),
    ),
  );
}

class _SubtitleCard extends StatefulWidget {
  const _SubtitleCard({
    required this.controller,
    this.onSettings,
    this.onClose,
    this.onGenerate,
  });

  final LumareelController controller;
  final VoidCallback? onSettings;
  final VoidCallback? onClose;
  final VoidCallback? onGenerate;

  @override
  State<_SubtitleCard> createState() => _SubtitleCardState();
}

class _SubtitleCardState extends State<_SubtitleCard> {
  final ScrollController _scrollController = ScrollController();
  int _lastActive = -1;

  @override
  void didUpdateWidget(covariant _SubtitleCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final cues = widget.controller.cues;
    final active = widget.controller.activeCue;
    final index = active == null ? -1 : cues.indexOf(active);
    if (index != _lastActive) {
      _lastActive = index;
      if (index >= 0 && _scrollController.hasClients) {
        final target = (index * 44.0)
            .clamp(
              0.0,
              math.max(0.0, _scrollController.position.maxScrollExtent),
            )
            .toDouble();
        _scrollController.animateTo(
          target,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
        );
      }
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final cues = c.cues;
    final active = c.activeCue;

    return LPanel(
      padding: const EdgeInsets.fromLTRB(16, 13, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.closed_caption_rounded,
                size: 16,
                color: LColors.accent,
              ),
              const SizedBox(width: 7),
              const Text(
                '字幕轨道',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _SubtitleTrackTag(
                    label: c.hasSubtitles
                        ? '已加载 ${c.subtitleName ?? 'SRT'}'
                        : '未加载字幕',
                    color: c.hasSubtitles ? LColors.mint : LColors.muted,
                  ),
                ),
              ),
              if (c.hasSubtitles)
                Builder(
                  builder: (anchorContext) {
                    final spec = PlaybackControlSpec.forState(
                      subtitlesEnabled: c.subtitlesEnabled,
                      hasSubtitles: c.hasSubtitles,
                      loopMode: c.loopMode,
                      accent: LColors.accent,
                      normal: LColors.text,
                      muted: LColors.muted,
                      disabled: LColors.muted2,
                    );
                    return MiniIconButton(
                      icon: spec.subtitleIcon,
                      tooltip: spec.subtitleTooltip,
                      color: spec.subtitleColor,
                      onTap: c.toggleSubtitles,
                    );
                  },
                ),
              MiniIconButton(
                icon: Icons.auto_awesome_rounded,
                tooltip: '生成字幕（前往字幕工坊）',
                onTap: widget.onGenerate,
              ),
              MiniIconButton(
                icon: Icons.file_upload_outlined,
                tooltip: '导入 / 替换 SRT 字幕',
                onTap: c.hasMedia ? c.importSubtitle : null,
              ),
              if (widget.onSettings != null)
                MiniIconButton(
                  icon: Icons.tune_rounded,
                  tooltip: '字幕样式与延迟',
                  onTap: widget.onSettings,
                ),
              if (widget.onClose != null)
                MiniIconButton(
                  icon: Icons.close_rounded,
                  tooltip: '关闭',
                  onTap: widget.onClose,
                ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: !c.hasMedia
                ? const _EmptyHint(
                    icon: Icons.closed_caption_rounded,
                    title: '打开视频后，会自动找同目录的 SRT',
                    body: '命名规则：视频名.srt、视频名.zh.srt、视频名.dual.srt',
                  )
                : cues.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          '这个视频还没有字幕',
                          style: TextStyle(fontSize: 13, color: LColors.muted),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          '可以把 SRT 放在视频旁边，或手动导入',
                          style: TextStyle(fontSize: 12, color: LColors.muted2),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            if (widget.onGenerate != null)
                              LButton(
                                label: '生成字幕',
                                icon: Icons.auto_awesome_rounded,
                                height: 32,
                                kind: LButtonKind.primary,
                                tooltip: '前往字幕工坊并选中此视频',
                                onTap: widget.onGenerate,
                              ),
                            LButton(
                              label: '导入 SRT 字幕',
                              icon: Icons.file_upload_outlined,
                              height: 32,
                              kind: widget.onGenerate != null
                                  ? LButtonKind.quiet
                                  : LButtonKind.primary,
                              onTap: c.importSubtitle,
                            ),
                          ],
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    controller: _scrollController,
                    padding: EdgeInsets.zero,
                    itemExtent: 40,
                    itemCount: cues.length,
                    itemBuilder: (context, index) {
                      final cue = cues[index];
                      final isActive = active == cue;
                      return _CueRow(
                        cue: cue,
                        active: isActive,
                        onTap: () => c.seekToCue(cue),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _CueRow extends StatelessWidget {
  const _CueRow({required this.cue, required this.active, required this.onTap});

  final SubtitleCue cue;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: active
            ? LColors.accent.withValues(alpha: 0.09)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(9),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: SystemMouseCursors.click,
          onTap: onTap,
          hoverColor: const Color(0x0FFFFFFF),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 40,
                  child: Text(
                    formatClock(Duration(milliseconds: cue.startMs)),
                    style: TextStyle(
                      fontSize: 11,
                      color: active ? LColors.accent : LColors.muted2,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    cue.text.replaceAll('\n', ' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: active ? LColors.text : const Color(0xCCD8DAD2),
                      fontWeight: active ? FontWeight.w500 : FontWeight.w400,
                    ),
                  ),
                ),
                if (active)
                  Container(
                    width: 5,
                    height: 5,
                    margin: const EdgeInsets.only(left: 6),
                    decoration: const BoxDecoration(
                      color: LColors.accent,
                      shape: BoxShape.circle,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 24, color: LColors.muted2),
          const SizedBox(height: 6),
          Text(
            title,
            style: const TextStyle(fontSize: 12.5, color: LColors.muted),
          ),
          const SizedBox(height: 3),
          Text(
            body,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11, color: LColors.muted2),
          ),
        ],
      ),
    );
  }
}

class _SubtitleTrackTag extends StatelessWidget {
  const _SubtitleTrackTag({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: label,
      waitDuration: const Duration(milliseconds: 500),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: color.withValues(alpha: 0.2)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                softWrap: false,
                style: TextStyle(
                  color: color,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.02,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Manages the subtitle file attached to [media]. For the currently playing
/// video this opens the full track/style dialog; for any other library video it
/// opens a compact dialog to import, replace or remove its subtitle file.
Future<void> showMediaSubtitleDialog(
  BuildContext context,
  LumareelController controller,
  MediaItem media,
) async {
  if (controller.current?.path == media.path) {
    await showSubtitleDialog(context, controller);
    return;
  }
  if (media.isRemote) {
    controller.showNotice('在线播放的临时视频请先下载，再设置字幕');
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setState) {
          final path = media.subtitlePath;
          final mounted = path != null && File(path).existsSync();
          return DraggableDialog(
            backgroundColor: LColors.panel,
            insetPadding: const EdgeInsets.all(24),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: const BorderSide(color: LColors.line),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 540),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                '字幕',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.4,
                                  color: LColors.accent,
                                ),
                              ),
                              const SizedBox(height: 5),
                              const Text(
                                '字幕文件',
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.2,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                media.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: LColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        MiniIconButton(
                          icon: Icons.close_rounded,
                          tooltip: '关闭',
                          onTap: () => Navigator.of(dialogContext).pop(),
                          size: 28,
                          iconSize: 17,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: LColors.panelSoft,
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: LColors.line),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            mounted
                                ? Icons.closed_caption_rounded
                                : Icons.closed_caption_off_rounded,
                            size: 20,
                            color: mounted ? LColors.mint : LColors.muted2,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  mounted ? '已挂载字幕' : '尚未挂载字幕',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  mounted ? p.basename(path) : '播放时会自动查找同目录 SRT（视频名.srt / .zh.srt / .dual.srt）',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: LColors.muted,
                                    height: 1.35,
                                  ),
                                ),
                                if (mounted) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    path,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      color: LColors.muted2,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      '字幕文件与具体视频绑定；字幕显示、样式和延迟是全局播放偏好，在播放该视频时点击字幕按钮或播放工具调整。',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: LColors.muted2,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        if (mounted)
                          LButton(
                            label: '移除挂载',
                            icon: Icons.link_off_rounded,
                            height: 32,
                            kind: LButtonKind.quiet,
                            onTap: () async {
                              await controller.clearSubtitleFor(media);
                              if (context.mounted) setState(() {});
                            },
                          ),
                        const Spacer(),
                        LButton(
                          label: '生成字幕',
                          icon: Icons.auto_awesome_rounded,
                          height: 32,
                          kind: LButtonKind.primary,
                          tooltip: '前往字幕工坊并选中此视频',
                          onTap: () {
                            Navigator.of(dialogContext).pop();
                            controller.openStudioForMedia(media);
                          },
                        ),
                        const SizedBox(width: 6),
                        LButton(
                          label: '导入 / 替换字幕…',
                          icon: Icons.file_upload_outlined,
                          height: 32,
                          kind: LButtonKind.quiet,
                          onTap: () async {
                            final ok = await controller.importSubtitleFor(
                              media,
                            );
                            if (ok && context.mounted) setState(() {});
                          },
                        ),
                        const SizedBox(width: 6),
                        LButton(
                          label: '完成',
                          height: 32,
                          onTap: () => Navigator.of(dialogContext).pop(),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}
