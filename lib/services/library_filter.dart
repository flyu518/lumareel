import '../models/media_item.dart';

const String libraryFilterAll = 'all';
const List<String> libraryFilterKeys = [
  libraryFilterAll,
  'subtitles',
  'noSubtitles',
  'inProgress',
  'unstarted',
];
const Map<String, String> libraryFilterLabels = {
  libraryFilterAll: '全部',
  'subtitles': '有字幕',
  'noSubtitles': '无字幕',
  'inProgress': '观看中',
  'unstarted': '未开始',
};

const String libraryDurationAll = 'all';
const List<String> libraryDurationFilterKeys = [
  libraryDurationAll,
  'short',
  'medium',
  'long',
];
const Map<String, String> libraryDurationFilterLabels = {
  libraryDurationAll: '全部时长',
  'short': '<10 分钟',
  'medium': '10–60 分钟',
  'long': '>60 分钟',
};

const String librarySortRecentPlayed = 'recentPlayed';
const List<String> librarySortKeys = [
  librarySortRecentPlayed,
  'recentAdded',
  'title',
  'duration',
  'progress',
];
const Map<String, String> librarySortLabels = {
  librarySortRecentPlayed: '最近播放',
  'recentAdded': '最近添加',
  'title': '标题 A–Z',
  'duration': '时长（长→短）',
  'progress': '观看进度',
};

String librarySortLabel(String key) =>
    librarySortLabels[key] ?? librarySortLabels[librarySortRecentPlayed]!;

/// Filters and sorts the media library for the Library page.
///
/// [query] matches title or file name, case-insensitively; multiple
/// whitespace-separated terms must all match. [filter] accepts the values in
/// [libraryFilterKeys], [durationFilter] the values in
/// [libraryDurationFilterKeys] and [sort] the values in [librarySortKeys].
List<MediaItem> filterAndSortLibrary(
  List<MediaItem> items, {
  String query = '',
  String filter = libraryFilterAll,
  String durationFilter = libraryDurationAll,
  String sort = librarySortRecentPlayed,
}) {
  final terms = query
      .trim()
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((term) => term.isNotEmpty)
      .toList();
  final filtered = items.where((item) {
    if (terms.isNotEmpty) {
      final haystack =
          '${item.title.toLowerCase()}\n${item.fileName.toLowerCase()}';
      for (final term in terms) {
        if (!haystack.contains(term)) return false;
      }
    }
    final hasSubtitle =
        item.subtitlePath != null && item.subtitlePath!.trim().isNotEmpty;
    switch (filter) {
      case 'subtitles':
        if (!hasSubtitle) return false;
      case 'noSubtitles':
        if (hasSubtitle) return false;
      case 'inProgress':
        if (item.lastPositionMs <= 1000) return false;
        if (item.durationMs > 0 &&
            item.lastPositionMs >= item.durationMs - 1000) {
          return false;
        }
      case 'unstarted':
        if (item.lastPositionMs > 1000) return false;
    }
    final duration = item.durationMs;
    switch (durationFilter) {
      case 'short':
        if (duration <= 0 || duration >= 10 * 60 * 1000) return false;
      case 'medium':
        if (duration < 10 * 60 * 1000 || duration >= 60 * 60 * 1000) {
          return false;
        }
      case 'long':
        if (duration < 60 * 60 * 1000) return false;
    }
    return true;
  }).toList();

  int byTitle(MediaItem a, MediaItem b) {
    final result = a.title.toLowerCase().compareTo(b.title.toLowerCase());
    if (result != 0) return result;
    final added = b.addedAt.compareTo(a.addedAt);
    if (added != 0) return added;
    return a.path.compareTo(b.path);
  }

  switch (sort) {
    case 'recentAdded':
      filtered.sort((a, b) {
        final result = b.addedAt.compareTo(a.addedAt);
        return result != 0 ? result : byTitle(a, b);
      });
    case 'title':
      filtered.sort(byTitle);
    case 'duration':
      filtered.sort((a, b) {
        final result = b.durationMs.compareTo(a.durationMs);
        return result != 0 ? result : byTitle(a, b);
      });
    case 'progress':
      filtered.sort((a, b) {
        final result = b.progress.compareTo(a.progress);
        if (result != 0) return result;
        final played = b.lastPlayedAt.compareTo(a.lastPlayedAt);
        return played != 0 ? played : byTitle(a, b);
      });
    default:
      filtered.sort((a, b) {
        final result = b.lastPlayedAt.compareTo(a.lastPlayedAt);
        if (result != 0) return result;
        final added = b.addedAt.compareTo(a.addedAt);
        return added != 0 ? added : byTitle(a, b);
      });
  }
  return filtered;
}
