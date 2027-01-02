// ignore_for_file: deprecated_member_use

import 'dart:async';

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/legacy.dart' as wm;

import '../app_controller.dart';
import '../services/playback_shortcuts.dart';
import '../services/sleep_timer.dart';
import '../theme.dart';
import 'dialogs.dart';
import 'downloads_page.dart';
import 'library_page.dart';
import 'lists_page.dart';
import 'media_cover.dart';
import 'player_page.dart';
import 'player_tools.dart';
import 'quick_open.dart';
import 'bookmarks_dialog.dart';
import 'settings_page.dart';
import 'studio_page.dart';
import 'url_resolve_flow.dart';
import 'widgets.dart';
import 'window_drag_region.dart';

/// Space toggles playback in the main player, minimal fullscreen and mini
/// window. Skip it while a text field / IME composition owns the keyboard, or
/// while editing something that the space key should keep (menu open, inline
/// editing, subtitle/LUT text field), so typing never pauses the video and
/// buttons/sliders keep their normal behaviour.
bool _spaceShouldTogglePlayback(
  LumareelController controller,
  BuildContext context,
) {
  var editingText = false;
  final primary = FocusManager.instance.primaryFocus;
  if (primary != null) {
    final focusContext = primary.context;
    if (focusContext != null) {
      editingText =
          focusContext.widget is EditableText ||
          focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
    }
  }
  // An open/active modal is handled at the AppShell route level. Don't steal
  // Space while any dialog/menu route is on top (PlayQuickOpen, tools, etc).
  final route = ModalRoute.of(context);
  return PlaybackShortcutGuard(
    hasMedia: controller.current != null && controller.hasMedia,
    loopEditing: controller.loopEditing,
    segmentEditing: controller.segmentEditing,
    editingText: editingText,
    hasActiveModal: route != null && !route.isCurrent,
  ).allowsSpaceToggle;
}

VoidCallback? _spaceToggleBinding(
  LumareelController controller,
  BuildContext context,
) {
  return () {
    if (!_spaceShouldTogglePlayback(controller, context)) return;
    unawaited(controller.togglePlay());
  };
}

class LumareelApp extends StatelessWidget {
  const LumareelApp({super.key, required this.controller, this.navigatorKey});

  final LumareelController controller;
  final GlobalKey<NavigatorState>? navigatorKey;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navigatorKey,
      title: 'Lumareel',
      debugShowCheckedModeBanner: false,
      theme: lumareelTheme(),
      home: AppShell(controller: controller),
    );
  }
}

class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.controller});

  final LumareelController controller;

  Future<void> _closeApp() async {
    if (await controller.handleCloseRequest()) return;
    await controller.shutdown();
    await wm.windowManager.close();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (controller.miniMode) {
          return CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): () =>
                  controller.setMiniMode(false),
              const SingleActivator(LogicalKeyboardKey.keyP): () =>
                  controller.setMiniMode(false),
              const SingleActivator(
                LogicalKeyboardKey.space,
                includeRepeats: false,
              ): () =>
                  _spaceToggleBinding(controller, context)?.call(),
              const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                  controller.seekBy(-10),
              const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                  controller.seekBy(10),
              const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                  controller.adjustVolumeByStep(1),
              const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                  controller.adjustVolumeByStep(-1),
              const SingleActivator(LogicalKeyboardKey.keyR): () =>
                  controller.recording
                  ? controller.stopRecording()
                  : controller.startRecording(),
              const SingleActivator(LogicalKeyboardKey.keyS): () =>
                  controller.takeScreenshot(),
              const SingleActivator(LogicalKeyboardKey.keyM): () =>
                  controller.addBookmark(),
              const SingleActivator(LogicalKeyboardKey.comma): () =>
                  controller.stepFrame(-1),
              const SingleActivator(LogicalKeyboardKey.period): () =>
                  controller.stepFrame(1),
              const SingleActivator(LogicalKeyboardKey.pageUp): () =>
                  controller.playPreviousInQueue(),
              const SingleActivator(LogicalKeyboardKey.pageDown): () =>
                  controller.playNextInQueue(),
              const SingleActivator(
                LogicalKeyboardKey.enter,
                includeRepeats: false,
              ): () =>
                  MiniPlayerPageState.revealControls(),
            },
            child: Focus(
              autofocus: true,
              child: Scaffold(
                backgroundColor: Colors.black,
                body: Stack(
                  children: [
                    Positioned(
                      left: 0,
                      top: 0,
                      child: _WindowMoveListener(controller: controller),
                    ),
                    Positioned.fill(
                      child: ValueListenableBuilder<int>(
                        valueListenable: controller.playheadTick,
                        builder: (_, _, _) =>
                            MiniPlayerPage(controller: controller),
                      ),
                    ),
                    if (controller.isRecordingActive)
                      Positioned(
                        top: 40,
                        left: 10,
                        child: _RecordingIndicator(controller: controller),
                      ),
                    if (controller.sleepActive)
                      Positioned(
                        top: 40,
                        right: 10,
                        child: _SleepIndicator(controller: controller),
                      ),
                  ],
                ),
              ),
            ),
          );
        }
        if (controller.minimalMode) {
          return CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): () =>
                  controller.toggleMinimalMode(),
              const SingleActivator(LogicalKeyboardKey.keyB): () =>
                  controller.toggleMinimalMode(),
              const SingleActivator(
                LogicalKeyboardKey.space,
                includeRepeats: false,
              ): () =>
                  _spaceToggleBinding(controller, context)?.call(),
              const SingleActivator(
                LogicalKeyboardKey.enter,
                includeRepeats: false,
              ): () =>
                  _MinimalPlaybackViewState.reveal(),
              const SingleActivator(
                LogicalKeyboardKey.numpadEnter,
                includeRepeats: false,
              ): () =>
                  _MinimalPlaybackViewState.reveal(),
              const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                  controller.seekBy(-10),
              const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                  controller.seekBy(10),
              const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                  controller.adjustVolumeByStep(1),
              const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                  controller.adjustVolumeByStep(-1),
              const SingleActivator(LogicalKeyboardKey.keyR): () =>
                  controller.recording
                  ? controller.stopRecording()
                  : controller.startRecording(),
              const SingleActivator(LogicalKeyboardKey.keyS): () =>
                  controller.takeScreenshot(),
              const SingleActivator(LogicalKeyboardKey.keyM): () =>
                  controller.addBookmark(),
              const SingleActivator(LogicalKeyboardKey.comma): () =>
                  controller.stepFrame(-1),
              const SingleActivator(LogicalKeyboardKey.period): () =>
                  controller.stepFrame(1),
              const SingleActivator(LogicalKeyboardKey.bracketLeft): () =>
                  controller.adjustSubtitleDelay(-100),
              const SingleActivator(LogicalKeyboardKey.bracketRight): () =>
                  controller.adjustSubtitleDelay(100),
              const SingleActivator(LogicalKeyboardKey.keyT): () =>
                  showPlayerToolsDialog(context, controller),
              const SingleActivator(LogicalKeyboardKey.keyK): () =>
                  showBookmarksDialog(context, controller),
              const SingleActivator(LogicalKeyboardKey.keyP): () =>
                  controller.setMiniMode(true),
              const SingleActivator(LogicalKeyboardKey.keyL): () =>
                  showSeriesForCurrent(context, controller),
              const SingleActivator(LogicalKeyboardKey.f5): () =>
                  controller.reloadCurrentMedia(),
              const SingleActivator(LogicalKeyboardKey.pageUp): () =>
                  controller.playPreviousInQueue(),
              const SingleActivator(LogicalKeyboardKey.pageDown): () =>
                  controller.playNextInQueue(),
              const SingleActivator(
                LogicalKeyboardKey.keyO,
                control: true,
              ): () =>
                  controller.openFilePicker(),
              const SingleActivator(LogicalKeyboardKey.keyO, meta: true): () =>
                  controller.openFilePicker(),
            },
            child: Focus(
              autofocus: true,
              child: Scaffold(
                backgroundColor: Colors.black,
                body: _MinimalPlaybackView(controller: controller),
              ),
            ),
          );
        }
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(
              LogicalKeyboardKey.space,
              control: true,
              shift: true,
            ): () =>
                showQuickOpenDialog(context, controller),
            const SingleActivator(
              LogicalKeyboardKey.space,
              meta: true,
              shift: true,
            ): () =>
                showQuickOpenDialog(context, controller),
            const SingleActivator(LogicalKeyboardKey.keyO, control: true): () =>
                controller.openFilePicker(),
            const SingleActivator(LogicalKeyboardKey.keyO, meta: true): () =>
                controller.openFilePicker(),
            const SingleActivator(
              LogicalKeyboardKey.space,
              includeRepeats: false,
            ): () =>
                _spaceToggleBinding(controller, context)?.call(),
            if (controller.section == AppSection.player &&
                controller.current != null) ...{
              const SingleActivator(LogicalKeyboardKey.keyR): () =>
                  controller.recording
                  ? controller.stopRecording()
                  : controller.startRecording(),
              const SingleActivator(LogicalKeyboardKey.keyS): () =>
                  controller.takeScreenshot(),
              const SingleActivator(LogicalKeyboardKey.keyM): () =>
                  controller.addBookmark(),
              const SingleActivator(LogicalKeyboardKey.comma): () =>
                  controller.stepFrame(-1),
              const SingleActivator(LogicalKeyboardKey.period): () =>
                  controller.stepFrame(1),
              const SingleActivator(LogicalKeyboardKey.bracketLeft): () =>
                  controller.adjustSubtitleDelay(-100),
              const SingleActivator(LogicalKeyboardKey.bracketRight): () =>
                  controller.adjustSubtitleDelay(100),
              const SingleActivator(LogicalKeyboardKey.keyT): () =>
                  showPlayerToolsDialog(context, controller),
              const SingleActivator(LogicalKeyboardKey.keyK): () =>
                  showBookmarksDialog(context, controller),
              const SingleActivator(LogicalKeyboardKey.keyP): () =>
                  controller.setMiniMode(true),
              const SingleActivator(LogicalKeyboardKey.keyB): () =>
                  controller.setMinimalMode(true),
              const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                  controller.seekBy(-10),
              const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                  controller.seekBy(10),
              const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                  controller.adjustVolumeByStep(1),
              const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                  controller.adjustVolumeByStep(-1),
              const SingleActivator(LogicalKeyboardKey.keyL): () =>
                  showSeriesForCurrent(context, controller),
              const SingleActivator(LogicalKeyboardKey.pageUp): () =>
                  controller.playPreviousInQueue(),
              const SingleActivator(LogicalKeyboardKey.pageDown): () =>
                  controller.playNextInQueue(),
              const SingleActivator(LogicalKeyboardKey.f5): () =>
                  controller.reloadCurrentMedia(),
            },
          },
          child: Focus(
            autofocus: true,
            child: Scaffold(
              backgroundColor: LColors.bg,
              body: Stack(
                children: [
                  Positioned(
                    left: 0,
                    top: 0,
                    child: _WindowMoveListener(controller: controller),
                  ),
                  Positioned.fill(
                    child: ColoredBox(
                      color: LColors.window,
                      child: Column(
                        children: [
                          _TitleBar(
                            onClose: _closeApp,
                            onQuickOpen: () =>
                                showQuickOpenDialog(context, controller),
                            controller: controller,
                          ),
                          if (controller.resolvingUrl)
                            _UrlResolveBar(
                              label: controller.resolvingUrlLabel ?? '正在解析链接…',
                            ),
                          Expanded(
                            child: Row(
                              children: [
                                _Sidebar(controller: controller),
                                Expanded(
                                  child: ColoredBox(
                                    color: LColors.bg,
                                    child: Column(
                                      children: [
                                        if (controller.section !=
                                            AppSection.player)
                                          ValueListenableBuilder<int>(
                                            valueListenable:
                                                controller.playheadTick,
                                            builder: (_, _, _) => _PageHeader(
                                              controller: controller,
                                            ),
                                          ),
                                        Expanded(
                                          child: Padding(
                                            padding: EdgeInsets.fromLTRB(
                                              24,
                                              controller.section ==
                                                      AppSection.player
                                                  ? 14
                                                  : 0,
                                              24,
                                              18,
                                            ),
                                            child: _SectionBody(
                                              controller: controller,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (controller.clipboardUrl != null)
                    Positioned(
                      right: 20,
                      bottom: 20,
                      child: _ClipboardSuggestionCard(
                        controller: controller,
                        url: controller.clipboardUrl!,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Fullscreen/minimal playback view with auto-hiding chrome. Moving the mouse
/// shows the bottom controls and exit button again, casting shows the pointer;
/// after a few seconds of stillness the chrome and pointer hide, also when the
/// pointer stays over the top/bottom controls on a single display. A held
/// mouse button keeps both visible until released. Recording/sleep indicators
/// stay visible while active.
class _MinimalPlaybackView extends StatefulWidget {
  const _MinimalPlaybackView({required this.controller});

  final LumareelController controller;

  @override
  State<_MinimalPlaybackView> createState() => _MinimalPlaybackViewState();
}

class _MinimalPlaybackViewState extends State<_MinimalPlaybackView> {
  static _MinimalPlaybackViewState? _mountedState;

  static void reveal() {
    _mountedState?._showChrome();
  }

  final ValueNotifier<bool> _chromeVisible = ValueNotifier<bool>(true);
  Timer? _hideTimer;
  bool _pointerDown = false;
  Timer? _guideTimer;
  bool _guideVisible = false;
  bool _guideOpened = false;

  @override
  void initState() {
    super.initState();
    _mountedState = this;
    _scheduleHide(const Duration(seconds: 3));
    _scheduleGuide();
  }

  @override
  void dispose() {
    if (identical(_mountedState, this)) _mountedState = null;
    _hideTimer?.cancel();
    _guideTimer?.cancel();
    _chromeVisible.dispose();
    super.dispose();
  }

  void _scheduleGuide() {
    if (!widget.controller.shouldShowMinimalModeGuide) return;
    _guideTimer?.cancel();
    _guideTimer = Timer(const Duration(milliseconds: 650), () {
      if (!mounted || _guideOpened) return;
      _guideOpened = true;
      setState(() => _guideVisible = true);
      _guideTimer = Timer(const Duration(seconds: 8), () {
        if (mounted) unawaited(widget.controller.dismissMinimalModeGuide());
      });
    });
  }

  Future<void> _dismissGuide() async {
    _guideTimer?.cancel();
    if (_guideVisible && mounted) setState(() => _guideVisible = false);
    await widget.controller.dismissMinimalModeGuide();
  }

  void _showChrome() {
    _hideTimer?.cancel();
    if (!_chromeVisible.value) _chromeVisible.value = true;
    _scheduleHide();
    if (_guideVisible) _dismissGuide();
  }

  void _scheduleHide([Duration delay = const Duration(milliseconds: 2800)]) {
    _hideTimer?.cancel();
    if (_pointerDown) return;
    _hideTimer = Timer(delay, () {
      if (!mounted || _pointerDown) return;
      if (_chromeVisible.value) _chromeVisible.value = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return LayoutBuilder(
      builder: (context, constraints) {
        return ValueListenableBuilder<bool>(
          valueListenable: _chromeVisible,
          builder: (context, visible, child) => MouseRegion(
            cursor: visible ? MouseCursor.defer : SystemMouseCursors.none,
            onEnter: (_) => _showChrome(),
            onHover: (_) => _showChrome(),
            onExit: (_) {
              _pointerDown = false;
              _scheduleHide(const Duration(milliseconds: 420));
            },
            child: child,
          ),
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) {
              _pointerDown = true;
              _showChrome();
            },
            onPointerMove: (_) => _showChrome(),
            onPointerSignal: (event) {
              if (event is PointerScrollEvent && event.scrollDelta.dy != 0) {
                _showChrome();
              }
            },
            onPointerUp: (_) {
              _pointerDown = false;
              _scheduleHide();
            },
            onPointerCancel: (_) {
              _pointerDown = false;
              _scheduleHide();
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned(
                  left: 0,
                  top: 0,
                  child: _WindowMoveListener(controller: controller),
                ),
                Positioned.fill(
                  child: ValueListenableBuilder<int>(
                    valueListenable: controller.playheadTick,
                    builder: (_, _, _) => PlayerPage(
                      controller: controller,
                      minimal: true,
                      chromeVisible: _chromeVisible,
                    ),
                  ),
                ),
                if (controller.sleepActive || controller.isRecordingActive)
                  Positioned(
                    top: 16,
                    left: 18,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: const Color(0x990A0C10),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: LColors.line),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (controller.sleepActive) ...[
                            _SleepIndicator(controller: controller),
                            if (controller.isRecordingActive)
                              const SizedBox(width: 8),
                          ],
                          if (controller.isRecordingActive)
                            _RecordingIndicator(controller: controller),
                        ],
                      ),
                    ),
                  ),
                if (controller.currentDownloadTask != null)
                  Positioned(
                    top: 16,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: ValueListenableBuilder<bool>(
                        valueListenable: _chromeVisible,
                        builder: (context, visible, child) => IgnorePointer(
                          ignoring: !visible,
                          child: AnimatedOpacity(
                            opacity: visible ? 1 : 0,
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeOut,
                            child: child,
                          ),
                        ),
                        child: WatchDownloadChip(
                          task: controller.currentDownloadTask!,
                          duration: controller.duration,
                          followingRemote: controller.current?.isRemote == true,
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  top: 16,
                  right: 18,
                  child: ValueListenableBuilder<bool>(
                    valueListenable: _chromeVisible,
                    builder: (context, visible, _) => IgnorePointer(
                      ignoring: !visible,
                      child: AnimatedOpacity(
                        opacity: visible ? 1 : 0,
                        duration: const Duration(milliseconds: 180),
                        curve: Curves.easeOut,
                        child: Container(
                          decoration: BoxDecoration(
                            color: const Color(0x990A0C10),
                            shape: BoxShape.circle,
                            border: Border.all(color: LColors.line),
                          ),
                          child: MiniIconButton(
                            icon: Icons.close_rounded,
                            tooltip: '退出极简全屏 · Esc',
                            size: 36,
                            iconSize: 18,
                            color: const Color(0xE6FFFFFF),
                            onTap: () =>
                                unawaited(controller.toggleMinimalMode()),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 18,
                  top: 16,
                  child: IgnorePointer(
                    ignoring: !_guideVisible,
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 180),
                      opacity: _guideVisible ? 1 : 0,
                      child: Container(
                        key: const ValueKey('minimal-shortcut-guide'),
                        constraints: const BoxConstraints(maxWidth: 420),
                        padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
                        decoration: BoxDecoration(
                          color: const Color(0xE6101216),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: LColors.lineStrong),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.mouse_outlined,
                              size: 17,
                              color: LColors.accent,
                            ),
                            SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                '静止约 3 秒后自动隐藏控件与光标，移动鼠标或按 Enter 重新显示。Space 播放 / 暂停 · PageUp / PageDown 上 / 下一集 · Esc 退出全屏',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  height: 1.5,
                                  color: LColors.text,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _TitleBar extends StatelessWidget {
  const _TitleBar({
    required this.onClose,
    required this.onQuickOpen,
    required this.controller,
  });

  final Future<void> Function() onClose;
  final VoidCallback onQuickOpen;
  final LumareelController controller;

  Future<void> _toggleMaximize() async {
    final isMaximized = await wm.windowManager.isMaximized();
    if (isMaximized) {
      await wm.windowManager.unmaximize();
    } else {
      await wm.windowManager.maximize();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 46,
      decoration: const BoxDecoration(
        color: LColors.window,
        border: Border(bottom: BorderSide(color: LColors.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: WindowDragRegion(
              controller: controller,
              onDoubleTap: () => unawaited(_toggleMaximize()),
              child: Row(
                children: [
                  const SizedBox(width: 14),
                  const LumareelMark(size: 28, radius: 9),
                  const SizedBox(width: 9),
                  const Text(
                    'Lumareel',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(width: 6),
                  const Text(
                    '桌面播放器',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.2,
                      color: LColors.muted,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: LColors.line),
                    ),
                    child: const Text(
                      '预览版',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 1.2,
                        color: LColors.muted2,
                      ),
                    ),
                  ),
                  const Spacer(),
                ],
              ),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(width: 6),
              if (controller.sleepActive) ...[
                _SleepIndicator(controller: controller),
                const SizedBox(width: 8),
              ],
              if (controller.isRecordingActive) ...[
                _RecordingIndicator(controller: controller),
                const SizedBox(width: 8),
              ],
              _QuickOpenButton(onTap: onQuickOpen),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 10),
                child: _LocalStatus(),
              ),
              const SizedBox(width: 4),
            ],
          ),
          _WindowButton(
            icon: Icons.remove_rounded,
            tooltip: '最小化',
            onTap: () => controller.minimizeWindow(),
          ),
          _WindowButton(
            icon: Icons.crop_square_rounded,
            tooltip: '最大化 / 还原',
            iconSize: 13,
            onTap: _toggleMaximize,
          ),
          _WindowButton(
            icon: Icons.close_rounded,
            tooltip: '关闭',
            iconSize: 17,
            isClose: true,
            onTap: onClose,
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}

/// Persistent bar shown below the title bar while a pasted URL is resolving,
/// so the user can always tell whether parsing is still running regardless of
/// which page or dialog is open.
class _UrlResolveBar extends StatelessWidget {
  const _UrlResolveBar({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 36,
      width: double.infinity,
      decoration: const BoxDecoration(
        color: LColors.accentSoft,
        border: Border(bottom: BorderSide(color: LColors.line)),
      ),
      child: Stack(
        children: [
          Row(
            children: [
              const SizedBox(width: 16),
              const SizedBox(
                width: 13,
                height: 13,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: LColors.accent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: LColors.text,
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(left: 12, right: 16),
                child: Text(
                  '解析完成后弹窗提示 · 当前播放不受影响',
                  style: TextStyle(fontSize: 11, color: LColors.muted2),
                ),
              ),
            ],
          ),
          const Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: LinearProgressIndicator(
              minHeight: 2,
              color: LColors.accent,
              backgroundColor: Colors.transparent,
            ),
          ),
        ],
      ),
    );
  }
}

class _SleepIndicator extends StatelessWidget {
  const _SleepIndicator({required this.controller});

  final LumareelController controller;

  @override
  Widget build(BuildContext context) {
    final label = controller.sleepAtEnd
        ? '播完暂停'
        : '睡眠 ${formatSleepRemaining(controller.sleepRemaining ?? Duration.zero)}';
    return Tooltip(
      message: '点击取消睡眠定时',
      child: Material(
        color: const Color(0xFF101722),
        borderRadius: BorderRadius.circular(9),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: SystemMouseCursors.click,
          onTap: controller.cancelSleepTimer,
          child: Container(
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 9),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: const Color(0x3391C0F2)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.bedtime_outlined,
                  size: 13,
                  color: LColors.blue,
                ),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFD6E4F6),
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RecordingIndicator extends StatelessWidget {
  const _RecordingIndicator({required this.controller});

  final LumareelController controller;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: controller.playheadTick,
      builder: (context, _, _) {
        final busy = controller.recordingBusy;
        final elapsed = controller.recordingElapsed;
        String two(int value) => value.toString().padLeft(2, '0');
        final clock =
            '${two(elapsed.inMinutes)}:${two(elapsed.inSeconds % 60)}';
        return Container(
          height: 28,
          padding: const EdgeInsets.only(left: 9, right: 4),
          decoration: BoxDecoration(
            color: const Color(0xFF22110F),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: const Color(0xFFDE958C).withValues(alpha: 0.38),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy)
                const SizedBox(
                  width: 11,
                  height: 11,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Color(0xFFD8D1B8),
                  ),
                )
              else
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE37F76),
                    shape: BoxShape.circle,
                    boxShadow: const [
                      BoxShadow(color: Color(0x99E37F76), blurRadius: 6),
                    ],
                  ),
                ),
              const SizedBox(width: 6),
              Text(
                busy ? '保存录制…' : 'REC $clock',
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFFF2CDC7),
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              if (!busy) ...[
                const SizedBox(width: 7),
                Material(
                  color: const Color(0x33DE958C),
                  borderRadius: BorderRadius.circular(6),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    mouseCursor: SystemMouseCursors.click,
                    onTap: () => controller.stopRecording(),
                    child: Container(
                      height: 20,
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                      alignment: Alignment.center,
                      child: const Text(
                        '停止',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFFF6DAD5),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _QuickOpenButton extends StatelessWidget {
  const _QuickOpenButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '快速打开链接 · Ctrl+Shift+Space',
      child: Material(
        color: const Color(0x0DFFFFFF),
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: SystemMouseCursors.click,
          onTap: onTap,
          hoverColor: const Color(0x14FFFFFF),
          child: Container(
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: LColors.line),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.link_rounded, size: 14, color: LColors.accent),
                SizedBox(width: 5),
                Text(
                  '快速打开',
                  style: TextStyle(fontSize: 12, color: LColors.text),
                ),
                SizedBox(width: 6),
                Text(
                  'Ctrl+Shift+Space',
                  style: TextStyle(fontSize: 10.5, color: LColors.muted2),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ClipboardSuggestionCard extends StatelessWidget {
  const _ClipboardSuggestionCard({required this.controller, required this.url});

  final LumareelController controller;
  final String url;

  void _resolve(BuildContext context) {
    final hostContext = Navigator.of(context).context;
    final target = controller.takeClipboardSuggestion();
    if (target == null) return;
    unawaited(resolveUrlForPlayback(hostContext, controller, target));
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 376,
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 11),
      decoration: BoxDecoration(
        color: const Color(0xF516181B),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: LColors.accent.withValues(alpha: 0.24)),
        boxShadow: const [
          BoxShadow(
            color: Color(0xB3000000),
            blurRadius: 36,
            offset: Offset(0, 14),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: LColors.accentSoft,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color: LColors.accent.withValues(alpha: 0.16),
                  ),
                ),
                child: const Icon(
                  Icons.link_rounded,
                  size: 16,
                  color: LColors.accent,
                ),
              ),
              const SizedBox(width: 9),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '检测到视频链接',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.1,
                        color: LColors.accent,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      '复制后可一键解析，播放或导入剧集',
                      style: TextStyle(fontSize: 11.5, color: LColors.muted2),
                    ),
                  ],
                ),
              ),
              MiniIconButton(
                icon: Icons.close_rounded,
                tooltip: '忽略',
                onTap: controller.dismissClipboardSuggestion,
                size: 26,
                iconSize: 15,
              ),
            ],
          ),
          const SizedBox(height: 9),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
            decoration: BoxDecoration(
              color: const Color(0x990A0C10),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: LColors.line),
            ),
            child: Text(
              url,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11.5,
                color: LColors.muted,
                fontFamily: 'monospace',
              ),
            ),
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              const Expanded(
                child: Text(
                  '仅本机识别，不会保存剪贴板内容',
                  style: TextStyle(fontSize: 11, color: LColors.muted2),
                ),
              ),
              LButton(
                label: '忽略',
                height: 30,
                kind: LButtonKind.quiet,
                onTap: controller.dismissClipboardSuggestion,
              ),
              const SizedBox(width: 5),
              LButton(
                label: '解析链接',
                icon: Icons.search_rounded,
                height: 30,
                kind: LButtonKind.primary,
                onTap: () => _resolve(context),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LocalStatus extends StatelessWidget {
  const _LocalStatus();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '本地播放模式，不代表云端或全部本地工具已就绪',
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _PulseDot(),
          SizedBox(width: 7),
          Text('本地播放模式', style: TextStyle(fontSize: 12, color: LColors.muted)),
        ],
      ),
    );
  }
}

class _PulseDot extends StatelessWidget {
  const _PulseDot();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 6,
      height: 6,
      decoration: BoxDecoration(
        color: LColors.accent,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: LColors.accent.withValues(alpha: 0.65),
            blurRadius: 7,
            spreadRadius: 1,
          ),
        ],
      ),
    );
  }
}

class _WindowButton extends StatelessWidget {
  const _WindowButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.iconSize = 16,
    this.isClose = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final double iconSize;
  final bool isClose;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 1),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(7),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            mouseCursor: SystemMouseCursors.click,
            onTap: onTap,
            hoverColor: isClose
                ? const Color(0xB3C73A32)
                : const Color(0x16FFFFFF),
            child: SizedBox(
              width: 36,
              height: 30,
              child: Icon(icon, size: iconSize, color: const Color(0xD9FFFFFF)),
            ),
          ),
        ),
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.controller});

  final LumareelController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Container(
      width: 222,
      decoration: const BoxDecoration(
        color: LColors.sidebar,
        border: Border(right: BorderSide(color: LColors.line)),
      ),
      padding: const EdgeInsets.fromLTRB(13, 15, 13, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(8, 2, 8, 9),
            child: Text(
              '工作区',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.8,
                color: LColors.muted2,
              ),
            ),
          ),
          _NavItem(
            icon: Icons.play_circle_outline_rounded,
            label: '正在播放',
            active: c.section == AppSection.player,
            onTap: () => c.setSection(AppSection.player),
          ),
          _NavItem(
            icon: Icons.grid_view_rounded,
            label: '媒体库',
            active: c.section == AppSection.library,
            badge: c.libraryItems.isEmpty ? null : '${c.libraryItems.length}',
            onTap: () => c.setSection(AppSection.library),
          ),
          _NavItem(
            icon: Icons.format_list_bulleted_rounded,
            label: '视频列表',
            active: c.section == AppSection.lists,
            onTap: () => c.setSection(AppSection.lists),
          ),
          _NavItem(
            icon: Icons.download_rounded,
            label: '下载',
            active: c.section == AppSection.downloads,
            onTap: () => c.setSection(AppSection.downloads),
          ),
          _NavItem(
            icon: Icons.auto_awesome_rounded,
            label: '字幕工坊',
            active: c.section == AppSection.studio,
            onTap: () => c.setSection(AppSection.studio),
          ),
          const SizedBox(height: 13),
          ValueListenableBuilder<int>(
            valueListenable: c.playheadTick,
            builder: (_, _, _) => _NowPlayingCard(controller: c),
          ),
          const Spacer(),
          const Divider(height: 1, color: LColors.line),
          const SizedBox(height: 7),
          _NavItem(
            icon: Icons.tune_rounded,
            label: '设置',
            active: c.section == AppSection.settings,
            onTap: () => c.setSection(AppSection.settings),
          ),
          const SizedBox(height: 2),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    this.badge,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: active ? const Color(0x14FFFFFF) : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: SystemMouseCursors.click,
          onTap: onTap,
          hoverColor: const Color(0x0DFFFFFF),
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: active ? const Color(0x1FFFFFFF) : Colors.transparent,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 3,
                  height: 18,
                  decoration: BoxDecoration(
                    color: active ? LColors.accent : Colors.transparent,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                const SizedBox(width: 7),
                Icon(
                  icon,
                  size: 18,
                  color: active ? LColors.text : LColors.muted,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                      color: active ? LColors.text : const Color(0xFFCDD1D5),
                    ),
                  ),
                ),
                if (badge != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0x14FFFFFF),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      badge!,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: LColors.muted,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NowPlayingCard extends StatelessWidget {
  const _NowPlayingCard({required this.controller});

  final LumareelController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final media = c.current;
    return Material(
      color: LColors.panel,
      borderRadius: BorderRadius.circular(13),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        onTap: media == null
            ? c.openFilePicker
            : () => c.setSection(AppSection.player),
        hoverColor: const Color(0x0FFFFFFF),
        child: Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: LColors.line),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 42,
                  height: 42,
                  child: media == null
                      ? const ColoredBox(
                          color: Color(0xFF14161A),
                          child: Icon(
                            Icons.play_arrow_rounded,
                            color: LColors.muted2,
                            size: 20,
                          ),
                        )
                      : media.isRemote || media.transient
                      ? const LumareelPoster(variant: 0)
                      : MediaCover(
                          controller: controller,
                          item: media,
                          fallbackVariant: 0,
                        ),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      '当前播放',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.1,
                        color: LColors.muted2,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      media?.title ?? '未在播放',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      media == null
                          ? '点击打开本地视频'
                          : '${formatClock(c.position)} / ${formatClock(c.duration)}${c.hasSubtitles ? ' · 字幕' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: LColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionMeta {
  const _SectionMeta({
    required this.eyebrow,
    required this.title,
    required this.description,
    this.secondary,
    this.primary,
  });

  final String eyebrow;
  final String title;
  final String description;
  final _HeaderAction? secondary;
  final _HeaderAction? primary;
}

class _HeaderAction {
  const _HeaderAction({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
}

class _PageHeader extends StatelessWidget {
  const _PageHeader({required this.controller});

  final LumareelController controller;

  _SectionMeta _meta(BuildContext context) {
    final c = controller;
    switch (c.section) {
      case AppSection.player:
        final media = c.current;
        final desc = media == null
            ? '打开本地视频，字幕和进度会自动记住。'
            : '${media.title} · ${formatClock(c.position)} / ${formatClock(c.duration)} · ${c.subtitlesEnabled ? (c.hasSubtitles ? '字幕已加载' : '未加载字幕') : '字幕已隐藏'}';
        return _SectionMeta(eyebrow: '正在播放', title: '正在播放', description: desc);
      case AppSection.library:
        return _SectionMeta(
          eyebrow: '我的媒体',
          title: '媒体库',
          description: '本地视频与字幕 · 进度会自动保存',
          secondary: c.hasMedia
              ? _HeaderAction(
                  label: '回到播放',
                  icon: Icons.play_arrow_rounded,
                  onTap: () => c.setSection(AppSection.player),
                )
              : null,
          primary: _HeaderAction(
            label: '打开本地视频',
            icon: Icons.folder_open_rounded,
            onTap: c.openFilePicker,
          ),
        );
      case AppSection.lists:
        return _SectionMeta(
          eyebrow: '列表与剧集',
          title: '视频列表与剧集',
          description:
              '视频列表 ${c.videoLists.length} 个 · 剧集 ${c.allSeries.length} 部 · 一个视频可属于多个列表',
          secondary: _HeaderAction(
            label: '导入列表',
            icon: Icons.file_upload_outlined,
            onTap: c.importVideoList,
          ),
          primary: _HeaderAction(
            label: '新建视频列表',
            icon: Icons.add_rounded,
            onTap: () => showCreateVideoListDialog(context, c),
          ),
        );
      case AppSection.downloads:
        return _SectionMeta(
          eyebrow: '下载管理',
          title: '下载',
          description: '粘贴视频链接 → 解析格式 → 加入下载队列；文件保存到「下载 / Lumareel」',
          secondary: _HeaderAction(
            label: '打开下载文件夹',
            icon: Icons.folder_open_rounded,
            onTap: c.openDownloadsFolder,
          ),
          primary: _HeaderAction(
            label: '回到播放',
            icon: Icons.play_arrow_rounded,
            onTap: () => c.setSection(AppSection.player),
          ),
        );
      case AppSection.studio:
        return _SectionMeta(
          eyebrow: '字幕工坊',
          title: '字幕工坊',
          description: '异步识别、整段翻译与原文 / 译文 / 双语 SRT 导出',
          secondary: _HeaderAction(
            label: '回到播放',
            icon: Icons.play_arrow_rounded,
            onTap: () => c.setSection(AppSection.player),
          ),
        );
      case AppSection.settings:
        return _SectionMeta(
          eyebrow: '偏好设置',
          title: '设置',
          description: '本地优先、云端边界与后续的组件管理',
          secondary: _HeaderAction(
            label: '回到播放',
            icon: Icons.play_arrow_rounded,
            onTap: () => c.setSection(AppSection.player),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = _meta(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 13, 24, 13),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  meta.eyebrow,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.7,
                    color: LColors.accent,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  meta.title,
                  style: const TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.6,
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  meta.description,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12.5, color: LColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          if (meta.secondary != null)
            LButton(
              label: meta.secondary!.label,
              icon: meta.secondary!.icon,
              onTap: meta.secondary!.onTap,
            ),
          if (meta.secondary != null && meta.primary != null)
            const SizedBox(width: 8),
          if (meta.primary != null)
            LButton(
              label: meta.primary!.label,
              icon: meta.primary!.icon,
              kind: LButtonKind.primary,
              onTap: meta.primary!.onTap,
            ),
        ],
      ),
    );
  }
}

class _SectionBody extends StatelessWidget {
  const _SectionBody({required this.controller});

  final LumareelController controller;

  @override
  Widget build(BuildContext context) {
    switch (controller.section) {
      case AppSection.player:
        return ValueListenableBuilder<int>(
          valueListenable: controller.playheadTick,
          builder: (_, _, _) => PlayerPage(controller: controller),
        );
      case AppSection.library:
        return LibraryPage(controller: controller);
      case AppSection.lists:
        return ListsPage(controller: controller);
      case AppSection.settings:
        return SettingsPage(controller: controller);
      case AppSection.studio:
        return StudioPage(controller: controller);
      case AppSection.downloads:
        return DownloadsPage(controller: controller);
    }
  }
}

/// Keeps controller drag suppression alive while the native window move loop
/// is running, then refreshes the UI when movement stops.
class _WindowMoveListener extends StatefulWidget {
  const _WindowMoveListener({required this.controller});

  final LumareelController controller;

  @override
  State<_WindowMoveListener> createState() => _WindowMoveListenerState();
}

class _WindowMoveListenerState extends State<_WindowMoveListener>
    with wm.WindowListener {
  @override
  void initState() {
    super.initState();
    wm.windowManager.addListener(this);
  }

  @override
  void dispose() {
    wm.windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowMove() {
    widget.controller.noteWindowMove();
    widget.controller.noteWindowGeometryChanged();
  }

  @override
  void onWindowMoved() {
    widget.controller.noteWindowMove();
    widget.controller.noteWindowGeometryChanged();
  }

  @override
  void onWindowResize() => widget.controller.noteWindowGeometryChanged();

  @override
  void onWindowResized() => widget.controller.noteWindowGeometryChanged();

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
