/// A user-created timestamp marker on a local media item.
class Bookmark {
  const Bookmark({
    required this.id,
    required this.mediaPath,
    required this.timeMs,
    required this.note,
    required this.createdAt,
  });

  final String id;
  final String mediaPath;
  final int timeMs;
  final String note;
  final int createdAt;

  Bookmark copyWith({int? timeMs, String? note}) => Bookmark(
    id: id,
    mediaPath: mediaPath,
    timeMs: timeMs ?? this.timeMs,
    note: note ?? this.note,
    createdAt: createdAt,
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'media_path': mediaPath,
    'time_ms': timeMs,
    'note': note,
    'created_at': createdAt,
  };

  factory Bookmark.fromMap(Map<String, dynamic> map) => Bookmark(
    id: map['id'] as String,
    mediaPath: map['media_path'] as String,
    timeMs: (map['time_ms'] as int?) ?? 0,
    note: (map['note'] as String?) ?? '',
    createdAt: (map['created_at'] as int?) ?? 0,
  );
}
