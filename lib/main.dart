// window_manager's 0.5-compatible API is still the simplest stable path for a
// custom frameless Windows/macOS title bar. It is isolated to this file and
// app_shell.dart and can be migrated to the nativeapi API later.
// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:window_manager/legacy.dart' as wm;

import 'app_controller.dart';
import 'services/ytdlp_service.dart';
import 'services/secret_store.dart';
import 'services/tool_manager.dart';
import 'theme.dart';
import 'ui/app_shell.dart';

/// Root capture boundary used by `--loop-edit-shot` to verify the inline A-B
/// editor without touching the user's mouse or foreground window.
final GlobalKey _appScreenshotKey = GlobalKey();

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await wm.windowManager.ensureInitialized();

  final controller = LumareelController();
  await controller.init();

  // Allow opening a file from the command line / Windows "Open with".
  final input = args
      .where((arg) => !arg.startsWith('-'))
      .where((arg) => File(arg).existsSync())
      .toList();
  if (input.isNotEmpty) {
    await controller.openPath(
      input.first,
      autoplay: !args.contains('--record-clip'),
    );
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
  if (args.contains('--loop-edit-shot')) {
    unawaited(_runLoopEditShot(controller));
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

  final app = LumareelApp(controller: controller);
  runApp(
    args.contains('--loop-edit-shot')
        ? RepaintBoundary(key: _appScreenshotKey, child: app)
        : app,
  );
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
      result['positionBeforeCommitInside'] =
          controller.position.inMilliseconds;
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
      result['positionAfterCommitOutside'] =
          controller.position.inMilliseconds;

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
  final output = Platform.environment['LUMAREEL_SHOT_PATH'] ??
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
      await File('${Directory.systemTemp.path}/lumareel_loop_edit_shot_error.txt')
          .writeAsString('boundary=${boundary.runtimeType}\n');
    }
  } catch (exception) {
    try {
      await File('${Directory.systemTemp.path}/lumareel_loop_edit_shot_error.txt')
          .writeAsString('$exception\n');
    } catch (_) {}
  }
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
