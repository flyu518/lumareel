// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:media_kit/media_kit.dart' hide SubtitleTrack;
import 'package:media_kit/media_kit.dart' as mk show SubtitleTrack;
import 'package:media_kit_video/media_kit_video.dart';
import 'package:nativeapi/nativeapi.dart' as nativeapi;
import 'package:nativeapi_flutter/nativeapi_flutter.dart' show RectangleToRect;
import 'package:pasteboard/pasteboard.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:tray_manager/legacy.dart';
import 'package:window_manager/legacy.dart' as wm;

import 'models/collections.dart';
import 'models/audio_track_option.dart';
import 'models/bookmark.dart';
import 'models/download_task.dart';
import 'models/media_item.dart';
import 'models/playback_segments.dart';
import 'models/subtitle_cue.dart';
import 'models/subtitle_task.dart';
import 'services/download_utils.dart';
import 'services/lumareel_database.dart';
import 'services/library_filter.dart';
import 'services/local_translation.dart';
import 'services/local_translation_installer.dart';
import 'services/loop_range.dart';
import 'services/media_cover.dart';
import 'services/mini_window_geometry.dart';
import 'services/playlist_queue.dart';
import 'services/playback_extras.dart';
import 'services/playback_loop_mode.dart';
import 'services/providers.dart';
import 'services/recording.dart';
import 'services/player_gestures.dart';
import 'services/secret_store.dart';
import 'services/series_parser.dart';
import 'services/subtitle_pipeline.dart';
import 'services/subtitle_filter.dart';
import 'services/subtitle_audio.dart';
import 'services/subtitle_layout.dart';
import 'services/subtitle_mode.dart';
import 'services/subtitle_parser.dart';
import 'services/subtitle_profile_store.dart';
import 'services/subtitle_timing.dart';
import 'services/tool_manager.dart';
import 'services/video_tone.dart';
import 'services/web_playback_resolver.dart';
import 'services/ytdlp_service.dart';

enum AppSection { player, library, lists, downloads, studio, settings }

/// Application state, playback controller, library and collection manager.
class LumareelController extends ChangeNotifier with TrayListener {
  LumareelController({LumareelDatabase? database})
    : _db = database ?? LumareelDatabase();

  final LumareelDatabase _db;

  final Player player = Player();
  late final VideoController videoController = VideoController(
    player,
    configuration: const VideoControllerConfiguration(hwdec: 'auto-safe'),
  );

  /// Bumped when the video surface should be reattached (new media or manual
  /// reload) so a stale/black texture is replaced even for the same file.
  int videoSurfaceRevision = 0;

  /// Media path restored during [init] before the first frame. The video
  /// surface reopens it once after mounting; otherwise libmpv can play audio
  /// and advance the timeline while the picture stays black until the media
  /// is opened a second time.
  String? _startupVideoWarmupPath;

  /// Last [videoSurfaceRevision] that had a mounted video host. A new host
  /// mounting under the same revision means only the surface was swapped (for
  /// example normal <-> minimal/fullscreen or mini mode), which also needs a
  /// reopen or libmpv may present a black picture.
  int? _lastVideoSurfaceRevision;

  /// Set when returning to the player for the already-playing remote media.
  /// The remounted video surface must keep the current stream instead of
  /// running the startup/recovery reopen (which used to resolve the page
  /// again and restart buffering).
  bool _skipNextSurfaceRecovery = false;
  bool _surfaceRefreshInFlight = false;

  final List<MediaItem> _library = [];
  final List<SubtitleCue> _cues = [];
  String libraryFilter = libraryFilterAll;
  String libraryDurationFilter = libraryDurationAll;
  String librarySort = librarySortRecentPlayed;
  String libraryQuery = '';
  bool libraryGroupSeries = true;

  List<VideoList> videoLists = [];
  List<Series> allSeries = [];
  List<DownloadTask> downloadTasks = [];
  List<SubtitleTask> subtitleTasks = [];

  /// Episode list discovered for the current remote webpage, shown in the
  /// player side panel instead of the generic library playlist.
  List<WebPlaybackEpisode> remoteEpisodes = const [];
  String? remoteSeriesTitle;

  AppSection section = AppSection.player;
  MediaItem? current;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;

  /// End time of mpv's demuxer cache while streaming; drives the downloaded /
  /// buffered grey segment on the timeline.
  Duration buffered = Duration.zero;
  bool playing = false;
  bool loading = false;
  bool subtitlesEnabled = true;

  /// Three-state loop: off (default) → list loop → single-video repeat → off.
  PlaybackLoopMode loopMode = PlaybackLoopMode.off;

  /// Compatibility getter for older call sites: true only in list-loop mode.
  bool get loopPlaylist => loopMode == PlaybackLoopMode.list;
  bool autoLoadSubtitles = true;
  bool resumePlayback = true;
  bool screenshotWithSubtitles = false;
  bool get shouldShowMinimalModeGuide => !minimalModeGuideSeen;
  double volume = 1.0;
  bool volumeMuted = false;
  double _volumeBeforeMute = 1.0;
  double speed = 1.0;
  double? _speedBeforeHold;
  double _scrollVolumeAccumulator = 0;
  String? subtitleName;
  String? subtitlePath;
  String? error;
  String? notice;

  /// File tied to the current notice (screenshot / saved recording) and the
  /// action label shown next to it. Cleared together with the notice.
  String? noticeFilePath;
  String? noticeFileActionLabel;

  /// Video preselected when entering the Studio from another screen (for
  /// example the subtitle dialog's "生成字幕" button).
  String? studioSelectedPath;
  int _urlResolveDepth = 0;

  /// Label of the persistent top-of-window URL resolving indicator.
  String? resolvingUrlLabel;
  bool get resolvingUrl => _urlResolveDepth > 0;
  double subtitleDelayMs = 0;
  double subtitleFontSize = 26;
  double subtitlePosition = defaultSubtitlePosition;
  bool subtitleOutline = true;
  SubtitleAudioEnhanceMode subtitleAudioEnhanceMode =
      SubtitleAudioEnhanceMode.voice;
  bool longAudioChunkingEnabled = true;
  VideoToneSettings videoToneGlobal = const VideoToneSettings();
  final Map<String, VideoToneSettings> _videoToneByPath = {};
  bool videoToneHdrGuard = true;
  bool currentVideoIsHdr = false;
  int audioDelayMs = 0;
  ReplayGainMode replayGainMode = ReplayGainMode.off;
  List<PlaybackChapter> chapters = const [];
  PlaybackDiagnostics? diagnostics;
  int? firstFrameLatencyMs;
  DateTime? _openStartedAt;
  String? _audioMemoryAppliedForPath;
  final Map<String, AudioTrackMemory> _audioTrackPrefs = {};

  VideoToneSettings? videoToneOverrideFor(String path) =>
      _videoToneByPath[path];

  /// Effective tone for the current video: per-video override if present,
  /// otherwise the global default. With no current media, returns global.
  VideoToneSettings get activeVideoTone {
    final media = current;
    if (media != null) {
      final override = _videoToneByPath[media.path];
      if (override != null) return override;
    }
    return videoToneGlobal;
  }

  bool get currentVideoHasToneOverride =>
      current != null && _videoToneByPath.containsKey(current!.path);

  AudioTrackMemory? audioTrackMemoryFor(String path) => _audioTrackPrefs[path];

  bool get currentAudioTrackRemembered =>
      current != null && _audioTrackPrefs.containsKey(current!.path);

  int get currentChapterIndex =>
      chapterIndexAt(chapters, position.inMilliseconds);

  PlaybackChapter? get currentChapter {
    final index = currentChapterIndex;
    if (index < 0 || index >= chapters.length) return null;
    return chapters[index];
  }

  PlaybackChapter? get nextChapter =>
      nextPlaybackChapter(chapters, position.inMilliseconds);

  PlaybackChapter? get previousChapter =>
      previousPlaybackChapter(chapters, position.inMilliseconds);

  /// Built-in cleanup plus private scene profiles loaded from
  /// `<app support>/subtitle_profiles/*.json`.
  List<SubtitleOptimizationProfile> subtitleProfiles = const [
    subtitleDefaultProfile,
  ];
  List<String> subtitleProfileIssues = const [];

  /// Legacy/primary selector kept in sync with [subtitleProfileIds]. New code
  /// uses the ordered multi-pack list so packs can be stacked.
  String subtitleProfileId = subtitleProfileAutoId;

  /// Ordered enabled optimization packs. Special value [subtitleProfileAutoId]
  /// enables filename auto-matching; all filename matches are stacked in
  /// priority order and any other explicitly enabled packs follow in order.
  List<String> subtitleProfileIds = const [subtitleProfileAutoId];

  bool isSubtitleProfileEnabled(String id) => subtitleProfileIds.contains(id);

  SubtitleOptimizationProfile _subtitleProfileById(String id) {
    for (final profile in subtitleProfiles) {
      if (profile.id == id) return profile;
    }
    return subtitleDefaultProfile;
  }

  /// Resolves the ordered non-builtin optimization packs for [mediaPath].
  /// Auto matching contributes every matching keyword profile (priority
  /// descending, then catalog order); explicit packs follow in selection
  /// order. The always-on built-in cleanup is applied separately by the
  /// subtitle filter and is not repeated here.
  List<SubtitleOptimizationProfile> subtitleProfilesForPath(String mediaPath) {
    final selected = subtitleProfileIds;
    final stack = <SubtitleOptimizationProfile>[];
    final seen = <String>{};
    void add(SubtitleOptimizationProfile profile) {
      if (profile.builtin) return;
      if (seen.add(profile.id)) stack.add(profile);
    }

    if (selected.contains(subtitleProfileAutoId)) {
      for (final profile in matchSubtitleProfilesByFilename(
        subtitleProfiles,
        mediaPath,
      )) {
        add(profile);
      }
    }
    for (final id in selected) {
      if (id == subtitleProfileAutoId) continue;
      add(_subtitleProfileById(id));
    }
    return stack;
  }

  /// Conflict diagnostics from composing the packs selected for [mediaPath].
  List<String> subtitleProfileDiagnosticsForPath(String mediaPath) {
    final diagnostics = <String>[];
    composeSubtitleProfiles(
      subtitleProfilesForPath(mediaPath),
      diagnostics: diagnostics,
    );
    return diagnostics;
  }

  /// Resolves the effective optimization profile for [mediaPath] by composing
  /// all enabled packs; falls back to built-in cleanup when none apply.
  SubtitleOptimizationProfile subtitleProfileForPath(String mediaPath) {
    final stack = subtitleProfilesForPath(mediaPath);
    if (stack.isEmpty) return subtitleDefaultProfile;
    return composeSubtitleProfiles(stack);
  }

  SubtitleOptimizationProfile get activeSubtitleProfile {
    return subtitleProfileForPath(current?.path ?? '');
  }

  /// Video picture dimensions reported by the player (used to keep subtitles
  /// inside the real picture instead of the letterbox bars).
  int? videoWidth;
  int? videoHeight;
  double? get videoAspectRatio {
    final width = videoWidth ?? player.state.width;
    final height = videoHeight ?? player.state.height;
    if (width == null || height == null || width <= 0 || height <= 0) {
      return null;
    }
    return width / height;
  }

  List<Bookmark> bookmarks = [];
  List<AudioTrackOption> audioTracks = [];
  String? selectedAudioTrackId;

  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration>? _durationSub;
  StreamSubscription<bool>? _playingSub;
  StreamSubscription<bool>? _completedSub;
  StreamSubscription<bool>? _bufferingSub;
  StreamSubscription<Duration>? _bufferSub;
  StreamSubscription<String>? _errorSub;
  StreamSubscription<Tracks>? _tracksSub;
  StreamSubscription<Track>? _trackSub;
  StreamSubscription<int?>? _widthSub;
  StreamSubscription<int?>? _heightSub;

  bool _disposed = false;
  bool _resumed = false;
  int _pendingResumeMs = 0;
  DateTime _lastSavedAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastPlayheadTick = DateTime.fromMillisecondsSinceEpoch(0);
  final ValueNotifier<int> playheadTick = ValueNotifier<int>(0);
  bool _windowDragging = false;
  Timer? _windowDragTimer;
  Timer? _noticeTimer;

  final Map<String, Process> _downloadProcesses = {};
  final Set<String> _startingDownloadIds = {};
  bool _quitting = false;
  int downloadConcurrency = 1;
  int downloadFragments = 1;
  DateTime _lastDownloadPersist = DateTime.fromMillisecondsSinceEpoch(0);

  /// Recognition (extract + ASR) and translation/export are scheduled
  /// independently so one task can be translated while the next is recognized.
  bool _subtitleRecognizing = false;
  bool _subtitleTranslating = false;
  int _subtitleIdSeq = 0;

  /// Recognized-but-not-yet-fully-exported tasks, keyed by task id. Lets a
  /// failed / interrupted translation retry without re-running Whisper.
  final Map<String, SubtitleRecognitionResult> _recognizedSubtasks = {};
  PlaybackSegments segments = PlaybackSegments();

  /// True when the current video has no saved intro/outro of its own and is
  /// temporarily using another episode's saved values from the same series.
  bool segmentsInherited = false;
  MediaItem? segmentsInheritedFrom;
  final Set<String> _segmentInheritanceDisabled = {};
  int? loopAms;
  int? loopBms;

  /// True while the A/B points are being dragged inline on the player
  /// timeline; the range is live but can still be cancelled.
  bool loopEditing = false;
  int? _loopABeforeEdit;
  int? _loopBBeforeEdit;

  /// Inline intro/outro editor on the real player timeline. Draft values are
  /// relative durations (intro from 00:00, outro counted back from the end) and
  /// are only written to the database when committed.
  bool segmentEditing = false;
  int segmentDraftIntroEndMs = 0;
  int segmentDraftOutroDurationMs = 0;
  bool segmentDraftSkipIntro = false;
  bool segmentDraftSkipOutro = false;

  /// Original webpage URL for the current transient online playback, used by
  /// the player's "download current video" action.
  String? currentRemoteSourceUrl;

  /// Resolved stream URL for the currently playing remote item (may expire).
  String? currentRemoteStreamUrl;
  bool _remoteRefreshInFlight = false;

  /// Recent automatic remote-refresh timestamps per source URL (max two per
  /// minute) so a broken stream cannot trigger an endless resolve loop.
  final Map<String, List<int>> _remoteAutoRefreshTimes = {};
  int _remoteErrorPositionMs = 0;
  int _suppressAutoRefreshUntilMs = 0;
  bool get refreshingRemote => _remoteRefreshInFlight;
  bool _applyingSkip = false;
  bool _partialResumeInFlight = false;
  bool clipboardMonitoring = true;
  String? clipboardUrl;

  /// Incremented whenever a video cover is changed so visible [MediaCover]
  /// widgets reload their cached frame.
  int coverRevision = 0;
  bool minimalMode = false;
  bool minimizeToTray = true;
  bool closeToTray = false;
  bool _trayReady = false;
  static const _cloudKeyStorageKey = 'lumareel_openai_api_key';
  final SecretStore _secretStore = const SecretStore();
  String cloudBaseUrl = 'https://api.openai.com/v1';
  String cloudModel = 'gpt-4o-mini';

  /// Recognition engine selection and cloud ASR configuration. Cloud ASR
  /// reuses the cloud API key; its Base URL can override the chat Base URL and
  /// its model (e.g. whisper-1 / whisper-large-v3) is configured separately.
  bool localAsrEnabled = true;
  String cloudAsrBaseUrl = '';
  String cloudAsrModel = 'whisper-1';
  String _cloudApiKey = '';
  bool cloudKeyFromEnvironment = false;
  bool cloudTesting = false;
  String? cloudTestMessage;
  bool? cloudTestOk;
  final LocalLlamaServer _localLlamaServer = LocalLlamaServer();
  LocalTranslationAssets? localTranslationAssets;

  /// Local-first translation default: Whisper transcribes locally and a local
  /// llama-server + translation GGUF translates offline. Turning this off falls
  /// back to the OpenAI-compatible cloud configuration below.
  bool localTranslationEnabled = true;
  int localTranslationConcurrency = 1;
  bool localPromptOptimizationEnabled = true;
  bool get promptStagesForCurrentEngineEnabled =>
      !localTranslationEnabled || localPromptOptimizationEnabled;
  bool localTesting = false;
  bool? localTestOk;
  String? localTestMessage;
  bool localInstallRunning = false;
  String? localInstallStage;
  double? localInstallPercent;
  String? localInstallError;
  bool _localInstallCancelRequested = false;
  bool toolJobRunning = false;
  String? toolJobId;
  double? toolJobProgress;
  String? toolJobMessage;
  String? toolJobError;
  bool _toolJobCancelRequested = false;
  DateTime _lastToolProgressNotify = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _sleepTimer;
  DateTime? sleepEndsAt;
  bool sleepAtEnd = false;

  /// True after the timed sleep countdown paused playback, until the user
  /// resumes, seeks, or opens another video. The mini window uses it to show a
  /// clear "睡眠定时已到" overlay instead of an unexplained last frame.
  bool sleepPaused = false;

  /// True when playback stopped at the natural end (including sleep-at-end)
  /// without advancing/replaying. Cleared by replay, seek, or opening media.
  bool playbackEnded = false;
  bool miniMode = false;
  Size? _miniPrevSize;
  Offset? _miniPrevPosition;
  bool _miniPrevAlwaysOnTop = false;
  MiniWindowGeometry? _savedMiniGeometry;
  Timer? _miniGeometryTimer;
  bool _persistingMiniGeometry = false;
  bool minimalModeGuideSeen = false;
  Timer? _clipboardTimer;
  Timer? _clipboardHideTimer;
  String? _lastClipboardText;
  String? _dismissedClipboardUrl;
  bool _clipboardPolling = false;
  final Set<String> _previewInFlight = {};
  bool recording = false;
  bool recordingBusy = false;
  String recordingFormat = 'mp4';
  bool recordSubtitles = false;
  String? recordingOutputPath;

  /// Most recent successfully saved screenshot, used by Player Tools to let
  /// the user reopen or reveal it without browsing to the settings folder.
  String? lastScreenshotPath;
  String? recordingError;
  int _recordStartMs = 0;
  Future<void>? _recordingSave;
  String? _recordingTargetPath;
  String? _pendingOpenAfterRecording;

  List<String>? _playQueue;
  int _queueIndex = 0;

  /// Video list that seeded the active queue, or null when the queue follows
  /// the series or the whole media library.
  String? _queueListId;

  // ---------------------------------------------------------------------------
  // Getters
  // ---------------------------------------------------------------------------

  List<MediaItem> get libraryItems {
    final items = List<MediaItem>.of(_library);
    items.sort((a, b) {
      final played = b.lastPlayedAt.compareTo(a.lastPlayedAt);
      if (played != 0) return played;
      return b.addedAt.compareTo(a.addedAt);
    });
    return items;
  }

  Future<void> setLibraryFilter(String value) async {
    if (!libraryFilterKeys.contains(value) || libraryFilter == value) return;
    libraryFilter = value;
    await _saveSettings();
    _notify();
  }

  Future<void> setLibraryDurationFilter(String value) async {
    if (!libraryDurationFilterKeys.contains(value) ||
        libraryDurationFilter == value) {
      return;
    }
    libraryDurationFilter = value;
    await _saveSettings();
    _notify();
  }

  Future<void> setLibrarySort(String value) async {
    if (!librarySortKeys.contains(value) || librarySort == value) return;
    librarySort = value;
    await _saveSettings();
    _notify();
  }

  Future<void> setLibraryGroupSeries(bool value) async {
    if (libraryGroupSeries == value) return;
    libraryGroupSeries = value;
    await _saveSettings();
    _notify();
  }

  void setLibraryQuery(String value) {
    libraryQuery = value;
  }

  Future<void> resetLibraryFilters() async {
    libraryFilter = libraryFilterAll;
    libraryDurationFilter = libraryDurationAll;
    libraryQuery = '';
    await _saveSettings();
    _notify();
  }

  List<SubtitleCue> get cues => List.unmodifiable(_cues);
  bool get hasMedia => current != null;
  bool get hasSubtitles => _cues.isNotEmpty;
  bool get hasError => error != null && error!.isNotEmpty;
  bool get isRecordingActive => recording || recordingBusy;
  bool get trayReady => _trayReady;
  bool get cloudTranslationReady => _cloudApiKey.trim().isNotEmpty;
  String get effectiveCloudAsrBaseUrl {
    final override = cloudAsrBaseUrl.trim();
    return override.isEmpty ? cloudBaseUrl : normalizeOpenAiBaseUrl(override);
  }

  bool get cloudAsrReady =>
      _cloudApiKey.trim().isNotEmpty && cloudAsrModel.trim().isNotEmpty;

  OpenAiCompatibleAsrProvider get cloudAsr => OpenAiCompatibleAsrProvider(
    apiKey: _cloudApiKey.trim(),
    baseUrl: effectiveCloudAsrBaseUrl,
    model: cloudAsrModel.trim(),
  );
  String get cloudKeySourceLabel {
    if (!cloudTranslationReady) return '未配置';
    return cloudKeyFromEnvironment ? '来自环境变量' : '已安全保存';
  }

  OpenAiCompatibleTranslationProvider get cloudTranslator =>
      OpenAiCompatibleTranslationProvider(
        apiKey: _cloudApiKey.trim(),
        baseUrl: cloudBaseUrl,
        model: cloudModel,
      );
  bool get localTranslationReady =>
      localTranslationEnabled && localTranslationAssets != null;
  bool get translationReady =>
      localTranslationEnabled ? localTranslationReady : cloudTranslationReady;
  String get translationEngineLabel {
    if (localTranslationEnabled) {
      final assets = localTranslationAssets;
      return assets == null ? '本地翻译（未找到模型）' : '本地翻译 · ${assets.modelLabel}';
    }
    return '云端翻译 · ${cloudModel.trim()}';
  }

  String? get localTranslationServerPath => localTranslationAssets?.serverExe;
  String? get localTranslationModelPath => localTranslationAssets?.modelPath;
  String? get localTranslationSourceLabel =>
      localTranslationAssets?.sourceLabel;
  bool get sleepActive => _sleepTimer != null || sleepAtEnd;
  bool get holdingSpeed => _speedBeforeHold != null;
  Duration? get sleepRemaining {
    final ends = sleepEndsAt;
    if (ends == null) return null;
    final remaining = ends.difference(DateTime.now());
    return remaining.isNegative ? Duration.zero : remaining;
  }

  Duration get recordingElapsed {
    if (!recording) return Duration.zero;
    final ms = position.inMilliseconds - _recordStartMs;
    return Duration(milliseconds: ms < 0 ? 0 : ms);
  }

  double get progress {
    if (duration.inMilliseconds <= 0) return 0;
    return (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
  }

  SubtitleCue? get activeCue {
    if (!subtitlesEnabled || _cues.isEmpty) return null;
    final ms = subtitleLookupMs(position.inMilliseconds, subtitleDelayMs);
    for (final cue in _cues) {
      if (ms < cue.startMs) return null;
      if (ms <= cue.endMs) return cue;
    }
    return null;
  }

  Series? seriesForId(String? id) {
    if (id == null) return null;
    for (final series in allSeries) {
      if (series.id == id) return series;
    }
    return null;
  }

  Series? get currentSeries => seriesForId(current?.seriesId);

  MediaItem? mediaAtPath(String? path) {
    if (path == null) return null;
    for (final item in _library) {
      if (p.equals(item.path, path)) return item;
    }
    return null;
  }

  List<MediaItem> episodesForSeries(String? seriesId) {
    final series = seriesForId(seriesId);
    return series == null ? const [] : List.unmodifiable(series.episodes);
  }

  int get currentEpisodeIndex {
    final series = currentSeries;
    if (series == null) return -1;
    return series.episodes.indexWhere(
      (episode) => episode.path == current?.path,
    );
  }

  /// The next item in the active playback queue (series or video list), if any.
  MediaItem? get queuedNextItem {
    final queue = _playQueue;
    if (queue == null || queue.isEmpty) return null;
    for (final i in playlistAdvanceOrder(
      queue.length,
      _queueIndex,
      wrap: loopMode == PlaybackLoopMode.list,
    )) {
      if (i == _queueIndex) continue;
      final item = _queueItemForPath(queue[i]);
      if (item != null &&
          _isPathPlayable(item.path) &&
          item.path != current?.path) {
        return item;
      }
    }
    return null;
  }

  /// The previous item in the active playback queue, respecting list-loop.
  MediaItem? get queuedPreviousItem {
    final queue = _playQueue;
    if (queue == null || queue.isEmpty) return null;
    for (final i in playlistPreviousOrder(
      queue.length,
      _queueIndex,
      wrap: loopMode == PlaybackLoopMode.list,
    )) {
      if (i == _queueIndex) continue;
      final item = _queueItemForPath(queue[i]);
      if (item != null &&
          _isPathPlayable(item.path) &&
          item.path != current?.path) {
        return item;
      }
    }
    return null;
  }

  /// Whether there is an active playback queue to navigate within.
  bool get hasPlaybackQueue => _playQueue != null && _playQueue!.isNotEmpty;

  /// Items of the active playback queue, in queue order.
  List<MediaItem> get queuedItems {
    final queue = _playQueue;
    if (queue == null || queue.isEmpty) return const [];
    final items = <MediaItem>[];
    for (final path in queue) {
      final item = _queueItemForPath(path);
      if (item != null) items.add(item);
    }
    return List.unmodifiable(items);
  }

  /// The video list that seeded the active queue, when it still exists and
  /// still contains the current media.
  VideoList? get activeQueueList {
    final id = _queueListId;
    if (id == null) return null;
    for (final list in videoLists) {
      if (list.id != id) continue;
      if (current == null || !list.paths.contains(current!.path)) return null;
      return list;
    }
    return null;
  }

  bool _isPathPlayable(String path) {
    if (_remoteEpisodeForUrl(path) != null) return true;
    final item = mediaAtPath(path);
    if (item?.isRemote == true) return true;
    return File(path).existsSync();
  }

  WebPlaybackEpisode? _remoteEpisodeForUrl(String path) {
    final key = normalizeDownloadUrl(path);
    for (final episode in remoteEpisodes) {
      if (normalizeDownloadUrl(episode.url) == key) return episode;
    }
    return null;
  }

  /// True when [target] is the remote webpage currently loaded in the player
  /// and playback is healthy. Clicking it again must keep the existing stream
  /// and buffer instead of resolving and reopening the media.
  bool _isCurrentRemoteSource(String target) {
    final media = current;
    if (media == null || !media.isRemote || error != null) return false;
    final stream = currentRemoteStreamUrl;
    if (stream == null || stream.trim().isEmpty) return false;
    final source = currentRemoteSourceUrl ?? media.path;
    return normalizeDownloadUrl(source) == normalizeDownloadUrl(target);
  }

  /// True when the current media is healthy enough to keep as-is when the
  /// player tab is shown again. A transient partial download or a failed /
  /// still-loading item falls back to the normal open / recovery path.
  bool get _canKeepCurrentPlayback {
    final media = current;
    if (media == null || media.transient || error != null || loading) {
      return false;
    }
    if (media.isRemote) {
      final stream = currentRemoteStreamUrl;
      return stream != null && stream.trim().isNotEmpty;
    }
    return true;
  }

  /// True when [path] is the local video already loaded in the player and
  /// playback is healthy. Clicking it again should only return to the player
  /// and keep the current buffer / position instead of reopening the file.
  bool _isCurrentLocalSource(String path) {
    final media = current;
    if (media == null || media.isRemote || !_canKeepCurrentPlayback) {
      return false;
    }
    return p.equals(media.path, path);
  }

  /// Switches back to the player without reopening the current media when the
  /// video surface mounts again. Used for a healthy current item (local or
  /// remote); failures and transient downloads still take the normal path.
  void _returnToPlayerKeepingCurrentPlayback() {
    if (section != AppSection.player) {
      _skipNextSurfaceRecovery = true;
      setSection(AppSection.player);
    }
  }

  /// True when [target] is the currently playing remote page and its stream is
  /// healthy. UI flows use this to return to playback without resolving again.
  bool isPlayingRemoteSource(String target) => _isCurrentRemoteSource(target);

  /// Returns to the player for the current item without reloading it. Remote
  /// playback keeps its existing stream and buffer; manual refresh and error
  /// recovery remain the only paths that resolve the page again.
  void returnToCurrentPlayer() {
    final media = current;
    if (media == null) return;
    if (_canKeepCurrentPlayback) {
      _returnToPlayerKeepingCurrentPlayback();
    } else {
      setSection(AppSection.player);
    }
  }

  MediaItem? _queueItemForPath(String path) {
    final item = mediaAtPath(path);
    if (item != null) return item;
    final episode = _remoteEpisodeForUrl(path);
    if (episode != null) {
      return MediaItem(
        path: episode.url,
        title: episode.label,
        lastPlayedAt: 0,
      );
    }
    if (path.startsWith('http://') || path.startsWith('https://')) {
      return MediaItem(path: path, title: '在线视频', lastPlayedAt: 0);
    }
    return null;
  }

  List<MediaItem> get currentSeriesEpisodes =>
      episodesForSeries(current?.seriesId);

  /// The active download task when the current transient item is a growing
  /// file being watched while downloading. Null for normal library media.
  DownloadTask? get currentPartialDownload {
    final media = current;
    if (media == null || !media.transient) return null;
    return _downloadTaskForPartialPath(media.path);
  }

  /// Download task related to the current player item: either the growing file
  /// being watched while downloading, or the download of the current remote
  /// URL. Used for the player's download progress chip and post-download switch.
  DownloadTask? get currentDownloadTask {
    final partial = currentPartialDownload;
    if (partial != null) return partial;
    final media = current;
    if (media == null || !media.isRemote) return null;
    return downloadTaskForUrl(currentRemoteSourceUrl ?? media.path);
  }

  // ---------------------------------------------------------------------------
  // Init / streams
  // ---------------------------------------------------------------------------

  Future<void> init() async {
    await _db.init();
    _library
      ..clear()
      ..addAll(_db.loadMedia());

    final settings = _db.loadSettings();
    _videoToneByPath
      ..clear()
      ..addAll(_db.loadVideoTones());
    _audioTrackPrefs
      ..clear()
      ..addAll(_db.loadAudioTrackPreferences());
    videoToneGlobal = VideoToneSettings.fromMap(settings['videoToneGlobal'])
        .forPlayback();
    for (final entry in _videoToneByPath.entries.toList()) {
      _videoToneByPath[entry.key] = entry.value.forPlayback();
    }
    videoToneHdrGuard = (settings['videoToneHdrGuard'] as bool?) ?? true;
    audioDelayMs = ((settings['audioDelayMs'] as num?)?.toInt() ?? 0)
        .clamp(-5000, 5000)
        .toInt();
    replayGainMode = replayGainModeFromSetting(settings['replayGainMode']);
    volume = ((settings['volume'] as num?)?.toDouble() ?? 1.0).clamp(0.0, 1.0);
    // Legacy builds persisted 0 after pressing the mute button. Treat that as
    // muted with a sensible restore level; future mute toggles never overwrite
    // the user's actual volume setting.
    volumeMuted = volume <= 0.001;
    if (volume > 0.001) _volumeBeforeMute = volume;
    speed = ((settings['speed'] as num?)?.toDouble() ?? 1.0).clamp(0.25, 3.0);
    subtitlesEnabled = settings['subtitles'] as bool? ?? true;
    minimalModeGuideSeen = settings['minimalModeGuideSeen'] as bool? ?? false;
    _savedMiniGeometry = MiniWindowGeometry.fromMap(
      settings['miniWindowGeometry'],
    );
    loopMode = PlaybackLoopMode.values.firstWhere(
      (mode) => mode.name == settings['loopMode'],
      orElse: () => PlaybackLoopMode.off,
    );
    clipboardMonitoring = settings['clipboard'] as bool? ?? true;
    autoLoadSubtitles = settings['autoLoadSubtitles'] as bool? ?? true;
    resumePlayback = settings['resume'] as bool? ?? true;
    screenshotWithSubtitles = settings['screenshotSubtitles'] as bool? ?? false;
    minimizeToTray = settings['minimizeToTray'] as bool? ?? true;
    closeToTray = settings['closeToTray'] as bool? ?? false;
    downloadConcurrency =
        ((settings['downloadConcurrency'] as num?)?.toInt() ?? 1)
            .clamp(1, 4)
            .toInt();
    downloadFragments = ((settings['downloadFragments'] as num?)?.toInt() ?? 1)
        .clamp(1, 8)
        .toInt();
    recordingFormat = (settings['recordFormat'] as String? ?? 'mp4') == 'gif'
        ? 'gif'
        : 'mp4';
    recordSubtitles = settings['recordSubtitles'] as bool? ?? false;
    subtitleDelayMs = ((settings['subtitleDelayMs'] as num?)?.toDouble() ?? 0)
        .clamp(-30000, 30000)
        .toDouble();
    subtitleFontSize =
        ((settings['subtitleFontSize'] as num?)?.toDouble() ?? 26)
            .clamp(16, 44)
            .toDouble();
    subtitlePosition = loadSubtitlePosition(
      settings['subtitlePosition'],
      layoutVersion: settings['subtitlePositionVersion'],
    );
    subtitleOutline = settings['subtitleOutline'] as bool? ?? true;
    final savedAudioEnhance =
        settings['subtitleAudioEnhanceMode'] ??
        Platform.environment['LUMAREEL_SUBTITLE_AUDIO_ENHANCE'];
    subtitleAudioEnhanceMode = savedAudioEnhance == null
        ? SubtitleAudioEnhanceMode.voice
        : subtitleAudioEnhanceModeFromSetting(savedAudioEnhance);
    longAudioChunkingEnabled =
        (settings['longAudioChunkingEnabled'] as bool?) ?? true;
    final savedSubtitleProfile = (settings['subtitleProfile'] as String? ?? '')
        .trim();
    final rawSubtitleProfileIds = settings['subtitleProfileIds'];
    final loadedSubtitleProfileIds = <String>[];
    if (rawSubtitleProfileIds is List) {
      for (final item in rawSubtitleProfileIds) {
        if (item is! String) continue;
        final id = item.trim();
        if (id.isNotEmpty && !loadedSubtitleProfileIds.contains(id)) {
          loadedSubtitleProfileIds.add(id);
        }
      }
    }
    if (loadedSubtitleProfileIds.isEmpty) {
      loadedSubtitleProfileIds.add(
        savedSubtitleProfile.isEmpty
            ? subtitleProfileAutoId
            : savedSubtitleProfile,
      );
    }
    subtitleProfileIds = loadedSubtitleProfileIds;
    subtitleProfileId = subtitleProfileIds.contains(subtitleProfileAutoId)
        ? subtitleProfileAutoId
        : subtitleProfileIds.first;
    final savedLibraryFilter = settings['libraryFilter'] as String?;
    libraryFilter = libraryFilterKeys.contains(savedLibraryFilter)
        ? savedLibraryFilter!
        : libraryFilterAll;
    final savedDurationFilter = settings['libraryDurationFilter'] as String?;
    libraryDurationFilter =
        libraryDurationFilterKeys.contains(savedDurationFilter)
        ? savedDurationFilter!
        : libraryDurationAll;
    final savedLibrarySort = settings['librarySort'] as String?;
    librarySort = librarySortKeys.contains(savedLibrarySort)
        ? savedLibrarySort!
        : librarySortRecentPlayed;
    libraryGroupSeries = (settings['libraryGroupSeries'] as bool?) ?? true;
    cloudBaseUrl = normalizeOpenAiBaseUrl(
      (settings['cloudBaseUrl'] as String?) ??
          Platform.environment['LUMAREEL_OPENAI_BASE_URL'],
    );
    cloudModel = effectiveOpenAiModel(
      (settings['cloudModel'] as String?) ??
          Platform.environment['LUMAREEL_OPENAI_MODEL'],
    );
    localAsrEnabled = (settings['localAsrEnabled'] as bool?) ?? true;
    cloudAsrBaseUrl = (settings['cloudAsrBaseUrl'] as String? ?? '').trim();
    final savedAsrModel = (settings['cloudAsrModel'] as String? ?? '').trim();
    cloudAsrModel = savedAsrModel.isEmpty ? 'whisper-1' : savedAsrModel;
    localTranslationEnabled =
        (settings['localTranslationEnabled'] as bool?) ?? true;
    final envConcurrency = int.tryParse(
      (Platform.environment['LUMAREEL_LOCAL_TRANSLATION_CONCURRENCY'] ?? '')
          .trim(),
    );
    final savedConcurrency =
        (settings['localTranslationConcurrency'] as num?)?.toInt() ??
        envConcurrency ??
        1;
    localTranslationConcurrency = savedConcurrency.clamp(1, 4).toInt();
    _localLlamaServer.parallelSlots = localTranslationConcurrency;
    localPromptOptimizationEnabled =
        (settings['localPromptOptimizationEnabled'] as bool?) ?? true;
    await _loadCloudApiKey();
    localTranslationAssets = await _localLlamaServer.refreshAssets();
    final profileCatalog = await loadSubtitleProfileCatalog();
    subtitleProfiles = profileCatalog.profiles;
    subtitleProfileIssues = profileCatalog.issues;
    final validSubtitleProfileIds = <String>[];
    for (final id in subtitleProfileIds) {
      if (id == subtitleProfileAutoId ||
          subtitleProfiles.any((profile) => profile.id == id)) {
        if (!validSubtitleProfileIds.contains(id)) {
          validSubtitleProfileIds.add(id);
        }
      }
    }
    subtitleProfileIds = validSubtitleProfileIds.isEmpty
        ? const [subtitleProfileAutoId]
        : validSubtitleProfileIds;
    subtitleProfileId = subtitleProfileIds.contains(subtitleProfileAutoId)
        ? subtitleProfileAutoId
        : subtitleProfileIds.first;

    _bindStreams();
    try {
      await player.setVolume(playerVolumeFromNormalized(volume));
      await player.setRate(speed);
      await _applyAudioDelay();
      await _applyReplayGain();
    } catch (_) {
      // Re-applied when a media item is opened.
    }

    _autoGroupExistingSeries();
    _reloadCollections();

    downloadTasks = _db.loadDownloadTasks();
    for (final task in downloadTasks) {
      if (task.status == DownloadStatus.downloading) {
        // An interrupted download from a previous run becomes paused; the user
        // can resume it with yt-dlp's partial-file support.
        task.status = DownloadStatus.paused;
        task.speedBytes = 0;
        task.etaSeconds = null;
        _db.upsertDownloadTask(task);
      }
    }
    // Backfill source URLs for media downloaded by older versions while the
    // completed download task (which still knows its original URL) exists.
    var backfilledSources = false;
    for (final task in downloadTasks) {
      if (task.status != DownloadStatus.completed) continue;
      final output = task.outputPath;
      if (output == null || output.trim().isEmpty) continue;
      final sourced = _sourceUrlForTask(task);
      if (sourced == null) continue;
      final media = mediaAtPath(output);
      if (media == null || media.isRemote) continue;
      if ((media.sourceUrl ?? '').trim().isEmpty) {
        media.sourceUrl = sourced;
        _db.upsertMedia(media);
        backfilledSources = true;
      }
    }
    if (backfilledSources) _reloadCollections();

    subtitleTasks = _db.loadSubtitleTasks();
    for (final task in subtitleTasks) {
      if (task.isRunning) {
        task.stage = SubtitleStage.failed;
        task.error = '上次任务被中断，可点击重试。';
        task.updatedAt = DateTime.now().millisecondsSinceEpoch;
        _db.upsertSubtitleTask(task);
      }
    }

    final existing =
        _library.where((item) => File(item.path).existsSync()).toList()
          ..sort((a, b) => b.lastPlayedAt.compareTo(a.lastPlayedAt));
    if (existing.isNotEmpty) {
      _setQueueForItem(existing.first);
      _startupVideoWarmupPath = existing.first.path;
      await _openMedia(existing.first, autoplay: false, switchSection: false);
    }
    _startClipboardWatch();
    await _initTray();
    _notify();
  }

  void _autoGroupExistingSeries() {
    for (final item in List<MediaItem>.of(_library)) {
      if (item.seriesId == null) _tryAssignSeries(item);
    }
  }

  /// Tries to detect a local series from the filename and attach [item].
  /// Returns true when the item changed.
  bool _tryAssignSeries(MediaItem item) {
    if (item.isRemote) return false;
    if (item.seriesId != null) return false;
    final guess = parseSeriesFromFilename(item.path);
    if (guess == null) return false;

    final existing = _db.loadSeries(_library);
    Series? match;
    for (final series in existing) {
      if (series.title.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim() ==
          guess.key) {
        match = series;
        break;
      }
    }
    final id = match?.id ?? 'series-${DateTime.now().microsecondsSinceEpoch}';
    if (match == null) {
      _db.upsertSeries(
        id: id,
        title: guess.title,
        coverVariant: _library.length % 4,
      );
    }
    item.seriesId = id;
    item.seasonNumber = guess.season;
    item.episodeNumber = guess.episode;
    _db.upsertMedia(item);
    return true;
  }

  /// Manually adds/moves a local media item into a series, or removes it from
  /// its current series. Used for grouping videos from different locations
  /// that do not follow the automatic SxxExx naming convention.
  Future<void> assignMediaToSeries(
    MediaItem media, {
    required String? seriesId,
    String? seriesTitle,
    int? episodeNumber,
  }) async {
    if (media.isRemote) {
      _setNotice('远程视频需下载到本地后再加入剧集');
      return;
    }
    if (seriesId == null) {
      media.seriesId = null;
      media.seasonNumber = null;
      media.episodeNumber = null;
      _db.upsertMedia(media);
      _db.cleanupOrphanSeries();
      _reloadCollections();
      if (current?.path == media.path) _setQueueForItem(media);
      _notify();
      _setNotice('已将「${media.title}」从剧集移除');
      return;
    }
    var title = (seriesTitle ?? '').trim();
    if (title.isEmpty) {
      for (final series in allSeries) {
        if (series.id == seriesId) {
          title = series.title;
          break;
        }
      }
    }
    if (title.isEmpty) return;
    var exists = false;
    for (final series in allSeries) {
      if (series.id == seriesId) {
        exists = true;
        break;
      }
    }
    if (!exists) {
      _db.upsertSeries(
        id: seriesId,
        title: title,
        coverVariant: _library.length % 4,
      );
    }
    media.seriesId = seriesId;
    media.seasonNumber = 1;
    media.episodeNumber = (episodeNumber ?? 1).clamp(1, 9999).toInt();
    _db.upsertMedia(media);
    _reloadCollections();
    if (current?.path == media.path) _setQueueForItem(media);
    _notify();
    _setNotice('已将「${media.title}」加入剧集「$title」· 第 ${media.episodeNumber} 集');
  }

  void _reloadCollections() {
    allSeries = _db.loadSeries(_library);
    videoLists = _db.loadVideoLists();
  }

  /// Keeps the playback queue in sync with the playlist the player side panel
  /// shows for [item]: series episodes, else the first video list containing
  /// the item, else the whole media library. Without the list/library fallback
  /// list-loop would find no queue and replay the current video instead.
  void _setQueueForItem(MediaItem item) {
    final episodes = episodesForSeries(item.seriesId);
    if (episodes.isNotEmpty) {
      final index = episodes.indexWhere((episode) => episode.path == item.path);
      _playQueue = episodes.map((episode) => episode.path).toList();
      _queueIndex = index < 0 ? 0 : index;
      _queueListId = null;
      return;
    }
    for (final list in videoLists) {
      if (!list.paths.contains(item.path)) continue;
      final paths = <String>[];
      for (final path in list.paths) {
        if (mediaAtPath(path) == null || !_isPathPlayable(path)) continue;
        paths.add(path);
      }
      if (paths.isEmpty) continue;
      _playQueue = paths;
      final index = paths.indexOf(item.path);
      _queueIndex = index < 0 ? 0 : index;
      _queueListId = list.id;
      return;
    }
    final libraryPaths = <String>[];
    for (final libraryItem in libraryItems) {
      if (!_isPathPlayable(libraryItem.path)) continue;
      libraryPaths.add(libraryItem.path);
    }
    _playQueue = libraryPaths.isEmpty ? null : libraryPaths;
    final index = libraryPaths.indexOf(item.path);
    _queueIndex = index < 0 ? 0 : index;
    _queueListId = null;
  }

  void _reseedQueueForCurrent() {
    final media = current;
    if (media == null || media.transient) return;
    _setQueueForItem(media);
  }

  void _bindStreams() {
    _positionSub = player.stream.position.listen((value) {
      position = value;
      _applyPlayerTools();
      final media = current;
      if (media != null) {
        final total = duration.inMilliseconds > 0
            ? duration.inMilliseconds
            : media.durationMs;
        if (value.inMilliseconds > 0 &&
            (total == 0 || value.inMilliseconds < total - 400)) {
          media.lastPositionMs = value.inMilliseconds;
        }
        if (DateTime.now().difference(_lastSavedAt) >
            const Duration(seconds: 3)) {
          _lastSavedAt = DateTime.now();
          _persistMedia(media);
        }
      }
      // Only widgets that display the playhead listen to playheadTick, so the
      // shell chrome and the video surface are not rebuilt while playing or
      // moving the window. 10 Hz keeps clocks and subtitles smooth.
      if (_windowDragging) return;
      final now = DateTime.now();
      if (now.difference(_lastPlayheadTick).inMilliseconds >= 100) {
        _lastPlayheadTick = now;
        playheadTick.value++;
      }
    });

    _durationSub = player.stream.duration.listen((value) {
      if (value.inMilliseconds > 0) {
        duration = value;
        final media = current;
        if (media != null && media.durationMs != value.inMilliseconds) {
          media.durationMs = value.inMilliseconds;
          _persistMedia(media);
        }
        if (!_resumed && _pendingResumeMs > 0) {
          _resumed = true;
          final target = math.min(
            _pendingResumeMs,
            math.max(0, value.inMilliseconds - 1200),
          );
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
          _persistMedia(media);
        }
      }
      _notify();
    });

    _completedSub = player.stream.completed.listen((completed) {
      if (completed && current != null) unawaited(_handleCompleted());
    });

    _bufferingSub = player.stream.buffering.listen((value) {
      if (loading == value) return;
      _notify();
    });

    _bufferSub = player.stream.buffer.listen((value) {
      // Throttle to meaningful changes; local files use the full-download path
      // in downloadedRatioFor and do not depend on this value.
      if ((value - buffered).inMilliseconds.abs() < 500) return;
      buffered = value;
      _notify();
    });

    _errorSub = player.stream.error.listen((message) {
      final text = message.trim();
      if (text.isEmpty) return;
      // mpv reports this hint for non-seekable HTTP/HLS streams even while
      // playback works; it is not a playback failure and should not cover the
      // video with an error banner.
      if (text.contains('force-seekable')) return;
      _remoteErrorPositionMs = position.inMilliseconds;
      error = '播放出错：$text';
      loading = false;
      _notify();
      if (current?.isRemote == true) {
        unawaited(_autoRefreshRemoteAfterError());
      }
    });

    _tracksSub = player.stream.tracks.listen((tracks) {
      final options = <AudioTrackOption>[];
      var index = 0;
      for (final track in tracks.audio) {
        if (track.id == 'auto' || track.id == 'no') continue;
        index++;
        final title = (track.title ?? '').trim();
        final language = _audioLanguageLabel(track.language);
        final codec = (track.codec ?? '').trim().toUpperCase();
        final label = title.isNotEmpty
            ? title
            : (language.isNotEmpty ? language : '音轨 $index');
        final details = [
          if (title.isNotEmpty && language.isNotEmpty) language,
          if (codec.isNotEmpty) codec,
        ].join(' · ');
        options.add(
          AudioTrackOption(id: track.id, label: label, details: details),
        );
      }
      audioTracks = options;
      selectedAudioTrackId = player.state.track.audio.id;
      _notify();
      unawaited(_syncSelectedAudioTrackFromMpv());
      unawaited(_restoreAudioTrackMemoryForCurrent());
    });
    _trackSub = player.stream.track.listen((track) {
      if (selectedAudioTrackId == track.audio.id) return;
      selectedAudioTrackId = track.audio.id;
      _notify();
    });
    _widthSub = player.stream.width.listen((value) {
      if (value != null && value > 0 && _openStartedAt != null) {
        firstFrameLatencyMs = DateTime.now()
            .difference(_openStartedAt!)
            .inMilliseconds;
        _openStartedAt = null;
      }
      if (videoWidth == value) return;
      videoWidth = value;
      _notify();
    });
    _heightSub = player.stream.height.listen((value) {
      if (videoHeight == value) return;
      videoHeight = value;
      _notify();
    });
  }

  String _audioLanguageLabel(String? code) {
    final value = (code ?? '').trim().toLowerCase();
    if (value.isEmpty) return '';
    const labels = {
      'eng': '英语',
      'en': '英语',
      'zho': '中文',
      'chi': '中文',
      'zh': '中文',
      'jpn': '日语',
      'ja': '日语',
      'kor': '韩语',
      'ko': '韩语',
      'fra': '法语',
      'fre': '法语',
      'fr': '法语',
      'deu': '德语',
      'ger': '德语',
      'de': '德语',
      'spa': '西班牙语',
      'es': '西班牙语',
    };
    return labels[value] ?? value;
  }

  Future<void> _handleCompleted() async {
    final media = current;
    if (media != null && media.transient) {
      final task = _downloadTaskForPartialPath(media.path);
      if (task != null &&
          (task.status == DownloadStatus.downloading ||
              task.status == DownloadStatus.paused)) {
        unawaited(_resumePartialPlayback(task, media));
        return;
      }
    }
    if (media != null && media.isRemote && !media.transient) {
      final totalMs = duration.inMilliseconds;
      final endMs = position.inMilliseconds;
      // A remote stream that ends far before its known duration is usually an
      // expired URL or a dropped connection. Refresh and resume before treating
      // it as a normal end (which would advance the queue / clear progress).
      if (totalMs > 15000 && endMs < totalMs - 5000) {
        final refreshed = await refreshCurrentRemote(
          automatic: true,
          resumeAtMs: endMs,
        );
        if (refreshed) return;
      }
    }
    if (media != null) {
      media.lastPositionMs = 0;
      _persistMedia(media);
    }
    if (sleepAtEnd) {
      sleepAtEnd = false;
      _sleepTimer?.cancel();
      _sleepTimer = null;
      sleepEndsAt = null;
      playbackEnded = true;
      sleepPaused = false;
      if (playing) {
        try {
          await player.pause();
        } catch (_) {}
      }
      _notify();
      _setNotice('当前视频已播放完毕，睡眠定时已暂停');
      return;
    }
    if (loopMode == PlaybackLoopMode.single) {
      await _replayCurrent();
      return;
    }
    if (loopMode == PlaybackLoopMode.list) {
      if (await _advanceQueue(wrap: true)) return;
      if (media != null) {
        if (!media.transient) {
          // Rebuild a missing queue from the playlist shown in the side panel
          // instead of silently degrading list-loop into replaying this video.
          _setQueueForItem(media);
          if (await _advanceQueue(wrap: true)) return;
        }
        if (_playQueue == null || _playQueue!.isEmpty) {
          await _replayCurrent();
          return;
        }
      }
    }
    if (playing) {
      try {
        await player.pause();
      } catch (_) {}
    }
    position = duration;
    playbackEnded = true;
    sleepPaused = false;
    _notify();
  }

  Future<void> _replayCurrent() async {
    final media = current;
    if (media == null) return;
    media.lastPositionMs = 0;
    if (!media.isRemote && !media.transient) _persistMedia(media);
    position = Duration.zero;
    playbackEnded = false;
    sleepPaused = false;
    playheadTick.value++;
    _notify();
    try {
      await player.seek(Duration.zero);
      await player.play();
    } catch (_) {}
  }

  DownloadTask? _downloadTaskForPartialPath(String path) {
    for (final task in downloadTasks) {
      if (task.partialPath == path) return task;
    }
    return null;
  }

  /// While watching a growing single-file download, mpv reaches EOF at the
  /// currently written bytes. Wait for more data, reopen the file and continue
  /// near the position where playback paused; repeat until the download ends.
  Future<void> _resumePartialPlayback(
    DownloadTask task,
    MediaItem media,
  ) async {
    if (_partialResumeInFlight) return;
    _partialResumeInFlight = true;
    try {
      final startBytes = task.downloadedBytes;
      for (var i = 0; i < 30; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 400));
        if (current?.path != media.path) return;
        if (task.status == DownloadStatus.downloading) {
          if (task.downloadedBytes >= startBytes + 384 * 1024) break;
        } else if (task.status == DownloadStatus.completed ||
            task.status == DownloadStatus.paused ||
            task.status == DownloadStatus.failed ||
            task.status == DownloadStatus.canceled) {
          break;
        }
      }
      if (current?.path != media.path) return;
      if (task.status == DownloadStatus.failed ||
          task.status == DownloadStatus.canceled) {
        return;
      }
      final target = Duration(
        milliseconds: math.max(0, position.inMilliseconds - 300),
      );
      await player.open(Media(media.path), play: false);
      await player.setSubtitleTrack(mk.SubtitleTrack.no());
      await applyCurrentVideoTone();
      unawaited(_refreshVideoHdrAfterOpen(media.path));
      await player.seek(target);
      await player.play();
    } catch (_) {
      // A growing file can briefly fail to reopen; keep the current item so
      // the user can retry or wait for the completed download.
    } finally {
      _partialResumeInFlight = false;
    }
  }

  // ---------------------------------------------------------------------------
  // Opening media
  // ---------------------------------------------------------------------------

  Future<void> _openPathInternal(
    String path, {
    required bool autoplay,
    bool seedQueue = true,
    int? startAtMs,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    var item = mediaAtPath(path);
    if (item == null &&
        (path.startsWith('http://') || path.startsWith('https://'))) {
      final episode = _remoteEpisodeForUrl(path);
      if (episode != null) {
        await playRemoteEpisode(episode);
        return;
      }
      await playRemoteUrl(
        title: MediaItem.titleFromPath(path),
        webpageUrl: path,
      );
      return;
    }
    final remoteItem = item;
    if (remoteItem != null && remoteItem.isRemote) {
      if (_isCurrentRemoteSource(remoteItem.path)) {
        _returnToPlayerKeepingCurrentPlayback();
        return;
      }
      remoteItem.lastPlayedAt = now;
      _db.upsertMedia(remoteItem);
      if (seedQueue) _setQueueForItem(remoteItem);
      await _openRemoteItem(
        remoteItem,
        autoplay: autoplay,
        startAtMs: startAtMs,
      );
      return;
    }
    final localItem = item;
    if (localItem != null && _isCurrentLocalSource(localItem.path)) {
      _returnToPlayerKeepingCurrentPlayback();
      return;
    }
    if (item == null) {
      item = MediaItem(
        path: path,
        title: MediaItem.titleFromPath(path),
        lastPlayedAt: now,
      );
      _library.insert(0, item);
      _db.upsertMedia(item);
    }
    item.lastPlayedAt = now;
    var collectionsChanged = false;
    if (item.seriesId == null && _tryAssignSeries(item)) {
      collectionsChanged = true;
    }
    _db.upsertMedia(item);
    if (collectionsChanged) _reloadCollections();
    if (seedQueue) _setQueueForItem(item);
    await _openMedia(item, autoplay: autoplay, startAtMs: startAtMs);
  }

  Future<void> openPath(
    String path, {
    bool autoplay = true,
    int? startAtMs,
  }) async {
    final recordingTarget = _recordingTargetPath;
    if (recordingBusy &&
        recordingTarget != null &&
        p.equals(path, recordingTarget)) {
      _pendingOpenAfterRecording = path;
      _setNotice('录制片段还在保存，保存完成后会自动打开');
      _notify();
      return;
    }
    if (_pendingOpenAfterRecording != null) {
      _pendingOpenAfterRecording = null;
    }
    await _openPathInternal(path, autoplay: autoplay, startAtMs: startAtMs);
  }

  /// Opens [media] and starts at [timeMs], used by bookmark jump for a video
  /// that is not currently loaded in the player.
  Future<void> openPathAt(MediaItem media, int timeMs) async {
    if (media.isRemote) {
      _setNotice('在线播放的临时视频不能打开本地书签');
      return;
    }
    await openPath(media.path, autoplay: true, startAtMs: timeMs);
  }

  /// Called by a mounted video surface. The startup restore opens the last
  /// media while no video surface/frame exists yet; reopening it once here (at
  /// the saved position and play state) makes libmpv present the picture
  /// instead of only audio and a moving timeline.
  void onVideoSurfaceMounted() {
    final restorePath = _startupVideoWarmupPath;
    final startupRestore = restorePath != null && current?.path == restorePath;
    if (restorePath != null) _startupVideoWarmupPath = null;
    final firstSurfaceMount = _lastVideoSurfaceRevision == null;
    final revision = videoSurfaceRevision;
    final surfaceRemount =
        _lastVideoSurfaceRevision == revision && current != null;
    _lastVideoSurfaceRevision = revision;
    final skipRecovery = _skipNextSurfaceRecovery;
    _skipNextSurfaceRecovery = false;
    if (skipRecovery && !firstSurfaceMount && _canKeepCurrentPlayback) {
      // Returning from another section / clicking the current video while the
      // current playback is healthy: keep mpv's video surface, stream,
      // position and buffer without reopening or resolving anything.
      return;
    }
    // The first playback after launch may open before any Video surface exists
    // (for example the first click from the library). Reopen once after the
    // surface mounts, just like a startup restore or mode remount, so picture
    // and playback state are synchronized.
    final firstPlayback = firstSurfaceMount && current != null;
    if (!startupRestore && !surfaceRemount && !firstPlayback) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_reopenCurrentForVideoSurface());
    });
  }

  Future<void> _reopenCurrentForVideoSurface() async {
    if (_surfaceRefreshInFlight) return;
    _surfaceRefreshInFlight = true;
    try {
      final media = current;
      if (media == null) return;
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while ((loading || duration.inMilliseconds <= 0) &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      if (current?.path != media.path) return;
      var resumeMs = position.inMilliseconds;
      if (resumeMs <= 0) resumeMs = media.lastPositionMs;
      final wasPlaying = playing;
      final savedLoopA = loopAms;
      final savedLoopB = loopBms;
      if (media.isRemote) {
        final stream = currentRemoteStreamUrl;
        if (stream != null && stream.trim().isNotEmpty) {
          // Reuse the stream that was already resolved for this page. A
          // surface remount (startup, minimal/mini switch, first playback)
          // must never trigger another webpage resolve.
          await _openMedia(
            media,
            autoplay: wasPlaying,
            switchSection: false,
            startAtMs: resumeMs,
            streamUrl: stream,
          );
        } else {
          await _openRemoteItem(
            media,
            autoplay: wasPlaying,
            switchSection: false,
            startAtMs: resumeMs,
          );
        }
      } else {
        await _openMedia(media, autoplay: wasPlaying, startAtMs: resumeMs);
      }
      if (current?.path == media.path &&
          savedLoopA != null &&
          savedLoopB != null &&
          loopAms == null &&
          loopBms == null) {
        loopAms = savedLoopA;
        loopBms = savedLoopB;
        _notify();
      }
    } finally {
      _surfaceRefreshInFlight = false;
    }
  }

  /// Reopens the current media at the same position and rebuilds the video
  /// surface. Used as a recovery action for a stale/black video picture.
  Future<void> reloadCurrentMedia() async {
    final media = current;
    if (media == null) return;
    if (media.isRemote) {
      await refreshCurrentRemote();
      return;
    }
    final resumeMs = position.inMilliseconds;
    final wasPlaying = playing;
    await _openPathInternal(
      media.path,
      autoplay: wasPlaying,
      seedQueue: false,
      startAtMs: resumeMs,
    );
  }

  Future<void> openFilePicker() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: '视频文件',
          extensions: [
            'mp4',
            'mkv',
            'webm',
            'mov',
            'm4v',
            'avi',
            'ts',
            'flv',
            'wmv',
          ],
        ),
      ],
      confirmButtonText: '打开视频',
    );
    if (file == null) return;
    await openPath(file.path, autoplay: true);
  }

  MediaItem? _remoteMediaForUrl(String url) {
    final key = normalizeDownloadUrl(url);
    if (key.isEmpty) return null;
    for (final item in _library) {
      if (item.isRemote && normalizeDownloadUrl(item.path) == key) {
        return item;
      }
    }
    return null;
  }

  /// Resolves [webpageUrl] to a single stream URL, records/reuses a persistent
  /// remote media item in the library and starts playing it.
  Future<void> playRemoteUrl({
    required String title,
    required String webpageUrl,
    String? streamUrl,
  }) async {
    final target = webpageUrl.trim();
    if (_isCurrentRemoteSource(target)) {
      _returnToPlayerKeepingCurrentPlayback();
      return;
    }
    setSection(AppSection.player);
    final direct = streamUrl ?? await _resolveDirectUrl(target);
    final now = DateTime.now().millisecondsSinceEpoch;
    final cleanTitle = title.trim().isEmpty ? '在线视频' : title.trim();
    final importedEpisode = _importedRemoteListForPath(target) != null;
    var item = _remoteMediaForUrl(target);
    if (item == null) {
      item = MediaItem(path: target, title: cleanTitle, lastPlayedAt: now);
      _library.insert(0, item);
    } else {
      // Imported remote episodes keep their structured `剧名 · 第N集` title so
      // the grouped library can still recognize them; webpage titles often
      // carry site suffixes or change between episodes.
      if (cleanTitle.isNotEmpty && !importedEpisode) item.title = cleanTitle;
      item.lastPlayedAt = now;
    }
    _db.upsertMedia(item);
    _reloadCollections();
    _setQueueForItem(item);
    await _openMedia(item, autoplay: true, streamUrl: direct);
    unawaited(_loadRemoteEpisodes(target));
    if (error == null) _setNotice('在线播放：${item.title}（已加入媒体库）');
  }

  VideoList? _importedRemoteListForPath(String path) {
    for (final list in videoLists) {
      if (!list.description.startsWith('网页解析导入')) continue;
      if (list.paths.contains(path)) return list;
    }
    return null;
  }

  Future<void> _openRemoteItem(
    MediaItem item, {
    required bool autoplay,
    bool switchSection = true,
    int? startAtMs,
    String? resolveLabel,
  }) async {
    item.lastPlayedAt = DateTime.now().millisecondsSinceEpoch;
    _db.upsertMedia(item);
    try {
      final direct = await _resolveDirectUrl(
        item.path,
        resolveLabel ?? '正在解析在线播放地址…',
      );
      await _openMedia(
        item,
        autoplay: autoplay,
        switchSection: switchSection,
        startAtMs: startAtMs,
        streamUrl: direct,
      );
      unawaited(_loadRemoteEpisodes(item.path));
      if (error == null) _setNotice('在线播放：${item.title}');
    } catch (exception) {
      final message =
          '在线播放解析失败：${exception.toString().replaceFirst('YtDlpException: ', '')}';
      error = message;
      loading = false;
      _notify();
      _setNotice(message);
    }
  }

  bool _reserveAutoRefresh(String source) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final recent = (_remoteAutoRefreshTimes[source] ?? const <int>[])
        .where((time) => now - time < 60000)
        .toList();
    if (recent.length >= 2) {
      _remoteAutoRefreshTimes[source] = recent;
      return false;
    }
    recent.add(now);
    _remoteAutoRefreshTimes[source] = recent;
    return true;
  }

  /// Resolves the current remote page again and reopens its stream at the
  /// current position. Used by the manual refresh button, F5, and automatic
  /// recovery after a stream error / early EOF. Normal clicks on the playing
  /// item never call this.
  Future<bool> refreshCurrentRemote({
    bool automatic = false,
    int? resumeAtMs,
  }) async {
    final media = current;
    if (media == null || !media.isRemote || _remoteRefreshInFlight) {
      return false;
    }
    final source = currentRemoteSourceUrl ?? media.path;
    if (automatic && !_reserveAutoRefresh(source)) return false;
    final resumeMs = math.max(0, resumeAtMs ?? position.inMilliseconds);
    final wasPlaying = automatic || playing || error != null;
    final savedLoopA = loopAms;
    final savedLoopB = loopBms;
    _remoteRefreshInFlight = true;
    try {
      WebPlaybackResolver.invalidate(media.path);
      await _openRemoteItem(
        media,
        autoplay: wasPlaying,
        switchSection: false,
        startAtMs: resumeMs,
        resolveLabel: automatic ? '正在自动刷新在线播放地址…' : '正在刷新在线播放地址…',
      );
      if (current?.path != media.path) return false;
      if (error == null) {
        if (resumeMs > 1500) {
          // Give libmpv a moment to receive the new duration and apply the
          // pending seek so the UI does not briefly sit at 00:00 after refresh.
          final seekDeadline = DateTime.now().add(const Duration(seconds: 8));
          while (DateTime.now().isBefore(seekDeadline)) {
            if (current?.path != media.path || error != null) break;
            if (_resumed && position.inMilliseconds > 0) break;
            await Future<void>.delayed(const Duration(milliseconds: 150));
          }
        }
        if (savedLoopA != null &&
            savedLoopB != null &&
            loopAms == null &&
            loopBms == null) {
          loopAms = savedLoopA;
          loopBms = savedLoopB;
        }
        if (!automatic) _remoteAutoRefreshTimes.remove(source);
        _setNotice(automatic ? '在线播放异常，已自动刷新播放地址并恢复播放' : '已刷新在线播放地址');
        return true;
      }
      _setNotice(
        automatic
            ? '自动刷新播放地址失败：${error ?? '请稍后重试'}'
            : '刷新播放地址失败：${error ?? '请稍后重试'}',
      );
      return false;
    } finally {
      _remoteRefreshInFlight = false;
      if (!automatic) {
        // Do not immediately auto-retry errors produced by a manual refresh
        // that just failed; leave the error visible for the user.
        _suppressAutoRefreshUntilMs =
            DateTime.now().millisecondsSinceEpoch + 2000;
      }
    }
  }

  Future<void> _autoRefreshRemoteAfterError() async {
    final media = current;
    if (media == null || !media.isRemote) return;
    final positionAtError = _remoteErrorPositionMs;
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (current?.path != media.path || error == null) return;
    if (_remoteRefreshInFlight) return;
    if (DateTime.now().millisecondsSinceEpoch < _suppressAutoRefreshUntilMs) {
      return;
    }
    // Some mpv errors are non-fatal while the picture keeps advancing; do not
    // interrupt healthy playback in that case.
    if (playing && position.inMilliseconds - positionAtError > 250) {
      return;
    }
    await refreshCurrentRemote(automatic: true);
  }

  void beginUrlResolve([String label = '正在解析链接…']) {
    _urlResolveDepth++;
    resolvingUrlLabel = label;
    _notify();
  }

  void endUrlResolve() {
    if (_urlResolveDepth > 0) _urlResolveDepth--;
    if (_urlResolveDepth == 0) resolvingUrlLabel = null;
    _notify();
  }

  Future<String> _resolveDirectUrl(
    String target, [
    String label = '正在解析在线播放地址…',
  ]) async {
    beginUrlResolve(label);
    try {
      return await YtDlpService.directUrl(target);
    } finally {
      endUrlResolve();
    }
  }

  /// Loads the episode list for the current remote webpage (if the resolver
  /// can discover one) and keeps the playback queue in the same order.
  Future<void> _loadRemoteEpisodes(String pageUrl) async {
    WebPlaybackSource? source;
    try {
      source = await WebPlaybackResolver.resolve(pageUrl);
    } catch (_) {}
    final media = current;
    if (media == null || !media.isRemote) return;
    if (normalizeDownloadUrl(media.path) != normalizeDownloadUrl(pageUrl)) {
      return;
    }
    final episodes = source?.episodes ?? const <WebPlaybackEpisode>[];
    remoteEpisodes = episodes;
    remoteSeriesTitle = source?.seriesTitle;
    if (episodes.isNotEmpty) {
      final key = normalizeDownloadUrl(media.path);
      final index = episodes.indexWhere(
        (episode) => normalizeDownloadUrl(episode.url) == key,
      );
      if (index >= 0) {
        _playQueue = episodes.map((episode) => episode.url).toList();
        _queueIndex = index;
        _queueListId = null;
      }
    }
    _notify();
  }

  /// Plays one episode from the current remote webpage's episode list.
  Future<void> playRemoteEpisode(WebPlaybackEpisode episode) async {
    if (_isCurrentRemoteSource(episode.url)) {
      _returnToPlayerKeepingCurrentPlayback();
      return;
    }
    WebPlaybackSource? source;
    beginUrlResolve('正在解析选集…');
    try {
      source = await WebPlaybackResolver.resolve(episode.url);
    } catch (_) {
      source = null;
    } finally {
      endUrlResolve();
    }
    final title = (source?.title ?? '').trim();
    await playRemoteUrl(
      title: title.isEmpty ? episode.label : title,
      webpageUrl: episode.url,
      streamUrl: source?.streamUrl,
    );
  }

  /// Imports every episode of a remote webpage as remote library items and a
  /// named video list. Existing remote items are reused; no video is downloaded.
  Future<VideoList> importRemoteSeries(WebPlaybackSource source) async {
    final episodes = source.episodes;
    if (episodes.isEmpty) {
      throw const WebPlaybackException('这个页面没有可导入的剧集列表。');
    }
    final rawTitle = (source.seriesTitle ?? '').trim();
    final seriesTitle = rawTitle.isNotEmpty
        ? rawTitle
        : (source.title.trim().isNotEmpty ? source.title.trim() : '网页剧集');
    final episodePaths = episodes.map((episode) => episode.url).toList();
    for (final list in videoLists) {
      if (list.title != seriesTitle ||
          list.paths.length != episodePaths.length) {
        continue;
      }
      var same = true;
      for (var i = 0; i < episodePaths.length; i++) {
        if (normalizeDownloadUrl(list.paths[i]) !=
            normalizeDownloadUrl(episodePaths[i])) {
          same = false;
          break;
        }
      }
      if (same) {
        if (list.description.startsWith('网页解析导入')) {
          var changed = false;
          for (final episode in episodes) {
            final existing = mediaAtPath(episode.url);
            if (existing == null) continue;
            final structured = '$seriesTitle · ${episode.label}';
            if (existing.title != structured) {
              existing.title = structured;
              _db.upsertMedia(existing);
              changed = true;
            }
          }
          if (changed) _reloadCollections();
        }
        _setNotice('已存在相同视频列表：${list.title}');
        return list;
      }
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    var listId = 'list-$now';
    var bump = 1;
    while (videoLists.any((list) => list.id == listId)) {
      listId = 'list-${now + bump++}';
    }
    for (final episode in episodes) {
      if (mediaAtPath(episode.url) != null) continue;
      final media = MediaItem(
        path: episode.url,
        title: '$seriesTitle · ${episode.label}',
        addedAt: now,
      );
      _library.add(media);
      _db.upsertMedia(media);
    }
    final list = VideoList(
      id: listId,
      title: seriesTitle,
      description: '网页解析导入 · 共 ${episodes.length} 集',
      createdAt: now,
      updatedAt: now,
      paths: episodePaths,
    );
    _db.createVideoList(list);
    _reloadCollections();
    _notify();
    _setNotice('已导入 ${episodes.length} 集到视频列表：$seriesTitle');
    return list;
  }

  Future<void> _openMedia(
    MediaItem item, {
    required bool autoplay,
    bool switchSection = true,
    int? startAtMs,
    String? streamUrl,
  }) async {
    if (_speedBeforeHold != null) {
      speed = _speedBeforeHold!;
      _speedBeforeHold = null;
    }
    if (recording) unawaited(stopRecording());
    if (current != null && current!.path != item.path) {
      _syncCurrentPosition();
      _persistMedia(current!);
    }

    current = item;
    currentVideoIsHdr = false;
    chapters = const [];
    diagnostics = null;
    firstFrameLatencyMs = null;
    _openStartedAt = null;
    _audioMemoryAppliedForPath = null;
    currentRemoteSourceUrl = item.isRemote ? item.path : null;
    currentRemoteStreamUrl = item.isRemote ? (streamUrl ?? item.path) : null;
    videoSurfaceRevision++;
    if (!item.isRemote) {
      remoteEpisodes = const [];
      remoteSeriesTitle = null;
    }
    if (item.isRemote || item.transient) {
      segments = PlaybackSegments();
      segmentsInherited = false;
      segmentsInheritedFrom = null;
    } else if (_db.hasSegments(item.path)) {
      segments = _db.loadSegments(item.path);
      segmentsInherited = false;
      segmentsInheritedFrom = null;
      _segmentInheritanceDisabled.remove(item.path);
    } else if (!_segmentInheritanceDisabled.contains(item.path)) {
      final source = _inheritedSegmentSource(item);
      if (source != null) {
        segments = _inheritedSegmentsFrom(source, item);
        segmentsInherited = true;
        segmentsInheritedFrom = source;
      } else {
        segments = PlaybackSegments();
        segmentsInherited = false;
        segmentsInheritedFrom = null;
      }
    } else {
      segments = PlaybackSegments();
      segmentsInherited = false;
      segmentsInheritedFrom = null;
    }
    loopAms = null;
    loopBms = null;
    _leaveLoopEditingState();
    position = Duration.zero;
    duration = Duration(milliseconds: item.durationMs);
    buffered = Duration.zero;
    // Reflect the requested autoplay state immediately. The surface-mount
    // recovery may read `playing` before mpv's async playing event arrives;
    // leaving this false caused the first library click to reopen paused.
    playing = autoplay;
    loading = true;
    error = null;
    notice = null;
    playbackEnded = false;
    sleepPaused = false;
    segmentEditing = false;
    noticeFilePath = null;
    noticeFileActionLabel = null;
    _cues.clear();
    subtitleName = null;
    subtitlePath = null;
    bookmarks = item.isRemote || item.transient
        ? []
        : _db.loadBookmarks(item.path);
    audioTracks = [];
    selectedAudioTrackId = null;
    _pendingResumeMs =
        startAtMs ??
        (resumePlayback && item.lastPositionMs > 0 ? item.lastPositionMs : 0);
    _resumed = _pendingResumeMs <= 0;
    if (switchSection) section = AppSection.player;
    _notify();

    if (!item.isRemote && !await File(item.path).exists()) {
      loading = false;
      error = '找不到文件：${item.path}';
      _notify();
      return;
    }

    try {
      _openStartedAt = DateTime.now();
      await player.open(
        Media(item.isRemote ? (streamUrl ?? item.path) : item.path),
        play: autoplay,
      );
      // Subtitles are parsed and rendered by the Flutter overlay; disable
      // mpv's automatic sidecar rendering so the same SRT is not drawn twice.
      await player.setSubtitleTrack(mk.SubtitleTrack.no());
      await applyCurrentVideoTone();
      await _applyAudioDelay();
      await _applyReplayGain();
      unawaited(_refreshVideoHdrAfterOpen(item.path));
      unawaited(_refreshChaptersAfterOpen(item.path));
      if (!item.isRemote && !item.transient) await _loadSubtitleFor(item);
      _lastSavedAt = DateTime.now();
      _persistMedia(item);
      loading = false;
      _notify();
    } catch (exception) {
      _openStartedAt = null;
      loading = false;
      playing = false;
      error = '无法打开视频：$exception';
      _notify();
    }
  }

  Future<void> _loadSubtitleFor(MediaItem item) async {
    SubtitleTrack? track;
    if (item.subtitlePath != null && await File(item.subtitlePath!).exists()) {
      track = await loadSubtitleFile(
        item.subtitlePath!,
        profile: subtitleProfileForPath(item.path),
      );
    }
    if (track == null && autoLoadSubtitles) {
      track = await findSidecarSubtitle(
        item.path,
        profile: subtitleProfileForPath(item.path),
      );
    }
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
    final media = current;
    if (media == null) {
      _setNotice('先打开一个视频，再导入字幕');
      return;
    }
    await importSubtitleFor(media);
  }

  /// Imports or replaces the SRT subtitle file attached to [media]. Works for
  /// any local library video, not only the currently playing one.
  Future<bool> importSubtitleFor(MediaItem media) async {
    if (media.isRemote) {
      _setNotice('在线播放的临时视频请先下载，再导入字幕');
      return false;
    }
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'SRT 字幕', extensions: ['srt']),
      ],
      confirmButtonText: '加载字幕',
    );
    if (file == null) return false;
    final track = await loadSubtitleFile(
      file.path,
      profile: subtitleProfileForPath(media.path),
    );
    if (track == null) {
      final message = '字幕无法解析：${p.basename(file.path)}。目前支持 SRT。';
      if (current?.path == media.path) {
        error = message;
      } else {
        _setNotice(message);
      }
      _notify();
      return false;
    }
    media.subtitlePath = file.path;
    _persistMedia(media);
    if (current?.path == media.path) {
      _cues
        ..clear()
        ..addAll(track.cues);
      subtitleName = track.name;
      subtitlePath = track.path;
      subtitlesEnabled = true;
      error = null;
      unawaited(_saveSettings());
    }
    _notify();
    _setNotice('已为「${media.title}」加载字幕：${track.name}');
    return true;
  }

  /// Detaches the subtitle file from [media] without deleting the SRT file.
  Future<void> clearSubtitleFor(MediaItem media) async {
    if (media.isRemote) return;
    media.subtitlePath = null;
    _persistMedia(media);
    if (current?.path == media.path) {
      _cues.clear();
      subtitleName = null;
      subtitlePath = null;
      _notify();
    } else {
      _notify();
    }
    _setNotice('已移除「${media.title}」挂载的字幕');
  }

  // ---------------------------------------------------------------------------
  // Playback controls
  // ---------------------------------------------------------------------------

  Future<void> togglePlay() async {
    if (current == null) {
      await openFilePicker();
      return;
    }
    if (playing) {
      await player.pause();
    } else {
      playbackEnded = false;
      sleepPaused = false;
      if (duration.inMilliseconds > 0 &&
          position.inMilliseconds >= duration.inMilliseconds - 300) {
        await player.seek(Duration.zero);
        position = Duration.zero;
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
    final ms = target.inMilliseconds
        .clamp(0, maxMs > 0 ? maxMs : target.inMilliseconds)
        .toInt();
    final safe = Duration(milliseconds: math.max(0, ms));
    playbackEnded = false;
    sleepPaused = false;
    position = safe;
    playheadTick.value++;
    await player.seek(safe);
    _notify();
  }

  Future<void> seekToFraction(double fraction) async {
    final total = duration.inMilliseconds;
    if (total <= 0) return;
    await seekTo(
      Duration(milliseconds: (total * fraction.clamp(0.0, 1.0)).round()),
    );
  }

  Future<void> seekBy(int seconds) async =>
      seekTo(position + Duration(seconds: seconds));

  Future<void> seekToCue(SubtitleCue cue) async =>
      seekTo(Duration(milliseconds: cue.startMs + 50));

  Future<void> seekByMilliseconds(int ms) async =>
      seekTo(position + Duration(milliseconds: ms));

  Future<void> selectAudioTrack(String id) async {
    if (current == null) return;
    AudioTrack? target;
    for (final track in player.state.tracks.audio) {
      if (track.id == id) {
        target = track;
        break;
      }
    }
    if (target == null) {
      _setNotice('音轨不可用');
      return;
    }
    try {
      await player.setAudioTrack(target);
      selectedAudioTrackId = id;
      await _rememberAudioTrack(target);
      _notify();
      String label = id;
      for (final option in audioTracks) {
        if (option.id == id) {
          label = option.label;
          break;
        }
      }
      _setNotice('已切换音轨：$label');
    } catch (exception) {
      _setNotice('切换音轨失败：$exception');
    }
  }

  String _audioTrackLabel(String id) {
    for (final option in audioTracks) {
      if (option.id == id) return option.label;
    }
    return id;
  }

  /// media_kit can report `auto` while paused even after the audio tracks are
  /// known; ask mpv for the resolved track id so UI chips and memory matching
  /// highlight/select the actual track. Best effort only.
  Future<void> _syncSelectedAudioTrackFromMpv() async {
    if (audioTracks.isEmpty) return;
    try {
      final dynamic native = player.platform;
      if (native == null) return;
      var id = '${await native.getProperty('current-tracks/audio/id')}'.trim();
      if (id.isEmpty || id == 'auto' || id == 'no') {
        id = '${await native.getProperty('aid')}'.trim();
      }
      if (id.isEmpty || id == 'auto' || id == 'no') return;
      if (!audioTracks.any((track) => track.id == id)) return;
      if (selectedAudioTrackId == id) return;
      selectedAudioTrackId = id;
      _notify();
    } catch (_) {
      // Older mpv builds may not expose these properties; track stream wins.
    }
  }

  /// Persists the selected audio track for local library media only. Remote
  /// and transient downloads keep the current selection in memory.
  Future<void> _rememberAudioTrack(AudioTrack track) async {
    final media = current;
    if (media == null || media.isRemote || media.transient) return;
    final candidates = player.state.tracks.audio
        .where((item) => item.id != 'auto' && item.id != 'no')
        .toList();
    final order = candidates.indexWhere((item) => item.id == track.id);
    final memory = AudioTrackMemory(
      trackId: track.id,
      language: (track.language ?? '').trim(),
      title: (track.title ?? '').trim(),
      order: order < 0 ? 0 : order,
    );
    _audioTrackPrefs[media.path] = memory;
    _audioMemoryAppliedForPath = media.path;
    try {
      _db.saveAudioTrackPreference(media.path, memory);
    } catch (_) {
      // Keep the in-memory preference even if the database write fails.
    }
  }

  Future<void> _restoreAudioTrackMemoryForCurrent() async {
    final media = current;
    if (media == null || media.isRemote || media.transient) return;
    final path = media.path;
    if (_audioMemoryAppliedForPath == path) return;
    final memory = _audioTrackPrefs[path];
    if (memory == null) {
      _audioMemoryAppliedForPath = path;
      return;
    }
    if (audioTracks.isEmpty) return;
    _audioMemoryAppliedForPath = path;
    final candidates = player.state.tracks.audio
        .where((item) => item.id != 'auto' && item.id != 'no')
        .toList();
    AudioTrack? match;
    for (final track in candidates) {
      if (track.id == memory.trackId) {
        match = track;
        break;
      }
    }
    if (match == null && memory.title.isNotEmpty) {
      final title = memory.title.toLowerCase();
      final language = memory.language.toLowerCase();
      for (final track in candidates) {
        final trackTitle = (track.title ?? '').trim().toLowerCase();
        final trackLanguage = (track.language ?? '').trim().toLowerCase();
        if (trackTitle == title &&
            (language.isEmpty || trackLanguage == language)) {
          match = track;
          break;
        }
      }
    }
    if (match == null && memory.language.isNotEmpty) {
      final language = memory.language.toLowerCase();
      final sameLanguage = candidates
          .where(
            (track) => (track.language ?? '').trim().toLowerCase() == language,
          )
          .toList();
      if (sameLanguage.isNotEmpty) {
        match = sameLanguage[memory.order.clamp(0, sameLanguage.length - 1)];
      }
    }
    if (match == null) return;
    final alreadySelected = player.state.track.audio.id == match.id;
    if (!alreadySelected) {
      try {
        await player.setAudioTrack(match);
      } catch (_) {
        return;
      }
    }
    final restored = match;
    selectedAudioTrackId = restored.id;
    final order = candidates.indexWhere((item) => item.id == restored.id);
    final updated = AudioTrackMemory(
      trackId: restored.id,
      language: (restored.language ?? '').trim(),
      title: (restored.title ?? '').trim(),
      order: order < 0 ? 0 : order,
    );
    if (updated != memory) {
      _audioTrackPrefs[path] = updated;
      try {
        _db.saveAudioTrackPreference(path, updated);
      } catch (_) {}
    }
    if (current?.path != path) return;
    _notify();
    if (!alreadySelected) {
      _setNotice('已恢复上次音轨：${_audioTrackLabel(restored.id)}');
    }
  }

  /// Steps one frame forward (>0) or backward (<0). Pauses first, reads the
  /// container frame rate from mpv (`container-fps`, falling back to 30 fps)
  /// and performs an exact seek. This is more reliable than mpv's
  /// `frame-back-step`, which can leave the reported position unchanged.
  Future<void> stepFrame(int direction) async {
    if (current == null) return;
    try {
      if (playing) {
        try {
          await player.pause();
        } catch (_) {}
        await Future<void>.delayed(const Duration(milliseconds: 60));
      }
      var fps = 30.0;
      try {
        final dynamic native = player.platform;
        final raw = await native.getProperty('container-fps');
        final parsed = double.tryParse('$raw'.trim());
        if (parsed != null && parsed >= 1 && parsed <= 240) fps = parsed;
      } catch (_) {}
      final frameMs = (1000 / fps).round().clamp(10, 200);
      final baseMs = math.max(
        position.inMilliseconds,
        player.state.position.inMilliseconds,
      );
      final maxMs = duration.inMilliseconds > 0
          ? duration.inMilliseconds
          : baseMs + frameMs;
      final target = (baseMs + frameMs * direction).clamp(0, maxMs).toInt();
      await seekTo(Duration(milliseconds: target));
      _setNotice(direction >= 0 ? '前进 1 帧' : '后退 1 帧');
    } catch (_) {
      await seekTo(position + Duration(milliseconds: 33 * direction));
    }
  }

  /// Mutes playback without changing the volume value, and restores the
  /// previous level on the next tap. The slider and persisted volume stay put.
  Future<void> toggleMute() async {
    if (volumeMuted) {
      final target = _volumeBeforeMute > 0.001 ? _volumeBeforeMute : 1.0;
      volumeMuted = false;
      volume = target;
      await player.setVolume(playerVolumeFromNormalized(volume));
      unawaited(_saveSettings());
      _notify();
      _setNotice('已恢复音量：${(volume * 100).round()}%');
      return;
    }
    if (volume > 0.001) _volumeBeforeMute = volume;
    volumeMuted = true;
    await player.setVolume(0);
    _notify();
    _setNotice('已静音（再次点击恢复 ${(_volumeBeforeMute * 100).round()}%）');
  }

  Future<void> setVolume(double value) async {
    volume = value.clamp(0.0, 1.0);
    if (volume > 0.001) {
      _volumeBeforeMute = volume;
      volumeMuted = false;
    } else {
      volumeMuted = true;
    }
    await player.setVolume(playerVolumeFromNormalized(volume));
    unawaited(_saveSettings());
    _notify();
  }

  Future<void> adjustVolumeByScroll(double scrollDeltaY) async {
    if (scrollDeltaY == 0) return;
    int notches;
    if (scrollDeltaY.abs() >= 30) {
      // Discrete mouse-wheel notch: Windows Flutter reports ~50, other
      // platforms may report ~120; treat one event as one 5% notch.
      _scrollVolumeAccumulator = 0;
      notches = scrollDeltaY < 0 ? 1 : -1;
    } else {
      // High-resolution trackpad / smooth scrolling: accumulate small deltas.
      _scrollVolumeAccumulator -= scrollDeltaY;
      if (_scrollVolumeAccumulator.abs() < 40) return;
      notches = (_scrollVolumeAccumulator / 40).truncate();
      _scrollVolumeAccumulator -= notches * 40;
    }
    final next = volumeAfterNotch(volume, notches);
    if ((next - volume).abs() < 0.001 && !volumeMuted) return;
    await setVolume(next);
    _setNotice('音量 ${(next * 100).round()}%');
  }

  /// Keyboard volume step: 5% per press, matching one mouse-wheel notch.
  Future<void> adjustVolumeByStep(int steps) async {
    if (steps == 0) return;
    final next = volumeAfterNotch(volume, steps);
    if ((next - volume).abs() < 0.001 && !volumeMuted) return;
    await setVolume(next);
    _setNotice('音量 ${(next * 100).round()}%');
  }

  /// Sets playback speed within 0.25x–3.0x (0.05x granularity). When [persist]
  /// is false the new speed is previewed live (used while dragging the slider)
  /// without writing app settings on every tick.
  Future<void> setSpeed(double value, {bool persist = true}) async {
    if (holdingSpeed) return;
    final normalized =
        (value.clamp(0.25, 3.0).toDouble() * 100).round() / 100.0;
    speed = normalized;
    try {
      await player.setRate(speed);
    } catch (_) {}
    if (persist) {
      await _saveSettings();
      _setNotice('播放速度：${formatPlaybackSpeed(speed)}');
    }
    _notify();
  }

  Future<void> cycleSpeed() async {
    if (holdingSpeed) return;
    const speeds = [0.75, 1.0, 1.25, 1.5, 2.0];
    final index = speeds.indexOf(speed);
    await setSpeed(speeds[(index + 1) % speeds.length]);
  }

  /// Long-press on the video temporarily speeds playback to 2× without
  /// persisting it; [endSpeedHold] restores the previous speed.
  Future<void> startSpeedHold() async {
    if (current == null || _speedBeforeHold != null) return;
    _speedBeforeHold = speed;
    speed = 2.0;
    try {
      await player.setRate(speed);
    } catch (_) {}
    _notify();
  }

  Future<void> endSpeedHold() async {
    final previous = _speedBeforeHold;
    if (previous == null) return;
    _speedBeforeHold = null;
    speed = previous;
    try {
      await player.setRate(speed);
    } catch (_) {}
    _notify();
    _setNotice('已恢复 ${formatPlaybackSpeed(speed)}');
  }

  // ---------------------------------------------------------------------------
  // Audio delay / ReplayGain (global playback preferences)
  // ---------------------------------------------------------------------------

  Future<void> _applyAudioDelay() async {
    try {
      final dynamic native = player.platform;
      if (native == null) return;
      await native.setProperty(
        'audio-delay',
        (audioDelayMs / 1000).toStringAsFixed(3),
      );
    } catch (_) {
      // Older/unsupported platforms keep playing without audio delay control.
    }
  }

  Future<void> _applyReplayGain() async {
    try {
      final dynamic native = player.platform;
      if (native == null) return;
      await native.setProperty('replaygain', replayGainMode.mpvValue);
      await native.setProperty(
        'replaygain-clip',
        replayGainMode == ReplayGainMode.off ? 'no' : 'yes',
      );
    } catch (_) {
      // ReplayGain depends on the bundled libmpv build.
    }
  }

  Future<void> setAudioDelayMs(int value) async {
    final next = value.clamp(-5000, 5000).toInt();
    if (next == audioDelayMs) return;
    audioDelayMs = next;
    await _applyAudioDelay();
    await _saveSettings();
    _notify();
    _setNotice(
      next == 0
          ? '音频延迟已归零'
          : '音频延迟：${formatAudioDelayMs(next)}（${next > 0 ? '声音更晚' : '声音更早'}）',
    );
  }

  Future<void> adjustAudioDelay(int deltaMs) =>
      setAudioDelayMs(audioDelayMs + deltaMs);

  Future<void> resetAudioDelay() => setAudioDelayMs(0);

  Future<void> setReplayGainMode(ReplayGainMode mode) async {
    if (replayGainMode == mode) return;
    replayGainMode = mode;
    await _applyReplayGain();
    await _saveSettings();
    _notify();
    _setNotice(
      mode == ReplayGainMode.off
          ? 'ReplayGain 已关闭'
          : 'ReplayGain：${mode.label}（仅对带标签文件生效）',
    );
  }

  // ---------------------------------------------------------------------------
  // Embedded chapters (read-only, memory only)
  // ---------------------------------------------------------------------------

  Future<void> _refreshChaptersAfterOpen(String path) async {
    for (final delay in const [
      Duration(milliseconds: 350),
      Duration(milliseconds: 900),
    ]) {
      await Future<void>.delayed(delay);
      if (current?.path != path) return;
      await refreshCurrentChapters();
      if (chapters.isNotEmpty) return;
    }
  }

  /// Reads `chapter-list/count` and each chapter's title/time from libmpv.
  /// Titles are optional; missing titles become `第 N 章`. Empty results clear
  /// the list without showing an error.
  Future<void> refreshCurrentChapters() async {
    final path = current?.path;
    if (path == null) {
      if (chapters.isNotEmpty) {
        chapters = const [];
        _notify();
      }
      return;
    }
    try {
      final dynamic native = player.platform;
      if (native == null) return;
      final countRaw = await native.getProperty('chapter-list/count');
      final count = int.tryParse('$countRaw'.trim()) ?? 0;
      final loaded = <PlaybackChapter>[];
      for (var i = 0; i < count && i < 1000; i++) {
        final titleRaw = await native.getProperty('chapter-list/$i/title');
        final timeRaw = await native.getProperty('chapter-list/$i/time');
        final seconds = double.tryParse('$timeRaw'.trim()) ?? 0;
        loaded.add(
          PlaybackChapter(
            index: i,
            title: '$titleRaw'.trim(),
            timeMs: (seconds * 1000).round().clamp(0, 1 << 40).toInt(),
          ),
        );
      }
      if (current?.path != path) return;
      loaded.sort((a, b) => a.timeMs.compareTo(b.timeMs));
      chapters = [
        for (var i = 0; i < loaded.length; i++)
          PlaybackChapter(
            index: i,
            title: loaded[i].title,
            timeMs: loaded[i].timeMs,
          ),
      ];
      _notify();
    } catch (_) {
      if (current?.path == path && chapters.isNotEmpty) {
        chapters = const [];
        _notify();
      }
    }
  }

  Future<void> goToChapter(PlaybackChapter chapter) async {
    await seekTo(Duration(milliseconds: chapter.timeMs));
    _setNotice('章节：${chapter.displayTitle}');
  }

  Future<void> goToNextChapter() async {
    final chapter = nextChapter;
    if (chapter == null) {
      _setNotice(chapters.isEmpty ? '当前视频没有内嵌章节' : '已是最后一章');
      return;
    }
    await goToChapter(chapter);
  }

  Future<void> goToPreviousChapter() async {
    final chapter = previousChapter;
    if (chapter == null) {
      _setNotice(chapters.isEmpty ? '当前视频没有内嵌章节' : '已是第一章');
      return;
    }
    await goToChapter(chapter);
  }

  // ---------------------------------------------------------------------------
  // Playback diagnostics (read-only, no paths/titles)
  // ---------------------------------------------------------------------------

  Future<PlaybackDiagnostics> readPlaybackDiagnostics() async {
    Future<String> read(String key) async {
      try {
        final dynamic native = player.platform;
        if (native == null) return '';
        final value = await native.getProperty(key);
        return '$value'.trim();
      } catch (_) {
        return '';
      }
    }

    int parseInt(String value) {
      final parsed = num.tryParse(value.trim());
      return parsed == null || !parsed.isFinite ? 0 : parsed.toInt();
    }

    String cleanCodec(String value) =>
        value.replaceAll(RegExp(r'\s+\(\(null\)\)$'), '').trim();

    final values = <String, String>{};
    for (final key in const [
      'hwdec-current',
      'hwdec',
      'current-vo',
      'video-params/pixelformat',
      'video-params/primaries',
      'video-params/gamma',
      'video-params/sig-peak',
      'video-codec',
      'audio-codec',
      'container-fps',
      'estimated-vf-fps',
      'frame-drop-count',
      'decoder-frame-drop-count',
      'width',
      'height',
      'audio-params/channel-count',
    ]) {
      values[key] = await read(key);
    }
    final snapshot = PlaybackDiagnostics(
      hwdecCurrent: values['hwdec-current'] ?? '',
      hwdecRequested: values['hwdec'] ?? '',
      vo: values['current-vo'] ?? '',
      pixelFormat: values['video-params/pixelformat'] ?? '',
      primaries: values['video-params/primaries'] ?? '',
      gamma: values['video-params/gamma'] ?? '',
      sigPeak: values['video-params/sig-peak'] ?? '',
      videoCodec: cleanCodec(values['video-codec'] ?? ''),
      audioCodec: cleanCodec(values['audio-codec'] ?? ''),
      containerFps: values['container-fps'] ?? '',
      estimatedVfFps: values['estimated-vf-fps'] ?? '',
      frameDrops: parseInt(values['frame-drop-count'] ?? ''),
      decoderDrops: parseInt(values['decoder-frame-drop-count'] ?? ''),
      width: parseInt(values['width'] ?? ''),
      height: parseInt(values['height'] ?? ''),
      audioChannels: parseInt(values['audio-params/channel-count'] ?? ''),
      firstFrameMs: firstFrameLatencyMs,
      isHdr: currentVideoIsHdr,
    );
    diagnostics = snapshot;
    _notify();
    return snapshot;
  }

  void toggleSubtitles() {
    if (!hasSubtitles) {
      _setNotice('还没有可显示的字幕，可导入 SRT 或到字幕工坊生成');
      return;
    }
    subtitlesEnabled = !subtitlesEnabled;
    unawaited(_saveSettings());
    _notify();
    _setNotice(subtitlesEnabled ? '字幕已显示' : '字幕已隐藏');
  }

  Future<void> setLoopMode(PlaybackLoopMode mode) async {
    if (loopMode == mode) return;
    loopMode = mode;
    if (mode == PlaybackLoopMode.list) {
      final queue = _playQueue;
      if (queue == null || queue.isEmpty || !queue.contains(current?.path)) {
        _reseedQueueForCurrent();
      }
    }
    await _saveSettings();
    _notify();
    _setNotice(switch (mode) {
      PlaybackLoopMode.off => '不循环：当前视频播完暂停',
      PlaybackLoopMode.list => '列表循环已开启：播完自动下一集，最后一集回到第一集',
      PlaybackLoopMode.single => '单视频循环已开启：当前视频播完自动重播',
    });
  }

  Future<void> cycleLoopMode() => setLoopMode(loopMode.next);

  /// Backwards-compatible two-state helper (true → list loop, false → off).
  Future<void> setLoopPlaylist(bool value) =>
      setLoopMode(value ? PlaybackLoopMode.list : PlaybackLoopMode.off);

  Future<void> toggleLoopPlaylist() => setLoopMode(
    loopMode == PlaybackLoopMode.off
        ? PlaybackLoopMode.list
        : PlaybackLoopMode.off,
  );

  Future<void> setAutoLoadSubtitles(bool value) async {
    if (autoLoadSubtitles == value) return;
    autoLoadSubtitles = value;
    await _saveSettings();
    final media = current;
    if (value && media != null && !media.isRemote && _cues.isEmpty) {
      await _loadSubtitleFor(media);
    }
    _setNotice(value ? '已开启同目录字幕自动加载' : '已关闭同目录字幕自动加载');
  }

  Future<void> setResumePlayback(bool value) async {
    if (resumePlayback == value) return;
    resumePlayback = value;
    await _saveSettings();
    _setNotice(value ? '已开启继续上次播放位置' : '已关闭继续上次播放位置');
  }

  Future<void> setScreenshotWithSubtitles(bool value) async {
    if (screenshotWithSubtitles == value) return;
    screenshotWithSubtitles = value;
    await _saveSettings();
    _setNotice(value ? '截图将包含字幕' : '截图将不包含字幕');
  }

  // ---------------------------------------------------------------------------
  // Player tools: screenshot, intro/outro skip, A-B loop
  // ---------------------------------------------------------------------------

  void _applyPlayerTools() {
    if (_applyingSkip || !playing || current == null || segmentEditing) return;
    final ms = position.inMilliseconds;
    if (loopAms != null && loopBms != null) {
      if (ms >= loopBms!) {
        _applyingSkip = true;
        unawaited(
          player
              .seek(Duration(milliseconds: loopAms!))
              .whenComplete(() => _applyingSkip = false),
        );
      }
      return;
    }
    final currentDuration = duration.inMilliseconds > 0
        ? duration.inMilliseconds
        : (current?.durationMs ?? 0);
    final introEnd =
        currentDuration > 0 && segments.introEndMs > currentDuration
        ? currentDuration
        : segments.introEndMs;
    if (segments.skipIntro &&
        segments.hasIntro &&
        introEnd > segments.introStartMs &&
        ms >= segments.introStartMs &&
        ms < introEnd) {
      _applyingSkip = true;
      unawaited(
        player
            .seek(Duration(milliseconds: introEnd))
            .whenComplete(() => _applyingSkip = false),
      );
      _setNotice('已跳过片头');
      return;
    }
    final outroStart = segments.resolvedOutroStartMs(currentDuration);
    final outroEnd = segments.resolvedOutroEndMs(currentDuration);
    if (segments.skipOutro &&
        segments.hasOutro &&
        outroEnd > outroStart &&
        ms >= outroStart &&
        ms < outroEnd) {
      _applyingSkip = true;
      unawaited(
        player
            .seek(Duration(milliseconds: outroEnd))
            .whenComplete(() => _applyingSkip = false),
      );
      _setNotice('已跳过片尾');
    }
  }

  Future<void> saveCurrentSegments(PlaybackSegments value) async {
    final media = current;
    if (media == null) return;
    if (media.isRemote) {
      segments = value;
      _notify();
      _setNotice('片头片尾已应用（在线播放不持久化）');
      return;
    }
    await saveSegmentsFor(media, value);
  }

  Future<void> resetCurrentSegments() async {
    final media = current;
    if (media == null) return;
    if (media.isRemote) {
      segments = PlaybackSegments();
      _notify();
      _setNotice('已清除片头片尾设置');
      return;
    }
    await resetSegmentsFor(media);
  }

  bool hasOwnSegments(MediaItem media) =>
      !media.isRemote && !media.transient && _db.hasSegments(media.path);

  bool _segmentsMeaningful(PlaybackSegments value) =>
      value.hasIntro || value.hasOutro || value.skipIntro || value.skipOutro;

  /// Returns the saved intro/outro of another episode in the same series.
  /// Episodes before the current one are preferred (binge-watching order);
  /// otherwise any other saved episode in the series is used.
  MediaItem? _inheritedSegmentSource(MediaItem item) {
    final seriesId = item.seriesId;
    if (seriesId == null) return null;
    final episodes = episodesForSeries(seriesId);
    if (episodes.length < 2) return null;
    final index = episodes.indexWhere((episode) => episode.path == item.path);
    if (index < 0) return null;
    final candidates = segmentFallbackCandidates(
      episodes.map((episode) => episode.path).toList(),
      item.path,
    );
    for (final path in candidates) {
      MediaItem? candidate;
      for (final episode in episodes) {
        if (episode.path == path) {
          candidate = episode;
          break;
        }
      }
      if (candidate == null) continue;
      if (_db.hasSegments(candidate.path) &&
          _segmentsMeaningful(_db.loadSegments(candidate.path))) {
        return candidate;
      }
    }
    return null;
  }

  /// Loads inherited intro/outro settings and adapts an older explicit outro
  /// end to the target episode. A previous "end of video" value becomes the
  /// target's own duration instead of cutting a longer episode short, and a
  /// value longer than the target is clamped. New values should store 0
  /// (to-end) and need no adaptation.
  PlaybackSegments _inheritedSegmentsFrom(MediaItem source, MediaItem target) {
    final value = _db.loadSegments(source.path);
    final targetTotal = target.durationMs;
    if (value.outroDurationMs <= 0 && value.outroEndMs > 0) {
      final sourceTotal = source.durationMs;
      final wasAtEnd =
          sourceTotal > 0 && value.outroEndMs >= sourceTotal - 1500;
      if (targetTotal > 0 && (wasAtEnd || value.outroEndMs > targetTotal)) {
        value.outroEndMs = targetTotal;
      }
    }
    if (targetTotal > 0) {
      if (value.outroStartMs > targetTotal) value.outroStartMs = targetTotal;
      if (value.introEndMs > targetTotal) value.introEndMs = targetTotal;
    }
    return value;
  }

  /// The saved or inherited intro/outro used for [media]. Inherited values
  /// are only a temporary fallback and are never written to the episode.
  PlaybackSegments segmentsFor(MediaItem media) {
    if (media.isRemote || media.transient) return PlaybackSegments();
    if (current?.path == media.path) return segments;
    if (_db.hasSegments(media.path)) return _db.loadSegments(media.path);
    if (_segmentInheritanceDisabled.contains(media.path)) {
      return PlaybackSegments();
    }
    final source = _inheritedSegmentSource(media);
    return source == null
        ? PlaybackSegments()
        : _inheritedSegmentsFrom(source, media);
  }

  /// Non-null when [media] is currently showing inherited intro/outro values
  /// from another episode of the same series.
  MediaItem? inheritedSegmentsSourceFor(MediaItem media) {
    if (media.isRemote || media.transient) return null;
    if (_db.hasSegments(media.path)) return null;
    if (_segmentInheritanceDisabled.contains(media.path)) return null;
    if (current?.path == media.path) {
      return segmentsInherited ? segmentsInheritedFrom : null;
    }
    return _inheritedSegmentSource(media);
  }

  /// Saves intro/outro for one specific video. Saving turns any inherited
  /// values into a real per-video setting.
  Future<void> saveSegmentsFor(MediaItem media, PlaybackSegments value) async {
    if (media.isRemote || media.transient) {
      _setNotice('在线播放的临时视频不支持保存片头片尾');
      return;
    }
    if (current?.path == media.path) {
      segments = value;
      segmentsInherited = false;
      segmentsInheritedFrom = null;
    }
    _segmentInheritanceDisabled.remove(media.path);
    _db.saveSegments(media.path, value);
    _notify();
    _setNotice('已保存「${media.title}」的片头片尾（按视频单独保存）');
  }

  /// Clears this video's own setting. For this session it also opts out of
  /// inheriting another episode's values, without writing anything to disk.
  Future<void> resetSegmentsFor(MediaItem media) async {
    if (media.isRemote || media.transient) return;
    final hadOwn = _db.hasSegments(media.path);
    if (hadOwn) _db.deleteSegments(media.path);
    _segmentInheritanceDisabled.add(media.path);
    if (current?.path == media.path) {
      segments = PlaybackSegments();
      segmentsInherited = false;
      segmentsInheritedFrom = null;
    }
    _notify();
    _setNotice(hadOwn ? '已清除「${media.title}」的片头片尾设置' : '本次播放不使用继承的片头片尾');
  }

  void setLoopPointA() {
    _leaveLoopEditingState();
    loopAms = position.inMilliseconds;
    if (loopBms != null && loopBms! <= loopAms!) loopBms = null;
    _notify();
    _setNotice('A 点已设为 ${_clockMs(loopAms!)}');
  }

  void setLoopPointB() {
    _leaveLoopEditingState();
    if (loopAms == null) {
      setLoopPointA();
      return;
    }
    if (position.inMilliseconds <= loopAms! + 300) {
      _setNotice('B 点需要晚于 A 点，请先播放或拖动一段');
      return;
    }
    loopBms = position.inMilliseconds;
    _notify();
    _setNotice('A-B 循环已开启：${_clockMs(loopAms!)} → ${_clockMs(loopBms!)}');
  }

  void clearLoop() {
    _leaveLoopEditingState();
    loopAms = null;
    loopBms = null;
    _notify();
    _setNotice('已清除 A-B 循环');
  }

  void _leaveLoopEditingState() {
    loopEditing = false;
    _loopABeforeEdit = null;
    _loopBBeforeEdit = null;
  }

  /// Enters the inline A-B editor: the player timeline shows draggable A and B
  /// handles, pauses playback, and previews the frame under each handle.
  Future<void> beginLoopEditing() async {
    if (current == null) {
      _setNotice('请先打开一个视频');
      return;
    }
    final total = duration.inMilliseconds;
    if (total <= kMinLoopGapMs * 2) {
      _setNotice('当前视频时长不足，无法设置 A-B 点');
      return;
    }
    if (loopEditing) {
      _notify();
      return;
    }
    if (segmentEditing) cancelSegmentEditing(silent: true);
    final draft = initialLoopDraft(
      totalMs: total,
      positionMs: position.inMilliseconds,
      aMs: loopAms,
      bMs: loopBms,
    );
    _loopABeforeEdit = loopAms;
    _loopBBeforeEdit = loopBms;
    loopAms = draft.aMs;
    loopBms = draft.bMs;
    loopEditing = true;
    if (playing) await pause();
    _notify();
  }

  Future<void> setDownloadConcurrency(int value) async {
    final next = value.clamp(1, 4).toInt();
    if (downloadConcurrency == next) return;
    downloadConcurrency = next;
    await _saveSettings();
    _notify();
    unawaited(_scheduleDownloads());
  }

  Future<void> setDownloadFragments(int value) async {
    final next = value.clamp(1, 8).toInt();
    if (downloadFragments == next) return;
    downloadFragments = next;
    await _saveSettings();
    _notify();
  }

  /// Updates the live A/B draft while a handle is dragged on the timeline.
  void updateLoopDraft({int? aMs, int? bMs}) {
    if (!loopEditing) return;
    final total = duration.inMilliseconds;
    if (total <= kMinLoopGapMs * 2) return;
    var a = loopAms ?? 0;
    var b = loopBms ?? total;
    if (aMs != null) a = clampLoopA(aMs, b, total);
    if (bMs != null) b = clampLoopB(bMs, a, total);
    if (a == loopAms && b == loopBms) return;
    loopAms = a;
    loopBms = b;
    _notify();
  }

  /// Confirms the inline A-B draft and enables looping.
  Future<void> commitLoopEditing() async {
    if (!loopEditing) return;
    final a = loopAms;
    final b = loopBms;
    _leaveLoopEditingState();
    _notify();
    if (a == null || b == null) return;
    if (position.inMilliseconds < a || position.inMilliseconds > b) {
      await seekTo(Duration(milliseconds: a));
    }
    final seconds = ((b - a) / 1000).toStringAsFixed(1);
    _setNotice('A-B 循环已开启：${_clockMs(a)} → ${_clockMs(b)} · $seconds 秒');
  }

  /// Cancels inline editing and restores the previous A/B points.
  void cancelLoopEditing() {
    if (!loopEditing) return;
    loopAms = _loopABeforeEdit;
    loopBms = _loopBBeforeEdit;
    _leaveLoopEditingState();
    _notify();
    _setNotice('已取消 A-B 点调整');
  }

  // ---------------------------------------------------------------------------
  // Inline intro/outro editing
  // ---------------------------------------------------------------------------

  /// Enters the inline intro/outro editor on the real player timeline. The
  /// video is paused and the timeline shows draggable "头" (intro end) and
  /// "尾" (outro start) handles, with the same hover frame preview as A-B.
  /// [initial] lets the exact-time dialog hand over unsaved field values.
  Future<void> beginSegmentEditing({PlaybackSegments? initial}) async {
    final media = current;
    if (media == null) {
      _setNotice('请先打开一个视频');
      return;
    }
    if (media.isRemote || media.transient) {
      _setNotice('在线播放的临时视频请先下载，再设置片头片尾');
      return;
    }
    final total = duration.inMilliseconds > 0
        ? duration.inMilliseconds
        : media.durationMs;
    if (total <= 0) {
      _setNotice('视频时长尚未读取，请稍后再试');
      return;
    }
    if (loopEditing) cancelLoopEditing();
    if (segmentEditing) {
      _notify();
      return;
    }
    final seed = initial ?? segmentsFor(media);
    var intro = seed.introStartMs > 0
        ? seed.introEndMs - seed.introStartMs
        : seed.introEndMs;
    var outro = seed.outroDurationMs;
    if (outro <= 0 && seed.hasOutro) {
      final end = seed.outroEndMs > 0 && seed.outroEndMs <= total
          ? seed.outroEndMs
          : total;
      final start = seed.outroStartMs.clamp(0, total).toInt();
      outro = math.max(0, end - start);
    }
    intro = intro.clamp(0, total).toInt();
    outro = outro.clamp(0, total).toInt();
    if (intro + outro > total) outro = math.max(0, total - intro);
    segmentDraftIntroEndMs = intro;
    segmentDraftOutroDurationMs = outro;
    segmentDraftSkipIntro = seed.skipIntro;
    segmentDraftSkipOutro = seed.skipOutro;
    segmentEditing = true;
    if (playing) await pause();
    _notify();
    _setNotice('拖动进度条上的「头 / 尾」选点，悬停或拖动可看帧预览');
  }

  /// Updates the live inline draft. Intro and outro lengths are clamped so
  /// they can never overlap; skip toggles can be changed in the same editor.
  void updateSegmentDraft({
    int? introEndMs,
    int? outroDurationMs,
    bool? skipIntro,
    bool? skipOutro,
  }) {
    if (!segmentEditing) return;
    final total = duration.inMilliseconds > 0
        ? duration.inMilliseconds
        : (current?.durationMs ?? 0);
    if (total <= 0) return;
    var intro = segmentDraftIntroEndMs.clamp(0, total).toInt();
    var outro = segmentDraftOutroDurationMs.clamp(0, total).toInt();
    if (introEndMs != null) {
      intro = introEndMs.clamp(0, math.max(0, total - outro)).toInt();
    }
    if (outroDurationMs != null) {
      outro = outroDurationMs.clamp(0, math.max(0, total - intro)).toInt();
    }
    var changed = false;
    if (intro != segmentDraftIntroEndMs) {
      segmentDraftIntroEndMs = intro;
      changed = true;
    }
    if (outro != segmentDraftOutroDurationMs) {
      segmentDraftOutroDurationMs = outro;
      changed = true;
    }
    if (skipIntro != null && skipIntro != segmentDraftSkipIntro) {
      segmentDraftSkipIntro = skipIntro;
      changed = true;
    }
    if (skipOutro != null && skipOutro != segmentDraftSkipOutro) {
      segmentDraftSkipOutro = skipOutro;
      changed = true;
    }
    if (changed) _notify();
  }

  /// Saves the inline draft as the two-point relative representation.
  Future<void> commitSegmentEditing() async {
    if (!segmentEditing) return;
    final media = current;
    segmentEditing = false;
    if (media == null) {
      _notify();
      return;
    }
    final total = duration.inMilliseconds > 0
        ? duration.inMilliseconds
        : media.durationMs;
    final intro = total > 0
        ? segmentDraftIntroEndMs.clamp(0, total).toInt()
        : math.max(0, segmentDraftIntroEndMs);
    final outro = total > 0
        ? segmentDraftOutroDurationMs
              .clamp(0, math.max(0, total - intro))
              .toInt()
        : math.max(0, segmentDraftOutroDurationMs);
    final value = PlaybackSegments(
      introStartMs: 0,
      introEndMs: intro,
      outroStartMs: total > 0 && outro > 0 ? total - outro : 0,
      outroEndMs: 0,
      outroDurationMs: outro,
      skipIntro: segmentDraftSkipIntro,
      skipOutro: segmentDraftSkipOutro,
    );
    await saveSegmentsFor(media, value);
  }

  /// Leaves the inline editor without saving. [silent] is used when opening
  /// the precise-time dialog so the inline draft is not applied.
  void cancelSegmentEditing({bool silent = false}) {
    if (!segmentEditing) return;
    segmentEditing = false;
    _notify();
    if (!silent) _setNotice('已取消片头片尾调整');
  }

  // ---------------------------------------------------------------------------
  // Sleep timer
  // ---------------------------------------------------------------------------

  void startSleepTimer(Duration duration) {
    _sleepTimer?.cancel();
    sleepAtEnd = false;
    sleepPaused = false;
    sleepEndsAt = DateTime.now().add(duration);
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final ends = sleepEndsAt;
      if (ends == null) return;
      if (!DateTime.now().isBefore(ends)) {
        unawaited(_triggerSleep('睡眠定时已到'));
      } else {
        _notify();
      }
    });
    _notify();
    _setNotice('睡眠定时：${duration.inMinutes} 分钟后暂停播放');
  }

  void setSleepAtEnd() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    sleepEndsAt = null;
    sleepAtEnd = true;
    sleepPaused = false;
    _notify();
    _setNotice('当前视频播放完后将暂停');
  }

  void cancelSleepTimer() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    sleepEndsAt = null;
    sleepAtEnd = false;
    sleepPaused = false;
    _notify();
    _setNotice('已取消睡眠定时');
  }

  Future<void> _triggerSleep(String message) async {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    sleepEndsAt = null;
    sleepAtEnd = false;
    sleepPaused = true;
    if (playing) {
      try {
        await player.pause();
      } catch (_) {}
    }
    _notify();
    _setNotice('$message，已暂停播放');
  }

  // ---------------------------------------------------------------------------
  // Subtitle timing & appearance
  // ---------------------------------------------------------------------------

  Future<void> setSubtitleDelay(int delayMs) async {
    subtitleDelayMs = delayMs.clamp(-30000, 30000).toDouble();
    _notify();
    await _saveSettings();
    _setNotice('字幕延迟 ${formatSubtitleDelay(subtitleDelayMs)}');
  }

  Future<void> adjustSubtitleDelay(int deltaMs) =>
      setSubtitleDelay(subtitleDelayMs.round() + deltaMs);

  Future<void> resetSubtitleDelay() async {
    subtitleDelayMs = 0;
    _notify();
    await _saveSettings();
    _setNotice('字幕延迟已归零');
  }

  /// Live-updates the preview while a slider is being dragged; call
  /// [saveSubtitleStyle] on release to persist and notify the rest of the app.
  void previewSubtitleFontSize(double value) {
    subtitleFontSize = value.clamp(16, 44).toDouble();
    playheadTick.value++;
  }

  void previewSubtitlePosition(double value) {
    subtitlePosition = value.clamp(0, 100).toDouble();
    playheadTick.value++;
  }

  Future<void> saveSubtitleStyle() async {
    _notify();
    await _saveSettings();
  }

  Future<void> setSubtitleOutline(bool value) async {
    if (subtitleOutline == value) return;
    subtitleOutline = value;
    _notify();
    await _saveSettings();
    _setNotice(value ? '字幕描边已开启' : '字幕描边已关闭');
  }

  Future<void> setSubtitleAudioEnhanceMode(
    SubtitleAudioEnhanceMode mode,
  ) async {
    if (subtitleAudioEnhanceMode == mode) return;
    subtitleAudioEnhanceMode = mode;
    _notify();
    await _saveSettings();
    _setNotice('字幕识别音频增强：${subtitleAudioEnhanceLabel(mode)}');
  }

  Future<void> setLongAudioChunkingEnabled(bool value) async {
    if (longAudioChunkingEnabled == value) return;
    longAudioChunkingEnabled = value;
    _notify();
    await _saveSettings();
    _setNotice(value ? '长音频分段识别已开启（本地 Whisper，约 10 分钟以上）' : '长音频分段识别已关闭');
  }

  /// Applies picture-tone properties directly to libmpv (through media_kit's
  /// NativePlayer). Failures are non-fatal: playback continues untouched.
  Future<void> _applyVideoTone(
    VideoToneSettings tone, {
    bool force = false,
  }) async {
    try {
      final dynamic native = player.platform;
      if (native == null) return;
      final settings = tone.forPlayback();
      final guardedHdr =
          currentVideoIsHdr &&
          videoToneHdrGuard &&
          !force &&
          !currentVideoHasToneOverride &&
          !settings.isNeutral;
      final effective = guardedHdr ? VideoToneSettings.neutral : settings;
      for (final entry in effective.toMpvProperties().entries) {
        await native.setProperty(entry.key, entry.value);
      }
      // Realtime filters / LUT are currently disabled: any lavfi `vf` update
      // can freeze video and progress (audio keeps playing) in this
      // media_kit/libmpv build. Always clear vf so playback remains reliable;
      // old saved filter values are ignored by forPlayback().
      await native.setProperty('vf', '');
    } catch (_) {
      // Older/unsupported platforms keep playing without tone adjustments.
    }
  }

  Future<void> applyCurrentVideoTone() => _applyVideoTone(activeVideoTone);

  /// Live preview while a tone slider is moving; nothing is persisted until
  /// [saveVideoTone] is called.
  Future<void> previewVideoTone(VideoToneSettings tone) =>
      _applyVideoTone(tone, force: true);

  /// Reads libmpv's video parameters and detects SDR/HDR for the HDR guard.
  Future<void> _detectVideoHdr() async {
    try {
      final dynamic native = player.platform;
      if (native == null) return;
      final primaries = await native.getProperty('video-params/primaries');
      final gamma = await native.getProperty('video-params/gamma');
      final sigPeak = await native.getProperty('video-params/sig-peak');
      final detected = mpvParamsIndicateHdr(
        primaries: '$primaries',
        gamma: '$gamma',
        sigPeak: '$sigPeak',
      );
      if (currentVideoIsHdr != detected) {
        currentVideoIsHdr = detected;
        _notify();
      }
    } catch (_) {
      // Keep previous detection when the properties are unavailable.
    }
  }

  Future<void> _refreshVideoHdrAfterOpen(String path) async {
    for (final delay in const [
      Duration(milliseconds: 350),
      Duration(milliseconds: 900),
    ]) {
      await Future<void>.delayed(delay);
      if (current?.path != path) return;
      await _detectVideoHdr();
    }
    if (current?.path == path) {
      await _applyVideoTone(activeVideoTone);
    }
  }

  Future<void> setVideoToneHdrGuard(bool value) async {
    if (videoToneHdrGuard == value) return;
    videoToneHdrGuard = value;
    await _saveSettings();
    _notify();
    await _applyVideoTone(activeVideoTone);
    _setNotice(
      value ? 'HDR 保护已开启：全局影调不会自动用于 HDR 视频' : 'HDR 保护已关闭：全局影调也会用于 HDR 视频',
    );
  }

  /// Copies a user-selected `.cube` file into the app-private `luts/` folder
  /// with a filesystem-safe name. Returns the stored absolute path.
  Future<String> importVideoToneLut(String sourcePath) async {
    final source = File(sourcePath);
    if (!await source.exists()) {
      throw const FormatException('找不到 LUT 文件。');
    }
    if (!sourcePath.toLowerCase().endsWith('.cube')) {
      throw const FormatException('仅支持 .cube 3D LUT 文件。');
    }
    final length = await source.length();
    if (length <= 0 || length > 100 * 1024 * 1024) {
      throw const FormatException('LUT 文件为空或超过 100 MB。');
    }
    final lines = await source.readAsLines();
    final hasHeader = lines
        .take(60)
        .any((line) => line.trim().toLowerCase().startsWith('lut_3d_size'));
    if (!hasHeader) {
      throw const FormatException('不是有效的 .cube LUT（缺少 LUT_3D_SIZE）。');
    }
    final support = await getApplicationSupportDirectory();
    final dir = Directory(p.join(support.path, 'luts'));
    if (!await dir.exists()) await dir.create(recursive: true);
    final rawBase = p.basenameWithoutExtension(sourcePath);
    final safeBase = rawBase.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final target = p.join(
      dir.path,
      '${safeBase.isEmpty ? 'lut' : safeBase}_$stamp.cube',
    );
    await source.copy(target);
    return target;
  }

  Future<void> saveVideoTone(
    VideoToneSettings tone, {
    required bool global,
  }) async {
    final normalized = tone.normalized();
    if (!global && current != null) {
      final media = current!;
      _videoToneByPath[media.path] = normalized;
      if (!media.transient) {
        try {
          _db.saveVideoTone(media.path, normalized);
        } catch (_) {}
      }
      _notify();
      await _applyVideoTone(normalized);
      _setNotice('已保存此视频影调');
      return;
    }
    videoToneGlobal = normalized;
    await _saveSettings();
    _notify();
    await _applyVideoTone(activeVideoTone);
    _setNotice('已保存全局影调');
  }

  /// Restores neutral for the chosen scope. For per-video scope this removes
  /// the override so the video follows the global tone again (use
  /// [saveVideoTone] with neutral to force this video to 原片 against a
  /// non-neutral global preset).
  Future<void> resetVideoToneForScope({required bool global}) async {
    if (global) {
      videoToneGlobal = VideoToneSettings.neutral;
      await _saveSettings();
      _notify();
      await _applyVideoTone(activeVideoTone);
      _setNotice('全局影调已还原为原片');
      return;
    }
    final media = current;
    if (media != null) {
      _videoToneByPath.remove(media.path);
      try {
        _db.deleteVideoTone(media.path);
      } catch (_) {}
      _notify();
      await _applyVideoTone(activeVideoTone);
    }
    _setNotice('此视频影调已还原（跟随全局）');
  }

  // ---------------------------------------------------------------------------
  // Bookmarks
  // ---------------------------------------------------------------------------

  List<Bookmark> bookmarksFor(MediaItem media) {
    if (media.isRemote || media.transient) return const [];
    return _db.loadBookmarks(media.path);
  }

  /// Adds a bookmark at an explicit timestamp for any local media item.
  Future<Bookmark?> addBookmarkFor(
    MediaItem media, {
    required int timeMs,
    String note = '',
  }) async {
    if (media.isRemote) {
      _setNotice('在线播放暂不支持保存书签');
      return null;
    }
    final now = DateTime.now();
    final bookmark = Bookmark(
      id: 'bm-${now.microsecondsSinceEpoch}',
      mediaPath: media.path,
      timeMs: timeMs.clamp(0, math.max(0, media.durationMs)).toInt(),
      note: note.trim(),
      createdAt: now.millisecondsSinceEpoch,
    );
    _db.upsertBookmark(bookmark);
    if (current?.path == media.path) {
      bookmarks = _db.loadBookmarks(media.path);
    }
    _notify();
    _setNotice('已添加书签：${_clockMs(bookmark.timeMs)}');
    return bookmark;
  }

  Future<Bookmark?> addBookmark({String note = ''}) async {
    final media = current;
    if (media == null) {
      _setNotice('先打开一个视频再添加书签');
      return null;
    }
    if (media.isRemote) {
      _setNotice('在线播放暂不支持保存书签');
      return null;
    }
    final ms = position.inMilliseconds;
    var text = note.trim();
    if (text.isEmpty) {
      final cue = activeCue;
      if (cue != null) text = cue.text.replaceAll('\n', ' ');
    }
    final bookmark = await addBookmarkFor(media, timeMs: ms, note: text);
    if (bookmark == null) return null;
    _setNotice('已添加书签：${_clockMs(ms)}${text.isEmpty ? '' : ' · $text'}');
    return bookmark;
  }

  Future<void> updateBookmarkNote(String id, String note) async {
    final index = bookmarks.indexWhere((bookmark) => bookmark.id == id);
    if (index < 0) return;
    final updated = bookmarks[index].copyWith(note: note.trim());
    _db.upsertBookmark(updated);
    final media = current;
    if (media != null && !media.isRemote) {
      bookmarks = _db.loadBookmarks(media.path);
    }
    _notify();
    _setNotice('书签备注已更新');
  }

  Future<void> deleteBookmark(String id) async {
    _db.deleteBookmark(id);
    final media = current;
    if (media != null && !media.isRemote) {
      bookmarks = _db.loadBookmarks(media.path);
    }
    _notify();
    _setNotice('已删除书签');
  }

  Future<void> seekToBookmark(Bookmark bookmark) async {
    await seekTo(Duration(milliseconds: bookmark.timeMs));
  }

  Future<void> takeScreenshot() async {
    final media = current;
    if (media == null) {
      _setNotice('先打开一个视频再截图');
      return;
    }
    final ffmpeg = await YtDlpService.ffmpegPath();
    if (ffmpeg == null) {
      _setNotice('未找到 ffmpeg，无法截图');
      return;
    }
    try {
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory(p.join(docs.path, 'Lumareel', 'Screenshots'));
      if (!await dir.exists()) await dir.create(recursive: true);
      final safeTitle = media.title.replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_');
      final now = DateTime.now();
      String two(int value) => value.toString().padLeft(2, '0');
      final stamp =
          '${now.year}${two(now.month)}${two(now.day)}_${two(now.hour)}${two(now.minute)}${two(now.second)}';
      final target = p.join(
        dir.path,
        '${safeTitle.isEmpty ? 'frame' : safeTitle}_$stamp.png',
      );
      String? workingDirectory;
      String? subtitleFilter;
      final sub = screenshotWithSubtitles ? subtitlePath : null;
      if (sub != null && await File(sub).exists()) {
        workingDirectory = p.dirname(sub);
        final basename = p.basename(sub).replaceAll("'", r"\'");
        subtitleFilter = "subtitles=filename='$basename'";
      }
      final args = <String>[
        '-hide_banner',
        '-loglevel',
        'error',
        '-y',
        if (position.inMilliseconds > 0) ...[
          '-ss',
          (position.inMilliseconds / 1000).toStringAsFixed(3),
        ],
        '-i',
        media.isRemote ? (currentRemoteStreamUrl ?? media.path) : media.path,
        if (subtitleFilter != null) ...['-vf', subtitleFilter],
        '-frames:v',
        '1',
        '-q:v',
        '2',
        target,
      ];
      final result = await Process.run(
        ffmpeg,
        args,
        workingDirectory: workingDirectory,
      ).timeout(const Duration(seconds: 60));
      if (result.exitCode == 0 && await File(target).exists()) {
        lastScreenshotPath = target;
        _setNotice('截图已保存：$target', filePath: target, fileActionLabel: '查看图片');
      } else {
        _setNotice('截图失败：${(result.stderr as String).trim()}');
      }
    } catch (exception) {
      _setNotice('截图失败：$exception');
    }
  }

  // ---------------------------------------------------------------------------
  // Clip recording (current playback span -> MP4 / GIF)
  // ---------------------------------------------------------------------------

  Future<void> setRecordingFormat(String format) async {
    final normalized = format == 'gif' ? 'gif' : 'mp4';
    if (recordingFormat == normalized) return;
    recordingFormat = normalized;
    await _saveSettings();
    _notify();
  }

  Future<void> setRecordSubtitles(bool value) async {
    if (recordSubtitles == value) return;
    recordSubtitles = value;
    await _saveSettings();
    _notify();
  }

  Future<void> startRecording() async {
    if (recording || recordingBusy) return;
    final media = current;
    if (media == null) {
      _setNotice('先打开一个视频再录制');
      return;
    }
    final ffmpeg = await YtDlpService.ffmpegPath();
    if (ffmpeg == null) {
      _setNotice('未找到 ffmpeg，无法录制片段');
      return;
    }
    _recordStartMs = position.inMilliseconds;
    recordingFormat = recordingFormat == 'gif' ? 'gif' : 'mp4';
    recordingOutputPath = null;
    recordingError = null;
    recording = true;
    _notify();
    _setNotice(
      '开始录制：${_clockMs(_recordStartMs)} 起 · ${recordingFormat.toUpperCase()}',
    );
  }

  /// Stops the active recording and saves the span from its start position to
  /// the current playback position.
  Future<void> stopRecording() async {
    if (!recording) return;
    final media = current;
    final startMs = _recordStartMs;
    final endMs = position.inMilliseconds;
    recording = false;
    _notify();
    if (media == null) return;
    if (endMs - startMs < 500) {
      recordingError = '录制片段太短（不足 0.5 秒），已取消';
      _setNotice(recordingError!);
      _notify();
      return;
    }
    final save = exportClip(
      media: media,
      startMs: startMs,
      endMs: endMs,
    ).then((_) {});
    _recordingSave = save;
    await save;
    if (identical(_recordingSave, save)) _recordingSave = null;
  }

  /// Exports [startMs]..[endMs] of [media] to a new file under
  /// `文档 / Lumareel / Recordings`, returning its path on success.
  Future<String?> exportClip({
    required MediaItem media,
    required int startMs,
    required int endMs,
    String? format,
    bool? burnSubtitles,
    String? subtitleFilePath,
  }) async {
    if (recordingBusy) {
      _setNotice('已有录制片段正在保存，请稍候');
      return null;
    }
    if (endMs <= startMs) {
      recordingError = '录制片段太短，无法保存';
      _setNotice(recordingError!);
      _notify();
      return null;
    }
    final ffmpeg = await YtDlpService.ffmpegPath();
    if (ffmpeg == null) {
      recordingError = '未找到 ffmpeg';
      _setNotice('未找到 ffmpeg，无法保存录制片段');
      _notify();
      return null;
    }
    final fmt = (format ?? recordingFormat) == 'gif' ? 'gif' : 'mp4';
    final burn = burnSubtitles ?? recordSubtitles;
    final subtitle = burn ? (subtitleFilePath ?? subtitlePath) : null;
    recordingBusy = true;
    recordingError = null;
    recordingOutputPath = null;
    _notify();
    _setNotice('正在保存录制片段…');
    try {
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory(p.join(docs.path, 'Lumareel', 'Recordings'));
      if (!await dir.exists()) await dir.create(recursive: true);
      final target = p.join(
        dir.path,
        recordingOutputName(media.title, DateTime.now(), fmt),
      );
      _recordingTargetPath = target;
      var inputPath = media.path;
      if (media.isRemote) {
        final resolved = current?.path == media.path
            ? currentRemoteStreamUrl
            : null;
        inputPath = resolved ?? await YtDlpService.directUrl(media.path);
      }
      final plan = RecordingPlan.build(
        input: inputPath,
        target: target,
        startMs: startMs,
        endMs: endMs,
        format: fmt,
        subtitlePath: subtitle,
      );
      final result = await Process.run(
        ffmpeg,
        plan.args,
        workingDirectory: plan.workingDirectory,
      ).timeout(const Duration(minutes: 10));
      if (result.exitCode == 0 &&
          await File(target).exists() &&
          await File(target).length() > 0) {
        recordingOutputPath = target;
        _setNotice('录制已保存：$target', filePath: target, fileActionLabel: '播放片段');
        final pending = _pendingOpenAfterRecording;
        if (pending != null && p.equals(pending, target)) {
          _pendingOpenAfterRecording = null;
          _recordingTargetPath = null;
          unawaited(openPath(target, autoplay: true));
        }
        return target;
      }
      final stderr = (result.stderr as String).trim();
      recordingError = stderr.isEmpty
          ? 'ffmpeg 退出码 ${result.exitCode}'
          : stderr;
      _setNotice('录制失败：$recordingError');
      return null;
    } catch (exception) {
      recordingError = '$exception';
      _setNotice('录制失败：$exception');
      return null;
    } finally {
      recordingBusy = false;
      _recordingTargetPath = null;
      if (recordingError != null) _pendingOpenAfterRecording = null;
      _notify();
    }
  }

  Future<void> openRecordingsFolder() async {
    try {
      final docs = await getApplicationDocumentsDirectory();
      await _openDirectory(
        Directory(p.join(docs.path, 'Lumareel', 'Recordings')),
      );
    } catch (exception) {
      _setNotice('无法打开录制文件夹：$exception');
    }
  }

  Future<void> openScreenshotsFolder() async {
    try {
      final docs = await getApplicationDocumentsDirectory();
      await _openDirectory(
        Directory(p.join(docs.path, 'Lumareel', 'Screenshots')),
      );
    } catch (exception) {
      _setNotice('无法打开截图文件夹：$exception');
    }
  }

  Future<void> openNoticeFile() async {
    final path = noticeFilePath;
    if (path == null || path.trim().isEmpty) return;
    await openSavedFile(path);
  }

  Future<void> revealNoticeFile() async {
    final path = noticeFilePath;
    if (path == null || path.trim().isEmpty) return;
    await revealSavedFile(path);
  }

  /// Opens a saved screenshot in the system image viewer or a saved recording
  /// in the player. [inPlayer] overrides the extension-based choice.
  Future<void> openSavedFile(String path, {bool? inPlayer}) async {
    try {
      if (!await File(path).exists()) {
        _setNotice('文件已不存在：${p.basename(path)}');
        return;
      }
      final ext = p.extension(path).toLowerCase();
      const videoExtensions = {
        '.mp4',
        '.mkv',
        '.webm',
        '.mov',
        '.m4v',
        '.avi',
        '.ts',
        '.flv',
      };
      if (inPlayer ?? videoExtensions.contains(ext)) {
        await openPath(path, autoplay: true);
        return;
      }
      if (Platform.isWindows) {
        await Process.start('explorer.exe', [path]);
      } else if (Platform.isMacOS) {
        await Process.start('open', [path]);
      } else {
        await Process.start('xdg-open', [path]);
      }
    } catch (exception) {
      _setNotice('无法打开文件：$exception');
    }
  }

  /// Opens the containing folder and selects [path] in Explorer/Finder.
  Future<void> revealSavedFile(String path) async {
    try {
      if (!await File(path).exists()) {
        _setNotice('文件已不存在：${p.basename(path)}');
        return;
      }
      if (Platform.isWindows) {
        await Process.start('explorer.exe', ['/select,', path]);
      } else if (Platform.isMacOS) {
        await Process.start('open', ['-R', path]);
      } else {
        await Process.start('xdg-open', [p.dirname(path)]);
      }
    } catch (exception) {
      _setNotice('无法打开文件位置：$exception');
    }
  }

  Future<void> openToolsFolder() async {
    try {
      await _openDirectory(await YtDlpService.appToolsDirectory());
    } catch (exception) {
      _setNotice('无法打开工具文件夹：$exception');
    }
  }

  Future<void> _openDirectory(Directory dir) async {
    if (!await dir.exists()) await dir.create(recursive: true);
    if (Platform.isWindows) {
      await Process.start('explorer.exe', [dir.path]);
    } else if (Platform.isMacOS) {
      await Process.start('open', [dir.path]);
    } else {
      await Process.start('xdg-open', [dir.path]);
    }
  }

  String _clockMs(int ms) {
    final total = ms ~/ 1000;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    String two(int n) => n.toString().padLeft(2, '0');
    return h > 0 ? '${two(h)}:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }

  /// Returns a cached 240px JPEG preview for [seconds], generating it with
  /// ffmpeg on first request. Returns null while a frame is being generated or
  /// when ffmpeg is unavailable.
  Future<String?> previewFrameAt(int seconds) async {
    final media = current;
    if (media == null) return null;
    final ffmpeg = await YtDlpService.ffmpegPath();
    if (ffmpeg == null) return null;
    final maxSec = math.max(0, duration.inSeconds);
    final sec = seconds.clamp(0, maxSec);
    final support = await getApplicationSupportDirectory();
    final dir = Directory(
      p.join(support.path, 'previews', media.path.hashCode.abs().toString()),
    );
    if (!await dir.exists()) await dir.create(recursive: true);
    final target = p.join(dir.path, 'frame_$sec.jpg');
    if (await File(target).exists()) return target;
    final key = '${media.path}|$sec';
    if (_previewInFlight.contains(key)) return null;
    _previewInFlight.add(key);
    try {
      final inputPath = media.isRemote
          ? (currentRemoteStreamUrl ?? media.path)
          : media.path;
      final result = await Process.run(ffmpeg, [
        '-hide_banner',
        '-loglevel',
        'error',
        '-y',
        '-ss',
        '$sec',
        '-i',
        inputPath,
        '-frames:v',
        '1',
        '-vf',
        'scale=240:-2',
        '-q:v',
        '5',
        target,
      ]).timeout(const Duration(seconds: 25));
      if (result.exitCode == 0 && await File(target).exists()) return target;
    } catch (_) {
      // A transient ffmpeg failure just means no preview this time.
    } finally {
      _previewInFlight.remove(key);
    }
    return null;
  }

  /// Moves manually to the next or previous item in the playlist shown in the
  /// side panel. Unlike [_advanceQueue] (which runs after natural completion)
  /// this keeps the current item's playback position, so returning to it
  /// resumes where the user left off. Missing entries are skipped and the
  /// current index is never replayed as a fallback.
  Future<bool> _stepQueue(int direction) async {
    final queue = _playQueue;
    if (queue == null || queue.isEmpty) return false;
    final order = direction < 0
        ? playlistPreviousOrder(
            queue.length,
            _queueIndex,
            wrap: loopMode == PlaybackLoopMode.list,
          )
        : playlistAdvanceOrder(
            queue.length,
            _queueIndex,
            wrap: loopMode == PlaybackLoopMode.list,
          );
    for (final i in order) {
      if (i == _queueIndex) continue;
      final path = queue[i];
      if (!_isPathPlayable(path) || path == current?.path) continue;
      _queueIndex = i;
      // _openMedia saves the outgoing item via _syncCurrentPosition/_persistMedia
      // before resetting the position, so do not zero it here.
      await _openPathInternal(path, autoplay: true, seedQueue: false);
      return true;
    }
    return false;
  }

  Future<void> playNextInQueue() async {
    if (!await _stepQueue(1)) {
      _setNotice(currentSeries != null ? '已经是最后一集了' : '已经是最后一项了');
    }
  }

  Future<void> playPreviousInQueue() async {
    if (!await _stepQueue(-1)) {
      _setNotice(currentSeries != null ? '已经是第一集了' : '已经是第一项了');
    }
  }

  // ---------------------------------------------------------------------------
  // Video covers
  // ---------------------------------------------------------------------------

  /// Returns a cached real-frame cover for [item]. With no custom [coverMs]
  /// this extracts the middle frame of the video.
  Future<String?> coverFor(MediaItem item) async {
    final before = item.durationMs;
    final path = await MediaCoverService.coverFor(item);
    if (item.durationMs != before && !item.isRemote) {
      _persistMedia(item);
    }
    return path;
  }

  /// Returns a preview frame for the cover picker without changing the cover.
  Future<String?> coverPreviewFor(MediaItem item, int ms) =>
      MediaCoverService.previewFor(item, ms);

  /// Returns a cached frame at the current playback progress for in-progress
  /// thumbnails. Does not change the configured cover.
  Future<String?> progressCoverFor(MediaItem item, int ms) =>
      MediaCoverService.progressFrameFor(item, ms);

  /// Sets a custom cover timestamp, or passes null to restore the default
  /// middle frame.
  Future<void> setMediaCover(MediaItem item, int? ms) async {
    if (item.isRemote) {
      _setNotice('在线播放的临时视频请先下载，再设置封面');
      return;
    }
    item.coverMs = ms;
    _persistMedia(item);
    coverRevision++;
    _notify();
    _setNotice(ms == null ? '已恢复默认封面（视频中间帧）' : '已更新视频封面：${_clockMs(ms)}');
  }

  Future<bool> _advanceQueue({bool wrap = false}) async {
    final queue = _playQueue;
    if (queue == null || queue.isEmpty) return false;
    for (final i in playlistAdvanceOrder(
      queue.length,
      _queueIndex,
      wrap: wrap,
    )) {
      final path = queue[i];
      if (!_isPathPlayable(path)) continue;
      if (path == current?.path) {
        if (i == _queueIndex) {
          await _replayCurrent();
          return true;
        }
        continue;
      }
      final previous = current;
      if (previous != null) {
        previous.lastPositionMs = 0;
        _persistMedia(previous);
      }
      position = Duration.zero;
      _queueIndex = i;
      await _openPathInternal(path, autoplay: true, seedQueue: false);
      return true;
    }
    return false;
  }

  void setSection(AppSection value) {
    if (section == value) return;
    // Switching tabs back to "正在播放" must not reopen the media or flash a
    // black frame when the same video surface revision is already running.
    if (value == AppSection.player &&
        section != AppSection.player &&
        _canKeepCurrentPlayback &&
        _lastVideoSurfaceRevision == videoSurfaceRevision) {
      _skipNextSurfaceRecovery = true;
    }
    section = value;
    _notify();
  }

  /// Opens the Studio with [media] preselected. Used by the "生成字幕" action
  /// in the video settings subtitle dialog.
  void openStudioForMedia(MediaItem media) {
    if (media.isRemote || media.transient) {
      _setNotice('在线播放的临时视频请先下载，再生成字幕');
      return;
    }
    studioSelectedPath = media.path;
    if (section == AppSection.studio) {
      _notify();
    } else {
      setSection(AppSection.studio);
    }
  }

  Future<void> removeFromLibrary(MediaItem item) async {
    if (current?.path == item.path) {
      await player.stop();
      current = null;
      _leaveLoopEditingState();
      loopAms = null;
      loopBms = null;
      _cues.clear();
      subtitleName = null;
      subtitlePath = null;
      position = Duration.zero;
      duration = Duration.zero;
      playing = false;
      loading = false;
      _playQueue = null;
      _queueIndex = 0;
      _queueListId = null;
      remoteEpisodes = const [];
      remoteSeriesTitle = null;
    }
    _library.removeWhere((entry) => entry.path == item.path);
    _db.deleteMedia(item.path);
    _videoToneByPath.remove(item.path);
    _audioTrackPrefs.remove(item.path);
    _reloadCollections();
    _notify();
  }

  Future<void> clearError() async {
    error = null;
    _notify();
  }

  // ---------------------------------------------------------------------------
  // Video lists
  // ---------------------------------------------------------------------------

  Future<VideoList> createVideoList(
    String title, {
    String description = '',
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final list = VideoList(
      id: 'list-$now',
      title: title.trim().isEmpty ? '未命名列表' : title.trim(),
      description: description.trim(),
      createdAt: now,
      updatedAt: now,
    );
    _db.createVideoList(list);
    _reloadCollections();
    _setNotice('已创建视频列表：${list.title}');
    return list;
  }

  Future<void> deleteVideoList(String listId) async {
    _db.deleteVideoList(listId);
    _reloadCollections();
    _reseedQueueForCurrent();
    _setNotice('已删除视频列表');
  }

  Future<void> removeFromVideoList(String listId, String path) async {
    for (final list in videoLists) {
      if (list.id == listId) {
        list.paths.remove(path);
        list.updatedAt = DateTime.now().millisecondsSinceEpoch;
        _db.updateVideoList(list);
        break;
      }
    }
    _reloadCollections();
    _reseedQueueForCurrent();
    _setNotice('已从视频列表移除');
  }

  /// Updates all list memberships of [path]; optionally creates a new list
  /// first. Used by the "加入视频列表" picker.
  Future<void> setMediaLists(
    String path,
    Set<String> listIds, {
    String? newListTitle,
  }) async {
    var ids = Set<String>.of(listIds);
    if (newListTitle != null && newListTitle.trim().isNotEmpty) {
      final created = await createVideoList(newListTitle.trim());
      ids = {...ids, created.id};
    }
    _db.setMediaLists(path, ids);
    _reloadCollections();
    _reseedQueueForCurrent();
    _setNotice(ids.isEmpty ? '已从所有视频列表移除' : '已更新视频列表归属');
    _notify();
  }

  Future<void> playVideoList(VideoList list, {int startIndex = 0}) async {
    final paths = list.paths.where(_isPathPlayable).toList();
    if (paths.isEmpty) {
      _setNotice('这个列表里的文件都不存在了');
      return;
    }
    final safeIndex = startIndex.clamp(0, paths.length - 1);
    _playQueue = paths;
    _queueIndex = safeIndex;
    _queueListId = list.id;
    await _openPathInternal(paths[safeIndex], autoplay: true, seedQueue: false);
  }

  Future<void> playSeriesEpisode(MediaItem episode) async {
    final episodes = episodesForSeries(episode.seriesId);
    if (episodes.isEmpty) return;
    final index = episodes.indexWhere((item) => item.path == episode.path);
    _playQueue = episodes.map((item) => item.path).toList();
    _queueIndex = index < 0 ? 0 : index;
    _queueListId = null;
    await _openPathInternal(episode.path, autoplay: true, seedQueue: false);
  }

  /// Plays an item picked from the playlist shown in the player side panel.
  /// Keeps the current queue (and its order) when the item belongs to it, so
  /// list-loop and the next-up item continue through the list being viewed.
  Future<void> playPlaylistItem(MediaItem item) async {
    final queue = _playQueue;
    final index = queue?.indexOf(item.path) ?? -1;
    if (index >= 0) {
      _queueIndex = index;
      await _openPathInternal(item.path, autoplay: true, seedQueue: false);
      return;
    }
    await openPath(item.path);
  }

  Future<void> importVideoList() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: '视频列表', extensions: ['m3u', 'm3u8', 'json']),
      ],
      confirmButtonText: '导入列表',
    );
    if (file == null) return;
    try {
      final raw = await File(file.path).readAsString();
      final ext = p.extension(file.path).toLowerCase();
      final entries = ext == '.json'
          ? _parseJsonLists(raw, file.path)
          : _parseM3uList(raw, file.path);
      var created = 0;
      var skipped = 0;
      for (final entry in entries) {
        final paths = <String>[];
        for (final path in entry.paths) {
          if (await File(path).exists()) {
            await _ensureMediaForImport(path);
            if (!paths.contains(path)) paths.add(path);
          } else {
            skipped++;
          }
        }
        if (paths.isEmpty) continue;
        final now = DateTime.now().millisecondsSinceEpoch;
        _db.createVideoList(
          VideoList(
            id: 'list-$now-$created',
            title: entry.title,
            description: entry.description,
            createdAt: now,
            updatedAt: now,
            paths: paths,
          ),
        );
        created++;
      }
      _reloadCollections();
      _setNotice(
        created > 0
            ? '已导入 $created 个列表${skipped > 0 ? ' · 跳过 $skipped 个不存在的文件' : ''}'
            : '没有找到可导入的本地视频',
      );
    } catch (exception) {
      _setNotice('导入失败：$exception');
    }
  }

  Future<void> _ensureMediaForImport(String path) async {
    var item = mediaAtPath(path);
    if (item == null) {
      item = MediaItem(path: path, title: MediaItem.titleFromPath(path));
      _library.insert(0, item);
      _tryAssignSeries(item);
      _db.upsertMedia(item);
    }
  }

  List<_ImportedList> _parseM3uList(String raw, String filePath) {
    final baseDir = p.dirname(filePath);
    final paths = <String>[];
    for (final rawLine in const LineSplitter().convert(raw)) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      if (line.startsWith('http://') || line.startsWith('https://')) continue;
      final resolved = p.isAbsolute(line)
          ? p.normalize(line)
          : p.normalize(p.join(baseDir, line));
      if (!paths.contains(resolved)) paths.add(resolved);
    }
    return [
      _ImportedList(
        title: p.basenameWithoutExtension(filePath),
        description: '从 M3U 导入',
        paths: paths,
      ),
    ];
  }

  List<_ImportedList> _parseJsonLists(String raw, String filePath) {
    final baseDir = p.dirname(filePath);
    final decoded = jsonDecode(raw);
    final result = <_ImportedList>[];
    final defaultTitle = p.basenameWithoutExtension(filePath);

    String resolvePath(String value) => p.isAbsolute(value)
        ? p.normalize(value)
        : p.normalize(p.join(baseDir, value));

    void addEntry(dynamic entry, int index) {
      if (entry is String) {
        result.add(
          _ImportedList(
            title: defaultTitle,
            description: '从 JSON 导入',
            paths: [resolvePath(entry)],
          ),
        );
        return;
      }
      if (entry is Map) {
        final map = Map<String, dynamic>.from(entry);
        final title =
            (map['title'] ?? map['name'] ?? '$defaultTitle ${index + 1}')
                .toString();
        final description = (map['description'] ?? '').toString();
        final rawPaths = map['paths'] ?? map['items'] ?? map['videos'] ?? [];
        final paths = <String>[];
        if (rawPaths is List) {
          for (final item in rawPaths) {
            if (item is String) {
              paths.add(resolvePath(item));
            } else if (item is Map && item['path'] != null) {
              paths.add(resolvePath(item['path'].toString()));
            }
          }
        }
        if (paths.isNotEmpty) {
          result.add(
            _ImportedList(title: title, description: description, paths: paths),
          );
        }
      }
    }

    if (decoded is Map && decoded['lists'] is List) {
      for (var i = 0; i < (decoded['lists'] as List).length; i++) {
        addEntry((decoded['lists'] as List)[i], i);
      }
    } else if (decoded is List) {
      for (var i = 0; i < decoded.length; i++) {
        addEntry(decoded[i], i);
      }
    } else {
      addEntry(decoded, 0);
    }
    return result;
  }

  // ---------------------------------------------------------------------------
  // URL downloads (yt-dlp)
  // ---------------------------------------------------------------------------

  DownloadTask? downloadTaskForUrl(String url) =>
      findDuplicateDownloadTask(downloadTasks, url);

  String _duplicateDownloadNotice(DownloadTask task) {
    return switch (task.status) {
      DownloadStatus.completed => '该地址已下载完成，无需重复添加',
      DownloadStatus.downloading => '该地址正在下载中',
      DownloadStatus.paused => '该地址已有暂停的下载任务，可在下载页继续',
      DownloadStatus.failed => '该地址已有失败任务，可在下载页重试',
      DownloadStatus.queued => '该地址已在下载队列中',
      DownloadStatus.canceled => '该地址已在下载队列中',
    };
  }

  Future<DownloadTask?> enqueueDownload({
    required String url,
    required String title,
    required String formatSelector,
    required String formatLabel,
    String? saveName,
    bool watchable = false,
    String extension = 'mp4',
    String? resolvedUrl,
    bool resolvePage = false,
    bool silent = false,
    int? createdAtMs,
  }) async {
    final existing = findDuplicateDownloadTask(downloadTasks, url);
    if (existing != null) {
      if (!silent) _setNotice(_duplicateDownloadNotice(existing));
      return existing;
    }
    final now = createdAtMs ?? DateTime.now().millisecondsSinceEpoch;
    var id = 'dl-$now';
    var bump = 1;
    while (downloadTasks.any((task) => task.id == id)) {
      id = 'dl-${now + bump++}';
    }
    final resolvedTitle = (saveName ?? title).trim();
    final task = DownloadTask(
      id: id,
      url: url.trim(),
      title: resolvedTitle.isEmpty ? '未命名视频' : resolvedTitle,
      formatSelector: formatSelector,
      formatLabel: formatLabel,
      ext: extension,
      resolvedUrl: resolvedUrl,
      resolvePage: resolvePage,
      resolvedAtMs: resolvedUrl != null && resolvedUrl.trim().isNotEmpty
          ? DateTime.now().millisecondsSinceEpoch
          : 0,
      watchable: watchable,
      createdAt: now,
      updatedAt: now,
    );
    downloadTasks.insert(0, task);
    _db.upsertDownloadTask(task);
    if (!silent) {
      _setNotice('已加入下载队列：${task.title}');
    } else {
      _notify();
    }
    unawaited(_scheduleDownloads());
    return task;
  }

  /// Queues a batch of remote webpage episodes. Stream URLs are resolved
  /// lazily by the download worker, one episode at a time, so this returns
  /// immediately and never touches the currently playing stream. The episode
  /// currently played reuses the stream already in use instead of asking the
  /// webpage/playback endpoint again.
  Future<int> enqueueRemoteEpisodes(
    List<WebPlaybackEpisode> episodes, {
    required String seriesTitle,
  }) async {
    if (episodes.isEmpty) return 0;
    final cleanTitle = seriesTitle.trim().isEmpty ? '网页剧集' : seriesTitle.trim();
    final canMerge = await YtDlpService.ffmpegPath() != null;
    final selector = canMerge
        ? 'bestvideo*+bestaudio/best'
        : 'best[ext=mp4]/best';
    final label = canMerge ? '批量下载 · 自动选择（必要时合并音视频）' : '批量下载 · 单文件';
    final baseMs = DateTime.now().millisecondsSinceEpoch;
    final currentUrl = currentRemoteSourceUrl;
    final currentStream = currentRemoteStreamUrl;
    var added = 0;
    for (var i = 0; i < episodes.length; i++) {
      final episode = episodes[i];
      final isCurrent =
          currentUrl != null &&
          currentStream != null &&
          currentStream.trim().isNotEmpty &&
          normalizeDownloadUrl(episode.url) == normalizeDownloadUrl(currentUrl);
      final before = downloadTasks.length;
      final task = await enqueueDownload(
        url: episode.url,
        title: '$cleanTitle · ${episode.label}',
        formatSelector: selector,
        formatLabel: label,
        watchable: false,
        extension: 'mp4',
        resolvedUrl: isCurrent ? currentStream : null,
        resolvePage: true,
        silent: true,
        createdAtMs: baseMs + i,
      );
      if (task != null && downloadTasks.length > before) added++;
    }
    if (added > 0) {
      _setNotice('已加入 $added 个剧集下载任务，将按集数顺序下载');
    } else {
      _setNotice('所选剧集都已在下载队列中');
    }
    return added;
  }

  Future<void> _scheduleDownloads() async {
    final limit = downloadConcurrency.clamp(1, 4).toInt();
    while (_downloadProcesses.length + _startingDownloadIds.length < limit) {
      DownloadTask? next;
      for (final task in downloadTasks) {
        if (task.status != DownloadStatus.queued) continue;
        if (_downloadProcesses.containsKey(task.id) ||
            _startingDownloadIds.contains(task.id)) {
          continue;
        }
        if (next == null || task.createdAt < next.createdAt) next = task;
      }
      if (next == null) break;
      final queuedTask = next;
      _startingDownloadIds.add(queuedTask.id);
      unawaited(
        _startDownload(queuedTask).catchError((_) {
          _startingDownloadIds.remove(queuedTask.id);
          unawaited(_scheduleDownloads());
        }),
      );
    }
  }

  void _releaseDownloadStart(String id) {
    _startingDownloadIds.remove(id);
    unawaited(_scheduleDownloads());
  }

  bool _downloadStartAborted(DownloadTask task) {
    if (_quitting) return true;
    if (!downloadTasks.any((entry) => identical(entry, task))) return true;
    return task.status == DownloadStatus.paused ||
        task.status == DownloadStatus.canceled;
  }

  String _uniqueDownloadBase(Directory outDir, DownloadTask task) {
    final desired = sanitizeFileName(task.title);
    bool taken(String base) {
      if (downloadTasks.any(
        (entry) =>
            entry.id != task.id &&
            entry.status != DownloadStatus.canceled &&
            entry.fileBase == base,
      )) {
        return true;
      }
      if (!outDir.existsSync()) return false;
      for (final entity in outDir.listSync()) {
        final name = p.basename(entity.path);
        final stem = p
            .basenameWithoutExtension(name)
            .replaceAll(RegExp(r'\.part$'), '');
        if (name == base || stem == base) return true;
      }
      return false;
    }

    var candidate = desired;
    var number = 2;
    while (taken(candidate)) {
      candidate = '$desired ($number)';
      number++;
    }
    return candidate;
  }

  Future<String> _finalizeDownloadPath(
    DownloadTask task,
    Directory outDir,
    String currentPath,
  ) async {
    final source = File(currentPath);
    if (!await source.exists()) return currentPath;
    final desiredBase = sanitizeFileName(task.title);
    if (p.basenameWithoutExtension(currentPath) == desiredBase) {
      return currentPath;
    }
    final target = uniqueFilePath(
      outDir.path,
      desiredBase,
      p.extension(currentPath),
      ignorePath: currentPath,
    );
    try {
      await source.rename(target);
      return target;
    } catch (_) {
      return currentPath;
    }
  }

  Future<void> _startDownload(DownloadTask task) async {
    _startingDownloadIds.add(task.id);
    final executable = await YtDlpService.executable();
    if (executable == null) {
      task.status = DownloadStatus.failed;
      task.error = '未找到 yt-dlp，请把 yt-dlp.exe 放到应用数据目录的 tools 文件夹。';
      task.speedBytes = 0;
      task.etaSeconds = null;
      task.updatedAt = DateTime.now().millisecondsSinceEpoch;
      _db.upsertDownloadTask(task);
      _notify();
      _setNotice('无法开始下载：未找到 yt-dlp');
      _releaseDownloadStart(task.id);
      return;
    }

    final ffmpeg = await YtDlpService.ffmpegPath();
    final outDir = await YtDlpService.downloadsDirectory();
    if (_downloadStartAborted(task)) {
      _releaseDownloadStart(task.id);
      return;
    }
    if (task.fileBase == null || task.fileBase!.trim().isEmpty) {
      task.fileBase = _uniqueDownloadBase(outDir, task);
    }
    final template = p.join(outDir.path, '${task.fileBase!}.%(ext)s');
    if (task.watchable) {
      task.partialPath = p.join(outDir.path, '${task.fileBase!}.${task.ext}');
    }

    task.status = DownloadStatus.downloading;
    task.error = null;
    task.speedBytes = 0;
    task.etaSeconds = null;
    task.updatedAt = DateTime.now().millisecondsSinceEpoch;
    _db.upsertDownloadTask(task);
    _notify();

    // A stream URL that was obtained moments ago (for example the one the
    // player is using right now) is reused as-is. Re-fetching the page would
    // be slow and, for some sites, can invalidate the stream being played.
    // Older URLs are refreshed; app-restarted tasks have resolvedAtMs == 0.
    const freshWindowMs = 50000;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    var downloadUrl = task.url;
    var resolvedUrl = task.resolvedUrl?.trim() ?? '';
    final resolvedFresh =
        resolvedUrl.isNotEmpty &&
        task.resolvedAtMs > 0 &&
        nowMs - task.resolvedAtMs <= freshWindowMs;
    if (task.resolvePage) {
      if (resolvedUrl.isEmpty || !resolvedFresh) {
        try {
          final source = await WebPlaybackResolver.resolve(task.url);
          if (_downloadStartAborted(task)) {
            _releaseDownloadStart(task.id);
            return;
          }
          final stream = source?.streamUrl.trim() ?? '';
          if (stream.isEmpty) {
            task.status = DownloadStatus.failed;
            task.error = '未能解析到可播放的视频地址，请确认该集可在播放页正常播放后重试。';
            task.updatedAt = DateTime.now().millisecondsSinceEpoch;
            _db.upsertDownloadTask(task);
            _notify();
            _setNotice('下载解析失败：${task.title}');
            _releaseDownloadStart(task.id);
            return;
          }
          resolvedUrl = stream;
          task.resolvedUrl = stream;
          task.resolvedAtMs = DateTime.now().millisecondsSinceEpoch;
          task.error = null;
          _db.upsertDownloadTask(task);
          _notify();
        } on WebPlaybackException catch (exception) {
          if (_downloadStartAborted(task)) {
            _releaseDownloadStart(task.id);
            return;
          }
          task.status = DownloadStatus.failed;
          task.error = '网页解析失败：${exception.message}';
          task.updatedAt = DateTime.now().millisecondsSinceEpoch;
          _db.upsertDownloadTask(task);
          _notify();
          _setNotice('下载解析失败：${task.title}');
          _releaseDownloadStart(task.id);
          return;
        } catch (exception) {
          if (_downloadStartAborted(task)) {
            _releaseDownloadStart(task.id);
            return;
          }
          task.status = DownloadStatus.failed;
          task.error = '网页解析失败：$exception';
          task.updatedAt = DateTime.now().millisecondsSinceEpoch;
          _db.upsertDownloadTask(task);
          _notify();
          _setNotice('下载解析失败：${task.title}');
          _releaseDownloadStart(task.id);
          return;
        }
      }
      downloadUrl = resolvedUrl;
    } else if (resolvedUrl.isNotEmpty && !resolvedFresh) {
      downloadUrl = await YtDlpService.refreshDownloadUrl(
        task.url,
        resolvedUrl,
      );
      if (_downloadStartAborted(task)) {
        _releaseDownloadStart(task.id);
        return;
      }
      task.resolvedUrl = downloadUrl;
      task.resolvedAtMs = DateTime.now().millisecondsSinceEpoch;
      _db.upsertDownloadTask(task);
    } else if (resolvedUrl.isNotEmpty) {
      downloadUrl = resolvedUrl;
    }

    if (_downloadStartAborted(task)) {
      _releaseDownloadStart(task.id);
      return;
    }

    final args = YtDlpService.buildDownloadArgs(
      formatSelector: task.formatSelector,
      outputTemplate: template,
      downloadUrl: downloadUrl,
      watchable: task.watchable,
      ffmpegPath: ffmpeg,
      concurrentFragments: downloadFragments,
    );

    String? outputPath;
    final stderrTail = StringBuffer();
    final stdoutDone = Completer<void>();
    final stderrDone = Completer<void>();
    late final Process process;

    try {
      process = await Process.start(
        executable,
        args,
        workingDirectory: outDir.path,
        environment: {
          ...Platform.environment,
          if (ffmpeg != null)
            'PATH':
                '${p.dirname(ffmpeg)}${Platform.isWindows ? ';' : ':'}${Platform.environment['PATH'] ?? ''}',
        },
      );
    } catch (exception) {
      task.status = DownloadStatus.failed;
      task.error = '无法启动 yt-dlp：$exception';
      task.updatedAt = DateTime.now().millisecondsSinceEpoch;
      _db.upsertDownloadTask(task);
      _notify();
      _releaseDownloadStart(task.id);
      return;
    }

    _startingDownloadIds.remove(task.id);
    _downloadProcesses[task.id] = process;
    if (task.status == DownloadStatus.paused ||
        task.status == DownloadStatus.canceled) {
      process.kill();
    }
    bool isCurrent() => identical(_downloadProcesses[task.id], process);

    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          (line) {
            if (!isCurrent()) return;
            final trimmed = line.trim();
            if (trimmed.startsWith('__LUMAREEL_FILE__:')) {
              outputPath = trimmed
                  .substring('__LUMAREEL_FILE__:'.length)
                  .trim();
              return;
            }
            final progress = YtDlpService.parseProgressLine(trimmed);
            if (progress == null) return;
            task.downloadedBytes = progress['downloaded'] as int;
            task.totalBytes = progress['total'] as int;
            task.speedBytes = progress['speed'] as double;
            task.etaSeconds = progress['eta'] as int?;
            task.progress = (progress['progress'] as double).clamp(0.0, 1.0);
            task.updatedAt = DateTime.now().millisecondsSinceEpoch;
            final now = DateTime.now();
            if (now.difference(_lastDownloadPersist).inMilliseconds > 550) {
              _lastDownloadPersist = now;
              _db.upsertDownloadTask(task);
            }
            _notify();
          },
          onDone: () {
            if (!stdoutDone.isCompleted) stdoutDone.complete();
          },
          onError: (_) {
            if (!stdoutDone.isCompleted) stdoutDone.complete();
          },
        );

    process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          (line) {
            if (!isCurrent()) return;
            stderrTail.write('$line\n');
            if (stderrTail.length > 1200) {
              final text = stderrTail.toString();
              stderrTail
                ..clear()
                ..write(text.substring(text.length - 1200));
            }
          },
          onDone: () {
            if (!stderrDone.isCompleted) stderrDone.complete();
          },
          onError: (_) {
            if (!stderrDone.isCompleted) stderrDone.complete();
          },
        );

    unawaited(() async {
      final exitCode = await process.exitCode;
      await Future.wait([stdoutDone.future, stderrDone.future])
          .timeout(const Duration(seconds: 2), onTimeout: () => const []);
      if (!isCurrent()) return;
      _downloadProcesses.remove(task.id);
      task.speedBytes = 0;
      task.etaSeconds = null;
      task.updatedAt = DateTime.now().millisecondsSinceEpoch;

      if (task.status == DownloadStatus.canceled) {
        final partial = task.partialPath;
        if (partial != null && current?.path != partial) {
          try {
            final partialFile = File(partial);
            if (await partialFile.exists()) await partialFile.delete();
          } catch (_) {}
        }
        downloadTasks.removeWhere((entry) => entry.id == task.id);
        _db.deleteDownloadTask(task.id);
        _notify();
        _setNotice('已取消下载');
        unawaited(_scheduleDownloads());
        return;
      }
      if (task.status == DownloadStatus.paused ||
          task.status == DownloadStatus.queued) {
        _db.upsertDownloadTask(task);
        _notify();
        unawaited(_scheduleDownloads());
        return;
      }
      if (exitCode == 0) {
        task.progress = 1;
        task.status = DownloadStatus.completed;
        task.error = null;
        var path =
            outputPath ??
            _findDownloadOutput(outDir, task.fileBase, task.createdAt);
        final partial = task.partialPath;
        if (task.watchable && partial != null && await File(partial).exists()) {
          path = partial;
        }
        if (path != null) {
          final isPlayingOutput = current?.path == path;
          if (!isPlayingOutput) {
            path = await _finalizeDownloadPath(task, outDir, path);
          }
          task.outputPath = path;
          task.partialPath = null;
          _db.upsertDownloadTask(task);
          if (await File(path).exists()) {
            var media = mediaAtPath(path);
            if (media == null) {
              final active = current;
              if (active != null && active.path == path) {
                active.transient = false;
                active.title = task.title;
                active.sourceUrl ??= _sourceUrlForTask(task);
                active.lastPlayedAt = DateTime.now().millisecondsSinceEpoch;
                media = active;
              } else {
                media = MediaItem(
                  path: path,
                  title: task.title,
                  addedAt: task.createdAt,
                  sourceUrl: _sourceUrlForTask(task),
                );
              }
              _library.insert(0, media);
              _tryAssignSeries(media);
              _db.upsertMedia(media);
              _reloadCollections();
            } else {
              var changed = false;
              if (media.title != task.title) {
                media.title = task.title;
                changed = true;
              }
              if ((media.sourceUrl ?? '').trim().isEmpty) {
                final sourced = _sourceUrlForTask(task);
                if (sourced != null) {
                  media.sourceUrl = sourced;
                  changed = true;
                }
              }
              if (changed) _db.upsertMedia(media);
            }
            final switchedToLocal = await _switchToDownloadedFileIfWatching(
              task,
              path,
            );
            _setNotice(
              switchedToLocal
                  ? '下载完成，已切换到本地文件：${task.title}'
                  : '下载完成：${task.title}${isPlayingOutput ? '（正在播放）' : ''}',
            );
          } else {
            task.status = DownloadStatus.failed;
            task.error = '下载结束但未找到输出文件。';
            _db.upsertDownloadTask(task);
            _setNotice('下载完成但未找到文件：${task.title}');
          }
        } else {
          task.status = DownloadStatus.failed;
          task.error = '下载结束但未找到输出文件。';
          _db.upsertDownloadTask(task);
          _setNotice('下载完成但未找到文件：${task.title}');
        }
      } else {
        task.status = DownloadStatus.failed;
        final detail = stderrTail.toString().trim();
        task.error = detail.isEmpty
            ? 'yt-dlp 退出码 $exitCode'
            : _tailText(detail);
        _db.upsertDownloadTask(task);
        _setNotice('下载失败：${task.title}');
      }
      _notify();
      unawaited(_scheduleDownloads());
    }());
  }

  String? _findDownloadOutput(Directory dir, String? fileBase, int sinceMs) {
    if (fileBase != null && fileBase.trim().isNotEmpty) {
      try {
        final files =
            dir.listSync().whereType<File>().where((file) {
              final name = p.basename(file.path);
              if (name.endsWith('.part') || name.endsWith('.ytdl')) {
                return false;
              }
              return p.basenameWithoutExtension(name) == fileBase;
            }).toList()..sort(
              (a, b) => b.statSync().modified.compareTo(a.statSync().modified),
            );
        if (files.isNotEmpty) return files.first.path;
      } catch (_) {}
    }
    return _newestDownloadedFile(dir, sinceMs);
  }

  String? _newestDownloadedFile(Directory dir, int sinceMs) {
    try {
      final files =
          dir.listSync().whereType<File>().where((file) {
            final name = p.basename(file.path).toLowerCase();
            if (name.endsWith('.part') || name.endsWith('.ytdl')) return false;
            return file.statSync().modified.millisecondsSinceEpoch >=
                sinceMs - 5000;
          }).toList()..sort(
            (a, b) => b.statSync().modified.compareTo(a.statSync().modified),
          );
      return files.isEmpty ? null : files.first.path;
    } catch (_) {
      return null;
    }
  }

  String _tailText(String text) {
    final value = text.trim();
    if (value.length <= 360) return value;
    return '…${value.substring(value.length - 360)}';
  }

  DownloadTask? _taskById(String id) {
    for (final task in downloadTasks) {
      if (task.id == id) return task;
    }
    return null;
  }

  String? _sourceUrlForTask(DownloadTask task) {
    final url = task.url.trim();
    if (url.startsWith('http://') || url.startsWith('https://')) return url;
    return null;
  }

  Future<void> pauseDownload(String id) async {
    final task = _taskById(id);
    if (task == null) return;
    if (task.status == DownloadStatus.downloading) {
      task.status = DownloadStatus.paused;
      task.speedBytes = 0;
      task.etaSeconds = null;
      task.updatedAt = DateTime.now().millisecondsSinceEpoch;
      _db.upsertDownloadTask(task);
      _downloadProcesses[id]?.kill();
      _notify();
      _setNotice('已暂停下载：${task.title}');
    }
  }

  Future<void> resumeDownload(String id) async {
    final task = _taskById(id);
    if (task == null) return;
    if (task.status != DownloadStatus.paused &&
        task.status != DownloadStatus.failed) {
      return;
    }
    if (task.status == DownloadStatus.failed) {
      // Retry after a failure with a freshly resolved stream URL instead of
      // reusing the one that may have expired or been rejected.
      task.resolvedAtMs = 0;
    }
    task.status = DownloadStatus.queued;
    task.error = null;
    task.speedBytes = 0;
    task.etaSeconds = null;
    task.updatedAt = DateTime.now().millisecondsSinceEpoch;
    _db.upsertDownloadTask(task);
    _notify();
    unawaited(_scheduleDownloads());
  }

  Future<void> cancelDownload(String id) async {
    final task = _taskById(id);
    if (task == null) return;
    final process = _downloadProcesses[id];
    if (task.status == DownloadStatus.downloading && process != null) {
      task.status = DownloadStatus.canceled;
      task.updatedAt = DateTime.now().millisecondsSinceEpoch;
      process.kill();
      _notify();
      return;
    }
    downloadTasks.removeWhere((entry) => entry.id == id);
    _db.deleteDownloadTask(id);
    _startingDownloadIds.remove(id);
    _notify();
    _setNotice('已移除下载任务');
    unawaited(_scheduleDownloads());
  }

  Future<void> clearCompletedDownloads() async {
    final before = downloadTasks.length;
    downloadTasks.removeWhere(
      (task) => task.status == DownloadStatus.completed,
    );
    _db.clearCompletedDownloads();
    _notify();
    _setNotice(before == downloadTasks.length ? '没有已完成的下载' : '已清空已完成记录（文件仍保留）');
  }

  /// If the user is still playing the remote video that just finished
  /// downloading, switch to the local file at the same position and play
  /// state. The active queue keeps its order (the remote entry is replaced by
  /// the downloaded file) so list-loop continues through the same playlist.
  Future<bool> _switchToDownloadedFileIfWatching(
    DownloadTask task,
    String path,
  ) async {
    final media = current;
    if (media == null || !media.isRemote) return false;
    final sourceUrl = currentRemoteSourceUrl ?? media.path;
    final taskUrl = normalizeDownloadUrl(task.url);
    if (normalizeDownloadUrl(sourceUrl) != taskUrl) return false;
    final resumeMs = position.inMilliseconds;
    final wasPlaying = playing;
    final savedLoopA = loopAms;
    final savedLoopB = loopBms;
    final queue = _playQueue;
    var replacedInQueue = false;
    if (queue != null) {
      for (var i = 0; i < queue.length; i++) {
        if (normalizeDownloadUrl(queue[i]) == taskUrl) {
          queue[i] = path;
          replacedInQueue = true;
        }
      }
    }
    if (replacedInQueue) {
      _queueListId = null;
      await _openPathInternal(
        path,
        autoplay: wasPlaying,
        seedQueue: false,
        startAtMs: resumeMs,
      );
    } else {
      await _openPathInternal(path, autoplay: wasPlaying, startAtMs: resumeMs);
    }
    if (current?.path == path) {
      if (savedLoopA != null &&
          savedLoopB != null &&
          loopAms == null &&
          loopBms == null) {
        loopAms = savedLoopA;
        loopBms = savedLoopB;
      }
      _notify();
      return true;
    }
    return false;
  }

  Future<void> playDownloaded(DownloadTask task) async {
    final path = task.outputPath;
    if (path == null || !await File(path).exists()) {
      _setNotice('下载文件不存在：${task.title}');
      return;
    }
    await openPath(path, autoplay: true);
  }

  /// Plays the growing file of a single-file download while yt-dlp is still
  /// writing it. The transient player item never enters the media library;
  /// when the download finishes, the same item is promoted to a normal library
  /// entry if it is still playing.
  Future<void> playDownloadingTask(DownloadTask task) async {
    if (!task.watchable) {
      _setNotice('该格式需要合并音视频，下载完成后才能播放');
      return;
    }
    final path = task.partialPath;
    if (path == null || path.isEmpty) {
      _setNotice('还没有可播放的数据，请稍等片刻');
      return;
    }
    final file = File(path);
    if (!await file.exists() || await file.length() < 64 * 1024) {
      _setNotice('已下载的数据还不够播放，请稍后再试');
      return;
    }
    if (current?.path == path) {
      setSection(AppSection.player);
      return;
    }
    _playQueue = null;
    _queueIndex = 0;
    _queueListId = null;
    final item = MediaItem(
      path: path,
      title: '${task.title}（下载中）',
      transient: true,
      lastPlayedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await _openMedia(item, autoplay: true);
    if (error == null) {
      _setNotice('边下边看：${task.title}');
    } else {
      error = null;
      _notify();
      _setNotice('该视频暂时无法边下边看（索引可能位于文件末尾），下载完成后即可正常播放');
      setSection(AppSection.downloads);
    }
  }

  /// Renames a download task and, when possible, its final file and media
  /// library entry. Renaming while queued/downloading changes the final file
  /// name automatically when the download completes.
  Future<bool> renameDownloadTask(String id, String rawTitle) async {
    final task = _taskById(id);
    if (task == null) return false;
    final newTitle = rawTitle.trim();
    if (newTitle.isEmpty) {
      _setNotice('名称不能为空');
      return false;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    if (task.status == DownloadStatus.completed && task.outputPath != null) {
      final oldPath = task.outputPath!;
      if (current?.path == oldPath) {
        _setNotice('该视频正在播放器中打开，请先切换到其他视频再重命名');
        return false;
      }
      final file = File(oldPath);
      if (await file.exists()) {
        final dir = p.dirname(oldPath);
        final ext = p.extension(oldPath);
        final desiredBase = sanitizeFileName(newTitle);
        var newPath = oldPath;
        var renamedFile = false;
        if (p.basenameWithoutExtension(oldPath) != desiredBase) {
          newPath = uniqueFilePath(dir, desiredBase, ext, ignorePath: oldPath);
          try {
            await file.rename(newPath);
            renamedFile = true;
          } catch (exception) {
            _setNotice('重命名文件失败：$exception');
            return false;
          }
        }
        final index = _library.indexWhere((entry) => entry.path == oldPath);
        try {
          if (index >= 0) {
            _db.renameMediaPath(oldPath, newPath, title: newTitle);
            final toneOverride = _videoToneByPath.remove(oldPath);
            if (toneOverride != null) _videoToneByPath[newPath] = toneOverride;
            final audioPref = _audioTrackPrefs.remove(oldPath);
            if (audioPref != null) _audioTrackPrefs[newPath] = audioPref;
            final oldItem = _library[index];
            _library[index] = oldItem.copyWith(path: newPath, title: newTitle);
            final queue = _playQueue;
            if (queue != null) {
              for (var i = 0; i < queue.length; i++) {
                if (queue[i] == oldPath) queue[i] = newPath;
              }
            }
            _reloadCollections();
          }
        } catch (exception) {
          if (renamedFile) {
            try {
              await File(newPath).rename(oldPath);
            } catch (_) {}
          }
          _setNotice('重命名失败：$exception');
          return false;
        }
        task.title = newTitle;
        task.outputPath = newPath;
        task.updatedAt = now;
        _db.upsertDownloadTask(task);
        _notify();
        _setNotice('已重命名为「$newTitle」');
        return true;
      }
      task.title = newTitle;
      task.updatedAt = now;
      _db.upsertDownloadTask(task);
      final media = mediaAtPath(oldPath);
      if (media != null) {
        media.title = newTitle;
        _db.upsertMedia(media);
      }
      _notify();
      _setNotice('已重命名为「$newTitle」');
      return true;
    }
    task.title = newTitle;
    task.updatedAt = now;
    _db.upsertDownloadTask(task);
    _notify();
    _setNotice(
      task.status == DownloadStatus.downloading
          ? '已重命名为「$newTitle」，下载完成后会使用新文件名'
          : '已重命名为「$newTitle」',
    );
    return true;
  }

  Future<void> openDownloadsFolder() async {
    try {
      final dir = await YtDlpService.downloadsDirectory();
      if (Platform.isWindows) {
        await Process.start('explorer.exe', [dir.path]);
      } else if (Platform.isMacOS) {
        await Process.start('open', [dir.path]);
      } else {
        await Process.start('xdg-open', [dir.path]);
      }
    } catch (exception) {
      _setNotice('无法打开下载文件夹：$exception');
    }
  }

  /// Called before the window closes: pause the active worker and flush state.
  Future<void> shutdown() async {
    _quitting = true;
    _sleepTimer?.cancel();
    _sleepTimer = null;
    sleepEndsAt = null;
    sleepAtEnd = false;
    if (recording) await stopRecording();
    final pendingRecording = _recordingSave;
    if (pendingRecording != null) {
      try {
        await pendingRecording;
      } catch (_) {}
    }
    for (final entry in _downloadProcesses.entries.toList()) {
      final active = _taskById(entry.key);
      if (active == null || active.status != DownloadStatus.downloading) {
        continue;
      }
      active.status = DownloadStatus.paused;
      active.speedBytes = 0;
      active.etaSeconds = null;
      active.updatedAt = DateTime.now().millisecondsSinceEpoch;
      _db.upsertDownloadTask(active);
      entry.value.kill();
    }
    _startingDownloadIds.clear();
    try {
      if (_trayReady) {
        trayManager.removeListener(this);
        await trayManager.destroy();
        _trayReady = false;
      }
    } catch (_) {}
    await _localLlamaServer.stop();
    await flush();
  }

  // ---------------------------------------------------------------------------
  // Cloud translation configuration
  // ---------------------------------------------------------------------------

  void clearToolJobResult() {
    if (toolJobRunning) return;
    toolJobId = null;
    toolJobProgress = null;
    toolJobMessage = null;
    toolJobError = null;
    _notify();
  }

  Future<void> installTool(String id) async {
    if (toolJobRunning) return;
    toolJobRunning = true;
    toolJobId = id;
    toolJobProgress = 0;
    toolJobMessage = '准备下载…';
    toolJobError = null;
    _toolJobCancelRequested = false;
    _notify();
    try {
      final outcome = await ToolManager.install(
        id,
        onProgress: (progress, message) {
          final now = DateTime.now();
          if (progress == null ||
              progress >= 1 ||
              now.difference(_lastToolProgressNotify).inMilliseconds >= 120) {
            _lastToolProgressNotify = now;
            toolJobProgress = progress;
            toolJobMessage = message;
            _notify();
          }
        },
        isCancelled: () => _toolJobCancelRequested,
      );
      toolJobRunning = false;
      toolJobId = null;
      if (outcome.ok) {
        YtDlpService.resetCache();
        toolJobProgress = 1;
        toolJobMessage = outcome.message;
        toolJobError = null;
        _setNotice(outcome.message);
      } else {
        toolJobProgress = null;
        toolJobMessage = null;
        toolJobError = outcome.message;
        _setNotice(outcome.cancelled ? '已取消工具下载' : outcome.message);
      }
    } catch (exception) {
      toolJobRunning = false;
      toolJobId = null;
      toolJobProgress = null;
      toolJobMessage = null;
      toolJobError = '$exception';
      _setNotice('工具安装失败：$exception');
    }
    _notify();
  }

  void cancelToolJob() {
    if (!toolJobRunning) return;
    _toolJobCancelRequested = true;
    toolJobMessage = '正在取消…';
    _notify();
  }

  Future<bool> uninstallTool(String id) async {
    if (toolJobRunning) return false;
    try {
      await ToolManager.uninstall(id);
      YtDlpService.resetCache();
      toolJobMessage = '已删除组件。';
      toolJobError = null;
      _notify();
      _setNotice('已删除工具组件');
      return true;
    } catch (exception) {
      toolJobError = '删除失败：$exception';
      _notify();
      _setNotice('删除失败：$exception');
      return false;
    }
  }

  Future<void> _loadCloudApiKey() async {
    String stored = '';
    try {
      stored = (await _secretStore.read(_cloudKeyStorageKey))?.trim() ?? '';
    } catch (_) {}
    if (stored.isNotEmpty) {
      _cloudApiKey = stored;
      cloudKeyFromEnvironment = false;
      return;
    }
    final envKey = (Platform.environment['LUMAREEL_OPENAI_API_KEY'] ?? '')
        .trim();
    _cloudApiKey = envKey;
    cloudKeyFromEnvironment = envKey.isNotEmpty;
  }

  Future<void> saveCloudConfig({
    required String apiKey,
    required String baseUrl,
    required String model,
    String? asrBaseUrl,
    String? asrModel,
  }) async {
    final trimmedKey = apiKey.trim();
    if (trimmedKey.isNotEmpty) {
      try {
        await _secretStore.write(_cloudKeyStorageKey, trimmedKey);
        _cloudApiKey = trimmedKey;
        cloudKeyFromEnvironment = false;
      } catch (exception) {
        _setNotice('保存 API Key 失败：$exception');
        return;
      }
    }
    cloudBaseUrl = normalizeOpenAiBaseUrl(baseUrl);
    cloudModel = effectiveOpenAiModel(model);
    if (asrBaseUrl != null) {
      final trimmed = asrBaseUrl.trim();
      cloudAsrBaseUrl = trimmed.isEmpty ? '' : normalizeOpenAiBaseUrl(trimmed);
    }
    if (asrModel != null) {
      final trimmed = asrModel.trim();
      cloudAsrModel = trimmed.isEmpty ? 'whisper-1' : trimmed;
    }
    cloudTestOk = null;
    cloudTestMessage = null;
    await _saveSettings();
    _notify();
    _setNotice('云端翻译与识别配置已保存');
  }

  Future<void> clearCloudApiKey() async {
    try {
      await _secretStore.delete(_cloudKeyStorageKey);
    } catch (_) {}
    final envKey = (Platform.environment['LUMAREEL_OPENAI_API_KEY'] ?? '')
        .trim();
    _cloudApiKey = envKey;
    cloudKeyFromEnvironment = envKey.isNotEmpty;
    cloudTestOk = null;
    cloudTestMessage = null;
    _notify();
    _setNotice(envKey.isNotEmpty ? '已清除保存的密钥，当前使用环境变量' : '已清除云端 API 密钥');
  }

  Future<void> testCloudConnection() async {
    if (cloudTesting) return;
    if (!cloudTranslationReady) {
      cloudTestOk = false;
      cloudTestMessage = '请先填写并保存 API Key';
      _notify();
      return;
    }
    cloudTesting = true;
    cloudTestOk = null;
    cloudTestMessage = '正在测试连接…';
    _notify();
    final result = await cloudTranslator.testConnection();
    cloudTesting = false;
    cloudTestOk = result.ok;
    cloudTestMessage = result.message;
    _notify();
  }

  // ---------------------------------------------------------------------------
  // Local translation (llama-server + GGUF, auto-detected)
  // ---------------------------------------------------------------------------

  Future<void> _refreshLocalTranslationAssets() async {
    localTranslationAssets = await _localLlamaServer.refreshAssets();
    _notify();
  }

  Future<void> refreshLocalTranslation() async {
    await _refreshLocalTranslationAssets();
    _setNotice(
      localTranslationAssets == null
          ? '未找到本地翻译运行时或翻译 GGUF'
          : '已找到本地翻译：${localTranslationAssets!.modelLabel}',
    );
  }

  Future<void> setLocalTranslationEnabled(bool value) async {
    if (localTranslationEnabled == value) return;
    localTranslationEnabled = value;
    localTestOk = null;
    localTestMessage = null;
    if (!value) await _localLlamaServer.stop();
    await _saveSettings();
    _notify();
    _setNotice(value ? '已启用本地翻译，字幕翻译将使用本机模型' : '已关闭本地翻译，改用云端配置 / 仅原文');
  }

  /// Number of local translation batches sent in parallel (1/2/4). The local
  /// llama-server must have matching slots; changing restarts it when idle.
  Future<void> setLocalTranslationConcurrency(int value) async {
    final next = value.clamp(1, 4).toInt();
    if (localTranslationConcurrency == next) return;
    localTranslationConcurrency = next;
    _localLlamaServer.parallelSlots = next;
    await _saveSettings();
    final idle = !_subtitleTranslating && !_subtitleRecognizing;
    if (idle) {
      try {
        await _localLlamaServer.stop();
      } catch (_) {}
    }
    _notify();
    _setNotice(idle ? '本地翻译并行批次：$next（下次本地翻译生效）' : '本地翻译并行批次：$next（当前任务结束后生效）');
  }

  /// Whether local prompt stages (source proofreading / post-translation
  /// polish) run. Cloud translation is unaffected. Turning this off keeps
  /// translation + deterministic rules only and can make local jobs much faster.
  Future<void> setLocalPromptOptimizationEnabled(bool value) async {
    if (localPromptOptimizationEnabled == value) return;
    localPromptOptimizationEnabled = value;
    await _saveSettings();
    _notify();
    _setNotice(value ? '本地提示词优化已开启（识别校对 / 译后润色）' : '本地提示词优化已关闭（仅翻译与规则清理，速度更快）');
  }

  /// Switches the recognition engine between local Whisper and the
  /// OpenAI-compatible cloud ASR endpoint. Cloud ASR is only allowed when the
  /// cloud API key and an ASR model are configured.
  Future<void> setLocalAsrEnabled(bool value) async {
    if (localAsrEnabled == value) return;
    if (!value && !cloudAsrReady) {
      _setNotice('未配置云端识别 API Key 或 ASR 模型，请先在 设置 → 云端翻译 中填写并保存');
      return;
    }
    localAsrEnabled = value;
    await _saveSettings();
    _notify();
    _setNotice(
      value ? '识别引擎：本地 Whisper' : '识别引擎：云端 ASR（${cloudAsrModel.trim()}）',
    );
  }

  String _cloudAsrModelLabel() {
    if (!cloudAsrReady) return '云端 ASR（未配置）';
    final model = cloudAsrModel.trim().isEmpty ? '未配置模型' : cloudAsrModel.trim();
    final host = Uri.tryParse(effectiveCloudAsrBaseUrl)?.host;
    return host == null || host.isEmpty
        ? '云端 ASR · $model'
        : '云端 ASR · $model（$host）';
  }

  /// Starts (if needed) llama-server with the discovered GGUF and returns an
  /// OpenAI-compatible local translator. No network access is used.
  Future<OpenAiCompatibleTranslationProvider> _ensureLocalTranslator() async {
    final assets = await _localLlamaServer.ensureReady();
    if (assets == null) {
      final detail = _localLlamaServer.lastError;
      final detailLines = detail
          .split('\n')
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty)
          .toList();
      final tail = detailLines.isEmpty ? '' : '：${detailLines.last}';
      throw FormatException(
        '本地翻译模型启动失败。请确认本机有 llama-server 与翻译 GGUF（可复用已安装的 Transub Player 运行时，或把文件放入 Lumareel tools），也可在 设置 → 本地翻译 关闭本地翻译改用云端 API$tail',
      );
    }
    localTranslationAssets = assets;
    return OpenAiCompatibleTranslationProvider(
      apiKey: '',
      baseUrl: '${_localLlamaServer.baseUrl}/v1',
      model: _localLlamaServer.modelAlias ?? 'hymt',
      local: true,
      batchConcurrency: localTranslationConcurrency,
    );
  }

  /// Starts the local model and sends a minimal connection test. Used by the
  /// Settings page; progress is exposed via [localTesting] / [localTestMessage].
  Future<void> testLocalTranslationConnection() async {
    if (localTesting) return;
    localTesting = true;
    localTestOk = null;
    localTestMessage = '正在检测本地运行时与模型…';
    _notify();
    try {
      final assets = await _localLlamaServer.ensureReady();
      localTranslationAssets = assets;
      if (assets == null) {
        localTestOk = false;
        final detail = _localLlamaServer.lastError;
        final tail = detail.isEmpty
            ? ''
            : '：${detail.split('\n').where((line) => line.trim().isNotEmpty).last.trim()}';
        localTestMessage = '未找到或无法启动本地翻译模型（需要 llama-server + 翻译 GGUF）$tail';
      } else {
        localTestMessage = '模型已启动，正在测试翻译连接…';
        _notify();
        final provider = OpenAiCompatibleTranslationProvider(
          apiKey: '',
          baseUrl: '${_localLlamaServer.baseUrl}/v1',
          model: _localLlamaServer.modelAlias ?? 'hymt',
          local: true,
        );
        final result = await provider.testConnection();
        localTestOk = result.ok;
        localTestMessage = result.ok
            ? '${result.message} · ${assets.modelLabel} · ${assets.sourceLabel}'
            : result.message;
      }
    } catch (exception) {
      localTestOk = false;
      localTestMessage = '本地翻译测试失败：$exception';
    } finally {
      localTesting = false;
      _notify();
    }
  }

  /// Optional one-click install of the local translation runtime + model.
  /// Nothing is downloaded until this method is explicitly called from the
  /// Settings page; users may decline and keep using local-only transcription
  /// or the cloud fallback instead.
  Future<void> installLocalTranslation() async {
    if (localInstallRunning) return;
    localInstallRunning = true;
    localInstallError = null;
    localInstallStage = '准备安装本地翻译…';
    localInstallPercent = 0;
    _localInstallCancelRequested = false;
    _notify();
    try {
      final assets = await installLocalTranslationBundle(
        onProgress: (stage, progress) {
          localInstallStage = stage;
          if (progress != null) localInstallPercent = progress;
          _notify();
        },
        isCancelled: () => _localInstallCancelRequested,
      );
      localTranslationAssets = assets;
      localTranslationEnabled = true;
      localTestOk = null;
      localTestMessage = null;
      await _saveSettings();
      _setNotice('本地翻译已安装：${assets.modelLabel}');
    } on LocalTranslationInstallCanceled {
      localInstallError = null;
      _setNotice('已取消本地翻译安装');
    } catch (exception) {
      localInstallError = exception.toString();
      _setNotice('本地翻译安装失败：$exception');
    } finally {
      localInstallRunning = false;
      localInstallStage = null;
      localInstallPercent = null;
      _notify();
    }
  }

  void cancelLocalTranslationInstall() {
    if (!localInstallRunning) return;
    _localInstallCancelRequested = true;
    _setNotice('正在取消本地翻译安装…');
  }

  // ---------------------------------------------------------------------------
  // Subtitle studio (async pipeline)
  // ---------------------------------------------------------------------------

  /// Switches the active private optimization profile for subtitle filtering /
  /// translation and re-applies it to the current subtitle track.
  Future<void> setSubtitleProfile(String id) async {
    await setSubtitleProfiles([id]);
  }

  /// Replaces the ordered enabled-pack selection. Built-in cleanup always runs
  /// first; selected private packs are composed in order after any auto-match
  /// results. Empty input falls back to built-in cleanup only.
  Future<void> setSubtitleProfiles(List<String> ids) async {
    final normalized = <String>[];
    for (final raw in ids) {
      final id = raw.trim();
      if (id.isEmpty || normalized.contains(id)) continue;
      if (id != subtitleProfileAutoId &&
          !subtitleProfiles.any((profile) => profile.id == id)) {
        continue;
      }
      normalized.add(id);
    }
    if (normalized.isEmpty) normalized.add(subtitleDefaultProfileId);
    if (listEquals(normalized, subtitleProfileIds)) return;
    subtitleProfileIds = normalized;
    subtitleProfileId = normalized.contains(subtitleProfileAutoId)
        ? subtitleProfileAutoId
        : normalized.first;
    await _saveSettings();
    final media = current;
    if (media != null) await _loadSubtitleFor(media);
    _notify();
    final active = activeSubtitleProfile;
    _setNotice(active.builtin ? '字幕优化配置：默认清理' : '字幕优化配置：${active.name}');
  }

  Future<void> toggleSubtitleProfile(String id) async {
    if (id != subtitleProfileAutoId &&
        !subtitleProfiles.any((profile) => profile.id == id)) {
      return;
    }
    final next = List<String>.from(subtitleProfileIds);
    if (next.contains(id)) {
      next.remove(id);
    } else {
      next.add(id);
    }
    if (next.isEmpty) next.add(subtitleDefaultProfileId);
    await setSubtitleProfiles(next);
  }

  /// Re-reads private JSON profiles from disk (after the user edits them).
  Future<void> reloadSubtitleProfiles({bool announce = true}) async {
    final catalog = await loadSubtitleProfileCatalog();
    subtitleProfiles = catalog.profiles;
    subtitleProfileIssues = catalog.issues;
    final validIds = <String>[];
    for (final id in subtitleProfileIds) {
      if (id == subtitleProfileAutoId ||
          subtitleProfiles.any((profile) => profile.id == id)) {
        if (!validIds.contains(id)) validIds.add(id);
      }
    }
    final nextIds = validIds.isEmpty
        ? <String>[subtitleProfileAutoId]
        : validIds;
    if (!listEquals(nextIds, subtitleProfileIds)) {
      subtitleProfileIds = nextIds;
      subtitleProfileId = nextIds.contains(subtitleProfileAutoId)
          ? subtitleProfileAutoId
          : nextIds.first;
      await _saveSettings();
    } else {
      subtitleProfileId = nextIds.contains(subtitleProfileAutoId)
          ? subtitleProfileAutoId
          : nextIds.first;
    }
    final media = current;
    if (media != null) await _loadSubtitleFor(media);
    _notify();
    if (announce) {
      _setNotice(
        catalog.issues.isEmpty
            ? '已加载 ${subtitleProfiles.length} 个字幕优化配置'
            : '已加载 ${subtitleProfiles.length} 个字幕优化配置，${catalog.issues.length} 条问题',
      );
    }
  }

  Future<void> openSubtitleProfileFolder() async {
    try {
      await _openDirectory(await subtitleProfileDirectory());
    } catch (exception) {
      _setNotice('无法打开字幕优化配置目录：$exception');
    }
  }

  Future<void> deleteSubtitleProfile(String id) async {
    await removeSubtitleProfile(id);
    await reloadSubtitleProfiles(announce: false);
    _setNotice('已删除字幕优化配置：$id');
  }

  Future<void> updateSubtitleProfilePrompts(
    String id, {
    required String recognizeUserPrompt,
    required String postTranslateUserPrompt,
    String? translationPromptSuffix,
  }) async {
    await saveSubtitleProfilePrompts(
      id,
      recognizeUserPrompt: recognizeUserPrompt,
      postTranslateUserPrompt: postTranslateUserPrompt,
      translationPromptSuffix: translationPromptSuffix,
    );
    await reloadSubtitleProfiles(announce: false);
    _setNotice('已保存提示词设置：$id');
  }

  Future<String> createSubtitleProfileForPrompts({
    required String name,
    required List<String> filenameKeywords,
    required String translationPromptSuffix,
    required String recognizeUserPrompt,
    required String postTranslateUserPrompt,
  }) async {
    final id = await createSubtitleProfileWithPrompts(
      name: name,
      filenameKeywords: filenameKeywords,
      translationPromptSuffix: translationPromptSuffix,
      recognizeUserPrompt: recognizeUserPrompt,
      postTranslateUserPrompt: postTranslateUserPrompt,
    );
    await reloadSubtitleProfiles(announce: false);
    final next = <String>[
      ...subtitleProfileIds.where((existing) => existing != id),
      id,
    ];
    await setSubtitleProfiles(next);
    _setNotice('已创建并启用提示词配置：${name.trim().isEmpty ? '我的提示词配置' : name.trim()}');
    return id;
  }

  Future<void> startSubtitleJob({
    required MediaItem media,
    required String targetLanguage,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final requested = targetLanguage.trim();
    final effective = effectiveSubtitleTargetLanguage(
      requested,
      cloudReady: translationReady,
    );
    final needsTranslation = subtitleNeedsTranslation(effective);
    final useCloudAsr = !localAsrEnabled;
    final whisper = useCloudAsr ? null : await WhisperCppAsrProvider.discover();
    final profile = subtitleProfileForPath(media.path);
    final task = SubtitleTask(
      id: 'st-$now-${_subtitleIdSeq++}',
      mediaPath: media.path,
      title: media.title,
      targetLanguage: effective,
      useTranslation: needsTranslation,
      asrModel: useCloudAsr ? _cloudAsrModelLabel() : _asrModelLabel(whisper),
      translatorModel: _plannedTranslatorLabel(needsTranslation),
      optimizationProfile: _subtitleOptimizationLabel(
        profile,
        promptStagesActive:
            needsTranslation && promptStagesForCurrentEngineEnabled,
      ),
      createdAt: now,
      updatedAt: now,
    );
    subtitleTasks.insert(0, task);
    _db.upsertSubtitleTask(task);
    _setNotice(
      requested != effective
          ? '未配置可用的翻译服务，已改为仅识别原文并生成字幕：${task.title}'
          : '已加入字幕任务：${task.title}',
    );
    unawaited(_scheduleSubtitleJobs());
  }

  String _asrModelLabel(WhisperCppAsrProvider? whisper) => whisper == null
      ? '本地 Whisper（未检测到）'
      : '本地 Whisper · ${p.basename(whisper.modelPath)}';

  String _subtitleOptimizationLabel(
    SubtitleOptimizationProfile profile, {
    required bool promptStagesActive,
  }) {
    final stages = <String>[];
    if (promptStagesActive) {
      if (profile.recognizeUserPrompt.trim().isNotEmpty) stages.add('识别校对');
      if (profile.postTranslateUserPrompt.trim().isNotEmpty) stages.add('译后润色');
    }
    if (stages.isEmpty) return profile.name;
    return '${profile.name}（提示词：${stages.join(' + ')}）';
  }

  String _cloudTranslatorLabel() {
    final model = cloudModel.trim().isEmpty ? '未配置模型' : cloudModel.trim();
    final host = Uri.tryParse(cloudBaseUrl)?.host;
    return host == null || host.isEmpty ? '云端 · $model' : '云端 · $model（$host）';
  }

  String _plannedTranslatorLabel(bool needsTranslation) {
    if (!needsTranslation) return '仅识别原文';
    if (localTranslationEnabled) {
      final model = localTranslationAssets?.modelLabel;
      return model == null || model.isEmpty ? '本地 · 未找到模型' : '本地 · $model';
    }
    return _cloudTranslatorLabel();
  }

  Future<void> _scheduleSubtitleJobs() async {
    _scheduleSubtitleRecognition();
    _scheduleSubtitleTranslation();
  }

  void _scheduleSubtitleRecognition() {
    if (_subtitleRecognizing) return;
    SubtitleTask? next;
    for (final task in subtitleTasks) {
      if (task.stage == SubtitleStage.queued) {
        if (next == null || task.createdAt < next.createdAt) next = task;
      }
    }
    if (next == null) return;
    _subtitleRecognizing = true;
    unawaited(_runSubtitleRecognition(next));
  }

  void _scheduleSubtitleTranslation() {
    if (_subtitleTranslating) return;
    SubtitleTask? next;
    for (final task in subtitleTasks) {
      if (task.stage == SubtitleStage.waitingTranslation) {
        if (next == null || task.createdAt < next.createdAt) next = task;
      }
    }
    if (next == null) return;
    _subtitleTranslating = true;
    unawaited(_runSubtitleTranslation(next));
  }

  /// Starts llama-server while Whisper is recognizing, so local model loading
  /// is hidden behind the first recognition stage.
  Future<void> _prewarmLocalTranslator() async {
    if (!localTranslationEnabled ||
        !translationReady ||
        _localLlamaServer.isRunning) {
      return;
    }
    try {
      await _ensureLocalTranslator();
    } catch (_) {
      // The translation worker retries and surfaces a clear error if needed.
    }
  }

  Future<void> _completeSubtitleTask(
    SubtitleTask task,
    SubtitlePipelineResult result,
  ) async {
    task.stage = SubtitleStage.completed;
    task.progress = 1;
    task.originalPath = result.originalPath;
    task.translatedPath = result.translatedPath;
    task.dualPath = result.dualPath;
    task.error = null;
    task.updatedAt = DateTime.now().millisecondsSinceEpoch;
    _recognizedSubtasks.remove(task.id);
    _db.upsertSubtitleTask(task);

    final media = mediaAtPath(task.mediaPath);
    if (media != null) {
      media.subtitlePath = result.dualPath ?? result.originalPath;
      _db.upsertMedia(media);
      if (current?.path == media.path) {
        await _loadSubtitleFor(media);
        subtitlesEnabled = true;
        await _saveSettings();
      }
    }
    _setNotice(
      result.warnings.isEmpty
          ? '字幕已生成：${task.title}'
          : '字幕已生成：${task.title}（${result.warnings.first}）',
    );
  }

  Future<void> _failSubtitleTask(SubtitleTask task, Object exception) async {
    final recognized = _recognizedSubtasks[task.id];
    if (recognized != null && (task.originalPath ?? '').trim().isEmpty) {
      task.originalPath = recognized.originalPath;
    }
    task.stage = SubtitleStage.failed;
    task.error = exception.toString().replaceFirst('FormatException: ', '');
    task.updatedAt = DateTime.now().millisecondsSinceEpoch;
    _db.upsertSubtitleTask(task);
    _setNotice('字幕任务失败：${task.title}');
  }

  /// Recognition worker: validate tools, transcribe, write the original SRT and
  /// hand the task over to the translation queue (or finish original-only
  /// tasks immediately). It never waits for translation, so the next queued
  /// task can start extracting / transcribing while translation is in flight.
  Future<void> _runSubtitleRecognition(SubtitleTask task) async {
    try {
      final taskProfile = subtitleProfileForPath(task.mediaPath);
      task.optimizationProfile = _subtitleOptimizationLabel(
        taskProfile,
        promptStagesActive:
            task.useTranslation &&
            translationReady &&
            promptStagesForCurrentEngineEnabled,
      );
      SubtitleRecognitionResult? recognized = _recognizedSubtasks[task.id];
      if (recognized != null && !await File(recognized.originalPath).exists()) {
        _recognizedSubtasks.remove(task.id);
        recognized = null;
      }
      if (recognized == null) {
        final previousOriginal = (task.originalPath ?? '').trim();
        if (previousOriginal.isNotEmpty) {
          recognized = await loadRecognizedSubtitle(
            previousOriginal,
            profile: taskProfile,
          );
          if (recognized != null) _recognizedSubtasks[task.id] = recognized;
        }
      }

      if (task.useTranslation && !translationReady) {
        task.useTranslation = false;
        task.targetLanguage = subtitleOriginalOnly;
        task.updatedAt = DateTime.now().millisecondsSinceEpoch;
        task.optimizationProfile = _subtitleOptimizationLabel(
          taskProfile,
          promptStagesActive: false,
        );
        _db.upsertSubtitleTask(task);
        _notify();
        _setNotice('未配置可用的翻译服务，已改为仅识别原文并生成字幕：${task.title}');
      }

      if (recognized == null) {
        if (task.useTranslation && localTranslationEnabled) {
          // Model loading overlaps ffmpeg + Whisper.
          unawaited(_prewarmLocalTranslator());
        }
        final ffmpeg = await YtDlpService.ffmpegPath();
        if (ffmpeg == null) {
          throw const FormatException(
            '未找到 ffmpeg。请运行 tool/fetch_tools.ps1 或把 ffmpeg.exe 放到应用 tools 目录。',
          );
        }
        final AsrProvider recognizer;
        if (!localAsrEnabled) {
          if (!cloudAsrReady) {
            throw const FormatException(
              '云端识别未配置 API Key 或 ASR 模型。请在 设置 → 云端翻译 中填写并保存，或切回本地 Whisper。',
            );
          }
          recognizer = cloudAsr;
          task.asrModel = _cloudAsrModelLabel();
        } else {
          final whisper = await WhisperCppAsrProvider.discover();
          if (whisper == null) {
            throw const FormatException(
              '未检测到 whisper.cpp 或模型。请把 whisper-cli.exe 与 ggml-*.bin 放到应用数据目录的 tools 文件夹。',
            );
          }
          recognizer = whisper;
          task.asrModel = _asrModelLabel(whisper);
        }
        SubtitlePromptOptimizer? promptOptimizer;
        if (task.useTranslation &&
            translationReady &&
            promptStagesForCurrentEngineEnabled &&
            taskProfile.recognizeUserPrompt.trim().isNotEmpty) {
          try {
            promptOptimizer = localTranslationEnabled
                ? await _ensureLocalTranslator()
                : cloudTranslator;
          } catch (_) {
            promptOptimizer = null;
          }
        }
        final pipeline = SubtitlePipeline(
          ffmpegPath: ffmpeg,
          asr: recognizer,
          profile: taskProfile,
          promptOptimizer: promptOptimizer,
          promptStagesEnabled: promptStagesForCurrentEngineEnabled,
          audioEnhanceMode: subtitleAudioEnhanceMode,
          chunkLongAudio: longAudioChunkingEnabled,
          audioChunkSeconds:
              int.tryParse(
                Platform.environment['LUMAREEL_AUDIO_CHUNK_SECONDS'] ?? '',
              ) ??
              600,
          audioChunkOverlapSeconds:
              int.tryParse(
                Platform.environment['LUMAREEL_AUDIO_CHUNK_OVERLAP_SECONDS'] ??
                    '',
              ) ??
              2,
          audioChunkConcurrency:
              int.tryParse(
                Platform.environment['LUMAREEL_AUDIO_CHUNK_CONCURRENCY'] ?? '',
              ) ??
              2,
        );
        recognized = await pipeline.recognize(
          task.mediaPath,
          onStage: (stage, progress) {
            if (stage == SubtitleStage.completed) return;
            task.stage = stage;
            task.progress = progress;
            task.updatedAt = DateTime.now().millisecondsSinceEpoch;
            _db.upsertSubtitleTask(task);
            _notify();
          },
        );
        _recognizedSubtasks[task.id] = recognized;
      }

      task.originalPath = recognized.originalPath;
      task.asrModel ??= '本地 Whisper（复用已识别原文）';
      task.updatedAt = DateTime.now().millisecondsSinceEpoch;
      if (task.useTranslation && translationReady) {
        task.stage = SubtitleStage.waitingTranslation;
        task.progress = 0.66;
        task.error = null;
        task.translatorModel = _plannedTranslatorLabel(true);
        _db.upsertSubtitleTask(task);
        _notify();
      } else {
        // Original-only tasks are done as soon as recognition finishes; they do
        // not sit behind another task's translation.
        task.stage = SubtitleStage.exporting;
        task.progress = 0.9;
        task.translatorModel = '仅识别原文';
        _db.upsertSubtitleTask(task);
        _notify();
        final originalWarnings = <String>[...recognized.warnings];
        if (taskProfile.recognizeUserPrompt.trim().isNotEmpty) {
          originalWarnings.add('仅识别原文任务未启用提示词优化，已跳过识别后校对。');
        }
        await _completeSubtitleTask(
          task,
          SubtitlePipelineResult(
            originalPath: recognized.originalPath,
            segments: recognized.segments,
            warnings: originalWarnings,
          ),
        );
      }
    } catch (exception) {
      await _failSubtitleTask(task, exception);
    } finally {
      _subtitleRecognizing = false;
      _notify();
      unawaited(_scheduleSubtitleJobs());
    }
  }

  /// Translation worker: translate + export the oldest recognized task. While
  /// it runs (llama-server or cloud), the recognition worker can keep working
  /// on the next queued video.
  Future<void> _runSubtitleTranslation(SubtitleTask task) async {
    try {
      final taskProfile = subtitleProfileForPath(task.mediaPath);
      task.optimizationProfile = _subtitleOptimizationLabel(
        taskProfile,
        promptStagesActive:
            task.useTranslation &&
            translationReady &&
            promptStagesForCurrentEngineEnabled,
      );
      var recognized = _recognizedSubtasks[task.id];
      if (recognized == null) {
        final original = (task.originalPath ?? '').trim();
        if (original.isNotEmpty) {
          recognized = await loadRecognizedSubtitle(
            original,
            profile: taskProfile,
          );
          if (recognized != null) _recognizedSubtasks[task.id] = recognized;
        }
      }
      if (recognized == null) {
        // Recognition output vanished; requeue so the recognition worker can
        // rebuild it from scratch.
        task.stage = SubtitleStage.queued;
        task.progress = 0;
        task.updatedAt = DateTime.now().millisecondsSinceEpoch;
        _db.upsertSubtitleTask(task);
        _notify();
        return;
      }

      if (task.useTranslation && !translationReady) {
        task.useTranslation = false;
        task.targetLanguage = subtitleOriginalOnly;
        task.updatedAt = DateTime.now().millisecondsSinceEpoch;
        task.optimizationProfile = _subtitleOptimizationLabel(
          taskProfile,
          promptStagesActive: false,
        );
        _db.upsertSubtitleTask(task);
        _notify();
        _setNotice('未配置可用的翻译服务，已改为仅识别原文并生成字幕：${task.title}');
      }

      TranslationProvider translator;
      String translatorLabel;
      if (!task.useTranslation) {
        translator = NoTranslationProvider();
        translatorLabel = '仅识别原文';
      } else if (localTranslationEnabled) {
        translator = await _ensureLocalTranslator();
        final model = localTranslationAssets?.modelLabel;
        translatorLabel = model == null || model.isEmpty
            ? '本地 · 本地模型'
            : '本地 · $model';
      } else {
        translator = cloudTranslator;
        translatorLabel = _cloudTranslatorLabel();
      }
      if (task.useTranslation && !translator.isAvailable) {
        throw FormatException(
          localTranslationEnabled ? '本地翻译服务未就绪，请检查 设置 → 本地翻译。' : '未配置云端翻译 API 密钥。请在 设置 → 云端翻译 中保存 API Key，或设置 LUMAREEL_OPENAI_API_KEY 环境变量后重试，或选择「仅识别原文」。',
        );
      }
      task.translatorModel = translatorLabel;
      task.updatedAt = DateTime.now().millisecondsSinceEpoch;
      _db.upsertSubtitleTask(task);
      _notify();

      final pipeline = SubtitlePipeline(
        translator: translator,
        targetLanguage: task.targetLanguage,
        useTranslation: task.useTranslation,
        profile: taskProfile,
        promptOptimizer: translator is SubtitlePromptOptimizer
            ? translator as SubtitlePromptOptimizer
            : null,
        promptStagesEnabled: promptStagesForCurrentEngineEnabled,
      );
      final result = await pipeline.translateAndExport(
        recognized,
        task.mediaPath,
        onStage: (stage, progress) {
          if (stage == SubtitleStage.completed) return;
          task.stage = stage;
          task.progress = progress;
          task.updatedAt = DateTime.now().millisecondsSinceEpoch;
          _db.upsertSubtitleTask(task);
          _notify();
        },
      );
      await _completeSubtitleTask(task, result);
    } catch (exception) {
      await _failSubtitleTask(task, exception);
    } finally {
      _subtitleTranslating = false;
      _notify();
      unawaited(_scheduleSubtitleJobs());
    }
  }

  Future<void> retrySubtitleTask(String id) async {
    SubtitleTask? task;
    for (final candidate in subtitleTasks) {
      if (candidate.id == id) task = candidate;
    }
    if (task == null || task.isRunning || task.isCompleted) return;
    var fellBackToOriginal = false;
    if (task.useTranslation && !translationReady) {
      task.useTranslation = false;
      task.targetLanguage = subtitleOriginalOnly;
      fellBackToOriginal = true;
    }
    task.stage = SubtitleStage.queued;
    task.progress = 0;
    task.error = null;
    task.updatedAt = DateTime.now().millisecondsSinceEpoch;
    _db.upsertSubtitleTask(task);
    _notify();
    if (fellBackToOriginal) {
      _setNotice('未配置可用的翻译服务，已改为仅识别原文重试：${task.title}');
    }
    unawaited(_scheduleSubtitleJobs());
  }

  Future<void> removeSubtitleTask(String id) async {
    final task = subtitleTasks.where((task) => task.id == id).toList();
    if (task.isEmpty || task.first.isRunning) return;
    subtitleTasks.removeWhere((entry) => entry.id == id);
    _recognizedSubtasks.remove(id);
    _db.deleteSubtitleTask(id);
    _notify();
  }

  /// Removes completed task records only; generated SRT files stay on disk.
  Future<void> clearCompletedSubtitleTasks() async {
    final completed = subtitleTasks.where((task) => task.isCompleted).toList();
    if (completed.isEmpty) {
      _setNotice('没有已完成的字幕任务');
      return;
    }
    subtitleTasks.removeWhere((task) => task.isCompleted);
    for (final task in completed) {
      _recognizedSubtasks.remove(task.id);
      _db.deleteSubtitleTask(task.id);
    }
    _notify();
    _setNotice('已清理 ${completed.length} 个已完成字幕任务（不会删除已导出的 SRT 文件）');
  }

  Future<void> loadSubtitleTask(SubtitleTask task) async {
    if (!task.isCompleted) return;
    await openPath(task.mediaPath, autoplay: false);
  }

  // ---------------------------------------------------------------------------
  // Clipboard detection & quick open
  // ---------------------------------------------------------------------------

  Future<void> _startClipboardWatch() async {
    if (!clipboardMonitoring) return;
    try {
      _lastClipboardText = (await Pasteboard.text)?.trim();
    } catch (_) {
      _lastClipboardText = null;
    }
    _clipboardTimer?.cancel();
    _clipboardTimer = Timer.periodic(const Duration(milliseconds: 850), (
      _,
    ) async {
      if (_disposed || !clipboardMonitoring || _clipboardPolling) return;
      _clipboardPolling = true;
      try {
        final text = (await Pasteboard.text)?.trim();
        if (text != null && text.isNotEmpty && text != _lastClipboardText) {
          _lastClipboardText = text;
          final url = extractFirstUrl(text);
          if (url != null &&
              url != _dismissedClipboardUrl &&
              url != current?.path &&
              url != clipboardUrl) {
            clipboardUrl = url;
            _clipboardHideTimer?.cancel();
            _clipboardHideTimer = Timer(
              const Duration(seconds: 12),
              dismissClipboardSuggestion,
            );
            _notify();
          }
        }
      } catch (_) {
        // Clipboard can be temporarily locked by another app; ignore the tick.
      } finally {
        _clipboardPolling = false;
      }
    });
  }

  Future<void> setClipboardMonitoring(bool value) async {
    clipboardMonitoring = value;
    if (!value) dismissClipboardSuggestion();
    await _saveSettings();
    if (value && _clipboardTimer == null) unawaited(_startClipboardWatch());
    if (!value) {
      _clipboardTimer?.cancel();
      _clipboardTimer = null;
    }
    _notify();
  }

  /// Enters the borderless, full-window playback mode (no title bar/sidebar/
  /// page header) and restores the normal window on exit.
  Future<void> setMinimalMode(bool value) async {
    if (minimalMode == value) return;
    if (value && miniMode) await setMiniMode(false);
    minimalMode = value;
    _notify();
    try {
      await wm.windowManager.setFullScreen(value);
    } catch (_) {}
  }

  /// Single toggle used by every fullscreen button / shortcut. Calling
  /// `setMinimalMode(true)` while already fullscreen is intentionally a no-op,
  /// so the control layer must route through this state-aware toggle.
  Future<void> toggleMinimalMode() => setMinimalMode(!minimalMode);

  /// Toggles the small always-on-top window. The previous window size,
  /// position, always-on-top state and minimum size are restored on exit.
  Future<void> setMiniMode(bool value) async {
    if (miniMode == value) return;
    if (value) {
      try {
        await _flushMiniGeometry();
        if (minimalMode) {
          minimalMode = false;
          try {
            await wm.windowManager.setFullScreen(false);
          } catch (_) {}
        }
        if (await wm.windowManager.isMaximized()) {
          await wm.windowManager.unmaximize();
        }
        final beforeBounds = await wm.windowManager.getBounds();
        _miniPrevSize = beforeBounds.size;
        _miniPrevPosition = beforeBounds.topLeft;
        _miniPrevAlwaysOnTop = await wm.windowManager.isAlwaysOnTop();
        miniMode = true;
        _notify();
        await Future<void>.delayed(const Duration(milliseconds: 60));
        await wm.windowManager.setMinimumSize(
          const Size(
            MiniWindowGeometry.minimumWidth,
            MiniWindowGeometry.minimumHeight,
          ),
        );
        await wm.windowManager.setResizable(true);
        await wm.windowManager.setAlwaysOnTop(true);
        final target = _fittedMiniGeometry();
        await wm.windowManager.setBounds(
          Rect.fromLTWH(target.left, target.top, target.width, target.height),
        );
      } catch (_) {
        miniMode = false;
        _notify();
      }
    } else {
      try {
        await _flushMiniGeometry();
        await wm.windowManager.setAlwaysOnTop(_miniPrevAlwaysOnTop);
        final size = _miniPrevSize;
        if (size != null) await wm.windowManager.setSize(size);
        final position = _miniPrevPosition;
        if (position != null) await wm.windowManager.setPosition(position);
        await wm.windowManager.setMinimumSize(const Size(1180, 720));
        await Future<void>.delayed(const Duration(milliseconds: 60));
        miniMode = false;
        _notify();
        await wm.windowManager.focus();
      } catch (_) {
        miniMode = false;
        _notify();
      }
    }
  }

  /// Last usable mini-window frame: the viewer's remembered size/position when
  /// available, otherwise the familiar 440×280 near the current window origin.
  MiniWindowGeometry _fittedMiniGeometry() {
    final workArea = _miniWorkArea();
    final remembered = _savedMiniGeometry;
    final previous = _miniPrevPosition ?? const Offset(80, 80);
    final fallbackSize = Size(
      math.min(MiniWindowGeometry.defaultWidth, workArea.width),
      math.min(MiniWindowGeometry.defaultHeight, workArea.height),
    );
    final base =
        remembered ??
        MiniWindowGeometry(
          width: fallbackSize.width,
          height: fallbackSize.height,
          left: previous.dx
              .clamp(
                workArea.left,
                math.max(workArea.left, workArea.right - fallbackSize.width),
              )
              .toDouble(),
          top: previous.dy
              .clamp(
                workArea.top,
                math.max(workArea.top, workArea.bottom - fallbackSize.height),
              )
              .toDouble(),
        );
    return base.fitTo(workArea);
  }

  /// Usable desktop area on the display containing the current mini window
  /// (or the main window / primary display on first launch).
  Rect _miniWorkArea() {
    try {
      final displays = nativeapi.DisplayManager.instance.getAll();
      if (displays.isNotEmpty) {
        final origin = _miniPrevPosition ?? Offset.zero;
        final display = displays.firstWhere(
          (display) {
            final bounds = Rect.fromLTWH(
              display.position.x,
              display.position.y,
              display.size.width,
              display.size.height,
            );
            return bounds.contains(origin);
          },
          orElse: () =>
              nativeapi.DisplayManager.instance.getPrimary() ?? displays.first,
        );
        final work = display.workArea.toRect();
        if (work.width > 0 && work.height > 0) return work;
      }
    } catch (_) {}
    final view = WidgetsBinding.instance.platformDispatcher.views.firstOrNull;
    final physical = view?.physicalSize ?? const Size(1920, 1080);
    final ratio = view?.devicePixelRatio ?? 1.0;
    return Rect.fromLTWH(0, 0, physical.width / ratio, physical.height / ratio);
  }

  /// Persists the current mini frame after the user finishes moving or
  /// resizing, so the next mini launch opens where it was left.
  void _rememberMiniGeometry() {
    if (!miniMode || _persistingMiniGeometry) return;
    _miniGeometryTimer?.cancel();
    _miniGeometryTimer = Timer(const Duration(milliseconds: 320), () async {
      if (!miniMode || _disposed) return;
      _persistingMiniGeometry = true;
      try {
        final bounds = await wm.windowManager.getBounds();
        if (!miniMode || bounds.width <= 0 || bounds.height <= 0) return;
        final next = MiniWindowGeometry(
          width: bounds.width,
          height: bounds.height,
          left: bounds.left,
          top: bounds.top,
        ).fitTo(_miniWorkArea());
        if (_savedMiniGeometry == next) return;
        _savedMiniGeometry = next;
        await _saveSettings();
      } catch (_) {
      } finally {
        _persistingMiniGeometry = false;
      }
    });
  }

  /// Called from window move/resize listeners while in the compact window.
  void noteMiniGeometryChanged() => _rememberMiniGeometry();

  void noteWindowGeometryChanged() {
    if (miniMode) _rememberMiniGeometry();
  }

  /// Saves the frame before leaving mini mode or closing the window so quick
  /// close-right-after-drag still remembers the last position.
  Future<void> _flushMiniGeometry() async {
    _miniGeometryTimer?.cancel();
    if (!miniMode) return;
    try {
      final bounds = await wm.windowManager.getBounds();
      if (bounds.width <= 0 || bounds.height <= 0) return;
      _savedMiniGeometry = MiniWindowGeometry(
        width: bounds.width,
        height: bounds.height,
        left: bounds.left,
        top: bounds.top,
      ).fitTo(_miniWorkArea());
      await _saveSettings();
    } catch (_) {}
  }

  /// Marks the one-time minimal-fullscreen pointer / keyboard guide as seen.
  Future<void> dismissMinimalModeGuide() async {
    if (minimalModeGuideSeen) return;
    minimalModeGuideSeen = true;
    await _saveSettings();
    _notify();
  }

  // ---------------------------------------------------------------------------
  // System tray & window lifecycle
  // ---------------------------------------------------------------------------

  Future<void> _initTray() async {
    if (_trayReady) return;
    try {
      final support = await getApplicationSupportDirectory();
      final dir = Directory(p.join(support.path, 'icons'));
      if (!await dir.exists()) await dir.create(recursive: true);
      final iconFile = File(p.join(dir.path, 'tray_icon.png'));
      // Always refresh the cached copy from the bundled asset. Older builds
      // only copied the icon when missing, which left an outdated/stale tray
      // icon in AppData even after the asset was redesigned.
      final data = await rootBundle.load('assets/icon/tray_icon.png');
      await iconFile.writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        flush: true,
      );
      trayManager.addListener(this);
      await trayManager.setIcon(iconFile.path, iconSize: 18);
      await trayManager.setToolTip('Lumareel');
      await trayManager.setContextMenu(
        Menu(
          items: [
            MenuItem(key: 'show', label: '显示 Lumareel'),
            MenuItem(key: 'toggle_play', label: '播放 / 暂停'),
            MenuItem.separator(),
            MenuItem(key: 'exit', label: '退出 Lumareel'),
          ],
        ),
      );
      _trayReady = true;
    } catch (_) {
      try {
        trayManager.removeListener(this);
      } catch (_) {}
      _trayReady = false;
    }
  }

  Future<void> showMainWindow() async {
    try {
      if (await wm.windowManager.isMinimized()) {
        await wm.windowManager.restore();
      }
      await wm.windowManager.show();
      await wm.windowManager.focus();
      if (_trayReady) {
        try {
          await trayManager.setToolTip('Lumareel');
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<void> minimizeWindow() async {
    if (minimizeToTray && _trayReady) {
      await hideToTray();
      return;
    }
    try {
      await wm.windowManager.minimize();
    } catch (_) {}
  }

  Future<void> hideToTray() async {
    try {
      await wm.windowManager.hide();
      if (_trayReady) {
        try {
          await trayManager.setToolTip('Lumareel · 点击托盘图标恢复');
        } catch (_) {}
      }
    } catch (_) {}
  }

  /// Returns true when the close request was turned into hiding to the tray.
  Future<bool> handleCloseRequest() async {
    if (!closeToTray || !_trayReady) return false;
    await hideToTray();
    return true;
  }

  Future<void> quitFromTray() async {
    await shutdown();
    try {
      await wm.windowManager.close();
    } catch (_) {
      exit(0);
    }
  }

  Future<void> setMinimizeToTray(bool value) async {
    if (minimizeToTray == value) return;
    minimizeToTray = value;
    await _saveSettings();
    _notify();
    _setNotice(value ? '最小化时将隐藏到系统托盘' : '最小化时将留在任务栏');
  }

  Future<void> setCloseToTray(bool value) async {
    if (closeToTray == value) return;
    closeToTray = value;
    await _saveSettings();
    _notify();
    _setNotice(value ? '关闭窗口时将隐藏到系统托盘' : '关闭窗口时将退出应用');
  }

  @override
  void onTrayIconMouseDown() {
    unawaited(showMainWindow());
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'show':
        unawaited(showMainWindow());
      case 'toggle_play':
        unawaited(togglePlay());
      case 'exit':
        unawaited(quitFromTray());
    }
  }

  /// Suppresses UI notifications while the native window move loop is active,
  /// so dragging the frameless window does not rebuild the whole interface
  /// underneath the moving window.
  void beginWindowDrag() {
    _windowDragging = true;
    _windowDragTimer?.cancel();
    // Short fallback for a simple click on the title bar (no movement, and the
    // native move loop may swallow the pointer-up event).
    _windowDragTimer = Timer(const Duration(milliseconds: 220), endWindowDrag);
  }

  /// Called from window move events. Always re-arms the suppression, even if
  /// a previous idle timer already elapsed while the button was still held, so
  /// a slow drag with pauses never starts rebuilding mid-move.
  void noteWindowMove() {
    _windowDragging = true;
    _windowDragTimer?.cancel();
    _windowDragTimer = Timer(const Duration(milliseconds: 260), endWindowDrag);
  }

  void endWindowDrag() {
    _windowDragTimer?.cancel();
    _windowDragTimer = null;
    if (!_windowDragging) return;
    _windowDragging = false;
    playheadTick.value++;
    _notify();
  }

  void dismissClipboardSuggestion() {
    if (clipboardUrl != null) _dismissedClipboardUrl = clipboardUrl;
    clipboardUrl = null;
    _clipboardHideTimer?.cancel();
    _clipboardHideTimer = null;
    _notify();
  }

  Future<void> playClipboardSuggestion() async {
    final url = clipboardUrl;
    if (url == null) return;
    clipboardUrl = null;
    _dismissedClipboardUrl = url;
    _clipboardHideTimer?.cancel();
    setSection(AppSection.player);
    _notify();
    await openQuickUrl(url);
  }

  /// Consumes the current clipboard suggestion and returns its URL. Used by the
  /// UI flow that shows the persistent resolving indicator and result dialogs.
  String? takeClipboardSuggestion() {
    final url = clipboardUrl;
    if (url == null) return null;
    clipboardUrl = null;
    _dismissedClipboardUrl = url;
    _clipboardHideTimer?.cancel();
    _notify();
    return url;
  }

  Future<void> openQuickUrl(String raw) async {
    final url = extractFirstUrl(raw);
    if (url == null) {
      _setNotice('请粘贴一个 http/https 视频链接');
      return;
    }
    setSection(AppSection.player);
    _setNotice('正在解析链接…');
    try {
      final info = await YtDlpService.resolve(url);
      if (info.isPlaylist) {
        _setNotice('检测到视频列表，请到下载页解析并勾选条目');
        setSection(AppSection.downloads);
        return;
      }
      await playRemoteUrl(title: info.title, webpageUrl: url);
    } catch (exception) {
      _setNotice(
        '解析失败：${exception.toString().replaceFirst('YtDlpException: ', '')}',
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Persistence helpers
  // ---------------------------------------------------------------------------

  void _setNotice(String message, {String? filePath, String? fileActionLabel}) {
    notice = message;
    noticeFilePath = filePath;
    noticeFileActionLabel = fileActionLabel;
    _noticeTimer?.cancel();
    _noticeTimer = Timer(const Duration(milliseconds: 3200), () {
      notice = null;
      noticeFilePath = null;
      noticeFileActionLabel = null;
      _notify();
    });
    _notify();
  }

  /// Public notice helper for UI flows outside the controller.
  void showNotice(String message) => _setNotice(message);

  void _syncCurrentPosition() {
    final media = current;
    if (media == null || media.isRemote || media.transient) return;
    final total = duration.inMilliseconds > 0
        ? duration.inMilliseconds
        : media.durationMs;
    if (position.inMilliseconds > 0 &&
        (total == 0 || position.inMilliseconds < total - 400)) {
      media.lastPositionMs = position.inMilliseconds;
    }
  }

  void _persistMedia(MediaItem media) {
    if (media.transient) return;
    try {
      _db.upsertMedia(media);
    } catch (_) {
      // Persistence failures must never interrupt playback.
    }
  }

  Future<void> _saveSettings() async {
    try {
      _db.saveSettings({
        'volume': volume,
        'speed': speed,
        'subtitles': subtitlesEnabled,
        'loopMode': loopMode.name,
        // Kept for backwards compatibility with older builds.
        'loopPlaylist': loopMode == PlaybackLoopMode.list,
        'autoNext': loopMode == PlaybackLoopMode.list,
        'clipboard': clipboardMonitoring,
        'autoLoadSubtitles': autoLoadSubtitles,
        'resume': resumePlayback,
        'screenshotSubtitles': screenshotWithSubtitles,
        'recordFormat': recordingFormat,
        'recordSubtitles': recordSubtitles,
        'subtitleDelayMs': subtitleDelayMs,
        'subtitleFontSize': subtitleFontSize,
        'subtitlePosition': subtitlePosition,
        'subtitlePositionVersion': subtitlePositionLayoutVersion,
        'subtitleOutline': subtitleOutline,
        'subtitleAudioEnhanceMode': subtitleAudioEnhanceMode.name,
        'longAudioChunkingEnabled': longAudioChunkingEnabled,
        'videoToneGlobal': videoToneGlobal.toMap(),
        'videoToneHdrGuard': videoToneHdrGuard,
        'audioDelayMs': audioDelayMs,
        'replayGainMode': replayGainMode.name,
        'subtitleProfile': subtitleProfileId,
        'subtitleProfileIds': subtitleProfileIds,
        'minimizeToTray': minimizeToTray,
        'closeToTray': closeToTray,
        'downloadConcurrency': downloadConcurrency,
        'downloadFragments': downloadFragments,
        'cloudBaseUrl': cloudBaseUrl,
        'cloudModel': cloudModel,
        'localAsrEnabled': localAsrEnabled,
        'cloudAsrBaseUrl': cloudAsrBaseUrl,
        'cloudAsrModel': cloudAsrModel,
        'localTranslationEnabled': localTranslationEnabled,
        'localTranslationConcurrency': localTranslationConcurrency,
        'localPromptOptimizationEnabled': localPromptOptimizationEnabled,
        'libraryFilter': libraryFilter,
        'libraryDurationFilter': libraryDurationFilter,
        'librarySort': librarySort,
        'libraryGroupSeries': libraryGroupSeries,
        'minimalModeGuideSeen': minimalModeGuideSeen,
        if (_savedMiniGeometry != null)
          'miniWindowGeometry': _savedMiniGeometry!.toMap(),
      });
    } catch (_) {}
  }

  /// Ensures the latest position is written before the window closes.
  Future<void> flush() async {
    await _flushMiniGeometry();
    _syncCurrentPosition();
    if (current != null) _persistMedia(current!);
    await _saveSettings();
  }

  void _notify() {
    if (!_disposed && !_windowDragging) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    try {
      if (_trayReady) {
        trayManager.removeListener(this);
        unawaited(trayManager.destroy());
        _trayReady = false;
      }
    } catch (_) {}
    _noticeTimer?.cancel();
    _sleepTimer?.cancel();
    _windowDragTimer?.cancel();
    _miniGeometryTimer?.cancel();
    playheadTick.dispose();
    _clipboardTimer?.cancel();
    _clipboardHideTimer?.cancel();
    _positionSub?.cancel();
    _durationSub?.cancel();
    _playingSub?.cancel();
    _completedSub?.cancel();
    _bufferingSub?.cancel();
    _bufferSub?.cancel();
    _errorSub?.cancel();
    _tracksSub?.cancel();
    _trackSub?.cancel();
    _widthSub?.cancel();
    _heightSub?.cancel();
    for (final process in _downloadProcesses.values.toList()) {
      process.kill();
    }
    _downloadProcesses.clear();
    unawaited(player.dispose());
    _db.close();
    super.dispose();
  }
}

class _ImportedList {
  const _ImportedList({
    required this.title,
    required this.description,
    required this.paths,
  });
  final String title;
  final String description;
  final List<String> paths;
}
