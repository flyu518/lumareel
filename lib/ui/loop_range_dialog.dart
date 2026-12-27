// ignore_for_file: deprecated_member_use

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../theme.dart';
import 'widgets.dart';

/// Opens a dual-thumb range dialog so A and B points can be dragged directly
/// and applied together, without closing/reopening the context menu.
Future<void> showLoopRangeDialog(
  BuildContext context,
  LumareelController controller,
) async {
  if (controller.current == null) return;
  final total = controller.duration.inMilliseconds;
  if (total <= 600) {
    controller.showNotice('当前视频时长不足，无法设置 A-B 点');
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => Dialog(
      backgroundColor: LColors.panel,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: LColors.line),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: _LoopRangeForm(
            controller: controller,
            onClose: () => Navigator.of(dialogContext).pop(),
          ),
        ),
      ),
    ),
  );
}

class _LoopRangeForm extends StatefulWidget {
  const _LoopRangeForm({required this.controller, required this.onClose});

  final LumareelController controller;
  final VoidCallback onClose;

  @override
  State<_LoopRangeForm> createState() => _LoopRangeFormState();
}

class _LoopRangeFormState extends State<_LoopRangeForm> {
  late double _aMs;
  late double _bMs;
  bool _saving = false;

  int get _total => widget.controller.duration.inMilliseconds;

  @override
  void initState() {
    super.initState();
    final c = widget.controller;
    final total = c.duration.inMilliseconds.toDouble();
    final position = c.position.inMilliseconds.clamp(0, _total).toDouble();
    final existingA = c.loopAms;
    final existingB = c.loopBms;
    if (existingA != null && existingB != null) {
      _aMs = existingA.clamp(0, (total - 300).toInt()).toDouble();
      _bMs = existingB.clamp((_aMs + 300).toInt(), total.toInt()).toDouble();
    } else if (existingA != null) {
      _aMs = existingA.clamp(0, (total - 300).toInt()).toDouble();
      _bMs = math.min(total, _aMs + 5000);
    } else {
      _aMs = position.clamp(0, total - 300).toDouble();
      _bMs = math.min(total, _aMs + 5000);
      if (_bMs < _aMs + 300) _bMs = math.min(total, _aMs + 300);
    }
  }

  String _clock(double ms) =>
      formatClock(Duration(milliseconds: ms.round()));

  void _setAFromPosition() {
    final position = widget.controller.position.inMilliseconds
        .clamp(0, _total)
        .toDouble();
    var a = position.clamp(0.0, _total - 300.0).toDouble();
    var b = _bMs;
    if (b < a + 300) b = math.min(_total.toDouble(), a + 300);
    setState(() {
      _aMs = a;
      _bMs = b;
    });
  }

  void _setBFromPosition() {
    final position = widget.controller.position.inMilliseconds
        .clamp(0, _total)
        .toDouble();
    var b = position.clamp(300.0, _total.toDouble()).toDouble();
    var a = _aMs;
    if (b < a + 300) a = math.max(0.0, b - 300);
    setState(() {
      _aMs = a;
      _bMs = b;
    });
  }

  Future<void> _apply() async {
    if (_saving) return;
    setState(() => _saving = true);
    await widget.controller.setLoopRange(_aMs.round(), _bMs.round());
    if (mounted) widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final total = _total.toDouble();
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
                    'A-B 循环',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.4,
                      color: LColors.accent,
                    ),
                  ),
                  const SizedBox(height: 5),
                  const Text(
                    '设置 A-B 点',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    '直接拖动下方两个滑块设置 A 点和 B 点，点击「确定应用」后生效；播放到 B 点会自动回到 A 点。',
                    style: TextStyle(
                      fontSize: 12,
                      color: LColors.muted,
                      height: 1.5,
                    ),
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
        Row(
          children: [
            _LoopRangePoint(
              label: 'A 点',
              time: _clock(_aMs),
              hint: '循环起点',
              color: LColors.accent,
            ),
            const SizedBox(width: 10),
            _LoopRangePoint(
              label: 'B 点',
              time: _clock(_bMs),
              hint: '循环终点',
              color: LColors.mint,
            ),
            const Spacer(),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '当前位置 ${_clock(c.position.inMilliseconds.toDouble())}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: LColors.muted,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '时长 ${_clock(total)}',
                  style: const TextStyle(
                    fontSize: 11,
                    color: LColors.muted2,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 5,
            activeTrackColor: LColors.accent,
            inactiveTrackColor: const Color(0x33FFFFFF),
            thumbColor: LColors.accent,
            overlayColor: LColors.accent.withValues(alpha: 0.14),
            rangeThumbShape: const RoundRangeSliderThumbShape(
              enabledThumbRadius: 8,
              elevation: 0,
              pressedElevation: 0,
            ),
            overlayShape: const RoundSliderOverlayShape(
              overlayRadius: 16,
            ),
            rangeTrackShape: const RoundedRectRangeSliderTrackShape(),
            showValueIndicator: ShowValueIndicator.onDrag,
            valueIndicatorColor: LColors.panelAlt,
            valueIndicatorTextStyle: const TextStyle(
              fontSize: 11,
              color: LColors.text,
              fontWeight: FontWeight.w600,
            ),
          ),
          child: RangeSlider(
            values: RangeValues(_aMs, _bMs),
            min: 0,
            max: total,
            labels: RangeLabels(_clock(_aMs), _clock(_bMs)),
            onChanged: (values) {
              var a = values.start;
              var b = values.end;
              if (b - a < 300) {
                if (a != _aMs) {
                  a = math.min(total - 300, b - 300);
                } else {
                  b = math.min(total, a + 300);
                }
              }
              setState(() {
                _aMs = a.clamp(0.0, total - 300.0).toDouble();
                _bMs = b.clamp(300.0, total).toDouble();
              });
            },
          ),
        ),
        const SizedBox(height: 2),
        Row(
          children: [
            TextButton(
              onPressed: _setAFromPosition,
              style: TextButton.styleFrom(
                foregroundColor: LColors.muted,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('A = 当前位置', style: TextStyle(fontSize: 12)),
            ),
            const SizedBox(width: 4),
            TextButton(
              onPressed: _setBFromPosition,
              style: TextButton.styleFrom(
                foregroundColor: LColors.muted,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('B = 当前位置', style: TextStyle(fontSize: 12)),
            ),
            const Spacer(),
            const Text(
              'A 必须早于 B（至少 0.3 秒）',
              style: TextStyle(fontSize: 11, color: LColors.muted2),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            LButton(label: '取消', onTap: widget.onClose),
            if (c.loopAms != null) ...[
              const SizedBox(width: 6),
              LButton(
                label: '清除',
                kind: LButtonKind.quiet,
                onTap: () {
                  c.clearLoop();
                  widget.onClose();
                },
              ),
            ],
            const Spacer(),
            LButton(
              label: _saving ? '应用中…' : '确定应用',
              icon: Icons.check_rounded,
              kind: LButtonKind.primary,
              onTap: _saving ? null : _apply,
            ),
          ],
        ),
      ],
    );
  }
}

class _LoopRangePoint extends StatelessWidget {
  const _LoopRangePoint({
    required this.label,
    required this.time,
    required this.hint,
    required this.color,
  });

  final String label;
  final String time;
  final String hint;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            time,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 7),
          Text(
            hint,
            style: const TextStyle(fontSize: 10.5, color: LColors.muted2),
          ),
        ],
      ),
    );
  }
}
