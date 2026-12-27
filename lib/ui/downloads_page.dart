// ignore_for_file: deprecated_member_use, unnecessary_underscores

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_controller.dart';
import '../models/download_task.dart';
import '../models/media_item.dart';
import '../services/series_grouping.dart';
import '../services/ytdlp_service.dart';
import '../theme.dart';
import 'dialogs.dart';
import 'media_cover.dart';
import 'url_resolve_flow.dart';
import 'widgets.dart';

class DownloadsPage extends StatefulWidget {
  const DownloadsPage({super.key, required this.controller});

  final LumareelController controller;

  @override
  State<DownloadsPage> createState() => _DownloadsPageState();
}

class _DownloadsPageState extends State<DownloadsPage> {
  final TextEditingController _urlController = TextEditingController();
  bool _resolving = false;
  String? _error;
  bool _groupSeries = true;
  final Set<String> _expandedSeries = {};

  @override
  void initState() {
    super.initState();
    if ((Platform.environment['LUMAREEL_EXPAND_DOWNLOAD_GROUPS'] ?? '') ==
        '1') {
      final counts = <String, int>{};
      for (final task in widget.controller.downloadTasks) {
        final parts = parseEpisodeTitle(task.title);
        if (parts == null) continue;
        counts[parts.seriesTitle] = (counts[parts.seriesTitle] ?? 0) + 1;
      }
      _expandedSeries.addAll(
        counts.entries
            .where((entry) => entry.value > 1)
            .map((entry) => entry.key),
      );
    }
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _parse() async {
    if (_resolving) return;
    final raw = _urlController.text.trim();
    if (raw.isEmpty) {
      setState(() => _error = '请先粘贴一个视频链接');
      return;
    }
    final existing = widget.controller.downloadTaskForUrl(raw);
    if (existing != null) {
      setState(() => _error = '这个地址已经在下载队列中，无需重复添加；可在下方列表查看进度。');
      return;
    }
    setState(() {
      _resolving = true;
      _error = null;
    });
    widget.controller.beginUrlResolve('正在解析下载格式…');
    try {
      final ResolvedInfo info;
      try {
        info = await YtDlpService.resolve(raw);
      } finally {
        widget.controller.endUrlResolve();
      }
      if (!mounted) return;
      setState(() => _resolving = false);
      if (info.isPlaylist) {
        final entries = await showPlaylistDownloadDialog(context, info);
        if (entries == null || entries.isEmpty) return;
        final canMerge = await YtDlpService.ffmpegPath() != null;
        final selector = canMerge ? 'bestvideo*+bestaudio/best' : 'best[ext=mp4]/best';
        var added = 0;
        var skipped = 0;
        for (final entry in entries) {
          final before = widget.controller.downloadTasks.length;
          final task = await widget.controller.enqueueDownload(
            url: entry.url,
            title: entry.title,
            formatSelector: selector,
            formatLabel: canMerge ? '列表所选 · 自动合并音视频' : '列表所选 · 单文件',
            watchable: !canMerge,
          );
          if (task != null && widget.controller.downloadTasks.length > before) {
            added++;
          } else {
            skipped++;
          }
        }
        _urlController.clear();
        if (mounted) {
          setState(() => _error =
              '已按你的选择加入 $added 个下载任务${skipped > 0 ? '，跳过 $skipped 个重复地址' : ''}；下载完成后自动进入媒体库。');
        }
        return;
      }
      if (info.formats.isEmpty) {
        setState(() => _error = '没有解析到可下载的格式');
        return;
      }
      final choice = await _showDownloadFormatDialog(context, info);
      if (choice == null) return;
      if (choice.online) {
        try {
                await widget.controller.playRemoteUrl(
                  title: info.title,
                  webpageUrl: raw,
                  streamUrl: info.playUrl ?? info.resolvedUrl,
                );
          _urlController.clear();
        } catch (exception) {
          if (mounted) setState(() => _error = exception.toString());
        }
        return;
      }
      await widget.controller.enqueueDownload(
        url: raw,
        title: info.title,
        formatSelector: choice.option.selector,
        formatLabel: choice.option.label,
        saveName: choice.saveName,
        watchable: choice.watchable,
        extension: choice.option.ext,
        resolvedUrl: info.resolvedUrl,
      );
      _urlController.clear();
    } catch (exception) {
      if (!mounted) return;
      setState(() {
        _resolving = false;
        _error = exception.toString();
      });
    }
  }

  int _seriesGroupCount(List<DownloadTask> tasks) {
    final counts = <String, int>{};
    for (final task in tasks) {
      final parts = parseEpisodeTitle(task.title);
      if (parts == null) continue;
      counts[parts.seriesTitle] = (counts[parts.seriesTitle] ?? 0) + 1;
    }
    return counts.values.where((count) => count > 1).length;
  }

  List<_DownloadListEntry> _buildEntries(
    List<DownloadTask> tasks, {
    required bool group,
  }) {
    final grouped = <String, List<DownloadTask>>{};
    for (final task in tasks) {
      final parts = parseEpisodeTitle(task.title);
      if (parts == null) continue;
      grouped.putIfAbsent(parts.seriesTitle, () => []).add(task);
    }
    final groupTitles = grouped.entries
        .where((entry) => entry.value.length > 1)
        .map((entry) => entry.key)
        .toSet();
    if (!group || groupTitles.isEmpty) {
      return [for (final task in tasks) _DownloadListEntry.task(task)];
    }
    final emitted = <String>{};
    final entries = <_DownloadListEntry>[];
    for (final task in tasks) {
      final series = parseEpisodeTitle(task.title)?.seriesTitle;
      if (series != null && groupTitles.contains(series)) {
        if (!emitted.add(series)) continue;
        final seriesTasks = List<DownloadTask>.of(grouped[series]!)
          ..sort((a, b) {
            final aNumber = parseEpisodeTitle(a.title)?.episodeNumber ?? 0;
            final bNumber = parseEpisodeTitle(b.title)?.episodeNumber ?? 0;
            if (aNumber != bNumber) return aNumber.compareTo(bNumber);
            return a.createdAt.compareTo(b.createdAt);
          });
        entries.add(_DownloadListEntry.group(series, seriesTasks));
      } else {
        entries.add(_DownloadListEntry.task(task));
      }
    }
    return entries;
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final tasks = c.downloadTasks;
    final completed = tasks.where((task) => task.status == DownloadStatus.completed).length;
    final groupable = _seriesGroupCount(tasks);
    final entries = _buildEntries(tasks, group: _groupSeries);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LPanel(
          padding: const EdgeInsets.fromLTRB(16, 13, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.link_rounded, size: 17, color: LColors.accent),
                  const SizedBox(width: 7),
                  const Text('粘贴在线视频链接', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
                  const Spacer(),
                  const Text('由本机 yt-dlp 解析 · 不绕过 DRM', style: TextStyle(fontSize: 11.5, color: LColors.muted2)),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _urlController,
                      enabled: !_resolving,
                      style: const TextStyle(fontSize: 13.5),
                      decoration: lInputDecoration('粘贴视频页面链接，或 HLS / MP4 直链…'),
                      onSubmitted: (_) => _parse(),
                    ),
                  ),
                  const SizedBox(width: 9),
                  SizedBox(
                    height: 42,
                    child: LButton(
                      label: _resolving ? '解析中…' : '解析格式',
                      icon: _resolving ? null : Icons.travel_explore_rounded,
                      kind: LButtonKind.primary,
                      height: 42,
                      onTap: _resolving ? null : _parse,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_resolving)
                const Padding(
                  padding: EdgeInsets.only(bottom: 6),
                  child: LinearProgressIndicator(minHeight: 2.5, backgroundColor: Color(0x14FFFFFF), valueColor: AlwaysStoppedAnimation<Color>(LColors.accent)),
                ),
              if (_error != null)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: LColors.danger.withValues(alpha: 0.07),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: LColors.danger.withValues(alpha: 0.22)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.error_outline_rounded, size: 15, color: LColors.danger),
                      const SizedBox(width: 7),
                      Expanded(child: SelectableText(_error!, style: const TextStyle(fontSize: 12, color: LColors.danger, height: 1.45))),
                      MiniIconButton(icon: Icons.close_rounded, tooltip: '关闭', size: 22, iconSize: 14, onTap: () => setState(() => _error = null)),
                    ],
                  ),
                ),
              Wrap(
                spacing: 7,
                runSpacing: 6,
                children: const [
                  LTag(label: '解析后再选择格式', color: LColors.mint),
                  LTag(label: '支持 HLS / 直链 / 常见网页视频'),
                  LTag(label: '保存到 下载 / Lumareel'),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Expanded(
          child: LPanel(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.download_rounded, size: 17, color: LColors.accent),
                    const SizedBox(width: 7),
                    const Text('下载队列', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
                    const SizedBox(width: 8),
                    LTag(label: tasks.isEmpty ? '暂无任务' : '${tasks.length} 个任务${groupable > 0 && _groupSeries ? ' · 合并为 $groupable 组剧集' : ''}${completed > 0 ? ' · $completed 个已完成' : ''}', color: completed > 0 ? LColors.mint : LColors.muted, dot: tasks.isNotEmpty),
                    const Spacer(),
                    if (groupable > 0)
                      LButton(
                        label: _groupSeries ? '按剧集合并' : '平铺显示',
                        icon: _groupSeries
                            ? Icons.folder_copy_outlined
                            : Icons.view_list_rounded,
                        kind: LButtonKind.quiet,
                        height: 29,
                        tooltip: _groupSeries
                            ? '点击改为逐条平铺显示'
                            : '点击按剧集合并显示',
                        onTap: () => setState(() => _groupSeries = !_groupSeries),
                      ),
                    if (groupable > 0 && completed > 0)
                      const SizedBox(width: 6),
                    if (completed > 0)
                      LButton(label: '清空已完成', icon: Icons.cleaning_services_outlined, kind: LButtonKind.quiet, height: 29, onTap: c.clearCompletedDownloads),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: tasks.isEmpty
                      ? const Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.download_for_offline_outlined, size: 34, color: LColors.muted2),
                              SizedBox(height: 9),
                              Text('下载队列是空的', style: TextStyle(fontSize: 14, color: LColors.muted)),
                              SizedBox(height: 4),
                              Text('粘贴一个视频链接，解析格式后加入队列。', style: TextStyle(fontSize: 12, color: LColors.muted2)),
                            ],
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.only(bottom: 4, right: 2),
                          itemCount: entries.length,
                          itemBuilder: (context, index) {
                            final entry = entries[index];
                            final bottomGap = index == entries.length - 1
                                ? 0.0
                                : 8.0;
                            if (entry.task != null) {
                              return Padding(
                                padding: EdgeInsets.only(bottom: bottomGap),
                                child: _DownloadTaskCard(
                                  controller: c,
                                  task: entry.task!,
                                ),
                              );
                            }
                            final series = entry.title!;
                            final expanded = _expandedSeries.contains(series);
                            return Padding(
                              padding: EdgeInsets.only(bottom: bottomGap),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _DownloadSeriesCard(
                                    title: series,
                                    tasks: entry.tasks,
                                    expanded: expanded,
                                    onToggle: () => setState(() {
                                      if (expanded) {
                                        _expandedSeries.remove(series);
                                      } else {
                                        _expandedSeries.add(series);
                                      }
                                    }),
                                  ),
                                  if (expanded) ...[
                                    const SizedBox(height: 8),
                                    for (var i = 0;
                                        i < entry.tasks.length;
                                        i++) ...[
                                      Padding(
                                        padding: const EdgeInsets.only(left: 12),
                                        child: _DownloadTaskCard(
                                          controller: c,
                                          task: entry.tasks[i],
                                        ),
                                      ),
                                      if (i < entry.tasks.length - 1)
                                        const SizedBox(height: 8),
                                    ],
                                  ],
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _DownloadTaskCard extends StatelessWidget {
  const _DownloadTaskCard({required this.controller, required this.task});

  final LumareelController controller;
  final DownloadTask task;

  @override
  Widget build(BuildContext context) {
    final color = switch (task.status) {
      DownloadStatus.completed => LColors.mint,
      DownloadStatus.failed => LColors.danger,
      DownloadStatus.downloading => LColors.accent,
      DownloadStatus.paused => LColors.amber,
      _ => LColors.muted,
    };
    final statusLabel = switch (task.status) {
      DownloadStatus.completed => '已完成',
      DownloadStatus.failed => '失败',
      DownloadStatus.downloading => '下载中',
      DownloadStatus.paused => '已暂停',
      DownloadStatus.canceled => '已取消',
      DownloadStatus.queued => '排队中',
    };
    final percent = (task.progress.clamp(0.0, 1.0) * 100).round();
    final stats = switch (task.status) {
      DownloadStatus.completed => '已保存 · ${YtDlpService.formatBytes(task.totalBytes > 0 ? task.totalBytes : task.downloadedBytes)}',
      DownloadStatus.failed => task.error ?? '下载失败',
      DownloadStatus.downloading => '${YtDlpService.formatBytes(task.downloadedBytes)} / ${task.totalBytes > 0 ? YtDlpService.formatBytes(task.totalBytes) : '未知大小'}${task.speedBytes > 0 ? ' · ${YtDlpService.formatBytes(task.speedBytes)}/s' : ''}${task.etaSeconds != null ? ' · 剩余 ${_formatEta(task.etaSeconds!)}' : ''}',
      DownloadStatus.paused => '已暂停 · 已下载 ${YtDlpService.formatBytes(task.downloadedBytes)}',
      DownloadStatus.queued => '等待开始',
      DownloadStatus.canceled => '已取消',
    };
    final canPause = task.status == DownloadStatus.downloading;
    final canResume = task.status == DownloadStatus.paused || task.status == DownloadStatus.failed;
    final partialPath = task.partialPath;
    final partialExists =
        partialPath != null && File(partialPath).existsSync();
    final canWatch = task.watchable &&
        partialExists &&
        (task.status == DownloadStatus.downloading ||
            task.status == DownloadStatus.paused);
    final outputPath = task.outputPath;
    final hasSourceUrl =
        task.url.startsWith('http://') || task.url.startsWith('https://');
    final sourceHost = hasSourceUrl
        ? (Uri.tryParse(task.url)?.host ?? '').trim()
        : '';
    final hasOutputCover = task.status == DownloadStatus.completed &&
        outputPath != null &&
        File(outputPath).existsSync();

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      decoration: BoxDecoration(
        color: LColors.panelSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: task.status == DownloadStatus.downloading ? LColors.accent.withValues(alpha: 0.2) : LColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (hasOutputCover)
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: 76,
                    height: 43,
                    child: MediaCover(
                      controller: controller,
                      item: controller.mediaAtPath(outputPath) ??
                          MediaItem(path: outputPath, title: task.title),
                      fallbackVariant: 0,
                      useProgressFrame: false,
                    ),
                  ),
                )
              else
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10), border: Border.all(color: color.withValues(alpha: 0.18))),
                  child: Icon(
                    switch (task.status) {
                      DownloadStatus.completed => Icons.check_rounded,
                      DownloadStatus.failed => Icons.error_outline_rounded,
                      DownloadStatus.paused => Icons.pause_rounded,
                      _ => Icons.download_rounded,
                    },
                    size: 19,
                    color: color,
                  ),
                ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(task.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600))),
                        const SizedBox(width: 7),
                        LTag(label: statusLabel, color: color, dot: task.status == DownloadStatus.downloading),
                        if (hasSourceUrl)
                          MiniIconButton(
                            icon: Icons.link_rounded,
                            tooltip: '复制来源地址：${task.url}',
                            size: 26,
                            iconSize: 15,
                            onTap: () async {
                              try {
                                await Clipboard.setData(
                                  ClipboardData(text: task.url),
                                );
                                controller.showNotice('已复制来源地址');
                              } catch (_) {}
                            },
                          ),
                        MiniIconButton(
                          icon: Icons.edit_outlined,
                          tooltip: '重命名下载',
                          size: 26,
                          iconSize: 15,
                          onTap: () =>
                              _showRenameDownloadDialog(
                                context,
                                controller,
                                task,
                              ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text('${task.formatLabel.isEmpty ? task.formatSelector : task.formatLabel}${sourceHost.isEmpty ? '' : ' · 来源 $sourceHost'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: LColors.muted2)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: task.progress.clamp(0.0, 1.0),
              minHeight: 4,
              backgroundColor: const Color(0x14FFFFFF),
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
          const SizedBox(height: 5),
          Row(
            children: [
              Expanded(
                child: Text(
                  task.status == DownloadStatus.failed || task.status == DownloadStatus.paused ? stats : '$stats · $percent%',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: task.status == DownloadStatus.failed ? LColors.danger : LColors.muted, height: 1.4),
                ),
              ),
              const SizedBox(width: 8),
              if (canWatch)
                LButton(
                  label: task.status == DownloadStatus.paused
                      ? '播放已下载部分'
                      : '边下边看',
                  icon: Icons.play_circle_outline_rounded,
                  height: 28,
                  tooltip: '不等待下载完成，直接播放已写入的视频数据',
                  onTap: () => controller.playDownloadingTask(task),
                ),
              if (!canWatch &&
                  (task.status == DownloadStatus.downloading ||
                      task.status == DownloadStatus.paused))
                Tooltip(
                  message: task.watchable
                      ? '已写入的数据还不够，稍后可点「边下边看」'
                      : '该格式需要分段下载或合并音视频，完成后才能播放',
                  child: LButton(
                    label: task.watchable ? '准备中' : '完成后可播放',
                    icon: task.watchable
                        ? Icons.hourglass_empty_rounded
                        : Icons.lock_outline_rounded,
                    height: 28,
                    kind: LButtonKind.quiet,
                    onTap: () => controller.showNotice(
                      task.watchable
                          ? '已写入的数据还不够，请稍候再试'
                          : '该格式需要下载完成后才能播放',
                    ),
                  ),
                ),
              if (canPause)
                Tooltip(message: '暂停下载', child: MiniIconButton(icon: Icons.pause_rounded, onTap: () => controller.pauseDownload(task.id), size: 28, iconSize: 17)),
              if (canResume)
                LButton(label: '继续', icon: Icons.play_arrow_rounded, height: 28, kind: LButtonKind.primary, onTap: () => controller.resumeDownload(task.id)),
              if (task.status == DownloadStatus.completed)
                LButton(label: '播放', icon: Icons.play_arrow_rounded, height: 28, kind: LButtonKind.primary, onTap: () => controller.playDownloaded(task)),
              if (task.status == DownloadStatus.queued || task.status == DownloadStatus.paused || canPause || canResume || task.status == DownloadStatus.failed)
                MiniIconButton(icon: Icons.close_rounded, tooltip: '取消并移除', onTap: () => controller.cancelDownload(task.id), size: 28, iconSize: 16),
              if (task.status == DownloadStatus.completed)
                MiniIconButton(icon: Icons.delete_outline_rounded, tooltip: '移除记录（保留文件）', onTap: () => controller.cancelDownload(task.id), size: 28, iconSize: 16),
            ],
          ),
        ],
      ),
    );
  }

  String _formatEta(int seconds) {
    if (seconds <= 0) return '即将完成';
    if (seconds >= 3600) return '${seconds ~/ 3600}小时${(seconds % 3600) ~/ 60}分';
    if (seconds >= 60) return '${seconds ~/ 60}分${seconds % 60}秒';
    return '$seconds秒';
  }
}

class _DownloadListEntry {
  const _DownloadListEntry.task(this.task)
      : title = null,
        tasks = const [];

  const _DownloadListEntry.group(this.title, this.tasks) : task = null;

  final DownloadTask? task;
  final String? title;
  final List<DownloadTask> tasks;
}

/// Collapsed summary for a series with multiple download tasks. Expanding it
/// shows the original individual task cards so pause/resume/rename/remove keep
/// working per episode.
class _DownloadSeriesCard extends StatelessWidget {
  const _DownloadSeriesCard({
    required this.title,
    required this.tasks,
    required this.expanded,
    required this.onToggle,
  });

  final String title;
  final List<DownloadTask> tasks;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final total = tasks.length;
    final completed = tasks
        .where((task) => task.status == DownloadStatus.completed)
        .length;
    final downloading = tasks
        .where((task) => task.status == DownloadStatus.downloading)
        .toList();
    final failed = tasks
        .where((task) => task.status == DownloadStatus.failed)
        .length;
    final paused = tasks
        .where((task) => task.status == DownloadStatus.paused)
        .length;
    final queued = tasks
        .where((task) => task.status == DownloadStatus.queued)
        .length;
    final progress = total == 0
        ? 0.0
        : tasks.fold<double>(
                0,
                (sum, task) => sum + task.progress.clamp(0.0, 1.0),
              ) /
              total;
    final anyDownloading = downloading.isNotEmpty;
    final allCompleted = completed == total;
    final color = allCompleted
        ? LColors.mint
        : anyDownloading
        ? LColors.accent
        : failed > 0
        ? LColors.danger
        : paused > 0
        ? LColors.amber
        : LColors.muted;
    final counts = <String>[
      '共 $total 集',
      if (completed > 0) '已完成 $completed',
      if (anyDownloading) '下载中 ${downloading.length}',
      if (queued > 0) '排队 $queued',
      if (paused > 0) '暂停 $paused',
      if (failed > 0) '失败 $failed',
    ];
    final tagLabel = allCompleted
        ? '全部完成'
        : anyDownloading
        ? '下载中'
        : failed > 0
        ? '有失败'
        : paused > 0
        ? '已暂停'
        : '${(progress * 100).round()}%';
    return Material(
      color: LColors.panelSoft,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        onTap: onToggle,
        hoverColor: const Color(0x0AFFFFFF),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: anyDownloading
                  ? LColors.accent.withValues(alpha: 0.24)
                  : LColors.line,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.video_library_outlined,
                    size: 18,
                    color: color,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  LTag(label: tagLabel, color: color, dot: true),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                counts.join(' · '),
                style: const TextStyle(fontSize: 11.5, color: LColors.muted),
              ),
              if (anyDownloading) ...[
                const SizedBox(height: 3),
                Text(
                  '正在下载：${downloading.first.title}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: LColors.accent,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 4,
                        backgroundColor: const Color(0x14FFFFFF),
                        valueColor: AlwaysStoppedAnimation<Color>(color),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  LButton(
                    label: expanded ? '收起' : '展开',
                    icon: expanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    height: 28,
                    kind: LButtonKind.quiet,
                    onTap: onToggle,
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

Future<void> _showRenameDownloadDialog(
  BuildContext context,
  LumareelController controller,
  DownloadTask task,
) async {
  final textController = TextEditingController(text: task.title);
  final hint = task.status == DownloadStatus.completed
      ? '会同时修改下载记录、媒体库名称与磁盘文件名；若该视频正在播放器中打开，请先切换到其他视频。'
      : '下载完成后会使用新名称；正在下载的任务会继续完成当前下载。';
  final result = await showDialog<String>(
    context: context,
    builder: (dialogContext) {
      String? error;
      return StatefulBuilder(
        builder: (context, setState) {
          void submit() {
            final value = textController.text.trim();
            if (value.isEmpty) {
              setState(() => error = '名称不能为空');
              return;
            }
            Navigator.of(dialogContext).pop(value);
          }

          return Dialog(
            backgroundColor: LColors.panel,
            insetPadding: const EdgeInsets.all(24),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: const BorderSide(color: LColors.line),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '重命名下载',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        MiniIconButton(
                          icon: Icons.close_rounded,
                          tooltip: '关闭',
                          size: 28,
                          iconSize: 17,
                          onTap: () => Navigator.of(dialogContext).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: textController,
                      autofocus: true,
                      maxLength: 90,
                      style: const TextStyle(fontSize: 13.5),
                      decoration: lInputDecoration(
                        '输入新的保存名称',
                        label: '名称',
                      ),
                      onSubmitted: (_) => submit(),
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        error!,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: LColors.danger,
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Text(
                      hint,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: LColors.muted2,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Spacer(),
                        LButton(
                          label: '取消',
                          height: 32,
                          kind: LButtonKind.quiet,
                          onTap: () => Navigator.of(dialogContext).pop(),
                        ),
                        const SizedBox(width: 6),
                        LButton(
                          key: const ValueKey('download-rename-save'),
                          label: '保存名称',
                          icon: Icons.check_rounded,
                          height: 32,
                          kind: LButtonKind.primary,
                          onTap: submit,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
  textController.dispose();
  if (result == null) return;
  await controller.renameDownloadTask(task.id, result);
}

class _DownloadChoice {
  const _DownloadChoice({
    required this.option,
    required this.online,
    required this.saveName,
    required this.watchable,
  });
  final FormatOption option;
  final bool online;
  final String saveName;
  final bool watchable;
}

Future<_DownloadChoice?> _showDownloadFormatDialog(
  BuildContext context,
  ResolvedInfo info, {
  bool allowOnline = true,
}) async {
  var selected = 0;
  final duration = info.durationMs;
  final nameController = TextEditingController(text: info.title);
  final result = await showDialog<_DownloadChoice>(
    context: context,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setState) {
          return Dialog(
            backgroundColor: LColors.panel,
            insetPadding: const EdgeInsets.all(24),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: LColors.line)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 540),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                child: Column(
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
                              const Text('选择下载格式', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.4, color: LColors.accent)),
                              const SizedBox(height: 5),
                              Text(info.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, letterSpacing: -0.2)),
                              const SizedBox(height: 4),
                              Text(
                                '${info.uploader.isEmpty ? '' : '${info.uploader} · '}${duration != null && duration > 0 ? _clock(duration.round()) : '时长未知'} · ${info.formats.length} 个可选格式',
                                style: const TextStyle(fontSize: 12, color: LColors.muted),
                              ),
                            ],
                          ),
                        ),
                        MiniIconButton(icon: Icons.close_rounded, tooltip: '关闭', onTap: () => Navigator.of(dialogContext).pop(), size: 28, iconSize: 17),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: nameController,
                      maxLength: 90,
                      style: const TextStyle(fontSize: 13),
                      decoration: lInputDecoration(
                        '保存名称（可修改，下载完成后也会使用这个名称）',
                        label: '保存名称',
                      ),
                    ),
                    const SizedBox(height: 8),
                    Flexible(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 300),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: info.formats.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 4),
                          itemBuilder: (context, index) {
                            final option = info.formats[index];
                            final active = selected == index;
                            return Material(
                              color: active ? LColors.accent.withValues(alpha: 0.07) : LColors.panelSoft,
                              borderRadius: BorderRadius.circular(9),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                mouseCursor: SystemMouseCursors.click,
                                onTap: () => setState(() => selected = index),
                                hoverColor: const Color(0x0FFFFFFF),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(9),
                                    border: Border.all(color: active ? LColors.accent.withValues(alpha: 0.25) : LColors.line),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(active ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded, size: 17, color: active ? LColors.accent : LColors.muted2),
                                      const SizedBox(width: 8),
                                      Expanded(child: Text(option.label, style: TextStyle(fontSize: 13, fontWeight: active ? FontWeight.w600 : FontWeight.w400, color: active ? LColors.text : const Color(0xFFD8DAD2)))),
                                      if (option.requiresFfmpeg) const LTag(label: '自动合并', color: LColors.mint),
                                      if (index == 0) const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.auto_awesome_rounded, size: 14, color: LColors.accent)),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '${info.formats[selected].requiresFfmpeg ? '当前格式需要下载完成后才能播放（部分格式会自动合并音视频），下载页会显示「完成后可播放」。' : '当前是单文件格式，下载开始后可在下载页点「边下边看」（部分 MP4 索引在文件末尾，需等下载完成）。'}\n'
                      '${allowOnline ? '「在线播放」会自动选择单文件直链；需要合并音视频的最佳画质请加入下载队列。' : ''}'
                      '下载完成后自动加入媒体库并保存到「下载 / Lumareel」。',
                      style: const TextStyle(fontSize: 11.5, color: LColors.muted2, height: 1.5),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        LButton(label: '取消', onTap: () => Navigator.of(dialogContext).pop()),
                        const Spacer(),
                        if (allowOnline) ...[
                          LButton(
                            label: '在线播放',
                            icon: Icons.play_arrow_rounded,
                            onTap: () => Navigator.of(dialogContext).pop(
                              _DownloadChoice(
                                option: info.formats[selected],
                                online: true,
                                saveName: info.title,
                                watchable: !info.formats[selected].requiresFfmpeg,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        LButton(
                          label: '加入下载队列',
                          icon: Icons.download_rounded,
                          kind: LButtonKind.primary,
                          onTap: () {
                            final option = info.formats[selected];
                            final name = nameController.text.trim();
                            Navigator.of(dialogContext).pop(
                              _DownloadChoice(
                                option: option,
                                online: false,
                                saveName: name.isEmpty ? info.title : name,
                                watchable: !option.requiresFfmpeg,
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
  nameController.dispose();
  return result;
}

/// Downloads the remote video currently loaded in the player. It reuses the
/// stream URL already in use, so opening the format dialog never requests the
/// webpage / playback endpoint again (which could disturb active playback).
Future<void> showDownloadForCurrentRemote(
  BuildContext context,
  LumareelController controller,
) async {
  final media = controller.current;
  if (media == null || !media.isRemote) return;
  final url = controller.currentRemoteSourceUrl ?? media.path;
  final durationMs = controller.duration.inMilliseconds > 0
      ? controller.duration.inMilliseconds.toDouble()
      : null;
  await showDownloadForUrlFlow(
    context,
    controller,
    url: url,
    title: media.title,
    resolvedStreamUrl: controller.currentRemoteStreamUrl,
    durationMs: durationMs,
  );
}

/// Resolves a URL (or reuses a known stream URL) and lets the user pick a
/// format for downloading. Failures stay visible in a retryable dialog instead
/// of disappearing with a short toast.
Future<void> showDownloadForUrlFlow(
  BuildContext context,
  LumareelController controller, {
  required String url,
  required String title,
  String? resolvedStreamUrl,
  double? durationMs,
}) async {
  final raw = url.trim();
  if (raw.isEmpty) return;
  final existing = controller.downloadTaskForUrl(raw);
  if (existing != null) {
    controller.showNotice('这个地址已经在下载队列中，无需重复添加');
    return;
  }
  final knownStream = resolvedStreamUrl?.trim() ?? '';
  ResolvedInfo? info;
  String? failure;
  controller.beginUrlResolve(
    knownStream.isNotEmpty ? '正在准备下载格式：$title' : '正在解析下载格式：$title',
  );
  try {
    if (knownStream.isNotEmpty) {
      info = await YtDlpService.resolveKnownStream(
        webpageUrl: raw,
        streamUrl: knownStream,
        title: title,
        durationMs: durationMs,
      );
    } else {
      info = await YtDlpService.resolve(raw);
    }
  } catch (exception) {
    failure = exception.toString().replaceFirst('YtDlpException: ', '');
  } finally {
    controller.endUrlResolve();
  }
  if (!context.mounted) return;
  if (failure != null || info == null) {
    final retry = await showUrlFlowErrorDialog(
      context,
      title: '下载解析失败',
      message: failure ?? '未能获取可下载的视频格式，请稍后重试。',
    );
    if (retry && context.mounted) {
      unawaited(
        showDownloadForUrlFlow(
          context,
          controller,
          url: raw,
          title: title,
          resolvedStreamUrl: resolvedStreamUrl,
          durationMs: durationMs,
        ),
      );
    }
    return;
  }
  final resolved = info;
  if (resolved.isPlaylist) {
    final entries = await showPlaylistDownloadDialog(context, resolved);
    if (entries == null || entries.isEmpty) return;
    final canMerge = await YtDlpService.ffmpegPath() != null;
    final selector = canMerge
        ? 'bestvideo*+bestaudio/best'
        : 'best[ext=mp4]/best';
    for (final entry in entries) {
      await controller.enqueueDownload(
        url: entry.url,
        title: entry.title,
        formatSelector: selector,
        formatLabel: canMerge ? '列表所选 · 自动合并音视频' : '列表所选 · 单文件',
        watchable: !canMerge,
      );
    }
    return;
  }
  if (resolved.formats.isEmpty) {
    final retry = await showUrlFlowErrorDialog(
      context,
      title: '没有可下载格式',
      message: '没有解析到可下载的视频格式，请稍后重试，或把链接粘贴到下载页解析。',
    );
    if (retry && context.mounted) {
      unawaited(
        showDownloadForUrlFlow(
          context,
          controller,
          url: raw,
          title: title,
          resolvedStreamUrl: resolvedStreamUrl,
          durationMs: durationMs,
        ),
      );
    }
    return;
  }
  if (!context.mounted) return;
  final choice = await _showDownloadFormatDialog(
    context,
    resolved,
    allowOnline: false,
  );
  if (choice == null) return;
  await controller.enqueueDownload(
    url: raw,
    title: resolved.title,
    formatSelector: choice.option.selector,
    formatLabel: choice.option.label,
    saveName: choice.saveName,
    watchable: choice.watchable,
    extension: choice.option.ext,
    resolvedUrl: resolved.resolvedUrl,
  );
}

Future<List<PlaylistEntry>?> showPlaylistDownloadDialog(BuildContext context, ResolvedInfo info) async {
  final selected = <int>{for (var i = 0; i < info.entries.length; i++) i};
  return showDialog<List<PlaylistEntry>>(
    context: context,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setState) {
          return Dialog(
            backgroundColor: LColors.panel,
            insetPadding: const EdgeInsets.all(24),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: LColors.line)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                child: Column(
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
                              const Text('检测到视频列表', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.4, color: LColors.accent)),
                              const SizedBox(height: 5),
                              Text(info.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, letterSpacing: -0.2)),
                              const SizedBox(height: 4),
                              Text('共 ${info.entries.length} 个视频 · 勾选要下载的条目，确认后才会加入队列。', style: const TextStyle(fontSize: 12, color: LColors.muted)),
                            ],
                          ),
                        ),
                        MiniIconButton(icon: Icons.close_rounded, tooltip: '关闭', onTap: () => Navigator.of(dialogContext).pop(), size: 28, iconSize: 17),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Text('选择视频', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500)),
                        const Spacer(),
                        LButton(
                          label: selected.length == info.entries.length ? '取消全选' : '全选',
                          height: 26,
                          kind: LButtonKind.quiet,
                          onTap: () => setState(() {
                            if (selected.length == info.entries.length) {
                              selected.clear();
                            } else {
                              selected
                                ..clear()
                                ..addAll([for (var i = 0; i < info.entries.length; i++) i]);
                            }
                          }),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 300),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: info.entries.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 3),
                        itemBuilder: (context, index) {
                          final entry = info.entries[index];
                          final checked = selected.contains(index);
                          return Material(
                            color: checked ? LColors.accent.withValues(alpha: 0.06) : LColors.panelSoft,
                            borderRadius: BorderRadius.circular(8),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              mouseCursor: SystemMouseCursors.click,
                              onTap: () => setState(() {
                                if (checked) {
                                  selected.remove(index);
                                } else {
                                  selected.add(index);
                                }
                              }),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                child: Row(
                                  children: [
                                    Checkbox(
                                      value: checked,
                                      activeColor: LColors.accent,
                                      checkColor: LColors.onAccent,
                                      side: const BorderSide(color: LColors.muted2),
                                      onChanged: (value) => setState(() {
                                        if (value == true) {
                                          selected.add(index);
                                        } else {
                                          selected.remove(index);
                                        }
                                      }),
                                    ),
                                    SizedBox(width: 26, child: Text('${index + 1}', style: const TextStyle(fontSize: 11.5, color: LColors.muted2))),
                                    Expanded(child: Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
                                    if (entry.durationMs != null)
                                      Text(_clock(entry.durationMs!.round()), style: const TextStyle(fontSize: 11.5, color: LColors.muted2)),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text('当前会将所选条目逐个加入下载队列（顺序执行），完成后自动进入媒体库；自动创建剧集/视频列表将在后续阶段接入。', style: TextStyle(fontSize: 11.5, color: LColors.muted2, height: 1.5)),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        LButton(label: '取消', onTap: () => Navigator.of(dialogContext).pop()),
                        const Spacer(),
                        LButton(
                          label: '下载所选（${selected.length}）',
                          icon: Icons.download_rounded,
                          kind: LButtonKind.primary,
                          onTap: selected.isEmpty ? null : () => Navigator.of(dialogContext).pop([for (final index in selected.toList()..sort()) info.entries[index]]),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

String _clock(int ms) {
  final total = ms ~/ 1000;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '${two(h)}:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}
