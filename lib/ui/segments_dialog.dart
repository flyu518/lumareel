// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../models/media_item.dart';
import '../models/playback_segments.dart';
import '../theme.dart';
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
    if (h == null || m == null || s == null || m < 0 || m >= 60 || s < 0 || s >= 60) {
      return null;
    }
    return (h * 3600 + m * 60 + s) * 1000;
  }
  return null;
}

/// Per-video intro/outro editor. A video without its own saved values shows
/// (and applies) the temporary fallback inherited from another episode of the
/// same series; only pressing save writes the values to this video.
Future<void> showSegmentsDialog(
  BuildContext context,
  LumareelController controller,
  MediaItem media,
) async {
  if (media.isRemote || media.transient) {
    controller.showNotice('在线播放的临时视频请先下载，再设置片头片尾');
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
        constraints: const BoxConstraints(maxWidth: 600),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: _SegmentsForm(
            controller: controller,
            media: media,
            onClose: () => Navigator.of(dialogContext).pop(),
          ),
        ),
      ),
    ),
  );
}

class _SegmentsForm extends StatefulWidget {
  const _SegmentsForm({
    required this.controller,
    required this.media,
    required this.onClose,
  });

  final LumareelController controller;
  final MediaItem media;
  final VoidCallback onClose;

  @override
  State<_SegmentsForm> createState() => _SegmentsFormState();
}

class _SegmentsFormState extends State<_SegmentsForm> {
  late final TextEditingController _introStart;
  late final TextEditingController _introEnd;
  late final TextEditingController _outroStart;
  late final TextEditingController _outroEnd;
  late bool _skipIntro;
  late bool _skipOutro;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final seed = widget.controller.segmentsFor(widget.media);
    _introStart = TextEditingController(text: _fmtMs(seed.introStartMs));
    _introEnd = TextEditingController(text: _fmtMs(seed.introEndMs));
    _outroStart = TextEditingController(text: _fmtMs(seed.outroStartMs));
    _outroEnd = TextEditingController(text: _fmtMs(seed.outroEndMs));
    _skipIntro = seed.skipIntro;
    _skipOutro = seed.skipOutro;
  }

  @override
  void dispose() {
    _introStart.dispose();
    _introEnd.dispose();
    _outroStart.dispose();
    _outroEnd.dispose();
    super.dispose();
  }

  void _fillCurrent(TextEditingController target) {
    final c = widget.controller;
    if (c.current?.path != widget.media.path) return;
    setState(() {
      target.text = _fmtMs(c.position.inMilliseconds);
      _error = null;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final c = widget.controller;
    final a = _parseMs(_introStart.text);
    final b = _parseMs(_introEnd.text);
    final outroStart = _parseMs(_outroStart.text);
    final d = _parseMs(_outroEnd.text);
    if (a == null || b == null || outroStart == null || d == null) {
      setState(() => _error = '时间格式请使用 mm:ss（例如 00:18）');
      return;
    }
    if (b < a || d < outroStart || (b > a && b <= 0) || (d > outroStart && d <= 0)) {
      setState(() => _error = '开始时间必须早于结束时间');
      return;
    }
    final total = c.current?.path == widget.media.path && c.duration.inMilliseconds > 0
        ? c.duration.inMilliseconds
        : widget.media.durationMs;
    if (total > 0 && (b > total || d > total)) {
      setState(() => _error = '时间不能超过视频时长');
      return;
    }
    if (b > outroStart && a < b && outroStart < d) {
      setState(() => _error = '片头结束不能晚于片尾开始');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    await c.saveSegmentsFor(
      widget.media,
      PlaybackSegments(
        introStartMs: a,
        introEndMs: b,
        outroStartMs: outroStart,
        outroEndMs: d,
        skipIntro: _skipIntro,
        skipOutro: _skipOutro,
      ),
    );
    if (mounted) widget.onClose();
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
                        style: const TextStyle(fontSize: 12.5, color: LColors.muted),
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
            const SizedBox(height: 9),
            Text(
              inheritedFrom != null
                  ? '当前显示的是「${inheritedFrom.title}」已保存的片头片尾，只会临时用于本视频；点「保存到本视频」才会写入这个视频。'
                  : isCurrent
                  ? '片头片尾按视频单独保存，不会修改整个剧集；同剧集里未保存的视频会临时继承已保存的设置。点时间框右侧定位图标可填入当前位置。'
                  : '这个视频还没有自己的片头片尾。可以手动输入时间；播放该视频时可用当前位置取点。同剧集会临时继承已保存的设置，保存后才会固定到这个视频。',
              style: const TextStyle(
                fontSize: 11.5,
                color: LColors.muted2,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 12),
            _fieldRow('片头', _introStart, _introEnd, isCurrent, currentMs),
            _fieldRow('片尾', _outroStart, _outroEnd, isCurrent, currentMs),
            const SizedBox(height: 4),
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
            onPickCurrent: isCurrent ? () => _fillCurrent(start) : null,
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
            onPickCurrent: isCurrent ? () => _fillCurrent(end) : null,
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

class _TimeField extends StatelessWidget {
  const _TimeField({required this.controller, required this.onPickCurrent});

  final TextEditingController controller;
  final VoidCallback? onPickCurrent;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 58,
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
          tooltip: onPickCurrent == null ? '播放该视频时可使用当前位置' : '用当前播放时间填入',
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
