// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show PointerEnterEvent, PointerExitEvent, PointerScrollEvent;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:window_manager/legacy.dart' as wm;

import '../app_controller.dart';
import '../models/download_task.dart';
import '../models/media_item.dart';
import '../models/playback_segments.dart';
import '../services/download_utils.dart';
import '../services/playback_extras.dart';
import '../services/playback_buffer.dart';
import '../services/playback_control_spec.dart';
import '../services/playback_loop_mode.dart';
import '../services/series_grouping.dart';
import '../services/subtitle_layout.dart';
import '../services/web_playback_resolver.dart';
import '../services/ytdlp_service.dart';
import '../theme.dart';
import 'batch_download_dialog.dart';
import 'bookmarks_dialog.dart';
import 'dialogs.dart';
import 'downloads_page.dart';
import 'loop_timeline.dart';
import 'media_cover.dart';
import 'media_settings_dialog.dart';
import 'player_tools.dart';
import 'playback_extras_dialog.dart';
import 'segments_dialog.dart';
import 'subtitle_overlay.dart';
import 'subtitle_dialog.dart';
import 'video_tone_dialog.dart';
import 'widgets.dart';

IconData _remoteDownloadIcon(DownloadTask? task) {
  if (task == null) return Icons.download_rounded;
  return switch (task.status) {
    DownloadStatus.completed => Icons.download_done_rounded,
    DownloadStatus.downloading => Icons.downloading_rounded,
    DownloadStatus.queued => Icons.schedule_rounded,
    DownloadStatus.paused => Icons.pause_circle_outline_rounded,
    DownloadStatus.failed => Icons.error_outline_rounded,
    DownloadStatus.canceled => Icons.download_rounded,
  };
}

String _remoteDownloadTooltip(DownloadTask? task) {
  if (task == null) return '下载当前视频';
  return switch (task.status) {
    DownloadStatus.completed => '已下载完成 · 点击查看下载页',
    DownloadStatus.downloading => '正在下载 · 点击查看下载页',
    DownloadStatus.queued => '已在下载队列 · 点击查看下载页',
    DownloadStatus.paused => '下载已暂停 · 点击查看下载页',
    DownloadStatus.failed => '下载失败 · 点击前往下载页',
    DownloadStatus.canceled => '下载当前视频',
  };
}

/// Handles the player's remote-download action. It reuses the stream already
/// playing instead of resolving the webpage again, so active playback and its
/// buffer stay untouched. An already queued URL only shows a notice.
Future<void> _handleRemoteDownload(
  BuildContext context,
  LumareelController controller,
) async {
  final media = controller.current;
  if (media == null || !media.isRemote) return;
  await showDownloadForCurrentRemote(context, controller);
}

enum _SubtitleControlAction { toggle, dialog }

class PlayerPage extends StatefulWidget {
  const PlayerPage({
    super.key,
    required this.controller,
    this.minimal = false,
    this.chromeVisible,
  });

  final LumareelController controller;
  final bool minimal;

  /// Optional visibility controller for the bottom controls (used by the
  /// fullscreen/minimal mode to hide its chrome while the mouse is away).
  final ValueListenable<bool>? chromeVisible;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  bool _sidePanelOpen = true;

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    if (widget.minimal) {
      return SizedBox.expand(
        child: _Stage(
          controller: c,
          minimal: true,
          chromeVisible: widget.chromeVisible,
          onToggleMinimalMode: () => unawaited(c.toggleMinimalMode()),
        ),
      );
    }
    // Tencent-style player layout: full video stage on the left and an optional
    // "选集" side panel (series episodes / playlist) on the right. Subtitles
    // render directly over the stage; info & subtitle settings are on demand.
    final showPanel = c.current != null && _sidePanelOpen;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: _Stage(
            controller: c,
            minimal: false,
            sidePanelOpen: showPanel,
            chromeVisible: widget.chromeVisible,
            onToggleMinimalMode: () => unawaited(c.toggleMinimalMode()),
            onToggleSidePanel: () {
              setState(() => _sidePanelOpen = !_sidePanelOpen);
            },
          ),
        ),
        if (showPanel) ...[
          const SizedBox(width: 12),
          SizedBox(
            width: 320,
            child: _PlayerSidePanel(
              controller: c,
              onClose: () => setState(() => _sidePanelOpen = false),
            ),
          ),
        ],
      ],
    );
  }
}

/// On-demand subtitle panel: track list, import/replace, visibility toggle and
/// a shortcut to the subtitle style/delay controls. Subtitles themselves stay
/// on the video stage; nothing about the cue list is permanently shown there.
/// Compact video information dialog (replaces the permanently visible
/// "current file" card that used to sit under the player).
Future<void> showVideoInfoDialog(
  BuildContext context,
  LumareelController controller,
) async {
  if (controller.current == null) return;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(28),
      child: SizedBox(
        width: 560,
        height: 600,
        child: ListenableBuilder(
          listenable: Listenable.merge([controller, controller.playheadTick]),
          builder: (_, _) => _FileCard(
            controller: controller,
            dialogMode: true,
            onClose: () => Navigator.of(dialogContext).pop(),
          ),
        ),
      ),
    ),
  );
}

/// Opens the current series drawer when the playing item belongs to a series,
/// otherwise opens the full series directory (so the button is always useful).
Future<void> showSeriesForCurrent(
  BuildContext context,
  LumareelController controller,
) async {
  if (controller.currentSeries != null) {
    await showSeriesDrawer(context, controller);
  } else {
    await showSeriesDirectory(context, controller);
  }
}

class _Stage extends StatelessWidget {
  const _Stage({
    required this.controller,
    required this.minimal,
    this.sidePanelOpen = false,
    this.chromeVisible,
    this.onToggleSidePanel,
    this.onToggleMinimalMode,
  });

  final LumareelController controller;
  final bool minimal;
  final bool sidePanelOpen;
  final ValueListenable<bool>? chromeVisible;
  final VoidCallback? onToggleSidePanel;
  final VoidCallback? onToggleMinimalMode;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final media = c.current;
    final cue = c.activeCue;
    final watchDownload = c.currentDownloadTask;
    final visibility = chromeVisible;
    final readabilityGradient = IgnorePointer(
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
    );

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
                  child: _StagePointer(
                    chromeVisible: visibility,
                    child: _VideoHost(
                      key: ValueKey(
                        '${c.current?.path}|${c.videoSurfaceRevision}',
                      ),
                      controller: c,
                    ),
                  ),
                ),
              ),
            )
          else
            const LumareelPoster(variant: 0),

          // Readability gradients: present while the controls / progress bar
          // are visible. In minimal/fullscreen mode the chrome auto-hides, so
          // the gradient fades out with it instead of leaving the picture
          // permanently dark at the top and bottom.
          if (visibility == null)
            readabilityGradient
          else
            ValueListenableBuilder<bool>(
              valueListenable: visibility,
              child: readabilityGradient,
              builder: (context, shown, child) => IgnorePointer(
                ignoring: !shown,
                child: AnimatedOpacity(
                  opacity: shown ? 1 : 0,
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOut,
                  child: child,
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
                  _GlassChip(
                    label: media == null
                        ? '本地优先'
                        : media.isRemote
                        ? '远程'
                        : '本地',
                    dot: true,
                    accent: media?.isRemote == true ? LColors.blue : null,
                  ),
                  const SizedBox(width: 7),
                  if (media == null)
                    const _GlassChip(label: 'Windows 预览版')
                  else
                    Flexible(
                      child: _GlassChip(
                        label: c.hasSubtitles
                            ? '字幕 · ${c.subtitleName ?? '已加载'}'
                            : '未加载字幕',
                        dot: c.hasSubtitles,
                        accent: c.hasSubtitles ? LColors.mint : null,
                        truncate: true,
                      ),
                    ),
                  if (watchDownload != null) ...[
                    const SizedBox(width: 7),
                    WatchDownloadChip(
                      task: watchDownload,
                      duration: c.duration,
                      followingRemote: c.current?.isRemote == true,
                    ),
                  ],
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

          if (media != null && (c.playbackEnded || c.sleepPaused))
            Positioned(
              top: 66,
              left: 0,
              right: 0,
              child: Center(child: _PlaybackNoticeChip(controller: c)),
            ),

          if (media == null) _EmptyStage(controller: c),

          if (media != null && cue != null)
            Positioned.fill(
              child: IgnorePointer(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final editingExtra = c.segmentEditing
                        ? 118.0
                        : c.loopEditing
                        ? 82.0
                        : (c.loopAms != null ? 34.0 : 0.0);
                    final displayMetrics = subtitleDisplayMetrics(
                      baseFontSize: c.subtitleFontSize,
                      stageWidth: constraints.maxWidth,
                      stageHeight: constraints.maxHeight,
                      mode: minimal
                          ? SubtitleDisplayMode.fullscreen
                          : SubtitleDisplayMode.windowed,
                    );
                    final topReserve = math.max(
                      64.0,
                      displayMetrics.fontSize * 2.5,
                    );
                    Widget buildLayer(bool controlsVisible) {
                      final bottom = subtitleBottomOffset(
                        stageWidth: constraints.maxWidth,
                        stageHeight: constraints.maxHeight,
                        position: c.subtitlePosition,
                        controlsVisible: controlsVisible,
                        videoAspectRatio: c.videoAspectRatio,
                        editingExtra: editingExtra,
                        topReserve: topReserve,
                      );
                      return Align(
                        alignment: Alignment.bottomCenter,
                        child: AnimatedPadding(
                          duration: const Duration(milliseconds: 160),
                          curve: Curves.easeOutCubic,
                          padding: EdgeInsets.fromLTRB(
                            displayMetrics.horizontalPadding,
                            0,
                            displayMetrics.horizontalPadding,
                            bottom,
                          ),
                          child: SubtitleOverlay(
                            key: const ValueKey('player-subtitle-overlay'),
                            cue: cue,
                            fontSize: displayMetrics.fontSize,
                            outline: c.subtitleOutline,
                          ),
                        ),
                      );
                    }

                    if (visibility == null) return buildLayer(true);
                    return ValueListenableBuilder<bool>(
                      valueListenable: visibility,
                      builder: (context, shown, _) => buildLayer(shown),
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
                  actionLabel: c.noticeFileActionLabel,
                  onAction: c.noticeFilePath == null
                      ? null
                      : () => unawaited(c.openNoticeFile()),
                  onReveal: c.noticeFilePath == null
                      ? null
                      : () => unawaited(c.revealNoticeFile()),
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
            Positioned(left: 0, right: 0, bottom: 0, child: _buildControls(c)),
        ],
      ),
    );
  }

  Widget _buildControls(LumareelController c) {
    final controls = _PlayerControls(
      controller: c,
      sidePanelOpen: sidePanelOpen,
      onToggleSidePanel: onToggleSidePanel,
      onToggleMinimalMode:
          onToggleMinimalMode ?? () => unawaited(c.toggleMinimalMode()),
    );
    final visible = chromeVisible;
    if (visible == null) return controls;
    return ValueListenableBuilder<bool>(
      valueListenable: visible,
      child: controls,
      builder: (context, shown, child) => IgnorePointer(
        ignoring: !shown,
        child: AnimatedOpacity(
          opacity: shown ? 1 : 0,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          child: child,
        ),
      ),
    );
  }
}

/// Caches the Video widget instance so playhead ticks and local control state
/// changes do not rebuild the video surface.
class _VideoHost extends StatefulWidget {
  const _VideoHost({super.key, required this.controller});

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
  void initState() {
    super.initState();
    widget.controller.onVideoSurfaceMounted();
  }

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

/// Pointer cursor over the video picture. In minimal fullscreen the cursor
/// hides together with the chrome, and the next pointer move brings both back.
class _StagePointer extends StatelessWidget {
  const _StagePointer({required this.chromeVisible, required this.child});

  final ValueListenable<bool>? chromeVisible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final visible = chromeVisible;
    if (visible == null) {
      return MouseRegion(cursor: SystemMouseCursors.click, child: child);
    }
    return ValueListenableBuilder<bool>(
      valueListenable: visible,
      child: child,
      builder: (context, shown, child) => MouseRegion(
        cursor: shown ? SystemMouseCursors.click : SystemMouseCursors.none,
        child: child,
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

/// Compact status chip shown while watching a growing download file. It shows
/// the download percentage and how much of the video is approximately cached,
/// so the user does not need to open the downloads page mid-playback.
class WatchDownloadChip extends StatelessWidget {
  const WatchDownloadChip({
    super.key,
    required this.task,
    required this.duration,
    this.followingRemote = false,
  });

  final DownloadTask task;
  final Duration duration;

  /// True when the player is streaming the remote URL being downloaded, so
  /// completion will switch playback to the local file at the same position.
  final bool followingRemote;

  @override
  Widget build(BuildContext context) {
    final progress = task.progress.clamp(0.0, 1.0);
    final percent = (progress * 100).round();
    final durationMs = duration.inMilliseconds;
    final cachedMs = durationMs > 0 ? (durationMs * progress).round() : 0;
    final cachedLabel = cachedMs > 0 ? _clockLabel(cachedMs) : null;
    final isCurrentRemoteDownload = followingRemote;
    final String label;
    final Color accent;
    switch (task.status) {
      case DownloadStatus.downloading:
        accent = LColors.mint;
        if (percent <= 0) {
          label = isCurrentRemoteDownload ? '当前视频下载中' : '边下边看 · 下载中';
        } else {
          if (isCurrentRemoteDownload) {
            label = '当前视频下载中 $percent%';
          } else {
            label = cachedLabel == null
                ? '下载中 $percent%'
                : '下载中 $percent% · 已缓存 $cachedLabel';
          }
        }
      case DownloadStatus.paused:
        accent = LColors.amber;
        label = isCurrentRemoteDownload
            ? '当前视频下载已暂停 $percent%'
            : '下载已暂停 $percent%';
      case DownloadStatus.failed:
        accent = LColors.danger;
        label = isCurrentRemoteDownload
            ? '当前视频下载中断 $percent%'
            : '下载中断 $percent%';
      case DownloadStatus.queued:
        accent = LColors.accent;
        label = isCurrentRemoteDownload ? '当前视频下载排队中' : '下载排队中';
      case DownloadStatus.canceled:
      case DownloadStatus.completed:
        accent = LColors.mint;
        label = '下载完成';
    }
    final bytes = YtDlpService.formatBytes(task.downloadedBytes);
    final total = task.totalBytes > 0
        ? ' / ${YtDlpService.formatBytes(task.totalBytes)}'
        : '';
    final tip = StringBuffer('已下载 $bytes$total');
    if (isCurrentRemoteDownload) {
      tip.write(' · 完成后自动切换到本地文件，并保持播放位置');
    } else if (cachedLabel != null) {
      tip.write(' · 约可看到 $cachedLabel / ${_clockLabel(durationMs)}');
    }
    return Tooltip(
      message: tip.toString(),
      child: _GlassChip(label: label, dot: true, accent: accent),
    );
  }
}

class _GlassChip extends StatelessWidget {
  const _GlassChip({
    required this.label,
    this.dot = false,
    this.accent,
    this.truncate = false,
  });

  final String label;
  final bool dot;
  final Color? accent;
  final bool truncate;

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
          if (truncate)
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                softWrap: false,
                style: TextStyle(
                  color: color.withValues(alpha: 0.92),
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.25,
                ),
              ),
            )
          else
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
    this.actionLabel,
    this.onAction,
    this.onReveal,
  });

  final IconData icon;
  final Color color;
  final String message;
  final VoidCallback? onClose;
  final bool compact;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onReveal;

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
              child: onAction == null
                  ? Text(
                      message,
                      style: const TextStyle(fontSize: 12, color: LColors.text),
                      overflow: TextOverflow.ellipsis,
                    )
                  : Tooltip(
                      message: '点击${actionLabel ?? '打开'}',
                      child: InkWell(
                        mouseCursor: SystemMouseCursors.click,
                        onTap: onAction,
                        child: Text(
                          message,
                          style: const TextStyle(
                            fontSize: 12,
                            color: LColors.text,
                            decoration: TextDecoration.underline,
                            decorationColor: Color(0x66FFFFFF),
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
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
          if (onAction != null) ...[
            const SizedBox(width: 8),
            LButton(
              label: actionLabel ?? '打开',
              height: 26,
              kind: LButtonKind.quiet,
              tooltip: message,
              onTap: onAction,
            ),
          ],
          if (onReveal != null) ...[
            const SizedBox(width: 2),
            MiniIconButton(
              icon: Icons.folder_open_rounded,
              tooltip: '在文件夹中显示',
              onTap: onReveal,
              size: 24,
              iconSize: 14,
            ),
          ],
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
  const _PlayerControls({
    required this.controller,
    this.sidePanelOpen = false,
    this.onToggleSidePanel,
    this.onToggleMinimalMode,
  });

  final LumareelController controller;
  final bool sidePanelOpen;
  final VoidCallback? onToggleSidePanel;
  final VoidCallback? onToggleMinimalMode;

  @override
  State<_PlayerControls> createState() => _PlayerControlsState();
}

class _PlayerControlsState extends State<_PlayerControls> {
  double? _dragValue;
  final FocusNode _volumeFocus = FocusNode(
    canRequestFocus: false,
    skipTraversal: true,
    debugLabel: 'lumareel-volume-slider',
  );

  @override
  void dispose() {
    _volumeFocus.dispose();
    super.dispose();
  }

  PlaybackControlSpec _controlSpec(BuildContext context, LumareelController c) {
    return PlaybackControlSpec.forState(
      subtitlesEnabled: c.subtitlesEnabled,
      hasSubtitles: c.hasSubtitles,
      loopMode: c.loopMode,
      accent: LColors.accent,
      normal: const Color(0xCCFFFFFF),
      muted: const Color(0x99FFFFFF),
      disabled: LColors.muted2,
    );
  }

  Future<void> _showLoopMenu(
    BuildContext anchorContext,
    LumareelController controller,
  ) async {
    final result = await showMenu<PlaybackLoopMode>(
      context: anchorContext,
      position: _menuPositionFor(anchorContext),
      color: LColors.panel,
      items: [
        for (final mode in PlaybackLoopMode.values)
          PopupMenuItem<PlaybackLoopMode>(
            value: mode,
            height: 38,
            child: Row(
              children: [
                Icon(
                  mode == PlaybackLoopMode.single
                      ? Icons.repeat_one_rounded
                      : mode == PlaybackLoopMode.list
                      ? Icons.loop_rounded
                      : Icons.repeat_rounded,
                  size: 17,
                  color: mode == controller.loopMode
                      ? LColors.accent
                      : LColors.muted,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    mode.label,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: mode == controller.loopMode
                          ? LColors.accent
                          : LColors.text,
                      fontWeight: mode == controller.loopMode
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                  ),
                ),
                if (mode == controller.loopMode)
                  const Icon(
                    Icons.check_rounded,
                    size: 15,
                    color: LColors.accent,
                  ),
              ],
            ),
          ),
      ],
    );
    if (result == null || !mounted) return;
    await controller.setLoopMode(result);
  }

  Future<void> _showSubtitleMenu(
    BuildContext anchorContext,
    LumareelController controller,
  ) async {
    final selected = await showMenu<_SubtitleControlAction>(
      context: anchorContext,
      position: _menuPositionFor(anchorContext),
      color: LColors.panel,
      items: const [
        PopupMenuItem<_SubtitleControlAction>(
          value: _SubtitleControlAction.toggle,
          height: 38,
          child: Text('显示 / 隐藏字幕', style: TextStyle(fontSize: 12.5)),
        ),
        PopupMenuItem<_SubtitleControlAction>(
          value: _SubtitleControlAction.dialog,
          height: 38,
          child: Text('字幕轨道、导入与样式…', style: TextStyle(fontSize: 12.5)),
        ),
      ],
    );
    if (selected == null || !anchorContext.mounted) return;
    if (selected == _SubtitleControlAction.toggle) {
      if (controller.hasSubtitles) {
        controller.toggleSubtitles();
      } else {
        await showSubtitleDialog(anchorContext, controller);
      }
    } else {
      await showSubtitleDialog(anchorContext, controller);
    }
  }

  RelativeRect _menuPositionFor(BuildContext anchorContext) {
    final anchor = anchorContext.findRenderObject() as RenderBox?;
    final origin = anchor != null
        ? anchor.localToGlobal(
            Offset(anchor.size.width / 2, anchor.size.height),
          )
        : Offset(
            MediaQuery.sizeOf(anchorContext).width - 220,
            MediaQuery.sizeOf(anchorContext).height - 190,
          );
    return RelativeRect.fromLTRB(
      origin.dx,
      origin.dy,
      MediaQuery.sizeOf(anchorContext).width - origin.dx,
      MediaQuery.sizeOf(anchorContext).height - origin.dy,
    );
  }

  Future<void> _toggleSubtitleVisibility(
    LumareelController controller,
    BuildContext context,
  ) async {
    if (controller.hasSubtitles) {
      controller.toggleSubtitles();
      return;
    }
    // Without a loaded subtitle there is nothing to hide. Give the viewer a
    // non-destructive path to import / generate instead of a dead CC click.
    await showSubtitleDialog(context, controller);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final totalMs = c.duration.inMilliseconds;
    final remoteTask = c.current?.isRemote == true
        ? c.downloadTaskForUrl(c.currentRemoteSourceUrl ?? c.current!.path)
        : null;
    final previous = c.queuedPreviousItem;
    final next = c.queuedNextItem;
    final navNoun = c.currentSeries != null ? '集' : '项';
    final queueEmptyTip = '当前没有可切换的列表';
    final previousTip = !c.hasPlaybackQueue
        ? queueEmptyTip
        : previous == null
        ? '已经是第一$navNoun'
        : '上一$navNoun · PageUp';
    final nextTip = !c.hasPlaybackQueue
        ? queueEmptyTip
        : next == null
        ? '已经是最后一$navNoun'
        : '下一$navNoun · PageDown';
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
          if (c.segmentEditing) ...[
            _SegmentInlineEditorBar(controller: c),
            const SizedBox(height: 2),
          ] else if (c.loopEditing) ...[
            _LoopInlineEditorBar(controller: c),
            const SizedBox(height: 2),
          ] else if (c.loopAms != null) ...[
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
                child: c.segmentEditing
                    ? _SegmentInlineTimeline(controller: c)
                    : _TimelineScrubber(
                        controller: c,
                        dragValue: _dragValue,
                        onChanged: (value) =>
                            setState(() => _dragValue = value),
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
                icon: Icons.skip_previous_rounded,
                tooltip: previousTip,
                onTap: previous == null ? null : c.playPreviousInQueue,
              ),
              const SizedBox(width: 2),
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
              const SizedBox(width: 2),
              _TransportButton(
                icon: Icons.skip_next_rounded,
                tooltip: nextTip,
                onTap: next == null ? null : c.playNextInQueue,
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
                    focusNode: _volumeFocus,
                    value: c.volume.clamp(0.0, 1.0),
                    min: 0,
                    max: 1,
                    onChanged: c.setVolume,
                  ),
                ),
              ),
              const Spacer(),
              MiniIconButton(
                icon: Icons.tune_rounded,
                tooltip: '播放工具（画面优化 / 录制 / 字幕 / 音轨 / 章节 / 诊断）',
                color: const Color(0xCCFFFFFF),
                onTap: () => showPlayerToolsDialog(context, c),
              ),
              const SizedBox(width: 2),
              MiniIconButton(
                key: const ValueKey('subtitle-visibility-toggle'),
                icon: _controlSpec(context, c).subtitleIcon,
                tooltip: _controlSpec(context, c).subtitleTooltip,
                color: _controlSpec(context, c).subtitleColor,
                onTap: () => _toggleSubtitleVisibility(c, context),
                menu: (anchorContext, child) => GestureDetector(
                  onLongPress: () => _showSubtitleMenu(anchorContext, c),
                  onSecondaryTap: () => _showSubtitleMenu(anchorContext, c),
                  child: child,
                ),
              ),
              const SizedBox(width: 2),
              if (c.current?.isRemote == true)
                MiniIconButton(
                  icon: _remoteDownloadIcon(remoteTask),
                  tooltip: _remoteDownloadTooltip(remoteTask),
                  color: remoteTask == null
                      ? const Color(0xCCFFFFFF)
                      : (remoteTask.status == DownloadStatus.completed
                            ? LColors.mint
                            : LColors.accent),
                  onTap: () => unawaited(_handleRemoteDownload(context, c)),
                ),
              if (c.current?.isRemote == true) const SizedBox(width: 2),
              MiniIconButton(
                key: const ValueKey('playlist-loop-toggle'),
                icon: _controlSpec(context, c).loopIcon,
                tooltip: _controlSpec(context, c).loopTooltip,
                color: _controlSpec(context, c).loopColor,
                onTap: () => unawaited(c.cycleLoopMode()),
                menu: (anchorContext, child) => GestureDetector(
                  onLongPress: () => _showLoopMenu(anchorContext, c),
                  onSecondaryTap: () => _showLoopMenu(anchorContext, c),
                  child: child,
                ),
              ),
              const SizedBox(width: 2),
              if (widget.onToggleSidePanel != null) ...[
                _TextControl(
                  icon: Icons.playlist_play_rounded,
                  label: '选集',
                  active: widget.sidePanelOpen,
                  tooltip: widget.sidePanelOpen ? '收起选集侧栏' : '打开选集侧栏',
                  onTap: widget.onToggleSidePanel!,
                ),
                const SizedBox(width: 2),
              ],
              _TextControl(
                label: formatPlaybackSpeed(c.speed),
                tooltip: '播放速度（点击循环；右键或长按展开倍速面板）',
                onTap: c.cycleSpeed,
                onLongPress: () => showSpeedDialog(context, c),
                onSecondaryTap: () => showSpeedDialog(context, c),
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
                key: const ValueKey('fullscreen-toggle'),
                icon: c.minimalMode
                    ? Icons.close_fullscreen_rounded
                    : Icons.open_in_full_rounded,
                tooltip: c.minimalMode ? '退出极简全屏 · Esc / B' : '进入极简全屏模式 · B',
                color: const Color(0xCCFFFFFF),
                onTap: () => widget.onToggleMinimalMode?.call(),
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
  final VoidCallback? onTap;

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
    this.onLongPress,
    this.onSecondaryTap,
  });

  final String label;
  final IconData? icon;
  final bool active;
  final String? tooltip;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onSecondaryTap;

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
        onLongPress: onLongPress,
        onSecondaryTap: onSecondaryTap,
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

class _FileCard extends StatelessWidget {
  const _FileCard({
    required this.controller,
    this.dialogMode = false,
    this.onClose,
  });

  final LumareelController controller;
  final bool dialogMode;
  final VoidCallback? onClose;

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
    var sourceLabel = '来源地址';
    var sourceAddress = '';
    if (media != null) {
      if (media.isRemote) {
        sourceLabel = '远程地址';
        sourceAddress = (c.currentRemoteSourceUrl ?? media.path).trim();
      } else {
        sourceAddress = (media.sourceUrl ?? '').trim();
      }
    }
    return LPanel(
      padding: const EdgeInsets.fromLTRB(16, 13, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.info_outline_rounded,
                size: 16,
                color: LColors.muted,
              ),
              const SizedBox(width: 7),
              Text(
                dialogMode ? '视频信息' : '当前文件',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              if (media != null)
                MiniIconButton(
                  icon: Icons.tune_rounded,
                  tooltip: media.isRemote
                      ? '视频设置（远程视频 / 下载 / 列表）'
                      : '视频设置（片头片尾 / 字幕 / 封面 / 书签 / 列表 / 剧集）',
                  onTap: () => showMediaSettingsDialog(context, c, media),
                ),
              if (media != null && media.isRemote)
                Builder(
                  builder: (context) {
                    final task = c.downloadTaskForUrl(
                      c.currentRemoteSourceUrl ?? media.path,
                    );
                    return MiniIconButton(
                      icon: _remoteDownloadIcon(task),
                      tooltip: _remoteDownloadTooltip(task),
                      color: task?.status == DownloadStatus.completed
                          ? LColors.mint
                          : const Color(0xCCFFFFFF),
                      onTap: () => unawaited(_handleRemoteDownload(context, c)),
                    );
                  },
                ),
              if (!dialogMode)
                LButton(
                  label: media == null ? '打开' : '换一个',
                  icon: Icons.folder_open_rounded,
                  kind: LButtonKind.quiet,
                  height: 28,
                  onTap: c.openFilePicker,
                ),
              if (onClose != null)
                MiniIconButton(
                  icon: Icons.close_rounded,
                  tooltip: '关闭',
                  onTap: onClose,
                  size: 28,
                  iconSize: 16,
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
                  if (dialogMode && !media.isRemote)
                    _MetaRow(label: '路径', value: media.path),
                ],
              ),
            ),
            if (dialogMode && sourceAddress.isNotEmpty) ...[
              const SizedBox(height: 9),
              _SourceAddressPanel(
                label: sourceLabel,
                url: sourceAddress,
                onCopied: () => c.showNotice('已复制$sourceLabel'),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _SourceAddressPanel extends StatelessWidget {
  const _SourceAddressPanel({
    required this.label,
    required this.url,
    required this.onCopied,
  });

  final String label;
  final String url;
  final VoidCallback onCopied;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(10, 6, 6, 8),
      decoration: BoxDecoration(
        color: LColors.panelSoft,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: LColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.link_rounded, size: 14, color: LColors.accent),
              const SizedBox(width: 5),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: LColors.muted,
                ),
              ),
              const Spacer(),
              MiniIconButton(
                icon: Icons.copy_rounded,
                tooltip: '复制$label',
                size: 24,
                iconSize: 14,
                onTap: () async {
                  try {
                    await Clipboard.setData(ClipboardData(text: url));
                    onCopied();
                  } catch (_) {}
                },
              ),
            ],
          ),
          const SizedBox(height: 3),
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: SelectableText(
              url,
              maxLines: 3,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 11,
                height: 1.45,
                color: LColors.muted,
              ),
            ),
          ),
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
    bool enabled = true,
  }) {
    return PopupMenuItem<String>(
      value: value,
      enabled: enabled,
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Icon(
            icon,
            size: 16,
            color: enabled ? (color ?? LColors.muted) : LColors.muted2,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                color: enabled ? (color ?? LColors.text) : LColors.muted2,
              ),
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
  final remoteTask = c.current?.isRemote == true
      ? c.downloadTaskForUrl(c.currentRemoteSourceUrl ?? c.current!.path)
      : null;
  final previous = c.queuedPreviousItem;
  final next = c.queuedNextItem;
  final navNoun = c.currentSeries != null ? '集' : '项';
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
      item(
        'previous',
        Icons.skip_previous_rounded,
        previous == null ? '已经是第一$navNoun' : '上一$navNoun',
        hint: previous == null ? null : 'PageUp',
        enabled: previous != null,
      ),
      item(
        'next',
        Icons.skip_next_rounded,
        next == null ? '已经是最后一$navNoun' : '下一$navNoun',
        hint: next == null ? null : 'PageDown',
        enabled: next != null,
      ),
      item(
        'playlist_loop',
        c.loopMode == PlaybackLoopMode.single
            ? Icons.repeat_one_rounded
            : Icons.repeat_rounded,
        '${c.loopMode.label}：${c.loopMode.description}（点击切换）',
        color: c.loopMode == PlaybackLoopMode.off ? null : LColors.accent,
      ),
      item('reload', Icons.refresh_rounded, '重新加载当前视频', hint: 'F5'),
      item('screenshot', Icons.photo_camera_outlined, '截图当前帧', hint: 'S'),
      item('tone', Icons.gradient_rounded, '画面优化（影调 / LUT）…'),
      item(
        'chapters',
        Icons.list_alt_rounded,
        '章节…',
        hint: c.chapters.isEmpty ? null : '${c.chapters.length} 章',
      ),
      item('speed', Icons.speed_rounded, '播放速度…'),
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
        c.current?.isRemote == true
            ? '添加书签（需下载到本地）'
            : '在 ${formatClock(c.position)} 添加书签',
        hint: 'M',
        color: c.current?.isRemote == true ? LColors.muted2 : null,
      ),
      item('bookmarks', Icons.bookmarks_outlined, '书签面板', hint: 'K'),
      item('subtitle', Icons.closed_caption_rounded, '字幕轨道与样式'),
      if (c.current != null)
        item(
          'segments',
          Icons.content_cut_rounded,
          c.current!.isRemote ? '片头片尾（需下载到本地）' : '片头片尾…',
          color: c.current!.isRemote ? LColors.muted2 : null,
        ),
      if (c.current != null)
        item(
          'media_settings',
          Icons.tune_rounded,
          c.current!.isRemote
              ? '视频设置（远程视频 / 下载 / 列表）'
              : '视频设置（片头片尾 / 字幕 / 封面 / 书签 / 列表 / 剧集）',
        ),
      if (c.current != null) ...[
        item('playlist_add', Icons.playlist_add_rounded, '加入视频列表…'),
        if (!c.current!.isRemote)
          item('series_group', Icons.video_library_outlined, '加入剧集 / 剧集分组…')
        else
          item(
            'series_group',
            Icons.video_library_outlined,
            '加入剧集（需下载到本地）',
            color: LColors.muted2,
          ),
      ],
      if (c.loopEditing)
        item('loop_done', Icons.check_rounded, '完成 A-B 调整')
      else
        item(
          'loop_set',
          Icons.repeat_rounded,
          c.loopAms != null ? '调整 A-B 点…' : '设置 A-B 点…',
        ),
      if (c.loopAms != null && !c.loopEditing)
        item('loop_clear', Icons.loop_rounded, '清除 A-B 循环'),
      item('tools', Icons.tune_rounded, '播放工具（画面优化 / 字幕 / 音轨 / 章节）', hint: 'T'),
      item('diagnostics', Icons.monitor_heart_outlined, '播放与性能诊断…'),
      item('info', Icons.info_outline_rounded, '视频信息'),
      if (c.current?.isRemote == true)
        item(
          'download_remote',
          _remoteDownloadIcon(remoteTask),
          remoteTask == null
              ? '下载当前视频'
              : remoteTask.status == DownloadStatus.completed
              ? '已下载完成 · 查看下载页'
              : '已在下载队列 · 查看下载页',
        ),
      if (c.currentSeries != null)
        item('series', Icons.video_library_outlined, '当前剧集列表', hint: 'L'),
      item('series_directory', Icons.video_library_outlined, '剧集目录'),
      item('open_local', Icons.folder_open_rounded, '打开本地视频', hint: 'Ctrl+O'),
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
    case 'previous':
      await c.playPreviousInQueue();
    case 'next':
      await c.playNextInQueue();
    case 'playlist_loop':
      await c.cycleLoopMode();
    case 'reload':
      await c.reloadCurrentMedia();
    case 'screenshot':
      await c.takeScreenshot();
    case 'tone':
      if (context.mounted) await showVideoToneDialog(context, c);
    case 'chapters':
      if (context.mounted) await showChaptersDialog(context, c);
    case 'speed':
      if (context.mounted) await showSpeedDialog(context, c);
    case 'diagnostics':
      if (context.mounted) await showPlaybackDiagnosticsDialog(context, c);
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
    case 'loop_set':
      unawaited(c.beginLoopEditing());
    case 'loop_done':
      unawaited(c.commitLoopEditing());
    case 'loop_clear':
      c.clearLoop();
    case 'tools':
      if (context.mounted) await showPlayerToolsDialog(context, c);
    case 'series':
      if (context.mounted) await showSeriesDrawer(context, c);
    case 'series_directory':
      if (context.mounted) await showSeriesDirectory(context, c);
    case 'subtitle':
      if (context.mounted) await showSubtitleDialog(context, c);
    case 'segments':
      if (context.mounted && c.current != null) {
        unawaited(beginSegmentsInline(c, c.current!));
      }
    case 'media_settings':
      if (context.mounted && c.current != null) {
        await showMediaSettingsDialog(context, c, c.current!);
      }
    case 'playlist_add':
      if (context.mounted && c.current != null) {
        await showAddToListDialog(context, c, c.current!);
      }
    case 'series_group':
      if (context.mounted && c.current != null) {
        await showSeriesMembershipDialog(context, c, c.current!);
      }
    case 'info':
      if (context.mounted) await showVideoInfoDialog(context, c);
    case 'download_remote':
      if (context.mounted) await _handleRemoteDownload(context, c);
    case 'open_local':
      await c.openFilePicker();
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

/// Inline A-B editor strip shown above the player timeline. The actual A/B
/// points are dragged directly on the timeline; this bar exposes precise
/// timestamps, quick "use current position" actions, and cancel/confirm.
class _LoopInlineEditorBar extends StatelessWidget {
  const _LoopInlineEditorBar({required this.controller});

  final LumareelController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final total = c.duration.inMilliseconds;
    final a = (c.loopAms ?? 0).clamp(0, math.max(0, total)).toInt();
    final b = (c.loopBms ?? total).clamp(0, math.max(0, total)).toInt();
    final lengthMs = math.max(0, b - a);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
      decoration: BoxDecoration(
        color: const Color(0xE8161A1F),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: LColors.accent.withValues(alpha: 0.32)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(Icons.repeat_rounded, size: 15, color: LColors.accent),
              const SizedBox(width: 6),
              const Text(
                'A-B 调整',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: LColors.accent,
                ),
              ),
              const SizedBox(width: 10),
              _LoopChip(
                label: 'A ${formatClockTenths(a)}',
                tooltip: '跳到 A 点',
                onTap: () => unawaited(c.seekTo(Duration(milliseconds: a))),
                active: true,
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 5),
                child: Icon(
                  Icons.arrow_forward_rounded,
                  size: 12,
                  color: LColors.muted2,
                ),
              ),
              _LoopChip(
                label: 'B ${formatClockTenths(b)}',
                color: LColors.mint,
                tooltip: '跳到 B 点',
                onTap: () => unawaited(c.seekTo(Duration(milliseconds: b))),
                active: true,
              ),
              const SizedBox(width: 8),
              Text(
                '区间 ${(lengthMs / 1000).toStringAsFixed(1)} 秒',
                style: const TextStyle(
                  fontSize: 11,
                  color: LColors.muted,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const Spacer(),
              LButton(
                key: const ValueKey('loop-edit-cancel'),
                label: '取消',
                height: 28,
                kind: LButtonKind.quiet,
                tooltip: '恢复调整前的 A-B 点',
                onTap: c.cancelLoopEditing,
              ),
              const SizedBox(width: 5),
              LButton(
                key: const ValueKey('loop-edit-done'),
                label: '完成',
                icon: Icons.check_rounded,
                height: 28,
                kind: LButtonKind.primary,
                tooltip: '确认 A-B 范围并开启循环',
                onTap: () => unawaited(c.commitLoopEditing()),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              const Icon(
                Icons.touch_app_rounded,
                size: 12,
                color: LColors.muted2,
              ),
              const SizedBox(width: 5),
              const Expanded(
                child: Text(
                  '拖动时间轴上的 A / B 标记，视频画面与帧预览实时跟随；也可点时间轴定位后按「A / B = 当前」。',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: LColors.muted,
                    height: 1.35,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              LButton(
                key: const ValueKey('loop-edit-a-current'),
                label: 'A = 当前',
                height: 28,
                tooltip: '把 A 点设为当前播放位置',
                onTap: () => c.updateLoopDraft(aMs: c.position.inMilliseconds),
              ),
              const SizedBox(width: 5),
              LButton(
                key: const ValueKey('loop-edit-b-current'),
                label: 'B = 当前',
                height: 28,
                tooltip: '把 B 点设为当前播放位置',
                onTap: () => c.updateLoopDraft(bMs: c.position.inMilliseconds),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Inline intro/outro editor strip shown above the real player timeline. Two
/// handles are dragged directly on the timeline while the video stays visible;
/// this bar exposes the relative lengths, skip toggles and save/cancel actions.
class _SegmentInlineEditorBar extends StatelessWidget {
  const _SegmentInlineEditorBar({required this.controller});

  final LumareelController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final media = c.current;
    final total = c.duration.inMilliseconds > 0
        ? c.duration.inMilliseconds
        : (media?.durationMs ?? 0);
    final intro = c.segmentDraftIntroEndMs
        .clamp(0, total > 0 ? total : 0)
        .toInt();
    final outro = c.segmentDraftOutroDurationMs
        .clamp(0, total > 0 ? total : 0)
        .toInt();
    final outroStart = total > 0 ? math.max(intro, total - outro).toInt() : 0;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
      decoration: BoxDecoration(
        color: const Color(0xE8161A1F),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: LColors.accent.withValues(alpha: 0.32)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(
                Icons.content_cut_rounded,
                size: 15,
                color: LColors.accent,
              ),
              const SizedBox(width: 6),
              const Text(
                '片头片尾调整',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: LColors.accent,
                ),
              ),
              const SizedBox(width: 10),
              _LoopChip(
                label: '片头前 ${_clockLabel(intro)}',
                color: LColors.amber,
                tooltip: '跳到片头结束点',
                onTap: () => unawaited(c.seekTo(Duration(milliseconds: intro))),
                active: true,
              ),
              const SizedBox(width: 5),
              _LoopChip(
                label: '片尾最后 ${_clockLabel(outro)}',
                color: LColors.mint,
                tooltip: '跳到片尾开始点',
                onTap: () =>
                    unawaited(c.seekTo(Duration(milliseconds: outroStart))),
                active: true,
              ),
              const Spacer(),
              LButton(
                key: const ValueKey('segment-edit-more'),
                label: '精确时间…',
                height: 28,
                kind: LButtonKind.quiet,
                tooltip: '打开精确时间 / 高级四点设置',
                onTap: () {
                  final currentMedia = c.current;
                  if (currentMedia == null) return;
                  final totalNow = c.duration.inMilliseconds > 0
                      ? c.duration.inMilliseconds
                      : currentMedia.durationMs;
                  final draft = PlaybackSegments(
                    introStartMs: 0,
                    introEndMs: c.segmentDraftIntroEndMs,
                    outroStartMs:
                        totalNow > 0 && c.segmentDraftOutroDurationMs > 0
                        ? totalNow - c.segmentDraftOutroDurationMs
                        : 0,
                    outroEndMs: 0,
                    outroDurationMs: c.segmentDraftOutroDurationMs,
                    skipIntro: c.segmentDraftSkipIntro,
                    skipOutro: c.segmentDraftSkipOutro,
                  );
                  c.cancelSegmentEditing(silent: true);
                  unawaited(
                    showSegmentsDialog(
                      context,
                      c,
                      currentMedia,
                      initial: draft,
                    ),
                  );
                },
              ),
              const SizedBox(width: 5),
              LButton(
                key: const ValueKey('segment-edit-cancel'),
                label: '取消',
                height: 28,
                kind: LButtonKind.quiet,
                tooltip: '放弃本次片头片尾调整',
                onTap: () => c.cancelSegmentEditing(),
              ),
              const SizedBox(width: 5),
              LButton(
                key: const ValueKey('segment-edit-done'),
                label: '保存',
                icon: Icons.check_rounded,
                height: 28,
                kind: LButtonKind.primary,
                tooltip: '按片头前 N 秒 / 片尾最后 N 秒保存',
                onTap: () => unawaited(c.commitSegmentEditing()),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Row(
            children: [
              _SegmentDraftToggle(
                label: '跳过片头',
                value: c.segmentDraftSkipIntro,
                onChanged: (value) => c.updateSegmentDraft(skipIntro: value),
              ),
              const SizedBox(width: 5),
              _SegmentDraftToggle(
                label: '跳过片尾',
                value: c.segmentDraftSkipOutro,
                onChanged: (value) => c.updateSegmentDraft(skipOutro: value),
              ),
              const SizedBox(width: 8),
              const Icon(
                Icons.touch_app_rounded,
                size: 12,
                color: LColors.muted2,
              ),
              const SizedBox(width: 5),
              const Expanded(
                child: Text(
                  '拖动时间轴上的「头 / 尾」，画面悬停与拖动时显示对应帧预览；片头从 00:00 起、片尾到视频结尾。',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: LColors.muted,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SegmentDraftToggle extends StatelessWidget {
  const _SegmentDraftToggle({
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
      color: value ? LColors.accentSoft : const Color(0x0DFFFFFF),
      borderRadius: BorderRadius.circular(7),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        onTap: () => onChanged(!value),
        child: Container(
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: value
                  ? LColors.accent.withValues(alpha: 0.25)
                  : LColors.line,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                value ? Icons.check_circle_rounded : Icons.circle_outlined,
                size: 13,
                color: value ? LColors.accent : LColors.muted2,
              ),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: value ? FontWeight.w600 : FontWeight.w500,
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
          key: const ValueKey('loop-step-adjust'),
          label: '拖动调整',
          icon: Icons.tune_rounded,
          height: 26,
          kind: LButtonKind.quiet,
          tooltip: '在播放时间轴上拖动 A / B 点',
          onTap: () => unawaited(c.beginLoopEditing()),
        ),
        const SizedBox(width: 2),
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
    this.color = LColors.accent,
    this.tooltip,
  });

  final String label;
  final VoidCallback onTap;
  final bool active;
  final Color color;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final chip = Material(
      color: active ? color.withValues(alpha: 0.14) : const Color(0x14FFFFFF),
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
              color: active ? color.withValues(alpha: 0.32) : LColors.line,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: active ? FontWeight.w600 : FontWeight.w500,
              color: active ? color : LColors.muted,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
    if (tooltip == null) return chip;
    return Tooltip(message: tooltip!, child: chip);
  }
}

/// Tencent-style right side panel for the player: title + info button on top,
/// then the episode list (for series) or current playlist / library list.
class _PlayerSidePanel extends StatelessWidget {
  const _PlayerSidePanel({required this.controller, required this.onClose});

  final LumareelController controller;
  final VoidCallback onClose;

  Future<void> _openBatchDownload(
    BuildContext context,
    LumareelController c,
    List<WebPlaybackEpisode> episodes,
    WebPlaybackEpisode? currentEpisode,
  ) async {
    final remoteTitle = (c.remoteSeriesTitle ?? '').trim();
    final title = remoteTitle.isNotEmpty
        ? remoteTitle
        : ((c.current?.title ?? '').trim().isNotEmpty
              ? c.current!.title.trim()
              : '网页剧集');
    final selected = await showBatchDownloadDialog(
      context,
      episodes: episodes,
      seriesTitle: title,
      currentEpisode: currentEpisode,
      concurrency: c.downloadConcurrency,
    );
    if (selected == null || selected.isEmpty || !context.mounted) return;
    await c.enqueueRemoteEpisodes(selected, seriesTitle: title);
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final media = c.current;
    if (media == null) return const SizedBox.shrink();
    final remoteTask = media.isRemote
        ? c.downloadTaskForUrl(c.currentRemoteSourceUrl ?? media.path)
        : null;
    final series = c.currentSeries;
    final remoteEpisodes = media.isRemote && c.remoteEpisodes.isNotEmpty
        ? c.remoteEpisodes
        : const <WebPlaybackEpisode>[];
    final showingRemoteEpisodes = series == null && remoteEpisodes.isNotEmpty;
    WebPlaybackEpisode? currentRemoteEpisode;
    if (showingRemoteEpisodes) {
      final currentKey = normalizeDownloadUrl(
        c.currentRemoteSourceUrl ?? media.path,
      );
      for (final episode in remoteEpisodes) {
        if (normalizeDownloadUrl(episode.url) == currentKey) {
          currentRemoteEpisode = episode;
          break;
        }
      }
    }
    var listTitle = '媒体库';
    var playlistItems = <MediaItem>[];
    if (series == null && !showingRemoteEpisodes) {
      final queued = c.queuedItems;
      if (queued.any((item) => item.path == media.path)) {
        // Show the active queue order so looping through a list or the media
        // library does not reshuffle the panel as each item starts.
        listTitle = c.activeQueueList?.title ?? '媒体库';
        playlistItems = queued;
      } else {
        for (final list in c.videoLists) {
          if (!list.paths.contains(media.path)) continue;
          listTitle = list.title;
          for (final path in list.paths) {
            final listItem = c.mediaAtPath(path);
            if (listItem != null) playlistItems.add(listItem);
          }
          break;
        }
        if (playlistItems.isEmpty) {
          playlistItems = List<MediaItem>.of(c.libraryItems);
        }
      }
    }
    final items = series?.episodes ?? playlistItems;
    return Container(
      decoration: BoxDecoration(
        color: LColors.panel,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: LColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 13, 8, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        series != null
                            ? '剧集 · 第 ${c.currentEpisodeIndex + 1}/${series.episodeCount} 集'
                            : '正在播放',
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.3,
                          color: LColors.accent,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        series?.title ??
                            (showingRemoteEpisodes &&
                                    (c.remoteSeriesTitle ?? '')
                                        .trim()
                                        .isNotEmpty
                                ? c.remoteSeriesTitle!.trim()
                                : media.title),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                          height: 1.25,
                        ),
                      ),
                    ],
                  ),
                ),
                MiniIconButton(
                  icon: Icons.info_outline_rounded,
                  tooltip: '视频信息',
                  size: 30,
                  iconSize: 17,
                  color: const Color(0xCCFFFFFF),
                  onTap: () => showVideoInfoDialog(context, c),
                ),
                MiniIconButton(
                  icon: Icons.tune_rounded,
                  tooltip: media.isRemote
                      ? '视频设置（远程视频可下载 / 加入列表）'
                      : '视频设置（片头片尾 / 字幕 / 封面 / 书签 / 列表 / 剧集）',
                  size: 30,
                  iconSize: 17,
                  color: const Color(0xCCFFFFFF),
                  onTap: () => showMediaSettingsDialog(context, c, media),
                ),
                if (media.isRemote)
                  MiniIconButton(
                    icon: Icons.refresh_rounded,
                    tooltip: c.refreshingRemote
                        ? '正在刷新在线播放地址…'
                        : '刷新在线播放地址（保持播放位置）',
                    size: 30,
                    iconSize: 17,
                    color: const Color(0xCCFFFFFF),
                    onTap: c.refreshingRemote
                        ? null
                        : () => unawaited(c.refreshCurrentRemote()),
                  ),
                if (media.isRemote)
                  MiniIconButton(
                    icon: _remoteDownloadIcon(remoteTask),
                    tooltip: _remoteDownloadTooltip(remoteTask),
                    size: 30,
                    iconSize: 17,
                    color: remoteTask == null
                        ? const Color(0xCCFFFFFF)
                        : (remoteTask.status == DownloadStatus.completed
                              ? LColors.mint
                              : LColors.accent),
                    onTap: () => unawaited(_handleRemoteDownload(context, c)),
                  ),
                MiniIconButton(
                  icon: Icons.close_rounded,
                  tooltip: '收起侧栏',
                  size: 30,
                  iconSize: 17,
                  color: const Color(0xCCFFFFFF),
                  onTap: onClose,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 10, 7),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    showingRemoteEpisodes
                        ? '选集 · 共 ${remoteEpisodes.length} 集${currentRemoteEpisode == null ? '' : ' · 第 ${currentRemoteEpisode.number} 集'}'
                        : series != null
                        ? '选集 · 共 ${series.episodeCount} 集'
                        : '播放列表 · $listTitle',
                    style: const TextStyle(fontSize: 12, color: LColors.muted),
                  ),
                ),
                if (showingRemoteEpisodes)
                  LButton(
                    label: '批量下载',
                    icon: Icons.download_for_offline_outlined,
                    height: 28,
                    kind: LButtonKind.quiet,
                    tooltip: '按集数范围批量加入下载队列',
                    onTap: () => unawaited(
                      _openBatchDownload(
                        context,
                        c,
                        remoteEpisodes,
                        currentRemoteEpisode,
                      ),
                    ),
                  )
                else
                  LButton(
                    label: series != null ? '全部剧集' : '剧集目录',
                    icon: Icons.video_library_outlined,
                    height: 28,
                    kind: LButtonKind.quiet,
                    onTap: () => showSeriesDirectory(context, c),
                  ),
              ],
            ),
          ),
          const Divider(height: 1, color: LColors.line),
          Expanded(
            child: showingRemoteEpisodes
                ? _RemoteEpisodeSelector(
                    controller: c,
                    episodes: remoteEpisodes,
                  )
                : items.isEmpty
                ? const Center(
                    child: Text(
                      '暂无视频',
                      style: TextStyle(fontSize: 12.5, color: LColors.muted),
                    ),
                  )
                : series != null
                ? ListView.builder(
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
                    itemCount: items.length,
                    itemBuilder: (context, index) {
                      final item = items[index];
                      final isCurrent = item.path == media.path;
                      final number = item.episodeNumber ?? index + 1;
                      return _SidePanelItem(
                        controller: c,
                        number: number,
                        item: item,
                        isCurrent: isCurrent,
                        onTap: () {
                          unawaited(c.playSeriesEpisode(item));
                        },
                      );
                    },
                  )
                : _SidePanelPlaylist(controller: c, items: items),
          ),
        ],
      ),
    );
  }
}

/// Right-side playlist used when the current item is not part of a single
/// local series (for example a standalone video played from the media library
/// or a mixed playlist). Items that belong to the same series, imported remote
/// list or `剧名 · 第N集` title group are merged into one expandable series row,
/// matching the grouping already used by the media library and downloads pages.
/// The group containing the current item starts expanded; other groups start
/// collapsed and can be toggled independently.
class _SidePanelPlaylist extends StatefulWidget {
  const _SidePanelPlaylist({required this.controller, required this.items});

  final LumareelController controller;
  final List<MediaItem> items;

  @override
  State<_SidePanelPlaylist> createState() => _SidePanelPlaylistState();
}

class _SidePanelPlaylistState extends State<_SidePanelPlaylist> {
  final Map<String, bool> _expanded = {};

  int _groupEpisodeNumber(MediaItem item, int fallback) {
    final parsed = parseEpisodeTitle(item.title)?.episodeNumber;
    return item.episodeNumber ?? parsed ?? fallback;
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final entries = buildGroupedMediaEntries(
      widget.items,
      seriesList: c.allSeries,
      videoLists: c.videoLists,
      sortEpisodes: false,
    );
    if (entries.isEmpty) return const SizedBox.shrink();
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final entry = entries[index];
        final item = entry.item;
        if (item != null) {
          final originalIndex = widget.items.indexWhere(
            (candidate) => candidate.path == item.path,
          );
          return _SidePanelItem(
            controller: c,
            number: originalIndex >= 0 ? originalIndex + 1 : index + 1,
            item: item,
            isCurrent: item.path == c.current?.path,
            onTap: () => unawaited(c.playPlaylistItem(item)),
          );
        }
        final key = entry.key!;
        final hasCurrent = entry.items.any(
          (candidate) => candidate.path == c.current?.path,
        );
        final expanded = _expanded[key] ?? hasCurrent;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SidePanelSeriesHeader(
              title: entry.title ?? '剧集',
              count: entry.items.length,
              expanded: expanded,
              hasCurrent: hasCurrent,
              onTap: () => setState(() => _expanded[key] = !expanded),
            ),
            if (expanded)
              for (var i = 0; i < entry.items.length; i++)
                _SidePanelItem(
                  controller: c,
                  number: _groupEpisodeNumber(entry.items[i], i + 1),
                  item: entry.items[i],
                  isCurrent: entry.items[i].path == c.current?.path,
                  onTap: () => unawaited(c.playPlaylistItem(entry.items[i])),
                ),
          ],
        );
      },
    );
  }
}

class _SidePanelSeriesHeader extends StatelessWidget {
  const _SidePanelSeriesHeader({
    required this.title,
    required this.count,
    required this.expanded,
    required this.hasCurrent,
    required this.onTap,
  });

  final String title;
  final int count;
  final bool expanded;
  final bool hasCurrent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 4),
      child: Material(
        color: LColors.panelSoft,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: SystemMouseCursors.click,
          onTap: onTap,
          hoverColor: const Color(0x0FFFFFFF),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: hasCurrent
                    ? LColors.accent.withValues(alpha: 0.35)
                    : LColors.line,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  expanded
                      ? Icons.expand_more_rounded
                      : Icons.chevron_right_rounded,
                  size: 18,
                  color: hasCurrent ? LColors.accent : LColors.muted,
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.video_library_outlined,
                  size: 15,
                  color: hasCurrent ? LColors.accent : LColors.muted,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: LColors.text,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '剧集 · $count 个视频${hasCurrent ? ' · 正在播放' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: hasCurrent ? LColors.accent : LColors.muted2,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  expanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  size: 16,
                  color: LColors.muted2,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact, paged episode selector for remote webpages with long episode lists
/// (often hundreds of episodes). Shows only episode numbers in a 5-column grid;
/// lists longer than 100 are split into tabs such as `1-100`, `101-200`.
class _RemoteEpisodeSelector extends StatefulWidget {
  const _RemoteEpisodeSelector({
    required this.controller,
    required this.episodes,
  });

  final LumareelController controller;
  final List<WebPlaybackEpisode> episodes;

  @override
  State<_RemoteEpisodeSelector> createState() => _RemoteEpisodeSelectorState();
}

class _RemoteEpisodeSelectorState extends State<_RemoteEpisodeSelector> {
  static const int _pageSize = 100;
  int _groupIndex = 0;
  String _lastCurrentKey = '';

  int get _groupCount => (widget.episodes.length + _pageSize - 1) ~/ _pageSize;

  @override
  void initState() {
    super.initState();
    _syncToCurrent(force: true);
  }

  @override
  void didUpdateWidget(covariant _RemoteEpisodeSelector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.episodes.length != widget.episodes.length) {
      _lastCurrentKey = '';
    }
    _syncToCurrent();
  }

  String _currentKey() {
    final c = widget.controller;
    return normalizeDownloadUrl(
      c.currentRemoteSourceUrl ?? c.current?.path ?? '',
    );
  }

  void _syncToCurrent({bool force = false}) {
    final key = _currentKey();
    if (!force && key == _lastCurrentKey) return;
    _lastCurrentKey = key;
    final index = widget.episodes.indexWhere(
      (episode) => normalizeDownloadUrl(episode.url) == key,
    );
    if (index >= 0) {
      final group = index ~/ _pageSize;
      if (force || group != _groupIndex) _groupIndex = group;
    } else if (force) {
      _groupIndex = 0;
    }
    final groups = _groupCount;
    if (groups > 0 && _groupIndex >= groups) _groupIndex = groups - 1;
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final total = widget.episodes.length;
    final groups = _groupCount;
    final groupIndex = groups == 0
        ? 0
        : _groupIndex.clamp(0, groups - 1).toInt();
    final start = groupIndex * _pageSize;
    final end = math.min(total, start + _pageSize);
    final groupEpisodes = widget.episodes.sublist(start, end);
    final currentKey = _currentKey();
    return Column(
      children: [
        if (groups > 1)
          SizedBox(
            height: 40,
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(10, 7, 10, 3),
              scrollDirection: Axis.horizontal,
              itemCount: groups,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (context, index) {
                final active = index == groupIndex;
                final first = index * _pageSize + 1;
                final last = math.min(total, (index + 1) * _pageSize);
                return Material(
                  color: active
                      ? LColors.accent.withValues(alpha: 0.14)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(7),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    mouseCursor: SystemMouseCursors.click,
                    onTap: () => setState(() => _groupIndex = index),
                    child: Container(
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(
                          color: active
                              ? LColors.accent.withValues(alpha: 0.35)
                              : LColors.line,
                        ),
                      ),
                      child: Text(
                        '$first-$last',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: active
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: active ? LColors.accent : LColors.muted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 12),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 5,
              mainAxisSpacing: 6,
              crossAxisSpacing: 6,
              childAspectRatio: 1.65,
            ),
            itemCount: groupEpisodes.length,
            itemBuilder: (context, index) {
              final episode = groupEpisodes[index];
              final active = normalizeDownloadUrl(episode.url) == currentKey;
              return Tooltip(
                message: '第 ${episode.number} 集',
                child: Material(
                  color: active
                      ? LColors.accent.withValues(alpha: 0.16)
                      : LColors.panelSoft,
                  borderRadius: BorderRadius.circular(7),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    mouseCursor: SystemMouseCursors.click,
                    onTap: active
                        ? null
                        : () => unawaited(c.playRemoteEpisode(episode)),
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(
                          color: active
                              ? LColors.accent.withValues(alpha: 0.55)
                              : LColors.line,
                        ),
                      ),
                      child: Text(
                        '${episode.number}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: active
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: active
                              ? LColors.accent
                              : const Color(0xFFE3E5DE),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SidePanelItem extends StatelessWidget {
  const _SidePanelItem({
    required this.controller,
    required this.number,
    required this.item,
    required this.isCurrent,
    required this.onTap,
  });

  final LumareelController controller;
  final int number;
  final MediaItem item;
  final bool isCurrent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final watched = item.lastPositionMs > 1000 && !isCurrent;
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Material(
        color: isCurrent
            ? LColors.accent.withValues(alpha: 0.10)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: SystemMouseCursors.click,
          onTap: onTap,
          hoverColor: const Color(0x0FFFFFFF),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isCurrent
                    ? LColors.accent.withValues(alpha: 0.22)
                    : Colors.transparent,
              ),
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(7),
                  child: Container(
                    width: 70,
                    height: 40,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(
                        color: isCurrent
                            ? LColors.accent.withValues(alpha: 0.55)
                            : LColors.line,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        MediaCover(
                          controller: controller,
                          item: item,
                          fallbackVariant: number % 4,
                        ),
                        Positioned(
                          left: 4,
                          top: 4,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xB30A0C10),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              '$number'.padLeft(2, '0'),
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                                color: isCurrent
                                    ? LColors.accent
                                    : const Color(0xFFE8E2D0),
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: isCurrent
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: isCurrent
                              ? LColors.text
                              : const Color(0xFFE3E5DE),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.durationMs > 0
                            ? '${item.isRemote ? '远程 · ' : ''}${watched || item.lastPositionMs > 1000 ? '已看 ${(item.progress * 100).round()}% · ' : ''}${_clockLabel(item.durationMs)}'
                            : '${item.isRemote ? '远程 · ' : ''}时长读取中',
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: LColors.muted2,
                        ),
                      ),
                    ],
                  ),
                ),
                if (isCurrent)
                  const Padding(
                    padding: EdgeInsets.only(left: 5),
                    child: Icon(
                      Icons.graphic_eq_rounded,
                      size: 15,
                      color: LColors.accent,
                    ),
                  )
                else if (watched)
                  const Padding(
                    padding: EdgeInsets.only(left: 5),
                    child: Icon(
                      Icons.check_circle_outline_rounded,
                      size: 15,
                      color: LColors.mint,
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

/// Compact always-on-top window used by `LumareelController.miniMode`.
class MiniPlayerPage extends StatefulWidget {
  const MiniPlayerPage({super.key, required this.controller});

  final LumareelController controller;

  @override
  State<MiniPlayerPage> createState() => MiniPlayerPageState();
}

class MiniPlayerPageState extends State<MiniPlayerPage> {
  static MiniPlayerPageState? _mountedState;

  static void revealControls() {
    _mountedState?._showControls();
  }

  bool _controlsVisible = true;
  bool _pointerDown = false;
  Timer? _hideTimer;
  double? _dragValue;
  Offset? _miniPressStart;
  bool _miniDragging = false;
  DateTime? _lastMiniTapAt;
  Offset? _lastMiniTapPosition;
  Timer? _miniTapTimer;
  final FocusNode _progressFocus = FocusNode(
    canRequestFocus: false,
    skipTraversal: true,
    debugLabel: 'lumareel-mini-progress',
  );
  final FocusNode _volumeFocus = FocusNode(
    canRequestFocus: false,
    skipTraversal: true,
    debugLabel: 'lumareel-mini-volume',
  );

  @override
  void initState() {
    super.initState();
    _mountedState = this;
    _scheduleHide(const Duration(seconds: 3));
  }

  @override
  void dispose() {
    if (identical(_mountedState, this)) _mountedState = null;
    _hideTimer?.cancel();
    _miniTapTimer?.cancel();
    _progressFocus.dispose();
    _volumeFocus.dispose();
    super.dispose();
  }

  void _scheduleHide([Duration delay = const Duration(seconds: 2)]) {
    _hideTimer?.cancel();
    if (_pointerDown || _dragValue != null) return;
    _hideTimer = Timer(delay, () {
      if (!mounted || _pointerDown || _dragValue != null) return;
      setState(() => _controlsVisible = false);
    });
  }

  void _showControls() {
    _hideTimer?.cancel();
    if (!_controlsVisible) setState(() => _controlsVisible = true);
    _scheduleHide();
  }

  void _onEnter(PointerEnterEvent event) {
    _showControls();
  }

  void _onExit(PointerExitEvent event) {
    _pointerDown = false;
    _miniPressStart = null;
    _miniDragging = false;
    widget.controller.endWindowDrag();
    _scheduleHide();
  }

  void _beginMiniPress(PointerDownEvent event) {
    _pointerDown = true;
    _showControls();
  }

  void _beginVideoPress(PointerDownEvent event) {
    if (event.buttons != 1) return;
    _miniPressStart = event.position;
    _miniDragging = false;
  }

  void _moveVideoPress(PointerMoveEvent event) {
    if (_miniPressStart == null || event.buttons != 1) return;
    if (!_miniDragging && (event.position - _miniPressStart!).distance >= 6) {
      _miniDragging = true;
      widget.controller.beginWindowDrag();
      unawaited(wm.windowManager.startDragging());
    }
  }

  void _endMiniPress() {
    _pointerDown = false;
    _scheduleHide();
  }

  void _endVideoPress(PointerEvent event) {
    final wasDragging = _miniDragging;
    final start = _miniPressStart;
    _miniPressStart = null;
    _miniDragging = false;
    if (wasDragging) {
      _lastMiniTapAt = null;
      widget.controller.endWindowDrag();
    } else if (event is PointerUpEvent && start != null) {
      _handleMiniVideoTap(event.position);
    }
  }

  void _handleMiniVideoTap(Offset position) {
    final now = DateTime.now();
    final lastAt = _lastMiniTapAt;
    final lastPosition = _lastMiniTapPosition;
    if (lastAt != null &&
        lastPosition != null &&
        now.difference(lastAt) <= const Duration(milliseconds: 380) &&
        (position - lastPosition).distance <= 14) {
      _miniTapTimer?.cancel();
      _lastMiniTapAt = null;
      _lastMiniTapPosition = null;
      unawaited(widget.controller.setMiniMode(false));
      return;
    }
    _lastMiniTapAt = now;
    _lastMiniTapPosition = position;
    _miniTapTimer?.cancel();
    _miniTapTimer = Timer(const Duration(milliseconds: 380), () {
      if (!mounted) return;
      _lastMiniTapAt = null;
      _lastMiniTapPosition = null;
      final c = widget.controller;
      unawaited(c.current == null ? c.openFilePicker() : c.togglePlay());
    });
  }

  SliderThemeData _progressTheme(BuildContext context) {
    return SliderTheme.of(context).copyWith(
      trackHeight: 2.5,
      activeTrackColor: LColors.accent,
      inactiveTrackColor: const Color(0x33FFFFFF),
      thumbColor: LColors.accent,
      overlayColor: LColors.accent.withValues(alpha: 0.16),
      thumbShape: const RoundSliderThumbShape(
        enabledThumbRadius: 4.5,
        elevation: 0,
        pressedElevation: 0,
      ),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 11),
      trackShape: const RoundedRectSliderTrackShape(),
      showValueIndicator: ShowValueIndicator.never,
    );
  }

  SliderThemeData _volumeTheme(BuildContext context) {
    return SliderTheme.of(context).copyWith(
      trackHeight: 2.5,
      activeTrackColor: const Color(0xBFFFFFFF),
      inactiveTrackColor: const Color(0x33FFFFFF),
      thumbColor: const Color(0xE6FFFFFF),
      overlayColor: Colors.white24,
      thumbShape: const RoundSliderThumbShape(
        enabledThumbRadius: 3.5,
        elevation: 0,
        pressedElevation: 0,
      ),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 8),
      trackShape: const RoundedRectSliderTrackShape(),
      showValueIndicator: ShowValueIndicator.never,
    );
  }

  PlaybackControlSpec _miniControlSpec(LumareelController c) {
    return PlaybackControlSpec.forState(
      subtitlesEnabled: c.subtitlesEnabled,
      hasSubtitles: c.hasSubtitles,
      loopMode: c.loopMode,
      accent: LColors.accent,
      normal: const Color(0xE6FFFFFF),
      muted: const Color(0x99FFFFFF),
      disabled: LColors.muted2,
    );
  }

  Future<void> _showMiniMoreMenu(BuildContext anchorContext) async {
    final c = widget.controller;
    final spec = _miniControlSpec(c);
    final anchor = anchorContext.findRenderObject() as RenderBox?;
    final origin = anchor != null
        ? anchor.localToGlobal(
            Offset(anchor.size.width / 2, anchor.size.height),
          )
        : Offset(
            MediaQuery.sizeOf(anchorContext).width - 160,
            MediaQuery.sizeOf(anchorContext).height - 150,
          );
    final selected = await showMenu<String>(
      context: anchorContext,
      position: RelativeRect.fromLTRB(
        origin.dx,
        origin.dy,
        MediaQuery.sizeOf(anchorContext).width - origin.dx,
        MediaQuery.sizeOf(anchorContext).height - origin.dy,
      ),
      color: LColors.panel,
      items: [
        PopupMenuItem<String>(
          value: 'subtitles',
          height: 38,
          child: Text(
            c.hasSubtitles
                ? (c.subtitlesEnabled ? '隐藏字幕' : '显示字幕')
                : '字幕轨道与导入…',
            style: const TextStyle(fontSize: 12.5),
          ),
        ),
        PopupMenuItem<String>(
          value: 'subtitle_dialog',
          height: 38,
          child: const Text('字幕轨道与样式…', style: TextStyle(fontSize: 12.5)),
        ),
        PopupMenuItem<String>(
          value: 'loop',
          height: 38,
          child: Text(
            '${spec.loopShortLabel} · 点击切换',
            style: const TextStyle(fontSize: 12.5),
          ),
        ),
        PopupMenuItem<String>(
          value: 'speed',
          height: 38,
          child: Text(
            '播放速度 ${formatPlaybackSpeed(c.speed)}…',
            style: const TextStyle(fontSize: 12.5),
          ),
        ),
        const PopupMenuDivider(height: 8, color: LColors.line),
        const PopupMenuItem<String>(
          value: 'minimal',
          height: 38,
          child: Text('极简全屏 · B', style: TextStyle(fontSize: 12.5)),
        ),
        const PopupMenuItem<String>(
          value: 'main',
          height: 38,
          child: Text('恢复主窗口 · Esc', style: TextStyle(fontSize: 12.5)),
        ),
      ],
    );
    if (selected == null || !anchorContext.mounted) return;
    switch (selected) {
      case 'subtitles':
        if (c.hasSubtitles) {
          c.toggleSubtitles();
        } else {
          await showSubtitleDialog(anchorContext, c);
        }
      case 'subtitle_dialog':
        await showSubtitleDialog(anchorContext, c);
      case 'loop':
        await c.cycleLoopMode();
      case 'speed':
        await showSpeedDialog(anchorContext, c);
      case 'minimal':
        await c.setMinimalMode(true);
      case 'main':
        await c.setMiniMode(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final media = c.current;
    final cue = c.activeCue;
    final totalMs = c.duration.inMilliseconds;
    final shownPosition = _dragValue != null && totalMs > 0
        ? Duration(milliseconds: (totalMs * _dragValue!).round())
        : c.position;
    final progress = totalMs > 0
        ? (_dragValue ?? c.progress).clamp(0.0, 1.0).toDouble()
        : 0.0;

    final bottomBar = Container(
      padding: const EdgeInsets.fromLTRB(8, 26, 8, 8),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00000000), Color(0xD9090B0F)],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    media == null ? 'Lumareel · 迷你小窗' : media.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xD9FFFFFF),
                    ),
                  ),
                ),
                MiniIconButton(
                  icon: Icons.open_in_full_rounded,
                  tooltip: '恢复主窗口 · Esc',
                  onTap: () => c.setMiniMode(false),
                  size: 30,
                  iconSize: 14,
                  color: const Color(0xD9FFFFFF),
                ),
              ],
            ),
          ),
          const SizedBox(height: 3),
          Row(
            children: [
              SizedBox(
                width: 36,
                child: Text(
                  _clockLabel(shownPosition.inMilliseconds),
                  style: const TextStyle(
                    fontSize: 10,
                    color: Color(0xD9FFFFFF),
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Expanded(
                child: SliderTheme(
                  data: _progressTheme(context),
                  child: Slider(
                    focusNode: _progressFocus,
                    value: progress,
                    onChanged: totalMs > 0
                        ? (value) {
                            _hideTimer?.cancel();
                            setState(() => _dragValue = value);
                          }
                        : null,
                    onChangeStart: totalMs > 0
                        ? (_) => _hideTimer?.cancel()
                        : null,
                    onChangeEnd: totalMs > 0
                        ? (value) {
                            setState(() => _dragValue = null);
                            unawaited(c.seekToFraction(value));
                            _scheduleHide();
                          }
                        : null,
                  ),
                ),
              ),
              SizedBox(
                width: 36,
                child: Text(
                  _clockLabel(totalMs),
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 10,
                    color: Color(0x99FFFFFF),
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              MiniIconButton(
                icon: Icons.skip_previous_rounded,
                tooltip: '上一${c.currentSeries != null ? '集' : '项'} · PageUp',
                onTap: c.queuedPreviousItem == null
                    ? null
                    : c.playPreviousInQueue,
                size: 34,
                iconSize: 18,
                color: const Color(0xE6FFFFFF),
              ),
              MiniIconButton(
                icon: Icons.replay_10_rounded,
                tooltip: '后退 10 秒',
                onTap: () => c.seekBy(-10),
                size: 34,
                iconSize: 18,
                color: const Color(0xE6FFFFFF),
              ),
              Material(
                color: LColors.accent,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: Tooltip(
                  message: c.playing ? '暂停 · Space' : '播放 · Space',
                  child: InkWell(
                    mouseCursor: SystemMouseCursors.click,
                    onTap: c.togglePlay,
                    child: SizedBox(
                      width: 40,
                      height: 40,
                      child: Icon(
                        c.playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        size: 22,
                        color: LColors.onAccent,
                      ),
                    ),
                  ),
                ),
              ),
              MiniIconButton(
                icon: Icons.forward_10_rounded,
                tooltip: '前进 10 秒',
                onTap: () => c.seekBy(10),
                size: 34,
                iconSize: 18,
                color: const Color(0xE6FFFFFF),
              ),
              MiniIconButton(
                icon: Icons.skip_next_rounded,
                tooltip: '下一${c.currentSeries != null ? '集' : '项'} · PageDown',
                onTap: c.queuedNextItem == null ? null : c.playNextInQueue,
                size: 34,
                iconSize: 18,
                color: const Color(0xE6FFFFFF),
              ),
              const SizedBox(width: 4),
              MiniIconButton(
                icon: c.volumeMuted || c.volume <= 0.001
                    ? Icons.volume_off_rounded
                    : Icons.volume_up_rounded,
                tooltip: c.volumeMuted ? '恢复音量' : '静音',
                onTap: c.toggleMute,
                size: 34,
                iconSize: 17,
                color: c.volumeMuted ? LColors.accent : const Color(0xE6FFFFFF),
              ),
              SizedBox(
                width: 54,
                child: SliderTheme(
                  data: _volumeTheme(context),
                  child: Slider(
                    focusNode: _volumeFocus,
                    value: c.volume.clamp(0.0, 1.0),
                    onChanged: c.setVolume,
                  ),
                ),
              ),
              const Spacer(),
              MiniIconButton(
                key: const ValueKey('mini-subtitle-visibility-toggle'),
                icon: _miniControlSpec(c).subtitleIcon,
                tooltip: _miniControlSpec(c).subtitleTooltip,
                onTap: () {
                  if (c.hasSubtitles) {
                    c.toggleSubtitles();
                  } else {
                    unawaited(showSubtitleDialog(context, c));
                  }
                },
                menu: (anchorContext, child) => GestureDetector(
                  onLongPress: () =>
                      unawaited(showSubtitleDialog(anchorContext, c)),
                  onSecondaryTap: () =>
                      unawaited(showSubtitleDialog(anchorContext, c)),
                  child: child,
                ),
                size: 36,
                iconSize: 18,
                color: _miniControlSpec(c).subtitleColor,
              ),
              MiniIconButton(
                key: const ValueKey('mini-more-toggle'),
                icon: Icons.more_horiz_rounded,
                tooltip: '更多：字幕 / 循环（${c.loopMode.shortLabel}）/ 倍速 / 极简全屏',
                onTap: () => unawaited(_showMiniMoreMenu(context)),
                size: 36,
                iconSize: 20,
                color: c.loopMode == PlaybackLoopMode.off
                    ? const Color(0xCCFFFFFF)
                    : _miniControlSpec(c).loopColor,
              ),
            ],
          ),
        ],
      ),
    );

    return MouseRegion(
      // The mini window lives entirely inside chrome, so its pointer ignores
      // hover state. Casting or moving the mouse restarts the hide timer
      // without needing the pointer to leave the window.
      cursor: MouseCursor.defer,
      onEnter: _onEnter,
      onExit: _onExit,
      onHover: (_) => _showControls(),
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerSignal: (event) {
          if (event is PointerScrollEvent && event.scrollDelta.dy != 0) {
            _showControls();
            unawaited(c.adjustVolumeByScroll(event.scrollDelta.dy));
          }
        },
        onPointerDown: _beginMiniPress,
        onPointerUp: (_) => _endMiniPress(),
        onPointerCancel: (_) => _endMiniPress(),
        child: ColoredBox(
          color: Colors.black,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: _beginVideoPress,
                onPointerMove: _moveVideoPress,
                onPointerUp: _endVideoPress,
                onPointerCancel: _endVideoPress,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onLongPressStart: (_) => unawaited(c.startSpeedHold()),
                  onLongPressEnd: (_) => unawaited(c.endSpeedHold()),
                  onLongPressCancel: () => unawaited(c.endSpeedHold()),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.basic,
                    child: media != null
                        ? _VideoHost(
                            key: ValueKey(
                              '${c.current?.path}|${c.videoSurfaceRevision}',
                            ),
                            controller: c,
                          )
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
              ),
              if (media != null && (c.playbackEnded || c.sleepPaused))
                Positioned.fill(child: _MiniPlaybackNotice(controller: c)),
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
              if (media != null && c.hasError && !c.playbackEnded)
                Positioned(
                  left: 10,
                  right: 10,
                  top: 38,
                  child: _MiniMessage(
                    icon: Icons.error_outline_rounded,
                    color: LColors.danger,
                    message: c.error!,
                    onRestore: () => unawaited(c.setMiniMode(false)),
                  ),
                )
              else if (media != null && c.notice != null)
                Positioned(
                  left: 10,
                  right: 10,
                  top: 38,
                  child: _MiniMessage(
                    icon: Icons.info_outline_rounded,
                    color: LColors.accent,
                    message: c.notice!,
                    onAction: c.noticeFilePath == null
                        ? null
                        : () => unawaited(c.openNoticeFile()),
                    actionLabel: c.noticeFileActionLabel,
                    onReveal: c.noticeFilePath == null
                        ? null
                        : () => unawaited(c.revealNoticeFile()),
                  ),
                ),
              if (media != null && cue != null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final displayMetrics = subtitleDisplayMetrics(
                          baseFontSize: c.subtitleFontSize,
                          stageWidth: constraints.maxWidth,
                          stageHeight: constraints.maxHeight,
                          mode: SubtitleDisplayMode.mini,
                        );
                        final bottom = subtitleBottomOffset(
                          stageWidth: constraints.maxWidth,
                          stageHeight: constraints.maxHeight,
                          position: c.subtitlePosition,
                          controlsVisible: _controlsVisible,
                          videoAspectRatio: c.videoAspectRatio,
                          controlsClearance: 108,
                          topReserve: math.max(
                            40.0,
                            displayMetrics.fontSize * 2.5,
                          ),
                          bottomGapFraction: 0.03,
                          minBottomGap: 10,
                        );
                        return Align(
                          alignment: Alignment.bottomCenter,
                          child: AnimatedPadding(
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeOutCubic,
                            padding: EdgeInsets.fromLTRB(
                              displayMetrics.horizontalPadding,
                              0,
                              displayMetrics.horizontalPadding,
                              bottom,
                            ),
                            child: SubtitleOverlay(
                              key: const ValueKey('mini-subtitle-overlay'),
                              cue: cue,
                              fontSize: displayMetrics.fontSize,
                              outline: c.subtitleOutline,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  ignoring: !_controlsVisible,
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 180),
                    opacity: _controlsVisible ? 1 : 0,
                    child: bottomBar,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact in-window transient message for the mini player. Errors keep an
/// action to restore the main window for the full details; notices show the
/// same text as the main player and can open a saved file/screenshot inline.
class _MiniMessage extends StatelessWidget {
  const _MiniMessage({
    required this.icon,
    required this.color,
    required this.message,
    this.onRestore,
    this.onAction,
    this.actionLabel,
    this.onReveal,
  });

  final IconData icon;
  final Color color;
  final String message;
  final VoidCallback? onRestore;
  final VoidCallback? onAction;
  final String? actionLabel;
  final VoidCallback? onReveal;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.fromLTRB(9, 6, 5, 6),
        decoration: BoxDecoration(
          color: const Color(0xF016181B),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.35)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x88000000),
              blurRadius: 16,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                message,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11.5, color: LColors.text),
              ),
            ),
            if (onAction != null)
              MiniIconButton(
                icon: Icons.open_in_new_rounded,
                tooltip: actionLabel ?? '打开',
                onTap: onAction,
                size: 30,
                iconSize: 15,
                color: LColors.accent,
              ),
            if (onReveal != null)
              MiniIconButton(
                icon: Icons.folder_open_rounded,
                tooltip: '在文件夹中显示',
                onTap: onReveal,
                size: 30,
                iconSize: 15,
                color: LColors.muted,
              ),
            if (onRestore != null)
              TextButton(
                onPressed: onRestore,
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 30),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  foregroundColor: LColors.accent,
                  textStyle: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: const Text('主窗口'),
              ),
          ],
        ),
      ),
    );
  }
}

/// Small status chip for the main player when playback has naturally ended or
/// the sleep timer paused it. Keeps the reason visible without covering the
/// video with a large dialog.
class _PlaybackNoticeChip extends StatelessWidget {
  const _PlaybackNoticeChip({required this.controller});

  final LumareelController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final ended = c.playbackEnded;
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 6, 6, 6),
      decoration: BoxDecoration(
        color: const Color(0xE616181B),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: LColors.line),
        boxShadow: const [
          BoxShadow(
            color: Color(0x66000000),
            blurRadius: 16,
            offset: Offset(0, 5),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            ended ? Icons.check_circle_outline_rounded : Icons.bedtime_outlined,
            size: 16,
            color: ended ? LColors.mint : LColors.accent,
          ),
          const SizedBox(width: 6),
          Text(
            ended ? '已播放完毕' : '睡眠定时已到',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 8),
          LButton(
            label: ended ? '重播' : '继续播放',
            icon: Icons.play_arrow_rounded,
            height: 26,
            kind: LButtonKind.primary,
            onTap: () => unawaited(c.togglePlay()),
          ),
        ],
      ),
    );
  }
}

/// Mini-window end / sleep overlay. The last video frame can be a bright
/// credits or end card; showing a dark scrim with a clear reason and actions
/// prevents it from looking like the player is stuck on an advertisement.
class _MiniPlaybackNotice extends StatelessWidget {
  const _MiniPlaybackNotice({required this.controller});

  final LumareelController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final ended = c.playbackEnded;
    final title = ended ? '已播放完毕' : '睡眠定时已到';
    final detail = ended ? '当前视频已播放完毕，未自动播放下一集' : '已暂停播放，可继续观看';
    return ColoredBox(
      color: const Color(0xA6000000),
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 280),
          margin: const EdgeInsets.symmetric(horizontal: 16),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 11),
          decoration: BoxDecoration(
            color: const Color(0xF016181B),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: LColors.lineStrong),
            boxShadow: const [
              BoxShadow(
                color: Color(0x99000000),
                blurRadius: 18,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                ended
                    ? Icons.check_circle_outline_rounded
                    : Icons.bedtime_outlined,
                size: 22,
                color: ended ? LColors.mint : LColors.accent,
              ),
              const SizedBox(height: 5),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                detail,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 11,
                  color: LColors.muted,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 9),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LButton(
                    label: ended ? '重播本视频' : '继续播放',
                    icon: Icons.play_arrow_rounded,
                    height: 28,
                    kind: LButtonKind.primary,
                    onTap: () => unawaited(c.togglePlay()),
                  ),
                  const SizedBox(width: 6),
                  LButton(
                    label: '恢复主窗口',
                    icon: Icons.open_in_full_rounded,
                    height: 28,
                    kind: LButtonKind.quiet,
                    onTap: () => c.setMiniMode(false),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Real player-timeline intro/outro editor: two draggable handles ("头" = intro
/// end, "尾" = outro start) on the actual progress bar while the video stays
/// visible. Hovering or dragging a handle shows the generated frame preview,
/// and dragging seeks the real player so the user is never picking times
/// blindly. Values are relative durations (intro from 00:00, outro from end).
enum _SegmentInlineHandle { intro, outro }

class _SegmentInlineTimeline extends StatefulWidget {
  const _SegmentInlineTimeline({required this.controller});

  final LumareelController controller;

  @override
  State<_SegmentInlineTimeline> createState() => _SegmentInlineTimelineState();
}

class _SegmentInlineTimelineState extends State<_SegmentInlineTimeline> {
  double? _hoverRatio;
  int? _hoverMs;
  String? _previewLabel;
  String? _previewPath;
  bool _loading = false;
  _SegmentInlineHandle? _dragging;
  _SegmentInlineHandle? _hoveringHandle;
  int _dragStartMs = 0;
  double _dragDx = 0;
  Timer? _debounce;
  Timer? _previewSeekTimer;
  int? _pendingPreviewSeekMs;
  int _token = 0;
  final Map<int, String> _cache = {};

  int get _totalMs {
    final c = widget.controller;
    return c.duration.inMilliseconds > 0
        ? c.duration.inMilliseconds
        : (c.current?.durationMs ?? 0);
  }

  int _introEnd() {
    final total = _totalMs;
    return widget.controller.segmentDraftIntroEndMs
        .clamp(0, total > 0 ? total : 0)
        .toInt();
  }

  int _outroStart() {
    final total = _totalMs;
    if (total <= 0) return 0;
    final outro = widget.controller.segmentDraftOutroDurationMs
        .clamp(0, total)
        .toInt();
    final start = total - outro;
    final intro = _introEnd();
    return start < intro ? intro : start;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _previewSeekTimer?.cancel();
    super.dispose();
  }

  void _showPreview({required int ms, required double ratio, String? label}) {
    final total = _totalMs;
    if (total <= 0) return;
    final seconds = (ms ~/ 1000).clamp(0, total ~/ 1000);
    final cached = _cache[seconds];
    _debounce?.cancel();
    final token = ++_token;
    setState(() {
      _hoverRatio = ratio.clamp(0.0, 1.0).toDouble();
      _hoverMs = ms;
      _previewLabel = label ?? _clockLabel(ms);
      _previewPath = cached;
      _loading = cached == null;
    });
    if (cached != null) return;
    _debounce = Timer(const Duration(milliseconds: 140), () async {
      final path = await widget.controller.previewFrameAt(seconds);
      if (!mounted || token != _token) return;
      if (path != null) _cache[seconds] = path;
      setState(() {
        _previewPath = path;
        _loading = false;
      });
    });
  }

  void _clearPreview() {
    _debounce?.cancel();
    _token++;
    if (_hoverRatio == null &&
        _hoverMs == null &&
        _previewLabel == null &&
        _previewPath == null) {
      return;
    }
    setState(() {
      _hoverRatio = null;
      _hoverMs = null;
      _previewLabel = null;
      _previewPath = null;
      _loading = false;
    });
  }

  void _onHover(double dx, double width) {
    if (_dragging != null || _hoveringHandle != null || width <= 0) return;
    final total = _totalMs;
    if (total <= 0) return;
    final ratio = (dx / width).clamp(0.0, 1.0).toDouble();
    _showPreview(ms: (ratio * total).round(), ratio: ratio);
  }

  void _onExit() {
    if (_dragging != null || _hoveringHandle != null) return;
    _clearPreview();
  }

  void _seekAt(double dx, double width) {
    final total = _totalMs;
    if (total <= 0 || width <= 0) return;
    final ratio = (dx / width).clamp(0.0, 1.0).toDouble();
    unawaited(
      widget.controller.seekTo(Duration(milliseconds: (ratio * total).round())),
    );
  }

  void _showHandlePreview(_SegmentInlineHandle handle) {
    final total = _totalMs;
    if (total <= 0) return;
    if (handle == _SegmentInlineHandle.intro) {
      final ms = _introEnd();
      _showPreview(ms: ms, ratio: ms / total, label: '片头前 ${_clockLabel(ms)}');
    } else {
      final ms = _outroStart();
      final outro = widget.controller.segmentDraftOutroDurationMs
          .clamp(0, total)
          .toInt();
      _showPreview(
        ms: ms,
        ratio: ms / total,
        label: '片尾最后 ${_clockLabel(outro)}',
      );
    }
  }

  void _handleHoverStart(_SegmentInlineHandle handle) {
    if (_dragging != null) return;
    _hoveringHandle = handle;
    _showHandlePreview(handle);
  }

  void _handleHoverEnd(_SegmentInlineHandle handle) {
    if (_hoveringHandle != handle) return;
    _hoveringHandle = null;
    if (_dragging == null) _clearPreview();
  }

  void _handleTap(_SegmentInlineHandle handle) {
    final ms = handle == _SegmentInlineHandle.intro
        ? _introEnd()
        : _outroStart();
    unawaited(widget.controller.seekTo(Duration(milliseconds: ms)));
  }

  void _schedulePreviewSeek(int ms) {
    _pendingPreviewSeekMs = ms;
    if (_previewSeekTimer != null) return;
    _previewSeekTimer = Timer(const Duration(milliseconds: 60), () {
      _previewSeekTimer = null;
      final target = _pendingPreviewSeekMs;
      _pendingPreviewSeekMs = null;
      if (target != null && mounted) {
        unawaited(widget.controller.seekTo(Duration(milliseconds: target)));
      }
    });
  }

  void _handleDragStart(_SegmentInlineHandle handle) {
    final c = widget.controller;
    if (_totalMs <= 0) return;
    _dragging = handle;
    _dragStartMs = handle == _SegmentInlineHandle.intro
        ? _introEnd()
        : _outroStart();
    _dragDx = 0;
    _hoveringHandle = null;
    if (c.playing) unawaited(c.pause());
    _showHandlePreview(handle);
  }

  void _handleDragUpdate(_SegmentInlineHandle handle, double dx, double width) {
    if (_dragging != handle) return;
    final c = widget.controller;
    final total = _totalMs;
    if (total <= 0 || width <= 0) return;
    _dragDx += dx;
    final deltaMs = (_dragDx / width * total).round();
    final target = (_dragStartMs + deltaMs).clamp(0, total).toInt();
    if (handle == _SegmentInlineHandle.intro) {
      c.updateSegmentDraft(introEndMs: target);
    } else {
      c.updateSegmentDraft(outroDurationMs: total - target);
    }
    _showHandlePreview(handle);
    final actual = handle == _SegmentInlineHandle.intro
        ? _introEnd()
        : _outroStart();
    _schedulePreviewSeek(actual);
  }

  void _handleDragEnd(_SegmentInlineHandle handle) {
    _previewSeekTimer?.cancel();
    _previewSeekTimer = null;
    _dragging = null;
    final actual = handle == _SegmentInlineHandle.intro
        ? _introEnd()
        : _outroStart();
    final target = _pendingPreviewSeekMs ?? actual;
    _pendingPreviewSeekMs = null;
    unawaited(widget.controller.seekTo(Duration(milliseconds: target)));
    if (mounted) {
      _hoveringHandle = null;
      _clearPreview();
    }
  }

  Widget _handle({
    required Key key,
    required _SegmentInlineHandle handle,
    required double centerX,
    required double width,
    required Color color,
    required String label,
    required String semantics,
    required int ms,
  }) {
    const boxWidth = 30.0;
    final left = (centerX - boxWidth / 2).clamp(0.0, width - boxWidth);
    final active = _dragging == handle;
    return Positioned(
      left: left,
      top: 0,
      width: boxWidth,
      height: 64,
      child: Semantics(
        label: semantics,
        value: _clockLabel(ms),
        child: MouseRegion(
          cursor: SystemMouseCursors.resizeLeftRight,
          onEnter: (_) => _handleHoverStart(handle),
          onExit: (_) => _handleHoverEnd(handle),
          child: GestureDetector(
            key: key,
            behavior: HitTestBehavior.opaque,
            onTap: () => _handleTap(handle),
            onHorizontalDragStart: (_) => _handleDragStart(handle),
            onHorizontalDragUpdate: (details) =>
                _handleDragUpdate(handle, details.delta.dx, width),
            onHorizontalDragEnd: (_) => _handleDragEnd(handle),
            onHorizontalDragCancel: () => _handleDragEnd(handle),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: boxWidth / 2 - 1,
                  top: 36,
                  width: 2,
                  height: 22,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(2),
                      boxShadow: [
                        BoxShadow(
                          color: color.withValues(alpha: active ? 0.65 : 0.32),
                          blurRadius: active ? 10 : 5,
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  left: 3,
                  top: 16,
                  width: 24,
                  height: 22,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(
                        color: Colors.white.withValues(
                          alpha: active ? 0.9 : 0.4,
                        ),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: color.withValues(alpha: active ? 0.55 : 0.3),
                          blurRadius: active ? 16 : 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      label,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: LColors.onAccent,
                        height: 1,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final total = _totalMs;
    const height = 64.0;
    const trackTop = 44.0;
    const trackHeight = 5.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        if (total <= 0 || width <= 0) {
          return SizedBox(
            height: height,
            child: Center(
              child: Text(
                '正在读取视频时长…',
                style: TextStyle(fontSize: 11, color: LColors.muted),
              ),
            ),
          );
        }
        final introEnd = _introEnd();
        final outroStart = _outroStart();
        final introX = introEnd / total * width;
        final outroX = outroStart / total * width;
        final ratio = (c.progress).clamp(0.0, 1.0).toDouble();
        final x = ratio * width;
        final previewLeft = (((_hoverRatio ?? 0.0) * width) - 88)
            .clamp(0.0, math.max(0.0, width - 176))
            .toDouble();
        return MouseRegion(
          cursor: SystemMouseCursors.click,
          onHover: (event) => _onHover(event.localPosition.dx, width),
          onExit: (_) => _onExit(),
          child: GestureDetector(
            key: const ValueKey('segment-inline-timeline'),
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) {
              if (_dragging != null) return;
              _seekAt(details.localPosition.dx, width);
            },
            onHorizontalDragStart: (details) {
              if (_dragging != null) return;
              _clearPreview();
            },
            onHorizontalDragUpdate: (details) {
              if (_dragging != null) return;
              _seekAt(details.localPosition.dx, width);
            },
            child: SizedBox(
              height: height,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    top: trackTop,
                    height: trackHeight,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0x4DFFFFFF),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  if (introEnd > 0)
                    Positioned(
                      left: 0,
                      width: introX,
                      top: trackTop - 3,
                      height: trackHeight + 6,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: LColors.amber.withValues(alpha: 0.46),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  if (outroStart > introEnd)
                    Positioned(
                      left: introX,
                      width: (outroX - introX).clamp(0.0, width),
                      top: trackTop,
                      height: trackHeight,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: LColors.accent.withValues(alpha: 0.30),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                  if (outroStart < total)
                    Positioned(
                      left: outroX,
                      width: (width - outroX).clamp(0.0, width),
                      top: trackTop - 3,
                      height: trackHeight + 6,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: LColors.mint.withValues(alpha: 0.42),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  Positioned(
                    left: (x - 1).clamp(0.0, math.max(0.0, width - 2)),
                    top: trackTop - 9,
                    width: 2,
                    height: 23,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: const Color(0xE6FFFFFF),
                          borderRadius: BorderRadius.circular(2),
                          boxShadow: const [
                            BoxShadow(color: Color(0x66000000), blurRadius: 4),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: (x - 5).clamp(0.0, math.max(0.0, width - 10)),
                    top: trackTop - 5,
                    width: 10,
                    height: 10,
                    child: IgnorePointer(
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
                  ),
                  _handle(
                    key: const ValueKey('segment-inline-handle-intro'),
                    handle: _SegmentInlineHandle.intro,
                    centerX: introX,
                    width: width,
                    color: LColors.amber,
                    label: '头',
                    semantics: '片头结束点，左右拖动设置片头前 N 秒',
                    ms: introEnd,
                  ),
                  _handle(
                    key: const ValueKey('segment-inline-handle-outro'),
                    handle: _SegmentInlineHandle.outro,
                    centerX: outroX,
                    width: width,
                    color: LColors.mint,
                    label: '尾',
                    semantics: '片尾开始点，左右拖动设置片尾最后 N 秒',
                    ms: outroStart,
                  ),
                  if (_hoverRatio != null && _hoverMs != null)
                    Positioned(
                      left: previewLeft,
                      // Keep the frame preview above the inline editor strip
                      // instead of covering its chips, toggles and buttons.
                      bottom: height + 82,
                      child: _HoverFramePreview(
                        time: _hoverMs! ~/ 1000,
                        path: _previewPath,
                        loading: _loading,
                        label: _previewLabel,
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
  int? _hoverMs;
  LoopHandle? _previewHandle;
  String? _previewPath;
  bool _loading = false;
  double? _dragRatio;
  LoopHandle? _draggingHandle;
  Timer? _debounce;
  Timer? _previewSeekTimer;
  int? _pendingPreviewSeekMs;
  int _token = 0;
  final Map<int, String> _cache = {};

  @override
  void dispose() {
    _debounce?.cancel();
    _previewSeekTimer?.cancel();
    super.dispose();
  }

  void _showPreview({
    required int ms,
    required double ratio,
    LoopHandle? handle,
  }) {
    final c = widget.controller;
    final total = c.duration.inMilliseconds;
    if (total <= 0) return;
    final seconds = (ms ~/ 1000).clamp(0, c.duration.inSeconds);
    final cached = _cache[seconds];
    _debounce?.cancel();
    final token = ++_token;
    setState(() {
      _hoverRatio = ratio.clamp(0.0, 1.0).toDouble();
      _hoverSeconds = seconds;
      _hoverMs = ms;
      _previewHandle = handle;
      _previewPath = cached;
      _loading = cached == null;
    });
    if (cached != null) return;
    _debounce = Timer(const Duration(milliseconds: 140), () async {
      final path = await c.previewFrameAt(seconds);
      if (!mounted || token != _token) return;
      if (path != null) _cache[seconds] = path;
      setState(() {
        _previewPath = path;
        _loading = false;
      });
    });
  }

  void _onHover(double dx, double width) {
    if (_dragRatio != null ||
        _draggingHandle != null ||
        _previewHandle != null) {
      return;
    }
    if (width <= 0) return;
    final total = widget.controller.duration.inMilliseconds;
    if (total <= 0) return;
    final ratio = (dx / width).clamp(0.0, 1.0).toDouble();
    final ms = (ratio * total).round();
    _showPreview(ms: ms, ratio: ratio);
  }

  void _clearPreview() {
    _debounce?.cancel();
    _token++;
    if (_hoverRatio == null &&
        _hoverSeconds == null &&
        _previewHandle == null &&
        _hoverMs == null) {
      return;
    }
    setState(() {
      _hoverRatio = null;
      _hoverSeconds = null;
      _hoverMs = null;
      _previewHandle = null;
      _previewPath = null;
      _loading = false;
    });
  }

  void _onTimelineExit() {
    if (_draggingHandle != null || _previewHandle != null) return;
    _clearPreview();
  }

  void _onHandleHoverStart(LoopHandle handle) {
    if (_draggingHandle != null) return;
    final c = widget.controller;
    final total = c.duration.inMilliseconds;
    final ms = handle == LoopHandle.a ? c.loopAms : c.loopBms;
    if (ms == null || total <= 0) return;
    _showPreview(
      ms: ms,
      ratio: (ms / total).clamp(0.0, 1.0).toDouble(),
      handle: handle,
    );
  }

  void _onHandleHoverEnd(LoopHandle handle) {
    if (_draggingHandle != null || _previewHandle != handle) return;
    _clearPreview();
  }

  void _onHandleTap(LoopHandle handle) {
    final c = widget.controller;
    final ms = handle == LoopHandle.a ? c.loopAms : c.loopBms;
    if (ms == null) return;
    unawaited(c.seekTo(Duration(milliseconds: ms)));
  }

  void _onHandleDragStart(LoopHandle handle) {
    final c = widget.controller;
    final total = c.duration.inMilliseconds;
    final ms = handle == LoopHandle.a ? c.loopAms : c.loopBms;
    _dragRatio = null;
    _draggingHandle = handle;
    if (c.playing) unawaited(c.pause());
    if (ms != null && total > 0) {
      _showPreview(
        ms: ms,
        ratio: (ms / total).clamp(0.0, 1.0).toDouble(),
        handle: handle,
      );
    }
  }

  void _schedulePreviewSeek(int ms) {
    _pendingPreviewSeekMs = ms;
    if (_previewSeekTimer != null) return;
    _previewSeekTimer = Timer(const Duration(milliseconds: 60), () {
      _previewSeekTimer = null;
      final target = _pendingPreviewSeekMs;
      _pendingPreviewSeekMs = null;
      if (target != null && mounted) {
        unawaited(widget.controller.seekTo(Duration(milliseconds: target)));
      }
    });
  }

  void _onHandleDragUpdate(LoopHandle handle, int ms) {
    final c = widget.controller;
    if (handle == LoopHandle.a) {
      c.updateLoopDraft(aMs: ms);
    } else {
      c.updateLoopDraft(bMs: ms);
    }
    final total = c.duration.inMilliseconds;
    final actual = handle == LoopHandle.a ? c.loopAms : c.loopBms;
    if (actual == null || total <= 0) return;
    _showPreview(
      ms: actual,
      ratio: (actual / total).clamp(0.0, 1.0).toDouble(),
      handle: handle,
    );
    _schedulePreviewSeek(actual);
  }

  void _onHandleDragEnd(LoopHandle handle) {
    _previewSeekTimer?.cancel();
    _previewSeekTimer = null;
    _draggingHandle = null;
    final c = widget.controller;
    final actual = handle == LoopHandle.a ? c.loopAms : c.loopBms;
    final target = _pendingPreviewSeekMs ?? actual;
    _pendingPreviewSeekMs = null;
    if (target != null) {
      unawaited(c.seekTo(Duration(milliseconds: target)));
    }
    if (mounted) _clearPreview();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final total = c.duration.inMilliseconds;
    final editing = c.loopEditing;
    final height = editing ? 64.0 : 22.0;
    final trackTop = editing ? 44.0 : 9.0;
    final trackHeight = editing ? 5.0 : 4.0;
    final ratio = (widget.dragValue ?? (total > 0 ? c.progress : 0.0)).clamp(
      0.0,
      1.0,
    );
    final downloadedRatio = downloadedRatioFor(
      media: c.current,
      partialDownload: c.currentPartialDownload,
      buffered: c.buffered,
      duration: c.duration,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final x = ratio * width;
        final previewLeft = (((_hoverRatio ?? 0.0) * width) - 88)
            .clamp(0.0, math.max(0.0, width - 176))
            .toDouble();
        final previewLabel = _previewHandle != null && _hoverMs != null
            ? '${_previewHandle == LoopHandle.a ? 'A' : 'B'} · ${formatClockTenths(_hoverMs!)}'
            : null;
        return MouseRegion(
          cursor: total > 0
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          onHover: (event) => _onHover(event.localPosition.dx, width),
          onExit: (_) => _onTimelineExit(),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: total > 0
                ? (details) {
                    if (_draggingHandle != null) return;
                    widget.onChangeEnd(
                      (details.localPosition.dx / width).clamp(0.0, 1.0),
                    );
                  }
                : null,
            onHorizontalDragStart: total > 0
                ? (details) {
                    if (_draggingHandle != null) return;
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
                      _hoverMs = null;
                      _previewHandle = null;
                      _previewPath = null;
                      _loading = false;
                    });
                    widget.onChanged(r);
                  }
                : null,
            onHorizontalDragUpdate: total > 0
                ? (details) {
                    if (_draggingHandle != null) return;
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
                    if (_draggingHandle != null) return;
                    final r = _dragRatio ?? ratio;
                    _dragRatio = null;
                    widget.onChangeEnd(r);
                  }
                : null,
            onHorizontalDragCancel: total > 0
                ? () {
                    if (_draggingHandle != null) return;
                    final r = _dragRatio;
                    _dragRatio = null;
                    if (r != null) widget.onChangeEnd(r);
                  }
                : null,
            child: SizedBox(
              height: height,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    top: trackTop,
                    height: trackHeight,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: editing
                            ? const Color(0x4DFFFFFF)
                            : const Color(0x3DFFFFFF),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  if (total > 0 && downloadedRatio > 0.001)
                    Positioned(
                      left: 0,
                      width: downloadedRatio * width,
                      top: trackTop,
                      height: trackHeight,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: const Color(0x73FFFFFF),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                  Positioned(
                    left: 0,
                    width: x,
                    top: trackTop,
                    height: trackHeight,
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
                      top: trackTop - 2,
                      height: editing ? 9 : 6,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: LColors.accent.withValues(
                            alpha: editing ? 0.32 : 0.25,
                          ),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  if (!editing && total > 0 && c.loopAms != null)
                    Positioned(
                      left: ((c.loopAms! / total).clamp(0.0, 1.0) * width - 1.5)
                          .clamp(0.0, math.max(0.0, width - 3))
                          .toDouble(),
                      top: trackTop - 7,
                      width: 3,
                      height: 18,
                      child: const ColoredBox(color: LColors.accent),
                    ),
                  if (!editing && total > 0 && c.loopBms != null)
                    Positioned(
                      left: ((c.loopBms! / total).clamp(0.0, 1.0) * width - 1.5)
                          .clamp(0.0, math.max(0.0, width - 3))
                          .toDouble(),
                      top: trackTop - 7,
                      width: 3,
                      height: 18,
                      child: const ColoredBox(color: LColors.mint),
                    ),
                  Positioned(
                    left: (x - 6).clamp(0.0, math.max(0.0, width - 12)),
                    top: trackTop - 4,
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
                        top: trackTop - 5,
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
                  for (final chapter in c.chapters)
                    if (!editing && total > 0 && chapter.timeMs > 0)
                      Positioned(
                        left:
                            ((chapter.timeMs / total).clamp(0.0, 1.0) * width -
                                    0.75)
                                .clamp(0.0, math.max(0.0, width - 1.5))
                                .toDouble(),
                        top: trackTop + trackHeight + 2,
                        width: 1.5,
                        height: 4,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: LColors.mint.withValues(alpha: 0.78),
                            borderRadius: BorderRadius.circular(1),
                          ),
                        ),
                      ),
                  if (editing)
                    Positioned.fill(
                      child: LoopTimelineHandles(
                        width: width,
                        height: height,
                        trackTop: trackTop,
                        totalMs: total,
                        aMs: c.loopAms,
                        bMs: c.loopBms,
                        onHandleTap: _onHandleTap,
                        onHandleDragStart: _onHandleDragStart,
                        onHandleDragUpdate: _onHandleDragUpdate,
                        onHandleDragEnd: _onHandleDragEnd,
                        onHandleHoverStart: _onHandleHoverStart,
                        onHandleHoverEnd: _onHandleHoverEnd,
                      ),
                    ),
                  if (_hoverRatio != null && _hoverSeconds != null)
                    Positioned(
                      left: previewLeft,
                      bottom: height + 6,
                      child: _HoverFramePreview(
                        time: _hoverSeconds!,
                        path: _previewPath,
                        loading: _loading,
                        label: previewLabel,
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
    this.label,
  });

  final int time;
  final String? path;
  final bool loading;
  final String? label;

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
                  label ?? '$m:$s',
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
