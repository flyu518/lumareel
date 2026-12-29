// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../models/bookmark.dart';
import '../models/media_item.dart';
import '../theme.dart';
import 'draggable_dialog.dart';
import 'widgets.dart';

String _bookmarkClock(int ms) {
  final total = ms < 0 ? 0 : ms ~/ 1000;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '${two(h)}:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

InputDecoration _fieldDecoration(String hint) => InputDecoration(
  hintText: hint,
  hintStyle: const TextStyle(fontSize: 12, color: LColors.muted2),
  filled: true,
  fillColor: const Color(0xFF121417),
  counterText: '',
  contentPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
  border: OutlineInputBorder(
    borderRadius: BorderRadius.circular(9),
    borderSide: const BorderSide(color: LColors.line),
  ),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(9),
    borderSide: const BorderSide(color: LColors.line),
  ),
  focusedBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(9),
    borderSide: BorderSide(color: LColors.accent.withValues(alpha: 0.5)),
  ),
);

Future<String?> _promptBookmarkNote(
  BuildContext context,
  String initial,
) async {
  final controller = TextEditingController(text: initial);
  final result = await showDialog<String>(
    context: context,
    builder: (dialogContext) {
      return DraggableDialog(
        backgroundColor: LColors.panel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: LColors.line),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '编辑书签备注',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: controller,
                  autofocus: true,
                  maxLength: 120,
                  style: const TextStyle(fontSize: 13),
                  decoration: _fieldDecoration('写点备注，例如：这个镜头 / 重点讲解'),
                  onSubmitted: (value) =>
                      Navigator.of(dialogContext).pop(value),
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    LButton(
                      label: '取消',
                      height: 32,
                      kind: LButtonKind.quiet,
                      onTap: () => Navigator.of(dialogContext).pop(),
                    ),
                    const SizedBox(width: 8),
                    LButton(
                      label: '保存',
                      icon: Icons.check_rounded,
                      height: 32,
                      kind: LButtonKind.primary,
                      onTap: () =>
                          Navigator.of(dialogContext).pop(controller.text),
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
  controller.dispose();
  return result;
}

Future<void> showBookmarksDialog(
  BuildContext context,
  LumareelController controller, {
  MediaItem? media,
}) async {
  final target = media ?? controller.current;
  if (target == null) {
    controller.setSection(AppSection.player);
    return;
  }
  final isCurrent = controller.current?.path == target.path;
  final noteController = TextEditingController(
    text: isCurrent
        ? controller.activeCue?.text.replaceAll('\n', ' ').trim() ?? ''
        : '',
  );
  final timeController = TextEditingController(text: '00:00');
  String? error;

  await showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setState) {
          Future<void> addBookmark() async {
            Bookmark? created;
            if (isCurrent) {
              created = await controller.addBookmark(note: noteController.text);
            } else {
              final parsed = _parseBookmarkClock(timeController.text);
              if (parsed == null) {
                setState(() => error = '时间格式请输入 mm:ss 或 hh:mm:ss');
                return;
              }
              if (target.durationMs > 0 && parsed > target.durationMs) {
                setState(() => error = '时间不能超过视频时长');
                return;
              }
              created = await controller.addBookmarkFor(
                target,
                timeMs: parsed,
                note: noteController.text,
              );
            }
            if (!dialogContext.mounted) return;
            if (created == null) {
              setState(() => error = controller.notice ?? '无法添加书签');
            } else {
              noteController.clear();
              setState(() => error = null);
            }
          }

          Future<void> editNote(Bookmark bookmark) async {
            final result = await _promptBookmarkNote(
              dialogContext,
              bookmark.note,
            );
            if (result == null) return;
            await controller.updateBookmarkNote(bookmark.id, result);
            if (dialogContext.mounted) setState(() {});
          }

          Future<void> deleteBookmark(Bookmark bookmark) async {
            await controller.deleteBookmark(bookmark.id);
            if (dialogContext.mounted) setState(() {});
          }

          Future<void> jump(Bookmark bookmark) async {
            Navigator.of(dialogContext).pop();
            if (isCurrent) {
              await controller.seekToBookmark(bookmark);
            } else {
              await controller.openPathAt(target, bookmark.timeMs);
            }
          }

          final maxHeight = (MediaQuery.sizeOf(context).height - 80).clamp(
            360.0,
            720.0,
          );
          final bookmarks = isCurrent
              ? controller.bookmarks
              : controller.bookmarksFor(target);
          return DraggableDialog(
            backgroundColor: LColors.panel,
            insetPadding: const EdgeInsets.all(24),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: const BorderSide(color: LColors.line),
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 540, maxHeight: maxHeight),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 14, 10, 12),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.bookmarks_outlined,
                          size: 19,
                          color: LColors.accent,
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          '书签与时间标记',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 8),
                        LTag(
                          label: bookmarks.isEmpty
                              ? '暂无'
                              : '${bookmarks.length} 个',
                          color: bookmarks.isEmpty
                              ? LColors.muted
                              : LColors.mint,
                          dot: bookmarks.isNotEmpty,
                        ),
                        const Spacer(),
                        MiniIconButton(
                          icon: Icons.close_rounded,
                          tooltip: '关闭',
                          onTap: () => Navigator.of(dialogContext).pop(),
                          size: 28,
                          iconSize: 17,
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: LColors.line),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            target.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: LColors.muted,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            isCurrent
                                ? '当前播放位置 ${_bookmarkClock(controller.position.inMilliseconds)}${target.isRemote ? ' · 在线播放不保存书签' : ''}'
                                : '为这个视频管理书签；添加时请填写时间（mm:ss）${target.isRemote ? ' · 在线播放不保存书签' : ''}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: LColors.muted2,
                            ),
                          ),
                          const SizedBox(height: 11),
                          Row(
                            children: [
                              if (!isCurrent) ...[
                                SizedBox(
                                  width: 86,
                                  child: TextField(
                                    controller: timeController,
                                    style: const TextStyle(fontSize: 12.5),
                                    decoration: _fieldDecoration('00:00'),
                                  ),
                                ),
                                const SizedBox(width: 8),
                              ],
                              Expanded(
                                child: TextField(
                                  controller: noteController,
                                  maxLength: 120,
                                  style: const TextStyle(fontSize: 12.5),
                                  decoration: _fieldDecoration(
                                    isCurrent ? '备注（可选，留空时自动使用当前字幕）' : '备注（可选）',
                                  ),
                                  onSubmitted: (_) => addBookmark(),
                                ),
                              ),
                              const SizedBox(width: 8),
                              LButton(
                                label: isCurrent
                                    ? '在 ${_bookmarkClock(controller.position.inMilliseconds)} 添加'
                                    : '添加书签',
                                icon: Icons.bookmark_add_outlined,
                                height: 38,
                                kind: LButtonKind.primary,
                                onTap: target.isRemote ? null : addBookmark,
                              ),
                            ],
                          ),
                          if (error != null) ...[
                            const SizedBox(height: 6),
                            Text(
                              error!,
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: LColors.danger,
                              ),
                            ),
                          ],
                          const SizedBox(height: 6),
                          if (bookmarks.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 34),
                              child: Center(
                                child: Column(
                                  children: [
                                    const Icon(
                                      Icons.bookmark_border_rounded,
                                      size: 36,
                                      color: LColors.muted2,
                                    ),
                                    const SizedBox(height: 10),
                                    const Text(
                                      '还没有书签',
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w500,
                                        color: LColors.muted,
                                      ),
                                    ),
                                    const SizedBox(height: 5),
                                    Text(
                                      target.isRemote
                                          ? '在线播放暂不支持保存书签；下载到本地后即可标记。'
                                          : '播放到想记住的位置，点上方「添加」或按 M。',
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        color: LColors.muted2,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          else
                            for (final bookmark in bookmarks)
                              _BookmarkRow(
                                bookmark: bookmark,
                                active:
                                    isCurrent &&
                                    (controller.position.inMilliseconds -
                                                bookmark.timeMs)
                                            .abs() <
                                        800,
                                onJump: () => jump(bookmark),
                                onEdit: () => editNote(bookmark),
                                onDelete: () => deleteBookmark(bookmark),
                              ),
                          const SizedBox(height: 8),
                          const Text(
                            '快捷键 M 在当前时间添加书签；书签保存在本地 SQLite，并显示在进度条上。',
                            style: TextStyle(
                              fontSize: 11,
                              color: LColors.muted2,
                              height: 1.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
  noteController.dispose();
  timeController.dispose();
}

int? _parseBookmarkClock(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  final parts = text.split(':');
  if (parts.length > 3) return null;
  var seconds = 0;
  for (final part in parts) {
    final value = int.tryParse(part.trim());
    if (value == null || value < 0) return null;
    seconds = seconds * 60 + value;
  }
  return seconds * 1000;
}

class _BookmarkRow extends StatelessWidget {
  const _BookmarkRow({
    required this.bookmark,
    required this.active,
    required this.onJump,
    required this.onEdit,
    required this.onDelete,
  });

  final Bookmark bookmark;
  final bool active;
  final VoidCallback onJump;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final hasNote = bookmark.note.trim().isNotEmpty;
    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.fromLTRB(8, 7, 4, 7),
      decoration: BoxDecoration(
        color: active ? const Color(0x246FBAFF) : LColors.panelSoft,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: active ? LColors.accent.withValues(alpha: 0.22) : LColors.line,
        ),
      ),
      child: Row(
        children: [
          Material(
            color: const Color(0xFF1D2024),
            borderRadius: BorderRadius.circular(7),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              mouseCursor: SystemMouseCursors.click,
              onTap: onJump,
              child: Container(
                height: 28,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                alignment: Alignment.center,
                child: Text(
                  _bookmarkClock(bookmark.timeMs),
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFE8E2D0),
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              hasNote ? bookmark.note : '未命名书签',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                color: hasNote ? LColors.text : LColors.muted2,
                height: 1.35,
              ),
            ),
          ),
          MiniIconButton(
            icon: Icons.play_arrow_rounded,
            tooltip: '跳转到书签',
            onTap: onJump,
            size: 28,
            iconSize: 17,
            color: LColors.accent,
          ),
          MiniIconButton(
            icon: Icons.edit_outlined,
            tooltip: '编辑备注',
            onTap: onEdit,
            size: 28,
            iconSize: 15,
          ),
          MiniIconButton(
            icon: Icons.delete_outline_rounded,
            tooltip: '删除书签',
            onTap: onDelete,
            size: 28,
            iconSize: 16,
            color: LColors.danger,
          ),
        ],
      ),
    );
  }
}
