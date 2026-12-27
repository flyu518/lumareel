import 'dart:math' as math;

import '../models/collections.dart';
import '../models/media_item.dart';

/// Parsed series name and episode number from titles generated for imported
/// remote episodes / batch downloads, e.g. `示例剧 · 第2集` or `示例剧 第2话`.
class EpisodeTitleParts {
  const EpisodeTitleParts({
    required this.seriesTitle,
    required this.episodeNumber,
  });

  final String seriesTitle;
  final int episodeNumber;
}

final RegExp _episodeTitlePattern = RegExp(
  r'^(.*?)\s*(?:[·•\-–—]\s*)?第\s*(\d+)\s*[集话話]',
);

EpisodeTitleParts? parseEpisodeTitle(String title) {
  final trimmed = title.trim();
  if (trimmed.isEmpty) return null;
  final match = _episodeTitlePattern.firstMatch(trimmed);
  if (match == null) return null;
  final base = (match.group(1) ?? '')
      .trim()
      .replaceAll(RegExp(r'[·•\-–—:：\s]+$'), '')
      .trim();
  final number = int.tryParse(match.group(2) ?? '');
  if (base.isEmpty || number == null || number <= 0) return null;
  return EpisodeTitleParts(seriesTitle: base, episodeNumber: number);
}

/// Returns episode numbers absent between the smallest and largest available
/// positive numbers (for example `[1, 2, 4]` → `[3]`). Non-positive values and
/// empty input are ignored.
List<int> missingEpisodeNumbers(Iterable<int> episodeNumbers) {
  final values = episodeNumbers.where((number) => number > 0).toSet();
  if (values.isEmpty) return const [];
  final first = values.reduce(math.min);
  final last = values.reduce(math.max);
  return [
    for (var number = first; number <= last; number++)
      if (!values.contains(number)) number,
  ];
}

/// A single row in a grouped video list: either a standalone media item or a
/// collapsed series/imported-list group with its episodes.
class MediaSeriesEntry {
  const MediaSeriesEntry.item(this.item)
      : key = null,
        title = null,
        items = const [];

  const MediaSeriesEntry.group({
    required this.key,
    required this.title,
    required this.items,
  }) : item = null;

  final String? key;
  final MediaItem? item;
  final String? title;
  final List<MediaItem> items;
}

/// Shared grouping key used by the media library and the player's right-side
/// playlist. Priority: manual series assignment, imported remote list, then a
/// series title parsed from `剧名 · 第N集`-style titles.
String? mediaSeriesGroupKey(
  MediaItem item, {
  required List<Series> seriesList,
  required List<VideoList> videoLists,
}) {
  if (item.seriesId != null) {
    for (final series in seriesList) {
      if (series.id == item.seriesId) return 'series:${series.id}';
    }
  }
  for (final list in videoLists) {
    if (!list.description.startsWith('网页解析导入')) continue;
    if (list.paths.contains(item.path)) return 'import:${list.id}';
  }
  final parts = parseEpisodeTitle(item.title);
  return parts == null ? null : 'title:${parts.seriesTitle}';
}

String mediaSeriesGroupTitle(
  String key,
  MediaItem fallback, {
  required List<Series> seriesList,
  required List<VideoList> videoLists,
}) {
  if (key.startsWith('series:')) {
    final id = key.substring('series:'.length);
    for (final series in seriesList) {
      if (series.id != id) continue;
      final title = series.title
          .trim()
          .replaceAll(RegExp(r'[·•\-–—:：\s]+$'), '')
          .trim();
      if (title.isNotEmpty) return title;
    }
  }
  if (key.startsWith('import:')) {
    final id = key.substring('import:'.length);
    for (final list in videoLists) {
      if (list.id != id) continue;
      final title = list.title.trim();
      if (title.isNotEmpty) return title;
    }
  }
  return parseEpisodeTitle(fallback.title)?.seriesTitle ?? fallback.title;
}

bool hasGroupableMediaSeries(
  List<MediaItem> source, {
  required List<Series> seriesList,
  required List<VideoList> videoLists,
}) {
  final counts = <String, int>{};
  for (final item in source) {
    final key = mediaSeriesGroupKey(
      item,
      seriesList: seriesList,
      videoLists: videoLists,
    );
    if (key != null) counts[key] = (counts[key] ?? 0) + 1;
  }
  return counts.values.any((count) => count > 1);
}

/// Groups [source] by the shared series rules. Groups with only one item stay
/// as standalone rows, matching the media library and downloads behavior.
/// [sortEpisodes] is true for the library and false for the player queue so
/// the active playback order is preserved.
List<MediaSeriesEntry> buildGroupedMediaEntries(
  List<MediaItem> source, {
  required List<Series> seriesList,
  required List<VideoList> videoLists,
  bool group = true,
  bool sortEpisodes = true,
}) {
  if (!group) {
    return [for (final item in source) MediaSeriesEntry.item(item)];
  }
  final grouped = <String, List<MediaItem>>{};
  final keys = <String?>[];
  for (final item in source) {
    final key = mediaSeriesGroupKey(
      item,
      seriesList: seriesList,
      videoLists: videoLists,
    );
    keys.add(key);
    if (key != null) grouped.putIfAbsent(key, () => []).add(item);
  }
  final active = grouped.entries
      .where((entry) => entry.value.length > 1)
      .map((entry) => entry.key)
      .toSet();
  if (active.isEmpty) {
    return [for (final item in source) MediaSeriesEntry.item(item)];
  }
  final emitted = <String>{};
  final entries = <MediaSeriesEntry>[];
  for (var index = 0; index < source.length; index++) {
    final item = source[index];
    final key = keys[index];
    if (key != null && active.contains(key)) {
      if (!emitted.add(key)) continue;
      final episodes = List<MediaItem>.of(grouped[key]!);
      if (sortEpisodes) {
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
      }
      entries.add(
        MediaSeriesEntry.group(
          key: key,
          title: mediaSeriesGroupTitle(
            key,
            item,
            seriesList: seriesList,
            videoLists: videoLists,
          ),
          items: episodes,
        ),
      );
    } else {
      entries.add(MediaSeriesEntry.item(item));
    }
  }
  return entries;
}
