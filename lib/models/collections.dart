import 'media_item.dart';

/// A user-created video list. A media item can belong to many lists; order is
/// preserved via [paths].
class VideoList {
  VideoList({
    required this.id,
    required this.title,
    this.description = '',
    required this.createdAt,
    required this.updatedAt,
    List<String>? paths,
  }) : paths = paths ?? <String>[];

  final String id;
  String title;
  String description;
  final int createdAt;
  int updatedAt;
  final List<String> paths;

  int get count => paths.length;

  VideoList copyWith({String? title, String? description, int? updatedAt, List<String>? paths}) {
    return VideoList(
      id: id,
      title: title ?? this.title,
      description: description ?? this.description,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      paths: paths ?? this.paths,
    );
  }
}

/// A series is derived from media items whose filenames carry an episode
/// marker (S01E02 / 第3集 / EP03). Episodes are always ordered by season/episode.
class Series {
  Series({
    required this.id,
    required this.title,
    this.coverVariant = 0,
    required this.createdAt,
    List<MediaItem>? episodes,
  }) : episodes = episodes ?? <MediaItem>[];

  final String id;
  String title;
  final int coverVariant;
  final int createdAt;
  final List<MediaItem> episodes;

  int get episodeCount => episodes.length;

  MediaItem? get firstEpisode => episodes.isEmpty ? null : episodes.first;

  int get watchedCount => episodes.where((episode) => episode.lastPositionMs > 1000).length;

  double get progress => episodes.isEmpty ? 0 : episodes.map((episode) => episode.progress).reduce((a, b) => a + b) / episodes.length;
}
