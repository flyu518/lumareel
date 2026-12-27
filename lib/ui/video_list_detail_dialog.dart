// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../models/collections.dart';
import '../models/media_item.dart';
import '../theme.dart';
import 'media_cover.dart';
import 'media_settings_dialog.dart';
import 'widgets.dart';

/// Opens a video list as a cover-card or row-list dialog. This replaces the
/// earlier plain name list so lists feel like a real viewing page.
Future<void> showVideoListDetailDialog(
  BuildContext context,
  LumareelController controller,
  String listId, {
  bool initialCardView = true,
}
) async {
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => Dialog(
      backgroundColor: LColors.panel,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: LColors.line),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 980,
          maxHeight: (MediaQuery.sizeOf(dialogContext).height - 72).clamp(
            420.0,
            800.0,
          ),
        ),
        child: _VideoListDetailDialog(
          controller: controller,
          listId: listId,
          initialCardView: initialCardView,
          onClose: () => Navigator.of(dialogContext).pop(),
        ),
      ),
    ),
  );
}

class _VideoListDetailDialog extends StatefulWidget {
  const _VideoListDetailDialog({
    required this.controller,
    required this.listId,
    required this.initialCardView,
    required this.onClose,
  });

  final LumareelController controller;
  final String listId;
  final bool initialCardView;
  final VoidCallback onClose;

  @override
  State<_VideoListDetailDialog> createState() => _VideoListDetailDialogState();
}

class _VideoListDetailDialogState extends State<_VideoListDetailDialog> {
  late bool _cardView;

  @override
  void initState() {
    super.initState();
    _cardView = widget.initialCardView;
  }

  Future<void> _deleteList(VideoList list) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: LColors.panel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: LColors.line),
        ),
        title: const Text('删除视频列表？', style: TextStyle(fontSize: 17)),
        content: Text(
          '只会删除列表「${list.title}」，不会删除本地视频文件。',
          style: const TextStyle(fontSize: 13, color: LColors.muted),
        ),
        actions: [
          LButton(label: '取消', onTap: () => Navigator.of(ctx).pop(false)),
          LButton(
            label: '删除',
            kind: LButtonKind.primary,
            onTap: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.controller.deleteVideoList(list.id);
    widget.onClose();
  }

  Future<void> _play(VideoList list, int index) async {
    await widget.controller.playVideoList(list, startIndex: index);
    widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        VideoList? list;
        for (final candidate in widget.controller.videoLists) {
          if (candidate.id == widget.listId) {
            list = candidate;
            break;
          }
        }
        if (list == null) {
          return Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.playlist_remove_rounded,
                  size: 34,
                  color: LColors.muted2,
                ),
                const SizedBox(height: 10),
                const Text('这个视频列表已经不存在', style: TextStyle(fontSize: 14)),
                const SizedBox(height: 12),
                LButton(label: '关闭', onTap: widget.onClose),
              ],
            ),
          );
        }
        final currentList = list;
        final items = <MediaItem>[];
        for (final path in currentList.paths) {
          final item = widget.controller.mediaAtPath(path);
          if (item != null) items.add(item);
        }
        final currentPath = widget.controller.current?.path;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: LColors.accentSoft,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: LColors.accent.withValues(alpha: 0.2),
                      ),
                    ),
                    child: const Icon(
                      Icons.playlist_play_rounded,
                      color: LColors.accent,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                currentList.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.2,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            LTag(
                              label: '${items.length} 个视频',
                              color: LColors.accent,
                              dot: true,
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          currentList.description.isEmpty
                              ? '封面来自视频的实际画面；可以切换卡片或列表方式查看。'
                              : currentList.description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: LColors.muted,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  MiniIconButton(
                    icon: Icons.close_rounded,
                    tooltip: '关闭',
                    onTap: widget.onClose,
                    size: 28,
                    iconSize: 17,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 11),
              child: Row(
                children: [
                  _ViewModeButton(
                    label: '卡片',
                    icon: Icons.grid_view_rounded,
                    active: _cardView,
                    onTap: () => setState(() => _cardView = true),
                  ),
                  const SizedBox(width: 6),
                  _ViewModeButton(
                    label: '列表',
                    icon: Icons.view_list_rounded,
                    active: !_cardView,
                    onTap: () => setState(() => _cardView = false),
                  ),
                  const Spacer(),
                  LButton(
                    label: '删除列表',
                    icon: Icons.delete_outline_rounded,
                    height: 32,
                    kind: LButtonKind.quiet,
                    onTap: () => _deleteList(currentList),
                  ),
                  const SizedBox(width: 6),
                  LButton(
                    key: const ValueKey('video-list-play-all'),
                    label: '播放全部',
                    icon: Icons.play_arrow_rounded,
                    height: 32,
                    kind: LButtonKind.primary,
                    onTap: items.isEmpty ? null : () => _play(currentList, 0),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: LColors.line),
            Expanded(
              child: items.isEmpty
                  ? const Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.video_library_outlined,
                            size: 36,
                            color: LColors.muted2,
                          ),
                          SizedBox(height: 10),
                          Text(
                            '这个列表还是空的',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              color: LColors.muted,
                            ),
                          ),
                          SizedBox(height: 5),
                          Text(
                            '在播放页右键视频 →「视频设置」→「加入视频列表」，或把视频拖入播放列表。',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: LColors.muted2,
                            ),
                          ),
                        ],
                      ),
                    )
                  : _cardView
                  ? GridView.builder(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 238,
                            mainAxisExtent: 196,
                            crossAxisSpacing: 14,
                            mainAxisSpacing: 14,
                          ),
                      itemCount: items.length,
                      itemBuilder: (context, index) {
                        final item = items[index];
                        return _ListMediaCard(
                          controller: widget.controller,
                          list: currentList,
                          item: item,
                          index: index,
                          current: item.path == currentPath,
                          onPlay: () => _play(currentList, index),
                        );
                      },
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final item = items[index];
                        return _ListMediaRow(
                          controller: widget.controller,
                          list: currentList,
                          item: item,
                          index: index,
                          current: item.path == currentPath,
                          onPlay: () => _play(currentList, index),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _ViewModeButton extends StatelessWidget {
  const _ViewModeButton({
    required this.label,
    required this.icon,
    required this.active,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? LColors.accentSoft : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        onTap: onTap,
        hoverColor: const Color(0x0FFFFFFF),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: active
                  ? LColors.accent.withValues(alpha: 0.2)
                  : LColors.line,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 15,
                color: active ? LColors.accent : LColors.muted,
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  color: active ? LColors.accent : LColors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _mediaMeta(MediaItem item) {
  final parts = <String>[];
  if (item.durationMs > 0) parts.add(formatClock(Duration(milliseconds: item.durationMs)));
  if (item.lastPositionMs > 1000 && item.durationMs > 0) {
    parts.add('已看 ${(item.progress * 100).round()}%');
  }
  return parts.isEmpty ? '时长待读取' : parts.join(' · ');
}

class _ListMediaCard extends StatefulWidget {
  const _ListMediaCard({
    required this.controller,
    required this.list,
    required this.item,
    required this.index,
    required this.current,
    required this.onPlay,
  });

  final LumareelController controller;
  final VideoList list;
  final MediaItem item;
  final int index;
  final bool current;
  final VoidCallback onPlay;

  @override
  State<_ListMediaCard> createState() => _ListMediaCardState();
}

class _ListMediaCardState extends State<_ListMediaCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        decoration: BoxDecoration(
          color: _hovered ? const Color(0xFF1B1E23) : LColors.panelSoft,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
            color: widget.current || _hovered
                ? LColors.accent.withValues(alpha: _hovered ? 0.55 : 0.4)
                : LColors.line,
          ),
          boxShadow: _hovered
              ? const [
                  BoxShadow(
                    color: Color(0x66000000),
                    blurRadius: 18,
                    offset: Offset(0, 8),
                  ),
                ]
              : null,
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            mouseCursor: SystemMouseCursors.click,
            onTap: widget.onPlay,
            hoverColor: Colors.transparent,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 112,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ClipRect(
                        child: MediaCover(
                          controller: widget.controller,
                          item: item,
                          fallbackVariant: widget.index % 4,
                        ),
                      ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.black.withValues(alpha: 0.47),
                            ],
                            stops: const [0.45, 1],
                          ),
                        ),
                      ),
                      if (widget.current)
                        const Positioned(
                          left: 8,
                          top: 8,
                          child: _ListBadge(label: '正在播放', accent: true),
                        ),
                      Center(
                        child: AnimatedOpacity(
                          opacity: _hovered ? 1 : 0,
                          duration: const Duration(milliseconds: 150),
                          child: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: LColors.accent,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: const Color(0x55FFFFFF),
                              ),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x80000000),
                                  blurRadius: 14,
                                  offset: Offset(0, 5),
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.play_arrow_rounded,
                              size: 23,
                              color: LColors.onAccent,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 5, 5),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _mediaMeta(item),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11,
                                color: LColors.muted2,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                          MiniIconButton(
                            icon: Icons.tune_rounded,
                            tooltip: '视频设置（封面 / 书签 / 列表 / 剧集）',
                            size: 26,
                            iconSize: 15,
                            onTap: () => showMediaSettingsDialog(
                              context,
                              widget.controller,
                              item,
                            ),
                          ),
                          MiniIconButton(
                            icon: Icons.close_rounded,
                            tooltip: '从列表移除',
                            size: 26,
                            iconSize: 15,
                            onTap: () => widget.controller.removeFromVideoList(
                              widget.list.id,
                              item.path,
                            ),
                          ),
                        ],
                      ),
                    ],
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

class _ListMediaRow extends StatelessWidget {
  const _ListMediaRow({
    required this.controller,
    required this.list,
    required this.item,
    required this.index,
    required this.current,
    required this.onPlay,
  });

  final LumareelController controller;
  final VideoList list;
  final MediaItem item;
  final int index;
  final bool current;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: current ? LColors.accent.withValues(alpha: 0.06) : LColors.panelSoft,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        onTap: onPlay,
        hoverColor: const Color(0x0FFFFFFF),
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 9, 8, 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: current
                  ? LColors.accent.withValues(alpha: 0.22)
                  : LColors.line,
            ),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: SizedBox(
                  width: 120,
                  height: 68,
                  child: MediaCover(
                    controller: controller,
                    item: item,
                    fallbackVariant: index % 4,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (current) ...[
                          const SizedBox(width: 8),
                          const _ListBadge(label: '正在播放', accent: true),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _mediaMeta(item),
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: LColors.muted,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: item.progress.clamp(0.0, 1.0),
                        minHeight: 3,
                        backgroundColor: const Color(0x14FFFFFF),
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          LColors.accent,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              LButton(
                label: '播放',
                icon: Icons.play_arrow_rounded,
                height: 30,
                kind: current ? LButtonKind.primary : LButtonKind.ghost,
                onTap: onPlay,
              ),
              const SizedBox(width: 2),
              MiniIconButton(
                icon: Icons.tune_rounded,
                tooltip: '视频设置（封面 / 书签 / 列表 / 剧集）',
                size: 28,
                iconSize: 16,
                onTap: () => showMediaSettingsDialog(context, controller, item),
              ),
              MiniIconButton(
                icon: Icons.close_rounded,
                tooltip: '从列表移除',
                size: 28,
                iconSize: 16,
                onTap: () => controller.removeFromVideoList(list.id, item.path),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ListBadge extends StatelessWidget {
  const _ListBadge({required this.label, this.accent = false});

  final String label;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xBF0A0C10),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: accent
              ? LColors.accent.withValues(alpha: 0.35)
              : LColors.line,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: accent ? LColors.accent : LColors.text,
        ),
      ),
    );
  }
}
