// ignore_for_file: deprecated_member_use

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/web_playback_resolver.dart';
import '../theme.dart';
import 'dialogs.dart';
import 'widgets.dart';

/// Lets the user choose an episode-number range of a remote webpage series and
/// returns the selected episodes for batch download. The default range covers
/// the current episode plus the next nine episodes (or the first ten).
Future<List<WebPlaybackEpisode>?> showBatchDownloadDialog(
  BuildContext context, {
  required List<WebPlaybackEpisode> episodes,
  required String seriesTitle,
  WebPlaybackEpisode? currentEpisode,
  int concurrency = 1,
}) async {
  if (episodes.isEmpty) return null;
  return showDialog<List<WebPlaybackEpisode>>(
    context: context,
    builder: (dialogContext) => _BatchDownloadDialog(
      episodes: episodes,
      seriesTitle: seriesTitle,
      currentEpisode: currentEpisode,
      concurrency: concurrency,
      onClose: () => Navigator.of(dialogContext).pop(),
    ),
  );
}

class _BatchDownloadDialog extends StatefulWidget {
  const _BatchDownloadDialog({
    required this.episodes,
    required this.seriesTitle,
    required this.currentEpisode,
    required this.concurrency,
    required this.onClose,
  });

  final List<WebPlaybackEpisode> episodes;
  final String seriesTitle;
  final WebPlaybackEpisode? currentEpisode;
  final int concurrency;
  final VoidCallback onClose;

  @override
  State<_BatchDownloadDialog> createState() => _BatchDownloadDialogState();
}

class _BatchDownloadDialogState extends State<_BatchDownloadDialog> {
  late final TextEditingController _startController;
  late final TextEditingController _endController;

  @override
  void initState() {
    super.initState();
    _startController = TextEditingController();
    _endController = TextEditingController();
    _applyDefaultRange();
  }

  @override
  void dispose() {
    _startController.dispose();
    _endController.dispose();
    super.dispose();
  }

  int get _currentIndex {
    final current = widget.currentEpisode;
    if (current == null) return -1;
    return widget.episodes.indexWhere(
      (episode) => episode.url == current.url,
    );
  }

  void _applyDefaultRange() {
    final index = _currentIndex;
    final startIndex = index < 0 ? 0 : index;
    final endIndex = math.min(
      widget.episodes.length - 1,
      index < 0 ? 9 : index + 9,
    );
    _setRangeText(
      widget.episodes[startIndex].number,
      widget.episodes[endIndex].number,
    );
  }

  void _setRangeText(int start, int end) {
    _startController.text = '$start';
    _endController.text = '$end';
  }

  void _setRange(int start, int end) {
    setState(() => _setRangeText(start, end));
  }

  String? get _rangeError {
    final start = int.tryParse(_startController.text.trim());
    final end = int.tryParse(_endController.text.trim());
    if (start == null || end == null) return '请输入集数范围';
    if (start <= 0 || end <= 0) return '集数必须大于 0';
    if (start > end) return '起始集不能大于结束集';
    if (_selected.isEmpty) return '该范围内没有可下载的剧集';
    return null;
  }

  List<WebPlaybackEpisode> get _selected {
    final start = int.tryParse(_startController.text.trim());
    final end = int.tryParse(_endController.text.trim());
    if (start == null || end == null || start > end) return const [];
    return widget.episodes
        .where((episode) => episode.number >= start && episode.number <= end)
        .toList();
  }

  void _submit() {
    if (_rangeError != null) return;
    Navigator.of(context).pop(_selected);
  }

  Widget _quickButton({
    required String label,
    required VoidCallback? onTap,
  }) {
    return LButton(
      label: label,
      height: 28,
      kind: LButtonKind.quiet,
      onTap: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.episodes.length;
    final concurrency = widget.concurrency.clamp(1, 4);
    final current = widget.currentEpisode;
    final currentIndex = _currentIndex;
    final selected = _selected;
    final error = _rangeError;
    final rangeText = selected.isEmpty
        ? '未选择剧集'
        : selected.length == 1
        ? '将下载 1 集：第 ${selected.first.number} 集'
        : '将下载 ${selected.length} 集：第 ${selected.first.number} 集 – 第 ${selected.last.number} 集';
    return Dialog(
      backgroundColor: LColors.panel,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: LColors.line),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.download_for_offline_outlined,
                    size: 20,
                    color: LColors.accent,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      '批量下载剧集',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  MiniIconButton(
                    icon: Icons.close_rounded,
                    tooltip: '关闭',
                    size: 28,
                    iconSize: 17,
                    onTap: widget.onClose,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                widget.seriesTitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                '共 $total 集${current == null ? '' : ' · 当前播放第 ${current.number} 集'}',
                style: const TextStyle(fontSize: 12, color: LColors.muted),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _quickButton(
                    label: '全部 $total 集',
                    onTap: () => _setRange(
                      widget.episodes.first.number,
                      widget.episodes.last.number,
                    ),
                  ),
                  _quickButton(
                    label: '当前集',
                    onTap: current == null
                        ? null
                        : () => _setRange(current.number, current.number),
                  ),
                  _quickButton(
                    label: '当前起 10 集',
                    onTap: currentIndex < 0
                        ? null
                        : () => _setRange(
                            widget.episodes[currentIndex].number,
                            widget.episodes[math.min(
                              widget.episodes.length - 1,
                              currentIndex + 9,
                            )].number,
                          ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Text(
                    '从第',
                    style: TextStyle(fontSize: 12.5, color: LColors.muted),
                  ),
                  const SizedBox(width: 6),
                  SizedBox(
                    width: 104,
                    child: TextField(
                      controller: _startController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                      ],
                      maxLength: 4,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 13),
                      decoration: lInputDecoration(
                        '起始集号',
                        label: '起始集号',
                      ).copyWith(counterText: ''),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    '集  到第',
                    style: TextStyle(fontSize: 12.5, color: LColors.muted),
                  ),
                  const SizedBox(width: 6),
                  SizedBox(
                    width: 104,
                    child: TextField(
                      controller: _endController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                      ],
                      maxLength: 4,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 13),
                      decoration: lInputDecoration(
                        '结束集号',
                        label: '结束集号',
                      ).copyWith(counterText: ''),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    '集',
                    style: TextStyle(fontSize: 12.5, color: LColors.muted),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                error ?? rangeText,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: error == null ? LColors.accent : LColors.danger,
                ),
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: LColors.panelSoft,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: LColors.line),
                ),
                child: Text(
                  '下载格式：最佳可用（必要时自动合并音视频）。当前同时下载任务数：$concurrency。'
                  '${concurrency > 1 ? '同时最多下载 $concurrency 个任务，其余按集数顺序排队' : '同一时间只下载 1 个任务，其余按集数顺序排队'}；'
                  '每集开始下载前解析直链，已在队列中的集会自动跳过。批量任务只加入下载队列，不会打断当前播放。'
                  '${concurrency > 1 ? '可在 设置 → 下载并发 中调整。' : ''}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: LColors.muted2,
                    height: 1.55,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  const Spacer(),
                  LButton(label: '取消', onTap: widget.onClose),
                  const SizedBox(width: 8),
                  LButton(
                    key: const ValueKey('batch-download-confirm'),
                    label: selected.isEmpty
                        ? '加入下载队列'
                        : '加入下载队列（${selected.length} 集）',
                    icon: Icons.download_rounded,
                    kind: LButtonKind.primary,
                    onTap: selected.isEmpty ? null : _submit,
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
