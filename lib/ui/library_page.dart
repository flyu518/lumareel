// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../models/media_item.dart';
import '../theme.dart';
import 'widgets.dart';

class LibraryPage extends StatelessWidget {
  const LibraryPage({super.key, required this.controller});

  final LumareelController controller;

  @override
  Widget build(BuildContext context) {
    final items = controller.libraryItems;
    if (items.isEmpty) return _LibraryEmpty(controller: controller);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text('全部作品', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            const SizedBox(width: 8),
            Text('${items.length} 部 · 最近播放优先', style: const TextStyle(fontSize: 12, color: LColors.muted)),
            const Spacer(),
            const LTag(label: '进度与字幕自动保存', color: LColors.mint, dot: true),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.only(bottom: 8),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 285,
              mainAxisExtent: 232,
              crossAxisSpacing: 14,
              mainAxisSpacing: 14,
            ),
            itemCount: items.length,
            itemBuilder: (context, index) => _LibraryCard(
              controller: controller,
              item: items[index],
              variant: index,
            ),
          ),
        ),
      ],
    );
  }
}

class _LibraryCard extends StatelessWidget {
  const _LibraryCard({required this.controller, required this.item, required this.variant});

  final LumareelController controller;
  final MediaItem item;
  final int variant;

  @override
  Widget build(BuildContext context) {
    final isCurrent = controller.current?.path == item.path;
    final progress = item.progress;
    return Material(
      color: LColors.panel,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => controller.openPath(item.path),
        hoverColor: const Color(0x0AFFFFFF),
        highlightColor: Colors.transparent,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: isCurrent ? LColors.lime.withValues(alpha: 0.28) : LColors.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 126,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    LumareelPoster(variant: variant),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Colors.black.withValues(alpha: 0.42)],
                          stops: const [0.4, 1],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 11,
                      top: 11,
                      child: _PosterBadge(label: isCurrent ? '正在播放' : '本地', accent: isCurrent ? LColors.lime : null),
                    ),
                    Positioned(
                      right: 8,
                      top: 8,
                      child: Tooltip(
                        message: '从媒体库移除（不删除本地文件）',
                        child: Material(
                          color: const Color(0x8A0A0C10),
                          shape: const CircleBorder(),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => controller.removeFromLibrary(item),
                            child: const SizedBox(width: 28, height: 28, child: Icon(Icons.close_rounded, size: 15, color: Color(0xCCFFFFFF))),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 11,
                      right: 11,
                      bottom: 9,
                      child: Row(
                        children: [
                          if (item.subtitlePath != null)
                            const _PosterBadge(label: '字幕已挂载', accent: LColors.mint, minWidth: 0),
                          const Spacer(),
                          Text(
                            item.lastPositionMs > 1000 ? '已看 ${(progress * 100).round()}%' : '未开始',
                            style: const TextStyle(fontSize: 11, color: Color(0xE6FFFFFF), fontWeight: FontWeight.w500),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(13, 10, 13, 11),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 3),
                      Text(item.fileName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: LColors.muted2)),
                      const Spacer(),
                      Row(
                        children: [
                          Icon(isCurrent ? Icons.graphic_eq_rounded : Icons.play_circle_outline_rounded, size: 14, color: isCurrent ? LColors.lime : LColors.muted),
                          const SizedBox(width: 5),
                          Text(
                            item.durationMs > 0 ? _formatDuration(item.durationMs) : '时长读取中',
                            style: const TextStyle(fontSize: 11.5, color: LColors.muted),
                          ),
                          const Spacer(),
                          if (item.lastPositionMs > 1000)
                            Text('续播 ${_formatDuration(item.lastPositionMs)}', style: const TextStyle(fontSize: 11.5, color: LColors.mint)),
                        ],
                      ),
                      const SizedBox(height: 7),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: item.lastPositionMs > 1000 ? progress : 0,
                          minHeight: 3,
                          backgroundColor: const Color(0x14FFFFFF),
                          valueColor: AlwaysStoppedAnimation<Color>(isCurrent ? LColors.lime : LColors.mint),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _formatDuration(int ms) {
    final total = ms ~/ 1000;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    String two(int n) => n.toString().padLeft(2, '0');
    return h > 0 ? '${two(h)}:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }
}

class _PosterBadge extends StatelessWidget {
  const _PosterBadge({required this.label, this.accent, this.minWidth = 0});

  final String label;
  final Color? accent;
  final double minWidth;

  @override
  Widget build(BuildContext context) {
    final color = accent ?? const Color(0xF5FFFFFF);
    return Container(
      constraints: BoxConstraints(minWidth: minWidth),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xA30A0C10),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (accent != null) ...[
            Container(width: 4, height: 4, decoration: BoxDecoration(color: accent, shape: BoxShape.circle)),
            const SizedBox(width: 4),
          ],
          Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, letterSpacing: 0.3, color: color.withValues(alpha: 0.95))),
        ],
      ),
    );
  }
}

class _LibraryEmpty extends StatelessWidget {
  const _LibraryEmpty({required this.controller});

  final LumareelController controller;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: LColors.limeSoft,
              shape: BoxShape.circle,
              border: Border.all(color: LColors.lime.withValues(alpha: 0.18)),
            ),
            child: const Icon(Icons.video_library_outlined, color: LColors.lime, size: 28),
          ),
          const SizedBox(height: 16),
          const Text('媒体库还是空的', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          const Text('打开本地视频后，会记住播放进度、字幕和列表位置。', style: TextStyle(fontSize: 13, color: LColors.muted)),
          const SizedBox(height: 18),
          LButton(
            label: '打开本地视频',
            icon: Icons.folder_open_rounded,
            kind: LButtonKind.primary,
            height: 40,
            onTap: controller.openFilePicker,
          ),
          const SizedBox(height: 10),
          const Text('下一步：视频列表、剧集列表与下载队列', style: TextStyle(fontSize: 12, color: LColors.muted2)),
        ],
      ),
    );
  }
}
