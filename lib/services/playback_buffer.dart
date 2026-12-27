import '../models/download_task.dart';
import '../models/media_item.dart';

/// Fraction of the current timeline that is already available on disk.
///
///  * A normal local video is fully downloaded, so the whole unplayed track is
///    shown as "downloaded" (grey).
///  * While watching a growing download, the byte progress of its active task
///    is used.
///  * For a remote stream, mpv's demuxer cache end ([buffered]) is used when
///    available; the rest of the track stays the regular unloaded color.
double downloadedRatioFor({
  required MediaItem? media,
  required DownloadTask? partialDownload,
  required Duration buffered,
  required Duration duration,
}) {
  final totalMs = duration.inMilliseconds;
  if (media == null || totalMs <= 0) return 0;
  if (!media.isRemote) {
    if (!media.transient) return 1;
    final progress = partialDownload?.progress;
    if (progress == null) return 0;
    return progress.clamp(0.0, 1.0).toDouble();
  }
  final bufferedMs = buffered.inMilliseconds;
  if (bufferedMs <= 0) return 0;
  return (bufferedMs / totalMs).clamp(0.0, 1.0).toDouble();
}
