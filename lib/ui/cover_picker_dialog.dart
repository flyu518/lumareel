// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../models/media_item.dart';
import '../services/media_cover.dart';
import '../theme.dart';
import 'widgets.dart';

/// Lets the user choose any frame of a local video as its cover. The default
/// (no custom timestamp) is the middle frame.
Future<void> showCoverPickerDialog(
  BuildContext context,
  LumareelController controller,
  MediaItem media,
) async {
  if (media.isRemote) {
    controller.showNotice('在线播放的临时视频请先下载，再设置封面');
    return;
  }
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => Dialog(
      backgroundColor: LColors.panel,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: LColors.line),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: _CoverPickerForm(
            controller: controller,
            media: media,
            onClose: () => Navigator.of(dialogContext).pop(),
          ),
        ),
      ),
    ),
  );
}

class _CoverPickerForm extends StatefulWidget {
  const _CoverPickerForm({
    required this.controller,
    required this.media,
    required this.onClose,
  });

  final LumareelController controller;
  final MediaItem media;
  final VoidCallback onClose;

  @override
  State<_CoverPickerForm> createState() => _CoverPickerFormState();
}

class _CoverPickerFormState extends State<_CoverPickerForm> {
  late double _ms;
  late int _totalMs;
  bool _useDefault = true;
  bool _loading = true;
  bool _saving = false;
  String? _previewPath;
  String? _error;
  Timer? _debounce;
  int _token = 0;

  @override
  void initState() {
    super.initState();
    _totalMs = widget.media.durationMs;
    _useDefault = widget.media.coverMs == null;
    _ms = widget.media.coverMs?.toDouble() ??
        (_totalMs > 0 ? _totalMs / 2 : 0);
    _bootstrap();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    if (_totalMs <= 0) {
      final probed = await MediaCoverService.probeDurationMs(widget.media.path);
      if (mounted && probed != null && probed > 0) {
        setState(() {
          _totalMs = probed;
          widget.media.durationMs = probed;
          if (widget.media.coverMs == null) _ms = probed / 2;
        });
      }
    }
    if (!mounted) return;
    await _loadPreview(immediate: true);
  }

  Future<void> _loadPreview({bool immediate = false}) async {
    _debounce?.cancel();
    final token = ++_token;
    if (mounted) setState(() => _loading = true);
    Future<void> run() async {
      final path = await widget.controller.coverPreviewFor(
        widget.media,
        _ms.round(),
      );
      if (!mounted || token != _token) return;
      setState(() {
        _previewPath = path;
        _loading = false;
        _error = path == null ? '无法生成这一帧的预览，请确认 ffmpeg 可用' : null;
      });
    }

    if (immediate) {
      await run();
    } else {
      _debounce = Timer(const Duration(milliseconds: 140), () {
        unawaited(run());
      });
    }
  }

  void _onSlider(double value) {
    setState(() {
      _ms = value;
      _useDefault = false;
      _error = null;
    });
    unawaited(_loadPreview());
  }

  void _useCurrentFrame() {
    final c = widget.controller;
    if (c.current?.path != widget.media.path) return;
    setState(() {
      _ms = c.position.inMilliseconds
          .clamp(0, _totalMs > 0 ? _totalMs : c.position.inMilliseconds)
          .toDouble();
      _useDefault = false;
      _error = null;
    });
    unawaited(_loadPreview(immediate: true));
  }

  void _restoreDefault() {
    setState(() {
      _useDefault = true;
      _ms = _totalMs > 0 ? _totalMs / 2 : 0;
      _error = null;
    });
    unawaited(_loadPreview(immediate: true));
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    await widget.controller.setMediaCover(
      widget.media,
      _useDefault ? null : _ms.round(),
    );
    if (mounted) widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final canUseCurrent = c.current?.path == widget.media.path;
    final maxMs = _totalMs > 0 ? _totalMs.toDouble() : 1.0;
    final sliderValue = _ms.clamp(0.0, maxMs).toDouble();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '视频封面',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.4,
                      color: LColors.accent,
                    ),
                  ),
                  const SizedBox(height: 5),
                  const Text(
                    '选择封面帧',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    widget.media.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5, color: LColors.muted),
                  ),
                ],
              ),
            ),
            MiniIconButton(
              icon: Icons.close_rounded,
              tooltip: '关闭',
              onTap: widget.onClose,
              size: 28,
              iconSize: 17,
            ),
          ],
        ),
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: ColoredBox(
              color: const Color(0xFF0B0D10),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (_previewPath != null)
                    Image.file(
                      File(_previewPath!),
                      key: ValueKey(_previewPath),
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                      errorBuilder: (_, _, _) => const Center(
                        child: Icon(
                          Icons.hide_image_outlined,
                          color: LColors.muted2,
                          size: 34,
                        ),
                      ),
                    ),
                  if (_loading)
                    const Center(
                      child: SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: LColors.accent,
                        ),
                      ),
                    ),
                  if (!_loading && _previewPath == null)
                    const Center(
                      child: Icon(
                        Icons.hide_image_outlined,
                        color: LColors.muted2,
                        size: 34,
                      ),
                    ),
                  Positioned(
                    left: 10,
                    top: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xB30A0C10),
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(color: LColors.line),
                      ),
                      child: Text(
                        _useDefault
                            ? '默认 · 中间帧 ${formatClockTenths(_ms.round())}'
                            : '封面帧 ${formatClockTenths(_ms.round())}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFFE8E2D0),
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Text(
              formatClock(Duration(milliseconds: _ms.round())),
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  activeTrackColor: LColors.accent,
                  inactiveTrackColor: const Color(0x33FFFFFF),
                  thumbColor: LColors.accent,
                  overlayColor: LColors.accent.withValues(alpha: 0.14),
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 7,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 15,
                  ),
                ),
                child: Slider(
                  value: sliderValue,
                  min: 0,
                  max: maxMs,
                  onChanged: _totalMs > 0 ? _onSlider : null,
                ),
              ),
            ),
            Text(
              formatClock(Duration(milliseconds: _totalMs)),
              style: const TextStyle(
                fontSize: 12,
                color: LColors.muted,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              _error!,
              style: const TextStyle(fontSize: 11.5, color: LColors.danger),
            ),
          ),
        const SizedBox(height: 6),
        const Text(
          '默认使用视频中间帧。拖动滑块逐帧浏览，或使用当前播放画面；保存后媒体库、视频列表和播放页都会使用这张封面。',
          style: TextStyle(fontSize: 11.5, color: LColors.muted2, height: 1.5),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            LButton(
              label: '默认中间帧',
              icon: Icons.center_focus_strong_rounded,
              height: 32,
              kind: _useDefault ? LButtonKind.primary : LButtonKind.ghost,
              onTap: _totalMs > 0 ? _restoreDefault : null,
            ),
            const SizedBox(width: 6),
            LButton(
              label: '使用当前画面',
              icon: Icons.my_location_rounded,
              height: 32,
              tooltip: canUseCurrent ? '使用播放器当前播放位置' : '只有正在播放该视频时可用',
              onTap: canUseCurrent ? _useCurrentFrame : null,
            ),
            const Spacer(),
            LButton(
              label: '取消',
              height: 32,
              kind: LButtonKind.quiet,
              onTap: _saving ? null : widget.onClose,
            ),
            const SizedBox(width: 6),
            LButton(
              key: const ValueKey('cover-picker-save'),
              label: _saving ? '保存中…' : '保存封面',
              icon: Icons.check_rounded,
              height: 32,
              kind: LButtonKind.primary,
              onTap: _saving ? null : _save,
            ),
          ],
        ),
      ],
    );
  }
}
