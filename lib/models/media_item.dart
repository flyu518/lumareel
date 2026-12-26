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
  })  : lastPlayedAt = lastPlayedAt ?? 0,
        addedAt = addedAt ?? DateTime.now().millisecondsSinceEpoch;

  final String path;
  String title;
  int durationMs;
  int lastPositionMs;
  int lastPlayedAt;
  final int addedAt;
  String? subtitlePath;

  String get fileName => p.basename(path);

  double get progress {
    if (durationMs <= 0) return 0;
    return (lastPositionMs / durationMs).clamp(0.0, 1.0);
  }

  bool get hasStarted => lastPositionMs > 1000;

  MediaItem copyWith({
    String? title,
    int? durationMs,
    int? lastPositionMs,
    int? lastPlayedAt,
    String? subtitlePath,
  }) {
    return MediaItem(
      path: path,
      title: title ?? this.title,
      durationMs: durationMs ?? this.durationMs,
      lastPositionMs: lastPositionMs ?? this.lastPositionMs,
      lastPlayedAt: lastPlayedAt ?? this.lastPlayedAt,
      addedAt: addedAt,
      subtitlePath: subtitlePath ?? this.subtitlePath,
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
    );
  }

  static String titleFromPath(String path) {
    final base = p.basenameWithoutExtension(path).replaceAll(RegExp(r'[_.]+'), ' ').trim();
    return base.isEmpty ? '未命名视频' : base;
  }
}
