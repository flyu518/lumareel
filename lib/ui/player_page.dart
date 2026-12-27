// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/material.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../app_controller.dart';
import '../models/subtitle_cue.dart';
import '../theme.dart';
import 'bookmarks_dialog.dart';
import 'dialogs.dart';
import 'player_tools.dart';
import 'widgets.dart';
import 'window_drag_region.dart';

class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key, required this.controller, this.minimal = false});

  final LumareelController controller;
  final bool minimal;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    if (widget.minimal) {
      return SizedBox.expand(child: _Stage(controller: c, minimal: true));
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final stageHeight = (constraints.maxHeight * 0.64).clamp(300.0, 480.0);
        return Column(
          children: [
            SizedBox(
              height: stageHeight,
              child: _Stage(controller: c, minimal: false),
            ),
            const SizedBox(height: 14),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(flex: 13, child: _SubtitleCard(controller: c)),
                  const SizedBox(width: 14),
                  Expanded(flex: 10, child: _FileCard(controller: c)),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Stage extends StatelessWidget {
  const _Stage({required this.controller, required this.minimal});

  final LumareelController controller;
  final bool minimal;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final media = c.current;
    final cue = c.activeCue;

    return Container(
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: minimal ? BorderRadius.zero : BorderRadius.circular(22),
        border: minimal ? null : Border.all(color: LColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (media != null)
            Positioned.fill(
              child: Listener(
                onPointerSignal: (event) {
                  if (event is PointerScrollEvent &&
                      event.scrollDelta.dy != 0) {
                    unawaited(c.adjustVolumeByScroll(event.scrollDelta.dy));
                  }
                },
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => unawaited(c.togglePlay()),
                  onDoubleTap: () => unawaited(c.setMinimalMode(!minimal)),
                  onLongPressStart: (_) => unawaited(c.startSpeedHold()),
                  onLongPressEnd: (_) => unawaited(c.endSpeedHold()),
                  onLongPressCancel: () => unawaited(c.endSpeedHold()),
                  onSecondaryTapDown: (details) => unawaited(
                    _showStageContextMenu(
                      context,
                      c,
                      details.globalPosition,
                      minimal: minimal,
                    ),
                  ),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: _VideoHost(controller: c),
                  ),
                ),
              ),
            )
          else
            const LumareelPoster(variant: 0),

          // readability gradients
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.34),
                    Colors.transparent,
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.80),
                  ],
                  stops: const [0, 0.22, 0.55, 1],
                ),
              ),
            ),
          ),

          // top status chips
          if (!minimal)
            Positioned(
              top: 16,
              left: 18,
              right: 18,
              child: Row(
                children: [
                  _GlassChip(label: media == null ? '本地优先' : '本地文件', dot: true),
                  const SizedBox(width: 7),
                  if (media == null)
                    const _GlassChip(label: 'Windows 预览版')
                  else
                    _GlassChip(
                      label: c.hasSubtitles
                          ? '字幕 · ${c.subtitleName ?? '已加载'}'
                          : '未加载字幕',
                      dot: c.hasSubtitles,
                      accent: c.hasSubtitles ? LColors.mint : null,
                    ),
                  const Spacer(),
                  if (media != null)
                    _GlassChip(
                      label: c.playing ? '播放中' : '已暂停',
                      accent: c.playing ? LColors.accent : null,
                      dot: c.playing,
                    ),
                ],
              ),
            ),

          if (media != null && c.holdingSpeed)
            const Positioned(
              top: 56,
              left: 0,
              right: 0,
              child: Center(
                child: _GlassChip(
                  label: '2.0× 快进中',
                  accent: LColors.accent,
                  dot: true,
                ),
              ),
            ),

          if (media == null) _EmptyStage(controller: c),

          if (media != null && cue != null)
            Positioned.fill(
              child: IgnorePointer(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final stageHeight = constraints.maxHeight;
                    final loopExtra = c.loopAms != null ? 34.0 : 0.0;
                    final low = math.min(
                      190.0 + loopExtra,
                      math.max(80.0, stageHeight * 0.42) + loopExtra,
                    );
                    final high = math.max(low + 20.0, stageHeight - 180.0);
                    final bottom =
                        low +
                        (high - low) *
                            (c.subtitlePosition.clamp(0.0, 100.0) / 100.0);
                    return Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(36, 0, 36, bottom),
                        child: _SubtitleOverlay(
                          cue: cue,
                          fontSize: c.subtitleFontSize,
                          outline: c.subtitleOutline,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),

          if (media != null && c.hasError)
            Positioned(
              top: 58,
              left: 22,
              right: 22,
              child: _MessageBanner(
                icon: Icons.error_outline_rounded,
                color: LColors.danger,
                message: c.error!,
                onClose: c.clearError,
              ),
            )
          else if (c.notice != null)
            Positioned(
              top: 58,
              left: 22,
              right: 22,
              child: Center(
                child: _MessageBanner(
                  icon: Icons.auto_awesome_rounded,
                  color: LColors.accent,
                  message: c.notice!,
                  compact: true,
                ),
              ),
            ),

          if (media != null && c.loading)
            const Positioned.fill(
              child: IgnorePointer(
                child: Center(
                  child: SizedBox(
                    width: 26,
                    height: 26,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: LColors.accent,
                    ),
                  ),
                ),
              ),
            ),

          if (media != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _PlayerControls(controller: c),
            ),
        ],
      ),
    );
  }
}

/// Caches the Video widget instance so playhead ticks and local control state
/// changes do not rebuild the video surface.
class _VideoHost extends StatefulWidget {
  const _VideoHost({required this.controller});

  final LumareelController controller;

  @override
  State<_VideoHost> createState() => _VideoHostState();
}

class _VideoHostState extends State<_VideoHost> {
  late final Widget _video = Video(
    controller: widget.controller.videoController,
    controls: NoVideoControls,
    fit: BoxFit.contain,
    fill: Colors.black,
  );

  @override
  Widget build(BuildContext context) => _video;
}

class _EmptyStage extends StatelessWidget {
  const _EmptyStage({required this.controller});

  final LumareelController controller;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 44,
      top: 66,
      right: 44,
      bottom: 22,
      child: Align(
        alignment: Alignment.centerLeft,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'LUMAREEL 原创',
                style: TextStyle(
                  color: LColors.accent.withValues(alpha: 0.9),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 2.2,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                '把喜欢的片，\n收进一卷光里。',
                style: TextStyle(
                  fontFamily: kDisplayFont,
                  fontFamilyFallback: [
                    'Songti SC',
                    'STSong',
                    'SimSun',
                    'Georgia',
                    'serif',
                  ],
                  fontSize: 48,
                  height: 1.12,
                  fontStyle: FontStyle.italic,
                  fontWeight: FontWeight.w500,
                  color: LColors.text,
                  letterSpacing: -0.8,
                  shadows: [
                    Shadow(
                      blurRadius: 24,
                      color: Colors.black54,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: const Text(
                  '本地优先的视频播放器：打开本地视频，自动加载同目录字幕，离开后也能从上次的位置继续。',
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.7,
                    color: Color(0xCCF5F1E6),
                  ),
                ),
              ),
              const SizedBox(height: 22),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  LButton(
                    label: '打开本地视频',
                    icon: Icons.folder_open_rounded,
                    kind: LButtonKind.primary,
                    height: 40,
                    onTap: controller.openFilePicker,
                  ),
                  LButton(
                    label: '下一阶段：链接 / 列表 / 字幕工坊',
                    icon: Icons.auto_awesome_rounded,
                    height: 40,
                    kind: LButtonKind.ghost,
                    onTap: () => controller.setSection(AppSection.lists),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              const Wrap(
                spacing: 16,
                runSpacing: 6,
                children: [
                  _FeatureHint(
                    icon: Icons.play_circle_outline_rounded,
                    label: 'MP4 · MKV · WebM · MOV',
                  ),
                  _FeatureHint(
                    icon: Icons.closed_caption_rounded,
                    label: 'SRT 自动挂载',
                  ),
                  _FeatureHint(icon: Icons.history_rounded, label: '进度自动续播'),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FeatureHint extends StatelessWidget {
  const _FeatureHint({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: LColors.muted),
        const SizedBox(width: 5),
        Text(label, style: const TextStyle(fontSize: 12, color: LColors.muted)),
      ],
    );
  }
}

class _SubtitleOverlay extends StatelessWidget {
  const _SubtitleOverlay({
    required this.cue,
    this.fontSize = 26,
    this.outline = true,
  });

  final SubtitleCue cue;
  final double fontSize;
  final bool outline;

  @override
  Widget build(BuildContext context) {
    final lines = cue.lines;
    if (lines.isEmpty) return const SizedBox.shrink();
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.20),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < lines.length; i++)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : 3),
                child: Text(
                  lines[i],
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: i == 0
                        ? fontSize
                        : (fontSize * 0.62).clamp(12.0, 34.0),
                    fontWeight: i == 0 ? FontWeight.w700 : FontWeight.w500,
                    height: 1.35,
                    letterSpacing: 0.2,
                    shadows: outline
                        ? const [
                            Shadow(
                              color: Colors.black,
                              offset: Offset(1.6, 1.6),
                              blurRadius: 2,
                            ),
                            Shadow(
                              color: Colors.black,
                              offset: Offset(-1.6, 1.6),
                              blurRadius: 2,
                            ),
                            Shadow(
                              color: Colors.black,
                              offset: Offset(1.6, -1.6),
                              blurRadius: 2,
                            ),
                            Shadow(
                              color: Colors.black,
                              offset: Offset(-1.6, -1.6),
                              blurRadius: 2,
                            ),
                            Shadow(
                              blurRadius: 14,
                              color: Colors.black,
                              offset: Offset(0, 2),
                            ),
                          ]
                        : const [
                            Shadow(
                              blurRadius: 14,
                              color: Colors.black,
                              offset: Offset(0, 2),
                            ),
                            Shadow(
                              blurRadius: 4,
                              color: Colors.black,
                              offset: Offset(0, 1),
                            ),
                          ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _GlassChip extends StatelessWidget {
  const _GlassChip({required this.label, this.dot = false, this.accent});

  final String label;
  final bool dot;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final color = accent ?? LColors.text;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0x730A0C10),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: const Color(0x22FFFFFF)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot) ...[
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(
                color: accent ?? LColors.accent,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              color: color.withValues(alpha: 0.92),
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.25,
            ),
          ),
        ],
      ),
    );
  }
}

class _MessageBanner extends StatelessWidget {
  const _MessageBanner({
    required this.icon,
    required this.color,
    required this.message,
    this.onClose,
    this.compact = false,
  });

  final IconData icon;
  final Color color;
  final String message;
  final VoidCallback? onClose;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 10 : 11,
        vertical: compact ? 7 : 8,
      ),
      decoration: BoxDecoration(
        color: const Color(0xE616181B),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.28)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x66000000),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 7),
          if (compact)
            Flexible(
              child: Text(
                message,
                style: const TextStyle(fontSize: 12, color: LColors.text),
                overflow: TextOverflow.ellipsis,
              ),
            )
          else
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  fontSize: 12,
                  color: LColors.text,
                  height: 1.4,
                ),
              ),
            ),
          if (onClose != null) ...[
            const SizedBox(width: 6),
            MiniIconButton(
              icon: Icons.close_rounded,
              onTap: onClose,
              size: 22,
              iconSize: 14,
            ),
          ],
        ],
      ),
    );
  }
}

class _PlayerControls extends StatefulWidget {
  const _PlayerControls({required this.controller});

  final LumareelController controller;

  @override
  State<_PlayerControls> createState() => _PlayerControlsState();
}

class _PlayerControlsState extends State<_PlayerControls> {
  double? _dragValue;

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final totalMs = c.duration.inMilliseconds;
    final shownPosition = _dragValue != null && totalMs > 0
        ? Duration(milliseconds: (totalMs * _dragValue!).round())
        : c.position;

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 72, 20, 14),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Color(0x99090B0F), Color(0xF2090B0F)],
          stops: [0, 0.48, 1],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (c.loopAms != null) ...[
            _LoopStepBar(controller: c),
            const SizedBox(height: 7),
          ],
          Row(
            children: [
              SizedBox(
                width: 56,
                child: Text(
                  formatClock(shownPosition),
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xD9FFFFFF),
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Expanded(
                child: _TimelineScrubber(
                  controller: c,
                  dragValue: _dragValue,
                  onChanged: (value) => setState(() => _dragValue = value),
                  onChangeEnd: (value) {
                    setState(() => _dragValue = null);
                    widget.controller.seekToFraction(value);
                  },
                ),
              ),
              SizedBox(
                width: 56,
                child: Text(
                  formatClock(c.duration),
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0x99FFFFFF),
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Row(
            children: [
              _TransportButton(
                icon: Icons.replay_10_rounded,
                tooltip: '后退 10 秒',
                onTap: () => c.seekBy(-10),
              ),
              const SizedBox(width: 4),
              _PlayButton(controller: c),
              const SizedBox(width: 4),
              _TransportButton(
                icon: Icons.forward_10_rounded,
                tooltip: '前进 10 秒',
                onTap: () => c.seekBy(10),
              ),
              const SizedBox(width: 8),
              MiniIconButton(
                icon: c.volumeMuted || c.volume <= 0.001
                    ? Icons.volume_off_rounded
                    : Icons.volume_up_rounded,
                tooltip: c.volumeMuted ? '恢复音量' : '静音',
                size: 32,
                iconSize: 18,
                color: const Color(0xCCFFFFFF),
                onTap: c.toggleMute,
              ),
              SizedBox(
                width: 76,
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 2.5,
                    activeTrackColor: const Color(0xBFFFFFFF),
                    inactiveTrackColor: const Color(0x38FFFFFF),
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 4,
                      elevation: 0,
                      pressedElevation: 0,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 10,
                    ),
                    overlayColor: Colors.white24,
                  ),
                  child: Slider(
                    value: c.volume.clamp(0.0, 1.0),
                    min: 0,
                    max: 1,
                    onChanged: c.setVolume,
                  ),
                ),
              ),
              const Spacer(),
              _TextControl(
                icon: Icons.tune_rounded,
                label: '工具',
                tooltip: '截图 / 片头片尾 / A-B 循环',
                onTap: () => showPlayerToolsDialog(context, c),
              ),
              const SizedBox(width: 2),
              if (c.currentSeries != null) ...[
                _TextControl(
                  icon: Icons.video_library_outlined,
                  label:
                      '剧集 ${c.currentEpisodeIndex + 1}/${c.currentSeries!.episodeCount}',
                  tooltip: '打开当前剧集列表',
                  onTap: () => showSeriesDrawer(context, c),
                ),
                const SizedBox(width: 2),
              ],
              if (c.duration.inMilliseconds > 0 &&
                  c.position.inMilliseconds >=
                      c.duration.inMilliseconds - 500 &&
                  c.queuedNextItem != null) ...[
                LButton(
                  label: '下一集',
                  icon: Icons.skip_next_rounded,
                  kind: LButtonKind.primary,
                  height: 30,
                  onTap: c.playNextInQueue,
                ),
                const SizedBox(width: 4),
              ],
              _TextControl(
                icon: Icons.closed_caption_rounded,
                label: c.subtitlesEnabled
                    ? (c.hasSubtitles ? '双语' : '字幕')
                    : '字幕关',
                active: c.subtitlesEnabled,
                tooltip: '显示 / 隐藏字幕',
                onTap: c.toggleSubtitles,
              ),
              const SizedBox(width: 2),
              _TextControl(
                label: '${c.speed}x',
                tooltip: '播放速度',
                onTap: c.cycleSpeed,
              ),
              const SizedBox(width: 2),
              MiniIconButton(
                icon: Icons.picture_in_picture_alt_rounded,
                tooltip: '迷你置顶小窗 · P',
                color: const Color(0xCCFFFFFF),
                onTap: () => c.setMiniMode(true),
              ),
              const SizedBox(width: 2),
              MiniIconButton(
                icon: Icons.open_in_full_rounded,
                tooltip: '进入极简全屏模式',
                color: const Color(0xCCFFFFFF),
                onTap: () => c.setMinimalMode(true),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({required this.controller});

  final LumareelController controller;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: controller.playing ? '暂停 · Space' : '播放 · Space',
      child: Material(
        color: LColors.accent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: SystemMouseCursors.click,
          onTap: controller.togglePlay,
          hoverColor: const Color(0x22000000),
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(
              controller.playing
                  ? Icons.pause_rounded
                  : Icons.play_arrow_rounded,
              size: 25,
              color: LColors.onAccent,
            ),
          ),
        ),
      ),
    );
  }
}

class _TransportButton extends StatelessWidget {
  const _TransportButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MiniIconButton(
      icon: icon,
      tooltip: tooltip,
      onTap: onTap,
      size: 32,
      iconSize: 19,
      color: const Color(0xE6FFFFFF),
    );
  }
}

class _TextControl extends StatelessWidget {
  const _TextControl({
    required this.label,
    this.icon,
    this.active = false,
    this.tooltip,
    this.onTap,
  });

  final String label;
  final IconData? icon;
  final bool active;
  final String? tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = active ? LColors.accent : const Color(0xCCFFFFFF);
    final content = Material(
      color: active
          ? LColors.accent.withValues(alpha: 0.10)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        mouseCursor: onTap != null
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onTap: onTap,
        hoverColor: const Color(0x1AFFFFFF),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 16, color: color),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return tooltip == null
        ? content
        : Tooltip(message: tooltip!, child: content);
  }
}

class _SubtitleCard extends StatefulWidget {
  const _SubtitleCard({required this.controller});

  final LumareelController controller;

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
              Flexible(
                child: LTag(
                  label: c.hasSubtitles
                      ? '已加载 ${c.subtitleName ?? 'SRT'}'
                      : '未加载字幕',
                  color: c.hasSubtitles ? LColors.mint : LColors.muted,
                  dot: true,
                ),
              ),
              const Spacer(),
              if (c.hasSubtitles)
                MiniIconButton(
                  icon: c.subtitlesEnabled
                      ? Icons.visibility_rounded
                      : Icons.visibility_off_rounded,
                  tooltip: c.subtitlesEnabled ? '隐藏字幕' : '显示字幕',
                  onTap: c.toggleSubtitles,
                ),
              MiniIconButton(
                icon: Icons.file_upload_outlined,
                tooltip: '导入 / 替换 SRT 字幕',
                onTap: c.hasMedia ? c.importSubtitle : null,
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
                        LButton(
                          label: '导入 SRT 字幕',
                          icon: Icons.file_upload_outlined,
                          height: 32,
                          onTap: c.importSubtitle,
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

class _FileCard extends StatelessWidget {
  const _FileCard({required this.controller});

  final LumareelController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final media = c.current;
    final listNames = media == null
        ? ''
        : c.videoLists
              .where((list) => list.paths.contains(media.path))
              .map((list) => list.title)
              .join('、');
    return LPanel(
      padding: const EdgeInsets.fromLTRB(16, 13, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.insert_drive_file_outlined,
                size: 16,
                color: LColors.muted,
              ),
              const SizedBox(width: 7),
              const Text(
                '当前文件',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              if (media != null)
                MiniIconButton(
                  icon: Icons.playlist_add_rounded,
                  tooltip: '加入视频列表',
                  onTap: () => showAddToListDialog(context, c, media),
                ),
              LButton(
                label: media == null ? '打开' : '换一个',
                icon: Icons.folder_open_rounded,
                kind: LButtonKind.quiet,
                height: 28,
                onTap: c.openFilePicker,
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (media == null)
            const Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '尚未打开视频',
                      style: TextStyle(fontSize: 13, color: LColors.muted),
                    ),
                    SizedBox(height: 4),
                    Text(
                      '打开本地视频后，这里会显示文件信息与续播位置',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11, color: LColors.muted2),
                    ),
                  ],
                ),
              ),
            )
          else ...[
            Text(
              media.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 2),
            Text(
              media.isRemote ? '在线播放 · 网络流' : media.fileName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: LColors.muted2),
            ),
            const SizedBox(height: 9),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _MetaRow(
                    label: '时长',
                    value: c.duration.inMilliseconds > 0
                        ? formatClock(c.duration)
                        : '读取中…',
                  ),
                  _MetaRow(
                    label: '上次位置',
                    value: formatClock(
                      Duration(milliseconds: media.lastPositionMs),
                    ),
                  ),
                  _MetaRow(
                    label: '字幕',
                    value: c.hasSubtitles ? (c.subtitleName ?? '已加载') : '未加载',
                  ),
                  _MetaRow(
                    label: '视频列表',
                    value: listNames.isEmpty ? '未加入' : listNames,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 11.5, color: LColors.muted2),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11.5, color: LColors.muted),
          ),
        ),
      ],
    );
  }
}

Future<void> _showStageContextMenu(
  BuildContext context,
  LumareelController c,
  Offset globalPosition, {
  required bool minimal,
}) async {
  if (c.current == null) return;
  final overlay = Overlay.of(context).context.findRenderObject();
  if (overlay is! RenderBox) return;
  final position = RelativeRect.fromRect(
    Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 0, 0),
    Offset.zero & overlay.size,
  );
  PopupMenuItem<String> item(
    String value,
    IconData icon,
    String label, {
    String? hint,
    Color? color,
  }) {
    return PopupMenuItem<String>(
      value: value,
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Icon(icon, size: 16, color: color ?? LColors.muted),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 12.5, color: color ?? LColors.text),
            ),
          ),
          if (hint != null)
            Text(
              hint,
              style: const TextStyle(fontSize: 10, color: LColors.muted2),
            ),
        ],
      ),
    );
  }

  const recordColor = Color(0xFFDE958C);
  final selected = await showMenu<String>(
    context: context,
    position: position,
    color: LColors.panel,
    elevation: 14,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: const BorderSide(color: LColors.line),
    ),
    items: [
      item(
        'play',
        c.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
        c.playing ? '暂停' : '播放',
      ),
      item('screenshot', Icons.photo_camera_outlined, '截图当前帧', hint: 'S'),
      item(
        'record',
        c.recording
            ? Icons.stop_circle_outlined
            : Icons.fiber_manual_record_outlined,
        c.recording ? '停止并保存录制' : '开始录制片段',
        hint: 'R',
        color: c.recording ? recordColor : null,
      ),
      const PopupMenuDivider(height: 8, color: LColors.line),
      item(
        'bookmark',
        Icons.bookmark_add_outlined,
        '在 ${formatClock(c.position)} 添加书签',
        hint: 'M',
      ),
      item('bookmarks', Icons.bookmarks_outlined, '书签面板', hint: 'K'),
      item('loop_a', Icons.first_page_rounded, '设 A 点'),
      item('loop_b', Icons.last_page_rounded, '设 B 点'),
      if (c.loopAms != null)
        item('loop_clear', Icons.loop_rounded, '清除 A-B 循环'),
      item('tools', Icons.tune_rounded, '播放工具（片头片尾 / 字幕 / 睡眠）', hint: 'T'),
      if (c.currentSeries != null)
        item('series', Icons.video_library_outlined, '剧集列表', hint: 'L'),
      const PopupMenuDivider(height: 8, color: LColors.line),
      item(
        'minimal',
        Icons.open_in_full_rounded,
        minimal ? '退出极简全屏' : '极简全屏',
        hint: 'B',
      ),
      item('mini', Icons.picture_in_picture_alt_rounded, '迷你置顶小窗', hint: 'P'),
      item('shortcuts', Icons.keyboard_outlined, '快捷键与设置'),
    ],
  );
  if (selected == null || !context.mounted) return;
  switch (selected) {
    case 'play':
      await c.togglePlay();
    case 'screenshot':
      await c.takeScreenshot();
    case 'record':
      if (c.recording) {
        await c.stopRecording();
      } else {
        await c.startRecording();
      }
    case 'bookmark':
      await c.addBookmark();
    case 'bookmarks':
      if (context.mounted) await showBookmarksDialog(context, c);
    case 'loop_a':
      c.setLoopPointA();
    case 'loop_b':
      c.setLoopPointB();
    case 'loop_clear':
      c.clearLoop();
    case 'tools':
      if (context.mounted) await showPlayerToolsDialog(context, c);
    case 'series':
      if (context.mounted) await showSeriesDrawer(context, c);
    case 'minimal':
      await c.setMinimalMode(!minimal);
    case 'mini':
      await c.setMiniMode(true);
    case 'shortcuts':
      c.setSection(AppSection.settings);
  }
}

String _clockLabel(int ms) {
  final total = ms < 0 ? 0 : ms ~/ 1000;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

class _LoopStepBar extends StatelessWidget {
  const _LoopStepBar({required this.controller});

  final LumareelController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final a = c.loopAms;
    if (a == null) return const SizedBox.shrink();
    final b = c.loopBms;
    return Row(
      children: [
        const Icon(Icons.repeat_rounded, size: 14, color: LColors.accent),
        const SizedBox(width: 5),
        const Text(
          'A-B 循环',
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: LColors.accent,
          ),
        ),
        const SizedBox(width: 8),
        _LoopChip(
          label: 'A ${_clockLabel(a)}',
          onTap: c.setLoopPointA,
          active: true,
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 4),
          child: Icon(
            Icons.arrow_forward_rounded,
            size: 12,
            color: LColors.muted2,
          ),
        ),
        _LoopChip(
          label: b == null ? '在此设 B 点' : 'B ${_clockLabel(b)}',
          onTap: c.setLoopPointB,
          active: b != null,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            b == null ? '播放到结束位置后点「在此设 B 点」' : '播放到 B 点自动回到 A 点',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10.5, color: LColors.muted),
          ),
        ),
        LButton(
          label: '清除',
          height: 26,
          kind: LButtonKind.quiet,
          onTap: c.clearLoop,
        ),
      ],
    );
  }
}

class _LoopChip extends StatelessWidget {
  const _LoopChip({
    required this.label,
    required this.onTap,
    required this.active,
  });

  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? const Color(0x246FBAFF) : const Color(0x14FFFFFF),
      borderRadius: BorderRadius.circular(6),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        onTap: onTap,
        child: Container(
          height: 24,
          padding: const EdgeInsets.symmetric(horizontal: 7),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: active
                  ? LColors.accent.withValues(alpha: 0.25)
                  : LColors.line,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: active ? FontWeight.w600 : FontWeight.w500,
              color: active ? LColors.accent : LColors.muted,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact always-on-top window used by `LumareelController.miniMode`.
class MiniPlayerPage extends StatelessWidget {
  const MiniPlayerPage({super.key, required this.controller});

  final LumareelController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final media = c.current;
    final cue = c.activeCue;
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: media == null ? c.openFilePicker : c.togglePlay,
            onDoubleTap: () => c.setMiniMode(false),
            onLongPressStart: (_) => unawaited(c.startSpeedHold()),
            onLongPressEnd: (_) => unawaited(c.endSpeedHold()),
            onLongPressCancel: () => unawaited(c.endSpeedHold()),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: media != null
                  ? _VideoHost(controller: c)
                  : const ColoredBox(
                      color: Color(0xFF0D0E11),
                      child: Center(
                        child: Icon(
                          Icons.movie_outlined,
                          size: 42,
                          color: LColors.muted2,
                        ),
                      ),
                    ),
            ),
          ),
          if (media != null && c.holdingSpeed)
            const Positioned(
              top: 42,
              left: 0,
              right: 0,
              child: Center(
                child: _GlassChip(
                  label: '2.0× 快进中',
                  accent: LColors.accent,
                  dot: true,
                ),
              ),
            ),
          if (media != null && cue != null)
            Positioned.fill(
              child: IgnorePointer(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 48),
                    child: _SubtitleOverlay(
                      cue: cue,
                      fontSize: c.subtitleFontSize.clamp(12.0, 20.0),
                      outline: c.subtitleOutline,
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Container(
              height: 34,
              padding: const EdgeInsets.only(left: 10, right: 3),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xCC000000), Color(0x00000000)],
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: WindowDragRegion(
                      controller: c,
                      onDoubleTap: () => c.setMiniMode(false),
                      child: Container(
                        height: 34,
                        alignment: Alignment.centerLeft,
                        child: const Row(
                          children: [
                            LumareelMark(size: 18, radius: 5),
                            SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Lumareel · 迷你小窗',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xD9FFFFFF),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  MiniIconButton(
                    icon: Icons.open_in_full_rounded,
                    tooltip: '恢复主窗口 · Esc',
                    onTap: () => c.setMiniMode(false),
                    size: 26,
                    iconSize: 14,
                    color: const Color(0xD9FFFFFF),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(10, 22, 8, 7),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x00000000), Color(0xCC000000)],
                ),
              ),
              child: Row(
                children: [
                  MiniIconButton(
                    icon: Icons.replay_10_rounded,
                    tooltip: '后退 10 秒',
                    onTap: () => c.seekBy(-10),
                    size: 30,
                    iconSize: 17,
                    color: const Color(0xE6FFFFFF),
                  ),
                  const SizedBox(width: 2),
                  Material(
                    color: LColors.accent,
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      mouseCursor: SystemMouseCursors.click,
                      onTap: c.togglePlay,
                      child: SizedBox(
                        width: 36,
                        height: 36,
                        child: Icon(
                          c.playing
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          size: 21,
                          color: LColors.onAccent,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  MiniIconButton(
                    icon: Icons.forward_10_rounded,
                    tooltip: '前进 10 秒',
                    onTap: () => c.seekBy(10),
                    size: 30,
                    iconSize: 17,
                    color: const Color(0xE6FFFFFF),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      media == null
                          ? '未在播放'
                          : '${formatClock(c.position)} / ${formatClock(c.duration)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: Color(0xD9FFFFFF),
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  MiniIconButton(
                    icon: c.subtitlesEnabled
                        ? Icons.closed_caption_rounded
                        : Icons.closed_caption_off_rounded,
                    tooltip: '显示 / 隐藏字幕',
                    onTap: c.toggleSubtitles,
                    size: 28,
                    iconSize: 16,
                    color: c.subtitlesEnabled
                        ? LColors.accent
                        : const Color(0x99FFFFFF),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Custom timeline with hover frame preview, click-to-seek and drag scrubbing.
/// Built on LayoutBuilder + MouseRegion so the pointer location can be mapped
/// to a timestamp; frames are generated lazily by the controller via ffmpeg.
class _TimelineScrubber extends StatefulWidget {
  const _TimelineScrubber({
    required this.controller,
    required this.dragValue,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final LumareelController controller;
  final double? dragValue;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  State<_TimelineScrubber> createState() => _TimelineScrubberState();
}

class _TimelineScrubberState extends State<_TimelineScrubber> {
  double? _hoverRatio;
  int? _hoverSeconds;
  String? _previewPath;
  bool _loading = false;
  double? _dragRatio;
  Timer? _debounce;
  int _token = 0;
  final Map<int, String> _cache = {};

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _onHover(double dx, double width) {
    if (_dragRatio != null) return;
    if (width <= 0) return;
    final total = widget.controller.duration.inMilliseconds;
    if (total <= 0) return;
    final ratio = (dx / width).clamp(0.0, 1.0);
    final seconds = (ratio * total / 1000).floor().clamp(
      0,
      widget.controller.duration.inSeconds,
    );
    if (_hoverSeconds == seconds && _hoverRatio != null) {
      setState(() => _hoverRatio = ratio);
      return;
    }
    _debounce?.cancel();
    final token = ++_token;
    final cached = _cache[seconds];
    setState(() {
      _hoverRatio = ratio;
      _hoverSeconds = seconds;
      _previewPath = cached;
      _loading = cached == null;
    });
    if (cached != null) return;
    _debounce = Timer(const Duration(milliseconds: 160), () async {
      final path = await widget.controller.previewFrameAt(seconds);
      if (!mounted || token != _token) return;
      if (path != null) _cache[seconds] = path;
      setState(() {
        _previewPath = path;
        _loading = false;
      });
    });
  }

  void _clearHover() {
    _debounce?.cancel();
    _token++;
    if (_hoverRatio == null && _hoverSeconds == null) return;
    setState(() {
      _hoverRatio = null;
      _hoverSeconds = null;
      _previewPath = null;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final total = c.duration.inMilliseconds;
    final ratio = (widget.dragValue ?? (total > 0 ? c.progress : 0.0)).clamp(
      0.0,
      1.0,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final x = ratio * width;
        final previewLeft = (((_hoverRatio ?? 0.0) * width) - 88)
            .clamp(0.0, math.max(0.0, width - 176))
            .toDouble();
        return MouseRegion(
          cursor: total > 0
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          onHover: (event) => _onHover(event.localPosition.dx, width),
          onExit: (_) => _clearHover(),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: total > 0
                ? (details) => widget.onChangeEnd(
                    (details.localPosition.dx / width).clamp(0.0, 1.0),
                  )
                : null,
            onHorizontalDragStart: total > 0
                ? (details) {
                    final r = (details.localPosition.dx / width).clamp(
                      0.0,
                      1.0,
                    );
                    _debounce?.cancel();
                    _token++;
                    setState(() {
                      _dragRatio = r;
                      _hoverRatio = null;
                      _hoverSeconds = null;
                      _previewPath = null;
                      _loading = false;
                    });
                    widget.onChanged(r);
                  }
                : null,
            onHorizontalDragUpdate: total > 0
                ? (details) {
                    final r = (details.localPosition.dx / width).clamp(
                      0.0,
                      1.0,
                    );
                    _dragRatio = r;
                    widget.onChanged(r);
                  }
                : null,
            onHorizontalDragEnd: total > 0
                ? (_) {
                    final r = _dragRatio ?? ratio;
                    _dragRatio = null;
                    widget.onChangeEnd(r);
                  }
                : null,
            onHorizontalDragCancel: total > 0
                ? () {
                    final r = _dragRatio;
                    _dragRatio = null;
                    if (r != null) widget.onChangeEnd(r);
                  }
                : null,
            child: SizedBox(
              height: 22,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 9,
                    height: 4,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0x3DFFFFFF),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    width: x,
                    top: 9,
                    height: 4,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: LColors.accent,
                        borderRadius: BorderRadius.circular(99),
                        boxShadow: const [
                          BoxShadow(color: Color(0x666FBAFF), blurRadius: 10),
                        ],
                      ),
                    ),
                  ),
                  if (total > 0 && c.loopAms != null && c.loopBms != null)
                    Positioned(
                      left: ((c.loopAms! / total).clamp(0.0, 1.0) * width)
                          .toDouble(),
                      width:
                          (((c.loopBms! - c.loopAms!) / total).clamp(0.0, 1.0) *
                                  width)
                              .toDouble(),
                      top: 8,
                      height: 6,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: const Color(0x406FBAFF),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  if (total > 0 && c.loopAms != null)
                    Positioned(
                      left: ((c.loopAms! / total).clamp(0.0, 1.0) * width - 1.5)
                          .clamp(0.0, math.max(0.0, width - 3))
                          .toDouble(),
                      top: 2,
                      width: 3,
                      height: 18,
                      child: const ColoredBox(color: LColors.accent),
                    ),
                  if (total > 0 && c.loopBms != null)
                    Positioned(
                      left: ((c.loopBms! / total).clamp(0.0, 1.0) * width - 1.5)
                          .clamp(0.0, math.max(0.0, width - 3))
                          .toDouble(),
                      top: 2,
                      width: 3,
                      height: 18,
                      child: const ColoredBox(color: LColors.mint),
                    ),
                  Positioned(
                    left: (x - 6).clamp(0.0, math.max(0.0, width - 12)),
                    top: 5,
                    width: 12,
                    height: 12,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: LColors.accent,
                        shape: BoxShape.circle,
                        border: Border.all(color: const Color(0x33000000)),
                        boxShadow: const [
                          BoxShadow(color: Color(0x446FBAFF), blurRadius: 8),
                        ],
                      ),
                    ),
                  ),
                  for (final bookmark in c.bookmarks)
                    if (total > 0)
                      Positioned(
                        left:
                            ((bookmark.timeMs / total).clamp(0.0, 1.0) * width -
                                    1.5)
                                .clamp(0.0, math.max(0.0, width - 3))
                                .toDouble(),
                        top: 4,
                        width: 3,
                        height: 14,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: const Color(0xFFD8D1B8),
                            borderRadius: BorderRadius.circular(2),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x66000000),
                                blurRadius: 3,
                              ),
                            ],
                          ),
                        ),
                      ),
                  if (_hoverRatio != null && _hoverSeconds != null)
                    Positioned(
                      left: previewLeft,
                      bottom: 28,
                      child: _HoverFramePreview(
                        time: _hoverSeconds!,
                        path: _previewPath,
                        loading: _loading,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _HoverFramePreview extends StatelessWidget {
  const _HoverFramePreview({
    required this.time,
    required this.path,
    required this.loading,
  });

  final int time;
  final String? path;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final m = (time ~/ 60).toString().padLeft(2, '0');
    final s = (time % 60).toString().padLeft(2, '0');
    return Container(
      width: 176,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xF016181B),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: LColors.lineStrong),
        boxShadow: const [
          BoxShadow(
            color: Color(0x99000000),
            blurRadius: 22,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              width: 168,
              height: 94,
              child: path != null
                  ? Image.file(
                      File(path!),
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      errorBuilder: (_, _, _) => const ColoredBox(
                        color: Color(0xFF16181B),
                        child: Center(
                          child: Icon(
                            Icons.hide_image_outlined,
                            size: 22,
                            color: LColors.muted2,
                          ),
                        ),
                      ),
                    )
                  : ColoredBox(
                      color: const Color(0xFF16181B),
                      child: Center(
                        child: loading
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Color(0xFFD8D1B8),
                                ),
                              )
                            : const Icon(
                                Icons.hide_image_outlined,
                                size: 22,
                                color: LColors.muted2,
                              ),
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Row(
              children: [
                Text(
                  '$m:$s',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFE8E2D0),
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const Spacer(),
                Text(
                  path != null
                      ? '帧预览'
                      : loading
                      ? '加载中…'
                      : '暂无预览',
                  style: const TextStyle(fontSize: 10.5, color: LColors.muted2),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
