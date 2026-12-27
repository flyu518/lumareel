import 'package:path/path.dart' as p;

class SeriesGuess {
  const SeriesGuess({
    required this.title,
    required this.season,
    required this.episode,
  });

  final String title;
  final int season;
  final int episode;

  String get key => title.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Recognises common episode markers in local filenames:
///   Show.S01E03.1080p.mp4 / Show - S2E4.mkv
///   某剧 第3集.mp4 / 某剧 第03话.mp4
///   Show EP03.mp4 / Show E03.mp4 / Episode 3.mp4
///
/// Returns null for ordinary single-video filenames, to avoid false grouping.
SeriesGuess? parseSeriesFromFilename(String filePath) {
  final base = p.basenameWithoutExtension(filePath);
  if (base.trim().isEmpty) return null;

  var season = 1;
  int? episode;
  String? titlePart;

  // S01E02 / S1E2 / S01.E02
  final sxe = RegExp(r'[Ss](\d{1,2})[\s._-]*[Ee](\d{1,3})').firstMatch(base);
  if (sxe != null) {
    season = int.parse(sxe.group(1)!);
    episode = int.parse(sxe.group(2)!);
    titlePart = base.substring(0, sxe.start);
  } else {
    // 第3集 / 第 03 话
    final cn = RegExp(r'第\s*(\d{1,4})\s*[集话話]').firstMatch(base);
    if (cn != null) {
      episode = int.parse(cn.group(1)!);
      titlePart = base.substring(0, cn.start);
    } else {
      // EP03 / E03 / Episode 3 (avoid matching ordinary words like "Movie")
      final ep = RegExp(r'(?:^|[\s._\-\(\[（【])(?:[Ee][Pp]?|[Ee]pisode)\s*[._\-]?\s*(\d{1,4})(?=$|[\s._\-\)\]）】])').firstMatch(base);
      if (ep != null) {
        episode = int.parse(ep.group(1)!);
        titlePart = base.substring(0, ep.start);
      }
    }
  }

  if (episode == null || episode <= 0) return null;

  var title = (titlePart ?? '')
      .replaceAll(RegExp(r'[._]+'), ' ')
      .replaceAll(RegExp(r'[\[\(（【][^\]\)）】]*[\]\)）】]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  title = title.replaceAll(RegExp(r'[\-–—:：·•\s]+$'), '').trim();
  if (title.isEmpty) title = '未命名剧集';
  return SeriesGuess(title: title, season: season, episode: episode);
}
