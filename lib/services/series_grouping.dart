import 'dart:math' as math;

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
