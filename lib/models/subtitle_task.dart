enum SubtitleStage {
  queued,
  extracting,
  transcribing,
  /// Recognition is finished (original SRT written) and the task is waiting
  /// for the translation worker. Another task may be transcribing meanwhile.
  waitingTranslation,
  translating,
  exporting,
  completed,
  failed,
}

class SubtitleTask {
  SubtitleTask({
    required this.id,
    required this.mediaPath,
    required this.title,
    required this.targetLanguage,
    required this.useTranslation,
    this.stage = SubtitleStage.queued,
    this.progress = 0,
    this.error,
    this.originalPath,
    this.translatedPath,
    this.dualPath,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String mediaPath;
  final String title;
  String targetLanguage;
  bool useTranslation;
  SubtitleStage stage;
  double progress;
  String? error;
  String? originalPath;
  String? translatedPath;
  String? dualPath;
  final int createdAt;
  int updatedAt;

  bool get isRunning => stage != SubtitleStage.queued && stage != SubtitleStage.completed && stage != SubtitleStage.failed;
  bool get isCompleted => stage == SubtitleStage.completed;
  bool get isFailed => stage == SubtitleStage.failed;

  Map<String, dynamic> toMap() => {
        'id': id,
        'media_path': mediaPath,
        'title': title,
        'target_language': targetLanguage,
        'use_translation': useTranslation ? 1 : 0,
        'stage': stage.name,
        'progress': progress,
        'error': error,
        'original_path': originalPath,
        'translated_path': translatedPath,
        'dual_path': dualPath,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  factory SubtitleTask.fromMap(Map<String, dynamic> map) {
    SubtitleStage parseStage(String? value) {
      for (final stage in SubtitleStage.values) {
        if (stage.name == value) return stage;
      }
      return SubtitleStage.queued;
    }

    return SubtitleTask(
      id: map['id'] as String,
      mediaPath: map['media_path'] as String? ?? '',
      title: map['title'] as String? ?? '未命名任务',
      targetLanguage: map['target_language'] as String? ?? '简体中文',
      useTranslation: (map['use_translation'] as int? ?? 0) == 1,
      stage: parseStage(map['stage'] as String?),
      progress: ((map['progress'] as num?) ?? 0).toDouble(),
      error: map['error'] as String?,
      originalPath: map['original_path'] as String?,
      translatedPath: map['translated_path'] as String?,
      dualPath: map['dual_path'] as String?,
      createdAt: (map['created_at'] as int?) ?? 0,
      updatedAt: (map['updated_at'] as int?) ?? 0,
    );
  }
}
