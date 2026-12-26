// window_manager's 0.5-compatible API is still the simplest stable path for a
// custom frameless Windows/macOS title bar. It is isolated to this file and
// app_shell.dart and can be migrated to the nativeapi API later.
// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:window_manager/legacy.dart' as wm;

import 'app_controller.dart';
import 'theme.dart';
import 'ui/app_shell.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await wm.windowManager.ensureInitialized();

  final controller = LumareelController();
  await controller.init();

  // Allow opening a file from the command line / Windows "Open with".
  final input = args.where((arg) => !arg.startsWith('-')).where((arg) => File(arg).existsSync()).toList();
  if (input.isNotEmpty) {
    await controller.openPath(input.first, autoplay: true);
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
      await wm.windowManager.setAsFrameless();
      await wm.windowManager.setBackgroundColor(LColors.window);
      await wm.windowManager.show();
      await wm.windowManager.focus();
    }),
  );

  runApp(LumareelApp(controller: controller));
}
