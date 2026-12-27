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
  r'^(.*?)\s*(?:[·•\-–—]\s*)?第\s*(\d+)\s*[集话話]\s*$',
);

EpisodeTitleParts? parseEpisodeTitle(String title) {
  final trimmed = title.trim();
  if (trimmed.isEmpty) return null;
  final match = _episodeTitlePattern.firstMatch(trimmed);
  if (match == null) return null;
  final base = (match.group(1) ?? '').trim();
  final number = int.tryParse(match.group(2) ?? '');
  if (base.isEmpty || number == null || number <= 0) return null;
  return EpisodeTitleParts(seriesTitle: base, episodeNumber: number);
}
