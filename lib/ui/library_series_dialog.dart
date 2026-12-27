// ignore_for_file: deprecated_member_use

import 'dart:async';

import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../models/media_item.dart';
import '../services/series_grouping.dart';
import '../theme.dart';
import 'media_cover.dart';
import 'widgets.dart';

/// Episode list for a series card in the grouped media library.
Future<void> showLibrarySeriesDialog(
  BuildContext context,
  LumareelController controller, {
  required String title,
  required List<MediaItem> episodes,
}) async {
  final ordered = List<MediaItem>.of(episodes);
  final hasNumbers = ordered.any(
    (item) =>
        (item.episodeNumber ?? parseEpisodeTitle(item.title)?.episodeNumber ?? 0) >
        0,
  );
  if (hasNumbers) {
    ordered.sort((a, b) {
      final aNumber =
          a.episodeNumber ?? parseEpisodeTitle(a.title)?.episodeNumber ?? 0;
      final bNumber =
          b.episodeNumber ?? parseEpisodeTitle(b.title)?.episodeNumber ?? 0;
      if (aNumber != bNumber) return aNumber.compareTo(bNumber);
      return a.lastPlayedAt.compareTo(b.lastPlayedAt);
    });
  }
  final availableNumbers = <int>{
    for (final item in ordered)
      if ((item.episodeNumber ??
              parseEpisodeTitle(item.title)?.episodeNumber ??
              0) >
          0)
        item.episodeNumber ?? parseEpisodeTitle(item.title)!.episodeNumber,
  };
  final missingNumbers = missingEpisodeNumbers(availableNumbers);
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
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 660),
        child: SizedBox(
          width: 620,
          height: 600,
          child: _LibrarySeriesDialog(
            controller: controller,
            title: title,
            episodes: ordered,
            missingNumbers: missingNumbers,
            onClose: () => Navigator.of(dialogContext).pop(),
          ),
        ),
      ),
    ),
  );
}

class _LibrarySeriesDialog extends StatelessWidget {
  const _LibrarySeriesDialog({
    required this.controller,
    required this.title,
    required this.episodes,
    required this.missingNumbers,
    required this.onClose,
  });

  final LumareelController controller;
  final String title;
  final List<MediaItem> episodes;
  final List<int> missingNumbers;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final watched = episodes
        .where((item) => item.lastPositionMs > 1000)
        .length;
    final remote = episodes.where((item) => item.isRemote).length;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.video_library_outlined,
                    size: 20,
                    color: LColors.accent,
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    '剧集详情',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.4,
                      color: LColors.accent,
                    ),
                  ),
                  const Spacer(),
                  MiniIconButton(
                    icon: Icons.close_rounded,
                    tooltip: '关闭',
                    size: 28,
                    iconSize: 17,
                    onTap: onClose,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                '共 ${episodes.length} 集 · 已看 $watched 集'
                '${remote > 0 && remote == episodes.length ? ' · 远程剧集' : ''}'
                '${missingNumbers.isNotEmpty ? ' · 缺少 ${missingNumbers.length} 集' : ''}',
                style: const TextStyle(fontSize: 12, color: LColors.muted),
              ),
              if (missingNumbers.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: LColors.amber.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: LColors.amber.withValues(alpha: 0.28),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.playlist_remove_rounded,
                        size: 16,
                        color: LColors.amber,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '缺少：${_formatEpisodeNumbers(missingNumbers)}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: LColors.amber,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              const Divider(height: 1, color: LColors.line),
              const SizedBox(height: 8),
              Expanded(
                child: ListView.separated(
                  itemCount: episodes.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (context, index) {
                    final item = episodes[index];
                    final parts = parseEpisodeTitle(item.title);
                    final number =
                        item.episodeNumber ?? parts?.episodeNumber;
                    final label =
                        number != null &&
                            (item.seriesId != null ||
                                parts?.seriesTitle == title)
                        ? '第 $number 集'
                        : item.title;
                    final isCurrent = controller.current?.path == item.path;
                    final isRemote = item.isRemote;
                    final sourceUrl = (isRemote
                            ? item.path
                            : (item.sourceUrl ?? ''))
                        .trim();
                    final sourceHost = sourceUrl.isEmpty
                        ? ''
                        : (Uri.tryParse(sourceUrl)?.host ?? '');
                    final baseProgress = isRemote
                        ? '远程 · ${sourceHost.isEmpty ? '在线地址' : sourceHost} · 播放时按需解析'
                        : item.durationMs > 0 && item.lastPositionMs > 1000
                        ? '看到 ${_clock(item.lastPositionMs)} / ${_clock(item.durationMs)}'
                        : item.durationMs > 0
                        ? '时长 ${_clock(item.durationMs)}'
                        : '本地视频';
                    final progressLabel = !isRemote && sourceHost.isNotEmpty
                        ? '$baseProgress · 来源 $sourceHost'
                        : baseProgress;
                    final row = Material(
                      color: isCurrent
                          ? LColors.accent.withValues(alpha: 0.10)
                          : LColors.panelSoft,
                      borderRadius: BorderRadius.circular(11),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        mouseCursor: SystemMouseCursors.click,
                        hoverColor: const Color(0x0AFFFFFF),
                        onTap: () {
                          final alreadyCurrent =
                              controller.current?.path == item.path;
                          Navigator.of(context).pop();
                          if (alreadyCurrent) {
                            controller.returnToCurrentPlayer();
                            return;
                          }
                          unawaited(controller.openPath(item.path));
                        },
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(
                              color: isCurrent
                                  ? LColors.accent.withValues(alpha: 0.35)
                                  : LColors.line,
                            ),
                          ),
                          child: Row(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: SizedBox(
                                  width: 96,
                                  height: 54,
                                  child: MediaCover(
                                    controller: controller,
                                    item: item,
                                    fallbackVariant: index,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            label,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                        if (isRemote)
                                          const Padding(
                                            padding: EdgeInsets.only(left: 6),
                                            child: LTag(
                                              label: '远程',
                                              color: LColors.blue,
                                            ),
                                          ),
                                        if (isCurrent)
                                          const Padding(
                                            padding: EdgeInsets.only(left: 6),
                                            child: LTag(
                                              label: '正在播放',
                                              color: LColors.accent,
                                              dot: true,
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      progressLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        color: LColors.muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Icon(
                                Icons.play_circle_outline_rounded,
                                size: 22,
                                color: isCurrent
                                    ? LColors.accent
                                    : LColors.muted,
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                    if (sourceUrl.isEmpty) return row;
                    return Tooltip(
                      message:
                          '${isRemote ? '远程地址' : '来源地址'}：$sourceUrl',
                      waitDuration: const Duration(milliseconds: 450),
                      child: row,
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

String _clock(int ms) {
  final total = ms ~/ 1000;
  final minutes = total ~/ 60;
  final seconds = total % 60;
  return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
}

String _formatEpisodeNumbers(List<int> numbers) {
  final parts = <String>[];
  var index = 0;
  while (index < numbers.length) {
    final start = numbers[index];
    var end = start;
    while (index + 1 < numbers.length && numbers[index + 1] == end + 1) {
      index++;
      end = numbers[index];
    }
    parts.add(start == end ? '$start' : '$start–$end');
    index++;
  }
  if (parts.length > 12) {
    return '第 ${parts.take(12).join('、')} 等共 ${numbers.length} 集';
  }
  return '第 ${parts.join('、')} 集';
}
