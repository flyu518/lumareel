// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../models/media_item.dart';
import '../services/library_filter.dart';
import '../services/series_grouping.dart';
import '../theme.dart';
import 'library_series_dialog.dart';
import 'media_cover.dart';
import 'media_settings_dialog.dart';
import 'widgets.dart';

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key, required this.controller});

  final LumareelController controller;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  late final TextEditingController _searchController;

  LumareelController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(text: c.libraryQuery);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    c.setLibraryQuery(value);
    setState(() {});
  }

  Future<void> _clearFilters() async {
    _searchController.clear();
    await c.resetLibraryFilters();
    if (mounted) setState(() {});
  }

  String? _groupKey(MediaItem item) {
    if (item.seriesId != null) {
      final series = c.seriesForId(item.seriesId);
      if (series != null) return 'series:${series.id}';
    }
    for (final list in c.videoLists) {
      if (!list.description.startsWith('网页解析导入')) continue;
      if (list.paths.contains(item.path)) return 'import:${list.id}';
    }
    final parts = parseEpisodeTitle(item.title);
    return parts == null ? null : 'title:${parts.seriesTitle}';
  }

  String _groupTitle(String key, MediaItem fallback) {
    if (key.startsWith('series:')) {
      final id = key.substring('series:'.length);
      final title = (c.seriesForId(id)?.title ?? '')
          .trim()
          .replaceAll(RegExp(r'[·•\-–—:：\s]+$'), '')
          .trim();
      if (title.isNotEmpty) return title;
    }
    if (key.startsWith('import:')) {
      final id = key.substring('import:'.length);
      for (final list in c.videoLists) {
        if (list.id != id) continue;
        final title = list.title.trim();
        if (title.isNotEmpty) return title;
      }
    }
    return parseEpisodeTitle(fallback.title)?.seriesTitle ?? fallback.title;
  }

  bool _hasGroupableSeries(List<MediaItem> source) {
    final counts = <String, int>{};
    for (final item in source) {
      final key = _groupKey(item);
      if (key != null) counts[key] = (counts[key] ?? 0) + 1;
    }
    return counts.values.any((count) => count > 1);
  }

  List<_LibraryEntry> _buildEntries(
    List<MediaItem> filtered, {
    required bool group,
  }) {
    if (!group) {
      return [for (final item in filtered) _LibraryEntry.item(item)];
    }
    final grouped = <String, List<MediaItem>>{};
    for (final item in filtered) {
      final key = _groupKey(item);
      if (key != null) grouped.putIfAbsent(key, () => []).add(item);
    }
    final active = grouped.entries
        .where((entry) => entry.value.length > 1)
        .map((entry) => entry.key)
        .toSet();
    if (active.isEmpty) {
      return [for (final item in filtered) _LibraryEntry.item(item)];
    }
    final emitted = <String>{};
    final entries = <_LibraryEntry>[];
    for (final item in filtered) {
      final key = _groupKey(item);
      if (key != null && active.contains(key)) {
        if (!emitted.add(key)) continue;
        final episodes = List<MediaItem>.of(grouped[key]!);
        final hasNumbers = episodes.any(
          (episode) =>
              (episode.episodeNumber ??
                  parseEpisodeTitle(episode.title)?.episodeNumber ??
                  0) >
              0,
        );
        if (hasNumbers) {
          episodes.sort((a, b) {
            final aNumber =
                a.episodeNumber ??
                parseEpisodeTitle(a.title)?.episodeNumber ??
                0;
            final bNumber =
                b.episodeNumber ??
                parseEpisodeTitle(b.title)?.episodeNumber ??
                0;
            if (aNumber != bNumber) return aNumber.compareTo(bNumber);
            return a.lastPlayedAt.compareTo(b.lastPlayedAt);
          });
        }
        entries.add(_LibraryEntry.group(_groupTitle(key, item), episodes));
      } else {
        entries.add(_LibraryEntry.item(item));
      }
    }
    return entries;
  }

  @override
  Widget build(BuildContext context) {
    final items = c.libraryItems;
    if (items.isEmpty) return _LibraryEmpty(controller: c);
    final filtered = filterAndSortLibrary(
      items,
      query: c.libraryQuery,
      filter: c.libraryFilter,
      durationFilter: c.libraryDurationFilter,
      sort: c.librarySort,
    );
    final hasFilters =
        c.libraryQuery.trim().isNotEmpty ||
        c.libraryFilter != libraryFilterAll ||
        c.libraryDurationFilter != libraryDurationAll;
    final showGroupToggle = _hasGroupableSeries(items);
    final entries = _buildEntries(filtered, group: c.libraryGroupSeries);
    final groupCount = entries.where((entry) => entry.title != null).length;
    final groupSuffix = groupCount > 0 ? ' · 合并为 $groupCount 组剧集' : '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text(
              '全部作品',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 8),
            Text(
              hasFilters
                  ? '筛选结果 ${filtered.length} / ${items.length} 部$groupSuffix'
                  : '${items.length} 部$groupSuffix · ${librarySortLabel(c.librarySort)}',
              style: const TextStyle(fontSize: 12, color: LColors.muted),
            ),
            const Spacer(),
            const LTag(label: '进度与字幕自动保存', color: LColors.mint, dot: true),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 36,
                child: TextField(
                  controller: _searchController,
                  onChanged: _onQueryChanged,
                  style: const TextStyle(fontSize: 12.5),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: '搜索标题或文件名…',
                    hintStyle: const TextStyle(
                      fontSize: 12,
                      color: LColors.muted2,
                    ),
                    prefixIcon: const Icon(
                      Icons.search_rounded,
                      size: 17,
                      color: LColors.muted2,
                    ),
                    prefixIconConstraints: const BoxConstraints(
                      minWidth: 34,
                      minHeight: 32,
                    ),
                    suffixIcon: c.libraryQuery.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close_rounded, size: 15),
                            tooltip: '清除搜索',
                            padding: EdgeInsets.zero,
                            onPressed: () {
                              _searchController.clear();
                              _onQueryChanged('');
                            },
                          ),
                    suffixIconConstraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    filled: true,
                    fillColor: LColors.panelSoft,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 9,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: LColors.line),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: LColors.line),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(
                        color: LColors.accent.withValues(alpha: 0.5),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            _SortMenu(controller: c, onChanged: () => setState(() {})),
          ],
        ),
        const SizedBox(height: 9),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final key in libraryFilterKeys)
              LFilterChip(
                label: libraryFilterLabels[key]!,
                selected: c.libraryFilter == key,
                onTap: () async {
                  await c.setLibraryFilter(key);
                  if (mounted) setState(() {});
                },
              ),
            Container(width: 1, height: 18, color: LColors.line),
            for (final key in libraryDurationFilterKeys)
              LFilterChip(
                label: libraryDurationFilterLabels[key]!,
                selected: c.libraryDurationFilter == key,
                onTap: () async {
                  await c.setLibraryDurationFilter(key);
                  if (mounted) setState(() {});
                },
              ),
            if (showGroupToggle) ...[
              Container(width: 1, height: 18, color: LColors.line),
              LFilterChip(
                label: '按剧集合并',
                selected: c.libraryGroupSeries,
                onTap: () async {
                  await c.setLibraryGroupSeries(!c.libraryGroupSeries);
                  if (mounted) setState(() {});
                },
              ),
            ],
            if (hasFilters)
              LButton(
                label: '清除筛选',
                icon: Icons.filter_alt_off_outlined,
                height: 30,
                kind: LButtonKind.quiet,
                onTap: _clearFilters,
              ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: filtered.isEmpty
              ? _LibraryNoResults(onClear: _clearFilters)
              : GridView.builder(
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 285,
                    mainAxisExtent: 232,
                    crossAxisSpacing: 14,
                    mainAxisSpacing: 14,
                  ),
                  itemCount: entries.length,
                  itemBuilder: (context, index) {
                    final entry = entries[index];
                    if (entry.title != null) {
                      return _LibrarySeriesCard(
                        controller: c,
                        title: entry.title!,
                        episodes: entry.items,
                      );
                    }
                    final item = entry.item!;
                    final originalIndex = items.indexWhere(
                      (candidate) => candidate.path == item.path,
                    );
                    return _LibraryCard(
                      controller: c,
                      item: item,
                      variant: originalIndex < 0 ? index : originalIndex,
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _LibraryEntry {
  const _LibraryEntry.item(this.item)
      : title = null,
        items = const [];

  const _LibraryEntry.group(this.title, this.items) : item = null;

  final MediaItem? item;
  final String? title;
  final List<MediaItem> items;
}

/// Collapsed media-library card for a series; opens the episode list dialog.
class _LibrarySeriesCard extends StatelessWidget {
  const _LibrarySeriesCard({
    required this.controller,
    required this.title,
    required this.episodes,
  });

  final LumareelController controller;
  final String title;
  final List<MediaItem> episodes;

  @override
  Widget build(BuildContext context) {
    if (episodes.isEmpty) return const SizedBox.shrink();
    final watched = episodes
        .where((item) => item.lastPositionMs > 1000)
        .length;
    final remoteCount = episodes.where((item) => item.isRemote).length;
    MediaItem? currentEpisode;
    for (final episode in episodes) {
      if (episode.path == controller.current?.path) {
        currentEpisode = episode;
        break;
      }
    }
    final display = currentEpisode ?? episodes.first;
    final progress =
        episodes.fold<double>(
          0,
          (sum, episode) => sum + episode.progress.clamp(0.0, 1.0),
        ) /
        episodes.length;
    final originalIndex = controller.libraryItems.indexWhere(
      (item) => item.path == display.path,
    );
    return Container(
      decoration: BoxDecoration(
        color: LColors.panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: currentEpisode != null
              ? LColors.accent.withValues(alpha: 0.48)
              : LColors.line,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          mouseCursor: SystemMouseCursors.click,
          hoverColor: const Color(0x0AFFFFFF),
          onTap: () => showLibrarySeriesDialog(
            context,
            controller,
            title: title,
            episodes: episodes,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 126,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    MediaCover(
                      controller: controller,
                      item: display,
                      fallbackVariant: originalIndex < 0 ? 0 : originalIndex,
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.transparent,
                            Colors.black.withValues(alpha: 0.48),
                          ],
                          stops: const [0.45, 1],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 11,
                      top: 11,
                      child: _PosterBadge(
                        label: '剧集 · ${episodes.length} 集',
                        accent: LColors.accent,
                      ),
                    ),
                    if (remoteCount == episodes.length)
                      const Positioned(
                        left: 11,
                        top: 42,
                        child: _PosterBadge(
                          label: '远程',
                          accent: LColors.blue,
                        ),
                      ),
                    if (remoteCount == 0)
                      const Positioned(
                        left: 11,
                        top: 42,
                        child: _PosterBadge(label: '本地'),
                      ),
                    if (currentEpisode != null)
                      const Positioned(
                        right: 10,
                        top: 10,
                        child: _PosterBadge(
                          label: '正在播放',
                          accent: LColors.accent,
                        ),
                      ),
                    Positioned(
                      left: 11,
                      right: 11,
                      bottom: 9,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '共 ${episodes.length} 集',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Text(
                            '已看 $watched 集',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: LColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(13, 10, 13, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '共 ${episodes.length} 集${watched > 0 ? ' · 已看 $watched 集' : ''}${remoteCount == episodes.length ? ' · 远程' : remoteCount == 0 ? ' · 本地' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: LColors.muted,
                        ),
                      ),
                      const Spacer(),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: progress,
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
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SortMenu extends StatelessWidget {
  const _SortMenu({required this.controller, required this.onChanged});

  final LumareelController controller;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: '排序方式',
      position: PopupMenuPosition.under,
      color: LColors.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: LColors.line),
      ),
      onSelected: (value) async {
        await controller.setLibrarySort(value);
        onChanged();
      },
      itemBuilder: (context) => [
        for (final key in librarySortKeys)
          PopupMenuItem<String>(
            value: key,
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                SizedBox(
                  width: 16,
                  child: key == controller.librarySort
                      ? const Icon(
                          Icons.check_rounded,
                          size: 14,
                          color: LColors.accent,
                        )
                      : null,
                ),
                const SizedBox(width: 4),
                Text(
                  librarySortLabels[key]!,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: key == controller.librarySort
                        ? LColors.accent
                        : LColors.text,
                  ),
                ),
              ],
            ),
          ),
      ],
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: LColors.panelSoft,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: LColors.line),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.sort_rounded, size: 16, color: LColors.muted),
              const SizedBox(width: 5),
              Text(
                librarySortLabel(controller.librarySort),
                style: const TextStyle(fontSize: 12, color: LColors.text),
              ),
              const SizedBox(width: 1),
              const Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 16,
                color: LColors.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LibraryNoResults extends StatelessWidget {
  const _LibraryNoResults({required this.onClear});

  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: LColors.panel,
              shape: BoxShape.circle,
              border: Border.all(color: LColors.line),
            ),
            child: const Icon(
              Icons.search_off_rounded,
              size: 24,
              color: LColors.muted,
            ),
          ),
          const SizedBox(height: 13),
          const Text(
            '没有符合条件的作品',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 5),
          const Text(
            '试试其他关键词，或清除搜索与筛选条件。',
            style: TextStyle(fontSize: 12.5, color: LColors.muted),
          ),
          const SizedBox(height: 13),
          LButton(
            label: '清除搜索与筛选',
            icon: Icons.filter_alt_off_outlined,
            height: 34,
            onTap: onClear,
          ),
        ],
      ),
    );
  }
}

class _LibraryCard extends StatefulWidget {
  const _LibraryCard({
    required this.controller,
    required this.item,
    required this.variant,
  });

  final LumareelController controller;
  final MediaItem item;
  final int variant;

  @override
  State<_LibraryCard> createState() => _LibraryCardState();
}

class _LibraryCardState extends State<_LibraryCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final item = widget.item;
    final variant = widget.variant;
    final isCurrent = controller.current?.path == item.path;
    final progress = item.progress;
    return Padding(
      padding: const EdgeInsets.all(3),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: AnimatedScale(
          scale: _hovered ? 1.022 : 1.0,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              color: _hovered ? const Color(0xFF1B1E23) : LColors.panel,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isCurrent
                    ? LColors.accent.withValues(alpha: _hovered ? 0.72 : 0.42)
                    : _hovered
                    ? LColors.accent.withValues(alpha: 0.48)
                    : LColors.line,
              ),
              boxShadow: _hovered
                  ? [
                      const BoxShadow(
                        color: Color(0x99000000),
                        blurRadius: 26,
                        offset: Offset(0, 12),
                      ),
                      BoxShadow(
                        color: LColors.accent.withValues(alpha: 0.16),
                        blurRadius: 26,
                      ),
                    ]
                  : null,
            ),
            clipBehavior: Clip.antiAlias,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                mouseCursor: SystemMouseCursors.click,
                onTap: () => controller.openPath(item.path),
                hoverColor: Colors.transparent,
                highlightColor: Colors.transparent,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      height: 126,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          AnimatedScale(
                            scale: _hovered ? 1.055 : 1.0,
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            child: MediaCover(
                              controller: controller,
                              item: item,
                              fallbackVariant: variant,
                            ),
                          ),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.transparent,
                                  Colors.black.withValues(alpha: 0.42),
                                ],
                                stops: const [0.4, 1],
                              ),
                            ),
                          ),
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            color: _hovered
                                ? LColors.accent.withValues(alpha: 0.10)
                                : Colors.transparent,
                          ),
                          Center(
                            child: AnimatedOpacity(
                              opacity: _hovered ? 1 : 0,
                              duration: const Duration(milliseconds: 150),
                              child: AnimatedScale(
                                scale: _hovered ? 1 : 0.82,
                                duration: const Duration(milliseconds: 180),
                                curve: Curves.easeOutCubic,
                                child: Container(
                                  width: 46,
                                  height: 46,
                                  decoration: BoxDecoration(
                                    color: LColors.accent,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: const Color(0x55FFFFFF),
                                    ),
                                    boxShadow: const [
                                      BoxShadow(
                                        color: Color(0x80000000),
                                        blurRadius: 18,
                                        offset: Offset(0, 6),
                                      ),
                                    ],
                                  ),
                                  child: Icon(
                                    Icons.play_arrow_rounded,
                                    size: 28,
                                    color: LColors.onAccent,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: 11,
                            top: 11,
                            child: _PosterBadge(
                              label: isCurrent
                                  ? '正在播放'
                                  : item.isRemote
                                  ? '远程'
                                  : '本地',
                              accent: isCurrent
                                  ? LColors.accent
                                  : item.isRemote
                                  ? LColors.blue
                                  : null,
                            ),
                          ),
                          Positioned(
                            right: 8,
                            top: 8,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _CardActionButton(
                                  icon: Icons.tune_rounded,
                                  tooltip: '视频设置（封面 / 书签 / 列表 / 剧集）',
                                  onTap: () => showMediaSettingsDialog(
                                    context,
                                    controller,
                                    item,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                IgnorePointer(
                                  ignoring: !_hovered,
                                  child: AnimatedOpacity(
                                    opacity: _hovered ? 1 : 0,
                                    duration: const Duration(milliseconds: 150),
                                    child: _CardActionButton(
                                      icon: Icons.close_rounded,
                                      tooltip: '从媒体库移除（不删除本地文件）',
                                      onTap: () =>
                                          controller.removeFromLibrary(item),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Positioned(
                            left: 11,
                            right: 11,
                            bottom: 9,
                            child: Row(
                              children: [
                                if (item.subtitlePath != null)
                                  const _PosterBadge(
                                    label: '字幕已挂载',
                                    accent: LColors.mint,
                                    minWidth: 0,
                                  ),
                                const Spacer(),
                                Text(
                                  item.lastPositionMs > 1000
                                      ? '已看 ${(progress * 100).round()}%'
                                      : '未开始',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: Color(0xE6FFFFFF),
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(13, 10, 13, 11),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              item.isRemote
                                  ? (Uri.tryParse(item.path)?.host ?? item.path)
                                  : item.fileName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: LColors.muted2,
                              ),
                            ),
                            const Spacer(),
                            Row(
                              children: [
                                Icon(
                                  isCurrent
                                      ? Icons.graphic_eq_rounded
                                      : item.isRemote
                                      ? Icons.cloud_outlined
                                      : Icons.play_circle_outline_rounded,
                                  size: 14,
                                  color: isCurrent
                                      ? LColors.accent
                                      : (_hovered
                                            ? LColors.accentStrong
                                            : LColors.muted),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  item.durationMs > 0
                                      ? _formatDuration(item.durationMs)
                                      : '时长读取中',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: LColors.muted,
                                  ),
                                ),
                                const Spacer(),
                                if (item.lastPositionMs > 1000)
                                  Text(
                                    '续播 ${_formatDuration(item.lastPositionMs)}',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: LColors.mint,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 7),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(99),
                              child: LinearProgressIndicator(
                                value: item.lastPositionMs > 1000
                                    ? progress
                                    : 0,
                                minHeight: 3,
                                backgroundColor: const Color(0x14FFFFFF),
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  isCurrent ? LColors.accent : LColors.mint,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _formatDuration(int ms) {
    final total = ms ~/ 1000;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    String two(int n) => n.toString().padLeft(2, '0');
    return h > 0 ? '${two(h)}:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }
}

class _CardActionButton extends StatelessWidget {
  const _CardActionButton({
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
        color: const Color(0x8A0A0C10),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: SystemMouseCursors.click,
          onTap: onTap,
          child: SizedBox(
            width: 28,
            height: 28,
            child: Icon(icon, size: 15, color: const Color(0xCCFFFFFF)),
          ),
        ),
      ),
    );
  }
}

class _PosterBadge extends StatelessWidget {
  const _PosterBadge({required this.label, this.accent, this.minWidth = 0});

  final String label;
  final Color? accent;
  final double minWidth;

  @override
  Widget build(BuildContext context) {
    final color = accent ?? const Color(0xF5FFFFFF);
    return Container(
      constraints: BoxConstraints(minWidth: minWidth),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xA30A0C10),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (accent != null) ...[
            Container(
              width: 4,
              height: 4,
              decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
            ),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.3,
              color: color.withValues(alpha: 0.95),
            ),
          ),
        ],
      ),
    );
  }
}

class _LibraryEmpty extends StatelessWidget {
  const _LibraryEmpty({required this.controller});

  final LumareelController controller;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: LColors.accentSoft,
              shape: BoxShape.circle,
              border: Border.all(color: LColors.accent.withValues(alpha: 0.18)),
            ),
            child: const Icon(
              Icons.video_library_outlined,
              color: LColors.accent,
              size: 28,
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            '媒体库还是空的',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          const Text(
            '打开本地视频后，会记住播放进度、字幕和列表位置。',
            style: TextStyle(fontSize: 13, color: LColors.muted),
          ),
          const SizedBox(height: 18),
          LButton(
            label: '打开本地视频',
            icon: Icons.folder_open_rounded,
            kind: LButtonKind.primary,
            height: 40,
            onTap: controller.openFilePicker,
          ),
          const SizedBox(height: 10),
          const Text(
            '支持按标题搜索，以及按字幕状态、观看进度与时长筛选',
            style: TextStyle(fontSize: 12, color: LColors.muted2),
          ),
        ],
      ),
    );
  }
}
