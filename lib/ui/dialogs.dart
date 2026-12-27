// ignore_for_file: deprecated_member_use, use_build_context_synchronously, unnecessary_underscores, unnecessary_string_interpolations

import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../models/collections.dart';
import '../models/media_item.dart';
import '../theme.dart';
import 'widgets.dart';

InputDecoration lInputDecoration(String hint, {String? label}) {
  return InputDecoration(
    hintText: hint,
    labelText: label,
    hintStyle: const TextStyle(fontSize: 13, color: LColors.muted2),
    labelStyle: const TextStyle(fontSize: 12, color: LColors.muted),
    filled: true,
    fillColor: const Color(0xFF121417),
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: LColors.line)),
    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: LColors.line)),
    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: LColors.accent.withValues(alpha: 0.5))),
  );
}

Widget _dialogShell({required Widget child, double width = 440}) {
  return Dialog(
    backgroundColor: LColors.panel,
    insetPadding: const EdgeInsets.all(24),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: const BorderSide(color: LColors.line),
    ),
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width),
      child: Padding(padding: const EdgeInsets.fromLTRB(20, 18, 20, 16), child: child),
    ),
  );
}

Widget _dialogTitle(BuildContext context, String title, {String? subtitle}) {
  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, letterSpacing: -0.2)),
            if (subtitle != null) ...[
              const SizedBox(height: 5),
              Text(subtitle, style: const TextStyle(fontSize: 12.5, color: LColors.muted, height: 1.55)),
            ],
          ],
        ),
      ),
      MiniIconButton(icon: Icons.close_rounded, tooltip: '关闭', onTap: () => Navigator.of(context).pop(), size: 28, iconSize: 17),
    ],
  );
}

// ---------------------------------------------------------------------------
// Create video list
// ---------------------------------------------------------------------------

Future<VideoList?> showCreateVideoListDialog(BuildContext context, LumareelController controller) async {
  final titleController = TextEditingController();
  final descriptionController = TextEditingController();
  String? error;
  var busy = false;

  final result = await showDialog<VideoList>(
    context: context,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setState) {
          Future<void> submit() async {
            if (busy) return;
            if (titleController.text.trim().isEmpty) {
              setState(() => error = '请给列表起个名字');
              return;
            }
            setState(() {
              busy = true;
              error = null;
            });
            try {
              final list = await controller.createVideoList(
                titleController.text,
                description: descriptionController.text,
              );
              if (dialogContext.mounted) Navigator.of(dialogContext).pop(list);
            } catch (exception) {
              if (mountedDialog(dialogContext)) {
                setState(() {
                  busy = false;
                  error = '创建失败：$exception';
                });
              }
            }
          }

          return _dialogShell(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _dialogTitle(dialogContext, '新建视频列表', subtitle: '把想一起看的作品放在一起。创建后可在播放页把视频加入多个列表。'),
                const SizedBox(height: 15),
                TextField(
                  controller: titleController,
                  autofocus: true,
                  style: const TextStyle(fontSize: 14),
                  decoration: lInputDecoration('例如：周末片单、收藏、学习片段', label: '列表名称'),
                  onSubmitted: (_) => submit(),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: descriptionController,
                  style: const TextStyle(fontSize: 13),
                  decoration: lInputDecoration('可选，一句话说明这个列表', label: '简介'),
                  onSubmitted: (_) => submit(),
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(error!, style: const TextStyle(fontSize: 12, color: LColors.danger)),
                ],
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    LButton(label: '取消', onTap: busy ? null : () => Navigator.of(dialogContext).pop()),
                    const SizedBox(width: 8),
                    LButton(
                      label: busy ? '创建中…' : '创建列表',
                      icon: Icons.add_rounded,
                      kind: LButtonKind.primary,
                      onTap: busy ? null : submit,
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      );
    },
  );

  titleController.dispose();
  descriptionController.dispose();
  return result;
}

bool mountedDialog(BuildContext context) => context.mounted;

// ---------------------------------------------------------------------------
// Add / remove current media from video lists
// ---------------------------------------------------------------------------

Future<void> showAddToListDialog(BuildContext context, LumareelController controller, MediaItem media) async {
  final selected = controller.videoLists
      .where((list) => list.paths.any((path) => path == media.path))
      .map((list) => list.id)
      .toSet();
  final newTitleController = TextEditingController();
  var busy = false;
  String? error;

  await showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setState) {
          Future<void> save() async {
            if (busy) return;
            setState(() {
              busy = true;
              error = null;
            });
            try {
              await controller.setMediaLists(
                media.path,
                selected,
                newListTitle: newTitleController.text.trim().isEmpty ? null : newTitleController.text,
              );
              if (dialogContext.mounted) Navigator.of(dialogContext).pop();
            } catch (exception) {
              if (dialogContext.mounted) {
                setState(() {
                  busy = false;
                  error = '保存失败：$exception';
                });
              }
            }
          }

          return _dialogShell(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _dialogTitle(dialogContext, '加入视频列表', subtitle: '“${media.title}”可以同时属于多个视频列表；取消勾选即可从对应列表移除。'),
                const SizedBox(height: 12),
                if (controller.videoLists.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: LColors.panelSoft,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: LColors.line),
                    ),
                    child: const Text('还没有视频列表，可以在下面新建一个。', style: TextStyle(fontSize: 12.5, color: LColors.muted)),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 230),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: controller.videoLists.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 4),
                      itemBuilder: (context, index) {
                        final list = controller.videoLists[index];
                        final checked = selected.contains(list.id);
                        return Material(
                          color: checked ? LColors.accent.withValues(alpha: 0.07) : LColors.panelSoft,
                          borderRadius: BorderRadius.circular(9),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            mouseCursor: SystemMouseCursors.click,
                            onTap: () => setState(() {
                              if (checked) {
                                selected.remove(list.id);
                              } else {
                                selected.add(list.id);
                              }
                            }),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                              child: Row(
                                children: [
                                  Checkbox(
                                    value: checked,
                                    activeColor: LColors.accent,
                                    checkColor: LColors.onAccent,
                                    side: const BorderSide(color: LColors.muted2),
                                    onChanged: (value) => setState(() {
                                      if (value == true) {
                                        selected.add(list.id);
                                      } else {
                                        selected.remove(list.id);
                                      }
                                    }),
                                  ),
                                  const SizedBox(width: 2),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(list.title, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500)),
                                        Text('${list.count} 个视频${list.description.isEmpty ? '' : ' · ${list.description}'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: LColors.muted2)),
                                      ],
                                    ),
                                  ),
                                  if (checked) const Icon(Icons.check_rounded, size: 16, color: LColors.accent),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 12),
                TextField(
                  controller: newTitleController,
                  style: const TextStyle(fontSize: 13.5),
                  decoration: lInputDecoration('也可以新建一个列表并加入（可选）', label: '新建视频列表'),
                  onSubmitted: (_) => save(),
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(error!, style: const TextStyle(fontSize: 12, color: LColors.danger)),
                ],
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    LButton(label: '取消', onTap: busy ? null : () => Navigator.of(dialogContext).pop()),
                    const SizedBox(width: 8),
                    LButton(label: busy ? '保存中…' : '保存归属', icon: Icons.check_rounded, kind: LButtonKind.primary, onTap: busy ? null : save),
                  ],
                ),
              ],
            ),
          );
        },
      );
    },
  );

  newTitleController.dispose();
}

// ---------------------------------------------------------------------------
// Series drawer
// ---------------------------------------------------------------------------

Future<void> showSeriesDrawer(BuildContext context, LumareelController controller) async {
  final initialSeries = controller.currentSeries;
  if (initialSeries == null) return;
  final hostContext = context;

  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭剧集列表',
    barrierColor: const Color(0x99000000),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (dialogContext, _, __) {
      return Align(
        alignment: Alignment.centerRight,
        child: Material(
          color: LColors.panel,
          child: SizedBox(
            width: 390,
            height: double.infinity,
            child: ListenableBuilder(
              listenable: controller,
              builder: (context, _) {
                final series = controller.currentSeries;
                if (series == null) return const SizedBox.shrink();
                final currentIndex = controller.currentEpisodeIndex;
                return Container(
                  decoration: const BoxDecoration(
                    border: Border(left: BorderSide(color: LColors.line)),
                  ),
                  padding: const EdgeInsets.fromLTRB(18, 18, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('剧集列表', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.4, color: LColors.accent)),
                                const SizedBox(height: 5),
                                Text(series.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600, letterSpacing: -0.3)),
                                const SizedBox(height: 4),
                                Text(
                                  currentIndex >= 0 ? '第 ${currentIndex + 1} 集 / 共 ${series.episodeCount} 集 · 已看 ${series.watchedCount} 集' : '共 ${series.episodeCount} 集',
                                  style: const TextStyle(fontSize: 12, color: LColors.muted),
                                ),
                              ],
                            ),
                          ),
                          MiniIconButton(
                            icon: Icons.video_library_outlined,
                            tooltip: '全部剧集目录',
                            size: 30,
                            iconSize: 17,
                            onTap: () {
                              Navigator.of(dialogContext).pop();
                              Future<void>.delayed(const Duration(milliseconds: 180), () {
                                if (hostContext.mounted) showSeriesDirectory(hostContext, controller);
                              });
                            },
                          ),
                          const SizedBox(width: 4),
                          MiniIconButton(icon: Icons.close_rounded, tooltip: '关闭', onTap: () => Navigator.of(dialogContext).pop(), size: 30, iconSize: 18),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                        decoration: BoxDecoration(
                          color: LColors.panelSoft,
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(color: LColors.line),
                        ),
                        child: Row(
                          children: [
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('自动连播', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                                  SizedBox(height: 2),
                                  Text('本集结束后自动播放下一集；关闭后需手动选集', style: TextStyle(fontSize: 11.5, color: LColors.muted2)),
                                ],
                              ),
                            ),
                            Switch.adaptive(
                              value: controller.autoNext,
                              activeTrackColor: LColors.accent,
                              activeThumbColor: LColors.onAccent,
                              onChanged: controller.setAutoNext,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      Expanded(
                        child: ListView.separated(
                          padding: const EdgeInsets.only(bottom: 6),
                          itemCount: series.episodes.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 3),
                          itemBuilder: (context, index) {
                            final episode = series.episodes[index];
                            final isCurrent = episode.path == controller.current?.path;
                            final watched = episode.lastPositionMs > 1000 && !isCurrent;
                            return Material(
                              color: isCurrent ? LColors.accent.withValues(alpha: 0.08) : Colors.transparent,
                              borderRadius: BorderRadius.circular(10),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                mouseCursor: SystemMouseCursors.click,
                                onTap: () async {
                                  await controller.playSeriesEpisode(episode);
                                  if (dialogContext.mounted) Navigator.of(dialogContext).pop();
                                },
                                hoverColor: const Color(0x0FFFFFFF),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: isCurrent ? LColors.accent.withValues(alpha: 0.18) : Colors.transparent),
                                  ),
                                  child: Row(
                                    children: [
                                      SizedBox(
                                        width: 34,
                                        child: Text(
                                          '${(episode.episodeNumber ?? index + 1).toString().padLeft(2, '0')}',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: isCurrent ? LColors.accent : LColors.muted2,
                                            fontFeatures: const [FontFeature.tabularFigures()],
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(episode.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: isCurrent ? FontWeight.w600 : FontWeight.w500, color: isCurrent ? LColors.text : const Color(0xFFE3E5DE))),
                                            const SizedBox(height: 2),
                                            Text(
                                              episode.durationMs > 0 ? _clock(episode.durationMs) : '时长读取中',
                                              style: const TextStyle(fontSize: 11, color: LColors.muted2),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (isCurrent)
                                        const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.graphic_eq_rounded, size: 16, color: LColors.accent))
                                      else if (watched)
                                        const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.check_circle_outline_rounded, size: 16, color: LColors.mint)),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text('提示：把同一部剧的文件命名为“剧名 S01E01.mp4 / 剧名 第1集.mp4 / 剧名 EP01.mp4”，打开后会自动归入同一个剧集列表。', style: TextStyle(fontSize: 11.5, color: LColors.muted2, height: 1.55)),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );
    },
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final offset = Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic));
      return SlideTransition(position: offset, child: FadeTransition(opacity: animation, child: child));
    },
  );
}

/// Full series directory for the player page: every detected series and its
/// episodes in one on-demand drawer. When no series exist it shows naming tips
/// instead of making the "剧集目录" button silently do nothing.
Future<void> showSeriesDirectory(BuildContext context, LumareelController controller) async {
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭剧集目录',
    barrierColor: const Color(0x99000000),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (dialogContext, _, __) {
      return Align(
        alignment: Alignment.centerRight,
        child: Material(
          color: LColors.panel,
          child: SizedBox(
            width: 440,
            height: double.infinity,
            child: ListenableBuilder(
              listenable: controller,
              builder: (context, _) => _SeriesDirectoryPanel(
                controller: controller,
                onClose: () => Navigator.of(dialogContext).pop(),
              ),
            ),
          ),
        ),
      );
    },
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final offset = Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic));
      return SlideTransition(position: offset, child: FadeTransition(opacity: animation, child: child));
    },
  );
}

class _SeriesDirectoryPanel extends StatelessWidget {
  const _SeriesDirectoryPanel({required this.controller, required this.onClose});

  final LumareelController controller;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final seriesList = c.allSeries;
    return Container(
      decoration: const BoxDecoration(border: Border(left: BorderSide(color: LColors.line))),
      padding: const EdgeInsets.fromLTRB(18, 18, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('剧集目录', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.4, color: LColors.accent)),
                    const SizedBox(height: 5),
                    const Text('全部剧集', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600, letterSpacing: -0.3)),
                    const SizedBox(height: 4),
                    Text(
                      seriesList.isEmpty ? '还没有识别到剧集' : '共 ${seriesList.length} 部剧集 · 点击任意一集即可播放',
                      style: const TextStyle(fontSize: 12, color: LColors.muted),
                    ),
                  ],
                ),
              ),
              MiniIconButton(icon: Icons.close_rounded, tooltip: '关闭', onTap: onClose, size: 30, iconSize: 18),
            ],
          ),
          const SizedBox(height: 12),
          if (seriesList.isEmpty)
            Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        color: LColors.panelSoft,
                        shape: BoxShape.circle,
                        border: Border.all(color: LColors.line),
                      ),
                      child: const Icon(Icons.video_library_outlined, size: 24, color: LColors.muted),
                    ),
                    const SizedBox(height: 12),
                    const Text('还没有剧集', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    const Text(
                      '把同一部剧的文件命名为\n“剧名 S01E01.mp4 / 剧名 第1集.mp4 / 剧名 EP01.mp4”\n打开后会自动归入剧集目录。',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: LColors.muted, height: 1.6),
                    ),
                    const SizedBox(height: 12),
                    LButton(
                      label: '去视频列表页面',
                      icon: Icons.format_list_bulleted_rounded,
                      height: 32,
                      onTap: () {
                        onClose();
                        c.setSection(AppSection.lists);
                      },
                    ),
                  ],
                ),
              ),
            )
          else
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.only(bottom: 8),
                itemCount: seriesList.length,
                separatorBuilder: (_, __) => const Divider(height: 22, color: LColors.line),
                itemBuilder: (context, index) {
                  final series = seriesList[index];
                  final isCurrentSeries = c.currentSeries?.id == series.id;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: LColors.panelSoft,
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(color: isCurrentSeries ? LColors.accent.withValues(alpha: 0.45) : LColors.line),
                            ),
                            child: Icon(
                              Icons.video_library_outlined,
                              size: 17,
                              color: isCurrentSeries ? LColors.accent : LColors.muted,
                            ),
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(series.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                                const SizedBox(height: 2),
                                Text(
                                  '共 ${series.episodeCount} 集 · 已看 ${series.watchedCount} 集${isCurrentSeries ? ' · 正在播放' : ''}',
                                  style: TextStyle(fontSize: 11.5, color: isCurrentSeries ? LColors.accent : LColors.muted2),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      for (var i = 0; i < series.episodes.length; i++)
                        _SeriesDirectoryEpisode(
                          episode: series.episodes[i],
                          index: i,
                          isCurrent: series.episodes[i].path == c.current?.path,
                          onTap: () async {
                            await c.playSeriesEpisode(series.episodes[i]);
                            onClose();
                          },
                        ),
                    ],
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _SeriesDirectoryEpisode extends StatelessWidget {
  const _SeriesDirectoryEpisode({
    required this.episode,
    required this.index,
    required this.isCurrent,
    required this.onTap,
  });

  final MediaItem episode;
  final int index;
  final bool isCurrent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final watched = episode.lastPositionMs > 1000 && !isCurrent;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: isCurrent ? LColors.accent.withValues(alpha: 0.08) : Colors.transparent,
        borderRadius: BorderRadius.circular(9),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: SystemMouseCursors.click,
          onTap: onTap,
          hoverColor: const Color(0x0FFFFFFF),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: isCurrent ? LColors.accent.withValues(alpha: 0.18) : Colors.transparent),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 30,
                  child: Text(
                    '${(episode.episodeNumber ?? index + 1).toString().padLeft(2, '0')}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: isCurrent ? LColors.accent : LColors.muted2,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        episode.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: isCurrent ? FontWeight.w600 : FontWeight.w500,
                          color: isCurrent ? LColors.text : const Color(0xFFE3E5DE),
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        episode.durationMs > 0 ? _clock(episode.durationMs) : '时长读取中',
                        style: const TextStyle(fontSize: 10.5, color: LColors.muted2),
                      ),
                    ],
                  ),
                ),
                if (isCurrent)
                  const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.graphic_eq_rounded, size: 15, color: LColors.accent))
                else if (watched)
                  const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.check_circle_outline_rounded, size: 15, color: LColors.mint)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Manually groups a local video into an existing or new series (or removes it
/// from its series). Allows videos from different folders and arbitrary
/// filenames to become episodes of the same series.
Future<void> showSeriesMembershipDialog(
  BuildContext context,
  LumareelController controller,
  MediaItem media,
) async {
  if (media.isRemote) {
    controller.showNotice('在线播放的临时视频请先下载，再加入剧集');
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
        constraints: const BoxConstraints(maxWidth: 540),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: _SeriesMembershipForm(
            controller: controller,
            media: media,
            onClose: () => Navigator.of(dialogContext).pop(),
          ),
        ),
      ),
    ),
  );
}

class _SeriesMembershipForm extends StatefulWidget {
  const _SeriesMembershipForm({
    required this.controller,
    required this.media,
    required this.onClose,
  });

  final LumareelController controller;
  final MediaItem media;
  final VoidCallback onClose;

  @override
  State<_SeriesMembershipForm> createState() => _SeriesMembershipFormState();
}

class _SeriesMembershipFormState extends State<_SeriesMembershipForm> {
  late final TextEditingController _titleController;
  late final TextEditingController _episodeController;
  String? _selectedSeriesId;
  bool _createNew = false;
  bool _noSeries = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final media = widget.media;
    final seriesList = widget.controller.allSeries;
    Series? current;
    for (final series in seriesList) {
      if (series.id == media.seriesId) {
        current = series;
        break;
      }
    }
    if (current != null) {
      _selectedSeriesId = current.id;
      _createNew = false;
      _titleController = TextEditingController(text: current.title);
      _episodeController = TextEditingController(
        text: '${media.episodeNumber ?? _nextEpisode(current)}',
      );
      return;
    }
    if (seriesList.isNotEmpty) {
      _selectedSeriesId = seriesList.first.id;
      _createNew = false;
      _titleController = TextEditingController(text: media.title);
      _episodeController = TextEditingController(
        text: '${_nextEpisode(seriesList.first)}',
      );
      return;
    }
    _createNew = true;
    _selectedSeriesId = null;
    _titleController = TextEditingController(text: media.title);
    _episodeController = TextEditingController(text: '1');
  }

  @override
  void dispose() {
    _titleController.dispose();
    _episodeController.dispose();
    super.dispose();
  }

  int _nextEpisode(Series series) {
    var maxEpisode = 0;
    for (final episode in series.episodes) {
      final number = episode.episodeNumber ?? 0;
      if (number > maxEpisode) maxEpisode = number;
    }
    return maxEpisode + 1;
  }

  void _selectExisting(Series series) {
    setState(() {
      _selectedSeriesId = series.id;
      _createNew = false;
      _noSeries = false;
      _error = null;
      _titleController.text = series.title;
      _episodeController.text = '${_nextEpisode(series)}';
    });
  }

  void _selectNew() {
    setState(() {
      _selectedSeriesId = null;
      _createNew = true;
      _noSeries = false;
      _error = null;
      if (_titleController.text.trim().isEmpty ||
          _titleController.text.trim() == widget.media.title) {
        _titleController.text = widget.media.title;
      }
      _episodeController.text = '1';
    });
  }

  void _selectNone() {
    setState(() {
      _selectedSeriesId = null;
      _createNew = false;
      _noSeries = true;
      _error = null;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final c = widget.controller;
    final media = widget.media;
    try {
      if (_noSeries) {
        setState(() => _saving = true);
        await c.assignMediaToSeries(media, seriesId: null);
        if (mounted) widget.onClose();
        return;
      }
      final episode = int.tryParse(_episodeController.text.trim()) ?? 1;
      if (episode < 1) {
        setState(() => _error = '集数需要是大于 0 的数字');
        return;
      }
      if (_createNew) {
        final title = _titleController.text.trim();
        if (title.isEmpty) {
          setState(() => _error = '请输入剧集名称');
          return;
        }
        setState(() {
          _saving = true;
          _error = null;
        });
        await c.assignMediaToSeries(
          media,
          seriesId: 'series-${DateTime.now().microsecondsSinceEpoch}',
          seriesTitle: title,
          episodeNumber: episode,
        );
        if (mounted) widget.onClose();
        return;
      }
      final id = _selectedSeriesId;
      if (id == null) {
        setState(() => _error = '请选择一个剧集，或新建剧集');
        return;
      }
      String? title;
      for (final series in c.allSeries) {
        if (series.id == id) {
          title = series.title;
          break;
        }
      }
      setState(() {
        _saving = true;
        _error = null;
      });
      await c.assignMediaToSeries(
        media,
        seriesId: id,
        seriesTitle: title,
        episodeNumber: episode,
      );
      if (mounted) widget.onClose();
    } catch (exception) {
      debugPrint('assign series failed: $exception');
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '保存失败：$exception';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final media = widget.media;
    final seriesList = c.allSeries;
    final inSeries = media.seriesId != null;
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
                    '剧集分组',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.4,
                      color: LColors.accent,
                    ),
                  ),
                  const SizedBox(height: 5),
                  const Text(
                    '加入剧集',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    '把来自不同位置、不同文件名的视频手动归到同一部剧集；播放页右侧选集栏会按集数排列。',
                    style: TextStyle(fontSize: 12, color: LColors.muted, height: 1.5),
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
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
          decoration: BoxDecoration(
            color: LColors.panelSoft,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: LColors.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                media.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 2),
              Text(
                media.fileName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: LColors.muted2),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 190),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final series in seriesList)
                  _SeriesChoiceRow(
                    selected:
                        !_createNew && !_noSeries && _selectedSeriesId == series.id,
                    icon: Icons.video_library_outlined,
                    title: series.title,
                    subtitle: '共 ${series.episodeCount} 集 · 已看 ${series.watchedCount} 集',
                    onTap: () => _selectExisting(series),
                  ),
                _SeriesChoiceRow(
                  selected: _createNew && !_noSeries,
                  icon: Icons.add_rounded,
                  title: '新建剧集',
                  subtitle: '用一个新的剧集名称归组这些视频',
                  onTap: _selectNew,
                ),
                if (_createNew && !_noSeries)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(28, 4, 0, 6),
                    child: TextField(
                      controller: _titleController,
                      style: const TextStyle(fontSize: 13),
                      decoration: lInputDecoration('例如：我的收藏剧集', label: '剧集名称'),
                    ),
                  ),
                if (inSeries)
                  _SeriesChoiceRow(
                    selected: _noSeries,
                    icon: Icons.link_off_rounded,
                    title: '不加入剧集',
                    subtitle: '将当前视频从所在剧集中移除',
                    onTap: _selectNone,
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            const Text(
              '集数顺序',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 110,
              child: TextField(
                controller: _episodeController,
                enabled: !_noSeries,
                keyboardType: TextInputType.number,
                style: const TextStyle(fontSize: 13),
                decoration: lInputDecoration('1', label: '第几集'),
              ),
            ),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                '手动指定顺序，避免文件名不同导致排序混乱。',
                style: TextStyle(fontSize: 11, color: LColors.muted2, height: 1.4),
              ),
            ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: const TextStyle(fontSize: 12, color: LColors.danger)),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            LButton(label: '取消', onTap: widget.onClose),
            const Spacer(),
            LButton(
              label: _saving ? '保存中…' : '保存',
              icon: Icons.check_rounded,
              kind: LButtonKind.primary,
              onTap: _saving ? null : _save,
            ),
          ],
        ),
      ],
    );
  }
}

class _SeriesChoiceRow extends StatelessWidget {
  const _SeriesChoiceRow({
    required this.selected,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final bool selected;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Material(
        color: selected ? LColors.accent.withValues(alpha: 0.08) : LColors.panelSoft,
        borderRadius: BorderRadius.circular(9),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: SystemMouseCursors.click,
          onTap: onTap,
          hoverColor: const Color(0x0FFFFFFF),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: selected
                    ? LColors.accent.withValues(alpha: 0.28)
                    : LColors.line,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 17,
                  color: selected ? LColors.accent : LColors.muted2,
                ),
                const SizedBox(width: 8),
                Icon(icon, size: 16, color: selected ? LColors.accent : LColors.muted),
                const SizedBox(width: 7),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        style: const TextStyle(fontSize: 11, color: LColors.muted2),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Video list details
// ---------------------------------------------------------------------------

Future<void> showVideoListDetailDialog(BuildContext context, LumareelController controller, String listId) async {
  await showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setState) {
          VideoList? list;
          for (final candidate in controller.videoLists) {
            if (candidate.id == listId) list = candidate;
          }
          if (list == null) {
            return _dialogShell(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('这个视频列表已经不存在', style: TextStyle(fontSize: 14)),
                  const SizedBox(height: 12),
                  LButton(label: '关闭', onTap: () => Navigator.of(dialogContext).pop()),
                ],
              ),
            );
          }
          final currentList = list;
          final items = <MediaItem>[];
          for (final path in currentList.paths) {
            final item = controller.mediaAtPath(path);
            if (item != null) items.add(item);
          }
          return _dialogShell(
            width: 560,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _dialogTitle(dialogContext, currentList.title, subtitle: '${items.length} 个视频 · ${currentList.description.isEmpty ? '没有简介' : currentList.description}'),
                const SizedBox(height: 12),
                if (items.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 22),
                    child: Center(child: Text('这个列表还是空的。', style: TextStyle(fontSize: 13, color: LColors.muted))),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 320),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 4),
                      itemBuilder: (context, index) {
                        final item = items[index];
                        final isCurrent = controller.current?.path == item.path;
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          decoration: BoxDecoration(
                            color: isCurrent ? LColors.accent.withValues(alpha: 0.06) : LColors.panelSoft,
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(color: isCurrent ? LColors.accent.withValues(alpha: 0.16) : LColors.line),
                          ),
                          child: Row(
                            children: [
                              SizedBox(width: 22, child: Text('${index + 1}', style: const TextStyle(fontSize: 11.5, color: LColors.muted2))),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500)),
                                    Text(
                                      item.lastPositionMs > 1000 ? '上次看到 ${_clock(item.lastPositionMs)}${isCurrent ? ' · 正在播放' : ''}' : (isCurrent ? '正在播放' : '未开始'),
                                      style: const TextStyle(fontSize: 11.5, color: LColors.muted2),
                                    ),
                                  ],
                                ),
                              ),
                              MiniIconButton(
                                icon: Icons.play_arrow_rounded,
                                tooltip: '播放',
                                onTap: () async {
                                  await controller.playVideoList(currentList, startIndex: index);
                                  if (dialogContext.mounted) Navigator.of(dialogContext).pop();
                                },
                              ),
                              MiniIconButton(
                                icon: Icons.remove_circle_outline_rounded,
                                tooltip: '从列表移除',
                                onTap: () async {
                                  await controller.removeFromVideoList(currentList.id, item.path);
                                  setState(() {});
                                },
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    LButton(
                      label: '删除列表',
                      icon: Icons.delete_outline_rounded,
                      kind: LButtonKind.quiet,
                      onTap: items.isEmpty
                          ? () async {
                              await controller.deleteVideoList(currentList.id);
                              if (dialogContext.mounted) Navigator.of(dialogContext).pop();
                            }
                          : () async {
                              final confirmed = await showDialog<bool>(
                                context: dialogContext,
                                builder: (ctx) => AlertDialog(
                                  backgroundColor: LColors.panel,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: LColors.line)),
                                  title: const Text('删除视频列表？', style: TextStyle(fontSize: 17)),
                                  content: Text('只会删除列表「${currentList.title}」，不会删除媒体文件。', style: const TextStyle(fontSize: 13, color: LColors.muted)),
                                  actions: [
                                    LButton(label: '取消', onTap: () => Navigator.of(ctx).pop(false)),
                                    LButton(label: '删除', kind: LButtonKind.primary, onTap: () => Navigator.of(ctx).pop(true)),
                                  ],
                                ),
                              );
                              if (confirmed == true) {
                                await controller.deleteVideoList(currentList.id);
                                if (dialogContext.mounted) Navigator.of(dialogContext).pop();
                              }
                            },
                    ),
                    const Spacer(),
                    LButton(label: '关闭', onTap: () => Navigator.of(dialogContext).pop()),
                    const SizedBox(width: 8),
                    LButton(
                      label: '播放全部',
                      icon: Icons.play_arrow_rounded,
                      kind: LButtonKind.primary,
                      onTap: items.isEmpty
                          ? null
                          : () async {
                              await controller.playVideoList(currentList);
                              if (dialogContext.mounted) Navigator.of(dialogContext).pop();
                            },
                    ),
                  ],
                ),
              ],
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
