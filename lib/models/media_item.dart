import 'package:path/path.dart' as p;

/// A single local video in the media library.
///
/// The [path] is the stable identity for now. Series and video-list ids will be
/// layered on top of this model in a later milestone.
class MediaItem {
  MediaItem({
    required this.path,
    required this.title,
    this.durationMs = 0,
    this.lastPositionMs = 0,
    int? lastPlayedAt,
    int? addedAt,
    this.subtitlePath,
    this.seriesId,
    this.seasonNumber,
    this.episodeNumber,
    this.coverMs,
    this.sourceUrl,
    this.transient = false,
  })  : lastPlayedAt = lastPlayedAt ?? 0,
        addedAt = addedAt ?? DateTime.now().millisecondsSinceEpoch;

  final String path;
  String title;
  int durationMs;
  int lastPositionMs;
  int lastPlayedAt;
  final int addedAt;
  String? subtitlePath;
  String? seriesId;
  int? seasonNumber;
  int? episodeNumber;
  /// Preferred cover frame in milliseconds. Null means "use the middle frame".
  int? coverMs;
  /// Original webpage / download URL for a local video downloaded from the
  /// network. Null for ordinary local files.
  String? sourceUrl;
  /// Temporary playback item (e.g. a partially downloaded file) that should
  /// never be persisted to the media library.
  bool transient;

  String get fileName => p.basename(path);

  bool get isRemote => path.startsWith('http://') || path.startsWith('https://');

  double get progress {
    if (durationMs <= 0) return 0;
    return (lastPositionMs / durationMs).clamp(0.0, 1.0);
  }

  bool get hasStarted => lastPositionMs > 1000;

  MediaItem copyWith({
    String? path,
    String? title,
    int? durationMs,
    int? lastPositionMs,
    int? lastPlayedAt,
    String? subtitlePath,
    String? seriesId,
    int? seasonNumber,
    int? episodeNumber,
    int? coverMs,
    String? sourceUrl,
    bool clearCover = false,
    bool? transient,
  }) {
    return MediaItem(
      path: path ?? this.path,
      title: title ?? this.title,
      durationMs: durationMs ?? this.durationMs,
      lastPositionMs: lastPositionMs ?? this.lastPositionMs,
      lastPlayedAt: lastPlayedAt ?? this.lastPlayedAt,
      addedAt: addedAt,
      subtitlePath: subtitlePath ?? this.subtitlePath,
      seriesId: seriesId ?? this.seriesId,
      seasonNumber: seasonNumber ?? this.seasonNumber,
      episodeNumber: episodeNumber ?? this.episodeNumber,
      coverMs: clearCover ? null : (coverMs ?? this.coverMs),
      sourceUrl: sourceUrl ?? this.sourceUrl,
      transient: transient ?? this.transient,
    );
  }

  Map<String, dynamic> toJson() => {
        'path': path,
        'title': title,
        'durationMs': durationMs,
        'lastPositionMs': lastPositionMs,
        'lastPlayedAt': lastPlayedAt,
        'addedAt': addedAt,
        'subtitlePath': subtitlePath,
        'seriesId': seriesId,
        'seasonNumber': seasonNumber,
        'episodeNumber': episodeNumber,
        'coverMs': coverMs,
        'sourceUrl': sourceUrl,
      };

  factory MediaItem.fromJson(Map<String, dynamic> json) {
    return MediaItem(
      path: json['path'] as String? ?? '',
      title: json['title'] as String? ?? titleFromPath(json['path'] as String? ?? ''),
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
      lastPositionMs: (json['lastPositionMs'] as num?)?.toInt() ?? 0,
      lastPlayedAt: (json['lastPlayedAt'] as num?)?.toInt() ?? 0,
      addedAt: (json['addedAt'] as num?)?.toInt(),
      subtitlePath: json['subtitlePath'] as String?,
      seriesId: json['seriesId'] as String?,
      seasonNumber: (json['seasonNumber'] as num?)?.toInt(),
      episodeNumber: (json['episodeNumber'] as num?)?.toInt(),
      coverMs: (json['coverMs'] as num?)?.toInt(),
      sourceUrl: json['sourceUrl'] as String?,
    );
  }

  static String titleFromPath(String path) {
    final base = p.basenameWithoutExtension(path).replaceAll(RegExp(r'[_.]+'), ' ').trim();
    return base.isEmpty ? '未命名视频' : base;
  }
}
