// ignore_for_file: deprecated_member_use

import 'dart:async';

import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../models/media_item.dart';
import '../models/playback_segments.dart';
import '../theme.dart';
import 'draggable_dialog.dart';
import 'widgets.dart';

String _fmtMs(int ms) {
  final total = ms < 0 ? 0 : ms ~/ 1000;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '${two(h)}:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

int? _parseMs(String raw) {
  final text = raw.trim().replaceAll('：', ':').replaceAll('，', ':');
  if (text.isEmpty) return null;
  final parts = text.split(':');
  if (parts.length == 1) {
    final sec = int.tryParse(parts[0]);
    return sec == null ? null : sec * 1000;
  }
  if (parts.length == 2) {
    final m = int.tryParse(parts[0]);
    final s = int.tryParse(parts[1]);
    if (m == null || s == null || s < 0 || s >= 60) return null;
    return (m * 60 + s) * 1000;
  }
  if (parts.length == 3) {
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final s = int.tryParse(parts[2]);
    if (h == null ||
        m == null ||
        s == null ||
        m < 0 ||
        m >= 60 ||
        s < 0 ||
        s >= 60) {
      return null;
    }
    return (h * 3600 + m * 60 + s) * 1000;
  }
  return null;
}

/// Per-video intro/outro editor. A video without its own saved values shows
/// (and applies) the temporary fallback inherited from another episode of the
/// same series; only pressing save writes the values to this video.
///
/// This dialog is the precise-time / advanced fallback. The primary visual
/// editor is the inline one on the real player timeline (`beginSegmentsInline`),
/// where the video stays visible and handles show frame previews. Simple mode
/// here stores intro length from 00:00 and outro length counted back from the
/// video end, so the same lengths adapt across episodes of different durations.
Future<void> showSegmentsDialog(
  BuildContext context,
  LumareelController controller,
  MediaItem media, {
  PlaybackSegments? initial,
}) async {
  if (media.isRemote || media.transient) {
    controller.showNotice('在线播放的临时视频请先下载，再设置片头片尾');
    return;
  }
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => DraggableDialog(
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
          maxHeight: (MediaQuery.sizeOf(dialogContext).height - 72).clamp(
            360.0,
            760.0,
          ),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: _SegmentsForm(
            controller: controller,
            media: media,
            onClose: () => Navigator.of(dialogContext).pop(),
            initial: initial,
          ),
        ),
      ),
    ),
  );
}

/// Opens the inline two-point editor on the real player timeline. If [media] is
/// not the current video it is opened paused first, so the frame preview and
/// seek always operate on the video being edited.
Future<void> beginSegmentsInline(
  LumareelController controller,
  MediaItem media, {
  PlaybackSegments? initial,
}) async {
  if (media.isRemote || media.transient) {
    controller.showNotice('在线播放的临时视频请先下载，再设置片头片尾');
    return;
  }
  if (controller.current?.path != media.path) {
    await controller.openPath(media.path, autoplay: false);
  }
  if (controller.current?.path != media.path) return;
  await controller.beginSegmentEditing(initial: initial);
}

class _SegmentsForm extends StatefulWidget {
  const _SegmentsForm({
    required this.controller,
    required this.media,
    required this.onClose,
    this.initial,
  });

  final LumareelController controller;
  final MediaItem media;
  final VoidCallback onClose;
  final PlaybackSegments? initial;

  @override
  State<_SegmentsForm> createState() => _SegmentsFormState();
}

class _SegmentsFormState extends State<_SegmentsForm> {
  late final TextEditingController _introStart;
  late final TextEditingController _introEnd;
  late final TextEditingController _outroStart;
  late final TextEditingController _outroEnd;
  late final TextEditingController _outroDuration;
  late bool _skipIntro;
  late bool _skipOutro;
  bool _advanced = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final c = widget.controller;
    final seed = widget.initial ?? c.segmentsFor(widget.media);
    final total = _totalMs(c);
    _introStart = TextEditingController(text: _fmtMs(seed.introStartMs));
    _introEnd = TextEditingController(text: _fmtMs(seed.introEndMs));
    _outroEnd = TextEditingController(
      text: _fmtMs(seed.outroEndMs > 0 ? seed.outroEndMs : total),
    );
    _outroStart = TextEditingController(
      text: _fmtMs(seed.outroStartMs > 0 ? seed.outroStartMs : total),
    );
    int relativeOutro = seed.outroDurationMs;
    if (relativeOutro <= 0 && total > 0 && seed.hasOutro) {
      final end = seed.outroEndMs > 0 && seed.outroEndMs < total
          ? seed.outroEndMs
          : total;
      if (seed.outroStartMs >= 0 && seed.outroStartMs <= end) {
        relativeOutro = end - seed.outroStartMs;
      }
    }
    _outroDuration = TextEditingController(text: _fmtMs(relativeOutro));
    final customIntro = seed.introStartMs > 0;
    final customOutroEnd =
        seed.outroDurationMs <= 0 &&
        seed.hasOutro &&
        seed.outroEndMs > 0 &&
        total > 0 &&
        seed.outroEndMs < total - 1;
    _advanced = customIntro || customOutroEnd;
    _skipIntro = seed.skipIntro;
    _skipOutro = seed.skipOutro;
  }

  @override
  void dispose() {
    _introStart.dispose();
    _introEnd.dispose();
    _outroStart.dispose();
    _outroEnd.dispose();
    _outroDuration.dispose();
    super.dispose();
  }

  int _totalMs(LumareelController c) {
    if (c.current?.path == widget.media.path && c.duration.inMilliseconds > 0) {
      return c.duration.inMilliseconds;
    }
    return widget.media.durationMs;
  }

  void _fillFromCurrent(TextEditingController target) {
    final c = widget.controller;
    if (c.current?.path != widget.media.path) return;
    final ms = c.position.inMilliseconds;
    setState(() {
      if (!_advanced && identical(target, _outroDuration)) {
        final total = _totalMs(c);
        target.text = _fmtMs(
          total > 0 ? (total - ms).clamp(0, total).toInt() : 0,
        );
      } else {
        target.text = _fmtMs(ms);
      }
      _error = null;
    });
  }

  void _switchMode(bool advanced) {
    final total = _totalMs(widget.controller);
    setState(() {
      if (advanced) {
        final introEnd = _parseMs(_introEnd.text) ?? 0;
        final outroLength = _parseMs(_outroDuration.text) ?? 0;
        _introStart.text = _fmtMs(0);
        _introEnd.text = _fmtMs(introEnd);
        _outroStart.text = _fmtMs(
          total > 0 ? (total - outroLength).clamp(0, total).toInt() : 0,
        );
        _outroEnd.text = _fmtMs(total);
      } else {
        final introStart = _parseMs(_introStart.text) ?? 0;
        final introEnd = _parseMs(_introEnd.text) ?? 0;
        final outroStart = _parseMs(_outroStart.text);
        // Two-point mode fixes the intro start at 00:00 and the outro end at
        // the video end. Preserve the intro length when possible.
        _introStart.text = _fmtMs(0);
        _introEnd.text = _fmtMs(
          introEnd > introStart ? introEnd - introStart : introEnd,
        );
        if (total > 0) {
          final start =
              outroStart ??
              (total - (_parseMs(_outroDuration.text) ?? 0))
                  .clamp(0, total)
                  .toInt();
          _outroDuration.text = _fmtMs((total - start).clamp(0, total).toInt());
          _outroEnd.text = _fmtMs(total);
        } else {
          _outroEnd.text = _fmtMs(0);
        }
      }
      _advanced = advanced;
      _error = null;
    });
  }

  /// Validates the current fields and builds the value that would be saved.
  /// Called by both the save button and "在进度条上选点" so unsaved edits are
  /// carried into the inline visual editor.
  PlaybackSegments? _draftFromFields() {
    final c = widget.controller;
    final total = _totalMs(c);
    final introEnd = _parseMs(_introEnd.text);
    final outroDuration = _parseMs(_outroDuration.text);
    final a = _parseMs(_introStart.text);
    final outroStart = _parseMs(_outroStart.text);
    final d = _parseMs(_outroEnd.text);
    if (!_advanced) {
      if (introEnd == null || outroDuration == null) {
        _error = '时间格式请使用 mm:ss（例如 00:15）';
        return null;
      }
      if (introEnd < 0 || outroDuration < 0) {
        _error = '时长不能为负数';
        return null;
      }
      if (total > 0 && (introEnd > total || outroDuration > total)) {
        _error = '片头 / 片尾时长不能超过视频总时长';
        return null;
      }
      if (total > 0 && introEnd + outroDuration > total) {
        _error = '片头时长 + 片尾时长超过了视频总时长，请调短其中一个';
        return null;
      }
      _error = null;
      return PlaybackSegments(
        introStartMs: 0,
        introEndMs: introEnd,
        outroStartMs: total > 0 && outroDuration > 0
            ? (total - outroDuration).clamp(0, total).toInt()
            : 0,
        outroEndMs: 0,
        outroDurationMs: outroDuration,
        skipIntro: _skipIntro,
        skipOutro: _skipOutro,
      );
    }
    if (a == null || introEnd == null || outroStart == null || d == null) {
      _error = '时间格式请使用 mm:ss（例如 00:18）';
      return null;
    }
    if (introEnd < a || d < outroStart) {
      _error = '开始时间必须早于结束时间';
      return null;
    }
    if (total > 0 &&
        (a > total || introEnd > total || outroStart > total || d > total)) {
      _error = '时间不能超过视频时长';
      return null;
    }
    if (introEnd > outroStart && a < introEnd && outroStart < d) {
      _error = '片头结束不能晚于片尾开始';
      return null;
    }
    _error = null;
    return PlaybackSegments(
      introStartMs: a,
      introEndMs: introEnd,
      outroStartMs: outroStart,
      // Ending at the video end is stored as "to end" (0) so it adapts if
      // this video's duration changes; an earlier custom end stays explicit.
      outroEndMs: total > 0 && d >= total ? 0 : d,
      outroDurationMs: 0,
      skipIntro: _skipIntro,
      skipOutro: _skipOutro,
    );
  }

  Future<void> _save() async {
    if (_saving) return;
    final value = _draftFromFields();
    if (value == null) {
      setState(() {});
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    await widget.controller.saveSegmentsFor(widget.media, value);
    if (mounted) widget.onClose();
  }

  /// Hands the current field values to the real timeline editor and closes the
  /// dialog, so the user can preview actual frames while adjusting.
  void _openInline() {
    if (_saving) return;
    final value = _draftFromFields();
    if (value == null) {
      setState(() {});
      return;
    }
    final controller = widget.controller;
    final media = widget.media;
    widget.onClose();
    unawaited(beginSegmentsInline(controller, media, initial: value));
  }

  Future<void> _reset() async {
    if (_saving) return;
    setState(() => _saving = true);
    await widget.controller.resetSegmentsFor(widget.media);
    if (mounted) widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.controller,
        widget.controller.playheadTick,
      ]),
      builder: (context, _) {
        final c = widget.controller;
        final media = widget.media;
        final isCurrent = c.current?.path == media.path;
        final inheritedFrom = c.inheritedSegmentsSourceFor(media);
        final own = c.hasOwnSegments(media);
        final currentMs = isCurrent ? c.position.inMilliseconds : null;
        final total = _totalMs(c);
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
                        '片头片尾',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.4,
                          color: LColors.accent,
                        ),
                      ),
                      const SizedBox(height: 5),
                      const Text(
                        '片头片尾设置',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        media.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: LColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                MiniIconButton(
                  icon: Icons.close_rounded,
                  tooltip: '关闭',
                  onTap: _saving ? null : widget.onClose,
                  size: 28,
                  iconSize: 17,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (inheritedFrom != null)
                  LTag(
                    label:
                        '继承自同剧集第 ${inheritedFrom.episodeNumber ?? '?'} 集 · 未保存到本视频',
                    color: LColors.amber,
                    dot: true,
                  )
                else if (own)
                  const LTag(label: '已保存到本视频', color: LColors.mint, dot: true)
                else
                  const LTag(label: '未设置', color: LColors.muted),
                if (isCurrent)
                  LTag(
                    label: '当前位置 ${_fmtMs(currentMs!)}',
                    color: LColors.accent,
                  ),
              ],
            ),
            if (inheritedFrom != null) ...[
              const SizedBox(height: 9),
              Text(
                '当前显示的是「${inheritedFrom.title}」已保存的片头片尾，只会临时用于本视频；点「保存到本视频」才会写入这个视频。',
                style: const TextStyle(
                  fontSize: 11.5,
                  color: LColors.muted2,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 5),
            ] else
              const SizedBox(height: 6),
            LInfoDisclosure(
              label: '模式说明',
              text: _advanced
                  ? '高级模式：分别设置片头起点 / 终点与片尾起点 / 终点。片尾终点等于视频结尾时会按结尾适配不同时长；适合片头从中间开始、片尾不到结尾的视频。'
                  : '两点模式：片头从 00:00 开始、片尾到视频结尾，按“前 N 秒 / 最后 N 秒”保存，同剧集各集时长不同也能自动适配。这里可直接输入精确时长；想边看画面边选点，请点下方「在进度条上选点」。',
            ),
            const SizedBox(height: 9),
            Row(
              children: [
                const Icon(
                  Icons.touch_app_rounded,
                  size: 14,
                  color: LColors.accent,
                ),
                const SizedBox(width: 6),
                const Expanded(
                  child: Text(
                    '在播放页主进度条上拖动「头 / 尾」两个点，视频保持可见，悬停或拖动时会显示对应帧预览。',
                    style: TextStyle(
                      fontSize: 11,
                      color: LColors.muted,
                      height: 1.4,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                LButton(
                  key: const ValueKey('segments-open-inline'),
                  label: '在进度条上选点',
                  icon: Icons.timeline_rounded,
                  height: 30,
                  kind: LButtonKind.primary,
                  tooltip: '关闭弹窗，在播放页真实进度条上拖动两个点并预览画面',
                  onTap: _saving ? null : _openInline,
                ),
              ],
            ),
            const SizedBox(height: 9),
            _ModeRow(
              advanced: _advanced,
              enabled: !_saving,
              onToggle: () => _switchMode(!_advanced),
            ),
            const SizedBox(height: 9),
            if (!_advanced) ...[
              Row(
                children: [
                  Expanded(
                    child: _DurationField(
                      label: '片头时长',
                      hint: '从 00:00 开始',
                      controller: _introEnd,
                      onPickCurrent: isCurrent
                          ? () => _fillFromCurrent(_introEnd)
                          : null,
                      pickTooltip: '用当前位置填入片头时长（从开头算）',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _DurationField(
                      label: '片尾时长',
                      hint: '从结尾倒推（最后几秒）',
                      controller: _outroDuration,
                      onPickCurrent: isCurrent
                          ? () => _fillFromCurrent(_outroDuration)
                          : null,
                      pickTooltip: '用当前位置到结尾的时长填入片尾时长',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 9),
              Row(
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    size: 13,
                    color: LColors.muted2,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      total > 0
                          ? '片尾终点自动取视频结尾 ${_fmtMs(total)}；切换剧集时不用再改片尾结束时间。'
                          : '视频时长尚未读取，片尾终点会在播放时自动取实际结尾。',
                      style: const TextStyle(
                        fontSize: 11,
                        color: LColors.muted2,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ] else ...[
              _fieldRow('片头', _introStart, _introEnd, isCurrent, currentMs),
              _fieldRow('片尾', _outroStart, _outroEnd, isCurrent, currentMs),
            ],
            const SizedBox(height: 6),
            Row(
              children: [
                _ToggleChip(
                  label: '自动跳过片头',
                  value: _skipIntro,
                  onChanged: (value) => setState(() => _skipIntro = value),
                ),
                const SizedBox(width: 8),
                _ToggleChip(
                  label: '自动跳过片尾',
                  value: _skipOutro,
                  onChanged: (value) => setState(() => _skipOutro = value),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: const TextStyle(fontSize: 12, color: LColors.danger),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                LButton(
                  key: const ValueKey('segments-reset'),
                  label: inheritedFrom != null ? '不使用继承设置' : '清除本视频设置',
                  icon: Icons.restart_alt_rounded,
                  height: 32,
                  kind: LButtonKind.quiet,
                  onTap: _saving ? null : _reset,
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
                  key: const ValueKey('segments-save'),
                  label: _saving
                      ? '保存中…'
                      : inheritedFrom != null
                      ? '保存到本视频'
                      : '保存片头片尾',
                  icon: Icons.check_rounded,
                  height: 32,
                  kind: LButtonKind.primary,
                  onTap: _saving ? null : _save,
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _fieldRow(
    String label,
    TextEditingController start,
    TextEditingController end,
    bool isCurrent,
    int? currentMs,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        children: [
          SizedBox(
            width: 36,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12, color: LColors.muted),
            ),
          ),
          _TimeField(
            controller: start,
            onPickCurrent: isCurrent ? () => _fillFromCurrent(start) : null,
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              '→',
              style: TextStyle(fontSize: 11.5, color: LColors.muted2),
            ),
          ),
          _TimeField(
            controller: end,
            onPickCurrent: isCurrent ? () => _fillFromCurrent(end) : null,
          ),
          const Spacer(),
          if (currentMs != null)
            Text(
              '当前位置 ${_fmtMs(currentMs)}',
              style: const TextStyle(
                fontSize: 11,
                color: LColors.muted2,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
        ],
      ),
    );
  }
}

class _ModeRow extends StatelessWidget {
  const _ModeRow({
    required this.advanced,
    required this.enabled,
    required this.onToggle,
  });

  final bool advanced;
  final bool enabled;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            advanced
                ? '高级：四个时间点（适合片头从中间开始、片尾不到结尾）'
                : '两点模式：片头前 N 秒 + 片尾最后 N 秒，自动适配各集时长',
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: LColors.muted,
              height: 1.35,
            ),
          ),
        ),
        const SizedBox(width: 8),
        LButton(
          key: const ValueKey('segments-toggle-advanced'),
          label: advanced ? '两点模式' : '高级四点',
          icon: Icons.tune_rounded,
          height: 28,
          kind: LButtonKind.quiet,
          tooltip: advanced
              ? '改用进度条上的两个点（片头从 00:00 开始、片尾到视频结尾）'
              : '自定义片头起点和片尾终点（适合片头在中间或片尾不到结尾）',
          onTap: enabled ? onToggle : null,
        ),
      ],
    );
  }
}

class _DurationField extends StatelessWidget {
  const _DurationField({
    required this.label,
    required this.hint,
    required this.controller,
    required this.onPickCurrent,
    required this.pickTooltip,
  });

  final String label;
  final String hint;
  final TextEditingController controller;
  final VoidCallback? onPickCurrent;
  final String pickTooltip;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              label,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: LColors.text,
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                hint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10.5, color: LColors.muted2),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        _TimeField(
          controller: controller,
          onPickCurrent: onPickCurrent,
          width: 76,
          pickTooltip: pickTooltip,
        ),
      ],
    );
  }
}

class _TimeField extends StatelessWidget {
  const _TimeField({
    required this.controller,
    required this.onPickCurrent,
    this.width = 58,
    this.pickTooltip,
  });

  final TextEditingController controller;
  final VoidCallback? onPickCurrent;
  final double width;
  final String? pickTooltip;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: width,
          height: 30,
          child: TextField(
            controller: controller,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
            decoration: InputDecoration(
              filled: true,
              fillColor: const Color(0xFF121417),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 5,
                vertical: 8,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(7),
                borderSide: const BorderSide(color: LColors.line),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(7),
                borderSide: const BorderSide(color: LColors.line),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(7),
                borderSide: BorderSide(
                  color: LColors.accent.withValues(alpha: 0.5),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 3),
        MiniIconButton(
          icon: Icons.my_location_rounded,
          tooltip: onPickCurrent == null
              ? '播放该视频时可使用当前位置'
              : (pickTooltip ?? '用当前播放时间填入'),
          onTap: onPickCurrent,
          size: 26,
          iconSize: 13,
        ),
      ],
    );
  }
}

class _ToggleChip extends StatelessWidget {
  const _ToggleChip({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: value ? LColors.accentSoft : const Color(0x0DFFFFFF),
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        onTap: () => onChanged(!value),
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: value
                  ? LColors.accent.withValues(alpha: 0.25)
                  : LColors.line,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                value ? Icons.check_circle_rounded : Icons.circle_outlined,
                size: 14,
                color: value ? LColors.accent : LColors.muted2,
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: value ? FontWeight.w600 : FontWeight.w500,
                  color: value ? LColors.accent : LColors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
