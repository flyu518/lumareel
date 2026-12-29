// ignore_for_file: deprecated_member_use

import 'dart:async';

import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../services/video_tone.dart';
import '../theme.dart';
import 'widgets.dart';

/// Five-axis picture tone dialog backed by libmpv's native video equalizer.
/// Changes are previewed live; cancel restores the saved effective tone.
Future<void> showVideoToneDialog(
  BuildContext context,
  LumareelController controller, {
  bool globalOnly = false,
}) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) =>
        _VideoToneDialog(controller: controller, globalOnly: globalOnly),
  );
}

class _VideoToneDialog extends StatefulWidget {
  const _VideoToneDialog({required this.controller, required this.globalOnly});

  final LumareelController controller;
  final bool globalOnly;

  @override
  State<_VideoToneDialog> createState() => _VideoToneDialogState();
}

class _VideoToneDialogState extends State<_VideoToneDialog> {
  late bool _global;
  late VideoToneSettings _settings;
  Timer? _previewTimer;
  bool _saving = false;

  LumareelController get controller => widget.controller;
  bool get _canChooseScope => !widget.globalOnly && controller.current != null;

  @override
  void initState() {
    super.initState();
    _global = widget.globalOnly || controller.current == null;
    _settings = _global
        ? controller.videoToneGlobal
        : controller.activeVideoTone;
  }

  @override
  void dispose() {
    _previewTimer?.cancel();
    super.dispose();
  }

  void _preview(VideoToneSettings next) {
    _settings = next.normalized();
    _previewTimer?.cancel();
    _previewTimer = Timer(const Duration(milliseconds: 45), () {
      unawaited(controller.previewVideoTone(_settings));
    });
  }

  void _selectScope(bool global) {
    if (_global == global || !_canChooseScope) return;
    _previewTimer?.cancel();
    setState(() {
      _global = global;
      _settings = global
          ? controller.videoToneGlobal
          : controller.activeVideoTone;
    });
    unawaited(controller.previewVideoTone(_settings));
  }

  void _applyPreset(VideoTonePreset preset) {
    setState(() {
      _settings = preset.settings;
    });
    _previewTimer?.cancel();
    unawaited(controller.previewVideoTone(_settings));
  }

  Future<void> _cancel() async {
    _previewTimer?.cancel();
    if (!mounted) return;
    Navigator.of(context).pop();
    await controller.applyCurrentVideoTone();
  }

  Future<void> _save() async {
    if (_saving) return;
    _previewTimer?.cancel();
    setState(() => _saving = true);
    await controller.saveVideoTone(_settings, global: _global);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _resetOriginal() async {
    if (_saving) return;
    _previewTimer?.cancel();
    setState(() {
      _saving = true;
      _settings = VideoToneSettings.neutral;
    });
    await controller.saveVideoTone(VideoToneSettings.neutral, global: _global);
    if (mounted) Navigator.of(context).pop();
  }

  String _valueLabel(int value) => value > 0 ? '+$value' : '$value';

  Widget _sliderRow({
    required String label,
    required int value,
    required ValueChanged<int> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          SizedBox(
            width: 62,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12.5, color: LColors.text),
            ),
          ),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                activeTrackColor: LColors.accent,
                inactiveTrackColor: LColors.line,
                thumbColor: LColors.accent,
              ),
              child: Slider(
                value: value.toDouble(),
                min: -100,
                max: 100,
                divisions: 100,
                onChanged: _saving ? null : (raw) => onChanged(raw.round()),
              ),
            ),
          ),
          SizedBox(
            width: 42,
            child: Text(
              _valueLabel(value),
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 11.5,
                color: LColors.muted,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final presetId = videoTonePresetIdFor(_settings);
    final media = controller.current;
    final scopeLabel = _global ? '全局默认' : '此视频';
    final note = _global
        ? '全局影调会应用于没有单独影调的视频；此视频已有设置时仍以视频设置为准。'
        : (controller.currentVideoHasToneOverride
              ? '此视频已有独立影调；取消或未单独设置时跟随全局。'
              : '正在为此视频设置独立影调；取消或未设置时跟随全局。');
    return Dialog(
      backgroundColor: LColors.panel,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: LColors.line),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 600,
          maxHeight: (MediaQuery.sizeOf(context).height - 72)
              .clamp(420.0, 760.0)
              .toDouble(),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.gradient_rounded,
                    size: 19,
                    color: LColors.accent,
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    '影调（画面）',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: 8),
                  LTag(
                    label: _settings.isNeutral ? '原片' : scopeLabel,
                    color: _settings.isNeutral ? LColors.muted : LColors.accent,
                    dot: true,
                  ),
                  const Spacer(),
                  MiniIconButton(
                    icon: Icons.close_rounded,
                    tooltip: '取消并恢复已保存的影调',
                    onTap: _saving ? null : _cancel,
                  ),
                ],
              ),
              const SizedBox(height: 5),
              const Text(
                '使用 libmpv 原生 5 轴调节（亮度 / 对比度 / 饱和度 / Gamma / 色相），实时预览，不改动原视频文件或硬件解码路径。',
                style: TextStyle(
                  fontSize: 11.5,
                  color: LColors.muted2,
                  height: 1.5,
                ),
              ),
              if (_canChooseScope) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Text(
                      '应用范围',
                      style: TextStyle(fontSize: 12, color: LColors.muted),
                    ),
                    const SizedBox(width: 8),
                    LButton(
                      key: const ValueKey('tone-scope-video'),
                      label: '此视频',
                      height: 28,
                      kind: _global ? LButtonKind.quiet : LButtonKind.primary,
                      onTap: _saving ? null : () => _selectScope(false),
                    ),
                    const SizedBox(width: 5),
                    LButton(
                      key: const ValueKey('tone-scope-global'),
                      label: '全局默认',
                      height: 28,
                      kind: _global ? LButtonKind.primary : LButtonKind.quiet,
                      onTap: _saving ? null : () => _selectScope(true),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        media == null ? '' : media.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          color: LColors.muted2,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 9),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final preset in videoTonePresets)
                    LButton(
                      key: ValueKey('tone-preset-${preset.id}'),
                      label: preset.label,
                      height: 28,
                      kind: preset.id == presetId
                          ? LButtonKind.primary
                          : LButtonKind.quiet,
                      tooltip: preset.id == 'original'
                          ? '全部轴归零，恢复原片观感'
                          : '应用自研五轴预设（可继续微调）',
                      onTap: _saving ? null : () => _applyPreset(preset),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _sliderRow(
                        label: '亮度',
                        value: _settings.brightness,
                        onChanged: (value) =>
                            _preview(_settings.copyWith(brightness: value)),
                      ),
                      _sliderRow(
                        label: '对比度',
                        value: _settings.contrast,
                        onChanged: (value) =>
                            _preview(_settings.copyWith(contrast: value)),
                      ),
                      _sliderRow(
                        label: '饱和度',
                        value: _settings.saturation,
                        onChanged: (value) =>
                            _preview(_settings.copyWith(saturation: value)),
                      ),
                      _sliderRow(
                        label: 'Gamma',
                        value: _settings.gamma,
                        onChanged: (value) =>
                            _preview(_settings.copyWith(gamma: value)),
                      ),
                      _sliderRow(
                        label: '色相',
                        value: _settings.hue,
                        onChanged: (value) =>
                            _preview(_settings.copyWith(hue: value)),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$note 当前范围：$scopeLabel。调节仅作用于本机播放画面；截图/录制是否包含影调取决于 mpv 输出路径，本轮未单独验证。',
                        style: const TextStyle(
                          fontSize: 10.8,
                          color: LColors.muted2,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  LButton(
                    key: const ValueKey('tone-reset'),
                    label: '还原原片',
                    icon: Icons.restart_alt_rounded,
                    height: 30,
                    kind: LButtonKind.quiet,
                    tooltip: '将$scopeLabel 的全部轴归零并保存',
                    onTap: _saving ? null : _resetOriginal,
                  ),
                  const Spacer(),
                  LButton(
                    label: '取消',
                    height: 30,
                    kind: LButtonKind.quiet,
                    onTap: _saving ? null : _cancel,
                  ),
                  const SizedBox(width: 7),
                  LButton(
                    key: const ValueKey('tone-save'),
                    label: _saving ? '保存中…' : '保存并应用',
                    icon: Icons.check_rounded,
                    height: 30,
                    kind: LButtonKind.primary,
                    onTap: _saving ? null : _save,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
