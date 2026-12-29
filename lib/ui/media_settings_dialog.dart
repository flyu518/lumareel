// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../app_controller.dart';
import '../models/collections.dart';
import '../models/media_item.dart';
import '../models/playback_segments.dart';
import '../theme.dart';
import 'bookmarks_dialog.dart';
import 'cover_picker_dialog.dart';
import 'dialogs.dart';
import 'downloads_page.dart';
import 'media_cover.dart';
import 'segments_dialog.dart';
import 'subtitle_dialog.dart';
import 'draggable_dialog.dart';
import 'widgets.dart';

/// Per-video settings hub: cover frame, bookmarks, video lists and series
/// grouping all live here so users do not need to remember unrelated menus.
Future<void> showMediaSettingsDialog(
  BuildContext context,
  LumareelController controller,
  MediaItem media,
) async {
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => DraggableDialog(
      backgroundColor: LColors.panel,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: LColors.line),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 640,
          maxHeight: (MediaQuery.sizeOf(dialogContext).height - 80).clamp(
            420.0,
            760.0,
          ),
        ),
        child: _MediaSettingsForm(
          controller: controller,
          media: media,
          onClose: () => Navigator.of(dialogContext).pop(),
        ),
      ),
    ),
  );
}

class _MediaSettingsForm extends StatelessWidget {
  const _MediaSettingsForm({
    required this.controller,
    required this.media,
    required this.onClose,
  });

  final LumareelController controller;
  final MediaItem media;
  final VoidCallback onClose;

  Future<void> _remove(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: LColors.panel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: LColors.line),
        ),
        title: const Text('从媒体库移除？', style: TextStyle(fontSize: 17)),
        content: Text(
          media.isRemote
              ? '只会从媒体库移除「${media.title}」的远程记录，不会取消已开始的下载。'
              : '只会从媒体库移除「${media.title}」，不会删除本地文件。',
          style: const TextStyle(fontSize: 13, color: LColors.muted),
        ),
        actions: [
          LButton(label: '取消', onTap: () => Navigator.of(ctx).pop(false)),
          LButton(
            label: '移除',
            kind: LButtonKind.primary,
            onTap: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await controller.removeFromLibrary(media);
    if (context.mounted) onClose();
  }

  Future<void> _play(BuildContext context) async {
    onClose();
    await controller.openPath(media.path, autoplay: true);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final lists = controller.videoLists
            .where((list) => list.paths.contains(media.path))
            .toList();
        Series? series;
        for (final candidate in controller.allSeries) {
          if (candidate.id == media.seriesId) {
            series = candidate;
            break;
          }
        }
        final bookmarks = controller.bookmarksFor(media);
        final isCurrent = controller.current?.path == media.path;
        final isRemote = media.isRemote;
        final segments = controller.segmentsFor(media);
        final inheritedFrom = controller.inheritedSegmentsSourceFor(media);
        final segmentsText = _segmentsSummary(segments);
        final segmentsSubtitle = inheritedFrom != null
            ? '${segmentsText.isEmpty ? '使用继承的默认片头片尾' : segmentsText} · 继承自第 ${inheritedFrom.episodeNumber ?? '?'} 集（未保存到本视频）'
            : segmentsText.isEmpty
            ? '未设置；同剧集未保存的视频会临时继承已保存的片头片尾'
            : '$segmentsText · 按视频单独保存';
        final subtitleMounted =
            media.subtitlePath != null &&
            File(media.subtitlePath!).existsSync();
        final subtitleSubtitle = isRemote
            ? '远程视频不支持挂载字幕；下载到本地后可导入或生成'
            : isCurrent
            ? (controller.hasSubtitles
                  ? '已加载 ${controller.subtitleName ?? 'SRT'} · 轨道 / 导入 / 生成 / 样式 / 延迟'
                  : '未加载字幕 · 可导入 SRT，或前往字幕工坊生成')
            : (subtitleMounted
                  ? '已挂载 ${p.basename(media.subtitlePath!)} · 导入 / 替换 / 移除 / 生成'
                  : '未挂载字幕 · 可导入 SRT 或生成；播放时会自动查找同目录字幕');
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 10, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '视频设置',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.4,
                            color: LColors.accent,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          media.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                            height: 1.25,
                          ),
                        ),
                      ],
                    ),
                  ),
                  MiniIconButton(
                    icon: Icons.close_rounded,
                    tooltip: '关闭',
                    onTap: onClose,
                    size: 28,
                    iconSize: 17,
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: LColors.line),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: SizedBox(
                            width: 208,
                            height: 117,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                MediaCover(
                                  controller: controller,
                                  item: media,
                                  fallbackVariant: 0,
                                  useProgressFrame: false,
                                ),
                                if (!isRemote)
                                  Positioned(
                                    right: 8,
                                    bottom: 8,
                                    child: LButton(
                                      key: const ValueKey(
                                        'media-settings-cover',
                                      ),
                                      label: '更换封面帧',
                                      icon: Icons.image_outlined,
                                      height: 28,
                                      kind: LButtonKind.ghost,
                                      tooltip: '选择视频中的某一帧作为封面',
                                      onTap: () => showCoverPickerDialog(
                                        context,
                                        controller,
                                        media,
                                      ),
                                    ),
                                  )
                                else
                                  Positioned(
                                    right: 8,
                                    bottom: 8,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xB30A0C10),
                                        borderRadius: BorderRadius.circular(7),
                                        border: Border.all(
                                          color: LColors.blue.withValues(
                                            alpha: 0.35,
                                          ),
                                        ),
                                      ),
                                      child: const Text(
                                        '在线视频',
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w600,
                                          color: LColors.blue,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                isRemote
                                    ? (Uri.tryParse(media.path)?.host ??
                                          media.path)
                                    : media.fileName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: LColors.muted2,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 5,
                                children: [
                                  if (isRemote)
                                    const LTag(
                                      label: '远程播放',
                                      color: LColors.blue,
                                      dot: true,
                                    )
                                  else
                                    LTag(
                                      label: media.coverMs == null
                                          ? '默认封面 · 中间帧'
                                          : '封面帧 ${formatClockTenths(media.coverMs!)}',
                                      color: LColors.accent,
                                      dot: true,
                                    ),
                                  LTag(
                                    label: media.durationMs > 0
                                        ? formatClock(
                                            Duration(
                                              milliseconds: media.durationMs,
                                            ),
                                          )
                                        : '时长待读取',
                                  ),
                                  if (!isRemote && media.subtitlePath != null)
                                    const LTag(
                                      label: '已挂载字幕',
                                      color: LColors.mint,
                                    ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                isRemote
                                    ? '在线播放的视频会保存在媒体库中；可加入视频列表或下载到本地。封面帧、字幕、片头片尾、书签与剧集分组需下载到本地后设置。'
                                    : '封面默认从视频中间抽一帧；书签、列表与剧集分组都只和这个视频关联。',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: LColors.muted2,
                                  height: 1.45,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  LButton(
                                    label: '播放视频',
                                    icon: Icons.play_arrow_rounded,
                                    height: 30,
                                    kind: LButtonKind.primary,
                                    onTap: () => _play(context),
                                  ),
                                  if (isRemote)
                                    LButton(
                                      key: const ValueKey(
                                        'media-settings-download-hero',
                                      ),
                                      label: '下载到本地…',
                                      icon: Icons.download_rounded,
                                      height: 30,
                                      onTap: () => showDownloadForUrlFlow(
                                        context,
                                        controller,
                                        url: media.path,
                                        title: media.title,
                                        resolvedStreamUrl:
                                            controller.current?.path ==
                                                media.path
                                            ? controller.currentRemoteStreamUrl
                                            : null,
                                        durationMs:
                                            controller.current?.path ==
                                                    media.path &&
                                                controller
                                                        .duration
                                                        .inMilliseconds >
                                                    0
                                            ? controller.duration.inMilliseconds
                                                  .toDouble()
                                            : null,
                                      ),
                                    )
                                  else
                                    LButton(
                                      label: '书签',
                                      icon: Icons.bookmarks_outlined,
                                      height: 30,
                                      onTap: () => showBookmarksDialog(
                                        context,
                                        controller,
                                        media: media,
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      '相关设置',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: LColors.muted,
                      ),
                    ),
                    const SizedBox(height: 6),
                    _SettingsTile(
                      key: const ValueKey('media-settings-segments'),
                      icon: Icons.content_cut_rounded,
                      title: '片头与片尾',
                      subtitle: isRemote
                          ? '远程视频不支持片头片尾；下载到本地后可设置'
                          : segmentsSubtitle,
                      enabled: !isRemote,
                      onTap: () {
                        if (isRemote) {
                          controller.showNotice('远程视频不支持片头片尾，需下载到本地后设置');
                          return;
                        }
                        Navigator.of(context).pop();
                        unawaited(beginSegmentsInline(controller, media));
                      },
                    ),
                    _SettingsTile(
                      key: const ValueKey('media-settings-subtitle'),
                      icon: Icons.closed_caption_rounded,
                      title: '字幕',
                      subtitle: isRemote
                          ? '远程视频不支持挂载字幕；下载到本地后可导入'
                          : subtitleSubtitle,
                      enabled: !isRemote,
                      onTap: () => isRemote
                          ? controller.showNotice('远程视频不支持挂载字幕，需下载到本地后设置')
                          : showMediaSubtitleDialog(context, controller, media),
                    ),
                    _SettingsTile(
                      key: const ValueKey('media-settings-bookmarks'),
                      icon: Icons.bookmarks_outlined,
                      title: '书签与时间标记',
                      subtitle: isRemote
                          ? '远程视频不支持保存书签；下载到本地后可添加'
                          : bookmarks.isEmpty
                          ? '还没有书签；可为这个视频添加时间标记与备注'
                          : '已有 ${bookmarks.length} 个书签；跳转、编辑备注或删除',
                      enabled: !isRemote,
                      onTap: () => isRemote
                          ? controller.showNotice('远程视频不支持保存书签，需下载到本地后设置')
                          : showBookmarksDialog(
                              context,
                              controller,
                              media: media,
                            ),
                    ),
                    _SettingsTile(
                      key: const ValueKey('media-settings-lists'),
                      icon: Icons.playlist_add_rounded,
                      title: '加入视频列表',
                      subtitle: lists.isEmpty
                          ? '还没有加入任何视频列表'
                          : '已加入 ${lists.length} 个列表：${lists.map((list) => list.title).join('、')}',
                      onTap: () =>
                          showAddToListDialog(context, controller, media),
                    ),
                    if (isRemote)
                      _SettingsTile(
                        key: const ValueKey('media-settings-download'),
                        icon: Icons.download_rounded,
                        title: '下载到本地',
                        subtitle: '下载完成后可设置封面帧、字幕、片头片尾与剧集分组',
                        onTap: () => showDownloadForUrlFlow(
                          context,
                          controller,
                          url: media.path,
                          title: media.title,
                          resolvedStreamUrl:
                              controller.current?.path == media.path
                              ? controller.currentRemoteStreamUrl
                              : null,
                          durationMs:
                              controller.current?.path == media.path &&
                                  controller.duration.inMilliseconds > 0
                              ? controller.duration.inMilliseconds.toDouble()
                              : null,
                        ),
                      ),
                    _SettingsTile(
                      key: const ValueKey('media-settings-series'),
                      icon: Icons.video_library_outlined,
                      title: '加入剧集 / 剧集分组',
                      subtitle: isRemote
                          ? '远程视频不能加入剧集；下载到本地后可分组'
                          : series == null
                          ? '把文件名不同的视频手动归到同一剧集'
                          : '「${series.title}」· 第 ${media.episodeNumber ?? '?'} 集；可调整或移出',
                      enabled: !isRemote,
                      onTap: () => isRemote
                          ? controller.showNotice('远程视频不能加入剧集，需下载到本地后设置')
                          : showSeriesMembershipDialog(
                              context,
                              controller,
                              media,
                            ),
                    ),
                    _SettingsTile(
                      key: const ValueKey('media-settings-cover-tile'),
                      icon: Icons.image_outlined,
                      title: '封面帧',
                      subtitle: isRemote
                          ? '远程视频不支持设置封面帧；下载到本地后可选择'
                          : media.coverMs == null
                          ? '当前为默认中间帧；可选任意一帧或当前播放画面'
                          : '当前封面帧 ${formatClockTenths(media.coverMs!)}；可重新选择或恢复默认',
                      enabled: !isRemote,
                      onTap: () => isRemote
                          ? controller.showNotice('远程视频不支持设置封面帧，需下载到本地后设置')
                          : showCoverPickerDialog(context, controller, media),
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1, color: LColors.line),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
              child: Row(
                children: [
                  LButton(
                    key: const ValueKey('media-settings-remove'),
                    label: '从媒体库移除',
                    icon: Icons.delete_outline_rounded,
                    height: 32,
                    kind: LButtonKind.quiet,
                    tooltip: media.isRemote
                        ? '仅从媒体库移除远程记录，不取消已开始的下载'
                        : '不删除本地文件',
                    onTap: () => _remove(context),
                  ),
                  const Spacer(),
                  LButton(label: '关闭', height: 32, onTap: onClose),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.enabled = true,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Opacity(
        opacity: enabled ? 1 : 0.48,
        child: Material(
          color: LColors.panelSoft,
          borderRadius: BorderRadius.circular(11),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            mouseCursor: SystemMouseCursors.click,
            onTap: onTap,
            hoverColor: const Color(0x0FFFFFFF),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: LColors.line),
              ),
              child: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: LColors.accent.withValues(alpha: 0.09),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(
                      icon,
                      size: 17,
                      color: enabled ? LColors.accent : LColors.muted2,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: LColors.muted,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    enabled
                        ? Icons.chevron_right_rounded
                        : Icons.lock_outline_rounded,
                    size: 18,
                    color: LColors.muted2,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _segmentsSummary(PlaybackSegments value) {
  final parts = <String>[];
  if (value.hasIntro) {
    parts.add(
      '片头 ${formatClock(Duration(milliseconds: value.introStartMs))}–${formatClock(Duration(milliseconds: value.introEndMs))}${value.skipIntro ? ' · 自动跳过' : ''}',
    );
  }
  if (value.hasOutro) {
    parts.add(
      '片尾 ${formatClock(Duration(milliseconds: value.outroStartMs))}–${formatClock(Duration(milliseconds: value.outroEndMs))}${value.skipOutro ? ' · 自动跳过' : ''}',
    );
  }
  return parts.join('；');
}
