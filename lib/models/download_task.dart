enum DownloadStatus { queued, downloading, paused, completed, failed, canceled }

class DownloadTask {
  DownloadTask({
    required this.id,
    required this.url,
    required this.title,
    required this.formatSelector,
    required this.formatLabel,
    this.ext = 'mp4',
    this.partialPath,
    this.fileBase,
    this.resolvedUrl,
    this.resolvePage = false,
    this.resolvedAtMs = 0,
    this.watchable = false,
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
  String title;
  final String formatSelector;
  final String formatLabel;
  /// Expected container extension of the download (e.g. `mp4`).
  final String ext;
  /// Growing output file for a single-file download, used for watch-while-
  /// downloading. Cleared when the task completes or is cancelled.
  String? partialPath;
  /// Base filename chosen when the download started. Kept stable across
  /// pause/resume so yt-dlp can continue writing the same file.
  String? fileBase;
  /// Direct stream URL resolved from a webpage template (e.g. an HLS manifest)
  /// that yt-dlp cannot extract by itself. Signed URLs are refreshed from the
  /// original [url] when they are stale.
  String? resolvedUrl;
  /// True for batch webpage-episode tasks: the download worker resolves the
  /// webpage URL to a stream URL right before starting this task.
  final bool resolvePage;
  /// In-memory timestamp of when [resolvedUrl] was last known to be fresh
  /// (0 after an app restart). A fresh URL can be reused without fetching the
  /// webpage again, which avoids disturbing the currently playing video.
  int resolvedAtMs;
  /// Whether the chosen format is a single progressive file that can be
  /// played while it is still downloading.
  bool watchable;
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
        'ext': ext,
        'partial_path': partialPath,
        'file_base': fileBase,
        'resolved_url': resolvedUrl,
        'resolve_page': resolvePage ? 1 : 0,
        'watchable': watchable ? 1 : 0,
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
      ext: map['ext'] as String? ?? 'mp4',
      partialPath: map['partial_path'] as String?,
      fileBase: map['file_base'] as String?,
      resolvedUrl: map['resolved_url'] as String?,
      resolvePage: ((map['resolve_page'] as int?) ?? 0) != 0,
      watchable: ((map['watchable'] as int?) ?? 0) != 0,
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
