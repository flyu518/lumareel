enum DownloadStatus { queued, downloading, paused, completed, failed, canceled }

class DownloadTask {
  DownloadTask({
    required this.id,
    required this.url,
    required this.title,
    required this.formatSelector,
    required this.formatLabel,
    this.outputPath,
    this.error,
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.speedBytes = 0,
    this.etaSeconds,
    this.progress = 0,
    this.status = DownloadStatus.queued,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String url;
  final String title;
  final String formatSelector;
  final String formatLabel;
  String? outputPath;
  String? error;
  int downloadedBytes;
  int totalBytes;
  double speedBytes;
  int? etaSeconds;
  double progress;
  DownloadStatus status;
  final int createdAt;
  int updatedAt;

  bool get isActive => status == DownloadStatus.downloading;
  bool get canPlay => status == DownloadStatus.completed && outputPath != null;

  Map<String, dynamic> toMap() => {
        'id': id,
        'url': url,
        'title': title,
        'format_selector': formatSelector,
        'format_label': formatLabel,
        'output_path': outputPath,
        'error': error,
        'downloaded_bytes': downloadedBytes,
        'total_bytes': totalBytes,
        'speed': speedBytes,
        'eta': etaSeconds,
        'progress': progress,
        'status': status.name,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  factory DownloadTask.fromMap(Map<String, dynamic> map) {
    DownloadStatus parseStatus(String? value) {
      for (final status in DownloadStatus.values) {
        if (status.name == value) return status;
      }
      return DownloadStatus.queued;
    }

    return DownloadTask(
      id: map['id'] as String,
      url: map['url'] as String? ?? '',
      title: map['title'] as String? ?? '未命名下载',
      formatSelector: map['format_selector'] as String? ?? 'best',
      formatLabel: map['format_label'] as String? ?? '',
      outputPath: map['output_path'] as String?,
      error: map['error'] as String?,
      downloadedBytes: (map['downloaded_bytes'] as int?) ?? 0,
      totalBytes: (map['total_bytes'] as int?) ?? 0,
      speedBytes: ((map['speed'] as num?) ?? 0).toDouble(),
      etaSeconds: map['eta'] as int?,
      progress: ((map['progress'] as num?) ?? 0).toDouble(),
      status: parseStatus(map['status'] as String?),
      createdAt: (map['created_at'] as int?) ?? 0,
      updatedAt: (map['updated_at'] as int?) ?? 0,
    );
  }
}
