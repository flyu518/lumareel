// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';

import '../app_controller.dart';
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
    if (h == null || m == null || s == null || m < 0 || m >= 60 || s < 0 || s >= 60) return null;
    return (h * 3600 + m * 60 + s) * 1000;
  }
  return null;
}

Future<void> showPlayerToolsDialog(BuildContext context, LumareelController controller) async {
  final media = controller.current;
  if (media == null) {
    controller.setSection(AppSection.player);
    return;
  }
  final introStart = TextEditingController(text: _fmtMs(controller.segments.introStartMs));
  final introEnd = TextEditingController(text: _fmtMs(controller.segments.introEndMs));
  final outroStart = TextEditingController(text: _fmtMs(controller.segments.outroStartMs));
  final outroEnd = TextEditingController(text: _fmtMs(controller.segments.outroEndMs));
  var skipIntro = controller.segments.skipIntro;
  var skipOutro = controller.segments.skipOutro;
  String? error;

  await showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setState) {
          Future<void> fillCurrent(TextEditingController target) async {
            target.text = _fmtMs(controller.position.inMilliseconds);
          }

          Future<void> saveSegments() async {
            if (media.isRemote) {
              setState(() => error = '在线播放暂不支持保存片头片尾（仅本次播放可应用）');
            }
            final a = _parseMs(introStart.text);
            final b = _parseMs(introEnd.text);
            final c = _parseMs(outroStart.text);
            final d = _parseMs(outroEnd.text);
            if (a == null || b == null || c == null || d == null) {
              setState(() => error = '时间格式请使用 mm:ss（例如 00:18）');
              return;
            }
            final durationMs = controller.duration.inMilliseconds;
            if (b < a || d < c || (b > a && b <= 0) || (d > c && d <= 0)) {
              setState(() => error = '开始时间必须早于结束时间');
              return;
            }
            if (durationMs > 0 && (b > durationMs || d > durationMs)) {
              setState(() => error = '时间不能超过视频时长');
              return;
            }
            if (b > c && a < b && c < d) {
              setState(() => error = '片头结束不能晚于片尾开始');
              return;
            }
            setState(() => error = null);
            await controller.saveCurrentSegments(PlaybackSegments(
              introStartMs: a,
              introEndMs: b,
              outroStartMs: c,
              outroEndMs: d,
              skipIntro: skipIntro,
              skipOutro: skipOutro,
            ));
            if (dialogContext.mounted) Navigator.of(dialogContext).pop();
          }

          Widget fieldRow({required String label, required TextEditingController start, required TextEditingController end}) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Row(
                children: [
                  SizedBox(width: 36, child: Text(label, style: const TextStyle(fontSize: 12, color: LColors.muted))),
                  _TimeField(controller: start, onPickCurrent: () => fillCurrent(start)),
                  const Padding(padding: EdgeInsets.symmetric(horizontal: 4), child: Text('→', style: TextStyle(fontSize: 11.5, color: LColors.muted2))),
                  _TimeField(controller: end, onPickCurrent: () => fillCurrent(end)),
                  const Spacer(),
                  const Text('mm:ss', style: TextStyle(fontSize: 11, color: LColors.muted2)),
                ],
              ),
            );
          }

          return Dialog(
            backgroundColor: LColors.panel,
            insetPadding: const EdgeInsets.all(24),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: LColors.line)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 15),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.tune_rounded, size: 18, color: LColors.lime),
                          const SizedBox(width: 7),
                          const Text('播放工具', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                          const Spacer(),
                          MiniIconButton(icon: Icons.close_rounded, tooltip: '关闭', onTap: () => Navigator.of(dialogContext).pop(), size: 28, iconSize: 17),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(media.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: LColors.muted)),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          LButton(
                            label: '截图当前帧',
                            icon: Icons.photo_camera_outlined,
                            height: 34,
                            kind: LButtonKind.primary,
                            onTap: () async {
                              Navigator.of(dialogContext).pop();
                              await controller.takeScreenshot();
                            },
                          ),
                          const SizedBox(width: 8),
                          const Expanded(child: Text('保存为 PNG 到「文档 / Lumareel / Screenshots」；当前帧位置与画面同步。', style: TextStyle(fontSize: 11, color: LColors.muted2, height: 1.45))),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          const Text('录制片段', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                          const SizedBox(width: 7),
                          LTag(
                            label: controller.recording ? '录制中' : controller.recordingBusy ? '保存中' : '当前视频流',
                            color: controller.recording ? _recCoral : controller.recordingBusy ? _recCalm : LColors.muted,
                            dot: controller.recording,
                          ),
                          const Spacer(),
                          _FormatChip(
                            label: 'MP4',
                            selected: controller.recordingFormat == 'mp4',
                            onTap: () {
                              controller.setRecordingFormat('mp4');
                              setState(() {});
                            },
                          ),
                          const SizedBox(width: 5),
                          _FormatChip(
                            label: 'GIF',
                            selected: controller.recordingFormat == 'gif',
                            onTap: () {
                              controller.setRecordingFormat('gif');
                              setState(() {});
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 9),
                      Row(
                        children: [
                          _RecordActionButton(
                            recording: controller.recording,
                            busy: controller.recordingBusy,
                            onTap: () async {
                              Navigator.of(dialogContext).pop();
                              if (controller.recording) {
                                await controller.stopRecording();
                              } else {
                                await controller.startRecording();
                              }
                            },
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              controller.recording
                                  ? '正在录制，停止后保存到「文档 / Lumareel / Recordings」。'
                                  : '从当前播放位置录到停止位置，保持播放即可；停止后自动保存。',
                              style: const TextStyle(fontSize: 11, color: LColors.muted2, height: 1.45),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 7),
                      Row(
                        children: [
                          _ToggleChip(
                            label: controller.hasSubtitles ? '烧录当前字幕' : '烧录当前字幕（未加载）',
                            value: controller.recordSubtitles,
                            onChanged: (value) {
                              controller.setRecordSubtitles(value);
                              setState(() {});
                            },
                          ),
                          const SizedBox(width: 8),
                          MiniIconButton(
                            icon: Icons.folder_open_rounded,
                            tooltip: '打开录制文件夹',
                            onTap: () => controller.openRecordingsFolder(),
                            size: 28,
                            iconSize: 15,
                          ),
                          const SizedBox(width: 5),
                          const Expanded(
                            child: Text('MP4 保留音频；GIF 无音频。录制前请保持播放。', style: TextStyle(fontSize: 11, color: LColors.muted2, height: 1.45)),
                          ),
                        ],
                      ),
                      if (controller.recordingError != null) ...[
                        const SizedBox(height: 7),
                        Text(controller.recordingError!, style: const TextStyle(fontSize: 12, color: _recCoral)),
                      ],
                      const Divider(height: 22, color: LColors.line),
                      Row(
                        children: [
                          const Text('片头与片尾', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                          const SizedBox(width: 7),
                          const LTag(label: '按媒体记住', color: LColors.mint),
                          const Spacer(),
                          Text(media.isRemote ? '在线播放不持久化' : '自动跳过', style: const TextStyle(fontSize: 11.5, color: LColors.muted2)),
                        ],
                      ),
                      const SizedBox(height: 9),
                      fieldRow(label: '片头', start: introStart, end: introEnd),
                      fieldRow(label: '片尾', start: outroStart, end: outroEnd),
                      Row(
                        children: [
                          _ToggleChip(label: '自动跳过片头', value: skipIntro, onChanged: (value) => setState(() => skipIntro = value)),
                          const SizedBox(width: 8),
                          _ToggleChip(label: '自动跳过片尾', value: skipOutro, onChanged: (value) => setState(() => skipOutro = value)),
                        ],
                      ),
                      if (error != null) ...[
                        const SizedBox(height: 7),
                        Text(error!, style: const TextStyle(fontSize: 12, color: LColors.danger)),
                      ],
                      const SizedBox(height: 9),
                      Row(
                        children: [
                          LButton(
                            label: '重置',
                            icon: Icons.restart_alt_rounded,
                            height: 31,
                            kind: LButtonKind.quiet,
                            onTap: () async {
                              await controller.resetCurrentSegments();
                              if (dialogContext.mounted) Navigator.of(dialogContext).pop();
                            },
                          ),
                          const Spacer(),
                          LButton(label: '保存片头片尾', icon: Icons.check_rounded, height: 32, kind: LButtonKind.primary, onTap: saveSegments),
                        ],
                      ),
                      const Divider(height: 22, color: LColors.line),
                      Row(
                        children: [
                          const Text('A-B 循环', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                          const SizedBox(width: 8),
                          Text(
                            controller.loopAms == null ? '未设置' : (controller.loopBms == null ? 'A ${_fmtMs(controller.loopAms!)} · 待设 B 点' : '${_fmtMs(controller.loopAms!)} → ${_fmtMs(controller.loopBms!)}'),
                            style: const TextStyle(fontSize: 12, color: LColors.muted),
                          ),
                          const Spacer(),
                          LButton(
                            label: '设 A 点',
                            height: 30,
                            onTap: () {
                              controller.setLoopPointA();
                              setState(() {});
                            },
                          ),
                          const SizedBox(width: 5),
                          LButton(
                            label: '设 B 点',
                            height: 30,
                            onTap: () {
                              controller.setLoopPointB();
                              setState(() {});
                            },
                          ),
                          const SizedBox(width: 5),
                          LButton(
                            label: '清除',
                            height: 30,
                            kind: LButtonKind.quiet,
                            onTap: controller.loopAms == null ? null : () {
                              controller.clearLoop();
                              setState(() {});
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      const Text('A-B 循环优先于片头片尾自动跳过：播放到 B 点会回到 A 点，直到你点「清除」。', style: TextStyle(fontSize: 11, color: LColors.muted2, height: 1.45)),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      );
    },
  );

  introStart.dispose();
  introEnd.dispose();
  outroStart.dispose();
  outroEnd.dispose();
}

class _TimeField extends StatelessWidget {
  const _TimeField({required this.controller, required this.onPickCurrent});

  final TextEditingController controller;
  final VoidCallback onPickCurrent;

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
              contentPadding: const EdgeInsets.symmetric(horizontal: 5, vertical: 8),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(7), borderSide: const BorderSide(color: LColors.line)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(7), borderSide: const BorderSide(color: LColors.line)),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(7), borderSide: BorderSide(color: LColors.lime.withValues(alpha: 0.5))),
            ),
          ),
        ),
        const SizedBox(width: 3),
        MiniIconButton(icon: Icons.my_location_rounded, tooltip: '用当前播放时间填入', onTap: onPickCurrent, size: 26, iconSize: 13),
      ],
    );
  }
}

class _ToggleChip extends StatelessWidget {
  const _ToggleChip({required this.label, required this.value, required this.onChanged});

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: value ? LColors.limeSoft : LColors.panelSoft,
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => onChanged(!value),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: value ? LColors.lime.withValues(alpha: 0.22) : LColors.line),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(value ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, size: 13, color: value ? LColors.lime : LColors.muted2),
              const SizedBox(width: 5),
              Text(label, style: TextStyle(fontSize: 12, color: value ? LColors.lime : LColors.muted)),
            ],
          ),
        ),
      ),
    );
  }
}

const Color _recCalm = Color(0xFFD8D1B8);
const Color _recCoral = Color(0xFFDE958C);

class _FormatChip extends StatelessWidget {
  const _FormatChip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? LColors.limeSoft : LColors.panelSoft,
      borderRadius: BorderRadius.circular(7),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: selected ? LColors.lime.withValues(alpha: 0.22) : LColors.line),
          ),
          child: Text(
            label,
            style: TextStyle(fontSize: 11.5, fontWeight: selected ? FontWeight.w600 : FontWeight.w400, color: selected ? LColors.lime : LColors.muted),
          ),
        ),
      ),
    );
  }
}

class _RecordActionButton extends StatelessWidget {
  const _RecordActionButton({required this.recording, required this.busy, required this.onTap});

  final bool recording;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: recording ? const Color(0xFF3A1B19) : const Color(0xFF241716),
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: busy ? null : onTap,
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: _recCoral.withValues(alpha: 0.45)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy)
                const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2, color: _recCoral))
              else
                Icon(recording ? Icons.stop_rounded : Icons.fiber_manual_record_rounded, size: 14, color: _recCoral),
              const SizedBox(width: 6),
              Text(
                busy ? '正在保存…' : (recording ? '停止并保存' : '开始录制'),
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: recording ? const Color(0xFFF6DAD5) : _recCoral),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
