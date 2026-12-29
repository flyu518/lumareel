// ignore_for_file: deprecated_member_use

import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../app_controller.dart';
import '../services/video_tone.dart';
import '../theme.dart';
import 'draggable_dialog.dart';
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
  bool _comparing = false;
  String? _error;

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
    if (_comparing) {
      _comparing = false;
      unawaited(controller.previewVideoTone(_settings));
    }
    super.dispose();
  }

  void _toggleCompare() {
    if (_saving) return;
    if (_comparing) {
      _endCompare();
      return;
    }
    if (_settings.isNeutral) return;
    _previewTimer?.cancel();
    setState(() => _comparing = true);
    unawaited(controller.previewVideoTone(VideoToneSettings.neutral));
  }

  void _endCompare() {
    if (!_comparing) return;
    setState(() => _comparing = false);
    unawaited(controller.previewVideoTone(_settings));
  }

  void _preview(VideoToneSettings next) {
    if (_comparing) {
      _comparing = false;
      setState(() {});
    }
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
      _comparing = false;
      _settings = global
          ? controller.videoToneGlobal
          : controller.activeVideoTone;
    });
    unawaited(controller.previewVideoTone(_settings));
  }

  void _applyPreset(VideoTonePreset preset) {
    setState(() {
      _comparing = false;
      _settings = preset.settings.copyWith(
        lutPath: _settings.lutPath,
        lutStrength: _settings.lutStrength,
      );
    });
    _previewTimer?.cancel();
    unawaited(controller.previewVideoTone(_settings));
  }

  Future<void> _importLut() async {
    if (_saving) return;
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(label: '3D LUT (.cube)', extensions: ['cube']),
        ],
        confirmButtonText: '选择 LUT',
      );
      if (file == null) return;
      final stored = await controller.importVideoToneLut(file.path);
      if (!mounted) return;
      setState(() {
        _error = null;
        _comparing = false;
        _settings = _settings.copyWith(
          lutPath: stored,
          lutStrength: _settings.lutStrength <= 0 ? 100 : _settings.lutStrength,
        );
      });
      _previewTimer?.cancel();
      unawaited(controller.previewVideoTone(_settings));
    } catch (exception) {
      if (mounted) {
        setState(() => _error = '导入 LUT 失败：$exception');
      }
    }
  }

  void _removeLut() {
    if (_saving) return;
    setState(() {
      _error = null;
      _comparing = false;
      _settings = _settings.copyWith(lutPath: '');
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
    setState(() {
      _saving = true;
      _comparing = false;
    });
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
    return DraggableDialog(
      backgroundColor: LColors.panel,
      insetPadding: const EdgeInsets.all(24),
      dismissOnTapOutside: false,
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
                  if (controller.currentVideoIsHdr) ...[
                    const SizedBox(width: 6),
                    const LTag(label: 'HDR', color: LColors.amber, dot: true),
                  ],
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
                videoToneRealtimeFiltersEnabled
                    ? '5 个主轴走 libmpv 原生；色温 / 高光 / 阴影 / 锐化与 LUT 通过自建 lavfi 滤镜链叠加（可能影响硬解/性能）。实时预览，不改动原视频文件。'
                    : '当前仅启用 libmpv 原生 5 轴（亮度 / 对比度 / 饱和度 / Gamma / 色相）；实时滤镜与 LUT 因兼容性暂时停用。实时预览，不改动原视频文件。',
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
              if (controller.currentVideoIsHdr) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: LColors.amber.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: LColors.amber.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Text(
                    controller.videoToneHdrGuard
                        ? (_global
                              ? '检测到 HDR 视频，HDR 保护已开启：全局影调不会自动应用；请切到「此视频」显式保存覆盖。'
                              : '检测到 HDR 视频，HDR 保护已开启：此视频独立影调将显式应用；建议先切到原片对比。')
                        : '检测到 HDR 视频，HDR 保护已关闭：全局/视频影调会直接应用，请自行评估亮度与色彩。',
                    style: const TextStyle(
                      fontSize: 11,
                      color: LColors.amber,
                      height: 1.45,
                    ),
                  ),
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
                          : '应用自研影调预设（可继续微调；保留当前 LUT）',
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
                      if (videoToneRealtimeFiltersEnabled) ...[
                        _sliderRow(
                          label: '色温',
                          value: _settings.temperature,
                          onChanged: (value) =>
                              _preview(_settings.copyWith(temperature: value)),
                        ),
                        _sliderRow(
                          label: '高光',
                          value: _settings.highlights,
                          onChanged: (value) =>
                              _preview(_settings.copyWith(highlights: value)),
                        ),
                        _sliderRow(
                          label: '阴影',
                          value: _settings.shadows,
                          onChanged: (value) =>
                              _preview(_settings.copyWith(shadows: value)),
                        ),
                        _sliderRow(
                          label: '锐化',
                          value: _settings.sharpness,
                          onChanged: (value) =>
                              _preview(_settings.copyWith(sharpness: value)),
                        ),
                        const Divider(height: 18, color: LColors.line),
                        Row(
                          children: [
                            const Icon(
                              Icons.auto_awesome_motion_rounded,
                              size: 15,
                              color: LColors.muted,
                            ),
                            const SizedBox(width: 6),
                            const Text(
                              '3D LUT（.cube）',
                              style: TextStyle(
                                fontSize: 12,
                                color: LColors.text,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _settings.lutPath.trim().isEmpty
                                    ? '未使用（仅使用上方滑块与预设）'
                                    : p.basename(_settings.lutPath),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: LColors.muted2,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            LButton(
                              key: const ValueKey('tone-lut-import'),
                              label: _settings.lutPath.trim().isEmpty
                                  ? '导入 LUT…'
                                  : '更换 LUT…',
                              height: 26,
                              kind: LButtonKind.quiet,
                              onTap: _saving ? null : _importLut,
                            ),
                            if (_settings.lutPath.trim().isNotEmpty) ...[
                              const SizedBox(width: 4),
                              LButton(
                                key: const ValueKey('tone-lut-remove'),
                                label: '移除',
                                height: 26,
                                kind: LButtonKind.quiet,
                                onTap: _saving ? null : _removeLut,
                              ),
                            ],
                          ],
                        ),
                        if (_settings.lutPath.trim().isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Row(
                              children: [
                                const SizedBox(
                                  width: 62,
                                  child: Text(
                                    'LUT 强度',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: LColors.text,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      trackHeight: 3,
                                      thumbShape: const RoundSliderThumbShape(
                                        enabledThumbRadius: 6,
                                      ),
                                      overlayShape:
                                          const RoundSliderOverlayShape(
                                            overlayRadius: 12,
                                          ),
                                      activeTrackColor: LColors.accent,
                                      inactiveTrackColor: LColors.line,
                                      thumbColor: LColors.accent,
                                    ),
                                    child: Slider(
                                      value: _settings.lutStrength
                                          .toDouble()
                                          .clamp(0, 100),
                                      min: 0,
                                      max: 100,
                                      divisions: 100,
                                      onChanged: _saving
                                          ? null
                                          : (raw) => _preview(
                                              _settings.copyWith(
                                                lutStrength: raw.round(),
                                              ),
                                            ),
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  width: 42,
                                  child: Text(
                                    '${_settings.lutStrength}%',
                                    textAlign: TextAlign.right,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: LColors.muted,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ] else ...[
                        const SizedBox(height: 4),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: LColors.amber.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(
                              color: LColors.amber.withValues(alpha: 0.22),
                            ),
                          ),
                          child: const Text(
                            '实时滤镜（色温 / 高光 / 阴影 / 锐化）与 LUT 在当前播放引擎中会导致部分视频黑屏、进度卡住，已暂时停用；当前仅启用原生 5 轴（亮度 / 对比度 / 饱和度 / Gamma / 色相），旧版保存的滤镜 / LUT 数值不会生效。',
                            style: TextStyle(
                              fontSize: 11,
                              color: LColors.amber,
                              height: 1.45,
                            ),
                          ),
                        ),
                      ],
                      if (_error != null) ...[
                        const SizedBox(height: 5),
                        Text(
                          _error!,
                          style: const TextStyle(
                            fontSize: 11,
                            color: LColors.danger,
                          ),
                        ),
                      ],
                      const SizedBox(height: 2),
                      Text(
                        videoToneRealtimeFiltersEnabled
                            ? '$note 当前范围：$scopeLabel。点「对比原片」会临时把全部轴归零并卸下 LUT/滤镜，再点「恢复当前预览」回到当前设置。LUT 仅使用你主动导入的 .cube 文件（保存在应用数据 luts/）；LUT 与滤镜可能影响硬解/性能；截图/录制暂不包含影调。'
                            : '$note 当前范围：$scopeLabel。点「对比原片」会临时查看原片，再点「恢复当前预览」回到当前设置。当前仅原生 5 轴生效；滤镜 / LUT 已暂时停用；截图/录制暂不包含影调。',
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
                    height: 30,
                    kind: LButtonKind.quiet,
                    tooltip: '将$scopeLabel 的全部轴归零并保存',
                    onTap: _saving ? null : _resetOriginal,
                  ),
                  const SizedBox(width: 6),
                  LButton(
                    key: const ValueKey('tone-compare'),
                    label: _settings.isNeutral
                        ? '当前已是原片'
                        : (_comparing ? '恢复当前预览' : '对比原片'),
                    height: 30,
                    kind: _comparing ? LButtonKind.primary : LButtonKind.ghost,
                    tooltip: _settings.isNeutral
                        ? '当前没有应用影调；先选预设或调整滑块后再对比原片'
                        : (_comparing ? '恢复显示当前影调预览' : '临时查看未调色的原片，再点一次恢复当前影调'),
                    onTap: _saving || _settings.isNeutral
                        ? null
                        : _toggleCompare,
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
