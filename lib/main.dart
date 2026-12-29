// window_manager's 0.5-compatible API is still the simplest stable path for a
// custom frameless Windows/macOS title bar. It is isolated to this file and
// app_shell.dart and can be migrated to the nativeapi API later.
// ignore_for_file: deprecated_member_use, use_build_context_synchronously

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart'
    show
        PointerAddedEvent,
        PointerDeviceKind,
        PointerDownEvent,
        PointerHoverEvent,
        PointerMoveEvent,
        PointerScrollEvent,
        PointerRemovedEvent,
        PointerUpEvent,
        kPrimaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:window_manager/legacy.dart' as wm;

import 'app_controller.dart';
import 'models/collections.dart';
import 'models/download_task.dart';
import 'models/media_item.dart';
import 'models/playback_segments.dart';
import 'models/subtitle_task.dart';
import 'services/download_utils.dart';
import 'services/lumareel_database.dart';
import 'services/playback_extras.dart';
import 'services/playback_loop_mode.dart';
import 'services/series_grouping.dart';
import 'services/ytdlp_service.dart';
import 'services/secret_store.dart';
import 'services/tool_manager.dart';
import 'services/video_tone.dart';
import 'services/web_playback_resolver.dart';
import 'theme.dart';
import 'ui/app_shell.dart';
import 'ui/batch_download_dialog.dart';
import 'ui/cover_picker_dialog.dart';
import 'ui/downloads_page.dart';
import 'ui/library_series_dialog.dart';
import 'ui/media_settings_dialog.dart';
import 'ui/player_page.dart';
import 'ui/player_tools.dart';
import 'ui/playback_extras_dialog.dart';
import 'ui/resolver_guide_dialog.dart';
import 'ui/segments_dialog.dart';
import 'ui/subtitle_dialog.dart';
import 'ui/subtitle_profile_dialog.dart';
import 'ui/video_tone_dialog.dart';
import 'ui/url_resolve_flow.dart';
import 'ui/video_list_detail_dialog.dart';
import 'ui/web_resolver_dialog.dart';
import 'ui/widgets.dart';

/// Root capture boundary used by `--loop-edit-shot` to verify the inline A-B
/// editor without touching the user's mouse or foreground window.
final GlobalKey _appScreenshotKey = GlobalKey();
final GlobalKey<NavigatorState> _appNavigatorKey = GlobalKey<NavigatorState>();
const int _singleInstancePort = 47831;
const Set<String> _devInvocationFlags = {
  '--tray-smoke',
  '--sleep-smoke',
  '--mini',
  '--mini-smoke',
  '--audio-smoke',
  '--frame-smoke',
  '--cloud-smoke',
  '--tools-smoke',
  '--volume-smoke',
  '--tone-smoke',
  '--player-extras-smoke',
  '--loop-smoke',
  '--loop-edit-shot',
  '--download-smoke',
  '--cover-smoke',
  '--series-smoke',
  '--playlist-loop-smoke',
  '--cover-freeze-smoke',
  '--loop-context-smoke',
  '--queue-nav-smoke',
  '--startup-resume-smoke',
  '--minimal-chrome-smoke',
  '--web-smoke',
  '--resolver-rules-smoke',
  '--download-remote-smoke',
  '--resolve-flow-smoke',
  '--download-current-smoke',
  '--batch-download-smoke',
  '--download-concurrency-smoke',
  '--library-first-play-smoke',
  '--subtitle-local-smoke',
  '--subtitle-local-translate-smoke',
  '--subtitle-pipeline-smoke',
  '--local-translation-install-smoke',
  '--loop-mode-smoke',
  '--saved-file-smoke',
  '--segments-skip-smoke',
  '--segments-inline-smoke',
  '--same-playback-smoke',
  '--mini-end-smoke',
  '--auto-refresh-smoke',
  '--remote-smoke',
  '--ui-shot',
  '--record-clip',
  '--transcribe',
  '--download',
  '--play',
};

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  final dbOverride = (Platform.environment['LUMAREEL_DB_PATH'] ?? '').trim();
  if (dbOverride.isNotEmpty) {
    await File(dbOverride).parent.create(recursive: true);
  }
  // Allow opening a file from the command line / Windows "Open with".
  final input = args
      .where((arg) => !arg.startsWith('-'))
      .where((arg) => File(arg).existsSync())
      .toList();
  // Normal launches are single-instance: a second launch forwards its file (or
  // an "activate" request) to the already running window and exits. Smoke-test
  // and automation launches (flags or an isolated database) stay independent.
  final devInvocation =
      args.any(_devInvocationFlags.contains) || dbOverride.isNotEmpty;
  final forceSingleInstance =
      (Platform.environment['LUMAREEL_FORCE_SINGLE'] ?? '') == '1';
  ServerSocket? instanceServer;
  if (!devInvocation || forceSingleInstance) {
    try {
      instanceServer = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        _singleInstancePort,
      );
    } on SocketException {
      try {
        final socket = await Socket.connect(
          InternetAddress.loopbackIPv4,
          _singleInstancePort,
          timeout: const Duration(milliseconds: 900),
        );
        final payload = <String, Object?>{
          'type': input.isEmpty ? 'activate' : 'open',
          if (input.isNotEmpty) 'path': input.first,
        };
        socket.writeln(jsonEncode(payload));
        await socket.flush();
        await socket.close();
        exit(0);
      } catch (_) {
        // The port belongs to another program: start normally as a fallback.
      }
    }
  }
  await wm.windowManager.ensureInitialized();

  final controller = LumareelController(
    database: dbOverride.isEmpty
        ? null
        : LumareelDatabase(pathOverride: dbOverride),
  );
  await controller.init();

  if (input.isNotEmpty) {
    await controller.openPath(
      input.first,
      autoplay: !args.contains('--record-clip'),
    );
  }
  if (instanceServer != null) {
    unawaited(_listenForSingleInstance(instanceServer, controller));
  }

  // Automation / smoke-test friendly: `lumareel.exe --download <url>` resolves
  // the URL and enqueues its best format, without needing to operate the UI.
  final downloadIndex = args.indexOf('--download');
  if (downloadIndex >= 0 && downloadIndex + 1 < args.length) {
    final url = args[downloadIndex + 1];
    try {
      final info = await YtDlpService.resolve(url);
      if (!info.isPlaylist && info.formats.isNotEmpty) {
        final format = info.formats.first;
        await controller.enqueueDownload(
          url: url,
          title: info.title,
          formatSelector: format.selector,
          formatLabel: format.label,
          extension: format.ext,
          watchable: !format.requiresFfmpeg,
          resolvedUrl: info.resolvedUrl,
        );
        controller.setSection(AppSection.downloads);
      }
    } catch (_) {
      // The UI surfaces parse errors when the user triggers a resolve; CLI
      // download is a convenience path and simply leaves the queue unchanged.
    }
  }

  // `lumareel.exe --play <url>` resolves a single URL and plays its stream.
  final playIndex = args.indexOf('--play');
  if (playIndex >= 0 && playIndex + 1 < args.length) {
    try {
      final info = await YtDlpService.resolve(args[playIndex + 1]);
      if (!info.isPlaylist) {
        await controller.playRemoteUrl(
          title: info.title,
          webpageUrl: args[playIndex + 1],
        );
      }
    } catch (_) {}
  }

  // `lumareel.exe --transcribe <video>` opens a local video and starts a real
  // subtitle job (original only) through the same provider pipeline as the UI.
  final transcribeIndex = args.indexOf('--transcribe');
  if (transcribeIndex >= 0 && transcribeIndex + 1 < args.length) {
    final path = args[transcribeIndex + 1];
    try {
      if (controller.current?.path != path) {
        await controller.openPath(path, autoplay: false);
      }
      final media = controller.current;
      if (media != null && media.path == path) {
        await controller.startSubtitleJob(
          media: media,
          targetLanguage: '仅识别原文',
        );
        controller.setSection(AppSection.studio);
      }
    } catch (_) {}
  }

  // `lumareel.exe --record-clip <video> <startSec> <endSec> [--gif] [--burn]`
  // exports the span through the same clip exporter used by the recorder UI.
  final recordClipIndex = args.indexOf('--record-clip');
  if (recordClipIndex >= 0 && recordClipIndex + 3 < args.length) {
    final path = args[recordClipIndex + 1];
    final startSec = double.tryParse(args[recordClipIndex + 2]);
    final endSec = double.tryParse(args[recordClipIndex + 3]);
    if (startSec != null && endSec != null && endSec > startSec) {
      try {
        if (controller.current?.path != path) {
          await controller.openPath(path, autoplay: false);
        }
        final media = controller.current;
        if (media != null && media.path == path) {
          await controller.exportClip(
            media: media,
            startMs: (startSec * 1000).round(),
            endMs: (endSec * 1000).round(),
            format: args.contains('--gif') ? 'gif' : 'mp4',
            burnSubtitles: args.contains('--burn'),
          );
          controller.setSection(AppSection.player);
        }
      } catch (_) {}
    }
  }

  // `lumareel.exe --section studio|settings|library|lists|downloads|player`
  // selects the initial page; handy for screenshots and UI smoke checks.
  final sectionIndex = args.indexOf('--section');
  if (sectionIndex >= 0 && sectionIndex + 1 < args.length) {
    const sections = <String, AppSection>{
      'player': AppSection.player,
      'library': AppSection.library,
      'lists': AppSection.lists,
      'downloads': AppSection.downloads,
      'studio': AppSection.studio,
      'settings': AppSection.settings,
    };
    final target = sections[args[sectionIndex + 1].toLowerCase()];
    if (target != null) controller.setSection(target);
  }

  // Automation hook used to verify tray lifecycle without manual clicking.
  if (args.contains('--tray-smoke')) {
    unawaited(_runTraySmoke(controller));
  }
  if (args.contains('--sleep-smoke')) {
    unawaited(_runSleepSmoke(controller));
  }
  if (args.contains('--mini')) {
    unawaited(
      Future<void>.delayed(
        const Duration(milliseconds: 1500),
        () => controller.setMiniMode(true),
      ),
    );
  }
  if (args.contains('--mini-smoke')) {
    unawaited(_runMiniSmoke(controller));
  }
  if (args.contains('--audio-smoke')) {
    unawaited(_runAudioSmoke(controller));
  }
  if (args.contains('--frame-smoke')) {
    unawaited(_runFrameSmoke(controller));
  }
  if (args.contains('--cloud-smoke')) {
    unawaited(_runCloudSmoke(controller));
  }
  if (args.contains('--tools-smoke')) {
    unawaited(_runToolsSmoke(controller));
  }
  if (args.contains('--volume-smoke')) {
    unawaited(_runVolumeSmoke(controller));
  }
  if (args.contains('--loop-smoke')) {
    unawaited(_runLoopSmoke(controller));
  }
  final toneSmokeIndex = args.indexOf('--tone-smoke');
  if (toneSmokeIndex >= 0) {
    final target = toneSmokeIndex + 1 < args.length
        ? args[toneSmokeIndex + 1]
        : '';
    unawaited(_runToneSmoke(controller, target));
  }
  final extrasSmokeIndex = args.indexOf('--player-extras-smoke');
  if (extrasSmokeIndex >= 0) {
    final target = extrasSmokeIndex + 1 < args.length
        ? args[extrasSmokeIndex + 1]
        : '';
    unawaited(_runPlayerExtrasSmoke(controller, target));
  }
  if (args.contains('--loop-edit-shot')) {
    unawaited(_runLoopEditShot(controller));
  }
  final downloadSmokeIndex = args.indexOf('--download-smoke');
  if (downloadSmokeIndex >= 0) {
    final url = downloadSmokeIndex + 1 < args.length
        ? args[downloadSmokeIndex + 1]
        : '';
    unawaited(_runDownloadSmoke(controller, url));
  }
  if (args.contains('--cover-smoke')) {
    unawaited(_runCoverSmoke(controller));
  }
  if (args.contains('--series-smoke')) {
    unawaited(_runSeriesSmoke(controller));
  }
  if (args.contains('--playlist-loop-smoke')) {
    unawaited(_runPlaylistLoopSmoke(controller));
  }
  if (args.contains('--cover-freeze-smoke')) {
    unawaited(_runCoverFreezeSmoke(controller));
  }
  if (args.contains('--loop-context-smoke')) {
    unawaited(_runLoopContextSmoke(controller));
  }
  if (args.contains('--queue-nav-smoke')) {
    unawaited(_runQueueNavSmoke(controller));
  }
  if (args.contains('--startup-resume-smoke')) {
    unawaited(_runStartupResumeSmoke(controller));
  }
  if (args.contains('--minimal-chrome-smoke')) {
    unawaited(_runMinimalChromeSmoke(controller));
  }
  final webSmokeIndex = args.indexOf('--web-smoke');
  if (webSmokeIndex >= 0) {
    final url = webSmokeIndex + 1 < args.length ? args[webSmokeIndex + 1] : '';
    unawaited(_runWebSmoke(controller, url));
  }
  final rulesSmokeIndex = args.indexOf('--resolver-rules-smoke');
  if (rulesSmokeIndex >= 0) {
    final url = rulesSmokeIndex + 1 < args.length
        ? args[rulesSmokeIndex + 1]
        : '';
    unawaited(_runResolverRulesSmoke(controller, url));
  }
  final remoteDownloadSmokeIndex = args.indexOf('--download-remote-smoke');
  if (remoteDownloadSmokeIndex >= 0) {
    final url = remoteDownloadSmokeIndex + 1 < args.length
        ? args[remoteDownloadSmokeIndex + 1]
        : '';
    unawaited(_runDownloadRemoteSmoke(controller, url));
  }
  final resolveFlowSmokeIndex = args.indexOf('--resolve-flow-smoke');
  if (resolveFlowSmokeIndex >= 0) {
    final url = resolveFlowSmokeIndex + 1 < args.length
        ? args[resolveFlowSmokeIndex + 1]
        : '';
    unawaited(_runResolveFlowSmoke(controller, url));
  }
  final downloadCurrentSmokeIndex = args.indexOf('--download-current-smoke');
  if (downloadCurrentSmokeIndex >= 0) {
    final url = downloadCurrentSmokeIndex + 1 < args.length
        ? args[downloadCurrentSmokeIndex + 1]
        : '';
    unawaited(_runDownloadCurrentSmoke(controller, url));
  }
  final batchDownloadSmokeIndex = args.indexOf('--batch-download-smoke');
  if (batchDownloadSmokeIndex >= 0) {
    final url = batchDownloadSmokeIndex + 1 < args.length
        ? args[batchDownloadSmokeIndex + 1]
        : '';
    unawaited(_runBatchDownloadSmoke(controller, url));
  }
  final downloadConcurrencySmokeIndex = args.indexOf(
    '--download-concurrency-smoke',
  );
  if (downloadConcurrencySmokeIndex >= 0) {
    final url = downloadConcurrencySmokeIndex + 1 < args.length
        ? args[downloadConcurrencySmokeIndex + 1]
        : '';
    unawaited(_runDownloadConcurrencySmoke(controller, url));
  }
  if (args.contains('--library-first-play-smoke')) {
    unawaited(_runLibraryFirstPlaySmoke(controller));
  }
  final subtitleLocalSmokeIndex = args.indexOf('--subtitle-local-smoke');
  if (subtitleLocalSmokeIndex >= 0 &&
      subtitleLocalSmokeIndex + 1 < args.length) {
    unawaited(
      _runSubtitleLocalSmoke(controller, args[subtitleLocalSmokeIndex + 1]),
    );
  }
  final subtitleLocalTranslateSmokeIndex = args.indexOf(
    '--subtitle-local-translate-smoke',
  );
  if (subtitleLocalTranslateSmokeIndex >= 0 &&
      subtitleLocalTranslateSmokeIndex + 1 < args.length) {
    unawaited(
      _runSubtitleLocalTranslateSmoke(
        controller,
        args[subtitleLocalTranslateSmokeIndex + 1],
      ),
    );
  }
  final subtitlePipelineSmokeIndex = args.indexOf('--subtitle-pipeline-smoke');
  if (subtitlePipelineSmokeIndex >= 0 &&
      subtitlePipelineSmokeIndex + 3 < args.length) {
    unawaited(
      _runSubtitlePipelineSmoke(
        controller,
        args[subtitlePipelineSmokeIndex + 1],
        args[subtitlePipelineSmokeIndex + 2],
        args[subtitlePipelineSmokeIndex + 3],
      ),
    );
  }
  if (args.contains('--local-translation-install-smoke')) {
    unawaited(_runLocalTranslationInstallSmoke(controller));
  }
  final loopModeSmokeIndex = args.indexOf('--loop-mode-smoke');
  if (loopModeSmokeIndex >= 0 && loopModeSmokeIndex + 1 < args.length) {
    unawaited(_runLoopModeSmoke(controller, args[loopModeSmokeIndex + 1]));
  }
  final savedFileSmokeIndex = args.indexOf('--saved-file-smoke');
  if (savedFileSmokeIndex >= 0 && savedFileSmokeIndex + 1 < args.length) {
    unawaited(_runSavedFileSmoke(controller, args[savedFileSmokeIndex + 1]));
  }
  final segmentsSkipSmokeIndex = args.indexOf('--segments-skip-smoke');
  if (segmentsSkipSmokeIndex >= 0 && segmentsSkipSmokeIndex + 1 < args.length) {
    unawaited(
      _runSegmentsSkipSmoke(controller, args[segmentsSkipSmokeIndex + 1]),
    );
  }
  final segmentsInlineSmokeIndex = args.indexOf('--segments-inline-smoke');
  if (segmentsInlineSmokeIndex >= 0 &&
      segmentsInlineSmokeIndex + 1 < args.length) {
    unawaited(
      _runSegmentsInlineSmoke(controller, args[segmentsInlineSmokeIndex + 1]),
    );
  }
  final samePlaybackSmokeIndex = args.indexOf('--same-playback-smoke');
  if (samePlaybackSmokeIndex >= 0 && samePlaybackSmokeIndex + 1 < args.length) {
    unawaited(
      _runSamePlaybackSmoke(controller, args[samePlaybackSmokeIndex + 1]),
    );
  }
  final miniEndSmokeIndex = args.indexOf('--mini-end-smoke');
  if (miniEndSmokeIndex >= 0 && miniEndSmokeIndex + 1 < args.length) {
    unawaited(_runMiniEndSmoke(controller, args[miniEndSmokeIndex + 1]));
  }
  final autoRefreshSmokeIndex = args.indexOf('--auto-refresh-smoke');
  if (autoRefreshSmokeIndex >= 0) {
    final url = autoRefreshSmokeIndex + 1 < args.length
        ? args[autoRefreshSmokeIndex + 1]
        : '';
    unawaited(_runAutoRefreshSmoke(controller, url));
  }
  final remoteSmokeIndex = args.indexOf('--remote-smoke');
  if (remoteSmokeIndex >= 0) {
    final url = remoteSmokeIndex + 1 < args.length
        ? args[remoteSmokeIndex + 1]
        : '';
    unawaited(_runRemoteSmoke(controller, url));
  }
  final uiShotIndex = args.indexOf('--ui-shot');
  if (uiShotIndex >= 0) {
    final target = uiShotIndex + 1 < args.length
        ? args[uiShotIndex + 1]
        : 'library';
    unawaited(_runUiShot(controller, target));
  }

  // macOS Finder / `open -a Lumareel <file>` integration. The native
  // AppDelegate queues files until Dart asks for them, then forwards later
  // open events over this channel.
  if (Platform.isMacOS) {
    const openFilesChannel = MethodChannel('lumareel/open_files');
    Future<void> openIncomingFiles(List<dynamic>? files) async {
      for (final raw in files ?? const <dynamic>[]) {
        final path = raw.toString();
        if (File(path).existsSync()) {
          await controller.openPath(path, autoplay: true);
          break;
        }
      }
    }

    openFilesChannel.setMethodCallHandler((call) async {
      if (call.method == 'openFiles') {
        await openIncomingFiles(call.arguments as List<dynamic>?);
      }
      return null;
    });
    try {
      final pending = await openFilesChannel.invokeMethod<List<dynamic>>(
        'getPendingFiles',
      );
      if (pending != null && pending.isNotEmpty) {
        await openIncomingFiles(pending);
      }
    } catch (_) {}
  }

  const options = wm.WindowOptions(
    size: Size(1440, 900),
    minimumSize: Size(1180, 720),
    center: true,
    backgroundColor: LColors.window,
    title: 'Lumareel',
    titleBarStyle: wm.TitleBarStyle.hidden,
    windowButtonVisibility: false,
  );

  unawaited(
    wm.windowManager.waitUntilReadyToShow(options, () async {
      // Keep the native DWM compositor frame and only hide the title bar
      // (TitleBarStyle.hidden). Forcing an explicit frameless window with
      // setAsFrameless() caused the video/UI surface to drop frames while the
      // window was being dragged on Windows.
      await wm.windowManager.setBackgroundColor(LColors.window);
      await wm.windowManager.show();
      await wm.windowManager.focus();
    }),
  );

  final app = LumareelApp(
    controller: controller,
    navigatorKey: _appNavigatorKey,
  );
  final screenshotMode =
      args.contains('--loop-edit-shot') ||
      args.contains('--cover-freeze-smoke') ||
      args.contains('--startup-resume-smoke') ||
      args.contains('--minimal-chrome-smoke') ||
      args.contains('--download-remote-smoke') ||
      args.contains('--resolve-flow-smoke') ||
      args.contains('--download-current-smoke') ||
      args.contains('--batch-download-smoke') ||
      args.contains('--auto-refresh-smoke') ||
      args.contains('--library-first-play-smoke') ||
      (Platform.environment['LUMAREEL_SHOT_PATH'] ?? '').trim().isNotEmpty ||
      (Platform.environment['LUMAREEL_SHOT_PATH_RETURN'] ?? '')
          .trim()
          .isNotEmpty ||
      (Platform.environment['LUMAREEL_SHOT_PATH_NOTICE'] ?? '')
          .trim()
          .isNotEmpty ||
      (Platform.environment['LUMAREEL_SHOT_PATH_TAB'] ?? '')
          .trim()
          .isNotEmpty ||
      (Platform.environment['LUMAREEL_SHOT_PATH_CLICK'] ?? '')
          .trim()
          .isNotEmpty ||
      (Platform.environment['LUMAREEL_SHOT_PATH_PAUSED'] ?? '')
          .trim()
          .isNotEmpty ||
      (Platform.environment['LUMAREEL_SHOT_PATH_ENDED'] ?? '')
          .trim()
          .isNotEmpty ||
      (Platform.environment['LUMAREEL_SHOT_PATH_SLEEP'] ?? '')
          .trim()
          .isNotEmpty ||
      (Platform.environment['LUMAREEL_SHOT_PATH_INLINE_HOVER'] ?? '')
          .trim()
          .isNotEmpty ||
      (Platform.environment['LUMAREEL_SHOT_PATH_INLINE_TRACK'] ?? '')
          .trim()
          .isNotEmpty;
  runApp(
    screenshotMode ? RepaintBoundary(key: _appScreenshotKey, child: app) : app,
  );
}

Future<void> _listenForSingleInstance(
  ServerSocket server,
  LumareelController controller,
) async {
  await for (final socket in server) {
    unawaited(() async {
      try {
        final lines = socket
            .cast<List<int>>()
            .transform(utf8.decoder)
            .transform(const LineSplitter());
        await for (final line in lines) {
          if (line.trim().isEmpty) continue;
          try {
            final data = jsonDecode(line);
            if (data is! Map) continue;
            final type = data['type'];
            final path = data['path'];
            if (controller.miniMode) await controller.setMiniMode(false);
            if (controller.minimalMode) await controller.setMinimalMode(false);
            await controller.showMainWindow();
            if (type == 'open' && path is String && await File(path).exists()) {
              await controller.openPath(path, autoplay: true);
            }
          } catch (_) {}
        }
      } catch (_) {
      } finally {
        try {
          await socket.close();
        } catch (_) {}
      }
    }());
  }
}

Future<void> _runTraySmoke(LumareelController controller) async {
  await Future<void>.delayed(const Duration(seconds: 3));
  final result = <String, Object?>{};
  try {
    result['trayReady'] = controller.trayReady;
    result['visibleBefore'] = await wm.windowManager.isVisible();
    await controller.minimizeWindow();
    await Future<void>.delayed(const Duration(milliseconds: 650));
    result['hiddenAfterMinimize'] = !(await wm.windowManager.isVisible());
    await controller.showMainWindow();
    await Future<void>.delayed(const Duration(milliseconds: 650));
    result['visibleAfterShow'] = await wm.windowManager.isVisible();

    await controller.setCloseToTray(true);
    final handled = await controller.handleCloseRequest();
    await Future<void>.delayed(const Duration(milliseconds: 650));
    result['closeHandled'] = handled;
    result['hiddenAfterClose'] = !(await wm.windowManager.isVisible());
    await controller.setCloseToTray(false);
    await controller.showMainWindow();
    await Future<void>.delayed(const Duration(milliseconds: 350));
    result['visibleAtEnd'] = await wm.windowManager.isVisible();
  } catch (exception) {
    result['error'] = exception.toString();
  }
  final lines = result.entries
      .map((entry) => '${entry.key}=${entry.value}')
      .join('\n');
  try {
    await File('${Directory.systemTemp.path}/lumareel_tray_smoke.txt')
        .writeAsString('$lines\n');
  } catch (_) {}
  await controller.quitFromTray();
}

Future<void> _runSleepSmoke(LumareelController controller) async {
  await Future<void>.delayed(const Duration(seconds: 3));
  final result = <String, Object?>{};
  try {
    if (controller.current != null && !controller.playing) {
      await controller.togglePlay();
    }
    result['playingBefore'] = controller.playing;
    controller.startSleepTimer(const Duration(seconds: 2));
    result['sleepActiveAfterStart'] = controller.sleepActive;
    await Future<void>.delayed(const Duration(milliseconds: 3600));
    result['playingAfterTimer'] = controller.playing;
    result['sleepActiveAfterTimer'] = controller.sleepActive;
    result['notice'] = controller.notice;
  } catch (exception) {
    result['error'] = exception.toString();
  }
  final lines = result.entries
      .map((entry) => '${entry.key}=${entry.value}')
      .join('\n');
  try {
    await File('${Directory.systemTemp.path}/lumareel_sleep_smoke.txt')
        .writeAsString('$lines\n');
  } catch (_) {}
  await controller.quitFromTray();
}

Future<void> _runMiniSmoke(LumareelController controller) async {
  await Future<void>.delayed(const Duration(seconds: 3));
  final result = <String, Object?>{};
  try {
    final before = await wm.windowManager.getSize();
    result['beforeSize'] = '${before.width.round()}x${before.height.round()}';
    await controller.setMiniMode(true);
    await Future<void>.delayed(const Duration(milliseconds: 800));
    final mini = await wm.windowManager.getSize();
    result['miniMode'] = controller.miniMode;
    result['miniSize'] = '${mini.width.round()}x${mini.height.round()}';
    result['miniAlwaysOnTop'] = await wm.windowManager.isAlwaysOnTop();
    await controller.setMiniMode(false);
    await Future<void>.delayed(const Duration(milliseconds: 800));
    final restored = await wm.windowManager.getSize();
    result['restoredMode'] = controller.miniMode;
    result['restoredSize'] =
        '${restored.width.round()}x${restored.height.round()}';
    result['restoredAlwaysOnTop'] = await wm.windowManager.isAlwaysOnTop();
  } catch (exception) {
    result['error'] = exception.toString();
  }
  final lines = result.entries
      .map((entry) => '${entry.key}=${entry.value}')
      .join('\n');
  try {
    await File('${Directory.systemTemp.path}/lumareel_mini_smoke.txt')
        .writeAsString('$lines\n');
  } catch (_) {}
  await controller.quitFromTray();
}

Future<void> _runAudioSmoke(LumareelController controller) async {
  await Future<void>.delayed(const Duration(seconds: 3));
  final result = <String, Object?>{};
  try {
    for (var i = 0; i < 20 && controller.audioTracks.length < 2; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    result['audioCount'] = controller.audioTracks.length;
    result['tracks'] = controller.audioTracks
        .map((track) => track.displayName)
        .join(' | ');
    result['selectedBefore'] = controller.selectedAudioTrackId;
    String? otherId;
    for (final track in controller.audioTracks) {
      if (track.id != controller.selectedAudioTrackId) {
        otherId = track.id;
        break;
      }
    }
    if (otherId != null) {
      await controller.selectAudioTrack(otherId);
      await Future<void>.delayed(const Duration(milliseconds: 900));
      result['selectedAfter'] = controller.selectedAudioTrackId;
      result['notice'] = controller.notice;
    } else {
      result['error'] = 'no alternate audio track';
    }
  } catch (exception) {
    result['error'] = exception.toString();
  }
  final lines = result.entries
      .map((entry) => '${entry.key}=${entry.value}')
      .join('\n');
  try {
    await File('${Directory.systemTemp.path}/lumareel_audio_smoke.txt')
        .writeAsString('$lines\n');
  } catch (_) {}
  await controller.quitFromTray();
}

Future<void> _runFrameSmoke(LumareelController controller) async {
  await Future<void>.delayed(const Duration(seconds: 3));
  final result = <String, Object?>{};
  try {
    if (controller.current != null && !controller.playing) {
      await controller.togglePlay();
    }
    await Future<void>.delayed(const Duration(milliseconds: 900));
    result['playingBefore'] = controller.playing;
    result['positionBefore'] = controller.position.inMilliseconds;
    await controller.stepFrame(1);
    await Future<void>.delayed(const Duration(milliseconds: 900));
    result['playingAfterStep'] = controller.playing;
    result['positionAfterForward'] = controller.position.inMilliseconds;
    await controller.stepFrame(-1);
    await Future<void>.delayed(const Duration(milliseconds: 900));
    result['positionAfterBack'] = controller.position.inMilliseconds;
    result['notice'] = controller.notice;
  } catch (exception) {
    result['error'] = exception.toString();
  }
  final lines = result.entries
      .map((entry) => '${entry.key}=${entry.value}')
      .join('\n');
  try {
    await File('${Directory.systemTemp.path}/lumareel_frame_smoke.txt')
        .writeAsString('$lines\n');
  } catch (_) {}
  await controller.quitFromTray();
}

Future<void> _runCloudSmoke(LumareelController controller) async {
  await Future<void>.delayed(const Duration(seconds: 3));
  final result = <String, Object?>{};
  final secret = ['lumareel', 'smoke', 'key', 'not', 'real'].join('-');
  const storageKey = 'lumareel_openai_api_key';
  const storage = SecretStore();
  final originalBase = controller.cloudBaseUrl;
  final originalModel = controller.cloudModel;
  String? originalStored;
  try {
    originalStored = await storage.read(storageKey);
    await controller.saveCloudConfig(
      apiKey: secret,
      baseUrl: 'http://127.0.0.1:9/v1',
      model: 'smoke-model',
    );
    result['readyAfterSave'] = controller.cloudTranslationReady;
    result['sourceLabel'] = controller.cloudKeySourceLabel;
    final stored = await storage.read(storageKey);
    result['secretInSecureStorage'] = stored == secret;
    try {
      final secretFile = await storage.debugSecretFile(storageKey);
      if (await secretFile.exists()) {
        final raw = await secretFile.readAsBytes();
        result['secretPlaintextInSecretFile'] = utf8
            .decode(raw, allowMalformed: true)
            .contains(secret);
      } else {
        result['secretPlaintextInSecretFile'] = false;
      }
    } catch (_) {
      result['secretPlaintextInSecretFile'] = false;
    }
    final appData = Platform.environment['APPDATA'];
    final dbPath = appData == null
        ? ''
        : '$appData\\com.lumareel\\lumareel\\lumareel.sqlite';
    var dbText = '';
    if (dbPath.isNotEmpty && File(dbPath).existsSync()) {
      dbText = utf8.decode(
        File(dbPath).readAsBytesSync(),
        allowMalformed: true,
      );
    }
    result['secretInDatabase'] = dbText.contains(secret);
    await controller.testCloudConnection();
    result['testOk'] = controller.cloudTestOk;
    result['testMessage'] = controller.cloudTestMessage;
    await controller.clearCloudApiKey();
    final cleared = await storage.read(storageKey);
    result['clearedFromStorage'] = cleared == null || cleared.isEmpty;
    result['readyAfterClear'] = controller.cloudTranslationReady;
  } catch (exception) {
    result['error'] = exception.toString();
  } finally {
    try {
      if (originalStored != null && originalStored.isNotEmpty) {
        await controller.saveCloudConfig(
          apiKey: originalStored,
          baseUrl: originalBase,
          model: originalModel,
        );
      } else {
        await controller.saveCloudConfig(
          apiKey: '',
          baseUrl: originalBase,
          model: originalModel,
        );
        await controller.clearCloudApiKey();
      }
    } catch (_) {}
  }
  final lines = result.entries
      .map((entry) => '${entry.key}=${entry.value}')
      .join('\n');
  try {
    await File('${Directory.systemTemp.path}/lumareel_cloud_smoke.txt')
        .writeAsString('$lines\n');
  } catch (_) {}
  await controller.quitFromTray();
}

/// Verifies that the five mpv-native tone properties are actually accepted,
/// re-applied after reopening, and that per-video overrides take precedence
/// over the global tone without persisting to the source video.
Future<void> _runToneSmoke(LumareelController controller, String target) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  try {
    if (target.trim().isEmpty) {
      result['error'] = 'no video path supplied';
    } else {
      await controller.openPath(target.trim(), autoplay: false);
      await Future<void>.delayed(const Duration(milliseconds: 900));
      result['media'] = controller.current?.path;
      Future<double?> read(String name) async {
        try {
          final dynamic native = controller.player.platform;
          final value = await native.getProperty(name);
          result['prop_$name'] = '$value';
          return double.tryParse('$value'.trim());
        } catch (exception) {
          result['prop_${name}_error'] = '$exception';
          return null;
        }
      }

      Future<String> readRaw(String name) async {
        try {
          final dynamic native = controller.player.platform;
          final value = await native.getProperty(name);
          return '$value';
        } catch (exception) {
          return 'error:$exception';
        }
      }

      await read('brightness');
      result['hdrDetected'] = controller.currentVideoIsHdr;
      result['primaries'] = await readRaw('video-params/primaries');
      result['gamma'] = await readRaw('video-params/gamma');
      const perVideo = VideoToneSettings(
        brightness: 12,
        contrast: 8,
        saturation: 16,
        gamma: 4,
        hue: 3,
      );
      await controller.saveVideoTone(perVideo, global: false);
      await Future<void>.delayed(const Duration(milliseconds: 350));
      result['perVideo_brightness'] = await read('brightness');
      result['perVideo_contrast'] = await read('contrast');
      result['perVideo_saturation'] = await read('saturation');
      result['perVideo_gamma'] = await read('gamma');
      result['perVideo_hue'] = await read('hue');
      result['overrideAfterSave'] = controller.currentVideoHasToneOverride;

      final lutDir = await Directory.systemTemp.createTemp('lumareel_lut_');
      final lutSource = File('${lutDir.path}/smoke_identity.cube');
      await lutSource.writeAsString(
        'TITLE "Smoke identity"\n'
        'LUT_3D_SIZE 2\n'
        '0.0 0.0 0.0\n1.0 0.0 0.0\n0.0 1.0 0.0\n1.0 1.0 0.0\n'
        '0.0 0.0 1.0\n1.0 0.0 1.0\n0.0 1.0 1.0\n1.0 1.0 1.0\n',
      );
      final importedLut = await controller.importVideoToneLut(lutSource.path);
      result['lutImported'] =
          importedLut.endsWith('.cube') && await File(importedLut).exists();
      final perVideoV2 = perVideo.copyWith(
        temperature: 20,
        highlights: 15,
        shadows: -10,
        sharpness: 25,
        lutPath: importedLut,
        lutStrength: 60,
      );
      await controller.saveVideoTone(perVideoV2, global: false);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final vfV2 = await readRaw('vf');
      result['filtersEnabled'] = videoToneRealtimeFiltersEnabled;
      result['vfV2'] = vfV2;
      result['vfV2_empty'] = vfV2.isEmpty;
      result['vfV2_hasTemperature'] = vfV2.contains('colortemperature');
      result['vfV2_hasCurves'] = vfV2.contains('curves');
      result['vfV2_hasUnsharp'] = vfV2.contains('unsharp');
      result['vfV2_hasLut'] = vfV2.contains('lut3d');
      result['vfV2_hasBlend'] = vfV2.contains('blend');
      result['vfV2_hasError'] = vfV2.startsWith('error:');
      if (!controller.playing) await controller.togglePlay();
      await Future<void>.delayed(const Duration(milliseconds: 700));
      final vfPos1 = controller.position.inMilliseconds;
      await Future<void>.delayed(const Duration(milliseconds: 700));
      final vfPos2 = controller.position.inMilliseconds;
      result['playbackUnderVf_playing'] = controller.playing;
      result['playbackUnderVf_positionBeforeMs'] = vfPos1;
      result['playbackUnderVf_positionAfterMs'] = vfPos2;
      result['playbackUnderVf_advanced'] = vfPos2 > vfPos1 + 50;
      await controller.pause();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      try {
        await lutDir.delete(recursive: true);
      } catch (_) {}

      await controller.saveVideoTone(
        const VideoToneSettings(brightness: -5),
        global: true,
      );
      await Future<void>.delayed(const Duration(milliseconds: 350));
      result['globalUnderOverride_brightness'] = await read('brightness');

      await controller.reloadCurrentMedia();
      await Future<void>.delayed(const Duration(milliseconds: 900));
      result['afterReload_brightness'] = await read('brightness');
      result['afterReload_contrast'] = await read('contrast');
      result['afterReload_vf'] = await readRaw('vf');

      await controller.resetVideoToneForScope(global: false);
      await Future<void>.delayed(const Duration(milliseconds: 350));
      result['afterResetVideoOverride_brightness'] = await read('brightness');

      await controller.resetVideoToneForScope(global: true);
      await Future<void>.delayed(const Duration(milliseconds: 350));
      result['afterResetGlobal_brightness'] = await read('brightness');
      result['afterResetGlobal_vf'] = await readRaw('vf');
      result['ok'] = true;
    }
  } catch (exception) {
    result['error'] = '$exception';
  }
  await _writeSmokeResult('lumareel_tone_smoke.txt', result);
  await controller.quitFromTray();
}

/// Exercises the 0.37.17 playback extras against a real libmpv instance:
/// audio-track memory across reload, audio delay property readback, ReplayGain
/// property readback, embedded chapter navigation and privacy-safe diagnostics.
Future<void> _runPlayerExtrasSmoke(
  LumareelController controller,
  String target,
) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  final verifyOnly = Platform.environment['LUMAREEL_EXTRAS_VERIFY_ONLY'] == '1';
  try {
    if (target.trim().isEmpty) {
      result['error'] = 'no video path supplied';
    } else {
      await controller.openPath(target.trim(), autoplay: false);
      for (
        var i = 0;
        i < 24 &&
            (controller.audioTracks.length < 2 ||
                controller.selectedAudioTrackId == null ||
                controller.selectedAudioTrackId == 'auto');
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      await Future<void>.delayed(const Duration(milliseconds: 600));
      result['media'] = controller.current?.path;
      result['audioCount'] = controller.audioTracks.length;
      result['tracks'] = controller.audioTracks
          .map((track) => track.displayName)
          .join(' | ');
      Future<String> readRaw(String key) async {
        try {
          final dynamic native = controller.player.platform;
          return '${await native.getProperty(key)}';
        } catch (exception) {
          return 'error:$exception';
        }
      }

      final selectedBefore = controller.selectedAudioTrackId;
      result['selectedBefore'] = selectedBefore;
      result['prop_currentTracksAudioId'] = await readRaw(
        'current-tracks/audio/id',
      );
      result['prop_aid'] = await readRaw('aid');
      final openedPath = controller.current?.path;
      final memoryAtOpen = openedPath == null
          ? null
          : controller.audioTrackMemoryFor(openedPath);
      result['memoryAtOpen'] = memoryAtOpen?.toMap().toString();
      if (verifyOnly) {
        result['verifyOnlySelected'] = selectedBefore;
        result['verifyOnlyPass'] =
            memoryAtOpen?.trackId == selectedBefore && selectedBefore == '2';
        result['ok'] = result['verifyOnlyPass'] == true;
        await _writeSmokeResult('lumareel_player_extras_smoke.txt', result);
        await controller.quitFromTray();
        return;
      }

      String? alternateId;
      for (final track in controller.audioTracks.reversed) {
        if (track.id != selectedBefore) {
          alternateId = track.id;
          break;
        }
      }
      if (alternateId != null) {
        await controller.selectAudioTrack(alternateId);
        await Future<void>.delayed(const Duration(milliseconds: 600));
        result['selectedAfterPick'] = controller.selectedAudioTrackId;
        final path = controller.current?.path;
        final memory = path == null
            ? null
            : controller.audioTrackMemoryFor(path);
        result['audioMemorySaved'] = memory?.toMap().toString();
        await controller.reloadCurrentMedia();
        for (
          var i = 0;
          i < 30 && controller.selectedAudioTrackId != alternateId;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
        await Future<void>.delayed(const Duration(milliseconds: 400));
        result['selectedAfterReload'] = controller.selectedAudioTrackId;
        result['audioTrackRestored'] =
            controller.selectedAudioTrackId == alternateId;
        result['audioMemoryNotice'] = controller.notice;
      } else {
        result['audioTrackError'] = 'no alternate audio track';
      }

      await controller.seekTo(Duration.zero);
      await Future<void>.delayed(const Duration(milliseconds: 500));

      await controller.setAudioDelayMs(300);
      await Future<void>.delayed(const Duration(milliseconds: 350));
      result['audioDelayPlus_prop'] = await readRaw('audio-delay');
      result['audioDelayPlus_label'] = formatAudioDelayMs(
        controller.audioDelayMs,
      );
      await controller.setAudioDelayMs(-300);
      await Future<void>.delayed(const Duration(milliseconds: 350));
      result['audioDelayMinus_prop'] = await readRaw('audio-delay');
      await controller.resetAudioDelay();
      await Future<void>.delayed(const Duration(milliseconds: 350));
      result['audioDelayReset_prop'] = await readRaw('audio-delay');

      await controller.setReplayGainMode(ReplayGainMode.track);
      await Future<void>.delayed(const Duration(milliseconds: 350));
      result['replayGainTrack_prop'] = await readRaw('replaygain');
      result['replayGainTrack_clip'] = await readRaw('replaygain-clip');
      await controller.setReplayGainMode(ReplayGainMode.album);
      await Future<void>.delayed(const Duration(milliseconds: 350));
      result['replayGainAlbum_prop'] = await readRaw('replaygain');
      await controller.setReplayGainMode(ReplayGainMode.off);
      await Future<void>.delayed(const Duration(milliseconds: 350));
      result['replayGainOff_prop'] = await readRaw('replaygain');

      await controller.refreshCurrentChapters();
      result['chapterCount'] = controller.chapters.length;
      result['chapterTitles'] = controller.chapters
          .map(
            (chapter) =>
                '${chapter.index + 1}:${chapter.displayTitle}@${chapter.timeMs}',
          )
          .join(' | ');
      result['chapterCurrentAtZero'] =
          controller.currentChapter?.displayTitle ?? '';
      final beforeNextIndex = controller.currentChapterIndex;
      if (controller.chapters.length >= 2) {
        await controller.goToNextChapter();
        await Future<void>.delayed(const Duration(milliseconds: 800));
        result['chapterAfterNext'] =
            controller.currentChapter?.displayTitle ?? '';
        result['chapterPositionAfterNextMs'] =
            controller.position.inMilliseconds;
        result['chapterNextMatchesTarget'] =
            controller.currentChapterIndex ==
            (beforeNextIndex < 0 ? 0 : beforeNextIndex + 1);
        await controller.goToPreviousChapter();
        await Future<void>.delayed(const Duration(milliseconds: 800));
        result['chapterAfterPreviousIndex'] = controller.currentChapterIndex;
      }

      final diagnostics = await controller.readPlaybackDiagnostics();
      result['diag_hwdec'] = diagnostics.hwdecCurrent;
      result['diag_hwdecRequested'] = diagnostics.hwdecRequested;
      result['diag_vo'] = diagnostics.vo;
      result['diag_pixelFormat'] = diagnostics.pixelFormat;
      result['diag_primaries'] = diagnostics.primaries;
      result['diag_gamma'] = diagnostics.gamma;
      result['diag_resolution'] = diagnostics.resolution;
      result['diag_containerFps'] = diagnostics.containerFps;
      result['diag_frameDrops'] = diagnostics.frameDrops;
      result['diag_firstFrameMs'] = diagnostics.firstFrameMs;
      final copyText = diagnostics.toCopyText(version: '0.37.17-smoke');
      result['diagCopy'] = copyText;
      final currentMedia = controller.current;
      result['diagCopyHasPathOrTitle'] =
          copyText.contains(target.trim()) ||
          (currentMedia != null && copyText.contains(currentMedia.title));
      result['notice'] = controller.notice;
      result['ok'] = true;
    }
  } catch (exception) {
    result['error'] = '$exception';
  }
  await _writeSmokeResult('lumareel_player_extras_smoke.txt', result);
  await controller.quitFromTray();
}

Future<void> _runVolumeSmoke(LumareelController controller) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  try {
    final original = controller.volume;
    await controller.setVolume(0.8);
    await Future<void>.delayed(const Duration(milliseconds: 350));
    result['normalizedVolume'] = controller.volume;
    result['playerVolumeAfterSet'] = controller.player.state.volume;
    await controller.toggleMute();
    await Future<void>.delayed(const Duration(milliseconds: 350));
    result['mutedFlag'] = controller.volumeMuted;
    result['normalizedVolumeWhenMuted'] = controller.volume;
    result['playerVolumeWhenMuted'] = controller.player.state.volume;
    await controller.toggleMute();
    await Future<void>.delayed(const Duration(milliseconds: 350));
    result['normalizedVolumeAfterRestore'] = controller.volume;
    result['playerVolumeAfterRestore'] = controller.player.state.volume;
    await controller.setVolume(original);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    result['playerVolumeRestoredOriginal'] = controller.player.state.volume;
  } catch (exception) {
    result['error'] = exception.toString();
  }
  final lines = result.entries
      .map((entry) => '${entry.key}=${entry.value}')
      .join('\n');
  try {
    await File('${Directory.systemTemp.path}/lumareel_volume_smoke.txt')
        .writeAsString('$lines\n');
  } catch (_) {}
  await controller.quitFromTray();
}

Future<void> _runLoopSmoke(LumareelController controller) async {
  await Future<void>.delayed(const Duration(seconds: 3));
  final result = <String, Object?>{};
  try {
    for (var i = 0; i < 20; i++) {
      if (!controller.loading && controller.duration.inMilliseconds > 0) break;
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    if (controller.current == null) {
      result['error'] = 'no media opened; pass a video path';
    } else {
      result['durationMs'] = controller.duration.inMilliseconds;
      await controller.pause();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await controller.seekTo(const Duration(milliseconds: 3000));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await controller.beginLoopEditing();
      result['editingAfterBegin'] = controller.loopEditing;
      result['defaultA'] = controller.loopAms;
      result['defaultB'] = controller.loopBms;

      controller.updateLoopDraft(bMs: 10000);
      controller.updateLoopDraft(aMs: 9900);
      result['aClampedBeforeB'] = controller.loopAms;
      controller.updateLoopDraft(aMs: 2000);
      result['aAfterDrag'] = controller.loopAms;
      result['bAfterDrag'] = controller.loopBms;

      await controller.seekTo(const Duration(milliseconds: 7000));
      await Future<void>.delayed(const Duration(milliseconds: 350));
      result['positionBeforeCommitInside'] = controller.position.inMilliseconds;
      await controller.commitLoopEditing();
      await Future<void>.delayed(const Duration(milliseconds: 250));
      result['editingAfterCommit'] = controller.loopEditing;
      result['committedA'] = controller.loopAms;
      result['committedB'] = controller.loopBms;
      result['positionInsideRange'] = controller.position.inMilliseconds;

      await controller.beginLoopEditing();
      controller.updateLoopDraft(aMs: 1000);
      controller.cancelLoopEditing();
      result['editingAfterCancel'] = controller.loopEditing;
      result['restoredA'] = controller.loopAms;
      result['restoredB'] = controller.loopBms;

      controller.clearLoop();
      await controller.beginLoopEditing();
      result['freshA'] = controller.loopAms;
      result['freshB'] = controller.loopBms;
      controller.cancelLoopEditing();
      result['cancelledToEmpty'] =
          controller.loopAms == null && controller.loopBms == null;

      await controller.seekTo(const Duration(milliseconds: 1000));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await controller.beginLoopEditing();
      result['outsideDraftA'] = controller.loopAms;
      controller.updateLoopDraft(bMs: 5000);
      await controller.seekTo(const Duration(milliseconds: 8000));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      result['positionBeforeCommitOutside'] =
          controller.position.inMilliseconds;
      await controller.commitLoopEditing();
      await Future<void>.delayed(const Duration(milliseconds: 350));
      result['loopAWhileTesting'] = controller.loopAms;
      result['loopBWhileTesting'] = controller.loopBms;
      result['positionAfterCommitOutside'] = controller.position.inMilliseconds;

      await controller.seekTo(const Duration(milliseconds: 4700));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      result['positionBeforeLoopPlay'] = controller.position.inMilliseconds;
      await controller.togglePlay();
      await Future<void>.delayed(const Duration(milliseconds: 1600));
      result['playingDuringLoop'] = controller.playing;
      result['loopAWhilePlaying'] = controller.loopAms;
      result['loopBWhilePlaying'] = controller.loopBms;
      await controller.pause();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      result['positionAfterLoopBack'] = controller.position.inMilliseconds;
      result['loopBackObserved'] = controller.position.inMilliseconds < 4500;
    }
  } catch (exception) {
    result['error'] = exception.toString();
  } finally {
    controller.clearLoop();
    await controller.pause();
  }
  final lines = result.entries
      .map((entry) => '${entry.key}=${entry.value}')
      .join('\n');
  try {
    await File('${Directory.systemTemp.path}/lumareel_loop_smoke.txt')
        .writeAsString('$lines\n');
  } catch (_) {}
  await controller.quitFromTray();
}

Future<void> _runLoopEditShot(LumareelController controller) async {
  await Future<void>.delayed(const Duration(seconds: 3));
  final output =
      Platform.environment['LUMAREEL_SHOT_PATH'] ??
      p.join(Directory.systemTemp.path, 'lumareel_loop_editor.png');
  try {
    for (var i = 0; i < 20; i++) {
      if (!controller.loading && controller.duration.inMilliseconds > 0) break;
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    await controller.pause();
    await controller.seekTo(const Duration(milliseconds: 3000));
    await Future<void>.delayed(const Duration(milliseconds: 350));
    await controller.beginLoopEditing();
    controller.updateLoopDraft(bMs: 9000);
    await Future<void>.delayed(const Duration(milliseconds: 800));
    final boundary = _appScreenshotKey.currentContext?.findRenderObject();
    if (boundary is RenderRepaintBoundary) {
      final image = await boundary.toImage(pixelRatio: 1.0);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data != null) {
        await File(output).parent.create(recursive: true);
        await File(output).writeAsBytes(data.buffer.asUint8List());
      }
    } else {
      await File(
        '${Directory.systemTemp.path}/lumareel_loop_edit_shot_error.txt',
      ).writeAsString('boundary=${boundary.runtimeType}\n');
    }
  } catch (exception) {
    try {
      await File(
        '${Directory.systemTemp.path}/lumareel_loop_edit_shot_error.txt',
      ).writeAsString('$exception\n');
    } catch (_) {}
  }
  await controller.quitFromTray();
}

Future<void> _writeSmokeResult(
  String fileName,
  Map<String, Object?> result,
) async {
  final lines = result.entries
      .map((entry) => '${entry.key}=${entry.value}')
      .join('\n');
  try {
    await File('${Directory.systemTemp.path}/$fileName')
        .writeAsString('$lines\n');
  } catch (_) {}
}

Future<void> _waitForMediaReady(
  LumareelController controller, {
  Duration timeout = const Duration(seconds: 12),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    if (controller.current != null &&
        !controller.loading &&
        controller.duration.inMilliseconds > 0) {
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
}

Future<bool> _captureAppScreenshot(String outputPath) async {
  final boundary = _appScreenshotKey.currentContext?.findRenderObject();
  if (boundary is! RenderRepaintBoundary) return false;
  final image = await boundary.toImage(pixelRatio: 1.0);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  if (data == null) return false;
  await File(outputPath).parent.create(recursive: true);
  await File(outputPath).writeAsBytes(data.buffer.asUint8List());
  return true;
}

Future<void> _runDownloadSmoke(
  LumareelController controller,
  String url,
) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  DownloadTask? task;
  try {
    final demoPath = controller.current?.path;
    if (url.trim().isEmpty) {
      result['error'] = 'no url supplied';
    } else {
      task = await controller.enqueueDownload(
        url: url,
        title: '演示视频',
        formatSelector: 'best[ext=mp4]/best',
        formatLabel: '单文件 · 边下边看测试',
        saveName: '下载重命名演示',
        watchable: true,
      );
      final countAfterFirst = controller.downloadTasks.length;
      final duplicate = await controller.enqueueDownload(
        url: '${url.trim()}#duplicate-fragment',
        title: '重复项',
        formatSelector: 'best[ext=mp4]/best',
        formatLabel: '单文件 · 重复',
        watchable: true,
      );
      result['taskAdded'] = task != null;
      result['taskCountAfterFirst'] = countAfterFirst;
      result['duplicateBlocked'] =
          task != null &&
          duplicate?.id == task.id &&
          controller.downloadTasks.length == countAfterFirst;
      result['duplicateNotice'] = controller.notice;
      final activeTask = task!;
      result['watchable'] = activeTask.watchable;
      result['initialTitle'] = activeTask.title;
      await controller.renameDownloadTask(activeTask.id, '改名后的演示视频');
      result['renamedTitleWhileActive'] = activeTask.title;
      final watchProbeStarted = DateTime.now();
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      result['statusAfter1s'] = activeTask.status.name;
      result['partialAfter1s'] = activeTask.partialPath;
      result['progressAfter1s'] = activeTask.progress;
      result['downloadedAfter1s'] = activeTask.downloadedBytes;

      final partialDeadline = DateTime.now().add(const Duration(seconds: 30));
      while (DateTime.now().isBefore(partialDeadline)) {
        final partial = activeTask.partialPath;
        if (partial != null &&
            await File(partial).exists() &&
            await File(partial).length() > 200 * 1024) {
          break;
        }
        if (activeTask.status == DownloadStatus.completed ||
            activeTask.status == DownloadStatus.failed) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
      final partial = activeTask.partialPath;
      result['partialPath'] = partial;
      result['probeElapsedMs'] = DateTime.now()
          .difference(watchProbeStarted)
          .inMilliseconds;
      result['partialExists'] = partial != null && await File(partial).exists();
      if (partial != null && await File(partial).exists()) {
        result['partialBytesAtWatch'] = await File(partial).length();
      }
      result['statusAtWatch'] = activeTask.status.name;
      controller.setSection(AppSection.downloads);
      await Future<void>.delayed(const Duration(milliseconds: 700));
      final shotPath = (Platform.environment['LUMAREEL_SHOT_PATH'] ?? '')
          .trim();
      if (shotPath.isNotEmpty) {
        result['downloadShotSaved'] = await _captureAppScreenshot(shotPath);
      }

      await controller.playDownloadingTask(activeTask);
      await Future<void>.delayed(const Duration(milliseconds: 2200));
      result['watchTitle'] = controller.current?.title;
      result['watchIsPartial'] = controller.current?.path == partial;
      result['watchPlaying'] = controller.playing;
      result['watchDurationMs'] = controller.duration.inMilliseconds;
      result['watchPositionAfter2s'] = controller.position.inMilliseconds;
      result['watchError'] = controller.error;
      result['watchDownloadProgress'] = activeTask.progress;
      result['watchDownloadedBytes'] = activeTask.downloadedBytes;
      result['watchTaskStatus'] = activeTask.status.name;
      final watchShot = (Platform.environment['LUMAREEL_SHOT_PATH_WATCH'] ?? '')
          .trim();
      if (watchShot.isNotEmpty) {
        result['watchShotSaved'] = await _captureAppScreenshot(watchShot);
      }
      await Future<void>.delayed(const Duration(milliseconds: 2500));
      result['watchPlayingLater'] = controller.playing;
      result['watchPositionLater'] = controller.position.inMilliseconds;
      result['watchErrorLater'] = controller.error;

      final doneDeadline = DateTime.now().add(const Duration(seconds: 75));
      while (DateTime.now().isBefore(doneDeadline) &&
          activeTask.status != DownloadStatus.completed &&
          activeTask.status != DownloadStatus.failed) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      result['statusAfter'] = activeTask.status.name;
      result['finalTitle'] = activeTask.title;
      final finalPath = activeTask.outputPath;
      result['finalBasename'] = finalPath == null
          ? null
          : p.basename(finalPath);
      result['finalExists'] =
          finalPath != null && await File(finalPath).exists();
      result['libraryHasFinal'] =
          finalPath != null && controller.mediaAtPath(finalPath) != null;
      result['currentPromoted'] =
          controller.current?.path == finalPath &&
          controller.current?.transient == false;
      result['libraryTitle'] = finalPath == null
          ? null
          : controller.mediaAtPath(finalPath)?.title;

      final demoDir = demoPath == null ? null : p.dirname(demoPath);
      final sibling = demoDir == null
          ? null
          : p.join(demoDir, 'demo_multi_audio.mp4');
      if (sibling != null &&
          await File(sibling).exists() &&
          controller.current?.path != sibling) {
        await controller.openPath(sibling, autoplay: false);
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      if (finalPath != null) {
        final renamed = await controller.renameDownloadTask(
          activeTask.id,
          '完成后再次改名',
        );
        final newPath = activeTask.outputPath;
        result['completedRenameOk'] = renamed;
        result['renamedBasename'] = newPath == null
            ? null
            : p.basename(newPath);
        result['renamedExists'] =
            newPath != null && await File(newPath).exists();
        result['libraryMigrated'] =
            newPath != null && controller.mediaAtPath(newPath) != null;
        result['oldLibraryPathGone'] =
            controller.mediaAtPath(finalPath) == null;
        result['mediaTitleAfterRename'] = newPath == null
            ? null
            : controller.mediaAtPath(newPath)?.title;
        final doneShot = (Platform.environment['LUMAREEL_SHOT_PATH_DONE'] ?? '')
            .trim();
        if (doneShot.isNotEmpty) {
          controller.setSection(AppSection.downloads);
          await Future<void>.delayed(const Duration(milliseconds: 700));
          result['downloadDoneShotSaved'] = await _captureAppScreenshot(
            doneShot,
          );
        }
      }
    }
  } catch (exception) {
    result['error'] = exception.toString();
  }
  await _writeSmokeResult('lumareel_download_smoke.txt', result);
  await controller.quitFromTray();
}

Future<void> _runCoverSmoke(LumareelController controller) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  try {
    await _waitForMediaReady(controller);
    final current = controller.current;
    if (current == null) {
      result['error'] = 'no media opened';
    } else {
      final item = controller.mediaAtPath(current.path) ?? current;
      final defaultCover = await controller.coverFor(item);
      final mid = item.durationMs > 0 ? item.durationMs ~/ 2 : 0;
      result['durationMs'] = item.durationMs;
      result['defaultCoverPath'] = defaultCover;
      result['defaultCoverUsesMiddle'] =
          defaultCover?.endsWith('_$mid.jpg') ?? false;
      result['defaultCoverExists'] =
          defaultCover != null && await File(defaultCover).exists();
      if (defaultCover != null && await File(defaultCover).exists()) {
        result['defaultCoverBytes'] = await File(defaultCover).length();
      }
      await controller.setMediaCover(item, 6000);
      final customCover = await controller.coverFor(item);
      result['customCoverPath'] = customCover;
      result['customCoverExists'] =
          customCover != null && await File(customCover).exists();
      result['customCoverMs'] = item.coverMs;
      result['coversDiffer'] =
          customCover != null && customCover != defaultCover;
      final preview = await controller.coverPreviewFor(item, 4000);
      result['previewPath'] = preview;
      result['previewExists'] = preview != null && await File(preview).exists();
      await controller.setMediaCover(item, null);
      result['restoredCoverMsIsNull'] = item.coverMs == null;
    }
  } catch (exception) {
    result['error'] = exception.toString();
  }
  await _writeSmokeResult('lumareel_cover_smoke.txt', result);
  await controller.quitFromTray();
}

Future<void> _runSeriesSmoke(LumareelController controller) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  try {
    await _waitForMediaReady(controller);
    final firstPath = controller.current?.path;
    if (firstPath == null) {
      result['error'] = 'no media opened';
    } else {
      final sibling = p.join(p.dirname(firstPath), 'demo_multi_audio.mp4');
      final secondPath = await File(sibling).exists()
          ? sibling
          : p.join(p.dirname(firstPath), 'demo_multi_audio.mp4');
      if (await File(secondPath).exists()) {
        await controller.openPath(secondPath, autoplay: false);
        await Future<void>.delayed(const Duration(milliseconds: 800));
      }
      final first = controller.mediaAtPath(firstPath);
      final second = controller.mediaAtPath(secondPath);
      if (first == null || second == null) {
        result['error'] = 'need two local demo files';
      } else {
        final seriesId =
            'series-smoke-${DateTime.now().microsecondsSinceEpoch}';
        await controller.assignMediaToSeries(
          first,
          seriesId: seriesId,
          seriesTitle: '演示合集',
          episodeNumber: 1,
        );
        await controller.assignMediaToSeries(
          second,
          seriesId: seriesId,
          seriesTitle: '演示合集',
          episodeNumber: 2,
        );
        await Future<void>.delayed(const Duration(milliseconds: 300));
        Series? created;
        for (final series in controller.allSeries) {
          if (series.id == seriesId) {
            created = series;
            break;
          }
        }
        result['seriesTitle'] = created?.title;
        result['episodeCount'] = created?.episodeCount;
        result['episodeNumbers'] = created?.episodes
            .map((episode) => episode.episodeNumber)
            .toList();
        result['episodeTitles'] = created?.episodes
            .map((episode) => episode.title)
            .toList();
        result['fileNamesDiffer'] = first.fileName != second.fileName;
        final bookmark = await controller.addBookmarkFor(
          first,
          timeMs: 4000,
          note: '演示书签',
        );
        result['nonCurrentBookmarkAdded'] =
            bookmark != null &&
            controller
                .bookmarksFor(first)
                .any((entry) => entry.id == bookmark.id);
        await controller.saveSegmentsFor(
          first,
          PlaybackSegments(
            introStartMs: 0,
            introEndMs: 3000,
            outroStartMs: 11000,
            outroEndMs: 0,
            outroDurationMs: 4000,
            skipIntro: true,
            skipOutro: true,
          ),
        );
        await controller.openPath(first.path, autoplay: false);
        await Future<void>.delayed(const Duration(milliseconds: 500));
        result['firstOwnSegmentsLoaded'] =
            controller.hasOwnSegments(first) &&
            controller.segments.introEndMs == 3000 &&
            controller.segments.outroDurationMs == 4000 &&
            controller.segments.skipIntro &&
            !controller.segmentsInherited;
        await controller.openPath(second.path, autoplay: false);
        await Future<void>.delayed(const Duration(milliseconds: 500));
        result['secondInheritsPrevious'] =
            controller.segments.introStartMs == 0 &&
            controller.segments.introEndMs == 3000 &&
            controller.segments.outroDurationMs == 4000 &&
            controller.segments.skipIntro &&
            controller.segments.skipOutro &&
            controller.segmentsInherited &&
            controller.segmentsInheritedFrom?.path == first.path;
        result['secondOwnSegmentsAbsent'] = !controller.hasOwnSegments(second);
        result['inheritedSourceForSecond'] =
            controller.inheritedSegmentsSourceFor(second)?.path == first.path;
        result['segmentsForSecondInherited'] =
            controller.segmentsFor(second).introEndMs == 3000 &&
            controller.segmentsFor(second).outroDurationMs == 4000;
        await controller.saveSegmentsFor(
          second,
          PlaybackSegments(
            introStartMs: 500,
            introEndMs: 2500,
            outroStartMs: 11000,
            outroEndMs: 14000,
            skipOutro: true,
          ),
        );
        result['secondSavedOwn'] =
            controller.hasOwnSegments(second) &&
            !controller.segmentsInherited &&
            controller.segments.introEndMs == 2500;
        await controller.resetSegmentsFor(second);
        result['secondReset'] =
            !controller.hasOwnSegments(second) &&
            !controller.segmentsInherited &&
            controller.inheritedSegmentsSourceFor(second) == null;
        await controller.resetSegmentsFor(first);
        await controller.assignMediaToSeries(first, seriesId: null);
        await controller.assignMediaToSeries(second, seriesId: null);
        result['seriesCleanedUp'] = !controller.allSeries.any(
          (series) => series.id == seriesId,
        );
      }
    }
  } catch (exception) {
    result['error'] = exception.toString();
  }
  await _writeSmokeResult('lumareel_series_smoke.txt', result);
  await controller.quitFromTray();
}

Future<void> _runPlaylistLoopSmoke(LumareelController controller) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  try {
    await _waitForMediaReady(controller);
    final firstPath = controller.current?.path;
    if (firstPath == null) {
      result['error'] = 'no media opened';
    } else {
      final secondPath = p.join(p.dirname(firstPath), 'demo_multi_audio.mp4');
      if (await File(secondPath).exists()) {
        await controller.openPath(secondPath, autoplay: false);
        await Future<void>.delayed(const Duration(milliseconds: 700));
      }
      final first = controller.mediaAtPath(firstPath);
      final second = controller.mediaAtPath(secondPath);
      if (first == null || second == null) {
        result['error'] = 'need two local demo files';
      } else {
        final list = await controller.createVideoList(
          '循环测试列表',
          description: '两个演示视频',
        );
        await controller.setMediaLists(first.path, {list.id});
        await controller.setMediaLists(second.path, {list.id});
        await controller.setLoopPlaylist(true);
        VideoList? createdList;
        for (final candidate in controller.videoLists) {
          if (candidate.id == list.id) createdList = candidate;
        }
        if (createdList == null) {
          result['error'] = 'list not found';
        } else {
          await controller.playVideoList(createdList);
          await Future<void>.delayed(const Duration(milliseconds: 1200));
          result['startedAtFirst'] = controller.current?.path == first.path;
          result['nextPointsToSecond'] =
              controller.queuedNextItem?.path == second.path;

          Future<void> finishCurrent() async {
            final total = controller.duration.inMilliseconds;
            final target = total > 2000
                ? total - 900
                : (total > 200 ? total - 100 : 0);
            await controller.seekTo(Duration(milliseconds: target));
            if (!controller.playing) await controller.togglePlay();
          }

          await finishCurrent();
          final advanceDeadline = DateTime.now().add(
            const Duration(seconds: 12),
          );
          while (DateTime.now().isBefore(advanceDeadline) &&
              controller.current?.path != second.path) {
            await Future<void>.delayed(const Duration(milliseconds: 250));
          }
          result['loopedToNext'] = controller.current?.path == second.path;

          if (controller.current?.path == second.path) {
            await Future<void>.delayed(const Duration(milliseconds: 600));
            await finishCurrent();
            final wrapDeadline = DateTime.now().add(
              const Duration(seconds: 12),
            );
            while (DateTime.now().isBefore(wrapDeadline) &&
                controller.current?.path != first.path) {
              await Future<void>.delayed(const Duration(milliseconds: 250));
            }
            result['wrappedToFirst'] = controller.current?.path == first.path;

            if (controller.current?.path == first.path) {
              await controller.setLoopPlaylist(false);
              await Future<void>.delayed(const Duration(milliseconds: 500));
              await finishCurrent();
              await Future<void>.delayed(const Duration(milliseconds: 2600));
              result['loopOffStaysOnFirst'] =
                  controller.current?.path == first.path;
              result['loopOffPausedAtEnd'] = !controller.playing;
              result['loopOffPositionMs'] = controller.position.inMilliseconds;
              result['loopOffDurationMs'] = controller.duration.inMilliseconds;
              await controller.pause();
            }
          }
        }
      }
    }
  } catch (exception) {
    result['error'] = exception.toString();
  }
  await _writeSmokeResult('lumareel_playlist_loop_smoke.txt', result);
  await controller.quitFromTray();
}

/// Verifies that a playing playlist thumbnail stays frozen while the progress
/// bucket advances, and only refreshes after pausing. Run with two local demo
/// clips (the opened file plus a sibling `demo_multi_audio.mp4`). The
/// screenshots in `build/screens/cover_freeze_*.png` are compared externally.
Future<void> _runCoverFreezeSmoke(LumareelController controller) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  final outDir = Directory(p.join(Directory.current.path, 'build', 'screens'));
  try {
    await _waitForMediaReady(controller);
    final firstPath = controller.current?.path;
    if (firstPath == null) {
      result['error'] = 'no media opened';
    } else {
      final secondPath = p.join(p.dirname(firstPath), 'demo_multi_audio.mp4');
      if (await File(secondPath).exists()) {
        await controller.openPath(secondPath, autoplay: false);
        await Future<void>.delayed(const Duration(milliseconds: 700));
      }
      final first = controller.mediaAtPath(firstPath);
      final second = await File(secondPath).exists()
          ? controller.mediaAtPath(secondPath)
          : null;
      if (first == null) {
        result['error'] = 'first demo file is not in the library';
      } else {
        // Start from the beginning so the only thumbnail shown while playing
        // is the configured cover (not a progress frame carried over from a
        // previous run), and keep the whole probe inside the short demo clip.
        first.lastPositionMs = 0;
        final coverPath = await controller.coverFor(first);
        result['coverReady'] = coverPath != null;
        final list = await controller.createVideoList(
          '缩略图测试列表',
          description: '验证播放时列表缩略图不随进度变化',
        );
        await controller.setMediaLists(first.path, {list.id});
        if (second != null) {
          await controller.setMediaLists(second.path, {list.id});
        }
        await controller.setLoopPlaylist(false);
        VideoList? createdList;
        for (final candidate in controller.videoLists) {
          if (candidate.id == list.id) createdList = candidate;
        }
        if (createdList == null) {
          result['error'] = 'list not found';
        } else {
          controller.setSection(AppSection.player);
          await controller.playVideoList(createdList);
          await _waitForMediaReady(controller);
          result['startedAtFirst'] = controller.current?.path == first.path;
          result['listItemCount'] = createdList.paths.length;
          result['durationMs'] = controller.duration.inMilliseconds;

          Future<bool> waitForPosition(int targetMs) async {
            final deadline = DateTime.now().add(const Duration(seconds: 20));
            while (DateTime.now().isBefore(deadline)) {
              if (controller.position.inMilliseconds >= targetMs) return true;
              await Future<void>.delayed(const Duration(milliseconds: 100));
            }
            return false;
          }

          Future<void> shot(String name) async {
            final target = p.join(outDir.path, 'cover_freeze_$name.png');
            final saved = await _captureAppScreenshot(target);
            result[name] = <String, Object?>{
              'shotSaved': saved,
              'positionMs': controller.position.inMilliseconds,
              'playing': controller.playing,
              'sameMedia': controller.current?.path == first.path,
            };
          }

          // 1) Playing from the start: the current playlist thumbnail shows
          //    the configured cover and must not change when the progress
          //    bucket advances (capture at ~1.5s and ~5.7s).
          await waitForPosition(1300);
          await shot('play_a');
          await waitForPosition(5500);
          await shot('play_b');

          // 2) Pause: the current item may catch up with the paused position.
          await controller.pause();
          await Future<void>.delayed(const Duration(milliseconds: 1300));
          await shot('paused');

          // 3) Resume: the paused progress frame is frozen; it must stay put
          //    while playback continues into later buckets.
          await controller.togglePlay();
          await Future<void>.delayed(const Duration(milliseconds: 350));
          await shot('resume_a');
          final resumeA = result['resume_a'] as Map<String, Object?>;
          await waitForPosition((resumeA['positionMs'] as int) + 2200);
          await shot('resume_b');

          // 4) Pause again: the thumbnail catches up with the new position.
          await controller.pause();
          await Future<void>.delayed(const Duration(milliseconds: 1300));
          await shot('paused_again');
          await controller.pause();

          final playA = result['play_a'] as Map<String, Object?>;
          final playB = result['play_b'] as Map<String, Object?>;
          final resumeB = result['resume_b'] as Map<String, Object?>;
          final totalMs = controller.duration.inMilliseconds;
          int bucketOf(int positionMs) {
            final bucket = totalMs > 0 && totalMs <= 30000 ? 1000 : 5000;
            return positionMs ~/ bucket;
          }

          result['playPositionsMs'] = [
            playA['positionMs'],
            playB['positionMs'],
          ];
          result['resumePositionsMs'] = [
            resumeA['positionMs'],
            resumeB['positionMs'],
          ];
          result['progressBucketAdvancedWhilePlaying'] =
              bucketOf(playB['positionMs'] as int) >
              bucketOf(playA['positionMs'] as int);
          result['resumeBucketAdvanced'] =
              bucketOf(resumeB['positionMs'] as int) >
              bucketOf(resumeA['positionMs'] as int);
          result['playShotsWerePlaying'] =
              playA['playing'] == true && playB['playing'] == true;
          result['resumeShotsWerePlaying'] =
              resumeA['playing'] == true && resumeB['playing'] == true;
          result['error'] = controller.error;
        }
      }
    }
  } catch (exception) {
    result['error'] = exception.toString();
  }
  await _writeSmokeResult('lumareel_cover_freeze_smoke.txt', result);
  await controller.quitFromTray();
}

/// Verifies that list-loop follows the playlist shown in the player side panel
/// even when the queue did not come from "play all": a video opened from the
/// media library should advance/wrap through the library, and picking an item
/// from the side panel should keep the list queue (next wraps to the first
/// item) instead of replaying the current video forever.
Future<void> _runLoopContextSmoke(LumareelController controller) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  try {
    await _waitForMediaReady(controller);
    final firstPath = controller.current?.path;
    if (firstPath == null) {
      result['error'] = 'no media opened';
    } else {
      final secondPath = p.join(p.dirname(firstPath), 'demo_multi_audio.mp4');
      if (!await File(secondPath).exists()) {
        result['error'] = 'need two local demo clips';
      } else {
        await controller.openPath(secondPath, autoplay: false);
        await Future<void>.delayed(const Duration(milliseconds: 700));
        final first = controller.mediaAtPath(firstPath);
        final second = controller.mediaAtPath(secondPath);
        if (first == null || second == null) {
          result['error'] = 'demo clips missing from library';
        } else {
          await controller.setLoopPlaylist(true);

          Future<void> finishCurrent() async {
            final total = controller.duration.inMilliseconds;
            final target = total > 2000
                ? total - 900
                : (total > 200 ? total - 100 : 0);
            await controller.seekTo(Duration(milliseconds: target));
            if (!controller.playing) await controller.togglePlay();
          }

          Future<bool> waitForCurrent(String path, {int seconds = 12}) async {
            final deadline = DateTime.now().add(Duration(seconds: seconds));
            while (DateTime.now().isBefore(deadline)) {
              if (controller.current?.path == path) return true;
              await Future<void>.delayed(const Duration(milliseconds: 200));
            }
            return controller.current?.path == path;
          }

          // A) No video list exists: the side panel shows the media library,
          //    so list-loop must advance to the next library video and wrap.
          await controller.openPath(first.path, autoplay: true);
          await _waitForMediaReady(controller);
          result['libraryQueueNextIsSecond'] =
              controller.queuedNextItem?.path == second.path;
          result['libraryQueueHasNoList'] = controller.activeQueueList == null;
          await Future<void>.delayed(const Duration(milliseconds: 400));
          await finishCurrent();
          final advanced = await waitForCurrent(second.path);
          result['libraryAdvancedToSecond'] = advanced;
          if (advanced) {
            await _waitForMediaReady(controller);
            await finishCurrent();
            result['libraryWrappedToFirst'] = await waitForCurrent(first.path);
          }

          // B) Picking an item in the side panel of a video list must keep the
          //    list queue, so the next item wraps back to the first.
          final list = await controller.createVideoList(
            '循环上下文测试列表',
            description: '验证侧栏点击后仍按列表循环',
          );
          await controller.setMediaLists(first.path, {list.id});
          await controller.setMediaLists(second.path, {list.id});
          VideoList? createdList;
          for (final candidate in controller.videoLists) {
            if (candidate.id == list.id) createdList = candidate;
          }
          if (createdList == null) {
            result['error'] = 'list not found';
          } else {
            await controller.playVideoList(createdList, startIndex: 0);
            await _waitForMediaReady(controller);
            await Future<void>.delayed(const Duration(milliseconds: 500));
            await controller.playPlaylistItem(second);
            await _waitForMediaReady(controller);
            result['panelClickStayedOnSecond'] =
                controller.current?.path == second.path;
            result['panelClickKeptListQueue'] =
                controller.queuedNextItem?.path == first.path;
            result['panelClickActiveList'] =
                controller.activeQueueList?.id == list.id;
            await Future<void>.delayed(const Duration(milliseconds: 500));
            await finishCurrent();
            result['panelClickWrappedToFirst'] = await waitForCurrent(
              first.path,
            );

            // C) Opening a list member from the library card should seed the
            //    same list queue the side panel shows.
            await controller.openPath(second.path, autoplay: true);
            await _waitForMediaReady(controller);
            result['listMemberOpenUsesListQueue'] =
                controller.queuedNextItem?.path == first.path &&
                controller.activeQueueList?.id == list.id;
            await Future<void>.delayed(const Duration(milliseconds: 500));
            await finishCurrent();
            result['listMemberOpenWrappedToFirst'] = await waitForCurrent(
              first.path,
            );
          }
          await controller.pause();
        }
      }
    }
  } catch (exception) {
    result['error'] = exception.toString();
  }
  await _writeSmokeResult('lumareel_loop_context_smoke.txt', result);
  await controller.quitFromTray();
}

/// Verifies manual previous/next queue navigation: jumping mid-video keeps
/// the current item's saved position, previous returns to that position,
/// boundaries follow the list-loop toggle, both ends wrap when loop is on, and
/// a single-item list never replays itself from the navigation actions.
Future<void> _runQueueNavSmoke(LumareelController controller) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  try {
    await _waitForMediaReady(controller);
    final firstPath = controller.current?.path;
    if (firstPath == null) {
      result['error'] = 'no media opened';
    } else {
      final secondPath = p.join(p.dirname(firstPath), 'demo_multi_audio.mp4');
      if (!await File(secondPath).exists()) {
        result['error'] = 'need two local demo clips';
      } else {
        await controller.openPath(secondPath, autoplay: false);
        await Future<void>.delayed(const Duration(milliseconds: 700));
        final first = controller.mediaAtPath(firstPath);
        final second = controller.mediaAtPath(secondPath);
        if (first == null || second == null) {
          result['error'] = 'demo clips missing from library';
        } else {
          await controller.setLoopPlaylist(true);

          Future<bool> waitForPosition(int targetMs) async {
            final deadline = DateTime.now().add(const Duration(seconds: 20));
            while (DateTime.now().isBefore(deadline)) {
              if (controller.position.inMilliseconds >= targetMs) return true;
              await Future<void>.delayed(const Duration(milliseconds: 100));
            }
            return false;
          }

          Future<bool> waitForCurrent(String path, {int seconds = 12}) async {
            final deadline = DateTime.now().add(Duration(seconds: seconds));
            while (DateTime.now().isBefore(deadline)) {
              if (controller.current?.path == path) return true;
              await Future<void>.delayed(const Duration(milliseconds: 150));
            }
            return controller.current?.path == path;
          }

          Future<void> settlePaused() async {
            await _waitForMediaReady(controller);
            await controller.pause();
            await Future<void>.delayed(const Duration(milliseconds: 250));
          }

          // A) Media-library queue: manual next mid-video keeps the outgoing
          //    item's progress; previous resumes there; loop-on wraps both ends.
          await controller.openPath(first.path, autoplay: true);
          await _waitForMediaReady(controller);
          await waitForPosition(1400);
          await controller.pause();
          final savedBeforeNext = first.lastPositionMs;
          result['libraryNextIsSecond'] =
              controller.queuedNextItem?.path == second.path;
          result['libraryPreviousAtFirstWrapsToSecond'] =
              controller.queuedPreviousItem?.path == second.path;
          await controller.playNextInQueue();
          await waitForCurrent(second.path);
          await settlePaused();
          result['libraryNextMovedToSecond'] =
              controller.current?.path == second.path;
          result['libraryFirstProgressKept'] =
              first.lastPositionMs >= 1000 &&
              first.lastPositionMs >= savedBeforeNext - 150;
          result['libraryFirstSavedMs'] = first.lastPositionMs;
          await controller.playPreviousInQueue();
          await waitForCurrent(first.path);
          await _waitForMediaReady(controller);
          await Future<void>.delayed(const Duration(milliseconds: 900));
          result['libraryPreviousReturnedToFirst'] =
              controller.current?.path == first.path;
          result['libraryResumePositionMs'] =
              controller.position.inMilliseconds;
          result['libraryResumedNearSaved'] =
              controller.position.inMilliseconds >= 800;
          await controller.pause();
          await controller.playPreviousInQueue();
          await waitForCurrent(second.path);
          await settlePaused();
          result['libraryPreviousWrappedToSecond'] =
              controller.current?.path == second.path;
          await controller.playNextInQueue();
          await waitForCurrent(first.path);
          await settlePaused();
          result['libraryNextWrappedToFirst'] =
              controller.current?.path == first.path;

          // B) Video-list queue with list-loop off: previous at the first item
          //    and next at the last item are unavailable and must not move.
          final list = await controller.createVideoList(
            '上一项下一项测试列表',
            description: '验证手动切集与边界状态',
          );
          await controller.setMediaLists(first.path, {list.id});
          await controller.setMediaLists(second.path, {list.id});
          VideoList? createdList;
          for (final candidate in controller.videoLists) {
            if (candidate.id == list.id) createdList = candidate;
          }
          if (createdList == null) {
            result['error'] = 'list not found';
          } else {
            await controller.setLoopPlaylist(false);
            await controller.playVideoList(createdList, startIndex: 0);
            await _waitForMediaReady(controller);
            await waitForPosition(1200);
            await controller.pause();
            result['loopOffPreviousAtFirstIsNull'] =
                controller.queuedPreviousItem == null;
            result['loopOffNextAtFirstIsSecond'] =
                controller.queuedNextItem?.path == second.path;
            await controller.playPreviousInQueue();
            await Future<void>.delayed(const Duration(milliseconds: 450));
            result['loopOffPreviousAtFirstStayed'] =
                controller.current?.path == first.path &&
                controller.position.inMilliseconds >= 1200;
            final savedListFirstMs = first.lastPositionMs;
            await controller.playNextInQueue();
            await waitForCurrent(second.path);
            await settlePaused();
            result['listNextMovedToSecond'] =
                controller.current?.path == second.path;
            result['listFirstProgressKept'] =
                first.lastPositionMs >= 1000 &&
                first.lastPositionMs >= savedListFirstMs - 150;
            result['loopOffNextAtLastIsNull'] =
                controller.queuedNextItem == null;
            result['loopOffPreviousAtLastIsFirst'] =
                controller.queuedPreviousItem?.path == first.path;
            final secondPosBefore = controller.position.inMilliseconds;
            await controller.playNextInQueue();
            await Future<void>.delayed(const Duration(milliseconds: 450));
            result['loopOffNextAtLastStayed'] =
                controller.current?.path == second.path;
            result['loopOffNextAtLastDidNotRestart'] =
                controller.position.inMilliseconds >= secondPosBefore;
            await controller.setLoopPlaylist(true);
            result['loopOnNextAtLastIsFirst'] =
                controller.queuedNextItem?.path == first.path;
            await controller.playNextInQueue();
            await waitForCurrent(first.path);
            await settlePaused();
            result['loopOnNextWrappedToFirst'] =
                controller.current?.path == first.path;

            // C) Single-item list: neither direction is offered even with
            //    list-loop on, and calling them must not replay the item.
            final single = await controller.createVideoList(
              '单项测试列表',
              description: '验证单项列表不提供上一项/下一项',
            );
            await controller.setMediaLists(first.path, {single.id});
            VideoList? singleList;
            for (final candidate in controller.videoLists) {
              if (candidate.id == single.id) singleList = candidate;
            }
            if (singleList != null) {
              await controller.playVideoList(singleList, startIndex: 0);
              await _waitForMediaReady(controller);
              await Future<void>.delayed(const Duration(milliseconds: 500));
              result['singlePreviousIsNull'] =
                  controller.queuedPreviousItem == null;
              result['singleNextIsNull'] = controller.queuedNextItem == null;
              final posBefore = controller.position.inMilliseconds;
              await controller.playPreviousInQueue();
              await controller.playNextInQueue();
              await Future<void>.delayed(const Duration(milliseconds: 500));
              result['singleStayedOnFirst'] =
                  controller.current?.path == first.path;
              result['singleDidNotRestart'] =
                  controller.position.inMilliseconds >= posBefore;
              await controller.pause();
            }
          }
          await controller.pause();
        }
      }
    }
  } catch (exception) {
    result['error'] = exception.toString();
  }
  await _writeSmokeResult('lumareel_queue_nav_smoke.txt', result);
  await controller.quitFromTray();
}

/// Reproduces the "restored while playing, reopen, press play, audio but black
/// picture" path: expects a database whose last-played media is restored by
/// `init()` (start without a file argument). Captures the picture before and
/// after the user's workaround (library -> click the same video again).
/// Verifies fullscreen/minimal chrome: enters minimal mode, captures while the
/// controls and exit button are freshly shown, waits past the inactivity
/// timeout, then captures again. The screenshots should differ in the bottom
/// control bar and top-right exit button and must not contain a persistent
/// "极简模式" label.
Future<void> _runMinimalChromeSmoke(LumareelController controller) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  final outDir = Directory(p.join(Directory.current.path, 'build', 'screens'));
  try {
    await _waitForMediaReady(controller);
    if (!controller.playing) await controller.togglePlay();
    await controller.setMinimalMode(true);
    // The mode switch remounts the video surface and reopens the media at the
    // same position; allow that refresh to settle before capturing the chrome.
    await Future<void>.delayed(const Duration(milliseconds: 1700));
    result['visiblePlaying'] = controller.playing;
    result['visiblePositionMs'] = controller.position.inMilliseconds;
    final visible = p.join(outDir.path, 'minimal_chrome_visible.png');
    result['visibleShotSaved'] = await _captureAppScreenshot(visible);
    await Future<void>.delayed(const Duration(milliseconds: 3300));
    result['hiddenPlaying'] = controller.playing;
    result['hiddenPositionMs'] = controller.position.inMilliseconds;
    final hidden = p.join(outDir.path, 'minimal_chrome_hidden.png');
    result['hiddenShotSaved'] = await _captureAppScreenshot(hidden);

    // Synthetic mouse hover (no OS input): moving inside the window must show
    // the chrome again, moving outside must let it hide again.
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    final logicalSize = view.physicalSize / view.devicePixelRatio;
    const pointer = 911;
    WidgetsBinding.instance.handlePointerEvent(
      const PointerAddedEvent(pointer: pointer, kind: PointerDeviceKind.mouse),
    );
    WidgetsBinding.instance.handlePointerEvent(
      PointerHoverEvent(
        pointer: pointer,
        position: Offset(logicalSize.width * 0.5, logicalSize.height * 0.5),
        kind: PointerDeviceKind.mouse,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 600));
    final shown = p.join(outDir.path, 'minimal_chrome_shown_again.png');
    result['shownAgainShotSaved'] = await _captureAppScreenshot(shown);
    WidgetsBinding.instance.handlePointerEvent(
      PointerHoverEvent(
        pointer: pointer,
        position: const Offset(-10, -10),
        kind: PointerDeviceKind.mouse,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 900));
    final left = p.join(outDir.path, 'minimal_chrome_left.png');
    result['leftShotSaved'] = await _captureAppScreenshot(left);
    WidgetsBinding.instance.handlePointerEvent(
      const PointerRemovedEvent(
        pointer: pointer,
        kind: PointerDeviceKind.mouse,
      ),
    );
    result['error'] = controller.error;
    await controller.setMinimalMode(false);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    await controller.pause();
  } catch (exception) {
    result['error'] = exception.toString();
  }
  await _writeSmokeResult('lumareel_minimal_chrome_smoke.txt', result);
  await controller.quitFromTray();
}

Future<void> _runStartupResumeSmoke(LumareelController controller) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  final outDir = Directory(p.join(Directory.current.path, 'build', 'screens'));
  try {
    final restored = controller.current;
    result['restoredAtStartup'] = restored != null;
    result['restoredFile'] = restored == null
        ? null
        : p.basename(restored.path);
    await _waitForMediaReady(controller, timeout: const Duration(seconds: 15));
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    result['restoredPositionMs'] = controller.position.inMilliseconds;
    result['restoredSection'] = controller.section.name;
    if (!controller.playing) await controller.togglePlay();
    final startDeadline = DateTime.now().add(const Duration(seconds: 8));
    while (DateTime.now().isBefore(startDeadline) && !controller.playing) {
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    await Future<void>.delayed(const Duration(milliseconds: 1800));
    result['playingBeforeShot'] = controller.playing;
    result['positionBeforeShotMs'] = controller.position.inMilliseconds;
    final before = p.join(outDir.path, 'startup_resume_before.png');
    result['beforeShotSaved'] = await _captureAppScreenshot(before);

    // The user's workaround: switch to the library and open the same video.
    controller.setSection(AppSection.library);
    await Future<void>.delayed(const Duration(milliseconds: 800));
    final current = controller.current;
    if (current != null) {
      await controller.openPath(current.path, autoplay: true);
      await _waitForMediaReady(controller);
      await Future<void>.delayed(const Duration(milliseconds: 1800));
      result['playingAfterReopen'] = controller.playing;
      result['positionAfterReopenMs'] = controller.position.inMilliseconds;
      final after = p.join(outDir.path, 'startup_resume_after.png');
      result['afterShotSaved'] = await _captureAppScreenshot(after);
    }
    result['error'] = controller.error;
    await controller.pause();
  } catch (exception) {
    result['error'] = exception.toString();
  }
  await _writeSmokeResult('lumareel_startup_resume_smoke.txt', result);
  await controller.quitFromTray();
}

/// Verifies the webpage playback fallback end to end: resolves formats and a
/// direct stream, plays it online (remote item in the library), and optionally
/// downloads it when `LUMAREEL_WEB_DOWNLOAD=1`.
/// Tests the declarative resolver rule-pack pipeline end to end: catalog
/// loading, rule matching/extraction, enable/priority changes, import/remove
/// and invalid-rule reporting. Run with `LUMAREEL_RESOLVERS_DIR` pointing at a
/// temp directory containing a rule for the served test page.
Future<void> _runResolverRulesSmoke(
  LumareelController controller,
  String url,
) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  try {
    final catalog = await WebPlaybackResolver.loadCatalog(reload: true);
    result['builtinCount'] = catalog.entries
        .where((entry) => entry.builtIn)
        .length;
    result['ruleIds'] = catalog.entries
        .where((entry) => !entry.builtIn)
        .map((entry) => entry.id)
        .toList();
    result['issueCount'] = catalog.issues.length;
    result['issues'] = catalog.issues
        .map((issue) => '${issue.file}: ${issue.message}')
        .toList();
    final target = url.trim();
    final first = target.isEmpty
        ? null
        : await WebPlaybackResolver.resolve(target);
    result['resolved'] = first != null;
    result['providerId'] = first?.providerId;
    result['providerName'] = first?.providerName;
    result['streamHost'] = first == null
        ? null
        : Uri.tryParse(first.streamUrl)?.host;
    result['streamLooksHls'] = first?.streamUrl.toLowerCase().contains('.m3u8');
    if (first?.providerId != null) {
      final matchedId = first!.providerId!;
      final disabled = await WebPlaybackResolver.setProviderEnabled(
        matchedId,
        false,
      );
      result['matchedProviderDisabled'] =
          disabled.entries
              .firstWhere((entry) => entry.id == matchedId)
              .enabled ==
          false;
      final miss = await WebPlaybackResolver.resolve(target);
      result['disabledResolutionMissed'] = miss == null;
      final reenabled = await WebPlaybackResolver.setProviderEnabled(
        matchedId,
        true,
      );
      result['matchedProviderReenabled'] = reenabled.entries
          .firstWhere((entry) => entry.id == matchedId)
          .enabled;
      final prioritised = await WebPlaybackResolver.setProviderPriority(
        matchedId,
        999,
      );
      result['priorityFirst'] = prioritised.entries.first.id == matchedId;
      final reset = await WebPlaybackResolver.setProviderPriority(
        matchedId,
        50,
      );
      result['priorityReset'] =
          reset.entries.firstWhere((entry) => entry.id == matchedId).priority ==
          50;
    }

    final importPath = p.join(
      Directory.systemTemp.path,
      'lumareel_resolver_smoke_${DateTime.now().microsecondsSinceEpoch}.json',
    );
    final importFile = File(importPath);
    await importFile.writeAsString(
      jsonEncode({
        'id': 'smoke.temp-rule',
        'name': '临时规则包',
        'match': {
          'hosts': ['127.0.0.1'],
          'htmlContains': ['smoke_temp_marker'],
        },
        'extract': {
          'mode': 'htmlRegex',
          'pattern': r'https?://[^"\s]+\.m3u8[^"\s]*',
        },
      }),
    );
    var afterImport = await WebPlaybackResolver.importRulePack(importPath);
    result['imported'] = afterImport.entries.any(
      (entry) => entry.id == 'smoke.temp-rule',
    );
    WebPlaybackProviderInfo? importedEntry;
    for (final entry in afterImport.entries) {
      if (entry.id == 'smoke.temp-rule') importedEntry = entry;
    }
    final importedFilePath = importedEntry?.filePath;
    result['importedFileExists'] =
        importedFilePath != null && await File(importedFilePath).exists();
    final exportPath = p.join(
      Directory.systemTemp.path,
      'lumareel_resolver_export_${DateTime.now().microsecondsSinceEpoch}.json',
    );
    try {
      final exported = await WebPlaybackResolver.exportRulePack(
        'smoke.temp-rule',
        exportPath,
      );
      result['exported'] = await File(exported).exists();
      result['exportedBytes'] = result['exported'] == true
          ? await File(exported).length()
          : 0;
      if (await File(exportPath).exists()) await File(exportPath).delete();
    } catch (exception) {
      result['exportError'] = exception.toString();
    }
    try {
      await WebPlaybackResolver.exportRulePack('builtin.nine-play', exportPath);
      result['builtinExportRejected'] = false;
    } on WebPlaybackException {
      result['builtinExportRejected'] = true;
    }
    afterImport = await WebPlaybackResolver.setProviderEnabled(
      'smoke.temp-rule',
      false,
    );
    result['importedDisabled'] =
        afterImport.entries
            .firstWhere((entry) => entry.id == 'smoke.temp-rule')
            .enabled ==
        false;
    afterImport = await WebPlaybackResolver.removeRulePack('smoke.temp-rule');
    result['removed'] = !afterImport.entries.any(
      (entry) => entry.id == 'smoke.temp-rule',
    );
    result['removedFileGone'] =
        importedFilePath == null || !await File(importedFilePath).exists();
    if (await importFile.exists()) await importFile.delete();

    final badFile = File(p.join(catalog.directoryPath, 'smoke_invalid.json'));
    await badFile.writeAsString(
      '{"id":"smoke.invalid","match":{},"extract":{"mode":"htmlRegex","pattern":"x"}}',
    );
    final withIssue = await WebPlaybackResolver.reloadCatalog();
    result['invalidRuleIssueCount'] = withIssue.issues
        .where((issue) => issue.file == 'smoke_invalid.json')
        .length;
    if (await badFile.exists()) await badFile.delete();
    await WebPlaybackResolver.reloadCatalog();
    result['cleanupIssueCount'] = (await WebPlaybackResolver.loadCatalog(
      reload: true,
    )).issues.where((issue) => issue.file == 'smoke_invalid.json').length;
  } catch (exception) {
    result['error'] = exception.toString();
  }
  await _writeSmokeResult('lumareel_resolver_rules_smoke.txt', result);
  await controller.quitFromTray();
}

/// Verifies that downloading the currently playing remote URL shows a download
/// progress task while streaming, and switches the player to the local file at
/// the same position once the download completes.
Future<void> _runDownloadRemoteSmoke(
  LumareelController controller,
  String url,
) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  try {
    final target = url.trim();
    if (target.isEmpty) {
      result['error'] = 'no url supplied';
    } else {
      await controller.playRemoteUrl(title: '远程下载演示', webpageUrl: target);
      await _waitForMediaReady(
        controller,
        timeout: const Duration(seconds: 25),
      );
      final progressDeadline = DateTime.now().add(const Duration(seconds: 10));
      while (DateTime.now().isBefore(progressDeadline) &&
          controller.position.inMilliseconds < 800) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
      result['remotePlayingBeforeDownload'] = controller.playing;
      result['remoteCurrentBeforeDownload'] =
          controller.current?.isRemote == true;
      result['positionBeforeDownloadMs'] = controller.position.inMilliseconds;
      DownloadTask? task;
      if ((Platform.environment['LUMAREEL_DOWNLOAD_REMOTE_WEB'] ?? '') == '1') {
        // Mimic clicking "下载当前视频": resolve the playing webpage again to
        // obtain its formats, then enqueue with the resolved stream URL. The
        // current playback must keep its remote item and position.
        final pathBeforeResolve = controller.current?.path;
        final streamBeforeResolve = controller.currentRemoteStreamUrl;
        final positionBeforeResolve = controller.position.inMilliseconds;
        final info = await YtDlpService.resolve(target);
        await Future<void>.delayed(const Duration(milliseconds: 900));
        result['resolveDuringPlayback'] = true;
        result['resolveProvidedUrl'] = info.resolvedUrl != null;
        result['currentUnchangedAfterResolve'] =
            controller.current?.path == pathBeforeResolve;
        result['streamUnchangedAfterResolve'] =
            controller.currentRemoteStreamUrl == streamBeforeResolve;
        result['stillRemoteAfterResolve'] =
            controller.current?.isRemote == true &&
            controller.current?.path == target;
        result['playingAfterResolve'] = controller.playing;
        result['positionAfterResolveMs'] = controller.position.inMilliseconds;
        result['positionKeptAfterResolve'] =
            controller.position.inMilliseconds >= positionBeforeResolve;
        result['errorAfterResolve'] = controller.error;
        final format = info.formats.isEmpty ? null : info.formats.first;
        task = await controller.enqueueDownload(
          url: target,
          title: info.title,
          formatSelector: format?.selector ?? 'best[ext=mp4]/best',
          formatLabel: format?.label ?? '单文件 · 远程下载联调',
          watchable: format == null ? false : !format.requiresFfmpeg,
          extension: format?.ext ?? 'mp4',
          resolvedUrl: info.resolvedUrl,
        );
      } else {
        task = await controller.enqueueDownload(
          url: target,
          title: '远程下载演示',
          formatSelector: 'best[ext=mp4]/best',
          formatLabel: '单文件 · 远程下载联调',
          watchable: false,
          extension: 'mp4',
        );
      }
      result['taskEnqueued'] = task != null;
      if (task != null) {
        final activeDeadline = DateTime.now().add(const Duration(seconds: 30));
        while (DateTime.now().isBefore(activeDeadline) &&
            task.status != DownloadStatus.failed &&
            task.status != DownloadStatus.completed &&
            task.downloadedBytes < 200 * 1024) {
          await Future<void>.delayed(const Duration(milliseconds: 150));
        }
        result['chipTaskVisible'] =
            controller.currentDownloadTask?.id == task.id;
        result['chipTaskProgress'] = controller.currentDownloadTask?.progress;
        result['stillRemoteWhileDownloading'] =
            controller.current?.isRemote == true;
        final shot = (Platform.environment['LUMAREEL_SHOT_PATH'] ?? '').trim();
        if (shot.isNotEmpty) {
          result['shotSaved'] = await _captureAppScreenshot(shot);
        }
        final doneDeadline = DateTime.now().add(const Duration(seconds: 90));
        while (DateTime.now().isBefore(doneDeadline) &&
            task.status != DownloadStatus.completed &&
            task.status != DownloadStatus.failed) {
          await Future<void>.delayed(const Duration(milliseconds: 300));
        }
        await Future<void>.delayed(const Duration(milliseconds: 1800));
        result['downloadStatus'] = task.status.name;
        result['downloadError'] = task.error;
        result['currentPathIsLocalAfterDone'] =
            controller.current?.path == task.outputPath &&
            controller.current?.isRemote == false;
        result['currentSourceUrlRetained'] =
            controller.current?.sourceUrl == target;
        result['outputMediaSourceUrlRetained'] =
            task.outputPath != null &&
            controller.mediaAtPath(task.outputPath!)?.sourceUrl == target;
        result['currentFileExists'] =
            controller.current != null &&
            await File(controller.current!.path).exists();
        result['playingAfterSwitch'] = controller.playing;
        result['positionAfterSwitchMs'] = controller.position.inMilliseconds;
        final baselineMs = (result['positionBeforeDownloadMs'] as int?) ?? 0;
        result['positionResumedFromBeforeDownload'] =
            baselineMs > 0 &&
            controller.position.inMilliseconds >= baselineMs + 1200;
        result['noticeAfterSwitch'] = controller.notice;
        result['error'] = controller.error;
        await controller.pause();
      }
    }
  } catch (exception) {
    result['error'] = exception.toString();
  }
  await _writeSmokeResult('lumareel_download_remote_smoke.txt', result);
  await controller.quitFromTray();
}

/// Finds the currently visible dialog whose title contains [titlePart].
Element? _findDialogByTitle(String titlePart) {
  Element? found;
  void visit(Element element) {
    if (found != null) return;
    final widget = element.widget;
    if (widget is Text && (widget.data ?? '').contains(titlePart)) {
      element.visitAncestorElements((ancestor) {
        if (ancestor.widget is Dialog) {
          found = ancestor;
          return false;
        }
        return true;
      });
      if (found != null) return;
    }
    element.visitChildren(visit);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(visit);
  return found;
}

bool _tapResolveDialogButton(Element dialog, String label) {
  var tapped = false;
  void visit(Element element) {
    if (tapped) return;
    final widget = element.widget;
    if (widget is LButton && widget.label == label && widget.onTap != null) {
      widget.onTap!();
      tapped = true;
      return;
    }
    element.visitChildren(visit);
  }

  dialog.visitChildren(visit);
  return tapped;
}

bool _tapDialogButtonByKey(Element dialog, Key key) {
  var tapped = false;
  void visit(Element element) {
    if (tapped) return;
    final widget = element.widget;
    if (widget is LButton && widget.key == key && widget.onTap != null) {
      widget.onTap!();
      tapped = true;
      return;
    }
    element.visitChildren(visit);
  }

  dialog.visitChildren(visit);
  return tapped;
}

/// Drives the real URL resolve UX end to end against a local rule-pack demo
/// page: persistent top resolving bar, multi-episode import dialog, single
/// video play dialog, and failure dialog. Buttons are tapped through the
/// widget tree so the actual dialog flow runs without moving the mouse.
Future<void> _runResolveFlowSmoke(
  LumareelController controller,
  String url,
) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  try {
    final navContext = _appNavigatorKey.currentContext;
    final demoUrl = url.trim();
    if (navContext == null || demoUrl.isEmpty) {
      result['error'] = navContext == null
          ? 'no navigator context'
          : 'no url supplied';
    } else {
      var sawResolving = false;
      var resolvingLabelSeen = false;
      var resolvingShotSaved = false;
      void pollResolving() {
        if (controller.resolvingUrl) {
          sawResolving = true;
          if ((controller.resolvingUrlLabel ?? '').isNotEmpty) {
            resolvingLabelSeen = true;
          }
        }
      }

      final resolvingShot =
          (Platform.environment['LUMAREEL_SHOT_PATH_RESOLVING'] ?? '').trim();
      final multiShot = (Platform.environment['LUMAREEL_SHOT_PATH_MULTI'] ?? '')
          .trim();
      final singleShot =
          (Platform.environment['LUMAREEL_SHOT_PATH_SINGLE'] ?? '').trim();
      final errorShot = (Platform.environment['LUMAREEL_SHOT_PATH_ERROR'] ?? '')
          .trim();

      // 1. Multi-episode page -> import prompt -> import all + play.
      var multiDialogShown = false;
      var multiTapped = false;
      var multiShotSaved = false;
      final multiFuture = resolveUrlForPlayback(
        navContext,
        controller,
        demoUrl,
      );
      final multiDeadline = DateTime.now().add(const Duration(seconds: 90));
      while (DateTime.now().isBefore(multiDeadline)) {
        pollResolving();
        if (controller.resolvingUrl &&
            !resolvingShotSaved &&
            resolvingShot.isNotEmpty) {
          await Future<void>.delayed(const Duration(milliseconds: 350));
          if (controller.resolvingUrl) {
            resolvingShotSaved = await _captureAppScreenshot(resolvingShot);
          }
        }
        final dialog = _findDialogByTitle('解析完成 · 多集视频');
        if (dialog != null) {
          multiDialogShown = true;
          if (!multiShotSaved && multiShot.isNotEmpty) {
            await Future<void>.delayed(const Duration(milliseconds: 450));
            multiShotSaved = await _captureAppScreenshot(multiShot);
          }
          if (_tapResolveDialogButton(dialog, '导入并播放')) {
            multiTapped = true;
            break;
          }
        }
        if (_findDialogByTitle('解析失败') != null) break;
        await Future<void>.delayed(const Duration(milliseconds: 80));
      }
      if (!multiTapped) {
        final errorDialog = _findDialogByTitle('解析失败');
        if (errorDialog != null) {
          _tapResolveDialogButton(errorDialog, '关闭');
        }
        if (multiDialogShown) {
          _appNavigatorKey.currentState?.pop();
        }
      }
      await multiFuture.timeout(const Duration(seconds: 35), onTimeout: () {});
      result['resolvingVisibleDuringParse'] = sawResolving;
      result['resolvingLabelSeen'] = resolvingLabelSeen;
      result['resolvingShotSaved'] = resolvingShotSaved;
      result['resolvingClearedAfterParse'] = !controller.resolvingUrl;
      result['multiDialogShown'] = multiDialogShown;
      result['multiDialogShotSaved'] = multiShotSaved;
      result['multiDialogTapped'] = multiTapped;
      await _waitForMediaReady(
        controller,
        timeout: const Duration(seconds: 25),
      );
      await Future<void>.delayed(const Duration(milliseconds: 1800));
      result['multiVideoListImported'] = controller.videoLists.any(
        (list) => list.title == '本地演示剧' && list.paths.length == 3,
      );
      result['multiEpisodeCount'] = controller.remoteEpisodes.length;
      result['multiCurrentIsRemote'] = controller.current?.isRemote == true;
      result['multiPlaying'] = controller.playing;
      result['multiError'] = controller.error;
      result['multiNotice'] = controller.notice;
      await controller.pause();

      // 2. Single direct video -> play prompt -> play.
      final directUrl = demoUrl.replaceFirst(
        RegExp(r'/demo/page/\d+$'),
        '/media/demo.mp4',
      );
      var singleDialogShown = false;
      var singleTapped = false;
      var singleShotSaved = false;
      final singleFuture = resolveUrlForPlayback(
        navContext,
        controller,
        directUrl,
      );
      final singleDeadline = DateTime.now().add(const Duration(seconds: 60));
      while (DateTime.now().isBefore(singleDeadline)) {
        pollResolving();
        final dialog = _findDialogByTitle('解析完成 · 单集视频');
        if (dialog != null) {
          singleDialogShown = true;
          if (!singleShotSaved && singleShot.isNotEmpty) {
            await Future<void>.delayed(const Duration(milliseconds: 450));
            singleShotSaved = await _captureAppScreenshot(singleShot);
          }
          if (_tapResolveDialogButton(dialog, '播放')) {
            singleTapped = true;
            break;
          }
        }
        if (_findDialogByTitle('解析失败') != null) break;
        await Future<void>.delayed(const Duration(milliseconds: 80));
      }
      if (!singleTapped) {
        final errorDialog = _findDialogByTitle('解析失败');
        if (errorDialog != null) {
          _tapResolveDialogButton(errorDialog, '关闭');
        }
        if (singleDialogShown) {
          _appNavigatorKey.currentState?.pop();
        }
      }
      var singleResolvingAfterTap = false;
      var singleFinished = false;
      final singleTracked = singleFuture.whenComplete(() {
        singleFinished = true;
      });
      final singleWaitDeadline = DateTime.now().add(
        const Duration(seconds: 35),
      );
      while (!singleFinished && DateTime.now().isBefore(singleWaitDeadline)) {
        if (singleTapped && controller.resolvingUrl) {
          singleResolvingAfterTap = true;
        }
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      await singleTracked.timeout(const Duration(seconds: 5), onTimeout: () {});
      result['singleDialogShown'] = singleDialogShown;
      result['singleDialogShotSaved'] = singleShotSaved;
      result['singleDialogTapped'] = singleTapped;
      result['singleResolvingCleared'] = !controller.resolvingUrl;
      result['singleResolvingAfterTap'] = singleResolvingAfterTap;
      await _waitForMediaReady(
        controller,
        timeout: const Duration(seconds: 25),
      );
      await Future<void>.delayed(const Duration(milliseconds: 1000));
      result['singleCurrentIsDirect'] = controller.current?.path == directUrl;
      result['singlePlaying'] = controller.playing;
      result['singleError'] = controller.error;
      await controller.pause();

      // 3. Unsupported page -> failure dialog with persistent error + close.
      final badUrl = demoUrl.replaceFirst(
        RegExp(r'/demo/page/\d+$'),
        '/no-such-page',
      );
      var errorDialogShown = false;
      var errorTapped = false;
      var errorShotSaved = false;
      final errorFuture = resolveUrlForPlayback(navContext, controller, badUrl);
      final errorDeadline = DateTime.now().add(const Duration(seconds: 60));
      while (DateTime.now().isBefore(errorDeadline)) {
        pollResolving();
        final dialog = _findDialogByTitle('解析失败');
        if (dialog != null) {
          errorDialogShown = true;
          if (!errorShotSaved && errorShot.isNotEmpty) {
            await Future<void>.delayed(const Duration(milliseconds: 450));
            errorShotSaved = await _captureAppScreenshot(errorShot);
          }
          if (_tapResolveDialogButton(dialog, '关闭')) {
            errorTapped = true;
            break;
          }
        }
        await Future<void>.delayed(const Duration(milliseconds: 80));
      }
      if (!errorTapped && errorDialogShown) {
        _appNavigatorKey.currentState?.pop();
      }
      await errorFuture.timeout(const Duration(seconds: 20), onTimeout: () {});
      result['errorDialogShown'] = errorDialogShown;
      result['errorDialogShotSaved'] = errorShotSaved;
      result['errorDialogClosed'] = errorTapped;
      result['errorResolvingCleared'] = !controller.resolvingUrl;
      result['resolvingShotSavedFinal'] = resolvingShotSaved;
    }
  } catch (exception) {
    result['error'] = exception.toString();
  }
  await _writeSmokeResult('lumareel_resolve_flow_smoke.txt', result);
  await controller.quitFromTray();
}

/// Drives the real player "download current remote video" UI: opens the
/// format dialog, enqueues the task, and verifies the active remote playback /
/// stream is not re-resolved or reloaded.
Future<void> _runDownloadCurrentSmoke(
  LumareelController controller,
  String url,
) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  try {
    final target = url.trim();
    final navContext = _appNavigatorKey.currentContext;
    if (target.isEmpty || navContext == null) {
      result['error'] = target.isEmpty
          ? 'no url supplied'
          : 'no navigator context';
    } else {
      await controller.playRemoteUrl(title: '远程下载联调', webpageUrl: target);
      await _waitForMediaReady(
        controller,
        timeout: const Duration(seconds: 25),
      );
      final posDeadline = DateTime.now().add(const Duration(seconds: 8));
      while (DateTime.now().isBefore(posDeadline) &&
          controller.position.inMilliseconds < 700) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final pathBefore = controller.current?.path;
      final streamBefore = controller.currentRemoteStreamUrl;
      final posBefore = controller.position.inMilliseconds;
      result['positionBeforeDownloadDialogMs'] = posBefore;
      result['playingBeforeDownloadDialog'] = controller.playing;
      result['currentIsRemoteBeforeDialog'] =
          controller.current?.isRemote == true;
      final dialogShot =
          (Platform.environment['LUMAREEL_SHOT_PATH_DOWNLOAD_DIALOG'] ?? '')
              .trim();
      var sawResolving = false;
      var dialogShown = false;
      var dialogTapped = false;
      var shotSaved = false;
      final future = showDownloadForCurrentRemote(navContext, controller);
      final deadline = DateTime.now().add(const Duration(seconds: 40));
      while (DateTime.now().isBefore(deadline)) {
        if (controller.resolvingUrl) sawResolving = true;
        final dialog = _findDialogByTitle('选择下载格式');
        if (dialog != null) {
          dialogShown = true;
          if (!shotSaved && dialogShot.isNotEmpty) {
            await Future<void>.delayed(const Duration(milliseconds: 450));
            shotSaved = await _captureAppScreenshot(dialogShot);
          }
          if (_tapResolveDialogButton(dialog, '加入下载队列')) {
            dialogTapped = true;
            break;
          }
        }
        await Future<void>.delayed(const Duration(milliseconds: 80));
      }
      if (!dialogTapped && dialogShown) {
        _appNavigatorKey.currentState?.pop();
      }
      await future.timeout(const Duration(seconds: 15), onTimeout: () {});
      DownloadTask? task;
      final taskDeadline = DateTime.now().add(const Duration(seconds: 8));
      while (DateTime.now().isBefore(taskDeadline)) {
        for (final candidate in controller.downloadTasks) {
          if (normalizeDownloadUrl(candidate.url) ==
              normalizeDownloadUrl(target)) {
            task = candidate;
            break;
          }
        }
        if (task != null) break;
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
      result['resolvingBarSeen'] = sawResolving;
      result['resolvingCleared'] = !controller.resolvingUrl;
      result['formatDialogShown'] = dialogShown;
      result['formatDialogShotSaved'] = shotSaved;
      result['formatDialogTapped'] = dialogTapped;
      result['taskCreated'] = task != null;
      result['downloadTaskCount'] = controller.downloadTasks.length;
      result['taskResolvePage'] = task?.resolvePage;
      result['taskResolvedUrlPresent'] =
          task?.resolvedUrl?.trim().isNotEmpty == true;
      result['taskTitleLen'] = task?.title.length;
      result['currentDownloadChipTask'] =
          task != null && controller.currentDownloadTask?.id == task.id;
      result['currentUnchangedAfterDialog'] =
          controller.current?.path == pathBefore;
      result['streamUnchangedAfterDialog'] =
          controller.currentRemoteStreamUrl == streamBefore;
      result['stillRemoteAfterDialog'] = controller.current?.isRemote == true;
      result['playingAfterDialog'] = controller.playing;
      result['positionAfterDialogMs'] = controller.position.inMilliseconds;
      result['positionKeptAfterDialog'] =
          controller.position.inMilliseconds >= posBefore;
      result['errorAfterDialog'] = controller.error;
      result['noticeAfterDialog'] = controller.notice;
      if (task != null) {
        await controller.pauseDownload(task.id);
        await controller.cancelDownload(task.id);
        result['taskCanceledForCleanup'] = true;
      }
      await controller.pause();
    }
  } catch (exception) {
    result['error'] = exception.toString();
  }
  await _writeSmokeResult('lumareel_download_current_smoke.txt', result);
  await controller.quitFromTray();
}

/// Drives the batch download dialog for a multi-episode demo page, enqueues
/// the selected tasks, and waits for lazy page resolution + downloads.
Future<void> _runBatchDownloadSmoke(
  LumareelController controller,
  String url,
) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  try {
    final target = url.trim();
    final navContext = _appNavigatorKey.currentContext;
    if (target.isEmpty || navContext == null) {
      result['error'] = target.isEmpty
          ? 'no url supplied'
          : 'no navigator context';
    } else {
      await controller.playRemoteUrl(title: '本地演示剧', webpageUrl: target);
      await _waitForMediaReady(
        controller,
        timeout: const Duration(seconds: 25),
      );
      final episodeDeadline = DateTime.now().add(const Duration(seconds: 8));
      while (DateTime.now().isBefore(episodeDeadline) &&
          controller.remoteEpisodes.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
      final episodes = controller.remoteEpisodes;
      result['episodeCount'] = episodes.length;
      result['configuredConcurrency'] = controller.downloadConcurrency;
      if (episodes.isEmpty) {
        result['error'] = 'no episodes parsed';
      } else {
        final remoteTitle = (controller.remoteSeriesTitle ?? '').trim();
        final title = remoteTitle.isNotEmpty ? remoteTitle : '本地演示剧';
        final currentKey = normalizeDownloadUrl(
          controller.currentRemoteSourceUrl ?? '',
        );
        WebPlaybackEpisode? currentEpisode;
        for (final episode in episodes) {
          if (normalizeDownloadUrl(episode.url) == currentKey) {
            currentEpisode = episode;
            break;
          }
        }
        final pathBefore = controller.current?.path;
        final streamBefore = controller.currentRemoteStreamUrl;
        result['currentEpisodeFound'] = currentEpisode != null;
        final batchShot =
            (Platform.environment['LUMAREEL_SHOT_PATH_BATCH'] ?? '').trim();
        var dialogShown = false;
        var dialogTapped = false;
        var shotSaved = false;
        final future = showBatchDownloadDialog(
          navContext,
          episodes: episodes,
          seriesTitle: title,
          currentEpisode: currentEpisode,
          concurrency: controller.downloadConcurrency,
        );
        final dialogDeadline = DateTime.now().add(const Duration(seconds: 20));
        while (DateTime.now().isBefore(dialogDeadline)) {
          final dialog = _findDialogByTitle('批量下载剧集');
          if (dialog != null) {
            dialogShown = true;
            if (!shotSaved && batchShot.isNotEmpty) {
              await Future<void>.delayed(const Duration(milliseconds: 450));
              shotSaved = await _captureAppScreenshot(batchShot);
            }
            if (_tapDialogButtonByKey(
              dialog,
              const ValueKey('batch-download-confirm'),
            )) {
              dialogTapped = true;
              break;
            }
          }
          await Future<void>.delayed(const Duration(milliseconds: 80));
        }
        List<WebPlaybackEpisode>? selected;
        if (dialogTapped) {
          selected = await future.timeout(
            const Duration(seconds: 10),
            onTimeout: () => null,
          );
        } else {
          if (dialogShown) _appNavigatorKey.currentState?.pop();
          await future.timeout(
            const Duration(seconds: 5),
            onTimeout: () => null,
          );
        }
        result['batchDialogShown'] = dialogShown;
        result['batchDialogShotSaved'] = shotSaved;
        result['batchDialogTapped'] = dialogTapped;
        result['selectedCount'] = selected?.length;
        if (selected != null && selected.isNotEmpty) {
          final added = await controller.enqueueRemoteEpisodes(
            selected,
            seriesTitle: title,
          );
          result['tasksAdded'] = added;
          result['tasksAddedMatchesSelection'] = added == selected.length;
          final duplicates = await controller.enqueueRemoteEpisodes(
            selected,
            seriesTitle: title,
          );
          result['duplicateCallAdded'] = duplicates;
          final selectedUrls = selected
              .map((episode) => normalizeDownloadUrl(episode.url))
              .toSet();
          final newTasks = controller.downloadTasks
              .where(
                (task) => selectedUrls.contains(normalizeDownloadUrl(task.url)),
              )
              .toList();
          final ordered = List<DownloadTask>.of(newTasks)
            ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
          var orderMatches = ordered.length == selected.length;
          if (orderMatches) {
            for (var i = 0; i < selected.length; i++) {
              if (normalizeDownloadUrl(ordered[i].url) !=
                  normalizeDownloadUrl(selected[i].url)) {
                orderMatches = false;
                break;
              }
            }
          }
          result['taskOrderMatchesEpisodes'] = orderMatches;
          result['allTasksResolvePage'] = newTasks.every(
            (task) => task.resolvePage,
          );
          result['currentEpisodeTaskReusesStream'] = currentEpisode == null
              ? null
              : newTasks.any(
                  (task) =>
                      normalizeDownloadUrl(task.url) ==
                          normalizeDownloadUrl(currentEpisode!.url) &&
                      task.resolvedUrl == streamBefore,
                );
          result['currentStillRemoteAfterEnqueue'] =
              controller.current?.path == pathBefore &&
              controller.current?.isRemote == true;
          result['streamUnchangedAfterEnqueue'] =
              controller.currentRemoteStreamUrl == streamBefore;
          result['playingAfterEnqueue'] = controller.playing;
          result['errorAfterEnqueue'] = controller.error;
          result['noticeAfterEnqueue'] = controller.notice;
          final doneDeadline = DateTime.now().add(const Duration(seconds: 150));
          while (DateTime.now().isBefore(doneDeadline)) {
            final done = newTasks
                .where(
                  (task) =>
                      task.status == DownloadStatus.completed ||
                      task.status == DownloadStatus.failed ||
                      task.status == DownloadStatus.canceled,
                )
                .length;
            if (done == newTasks.length) break;
            await Future<void>.delayed(const Duration(milliseconds: 300));
          }
          final statusCounts = <String, int>{};
          for (final task in newTasks) {
            statusCounts[task.status.name] =
                (statusCounts[task.status.name] ?? 0) + 1;
          }
          result['statusCounts'] = statusCounts;
          result['resolvedUrlFilled'] = newTasks.every(
            (task) => task.resolvedUrl?.trim().isNotEmpty == true,
          );
          var outputsExist = 0;
          for (final task in newTasks) {
            final output = task.outputPath;
            if (output != null && await File(output).exists()) {
              outputsExist++;
            }
          }
          result['outputFilesExistCount'] = outputsExist;
          result['finalCurrentIsLocal'] = controller.current?.isRemote == false;
          result['currentSourceUrlMatchesEpisode'] =
              currentEpisode != null &&
              controller.current?.sourceUrl == currentEpisode.url;
          result['currentLocalExists'] =
              controller.current != null &&
              await File(controller.current!.path).exists();
          result['finalError'] = controller.error;
          result['autoSwitchNotice'] = controller.notice;
        }
      }
      await controller.pause();
    }
  } catch (exception) {
    result['error'] = exception.toString();
  }
  await _writeSmokeResult('lumareel_batch_download_smoke.txt', result);
  await controller.quitFromTray();
}

/// Verifies that local Whisper can produce subtitles without any cloud
/// translation API. Requests a translated target language (English); without
/// a cloud key the controller must fall back to original-only recognition and
/// complete the task.
Future<void> _runSubtitleLocalSmoke(
  LumareelController controller,
  String path,
) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  try {
    final target = path.trim();
    if (target.isEmpty) {
      result['error'] = 'no video path supplied';
    } else {
      if (controller.current?.path != target) {
        await controller.openPath(target, autoplay: false);
      }
      final media = controller.current;
      if (media == null) {
        result['error'] = 'no media opened';
      } else {
        result['cloudTranslationReady'] = controller.cloudTranslationReady;
        await controller.startSubtitleJob(
          media: media,
          targetLanguage: 'English',
        );
        await Future<void>.delayed(const Duration(milliseconds: 400));
        final task = controller.subtitleTasks.isEmpty
            ? null
            : controller.subtitleTasks.first;
        result['taskCreated'] = task != null;
        if (task != null) {
          result['effectiveTargetLanguage'] = task.targetLanguage;
          result['useTranslation'] = task.useTranslation;
          final deadline = DateTime.now().add(const Duration(seconds: 180));
          while (DateTime.now().isBefore(deadline) &&
              !task.isCompleted &&
              !task.isFailed) {
            await Future<void>.delayed(const Duration(milliseconds: 500));
          }
          result['stage'] = task.stage.name;
          result['progress'] = task.progress;
          result['error'] = task.error;
          result['originalPathExists'] =
              task.originalPath != null &&
              await File(task.originalPath!).exists();
          final mediaNow = controller.mediaAtPath(media.path);
          result['subtitleAttached'] =
              mediaNow?.subtitlePath != null &&
              await File(mediaNow!.subtitlePath!).exists();
        }
      }
    }
  } catch (exception) {
    result['error'] = exception.toString();
  }
  await _writeSmokeResult('lumareel_subtitle_local_smoke.txt', result);
  await controller.quitFromTray();
}

/// Verifies the three-state loop mode: default off, cycle off → list → single →
/// off, single-video auto replay stays on the same item, list loop advances to
/// the next item, and off stops at the natural end.
Future<void> _runLoopModeSmoke(
  LumareelController controller,
  String path,
) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  try {
    final target = path.trim();
    if (target.isEmpty || !File(target).existsSync()) {
      result['error'] = 'no existing video path supplied';
    } else {
      if (controller.current?.path != target) {
        await controller.openPath(target, autoplay: false);
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      final sibling = p.join(p.dirname(target), 'demo_multi_audio.mp4');
      if (!await File(sibling).exists()) {
        result['error'] = 'need two local demo clips';
      } else {
        await controller.openPath(sibling, autoplay: false);
        await Future<void>.delayed(const Duration(milliseconds: 500));
        await controller.openPath(target, autoplay: false);
        await _waitForMediaReady(
          controller,
          timeout: const Duration(seconds: 15),
        );
        await Future<void>.delayed(const Duration(milliseconds: 500));
        result['defaultMode'] = controller.loopMode.name;
        result['defaultOff'] = controller.loopMode == PlaybackLoopMode.off;
        result['compatGetterFalseWhenOff'] = !controller.loopPlaylist;
        final first = controller.current;
        final total = controller.duration.inMilliseconds > 0
            ? controller.duration.inMilliseconds
            : (first?.durationMs ?? 0);
        result['totalMs'] = total;
        if (first == null || total < 5000) {
          result['error'] = 'not enough duration';
        } else {
          final firstPath = first.path;
          await controller.cycleLoopMode();
          final afterFirst = controller.loopMode;
          await controller.cycleLoopMode();
          final afterSecond = controller.loopMode;
          final compatGetterDuringSingle = controller.loopPlaylist;
          await controller.cycleLoopMode();
          final afterThird = controller.loopMode;
          result['cycleSequence'] = [
            afterFirst.name,
            afterSecond.name,
            afterThird.name,
          ];
          result['cycleCorrect'] =
              afterFirst == PlaybackLoopMode.list &&
              afterSecond == PlaybackLoopMode.single &&
              afterThird == PlaybackLoopMode.off;
          result['compatGetterFalseInSingle'] = !compatGetterDuringSingle;

          // Single-video repeat: completion must replay the same item.
          await controller.setLoopMode(PlaybackLoopMode.single);
          await controller.openPath(firstPath, autoplay: false);
          await Future<void>.delayed(const Duration(milliseconds: 400));
          await controller.seekTo(Duration(milliseconds: total - 900));
          if (!controller.playing) await controller.togglePlay();
          final singleDeadline = DateTime.now().add(
            const Duration(seconds: 12),
          );
          while (DateTime.now().isBefore(singleDeadline)) {
            final pos = controller.position.inMilliseconds;
            if (controller.current?.path == firstPath &&
                pos >= 200 &&
                pos <= 4000 &&
                controller.playing) {
              break;
            }
            await Future<void>.delayed(const Duration(milliseconds: 100));
          }
          result['singleStayedCurrent'] = controller.current?.path == firstPath;
          result['singleReplayPlaying'] = controller.playing;
          result['singleReplayPositionMs'] = controller.position.inMilliseconds;
          result['singleReplayOk'] =
              controller.current?.path == firstPath &&
              controller.playing &&
              controller.position.inMilliseconds <= 5000;
          await controller.pause();

          // List loop: completion must advance to the next queued item.
          await controller.setLoopMode(PlaybackLoopMode.list);
          await controller.openPath(firstPath, autoplay: false);
          await Future<void>.delayed(const Duration(milliseconds: 400));
          await controller.seekTo(Duration(milliseconds: total - 900));
          if (!controller.playing) await controller.togglePlay();
          final listDeadline = DateTime.now().add(const Duration(seconds: 12));
          while (DateTime.now().isBefore(listDeadline) &&
              controller.current?.path != sibling) {
            await Future<void>.delayed(const Duration(milliseconds: 100));
          }
          result['listAdvancedToSecond'] = controller.current?.path == sibling;
          result['listCurrentBasename'] = controller.current == null
              ? null
              : p.basename(controller.current!.path);
          result['listPlaying'] = controller.playing;
          await controller.pause();

          // Off: completion must stop on the current item.
          await controller.setLoopMode(PlaybackLoopMode.off);
          await controller.openPath(firstPath, autoplay: false);
          await Future<void>.delayed(const Duration(milliseconds: 400));
          await controller.seekTo(Duration(milliseconds: total - 900));
          if (!controller.playing) await controller.togglePlay();
          final offDeadline = DateTime.now().add(const Duration(seconds: 12));
          while (DateTime.now().isBefore(offDeadline) &&
              !controller.playbackEnded) {
            await Future<void>.delayed(const Duration(milliseconds: 100));
          }
          result['offStayedOnFirst'] = controller.current?.path == firstPath;
          result['offStoppedAtEnd'] =
              controller.playbackEnded && !controller.playing;
          result['offPositionMs'] = controller.position.inMilliseconds;
          await controller.pause();
          result['modeAtEnd'] = controller.loopMode.name;
          result['error'] = controller.error;
        }
      }
    }
  } catch (exception) {
    result['error'] = exception.toString();
  }
  await _writeSmokeResult('lumareel_loop_mode_smoke.txt', result);
  await controller.quitFromTray();
}

/// Verifies the optional one-click local translation installer against a local
/// test HTTP server (env URL overrides + allow-small flag). Confirms nothing is
/// installed at startup, explicit install downloads/extracts both runtime and
/// model into the test root, discovery switches to that root, and the user can
/// decline/disable local translation without installing anything.
Future<void> _runLocalTranslationInstallSmoke(
  LumareelController controller,
) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  try {
    result['initialInstallRunning'] = controller.localInstallRunning;
    result['initialAssetsFound'] = controller.localTranslationReady;
    result['initialEngine'] = controller.translationEngineLabel;
    final installRoot =
        (Platform.environment['LUMAREEL_LOCAL_LLM_INSTALL_ROOT'] ?? '').trim();
    result['installRoot'] = installRoot;
    await controller.installLocalTranslation();
    result['installRunningAfter'] = controller.localInstallRunning;
    result['installError'] = controller.localInstallError;
    result['localTranslationEnabledAfter'] = controller.localTranslationEnabled;
    result['localAssetsFoundAfter'] = controller.localTranslationReady;
    result['localServerPath'] = controller.localTranslationServerPath;
    result['localModelPath'] = controller.localTranslationModelPath;
    result['localSource'] = controller.localTranslationSourceLabel;
    final serverPath = controller.localTranslationServerPath;
    final modelPath = controller.localTranslationModelPath;
    result['serverExists'] =
        serverPath != null && File(serverPath).existsSync();
    result['modelExists'] = modelPath != null && File(modelPath).existsSync();
    result['installedUnderRoot'] =
        installRoot.isNotEmpty &&
        serverPath != null &&
        serverPath.startsWith(installRoot) &&
        modelPath != null &&
        modelPath.startsWith(installRoot);
    await controller.setLocalTranslationEnabled(false);
    result['skipDisablesLocal'] = !controller.localTranslationEnabled;
    await controller.setLocalTranslationEnabled(true);
    result['reenableLocal'] = controller.localTranslationEnabled;
  } catch (exception) {
    result['error'] = exception.toString();
  }
  await _writeSmokeResult(
    'lumareel_local_translation_install_smoke.txt',
    result,
  );
  await controller.quitFromTray();
}

/// Verifies fully local subtitle translation: Whisper transcribes locally and
/// the discovered llama-server + translation GGUF translates into Simplified
/// Chinese without any cloud API key. Also checks that translated/dual SRTs are
/// written and attached to the media item.
Future<void> _runSubtitleLocalTranslateSmoke(
  LumareelController controller,
  String path,
) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  final startedAt = DateTime.now();
  try {
    final target = path.trim();
    if (target.isEmpty || !File(target).existsSync()) {
      result['error'] = 'no existing video path supplied';
    } else {
      if (controller.current?.path != target) {
        await controller.openPath(target, autoplay: false);
      }
      final media = controller.current;
      result['localTranslationEnabled'] = controller.localTranslationEnabled;
      result['localAssetsFound'] = controller.localTranslationReady;
      result['translationEngine'] = controller.translationEngineLabel;
      result['localServerPath'] = controller.localTranslationServerPath;
      result['localModelPath'] = controller.localTranslationModelPath;
      result['cloudTranslationReady'] = controller.cloudTranslationReady;
      if (media == null) {
        result['error'] = 'no media opened';
      } else {
        await controller.startSubtitleJob(media: media, targetLanguage: '简体中文');
        await Future<void>.delayed(const Duration(milliseconds: 400));
        final task = controller.subtitleTasks.isEmpty
            ? null
            : controller.subtitleTasks.first;
        result['taskCreated'] = task != null;
        if (task != null) {
          result['targetLanguage'] = task.targetLanguage;
          result['useTranslation'] = task.useTranslation;
          final deadline = DateTime.now().add(const Duration(seconds: 300));
          while (DateTime.now().isBefore(deadline) &&
              !task.isCompleted &&
              !task.isFailed) {
            await Future<void>.delayed(const Duration(milliseconds: 500));
          }
          result['stage'] = task.stage.name;
          result['error'] = task.error;
          result['elapsedSec'] = DateTime.now().difference(startedAt).inSeconds;
          final translated = task.translatedPath;
          final dual = task.dualPath;
          result['originalPathExists'] =
              task.originalPath != null &&
              await File(task.originalPath!).exists();
          result['translatedPathExists'] =
              translated != null && await File(translated).exists();
          result['dualPathExists'] = dual != null && await File(dual).exists();
          if (translated != null && await File(translated).exists()) {
            final text = await File(translated).readAsString();
            result['translatedContainsChinese'] = RegExp(r'[\u4e00-\u9fff]')
                .hasMatch(text);
            final plain = text.replaceAll(RegExp(r'\s+'), ' ').trim();
            result['translatedPreview'] = plain.length > 180
                ? '${plain.substring(0, 180)}…'
                : plain;
          }
          if (dual != null && await File(dual).exists()) {
            final text = await File(dual).readAsString();
            result['dualContainsChinese'] = RegExp(r'[\u4e00-\u9fff]')
                .hasMatch(text);
          }
          final mediaNow = controller.mediaAtPath(target);
          result['subtitleAttached'] =
              mediaNow?.subtitlePath != null &&
              await File(mediaNow!.subtitlePath!).exists();
          result['attachedPathIsTranslatedOrDual'] =
              mediaNow?.subtitlePath == dual ||
              mediaNow?.subtitlePath == translated;
        }
      }
    }
  } catch (exception) {
    result['error'] = exception.toString();
  }
  await _writeSmokeResult(
    'lumareel_subtitle_local_translate_smoke.txt',
    result,
  );
  await controller.quitFromTray();
}

/// Verifies queue-level pipelining with three real speech clips: while the
/// first task is being translated, the recognition worker must already be
/// transcribing the next queued clip. Also checks the guard against two
/// translations at once and that every task finishes with its SRT files.
Future<void> _runSubtitlePipelineSmoke(
  LumareelController controller,
  String firstPath,
  String secondPath,
  String thirdPath,
) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  final startedAt = DateTime.now();
  Future<bool> exists(String? path) async =>
      path != null && path.trim().isNotEmpty && await File(path).exists();
  Future<String?> preview(String? path) async {
    if (path == null || path.trim().isEmpty || !await File(path).exists()) {
      return null;
    }
    final text = (await File(
      path,
    ).readAsString()).replaceAll(RegExp(r'\s+'), ' ').trim();
    return text.length > 170 ? '${text.substring(0, 170)}…' : text;
  }

  try {
    final paths = [firstPath.trim(), secondPath.trim(), thirdPath.trim()];
    final missing = paths
        .where((path) => path.isEmpty || !File(path).existsSync())
        .toList();
    if (missing.isNotEmpty) {
      result['error'] = 'need three existing video paths';
    } else {
      result['localTranslationEnabled'] = controller.localTranslationEnabled;
      result['localAssetsFound'] = controller.localTranslationReady;
      result['translationReady'] = controller.translationReady;
      result['translationEngine'] = controller.translationEngineLabel;
      result['subtitleProfileSelection'] = controller.subtitleProfileId;
      result['subtitleProfile'] = controller.activeSubtitleProfile.id;
      result['subtitleProfileName'] = controller.activeSubtitleProfile.name;
      if (controller.localTranslationEnabled &&
          controller.localTranslationReady) {
        // Warm the model before queueing so this smoke measures scheduler
        // overlap, not cold llama-server start time competing with short clips.
        await controller.testLocalTranslationConnection();
        result['prewarmTranslationOk'] = controller.localTestOk;
      }
      for (final path in paths) {
        await controller.openPath(path, autoplay: false);
      }
      await Future<void>.delayed(const Duration(milliseconds: 600));
      final media = [for (final path in paths) controller.mediaAtPath(path)];
      if (media.any((item) => item == null)) {
        result['error'] = 'failed to add smoke media to the library';
      } else {
        final before = controller.subtitleTasks.map((task) => task.id).toSet();
        for (final item in media) {
          await controller.startSubtitleJob(
            media: item!,
            targetLanguage: '简体中文',
          );
        }
        final created = controller.subtitleTasks
            .where((task) => !before.contains(task.id))
            .toList();
        final createdIds = created.map((task) => task.id).toSet();
        result['taskCount'] = created.length;
        result['allUseTranslation'] = created.every(
          (task) => task.useTranslation,
        );
        result['targetLanguage'] = created.isEmpty
            ? null
            : created.first.targetLanguage;
        controller.setSection(AppSection.studio);
        await Future<void>.delayed(const Duration(milliseconds: 200));
        final shotPath = (Platform.environment['LUMAREEL_SHOT_PATH'] ?? '')
            .trim();
        var shotSaved = false;
        var sawRecognitionDuringTranslation = false;
        var sawWaitingTranslation = false;
        var sawTwoTranslations = false;
        final deadline = DateTime.now().add(const Duration(seconds: 300));
        while (DateTime.now().isBefore(deadline)) {
          final active = controller.subtitleTasks
              .where((task) => createdIds.contains(task.id))
              .toList();
          final translating = active
              .where((task) => task.stage == SubtitleStage.translating)
              .length;
          final recognizing = active
              .where(
                (task) =>
                    task.stage == SubtitleStage.extracting ||
                    task.stage == SubtitleStage.transcribing,
              )
              .length;
          final waiting = active
              .where((task) => task.stage == SubtitleStage.waitingTranslation)
              .length;
          if (translating > 0 && recognizing > 0) {
            sawRecognitionDuringTranslation = true;
            if (shotPath.isNotEmpty && !shotSaved) {
              // Let the UI paint the new stages before capturing the frame.
              await Future<void>.delayed(const Duration(milliseconds: 220));
              shotSaved = await _captureAppScreenshot(shotPath);
            }
          }
          if (waiting > 0 && (translating > 0 || recognizing > 0)) {
            sawWaitingTranslation = true;
          }
          if (translating >= 2) sawTwoTranslations = true;
          final done =
              active.length == created.length &&
              active.every((task) => task.isCompleted || task.isFailed);
          if (done && active.length == 3) break;
          await Future<void>.delayed(const Duration(milliseconds: 40));
        }
        result['overlapSeen'] = sawRecognitionDuringTranslation;
        result['waitingTranslationSeen'] = sawWaitingTranslation;
        result['twoTranslationsAtOnce'] = sawTwoTranslations;
        result['shotSaved'] = shotSaved;
        result['elapsedMs'] = DateTime.now()
            .difference(startedAt)
            .inMilliseconds;
        result['finishedTaskCount'] = created
            .where((task) => task.isCompleted || task.isFailed)
            .length;
        result['completedTaskCount'] = created
            .where((task) => task.isCompleted)
            .length;
        result['failedTaskCount'] = created
            .where((task) => task.isFailed)
            .length;
        for (var i = 0; i < paths.length; i++) {
          final label = const ['first', 'second', 'third'][i];
          SubtitleTask? task;
          for (final candidate in created) {
            if (candidate.mediaPath == paths[i]) task = candidate;
          }
          result['${label}Stage'] = task?.stage.name;
          result['${label}Error'] = task?.error;
          result['${label}AsrModel'] = task?.asrModel;
          result['${label}TranslatorModel'] = task?.translatorModel;
          result['${label}OptimizationProfile'] = task?.optimizationProfile;
          result['${label}OriginalExists'] = await exists(task?.originalPath);
          result['${label}TranslatedExists'] = await exists(
            task?.translatedPath,
          );
          result['${label}DualExists'] = await exists(task?.dualPath);
          result['${label}OriginalPreview'] = await preview(task?.originalPath);
          result['${label}TranslatedPreview'] = await preview(
            task?.translatedPath,
          );
          result['${label}Attached'] =
              controller.mediaAtPath(paths[i])?.subtitlePath ==
              (task?.dualPath ?? task?.originalPath);
        }
        result['controllerError'] = controller.error;
        for (final task in created) {
          if (!task.isRunning) {
            await controller.removeSubtitleTask(task.id);
          }
        }
      }
    }
  } catch (exception) {
    result['error'] = exception.toString();
  }
  await _writeSmokeResult('lumareel_subtitle_pipeline_smoke.txt', result);
  await controller.quitFromTray();
}

/// Verifies that a saved screenshot / recording produces a clickable notice
/// (file path + action label) and keeps the recent files available for Player
/// Tools. Does not actually launch Explorer or a viewer from automation.
Future<void> _runSavedFileSmoke(
  LumareelController controller,
  String path,
) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  try {
    final target = path.trim();
    if (target.isEmpty || !File(target).existsSync()) {
      result['error'] = 'no existing video path supplied';
    } else {
      if (controller.current?.path != target) {
        await controller.openPath(target, autoplay: false);
      }
      await Future<void>.delayed(const Duration(milliseconds: 900));
      final media = controller.current;
      if (media == null) {
        result['error'] = 'no media opened';
      } else {
        await controller.takeScreenshot();
        await Future<void>.delayed(const Duration(milliseconds: 600));
        final shot = controller.lastScreenshotPath;
        result['screenshotSaved'] = shot != null && await File(shot).exists();
        result['screenshotNoticeMatches'] =
            shot != null && controller.noticeFilePath == shot;
        result['screenshotNoticeAction'] = controller.noticeFileActionLabel;
        final noticeShot =
            (Platform.environment['LUMAREEL_SHOT_PATH_NOTICE'] ?? '').trim();
        if (noticeShot.isNotEmpty) {
          result['screenshotNoticeShotSaved'] = await _captureAppScreenshot(
            noticeShot,
          );
        }
        await controller.exportClip(
          media: controller.mediaAtPath(target) ?? media,
          startMs: 0,
          endMs: 1500,
          format: 'mp4',
          burnSubtitles: false,
        );
        await Future<void>.delayed(const Duration(milliseconds: 600));
        final clip = controller.recordingOutputPath;
        result['clipSaved'] = clip != null && await File(clip).exists();
        result['clipNoticeMatches'] =
            clip != null && controller.noticeFilePath == clip;
        result['clipNoticeAction'] = controller.noticeFileActionLabel;
        result['lastScreenshotRetained'] =
            controller.lastScreenshotPath == shot;
        await controller.pause();
      }
    }
  } catch (exception) {
    result['error'] = exception.toString();
  }
  await _writeSmokeResult('lumareel_saved_file_smoke.txt', result);
  await controller.quitFromTray();
}

RenderBox? _findRenderBoxByKey(Key key) {
  RenderBox? found;
  void visit(Element element) {
    if (found != null) return;
    if (element.widget.key == key) {
      final object = element.findRenderObject();
      if (object is RenderBox && object.hasSize) {
        found = object;
        return;
      }
    }
    element.visitChildren(visit);
  }

  final root = WidgetsBinding.instance.rootElement;
  root?.visitChildren(visit);
  if (found == null && root != null && root.widget.key == key) {
    final object = root.findRenderObject();
    if (object is RenderBox && object.hasSize) found = object;
  }
  return found;
}

Future<bool> _dispatchPointerDrag(Key key, double dx) async {
  final box = _findRenderBoxByKey(key);
  if (box == null) return false;
  final binding = WidgetsBinding.instance;
  final start = box.localToGlobal(box.size.center(Offset.zero));
  const pointer = 9431;
  binding.handlePointerEvent(
    PointerAddedEvent(
      pointer: pointer,
      position: start,
      kind: PointerDeviceKind.mouse,
    ),
  );
  binding.handlePointerEvent(
    PointerHoverEvent(
      pointer: pointer,
      position: start,
      kind: PointerDeviceKind.mouse,
    ),
  );
  await Future<void>.delayed(const Duration(milliseconds: 160));
  binding.handlePointerEvent(
    PointerDownEvent(
      pointer: pointer,
      position: start,
      kind: PointerDeviceKind.mouse,
      buttons: kPrimaryButton,
    ),
  );
  const steps = 10;
  for (var i = 1; i <= steps; i++) {
    final position = start + Offset(dx * i / steps, 0);
    binding.handlePointerEvent(
      PointerMoveEvent(
        pointer: pointer,
        position: position,
        delta: Offset(dx / steps, 0),
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryButton,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 30));
  }
  binding.handlePointerEvent(
    PointerUpEvent(
      pointer: pointer,
      position: start + Offset(dx, 0),
      kind: PointerDeviceKind.mouse,
    ),
  );
  binding.handlePointerEvent(PointerRemovedEvent(pointer: pointer));
  await Future<void>.delayed(const Duration(milliseconds: 650));
  return true;
}

/// Verifies the real-timeline intro/outro editor: handles and hover frame
/// previews are hit-tested with synthetic pointer events, dragged, and saved.
Future<void> _runSegmentsInlineSmoke(
  LumareelController controller,
  String path,
) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  try {
    final target = path.trim();
    if (target.isEmpty || !File(target).existsSync()) {
      result['error'] = 'no existing video path supplied';
    } else {
      if (controller.current?.path != target) {
        await controller.openPath(target, autoplay: false);
      }
      await Future<void>.delayed(const Duration(milliseconds: 800));
      final media = controller.current;
      final total = controller.duration.inMilliseconds > 0
          ? controller.duration.inMilliseconds
          : (media?.durationMs ?? 0);
      result['totalMs'] = total;
      if (media == null || total < 5000) {
        result['error'] = 'no usable local media';
      } else {
        await controller.setLoopPlaylist(false);
        await controller.saveSegmentsFor(
          media,
          PlaybackSegments(
            introStartMs: 0,
            introEndMs: 3000,
            outroStartMs: total - 4000,
            outroEndMs: 0,
            outroDurationMs: 4000,
            skipIntro: true,
            skipOutro: true,
          ),
        );
        await controller.openPath(target, autoplay: false);
        await Future<void>.delayed(const Duration(milliseconds: 700));
        controller.setSection(AppSection.player);
        await Future<void>.delayed(const Duration(milliseconds: 700));
        await controller.beginSegmentEditing();
        await Future<void>.delayed(const Duration(milliseconds: 1300));
        result['editingStarted'] = controller.segmentEditing;
        result['initialIntroMs'] = controller.segmentDraftIntroEndMs;
        result['initialOutroDurationMs'] =
            controller.segmentDraftOutroDurationMs;
        result['inlineTimelineFound'] =
            _findRenderBoxByKey(const ValueKey('segment-inline-timeline')) !=
            null;
        final introBox = _findRenderBoxByKey(
          const ValueKey('segment-inline-handle-intro'),
        );
        result['introHandleFound'] = introBox != null;
        if (introBox != null) {
          final center = introBox.localToGlobal(
            introBox.size.center(Offset.zero),
          );
          const hoverPointer = 9432;
          WidgetsBinding.instance.handlePointerEvent(
            PointerAddedEvent(
              pointer: hoverPointer,
              position: center,
              kind: PointerDeviceKind.mouse,
            ),
          );
          WidgetsBinding.instance.handlePointerEvent(
            PointerHoverEvent(
              pointer: hoverPointer,
              position: center,
              kind: PointerDeviceKind.mouse,
            ),
          );
          await Future<void>.delayed(const Duration(milliseconds: 800));
          final hoverShot =
              (Platform.environment['LUMAREEL_SHOT_PATH_INLINE_HOVER'] ?? '')
                  .trim();
          if (hoverShot.isNotEmpty) {
            result['hoverShotSaved'] = await _captureAppScreenshot(hoverShot);
          }
          WidgetsBinding.instance.handlePointerEvent(
            PointerRemovedEvent(pointer: hoverPointer),
          );
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }

        final introBefore = controller.segmentDraftIntroEndMs;
        result['introDragDispatched'] = await _dispatchPointerDrag(
          const ValueKey('segment-inline-handle-intro'),
          60,
        );
        result['introBeforeMs'] = introBefore;
        result['introAfterDragMs'] = controller.segmentDraftIntroEndMs;
        result['introDragIncreased'] =
            controller.segmentDraftIntroEndMs > introBefore;
        result['positionAfterIntroDragMs'] = controller.position.inMilliseconds;

        final timelineBox = _findRenderBoxByKey(
          const ValueKey('segment-inline-timeline'),
        );
        if (timelineBox != null) {
          final hoverAt = timelineBox.localToGlobal(
            Offset(
              timelineBox.size.width * 0.56,
              timelineBox.size.height * 0.72,
            ),
          );
          const trackPointer = 9433;
          WidgetsBinding.instance.handlePointerEvent(
            PointerAddedEvent(
              pointer: trackPointer,
              position: hoverAt,
              kind: PointerDeviceKind.mouse,
            ),
          );
          WidgetsBinding.instance.handlePointerEvent(
            PointerHoverEvent(
              pointer: trackPointer,
              position: hoverAt,
              kind: PointerDeviceKind.mouse,
            ),
          );
          await Future<void>.delayed(const Duration(milliseconds: 800));
          final trackShot =
              (Platform.environment['LUMAREEL_SHOT_PATH_INLINE_TRACK'] ?? '')
                  .trim();
          if (trackShot.isNotEmpty) {
            result['trackShotSaved'] = await _captureAppScreenshot(trackShot);
          }
          WidgetsBinding.instance.handlePointerEvent(
            PointerRemovedEvent(pointer: trackPointer),
          );
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }

        final outroBefore = controller.segmentDraftOutroDurationMs;
        result['outroDragDispatched'] = await _dispatchPointerDrag(
          const ValueKey('segment-inline-handle-outro'),
          -60,
        );
        result['outroBeforeMs'] = outroBefore;
        result['outroAfterDragMs'] = controller.segmentDraftOutroDurationMs;
        result['outroDragIncreased'] =
            controller.segmentDraftOutroDurationMs > outroBefore;
        result['draftSumFits'] =
            controller.segmentDraftIntroEndMs +
                controller.segmentDraftOutroDurationMs <=
            total;
        result['editingStillActive'] = controller.segmentEditing;
        result['positionAfterOutroDragMs'] = controller.position.inMilliseconds;

        final draftIntro = controller.segmentDraftIntroEndMs;
        final draftOutro = controller.segmentDraftOutroDurationMs;
        await controller.commitSegmentEditing();
        await Future<void>.delayed(const Duration(milliseconds: 700));
        final saved = controller.segmentsFor(media);
        result['editingCommitted'] = !controller.segmentEditing;
        result['savedIntroMs'] = saved.introEndMs;
        result['savedOutroDurationMs'] = saved.outroDurationMs;
        result['savedMatchesDraft'] =
            saved.introEndMs == draftIntro &&
            saved.outroDurationMs == draftOutro &&
            saved.skipIntro &&
            saved.skipOutro;
        result['error'] = controller.error;
        await controller.pause();
      }
    }
  } catch (exception) {
    result['error'] = exception.toString();
  }
  await _writeSmokeResult('lumareel_segments_inline_smoke.txt', result);
  await controller.quitFromTray();
}

/// Verifies the simple two-point intro/outro settings on real playback:
/// saves a 2-second intro length and a 3-second outro length (last N seconds),
/// seeks into each skipped region and expects playback to jump past it.
Future<void> _runSegmentsSkipSmoke(
  LumareelController controller,
  String path,
) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  try {
    final target = path.trim();
    if (target.isEmpty || !File(target).existsSync()) {
      result['error'] = 'no existing video path supplied';
    } else {
      if (controller.current?.path != target) {
        await controller.openPath(target, autoplay: false);
      }
      await Future<void>.delayed(const Duration(milliseconds: 800));
      final media = controller.current;
      if (media == null) {
        result['error'] = 'no media opened';
      } else {
        final total = controller.duration.inMilliseconds > 0
            ? controller.duration.inMilliseconds
            : media.durationMs;
        result['totalMs'] = total;
        await controller.saveSegmentsFor(
          media,
          PlaybackSegments(
            introStartMs: 0,
            introEndMs: 2000,
            outroStartMs: total > 3000 ? total - 3000 : 0,
            outroEndMs: 0,
            outroDurationMs: 3000,
            skipIntro: true,
            skipOutro: true,
          ),
        );
        await controller.openPath(media.path, autoplay: false);
        await _waitForMediaReady(
          controller,
          timeout: const Duration(seconds: 20),
        );
        await controller.seekTo(const Duration(milliseconds: 400));
        if (!controller.playing) await controller.togglePlay();
        final introDeadline = DateTime.now().add(const Duration(seconds: 8));
        while (DateTime.now().isBefore(introDeadline) &&
            controller.position.inMilliseconds <= 2100) {
          await Future<void>.delayed(const Duration(milliseconds: 80));
        }
        result['introSkipPositionMs'] = controller.position.inMilliseconds;
        result['introSkipped'] = controller.position.inMilliseconds >= 2000;
        final outroProbeMs = total > 3000 ? total - 1500 : 0;
        await controller.seekTo(Duration(milliseconds: outroProbeMs));
        await Future<void>.delayed(const Duration(milliseconds: 1000));
        result['outroSkipPositionMs'] = controller.position.inMilliseconds;
        result['outroSkipped'] =
            total > 3000 && controller.position.inMilliseconds >= total - 900;
        result['playingAfterSkip'] = controller.playing;
        result['error'] = controller.error;
        await controller.pause();
      }
    }
  } catch (exception) {
    result['error'] = exception.toString();
  }
  await _writeSmokeResult('lumareel_segments_skip_smoke.txt', result);
  await controller.quitFromTray();
}

/// Verifies the "don't refresh the same video" behavior for local playback:
/// switching to another section and back to the player tab, then clicking the
/// same video from the library, must keep the current media surface revision,
/// position and playback state. Paused tab return is checked separately.
Future<void> _runSamePlaybackSmoke(
  LumareelController controller,
  String path,
) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  try {
    final target = path.trim();
    if (target.isEmpty || !File(target).existsSync()) {
      result['error'] = 'no existing video path supplied';
    } else {
      if (controller.current?.path != target) {
        await controller.openPath(target, autoplay: true);
      }
      await _waitForMediaReady(
        controller,
        timeout: const Duration(seconds: 20),
      );
      if (!controller.playing) await controller.togglePlay();
      await Future<void>.delayed(const Duration(milliseconds: 2200));
      final media = controller.current;
      if (media == null) {
        result['error'] = 'no media opened';
      } else {
        result['playingBeforeTab'] = controller.playing;
        final tabPosBefore = controller.position.inMilliseconds;
        final tabRevBefore = controller.videoSurfaceRevision;
        controller.setSection(AppSection.library);
        await Future<void>.delayed(const Duration(milliseconds: 700));
        controller.setSection(AppSection.player);
        await Future<void>.delayed(const Duration(milliseconds: 1300));
        result['tabKeptPlaying'] = controller.playing;
        result['tabPositionBeforeMs'] = tabPosBefore;
        result['tabPositionAfterMs'] = controller.position.inMilliseconds;
        result['tabDidNotReopen'] =
            controller.videoSurfaceRevision == tabRevBefore;
        result['tabDidNotRestart'] =
            controller.position.inMilliseconds >= tabPosBefore;
        result['tabError'] = controller.error;
        final tabShot = (Platform.environment['LUMAREEL_SHOT_PATH_TAB'] ?? '')
            .trim();
        if (tabShot.isNotEmpty) {
          result['tabShotSaved'] = await _captureAppScreenshot(tabShot);
        }

        final clickPosBefore = controller.position.inMilliseconds;
        final clickRevBefore = controller.videoSurfaceRevision;
        controller.setSection(AppSection.library);
        await Future<void>.delayed(const Duration(milliseconds: 700));
        await controller.openPath(media.path, autoplay: true);
        await Future<void>.delayed(const Duration(milliseconds: 1300));
        result['sameClickPlaying'] = controller.playing;
        result['sameClickSection'] = controller.section.name;
        result['sameClickPositionBeforeMs'] = clickPosBefore;
        result['sameClickPositionAfterMs'] = controller.position.inMilliseconds;
        result['sameClickDidNotReopen'] =
            controller.videoSurfaceRevision == clickRevBefore;
        result['sameClickDidNotRestart'] =
            controller.position.inMilliseconds >= clickPosBefore;
        result['sameClickError'] = controller.error;
        final clickShot =
            (Platform.environment['LUMAREEL_SHOT_PATH_CLICK'] ?? '').trim();
        if (clickShot.isNotEmpty) {
          result['clickShotSaved'] = await _captureAppScreenshot(clickShot);
        }

        await controller.pause();
        await Future<void>.delayed(const Duration(milliseconds: 400));
        final pausedPosBefore = controller.position.inMilliseconds;
        final pausedRevBefore = controller.videoSurfaceRevision;
        controller.setSection(AppSection.library);
        await Future<void>.delayed(const Duration(milliseconds: 600));
        controller.setSection(AppSection.player);
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        result['pausedTabDidNotReopen'] =
            controller.videoSurfaceRevision == pausedRevBefore;
        result['pausedTabPositionBeforeMs'] = pausedPosBefore;
        result['pausedTabPositionAfterMs'] = controller.position.inMilliseconds;
        result['pausedTabStillPaused'] = !controller.playing;
        result['pausedTabError'] = controller.error;
        final pausedShot =
            (Platform.environment['LUMAREEL_SHOT_PATH_PAUSED'] ?? '').trim();
        if (pausedShot.isNotEmpty) {
          result['pausedShotSaved'] = await _captureAppScreenshot(pausedShot);
        }
      }
    }
  } catch (exception) {
    result['error'] = exception.toString();
  }
  await _writeSmokeResult('lumareel_same_playback_smoke.txt', result);
  await controller.quitFromTray();
}

/// Verifies the mini-window end / sleep overlays:
/// natural completion sets playbackEnded (screenshot), replay clears it, and a
/// timed sleep pause sets sleepPaused (screenshot) until playback resumes.
Future<void> _runMiniEndSmoke(
  LumareelController controller,
  String path,
) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  try {
    final target = path.trim();
    if (target.isEmpty || !File(target).existsSync()) {
      result['error'] = 'no existing video path supplied';
    } else {
      if (controller.current?.path != target) {
        await controller.openPath(target, autoplay: true);
      }
      await _waitForMediaReady(
        controller,
        timeout: const Duration(seconds: 20),
      );
      await controller.setLoopPlaylist(false);
      final total = controller.duration.inMilliseconds > 0
          ? controller.duration.inMilliseconds
          : (controller.current?.durationMs ?? 0);
      result['totalMs'] = total;
      if (total < 4000) {
        result['error'] = 'video too short for mini end smoke';
      } else {
        await controller.setMiniMode(true);
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        await controller.seekTo(Duration(milliseconds: total - 1200));
        if (!controller.playing) await controller.togglePlay();
        final endDeadline = DateTime.now().add(const Duration(seconds: 8));
        while (!controller.playbackEnded &&
            DateTime.now().isBefore(endDeadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        result['endedFlag'] = controller.playbackEnded;
        result['endedPlaying'] = controller.playing;
        result['endedPositionMs'] = controller.position.inMilliseconds;
        result['endedError'] = controller.error;
        final endedShot =
            (Platform.environment['LUMAREEL_SHOT_PATH_ENDED'] ?? '').trim();
        if (endedShot.isNotEmpty) {
          result['endedShotSaved'] = await _captureAppScreenshot(endedShot);
        }

        await controller.togglePlay();
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        result['replayClearedEnded'] = !controller.playbackEnded;
        result['replayPlaying'] = controller.playing;
        result['replayPositionMs'] = controller.position.inMilliseconds;

        // Optional subtitle placement captures while the mini window is
        // playing: one with the controls shown, one after they auto-hide.
        final miniShot = (Platform.environment['LUMAREEL_SHOT_PATH_MINI'] ?? '')
            .trim();
        final miniCleanShot =
            (Platform.environment['LUMAREEL_SHOT_PATH_MINI_CLEAN'] ?? '')
                .trim();
        if (miniShot.isNotEmpty || miniCleanShot.isNotEmpty) {
          final view = WidgetsBinding.instance.platformDispatcher.views.first;
          final logicalSize = view.physicalSize / view.devicePixelRatio;
          const pointer = 913;
          WidgetsBinding.instance.handlePointerEvent(
            const PointerAddedEvent(
              pointer: pointer,
              kind: PointerDeviceKind.mouse,
            ),
          );
          WidgetsBinding.instance.handlePointerEvent(
            PointerHoverEvent(
              pointer: pointer,
              position: Offset(
                logicalSize.width * 0.5,
                logicalSize.height * 0.45,
              ),
              kind: PointerDeviceKind.mouse,
            ),
          );
          await Future<void>.delayed(const Duration(milliseconds: 500));
          if (miniShot.isNotEmpty) {
            result['miniShotSaved'] = await _captureAppScreenshot(miniShot);
            result['miniShotPositionMs'] = controller.position.inMilliseconds;
          }
          WidgetsBinding.instance.handlePointerEvent(
            PointerHoverEvent(
              pointer: pointer,
              position: const Offset(-10, -10),
              kind: PointerDeviceKind.mouse,
            ),
          );
          await Future<void>.delayed(const Duration(milliseconds: 2600));
          if (miniCleanShot.isNotEmpty) {
            result['miniCleanShotSaved'] = await _captureAppScreenshot(
              miniCleanShot,
            );
            result['miniCleanShotPositionMs'] =
                controller.position.inMilliseconds;
          }
          WidgetsBinding.instance.handlePointerEvent(
            const PointerRemovedEvent(
              pointer: pointer,
              kind: PointerDeviceKind.mouse,
            ),
          );
        }

        if (!controller.playing) await controller.togglePlay();
        await Future<void>.delayed(const Duration(milliseconds: 300));
        controller.startSleepTimer(const Duration(seconds: 1));
        final sleepDeadline = DateTime.now().add(const Duration(seconds: 6));
        while (!controller.sleepPaused &&
            DateTime.now().isBefore(sleepDeadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 150));
        }
        result['sleepPausedFlag'] = controller.sleepPaused;
        result['sleepPlaying'] = controller.playing;
        result['sleepPositionMs'] = controller.position.inMilliseconds;
        result['sleepError'] = controller.error;
        final sleepShot =
            (Platform.environment['LUMAREEL_SHOT_PATH_SLEEP'] ?? '').trim();
        if (sleepShot.isNotEmpty) {
          result['sleepShotSaved'] = await _captureAppScreenshot(sleepShot);
        }

        await controller.togglePlay();
        await Future<void>.delayed(const Duration(milliseconds: 800));
        result['sleepResumeCleared'] = !controller.sleepPaused;
        result['sleepResumePlaying'] = controller.playing;
        await controller.pause();
        await controller.setMiniMode(false);
      }
    }
  } catch (exception) {
    result['error'] = exception.toString();
  }
  await _writeSmokeResult('lumareel_mini_end_smoke.txt', result);
  await controller.quitFromTray();
}

/// Reproduces the first playback after launch from the library section:
/// either the restored media (`LUMAREEL_FIRST_PLAY_OTHER=0`) or another
/// library item (`=1`). The first click must actually start playing.
Future<void> _runLibraryFirstPlaySmoke(LumareelController controller) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  try {
    final restored = controller.current;
    result['restoredBasename'] = restored == null
        ? null
        : p.basename(restored.path);
    result['restoredSection'] = controller.section.name;
    result['restoredPlaying'] = controller.playing;
    final pickOther =
        (Platform.environment['LUMAREEL_FIRST_PLAY_OTHER'] ?? '') == '1';
    MediaItem? target;
    if (pickOther) {
      for (final item in controller.libraryItems) {
        if (!item.isRemote &&
            item.path != restored?.path &&
            File(item.path).existsSync()) {
          target = item;
          break;
        }
      }
    }
    target ??= restored;
    result['targetBasename'] = target == null ? null : p.basename(target.path);
    result['targetIsRestored'] =
        target != null && restored != null && target.path == restored.path;
    if (target == null) {
      result['error'] = 'no local media to open';
    } else {
      await controller.openPath(target.path, autoplay: true);
      await Future<void>.delayed(const Duration(milliseconds: 2800));
      result['firstClickPlaying'] = controller.playing;
      result['firstClickLoading'] = controller.loading;
      result['firstClickPositionMs'] = controller.position.inMilliseconds;
      result['firstClickError'] = controller.error;
      result['firstClickSection'] = controller.section.name;
      final shot = (Platform.environment['LUMAREEL_SHOT_PATH'] ?? '').trim();
      if (shot.isNotEmpty) {
        result['shotSaved'] = await _captureAppScreenshot(shot);
      }
      await controller.openPath(target.path, autoplay: true);
      await Future<void>.delayed(const Duration(milliseconds: 2200));
      result['secondClickPlaying'] = controller.playing;
      result['secondClickPositionMs'] = controller.position.inMilliseconds;
      result['secondClickError'] = controller.error;
      await controller.pause();
    }
  } catch (exception) {
    result['error'] = exception.toString();
  }
  await _writeSmokeResult('lumareel_library_first_play_smoke.txt', result);
  await controller.quitFromTray();
}

/// Verifies simultaneous download tasks (configured concurrency) and that
/// all queued tasks still complete with resume enabled.
Future<void> _runDownloadConcurrencySmoke(
  LumareelController controller,
  String url,
) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  try {
    final base = url.trim();
    if (base.isEmpty) {
      result['error'] = 'no url supplied';
    } else {
      result['configuredConcurrency'] = controller.downloadConcurrency;
      result['configuredFragments'] = controller.downloadFragments;
      final separator = base.contains('?') ? '&' : '?';
      final baseTime = DateTime.now().millisecondsSinceEpoch;
      final tasks = <DownloadTask>[];
      for (var i = 0; i < 3; i++) {
        final task = await controller.enqueueDownload(
          url: '$base${separator}smoke_concurrency=$i',
          title: '并发下载演示 $i',
          formatSelector: 'best[ext=mp4]/best',
          formatLabel: '并发下载联调',
          watchable: false,
          extension: 'mp4',
          silent: true,
          createdAtMs: baseTime + i,
        );
        if (task != null) tasks.add(task);
      }
      result['enqueuedCount'] = tasks.length;
      var maxActive = 0;
      var sawTwoActive = false;
      var sawQueuedWhileTwoActive = false;
      final probeDeadline = DateTime.now().add(const Duration(seconds: 25));
      while (DateTime.now().isBefore(probeDeadline)) {
        final active = controller.downloadTasks
            .where((task) => task.status == DownloadStatus.downloading)
            .length;
        final queued = controller.downloadTasks
            .where((task) => task.status == DownloadStatus.queued)
            .length;
        if (active > maxActive) maxActive = active;
        if (active >= 2) sawTwoActive = true;
        if (active >= 2 && queued >= 1) {
          sawQueuedWhileTwoActive = true;
          break;
        }
        final finished = tasks.every(
          (task) =>
              task.status == DownloadStatus.completed ||
              task.status == DownloadStatus.failed ||
              task.status == DownloadStatus.canceled,
        );
        if (finished) break;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      result['maxSimultaneousActive'] = maxActive;
      result['sawTwoActive'] = sawTwoActive;
      result['sawQueuedWhileTwoActive'] = sawQueuedWhileTwoActive;
      final doneDeadline = DateTime.now().add(const Duration(seconds: 120));
      while (DateTime.now().isBefore(doneDeadline)) {
        final pending = tasks.where(
          (task) =>
              task.status == DownloadStatus.queued ||
              task.status == DownloadStatus.downloading,
        );
        if (pending.isEmpty) break;
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
      result['statuses'] = tasks.map((task) => task.status.name).toList();
      result['completedCount'] = tasks
          .where((task) => task.status == DownloadStatus.completed)
          .length;
      var filesExist = 0;
      for (final task in tasks) {
        final output = task.outputPath;
        if (output != null && await File(output).exists()) filesExist++;
      }
      result['filesExistCount'] = filesExist;
      result['downloadErrors'] = tasks
          .map((task) => task.error)
          .whereType<String>()
          .toList();
    }
  } catch (exception) {
    result['error'] = exception.toString();
  }
  await _writeSmokeResult('lumareel_download_concurrency_smoke.txt', result);
  await controller.quitFromTray();
}

/// Plays a page whose first stream fails, expecting the player to auto-refresh
/// the webpage resolution and recover without manual interaction.
Future<void> _runAutoRefreshSmoke(
  LumareelController controller,
  String url,
) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  try {
    final target = url.trim();
    if (target.isEmpty) {
      result['error'] = 'no url supplied';
    } else {
      await controller.playRemoteUrl(title: '自动刷新演示', webpageUrl: target);
      await _waitForMediaReady(
        controller,
        timeout: const Duration(seconds: 30),
      );
      final deadline = DateTime.now().add(const Duration(seconds: 35));
      while (DateTime.now().isBefore(deadline)) {
        final notice = controller.notice ?? '';
        if (controller.current?.isRemote == true &&
            controller.error == null &&
            controller.playing &&
            controller.position.inMilliseconds > 800 &&
            notice.contains('自动刷新')) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      final notice = controller.notice ?? '';
      result['currentIsRemote'] = controller.current?.isRemote == true;
      result['currentPathIsSource'] = controller.current?.path == target;
      result['playing'] = controller.playing;
      result['positionMs'] = controller.position.inMilliseconds;
      result['durationMs'] = controller.duration.inMilliseconds;
      result['error'] = controller.error;
      result['autoRefreshNotice'] = controller.notice;
      result['autoRefreshRecovered'] =
          controller.error == null &&
          controller.playing &&
          controller.position.inMilliseconds > 800 &&
          notice.contains('自动刷新');
      result['streamHost'] = controller.currentRemoteStreamUrl == null
          ? null
          : Uri.tryParse(controller.currentRemoteStreamUrl!)?.host;
      await controller.pause();
    }
  } catch (exception) {
    result['error'] = exception.toString();
  }
  await _writeSmokeResult('lumareel_auto_refresh_smoke.txt', result);
  await controller.quitFromTray();
}

Future<void> _runWebSmoke(LumareelController controller, String url) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  try {
    final target = url.trim();
    if (target.isEmpty) {
      result['error'] = 'no url supplied';
    } else {
      final info = await YtDlpService.resolve(target);
      result['infoIsPlaylist'] = info.isPlaylist;
      result['infoFormatCount'] = info.formats.length;
      result['infoDurationMs'] = info.durationMs;
      result['infoTitleLen'] = info.title.length;
      final resolved = info.resolvedUrl;
      result['infoResolvedHost'] = resolved == null
          ? null
          : Uri.tryParse(resolved)?.host;
      result['infoResolvedLooksHls'] =
          resolved?.toLowerCase().contains('.m3u8') == true;
      final direct = await YtDlpService.directUrl(target);
      result['directHost'] = Uri.tryParse(direct)?.host;
      result['directLooksHls'] = direct.toLowerCase().contains('.m3u8');
      result['formats'] = info.formats
          .map((format) => format.selector)
          .toList();
      await controller.playRemoteUrl(title: info.title, webpageUrl: target);
      await _waitForMediaReady(
        controller,
        timeout: const Duration(seconds: 25),
      );
      await Future<void>.delayed(const Duration(milliseconds: 3500));
      result['playing'] = controller.playing;
      result['loading'] = controller.loading;
      result['positionMs'] = controller.position.inMilliseconds;
      result['durationMs'] = controller.duration.inMilliseconds;
      result['playbackError'] = controller.error;
      result['streamResolved'] = controller.currentRemoteStreamUrl != null;
      result['remoteCurrent'] = controller.current?.path == target;
      result['inLibrary'] = controller.libraryItems.any(
        (item) => item.isRemote && item.path == target,
      );
      await Future<void>.delayed(const Duration(milliseconds: 1800));
      final episodes = controller.remoteEpisodes;
      result['episodeCount'] = episodes.length;
      result['seriesTitleLen'] = controller.remoteSeriesTitle?.length ?? 0;
      result['activeQueueIsEpisodes'] =
          episodes.isNotEmpty &&
          controller.queuedItems.length == episodes.length &&
          controller.activeQueueList == null;
      result['currentEpisodeIsListed'] = episodes.any(
        (episode) => episode.url == controller.currentRemoteSourceUrl,
      );
      if ((Platform.environment['LUMAREEL_WEB_SAME_CLICK'] ?? '') == '1' &&
          episodes.isNotEmpty) {
        final progressDeadline = DateTime.now().add(const Duration(seconds: 8));
        while (DateTime.now().isBefore(progressDeadline) &&
            controller.position.inMilliseconds < 1500) {
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
        var currentEpisode = episodes.first;
        for (final episode in episodes) {
          if (normalizeDownloadUrl(episode.url) ==
              normalizeDownloadUrl(controller.currentRemoteSourceUrl ?? '')) {
            currentEpisode = episode;
            break;
          }
        }
        final clickPosBefore = controller.position.inMilliseconds;
        final clickStreamBefore = controller.currentRemoteStreamUrl;
        await controller.openPath(controller.current!.path);
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        result['sameClickPositionBeforeMs'] = clickPosBefore;
        result['sameClickPositionAfterMs'] = controller.position.inMilliseconds;
        result['sameClickKeptCurrent'] = controller.current?.path == target;
        result['sameClickKeptStream'] =
            controller.currentRemoteStreamUrl == clickStreamBefore;
        result['sameClickStillPlaying'] = controller.playing;
        result['sameClickDidNotRestart'] =
            controller.position.inMilliseconds >= clickPosBefore;
        result['sameClickError'] = controller.error;
        final epPosBefore = controller.position.inMilliseconds;
        final epStreamBefore = controller.currentRemoteStreamUrl;
        await controller.playRemoteEpisode(currentEpisode);
        await Future<void>.delayed(const Duration(milliseconds: 800));
        result['sameEpisodeClickPositionBeforeMs'] = epPosBefore;
        result['sameEpisodeClickPositionAfterMs'] =
            controller.position.inMilliseconds;
        result['sameEpisodeClickKeptStream'] =
            controller.currentRemoteStreamUrl == epStreamBefore;
        result['sameEpisodeClickDidNotRestart'] =
            controller.position.inMilliseconds >= epPosBefore;
        result['sameEpisodeClickStillPlaying'] = controller.playing;
        result['sameEpisodeClickError'] = controller.error;
      }
      if ((Platform.environment['LUMAREEL_WEB_LIBRARY_RETURN'] ?? '') == '1') {
        final progressDeadline = DateTime.now().add(const Duration(seconds: 8));
        while (DateTime.now().isBefore(progressDeadline) &&
            controller.position.inMilliseconds < 1200) {
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
        final returnPosBefore = controller.position.inMilliseconds;
        final returnStreamBefore = controller.currentRemoteStreamUrl;
        final returnRevisionBefore = controller.videoSurfaceRevision;
        final returnPath = controller.current!.path;
        controller.setSection(AppSection.library);
        await Future<void>.delayed(const Duration(milliseconds: 900));
        var sawResolvingAfterReturn = false;
        final resolveWatch = Timer.periodic(const Duration(milliseconds: 20), (
          _,
        ) {
          if (controller.resolvingUrl) sawResolvingAfterReturn = true;
        });
        await controller.openPath(returnPath);
        await Future<void>.delayed(const Duration(milliseconds: 1600));
        resolveWatch.cancel();
        result['libraryReturnPositionBeforeMs'] = returnPosBefore;
        result['libraryReturnPositionAfterMs'] =
            controller.position.inMilliseconds;
        result['libraryReturnSection'] = controller.section.name;
        result['libraryReturnKeptStream'] =
            controller.currentRemoteStreamUrl == returnStreamBefore;
        result['libraryReturnDidNotRestart'] =
            controller.position.inMilliseconds >= returnPosBefore;
        result['libraryReturnNoReopen'] =
            controller.videoSurfaceRevision == returnRevisionBefore;
        result['libraryReturnStillPlaying'] = controller.playing;
        result['libraryReturnError'] = controller.error;
        result['libraryReturnResolveTriggered'] = sawResolvingAfterReturn;
        result['libraryReturnCurrentKept'] = controller.current?.path == target;
        final returnShot =
            (Platform.environment['LUMAREEL_SHOT_PATH_RETURN'] ?? '').trim();
        if (returnShot.isNotEmpty) {
          result['libraryReturnShotSaved'] = await _captureAppScreenshot(
            returnShot,
          );
        }
        controller.setSection(AppSection.library);
        await Future<void>.delayed(const Duration(milliseconds: 700));
        final tabPosBefore = controller.position.inMilliseconds;
        final tabRevBefore = controller.videoSurfaceRevision;
        var sawResolvingAfterTab = false;
        final tabWatch = Timer.periodic(const Duration(milliseconds: 20), (_) {
          if (controller.resolvingUrl) sawResolvingAfterTab = true;
        });
        controller.setSection(AppSection.player);
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        tabWatch.cancel();
        result['tabReturnPositionBeforeMs'] = tabPosBefore;
        result['tabReturnPositionAfterMs'] = controller.position.inMilliseconds;
        result['tabReturnDidNotRestart'] =
            controller.position.inMilliseconds >= tabPosBefore;
        result['tabReturnNoReopen'] =
            controller.videoSurfaceRevision == tabRevBefore;
        result['tabReturnStillPlaying'] = controller.playing;
        result['tabReturnResolveTriggered'] = sawResolvingAfterTab;
        result['tabReturnError'] = controller.error;
        if (returnShot.isNotEmpty) {
          result['tabReturnShotSaved'] = await _captureAppScreenshot(
            returnShot,
          );
        }
      }
      if ((Platform.environment['LUMAREEL_WEB_REFRESH'] ?? '') == '1' &&
          episodes.isNotEmpty) {
        final progressDeadline = DateTime.now().add(const Duration(seconds: 8));
        while (DateTime.now().isBefore(progressDeadline) &&
            controller.position.inMilliseconds < 1200) {
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
        final posBefore = controller.position.inMilliseconds;
        final streamBefore = controller.currentRemoteStreamUrl;
        final refreshed = await controller.refreshCurrentRemote();
        await _waitForMediaReady(
          controller,
          timeout: const Duration(seconds: 25),
        );
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        result['manualRefreshSucceeded'] = refreshed;
        result['manualRefreshCurrentKept'] = controller.current?.path == target;
        result['manualRefreshPlaying'] = controller.playing;
        result['manualRefreshError'] = controller.error;
        result['manualRefreshPositionBeforeMs'] = posBefore;
        result['manualRefreshPositionAfterMs'] =
            controller.position.inMilliseconds;
        result['manualRefreshPositionKept'] =
            controller.position.inMilliseconds >= posBefore;
        result['manualRefreshNotice'] = controller.notice;
        result['manualRefreshEpisodesKept'] =
            controller.remoteEpisodes.length == episodes.length;
        result['manualRefreshStreamChanged'] =
            controller.currentRemoteStreamUrl != streamBefore;
      }
      final shotPath = (Platform.environment['LUMAREEL_SHOT_PATH'] ?? '')
          .trim();
      if (shotPath.isNotEmpty) {
        result['shotSaved'] = await _captureAppScreenshot(shotPath);
      }
      if ((Platform.environment['LUMAREEL_WEB_EPISODES'] ?? '') == '1' &&
          episodes.length > 1) {
        final second = episodes[1];
        await controller.playRemoteEpisode(second);
        await _waitForMediaReady(
          controller,
          timeout: const Duration(seconds: 25),
        );
        await Future<void>.delayed(const Duration(milliseconds: 2600));
        result['episodeSwitchCurrent'] = controller.current?.path == second.url;
        result['episodeSwitchPlaying'] = controller.playing;
        result['episodeSwitchPositionMs'] = controller.position.inMilliseconds;
        result['episodeSwitchError'] = controller.error;
        result['episodeCountAfterSwitch'] = controller.remoteEpisodes.length;
        final shotPath2 = (Platform.environment['LUMAREEL_SHOT_PATH2'] ?? '')
            .trim();
        if (shotPath2.isNotEmpty) {
          result['shot2Saved'] = await _captureAppScreenshot(shotPath2);
        }
      }
      if ((Platform.environment['LUMAREEL_WEB_DOWNLOAD'] ?? '') == '1' &&
          info.formats.isNotEmpty &&
          info.resolvedUrl != null) {
        await controller.pause();
        final format = info.formats.first;
        final task = await controller.enqueueDownload(
          url: target,
          title: info.title,
          formatSelector: format.selector,
          formatLabel: format.label,
          extension: format.ext,
          watchable: !format.requiresFfmpeg,
          resolvedUrl: info.resolvedUrl,
        );
        result['downloadEnqueued'] = task != null;
        if (task != null) {
          final deadline = DateTime.now().add(const Duration(seconds: 150));
          while (DateTime.now().isBefore(deadline) &&
              (task.status == DownloadStatus.queued ||
                  task.status == DownloadStatus.downloading)) {
            await Future<void>.delayed(const Duration(milliseconds: 500));
          }
          result['downloadStatus'] = task.status.name;
          result['downloadError'] = task.error;
          result['downloadProgress'] = task.progress;
          final output = task.outputPath;
          final exists = output != null && await File(output).exists();
          result['downloadOutputExists'] = exists;
          result['downloadOutputBytes'] = exists
              ? await File(output).length()
              : 0;
        }
      }
      await controller.pause();
    }
  } catch (exception) {
    result['error'] = exception.toString();
  }
  await _writeSmokeResult('lumareel_web_smoke.txt', result);
  await controller.quitFromTray();
}

Future<void> _runRemoteSmoke(LumareelController controller, String url) async {
  await Future<void>.delayed(const Duration(seconds: 2));
  final result = <String, Object?>{};
  try {
    if (url.trim().isEmpty) {
      result['error'] = 'no url supplied';
    } else {
      await controller.playRemoteUrl(title: '远程演示视频', webpageUrl: url);
      await _waitForMediaReady(
        controller,
        timeout: const Duration(seconds: 15),
      );
      final remote = controller.current;
      result['currentIsRemote'] = remote?.isRemote == true;
      result['currentPathIsSource'] = remote?.path == url.trim();
      result['remoteSourceUrlMatches'] =
          controller.currentRemoteSourceUrl == url.trim();
      result['streamResolved'] = controller.currentRemoteStreamUrl != null;
      result['durationMs'] = controller.duration.inMilliseconds;
      result['playing'] = controller.playing;
      result['error'] = controller.error;
      result['inLibrary'] = controller.libraryItems.any(
        (item) => item.isRemote && item.path == url.trim(),
      );
      final countBefore = controller.libraryItems
          .where((item) => item.isRemote)
          .length;
      await controller.playRemoteUrl(title: '远程演示视频', webpageUrl: url);
      await Future<void>.delayed(const Duration(milliseconds: 1600));
      result['noDuplicateAfterReplay'] =
          controller.libraryItems.where((item) => item.isRemote).length ==
          countBefore;

      final list = await controller.createVideoList(
        '远程列表',
        description: '远程视频列表',
      );
      await controller.setMediaLists(url.trim(), {list.id});
      VideoList? created;
      for (final candidate in controller.videoLists) {
        if (candidate.id == list.id) created = candidate;
      }
      if (created != null) {
        await controller.playVideoList(created);
        await _waitForMediaReady(
          controller,
          timeout: const Duration(seconds: 15),
        );
        result['remoteListCurrentIsRemote'] =
            controller.current?.isRemote == true &&
            controller.current?.path == url.trim();
        result['remoteListError'] = controller.error;
        result['remoteListDurationMs'] = controller.duration.inMilliseconds;
      } else {
        result['remoteListCurrentIsRemote'] = false;
      }
    }
  } catch (exception) {
    result['error'] = exception.toString();
  }
  await _writeSmokeResult('lumareel_remote_smoke.txt', result);
  await controller.quitFromTray();
}

Future<void> _runUiShot(LumareelController controller, String target) async {
  await Future<void>.delayed(const Duration(seconds: 3));
  final result = <String, Object?>{};
  try {
    await _waitForMediaReady(controller);
    final first = controller.current;
    if (first == null) {
      result['error'] = 'no media opened';
    } else {
      final secondPath = p.join(p.dirname(first.path), 'demo_multi_audio.mp4');
      if (await File(secondPath).exists()) {
        await controller.openPath(secondPath, autoplay: false);
        await Future<void>.delayed(const Duration(milliseconds: 800));
      }
      await controller.pause();
      final current = controller.current ?? first;
      if (target == 'remote-player' || target == 'remote-settings') {
        final url = (Platform.environment['LUMAREEL_REMOTE_URL'] ?? '').trim();
        if (url.isEmpty) {
          result['error'] = 'LUMAREEL_REMOTE_URL missing';
        } else {
          await controller.playRemoteUrl(title: '远程演示视频', webpageUrl: url);
          await Future<void>.delayed(const Duration(milliseconds: 2400));
          if (target == 'remote-player') {
            controller.setSection(AppSection.player);
            await Future<void>.delayed(const Duration(milliseconds: 900));
          } else {
            controller.setSection(AppSection.library);
            await Future<void>.delayed(const Duration(milliseconds: 1800));
            final navContext = _appNavigatorKey.currentContext;
            final remote = controller.current;
            if (navContext != null && remote != null) {
              unawaited(
                showMediaSettingsDialog(navContext, controller, remote),
              );
            }
            await Future<void>.delayed(const Duration(milliseconds: 1400));
          }
        }
      } else if (target == 'library') {
        controller.setSection(AppSection.library);
        await Future<void>.delayed(const Duration(milliseconds: 2800));
      } else if (target == 'media-settings') {
        final media = controller.mediaAtPath(first.path) ?? first;
        await controller.saveSegmentsFor(
          media,
          PlaybackSegments(
            introStartMs: 1000,
            introEndMs: 3000,
            outroStartMs: 12000,
            outroEndMs: 14500,
            skipIntro: true,
            skipOutro: true,
          ),
        );
        await controller.openPath(media.path, autoplay: false);
        await Future<void>.delayed(const Duration(milliseconds: 500));
        controller.setSection(AppSection.library);
        await Future<void>.delayed(const Duration(milliseconds: 1800));
        final navContext = _appNavigatorKey.currentContext;
        if (navContext != null) {
          unawaited(showMediaSettingsDialog(navContext, controller, media));
        }
        await Future<void>.delayed(const Duration(milliseconds: 1400));
      } else if (target == 'cover-picker') {
        controller.setSection(AppSection.library);
        await Future<void>.delayed(const Duration(milliseconds: 1400));
        final navContext = _appNavigatorKey.currentContext;
        if (navContext != null) {
          unawaited(showCoverPickerDialog(navContext, controller, current));
        }
        await Future<void>.delayed(const Duration(milliseconds: 2000));
      } else if (target == 'segments-inline') {
        final media = controller.mediaAtPath(first.path) ?? first;
        await controller.saveSegmentsFor(
          media,
          PlaybackSegments(
            introStartMs: 0,
            introEndMs: 3000,
            outroStartMs: 11000,
            outroEndMs: 0,
            outroDurationMs: 4000,
            skipIntro: true,
            skipOutro: true,
          ),
        );
        await controller.openPath(media.path, autoplay: false);
        await Future<void>.delayed(const Duration(milliseconds: 700));
        controller.setSection(AppSection.player);
        await Future<void>.delayed(const Duration(milliseconds: 700));
        await controller.beginSegmentEditing();
        await Future<void>.delayed(const Duration(milliseconds: 1600));
      } else if (target == 'segments') {
        final media = controller.mediaAtPath(first.path) ?? first;
        final advanced =
            (Platform.environment['LUMAREEL_SEGMENTS_ADVANCED'] ?? '') == '1';
        await controller.saveSegmentsFor(
          media,
          advanced
              ? PlaybackSegments(
                  introStartMs: 1000,
                  introEndMs: 3000,
                  outroStartMs: 12000,
                  outroEndMs: 14500,
                  skipIntro: true,
                  skipOutro: true,
                )
              : PlaybackSegments(
                  introStartMs: 0,
                  introEndMs: 3000,
                  outroStartMs: 11000,
                  outroEndMs: 0,
                  outroDurationMs: 4000,
                  skipIntro: true,
                  skipOutro: true,
                ),
        );
        await controller.openPath(media.path, autoplay: false);
        await Future<void>.delayed(const Duration(milliseconds: 600));
        controller.setSection(AppSection.library);
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        final navContext = _appNavigatorKey.currentContext;
        if (navContext != null) {
          unawaited(
            showSegmentsDialog(
              navContext,
              controller,
              controller.mediaAtPath(media.path) ?? media,
            ),
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 1200));
      } else if (target == 'media-subtitle') {
        controller.setSection(AppSection.library);
        await Future<void>.delayed(const Duration(milliseconds: 1400));
        final navContext = _appNavigatorKey.currentContext;
        if (navContext != null) {
          unawaited(
            showMediaSubtitleDialog(
              navContext,
              controller,
              controller.mediaAtPath(first.path) ?? first,
            ),
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 1400));
      } else if (target == 'player') {
        final list = await controller.createVideoList(
          '演示播放列表',
          description: '封面来自视频实际画面',
        );
        await controller.setMediaLists(first.path, {list.id});
        await controller.setMediaLists(current.path, {list.id});
        VideoList? createdList;
        for (final candidate in controller.videoLists) {
          if (candidate.id == list.id) {
            createdList = candidate;
            break;
          }
        }
        if (createdList != null) {
          await controller.playVideoList(createdList);
          await Future<void>.delayed(const Duration(milliseconds: 1800));
        }
        controller.setSection(AppSection.player);
        await Future<void>.delayed(const Duration(milliseconds: 600));
      } else if (target == 'lists' ||
          target == 'list-detail' ||
          target == 'list-detail-list') {
        final list = await controller.createVideoList(
          '演示播放列表',
          description: '封面来自视频实际画面；可切换卡片 / 列表方式查看',
        );
        await controller.setMediaLists(first.path, {list.id});
        await controller.setMediaLists(current.path, {list.id});
        controller.setSection(AppSection.lists);
        await Future<void>.delayed(const Duration(milliseconds: 1800));
        if (target != 'lists') {
          final navContext = _appNavigatorKey.currentContext;
          if (navContext != null) {
            unawaited(
              showVideoListDetailDialog(
                navContext,
                controller,
                list.id,
                initialCardView: target != 'list-detail-list',
              ),
            );
          }
          await Future<void>.delayed(const Duration(milliseconds: 2000));
        }
      } else if (target == 'downloads') {
        controller.setSection(AppSection.downloads);
        await Future<void>.delayed(const Duration(milliseconds: 1500));
      } else if (target == 'video-info') {
        controller.setSection(AppSection.player);
        await Future<void>.delayed(const Duration(milliseconds: 900));
        final navContext = _appNavigatorKey.currentContext;
        if (navContext != null) {
          unawaited(showVideoInfoDialog(navContext, controller));
        }
        await Future<void>.delayed(const Duration(milliseconds: 1500));
      } else if (target == 'player-queue') {
        controller.setSection(AppSection.player);
        await Future<void>.delayed(const Duration(milliseconds: 1200));
      } else if (target == 'studio') {
        final preselect =
            (Platform.environment['LUMAREEL_STUDIO_PRESELECT'] ?? '').trim();
        if (preselect.isNotEmpty) {
          final chosen = controller.mediaAtPath(preselect);
          if (chosen != null) controller.openStudioForMedia(chosen);
        }
        controller.setSection(AppSection.studio);
        await Future<void>.delayed(const Duration(milliseconds: 1400));
      } else if (target == 'translation-settings') {
        controller.setSection(AppSection.settings);
        await Future<void>.delayed(const Duration(milliseconds: 1600));
      } else if (target == 'playback-settings') {
        controller.setSection(AppSection.settings);
        await Future<void>.delayed(const Duration(milliseconds: 1400));
        final view = WidgetsBinding.instance.platformDispatcher.views.first;
        final logicalSize = view.physicalSize / view.devicePixelRatio;
        const pointer = 993;
        WidgetsBinding.instance.handlePointerEvent(
          const PointerAddedEvent(
            pointer: pointer,
            kind: PointerDeviceKind.mouse,
          ),
        );
        for (var i = 0; i < 3; i++) {
          WidgetsBinding.instance.handlePointerEvent(
            PointerScrollEvent(
              position: Offset(
                logicalSize.width * 0.28,
                logicalSize.height * 0.6,
              ),
              kind: PointerDeviceKind.mouse,
              scrollDelta: const Offset(0, 200),
            ),
          );
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        WidgetsBinding.instance.handlePointerEvent(
          const PointerRemovedEvent(pointer: pointer),
        );
        await Future<void>.delayed(const Duration(milliseconds: 800));
      } else if (target == 'download-settings') {
        controller.setSection(AppSection.settings);
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        final view = WidgetsBinding.instance.platformDispatcher.views.first;
        final logicalSize = view.physicalSize / view.devicePixelRatio;
        const pointer = 991;
        WidgetsBinding.instance.handlePointerEvent(
          const PointerAddedEvent(
            pointer: pointer,
            kind: PointerDeviceKind.mouse,
          ),
        );
        for (var i = 0; i < 7; i++) {
          WidgetsBinding.instance.handlePointerEvent(
            PointerScrollEvent(
              position: Offset(
                logicalSize.width * 0.28,
                logicalSize.height * 0.6,
              ),
              kind: PointerDeviceKind.mouse,
              scrollDelta: const Offset(0, 220),
            ),
          );
          await Future<void>.delayed(const Duration(milliseconds: 90));
        }
        WidgetsBinding.instance.handlePointerEvent(
          const PointerRemovedEvent(pointer: pointer),
        );
        await Future<void>.delayed(const Duration(milliseconds: 800));
      } else if (target == 'tools') {
        await controller.openPath(first.path, autoplay: false);
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        await controller.seekTo(const Duration(milliseconds: 3500));
        await controller.pause();
        controller.setSection(AppSection.player);
        await Future<void>.delayed(const Duration(milliseconds: 700));
        final navContext = _appNavigatorKey.currentContext;
        if (navContext != null) {
          unawaited(showPlayerToolsDialog(navContext, controller));
        }
        await Future<void>.delayed(const Duration(milliseconds: 1400));
      } else if (target == 'player-tools-extras') {
        await controller.openPath(first.path, autoplay: false);
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        await controller.seekTo(const Duration(milliseconds: 3500));
        await controller.pause();
        controller.setSection(AppSection.player);
        await Future<void>.delayed(const Duration(milliseconds: 700));
        final navContext = _appNavigatorKey.currentContext;
        if (navContext != null) {
          unawaited(showPlayerToolsDialog(navContext, controller));
        }
        await Future<void>.delayed(const Duration(milliseconds: 1000));
        final view = WidgetsBinding.instance.platformDispatcher.views.first;
        final logicalSize = view.physicalSize / view.devicePixelRatio;
        const pointer = 994;
        WidgetsBinding.instance.handlePointerEvent(
          const PointerAddedEvent(
            pointer: pointer,
            kind: PointerDeviceKind.mouse,
          ),
        );
        for (var i = 0; i < 2; i++) {
          WidgetsBinding.instance.handlePointerEvent(
            PointerScrollEvent(
              position: Offset(
                logicalSize.width * 0.5,
                logicalSize.height * 0.45,
              ),
              kind: PointerDeviceKind.mouse,
              scrollDelta: const Offset(0, 200),
            ),
          );
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        WidgetsBinding.instance.handlePointerEvent(
          const PointerRemovedEvent(pointer: pointer),
        );
        await Future<void>.delayed(const Duration(milliseconds: 900));
      } else if (target == 'subtitle-dialog') {
        controller.setSection(AppSection.player);
        await Future<void>.delayed(const Duration(milliseconds: 900));
        result['subtitleName'] = controller.subtitleName;
        result['cueCount'] = controller.cues.length;
        result['cueTexts'] = controller.cues
            .take(4)
            .map((cue) => cue.text.replaceAll('\n', ' / '))
            .join(' | ');
        final navContext = _appNavigatorKey.currentContext;
        if (navContext != null) {
          unawaited(showSubtitleDialog(navContext, controller));
        }
        await Future<void>.delayed(const Duration(milliseconds: 1400));
      } else if (target == 'subtitle-profiles') {
        controller.setSection(AppSection.studio);
        await Future<void>.delayed(const Duration(milliseconds: 900));
        result['profileCount'] = controller.subtitleProfiles.length;
        result['profileSelection'] = controller.subtitleProfileId;
        final navContext = _appNavigatorKey.currentContext;
        if (navContext != null) {
          unawaited(
            showSubtitleProfileDialog(
              navContext,
              controller,
              mediaPath: controller.current?.path,
            ),
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 1400));
      } else if (target == 'subtitle-profile-guide') {
        controller.setSection(AppSection.studio);
        await Future<void>.delayed(const Duration(milliseconds: 900));
        final navContext = _appNavigatorKey.currentContext;
        if (navContext != null) {
          unawaited(showSubtitleProfileGuideDialog(navContext, controller));
        }
        await Future<void>.delayed(const Duration(milliseconds: 1400));
      } else if (target == 'subtitle-prompt-edit') {
        controller.setSection(AppSection.studio);
        await Future<void>.delayed(const Duration(milliseconds: 900));
        final navContext = _appNavigatorKey.currentContext;
        if (navContext != null) {
          unawaited(
            showSubtitlePromptEditorDialog(
              navContext,
              controller,
              mediaPath: controller.current?.path,
            ),
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 1400));
      } else if (target == 'video-tone') {
        controller.setSection(AppSection.player);
        await Future<void>.delayed(const Duration(milliseconds: 900));
        final navContext = _appNavigatorKey.currentContext;
        if (navContext != null) {
          unawaited(showVideoToneDialog(navContext, controller));
        }
        await Future<void>.delayed(const Duration(milliseconds: 1400));
      } else if (target == 'chapters') {
        final shotMedia = (Platform.environment['LUMAREEL_SHOT_MEDIA'] ?? '')
            .trim();
        if (shotMedia.isNotEmpty) {
          await controller.openPath(shotMedia, autoplay: false);
          await Future<void>.delayed(const Duration(milliseconds: 1400));
        }
        controller.setSection(AppSection.player);
        await Future<void>.delayed(const Duration(milliseconds: 600));
        await controller.refreshCurrentChapters();
        result['chapterCount'] = controller.chapters.length;
        result['chapterTitles'] = controller.chapters
            .map((chapter) => chapter.displayTitle)
            .join(' | ');
        final navContext = _appNavigatorKey.currentContext;
        if (navContext != null) {
          unawaited(showChaptersDialog(navContext, controller));
        }
        await Future<void>.delayed(const Duration(milliseconds: 1500));
      } else if (target == 'speed') {
        controller.setSection(AppSection.player);
        await Future<void>.delayed(const Duration(milliseconds: 900));
        final navContext = _appNavigatorKey.currentContext;
        if (navContext != null) {
          unawaited(showSpeedDialog(navContext, controller));
        }
        await Future<void>.delayed(const Duration(milliseconds: 1400));
      } else if (target == 'diagnostics') {
        controller.setSection(AppSection.player);
        await Future<void>.delayed(const Duration(milliseconds: 900));
        final navContext = _appNavigatorKey.currentContext;
        if (navContext != null) {
          unawaited(showPlaybackDiagnosticsDialog(navContext, controller));
        }
        await Future<void>.delayed(const Duration(milliseconds: 1800));
      } else if (target == 'library-series') {
        controller.setSection(AppSection.library);
        await Future<void>.delayed(const Duration(milliseconds: 900));
        final navContext = _appNavigatorKey.currentContext;
        if (navContext != null) {
          final groups = <String, List<MediaItem>>{};
          final titles = <String, String>{};
          for (final item in controller.libraryItems) {
            String? key;
            String? groupTitle;
            if (item.seriesId != null) {
              final series = controller.seriesForId(item.seriesId);
              if (series != null) {
                key = 'series:${series.id}';
                groupTitle = series.title.trim();
              }
            }
            if (key == null) {
              final parts = parseEpisodeTitle(item.title);
              if (parts != null) {
                key = 'title:${parts.seriesTitle}';
                groupTitle = parts.seriesTitle;
              }
            }
            if (key == null || groupTitle == null) continue;
            groups.putIfAbsent(key, () => []).add(item);
            titles[key] = groupTitle;
          }
          String? firstGroup;
          for (final entry in groups.entries) {
            if (entry.value.length > 1) {
              firstGroup = entry.key;
              break;
            }
          }
          if (firstGroup != null) {
            result['seriesGroupEpisodeCount'] = groups[firstGroup]!.length;
            unawaited(
              showLibrarySeriesDialog(
                navContext,
                controller,
                title: titles[firstGroup]!,
                episodes: groups[firstGroup]!,
              ),
            );
            await Future<void>.delayed(const Duration(milliseconds: 1500));
          } else {
            result['error'] = 'no grouped series';
          }
        }
      } else if (target == 'resolver-guide') {
        controller.setSection(AppSection.settings);
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        final navContext = _appNavigatorKey.currentContext;
        if (navContext != null) {
          unawaited(showResolverGuideDialog(navContext));
        }
        await Future<void>.delayed(const Duration(milliseconds: 1700));
      } else if (target == 'web-resolvers') {
        controller.setSection(AppSection.settings);
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        final navContext = _appNavigatorKey.currentContext;
        if (navContext != null) {
          unawaited(showWebResolverDialog(navContext, controller));
        }
        await Future<void>.delayed(const Duration(milliseconds: 1800));
      } else {
        result['error'] = 'unknown shot target: $target';
      }
      final shotPath = (Platform.environment['LUMAREEL_SHOT_PATH'] ?? '')
          .trim();
      if (shotPath.isNotEmpty) {
        result['shotSaved'] = await _captureAppScreenshot(shotPath);
      }
      result['target'] = target;
    }
  } catch (exception) {
    result['error'] = exception.toString();
  }
  await _writeSmokeResult('lumareel_ui_shot.txt', result);
  await controller.quitFromTray();
}

Future<void> _runToolsSmoke(LumareelController controller) async {
  await Future<void>.delayed(const Duration(seconds: 3));
  final result = <String, Object?>{};
  Directory? tools;
  final backup = File(
    p.join(Directory.systemTemp.path, 'lumareel-ggml-tiny-backup.bin'),
  );
  File? model;
  var hadModel = false;
  try {
    tools = await YtDlpService.appToolsDirectory();
    model = File(p.join(tools.path, 'ggml-tiny.bin'));
    hadModel = await model.exists();
    final modelBefore = await ToolManager.snapshot('whisperModel');
    final ffmpegBefore = await ToolManager.snapshot('ffmpeg');
    final ytDlpBefore = await ToolManager.snapshot('ytDlp');
    final whisperCliBefore = await ToolManager.snapshot('whisperCli');
    result['modelInstalledBefore'] = modelBefore.installed;
    result['ffmpegInstalled'] = ffmpegBefore.installed;
    result['ffmpegSizeMB'] = (ffmpegBefore.sizeBytes / (1024 * 1024)).round();
    result['ytDlpInstalled'] = ytDlpBefore.installed;
    result['whisperCliInstalled'] = whisperCliBefore.installed;
    result['knownModelHashMatches'] =
        hadModel &&
        (await ToolManager.sha256File(model)) ==
            ToolManager.whisperTinyModelSha256;
    if (hadModel) {
      if (await backup.exists()) await backup.delete();
      await model.copy(backup.path);
      await model.delete();
    }
    result['installedAfterDelete'] = (await ToolManager.snapshot(
      'whisperModel',
    )).installed;
    await controller.installTool('whisperModel');
    result['jobRunningAfterInstall'] = controller.toolJobRunning;
    result['jobError'] = controller.toolJobError;
    result['jobMessage'] = controller.toolJobMessage;
    final modelAfter = await ToolManager.snapshot('whisperModel');
    result['installedAfterInstall'] = modelAfter.installed;
    result['sizeMBAfter'] = (modelAfter.sizeBytes / (1024 * 1024)).round();
    if (await model.exists()) {
      result['modelHashMatchesAfter'] =
          (await ToolManager.sha256File(model)) ==
          ToolManager.whisperTinyModelSha256;
    }
  } catch (exception) {
    result['error'] = exception.toString();
  } finally {
    try {
      if (hadModel && model != null && !(await model.exists())) {
        await backup.copy(model.path);
      }
      if (await backup.exists()) await backup.delete();
    } catch (_) {}
  }
  final lines = result.entries
      .map((entry) => '${entry.key}=${entry.value}')
      .join('\n');
  try {
    await File('${Directory.systemTemp.path}/lumareel_tools_smoke.txt')
        .writeAsString('$lines\n');
  } catch (_) {}
  await controller.quitFromTray();
}
