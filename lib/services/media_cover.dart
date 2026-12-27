import 'dart:io';
import 'dart:math' as math;

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/media_item.dart';
import 'ytdlp_service.dart';

/// Returns the frame timestamp (rounded into a small cache bucket) to show for
/// an in-progress video, or null when the video is unplayed or finished and
/// should keep its configured cover.
int? progressFrameMsFor(MediaItem item) {
  if (item.isRemote || item.transient) return null;
  if (item.durationMs <= 0) return null;
  final last = item.lastPositionMs;
  if (last <= 1000) return null;
  if (item.progress >= 0.98) return null;
  final bucket = item.durationMs <= 30000 ? 1000 : 5000;
  final bucketed = (last ~/ bucket) * bucket;
  return bucketed.clamp(0, math.max(0, item.durationMs - 100)).toInt();
}

/// Progress frame timestamp a thumbnail should show right now.
///
/// While the current video is playing, its thumbnail stays frozen at
/// [frozenMs] (or keeps the configured cover when [frozenMs] is null). Without
/// this, every progress bucket would extract another frame and the playlist /
/// library thumbnail would keep changing and fading while the user watches.
/// Paused, finished or non-current videos follow [progressFrameMsFor] again;
/// unplayed and finished items return null so their configured cover is shown.
int? displayedProgressFrameMs({
  required MediaItem item,
  required bool isCurrent,
  required bool isPlaying,
  required int? frozenMs,
  bool useProgressFrame = true,
}) {
  if (!useProgressFrame) return null;
  if (isCurrent && isPlaying) return frozenMs;
  return progressFrameMsFor(item);
}

/// Generates and caches real video-frame covers with ffmpeg.
///
/// A media item without [MediaItem.coverMs] uses the middle frame of the
/// video. [MediaItem.coverMs] is only the preferred timestamp: this service
/// always extracts the frame from the actual file so covers stay truthful
/// even if the file is replaced.
class MediaCoverService {
  MediaCoverService._();

  static final Map<String, Future<String?>> _inFlight = {};
  static final Map<String, int> _durationCache = {};

  static int defaultMsFor(MediaItem item) {
    if (item.coverMs != null) return item.coverMs!;
    return item.durationMs > 0 ? item.durationMs ~/ 2 : 0;
  }

  static Future<int?> probeDurationMs(String videoPath) async {
    final cached = _durationCache[videoPath];
    if (cached != null) return cached;
    final ffprobe = await YtDlpService.ffprobePath();
    if (ffprobe == null) return null;
    try {
      final result = await Process.run(ffprobe, [
        '-v',
        'error',
        '-show_entries',
        'format=duration',
        '-of',
        'default=nw=1:nk=1',
        videoPath,
      ]).timeout(const Duration(seconds: 15));
      final value = double.tryParse('${result.stdout}'.trim());
      if (result.exitCode == 0 && value != null && value > 0) {
        final ms = (value * 1000).round();
        _durationCache[videoPath] = ms;
        return ms;
      }
    } catch (_) {}
    return null;
  }

  static Future<String?> coverFor(MediaItem item) async {
    if (item.isRemote || !await File(item.path).exists()) return null;
    final durationMs = await _resolveDuration(item);
    var targetMs = item.coverMs ??
        (durationMs > 0 ? durationMs ~/ 2 : 1000);
    if (durationMs > 0) {
      targetMs = targetMs.clamp(0, math.max(0, durationMs - 100)).toInt();
    }
    if (targetMs < 0) targetMs = 0;
    final support = await getApplicationSupportDirectory();
    final hash = item.path.hashCode.abs();
    final target = p.join(support.path, 'covers', '${hash}_$targetMs.jpg');
    if (await _isUsable(target)) return target;
    final existing = _inFlight[target];
    if (existing != null) return existing;
    final future = _extract(
      videoPath: item.path,
      ms: targetMs,
      target: target,
      width: 640,
    );
    _inFlight[target] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(target);
    }
  }

  /// A larger, non-final frame used by the cover picker preview.
  static Future<String?> previewFor(MediaItem item, int ms) => _frameAt(
        item: item,
        ms: ms,
        prefix: 'picker',
        width: 720,
      );

  /// A frame at the current playback progress, cached separately from the
  /// configured cover and the cover-picker preview.
  static Future<String?> progressFrameFor(MediaItem item, int ms) => _frameAt(
        item: item,
        ms: ms,
        prefix: 'progress',
        width: 640,
      );

  static Future<String?> _frameAt({
    required MediaItem item,
    required int ms,
    required String prefix,
    required int width,
  }) async {
    if (item.isRemote || !await File(item.path).exists()) return null;
    final durationMs = await _resolveDuration(item);
    var targetMs = ms;
    if (durationMs > 0) {
      targetMs = targetMs.clamp(0, math.max(0, durationMs - 100)).toInt();
    }
    if (targetMs < 0) targetMs = 0;
    final support = await getApplicationSupportDirectory();
    final hash = item.path.hashCode.abs();
    final target = p.join(
      support.path,
      'previews',
      '$hash',
      '${prefix}_$targetMs.jpg',
    );
    if (await _isUsable(target)) return target;
    final existing = _inFlight[target];
    if (existing != null) return existing;
    final future = _extract(
      videoPath: item.path,
      ms: targetMs,
      target: target,
      width: width,
    );
    _inFlight[target] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(target);
    }
  }

  static Future<int> _resolveDuration(MediaItem item) async {
    if (item.durationMs > 0) return item.durationMs;
    final probed = await probeDurationMs(item.path);
    if (probed != null && probed > 0) {
      item.durationMs = probed;
      return probed;
    }
    return 0;
  }

  static Future<bool> _isUsable(String path) async {
    final file = File(path);
    return await file.exists() && await file.length() > 0;
  }

  static Future<String?> _extract({
    required String videoPath,
    required int ms,
    required String target,
    required int width,
  }) async {
    final ffmpeg = await YtDlpService.ffmpegPath();
    if (ffmpeg == null) return null;
    try {
      await File(target).parent.create(recursive: true);
      final temp = '$target.tmp.jpg';
      final result = await Process.run(ffmpeg, [
        '-hide_banner',
        '-loglevel',
        'error',
        '-y',
        '-ss',
        (ms / 1000).toStringAsFixed(3),
        '-i',
        videoPath,
        '-frames:v',
        '1',
        '-vf',
        'scale=$width:-2',
        '-q:v',
        '4',
        temp,
      ]).timeout(const Duration(seconds: 30));
      if (result.exitCode == 0 && await _isUsable(temp)) {
        final targetFile = File(target);
        if (await targetFile.exists()) await targetFile.delete();
        await File(temp).rename(target);
        return target;
      }
      final leftover = File(temp);
      if (await leftover.exists()) await leftover.delete();
    } catch (_) {}
    return null;
  }
}
