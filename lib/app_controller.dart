import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart' hide SubtitleTrack;
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path/path.dart' as p;

import 'models/media_item.dart';
import 'models/subtitle_cue.dart';
import 'services/library_store.dart';
import 'services/subtitle_parser.dart';

enum AppSection { player, library, lists, downloads, studio, settings }

/// Application state & playback controller for the first vertical slice.
///
/// Playback is owned here (not by a page widget) so future pages can share the
/// same session. Local persistence currently uses [LibraryStore]; the public
/// API is intentionally independent of the storage backend.
class LumareelController extends ChangeNotifier {
  LumareelController({LibraryStore? store}) : _store = store ?? LibraryStore();

  final LibraryStore _store;

  final Player player = Player();
  late final VideoController videoController = VideoController(player);

  final List<MediaItem> _library = [];
  final List<SubtitleCue> _cues = [];

  AppSection section = AppSection.player;
  MediaItem? current;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  bool playing = false;
  bool loading = false;
  bool subtitlesEnabled = true;
  double volume = 1.0;
  double speed = 1.0;
  String? subtitleName;
  String? subtitlePath;
  String? error;
  String? notice;

  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration>? _durationSub;
  StreamSubscription<bool>? _playingSub;
  StreamSubscription<bool>? _completedSub;
  StreamSubscription<bool>? _bufferingSub;
  StreamSubscription<String>? _errorSub;

  bool _disposed = false;
  bool _resumed = false;
  int _pendingResumeMs = 0;
  DateTime _lastSavedAt = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _noticeTimer;

  List<MediaItem> get libraryItems {
    final items = List<MediaItem>.of(_library);
    items.sort((a, b) {
      final played = b.lastPlayedAt.compareTo(a.lastPlayedAt);
      if (played != 0) return played;
      return b.addedAt.compareTo(a.addedAt);
    });
    return items;
  }

  List<SubtitleCue> get cues => List.unmodifiable(_cues);
  bool get hasMedia => current != null;
  bool get hasSubtitles => _cues.isNotEmpty;
  bool get hasError => error != null && error!.isNotEmpty;

  double get progress {
    if (duration.inMilliseconds <= 0) return 0;
    return (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
  }

  /// The cue visible at the current playback position, or null.
  SubtitleCue? get activeCue {
    if (!subtitlesEnabled || _cues.isEmpty) return null;
    final ms = position.inMilliseconds;
    // Cues are sorted by start time; linear scan is cheap for typical SRT files
    // and avoids maintaining a second index while seeking.
    for (final cue in _cues) {
      if (ms < cue.startMs) return null;
      if (ms <= cue.endMs) return cue;
    }
    return null;
  }

  Future<void> init() async {
    final saved = await _store.loadLibrary();
    _library
      ..clear()
      ..addAll(saved.where((item) => item.path.isNotEmpty));

    final settings = await _store.loadSettings();
    volume = ((settings['volume'] as num?)?.toDouble() ?? 1.0).clamp(0.0, 1.0);
    speed = ((settings['speed'] as num?)?.toDouble() ?? 1.0).clamp(0.25, 3.0);
    subtitlesEnabled = settings['subtitles'] as bool? ?? true;

    _bindStreams();
    try {
      await player.setVolume(volume);
      await player.setRate(speed);
    } catch (_) {
      // The player may not be ready yet; these are re-applied on open failure.
    }

    // Re-open the most recently played existing file, paused at its last
    // position. This is the "restart and continue" behaviour in the plan.
    final existing = _library.where((item) => File(item.path).existsSync()).toList()
      ..sort((a, b) => b.lastPlayedAt.compareTo(a.lastPlayedAt));
    if (existing.isNotEmpty) {
      await _openMedia(existing.first, autoplay: false, switchSection: false);
    }
    _notify();
  }

  void _bindStreams() {
    _positionSub = player.stream.position.listen((value) {
      position = value;
      final media = current;
      if (media != null) {
        final total = duration.inMilliseconds > 0 ? duration.inMilliseconds : media.durationMs;
        if (value.inMilliseconds > 0 && (total == 0 || value.inMilliseconds < total - 400)) {
          media.lastPositionMs = value.inMilliseconds;
        }
        if (DateTime.now().difference(_lastSavedAt) > const Duration(seconds: 3)) {
          _lastSavedAt = DateTime.now();
          unawaited(_persistLibrary());
        }
      }
      _notify();
    });

    _durationSub = player.stream.duration.listen((value) {
      if (value.inMilliseconds > 0) {
        duration = value;
        current?.durationMs = value.inMilliseconds;
        if (!_resumed && _pendingResumeMs > 0) {
          _resumed = true;
          final target = math.min(_pendingResumeMs, math.max(0, value.inMilliseconds - 1200));
          if (target > 1000) {
            unawaited(player.seek(Duration(milliseconds: target)));
          }
        }
      }
      _notify();
    });

    _playingSub = player.stream.playing.listen((value) {
      playing = value;
      final media = current;
      if (media != null) {
        media.lastPlayedAt = DateTime.now().millisecondsSinceEpoch;
        if (!value) {
          _syncCurrentPosition();
          unawaited(_persistLibrary());
        }
      }
      _notify();
    });

    _completedSub = player.stream.completed.listen((completed) {
      if (completed && current != null) {
        current!.lastPositionMs = 0;
        position = duration;
        unawaited(_persistLibrary());
        _notify();
      }
    });

    _bufferingSub = player.stream.buffering.listen((value) {
      if (loading == value) return;
      // Keep loading true until the first actual duration arrives; buffering is
      // surfaced separately by the UI when needed in a later milestone.
      _notify();
    });

    _errorSub = player.stream.error.listen((message) {
      if (message.trim().isEmpty) return;
      error = '播放出错：$message';
      loading = false;
      _notify();
    });
  }

  Future<void> _openMedia(MediaItem item, {required bool autoplay, bool switchSection = true}) async {
    if (current != null) _syncCurrentPosition();

    current = item;
    position = Duration.zero;
    duration = Duration(milliseconds: item.durationMs);
    playing = false;
    loading = true;
    error = null;
    notice = null;
    _cues.clear();
    subtitleName = null;
    subtitlePath = null;
    _pendingResumeMs = item.lastPositionMs > 0 ? item.lastPositionMs : 0;
    _resumed = _pendingResumeMs <= 0;
    if (switchSection) section = AppSection.player;
    _notify();

    if (!await File(item.path).exists()) {
      loading = false;
      error = '找不到文件：${item.path}';
      _notify();
      return;
    }

    try {
      await player.open(Media(item.path), play: autoplay);
      await _loadSubtitleFor(item);
      _lastSavedAt = DateTime.now();
      await _persistLibrary();
      // duration will arrive asynchronously via the stream.
      loading = false;
      _notify();
    } catch (exception) {
      loading = false;
      error = '无法打开视频：$exception';
      _notify();
    }
  }

  Future<void> openPath(String path, {bool autoplay = true}) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final existing = _library.where((item) => p.equals(item.path, path)).toList();
    final MediaItem item;
    if (existing.isNotEmpty) {
      item = existing.first;
      item.lastPlayedAt = now;
    } else {
      item = MediaItem(
        path: path,
        title: MediaItem.titleFromPath(path),
        lastPlayedAt: now,
      );
      _library.insert(0, item);
    }
    await _openMedia(item, autoplay: autoplay);
  }

  Future<void> openFilePicker() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: '视频文件',
          extensions: ['mp4', 'mkv', 'webm', 'mov', 'm4v', 'avi', 'ts', 'flv', 'wmv'],
        ),
      ],
      confirmButtonText: '打开视频',
    );
    if (file == null) return;
    await openPath(file.path);
  }

  Future<void> _loadSubtitleFor(MediaItem item) async {
    SubtitleTrack? track;
    if (item.subtitlePath != null && await File(item.subtitlePath!).exists()) {
      track = await loadSubtitleFile(item.subtitlePath!);
    }
    track ??= await findSidecarSubtitle(item.path);
    if (track != null) {
      _cues
        ..clear()
        ..addAll(track.cues);
      subtitleName = track.name;
      subtitlePath = track.path;
      item.subtitlePath = track.path;
    } else {
      _cues.clear();
      subtitleName = null;
      subtitlePath = null;
    }
    _notify();
  }

  Future<void> importSubtitle() async {
    if (current == null) {
      _setNotice('先打开一个视频，再导入字幕');
      return;
    }
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'SRT 字幕', extensions: ['srt']),
      ],
      confirmButtonText: '加载字幕',
    );
    if (file == null) return;
    final track = await loadSubtitleFile(file.path);
    if (track == null) {
      error = '字幕无法解析：${p.basename(file.path)}。目前支持 SRT。';
      _notify();
      return;
    }
    _cues
      ..clear()
      ..addAll(track.cues);
    subtitleName = track.name;
    subtitlePath = track.path;
    current!.subtitlePath = track.path;
    subtitlesEnabled = true;
    error = null;
    await _persistLibrary();
    _setNotice('已加载字幕：${track.name}');
  }

  Future<void> togglePlay() async {
    if (current == null) {
      await openFilePicker();
      return;
    }
    if (playing) {
      await player.pause();
    } else {
      if (duration.inMilliseconds > 0 && position.inMilliseconds >= duration.inMilliseconds - 300) {
        await player.seek(Duration.zero);
      }
      await player.play();
    }
  }

  Future<void> pause() async {
    if (playing) await player.pause();
  }

  Future<void> seekTo(Duration target) async {
    if (current == null) return;
    final maxMs = duration.inMilliseconds;
    final ms = target.inMilliseconds.clamp(0, maxMs > 0 ? maxMs : target.inMilliseconds).toInt();
    final safe = Duration(milliseconds: math.max(0, ms));
    position = safe;
    await player.seek(safe);
    _notify();
  }

  Future<void> seekToFraction(double fraction) async {
    final total = duration.inMilliseconds;
    if (total <= 0) return;
    await seekTo(Duration(milliseconds: (total * fraction.clamp(0.0, 1.0)).round()));
  }

  Future<void> seekBy(int seconds) async {
    await seekTo(position + Duration(seconds: seconds));
  }

  Future<void> seekToCue(SubtitleCue cue) async {
    await seekTo(Duration(milliseconds: cue.startMs + 50));
  }

  Future<void> toggleMute() async {
    if (volume > 0.001) {
      await setVolume(0);
    } else {
      await setVolume(1);
    }
  }

  Future<void> setVolume(double value) async {
    volume = value.clamp(0.0, 1.0);
    await player.setVolume(volume);
    await _saveSettings();
    _notify();
  }

  Future<void> cycleSpeed() async {
    const speeds = [0.75, 1.0, 1.25, 1.5, 2.0];
    final index = speeds.indexOf(speed);
    speed = speeds[(index + 1) % speeds.length];
    await player.setRate(speed);
    await _saveSettings();
    _setNotice('播放速度：${speed}x');
  }

  void toggleSubtitles() {
    subtitlesEnabled = !subtitlesEnabled;
    unawaited(_saveSettings());
    _notify();
  }

  void setSection(AppSection value) {
    if (section == value) return;
    section = value;
    _notify();
  }

  Future<void> removeFromLibrary(MediaItem item) async {
    if (current?.path == item.path) {
      await player.stop();
      current = null;
      _cues.clear();
      subtitleName = null;
      subtitlePath = null;
      position = Duration.zero;
      duration = Duration.zero;
      playing = false;
      loading = false;
    }
    _library.removeWhere((entry) => entry.path == item.path);
    await _persistLibrary();
    _notify();
  }

  Future<void> clearError() async {
    error = null;
    _notify();
  }

  void _setNotice(String message) {
    notice = message;
    _noticeTimer?.cancel();
    _noticeTimer = Timer(const Duration(milliseconds: 3200), () {
      notice = null;
      _notify();
    });
    _notify();
  }

  void _syncCurrentPosition() {
    final media = current;
    if (media == null) return;
    final total = duration.inMilliseconds > 0 ? duration.inMilliseconds : media.durationMs;
    if (position.inMilliseconds > 0 && (total == 0 || position.inMilliseconds < total - 400)) {
      media.lastPositionMs = position.inMilliseconds;
    }
  }

  Future<void> _persistLibrary() async {
    _syncCurrentPosition();
    await _store.saveLibrary(_library);
  }

  Future<void> _saveSettings() async {
    await _store.saveSettings({
      'volume': volume,
      'speed': speed,
      'subtitles': subtitlesEnabled,
    });
  }

  /// Called before closing the window so the latest position is not lost.
  Future<void> flush() async {
    _syncCurrentPosition();
    await _persistLibrary();
    await _saveSettings();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _noticeTimer?.cancel();
    _positionSub?.cancel();
    _durationSub?.cancel();
    _playingSub?.cancel();
    _completedSub?.cancel();
    _bufferingSub?.cancel();
    _errorSub?.cancel();
    unawaited(player.dispose());
    super.dispose();
  }
}
