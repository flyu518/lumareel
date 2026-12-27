// ignore_for_file: deprecated_member_use, unnecessary_underscores

import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../models/collections.dart';
import '../models/media_item.dart';
import '../theme.dart';
import 'library_series_dialog.dart';
import 'media_cover.dart';
import 'video_list_detail_dialog.dart';
import 'widgets.dart';

const _overlayTextShadows = [
  Shadow(color: Color(0xAA000000), blurRadius: 8, offset: Offset(0, 2)),
];

class ListsPage extends StatefulWidget {
  const ListsPage({super.key, required this.controller});

  final LumareelController controller;

  @override
  State<ListsPage> createState() => _ListsPageState();
}

class _ListsPageState extends State<ListsPage> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _TabButton(label: '视频列表', count: c.videoLists.length, active: _tab == 0, onTap: () => setState(() => _tab = 0)),
            const SizedBox(width: 6),
            _TabButton(label: '剧集', count: c.allSeries.length, active: _tab == 1, onTap: () => setState(() => _tab = 1)),
            const Spacer(),
            const Text('一个视频可以属于多个视频列表；剧集可按文件名自动识别，也可在「视频设置」中手动分组', style: TextStyle(fontSize: 12, color: LColors.muted2)),
          ],
        ),
        const SizedBox(height: 13),
        Expanded(child: _tab == 0 ? _VideoListsTab(controller: c) : _SeriesTab(controller: c)),
      ],
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({required this.label, required this.count, required this.active, required this.onTap});

  final String label;
  final int count;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? LColors.accentSoft : Colors.transparent,
      borderRadius: BorderRadius.circular(9),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        onTap: onTap,
        hoverColor: const Color(0x0FFFFFFF),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: active ? LColors.accent.withValues(alpha: 0.16) : LColors.line),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: TextStyle(fontSize: 13, fontWeight: active ? FontWeight.w600 : FontWeight.w500, color: active ? LColors.accent : LColors.muted)),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(color: const Color(0x14FFFFFF), borderRadius: BorderRadius.circular(99)),
                child: Text('$count', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: active ? LColors.accent : LColors.muted)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Video lists tab
// ---------------------------------------------------------------------------

class _VideoListsTab extends StatelessWidget {
  const _VideoListsTab({required this.controller});

  final LumareelController controller;

  @override
  Widget build(BuildContext context) {
    final lists = controller.videoLists;
    if (lists.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(color: LColors.accentSoft, shape: BoxShape.circle, border: Border.all(color: LColors.accent.withValues(alpha: 0.18))),
              child: const Icon(Icons.playlist_add_rounded, color: LColors.accent, size: 26),
            ),
            const SizedBox(height: 13),
            const Text('还没有视频列表', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
            const SizedBox(height: 5),
            const Text('点右上角「新建视频列表」，或在播放页把当前视频加入列表。', style: TextStyle(fontSize: 12.5, color: LColors.muted)),
            const SizedBox(height: 5),
            const Text('也可以点「导入列表」导入本地 M3U / JSON 列表。', style: TextStyle(fontSize: 12, color: LColors.muted2)),
          ],
        ),
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.only(bottom: 8),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 400,
        mainAxisExtent: 244,
        crossAxisSpacing: 16,
        mainAxisSpacing: 16,
      ),
      itemCount: lists.length,
      itemBuilder: (context, index) => _VideoListCard(controller: controller, list: lists[index]),
    );
  }
}

class _VideoListCard extends StatelessWidget {
  const _VideoListCard({required this.controller, required this.list});

  final LumareelController controller;
  final VideoList list;

  @override
  Widget build(BuildContext context) {
    final items = <MediaItem>[];
    for (final path in list.paths) {
      final item = controller.mediaAtPath(path);
      if (item != null) items.add(item);
    }
    final previews = items.take(3).toList();
    final isCurrent = items.any((item) => item.path == controller.current?.path);
    final hasDescription = list.description.isNotEmpty;
    final subtitle = hasDescription
        ? list.description
        : items.isEmpty
        ? '还没有加入视频'
        : items.take(3).map((item) => item.title).join(' · ');
    final bottomText = items.isEmpty
        ? '可在播放页的视频设置里加入视频'
        : '${items.take(2).map((item) => item.title).join(' · ')}${items.length > 2 ? ' 等 ${items.length} 部' : ''}';
    return Material(
      color: const Color(0xFF0D0F12),
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        onTap: () => showVideoListDetailDialog(context, controller, list.id),
        hoverColor: Colors.transparent,
        highlightColor: Colors.transparent,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isCurrent
                  ? LColors.accent.withValues(alpha: 0.5)
                  : LColors.line,
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (items.isEmpty)
                const ColoredBox(
                  color: Color(0xFF121417),
                  child: Center(
                    child: Icon(
                      Icons.video_library_outlined,
                      color: LColors.muted2,
                      size: 34,
                    ),
                  ),
                )
              else
                Row(
                  children: [
                    for (var i = 0; i < previews.length; i++)
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(
                            right: i == previews.length - 1 ? 0 : 2,
                          ),
                          child: MediaCover(
                            controller: controller,
                            item: previews[i],
                            fallbackVariant: _variantOf(previews[i], i),
                          ),
                        ),
                      ),
                  ],
                ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.22),
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.24),
                      Colors.black.withValues(alpha: 0.9),
                    ],
                    stops: const [0, 0.28, 0.5, 1],
                  ),
                ),
              ),
              Positioned(
                left: 12,
                top: 10,
                child: _Badge(
                  label: '${list.count} 个视频',
                  accent: LColors.accent,
                ),
              ),
              Positioned(
                right: 10,
                top: 9,
                child: _OverlayIconButton(
                  icon: Icons.more_horiz_rounded,
                  tooltip: '查看 / 管理列表',
                  onTap: () => showVideoListDetailDialog(
                    context,
                    controller,
                    list.id,
                  ),
                ),
              ),
              Positioned(
                left: 14,
                right: 12,
                bottom: 11,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      list.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                        shadows: _overlayTextShadows,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Color(0xD9FFFFFF),
                        shadows: _overlayTextShadows,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            bottomText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xBFFFFFFF),
                              shadows: _overlayTextShadows,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        LButton(
                          label: '播放全部',
                          icon: Icons.play_arrow_rounded,
                          height: 29,
                          kind: LButtonKind.primary,
                          onTap: items.isEmpty
                              ? null
                              : () => controller.playVideoList(list),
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
    );
  }

  int _variantOf(MediaItem item, int fallback) {
    final index = controller.libraryItems.indexWhere((entry) => entry.path == item.path);
    return index < 0 ? fallback : index % 4;
  }
}

// ---------------------------------------------------------------------------
// Series tab
// ---------------------------------------------------------------------------

class _SeriesTab extends StatelessWidget {
  const _SeriesTab({required this.controller});

  final LumareelController controller;

  @override
  Widget build(BuildContext context) {
    final seriesList = controller.allSeries;
    if (seriesList.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(color: LColors.mintSoft, shape: BoxShape.circle, border: Border.all(color: LColors.mint.withValues(alpha: 0.18))),
              child: const Icon(Icons.video_library_outlined, color: LColors.mint, size: 26),
            ),
            const SizedBox(height: 13),
            const Text('还没有识别到剧集', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
            const SizedBox(height: 5),
            const Text('文件名带 S01E01、第1集、EP01 等集数标记时，会自动归入同一部剧。', style: TextStyle(fontSize: 12.5, color: LColors.muted)),
            const SizedBox(height: 5),
            const Text('例如：北境公路 S01E03.mp4、北境公路 第3集.mp4、北境公路 EP03.mp4', style: TextStyle(fontSize: 12, color: LColors.muted2)),
          ],
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 8),
      itemCount: seriesList.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) => _SeriesCard(controller: controller, series: seriesList[index]),
    );
  }
}

class _SeriesCard extends StatelessWidget {
  const _SeriesCard({required this.controller, required this.series});

  final LumareelController controller;
  final Series series;

  MediaItem? _nextEpisode() {
    if (series.episodes.isEmpty) return null;
    for (final episode in series.episodes) {
      if (episode.durationMs <= 0 || episode.lastPositionMs < episode.durationMs - 1000) return episode;
    }
    return series.episodes.first;
  }

  @override
  Widget build(BuildContext context) {
    final next = _nextEpisode();
    MediaItem? currentEpisode;
    for (final episode in series.episodes) {
      if (episode.path == controller.current?.path) {
        currentEpisode = episode;
        break;
      }
    }
    final display = currentEpisode ?? next ?? series.firstEpisode;
    return Material(
      color: LColors.panel,
      borderRadius: BorderRadius.circular(15),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        mouseCursor: next == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
        onTap: () => showLibrarySeriesDialog(
          context,
          controller,
          title: series.title,
          episodes: series.episodes,
        ),
        hoverColor: const Color(0x0AFFFFFF),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: currentEpisode != null ? LColors.accent.withValues(alpha: 0.22) : LColors.line),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 116,
                  height: 72,
                  child: display != null
                      ? MediaCover(
                          controller: controller,
                          item: display,
                          fallbackVariant: series.coverVariant,
                        )
                      : LumareelPoster(variant: series.coverVariant),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(child: Text(series.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
                        const SizedBox(width: 8),
                        if (currentEpisode != null) const LTag(label: '正在播放', color: LColors.accent, dot: true),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '共 ${series.episodeCount} 集 · 已看 ${series.watchedCount} 集${display != null && display.episodeNumber != null ? ' · 下一集：第 ${display.episodeNumber} 集 ${display.title}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: LColors.muted),
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: series.progress.clamp(0.0, 1.0),
                        minHeight: 3,
                        backgroundColor: const Color(0x14FFFFFF),
                        valueColor: const AlwaysStoppedAnimation<Color>(LColors.accent),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              LButton(
                label: currentEpisode != null ? '继续播放' : '播放剧集',
                icon: Icons.play_arrow_rounded,
                height: 34,
                kind: currentEpisode != null ? LButtonKind.primary : LButtonKind.ghost,
                onTap: next == null ? null : () async {
                  final target = currentEpisode ?? next;
                  await controller.playSeriesEpisode(target);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OverlayIconButton extends StatelessWidget {
  const _OverlayIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: const Color(0x800A0C10),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: SystemMouseCursors.click,
          onTap: onTap,
          child: SizedBox(
            width: 28,
            height: 28,
            child: Icon(icon, size: 16, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label, this.accent});

  final String label;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final color = accent ?? LColors.text;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xA30A0C10),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: color)),
    );
  }
}
