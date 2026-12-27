// ignore_for_file: deprecated_member_use

import 'dart:async';

import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../services/web_playback_resolver.dart';
import '../services/ytdlp_service.dart';
import '../theme.dart';
import 'widgets.dart';

enum _ResolveResultAction { cancel, playOnly, importAndPlay }

/// Resolves a pasted URL for playback. Keeps a persistent top-of-window
/// indicator while resolving (via controller.resolvingUrl), then shows a
/// result dialog: single video → play dialog; episode list → import prompt;
/// failure → error dialog with retry.
Future<void> resolveUrlForPlayback(
  BuildContext context,
  LumareelController controller,
  String rawUrl,
) async {
  final url = extractFirstUrl(rawUrl);
  if (url == null) {
    if (context.mounted) {
      await _showResolveErrorDialog(
        context,
        controller,
        rawUrl,
        '请粘贴一个有效的 http/https 视频链接。',
      );
    }
    return;
  }
  if (controller.isPlayingRemoteSource(url)) {
    controller.returnToCurrentPlayer();
    return;
  }
  final host = Uri.tryParse(url)?.host ?? url;
  controller.beginUrlResolve('正在解析链接：$host');
  ResolvedInfo? info;
  WebPlaybackSource? source;
  String? failure;
  try {
    info = await YtDlpService.resolve(url);
    if (!info.isPlaylist) {
      try {
        source = await WebPlaybackResolver.resolve(url);
      } catch (_) {
        source = null;
      }
    }
  } catch (exception) {
    failure = exception.toString().replaceFirst('YtDlpException: ', '');
  } finally {
    controller.endUrlResolve();
  }
  if (!context.mounted) return;
  if (failure != null || info == null) {
    await _showResolveErrorDialog(
      context,
      controller,
      rawUrl,
      failure ?? '解析失败，请检查链接与网络。',
    );
    return;
  }
  if (info.isPlaylist) {
    await _showPlaylistResultDialog(context, controller, info);
    return;
  }
  final episodes = source?.episodes ?? const <WebPlaybackEpisode>[];
  if (episodes.length > 1 && source != null) {
    await _showMultiEpisodeDialog(context, controller, url, info, source);
  } else {
    await _showSingleVideoDialog(context, controller, url, info, source);
  }
}

Future<void> _showSingleVideoDialog(
  BuildContext context,
  LumareelController controller,
  String url,
  ResolvedInfo info,
  WebPlaybackSource? source,
) async {
  final host = Uri.tryParse(url)?.host ?? '';
  final duration = info.durationMs;
  final meta = <String>[
    if (duration != null && duration > 0) _formatResolveDuration(duration),
    if (host.isNotEmpty) host,
    if (source?.streamUrl.toLowerCase().contains('.m3u8') == true) 'HLS',
  ];
  final play = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => Dialog(
      backgroundColor: LColors.panel,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: LColors.line),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.check_circle_outline_rounded,
                    size: 20,
                    color: LColors.mint,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      '解析完成 · 单集视频',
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
                    onTap: () => Navigator.of(dialogContext).pop(false),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                info.title.trim().isEmpty ? '在线视频' : info.title.trim(),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  height: 1.35,
                ),
              ),
              if (meta.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  meta.join(' · '),
                  style: const TextStyle(fontSize: 12, color: LColors.muted),
                ),
              ],
              const SizedBox(height: 12),
              const Text(
                '点击播放后在线流式播放；需要保存完整视频时，请把同一链接粘贴到下载页解析并选择格式。',
                style: TextStyle(
                  fontSize: 12,
                  color: LColors.muted2,
                  height: 1.55,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  const Spacer(),
                  LButton(
                    label: '取消',
                    onTap: () => Navigator.of(dialogContext).pop(false),
                  ),
                  const SizedBox(width: 8),
                  LButton(
                    label: '播放',
                    icon: Icons.play_arrow_rounded,
                    kind: LButtonKind.primary,
                    onTap: () => Navigator.of(dialogContext).pop(true),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
  if (play == true && context.mounted) {
    await controller.playRemoteUrl(
      title: info.title,
      webpageUrl: url,
      streamUrl: source?.streamUrl ?? info.playUrl ?? info.resolvedUrl,
    );
  }
}

Future<void> _showMultiEpisodeDialog(
  BuildContext context,
  LumareelController controller,
  String url,
  ResolvedInfo info,
  WebPlaybackSource source,
) async {
  final episodes = source.episodes;
  final seriesTitle = (source.seriesTitle ?? '').trim().isNotEmpty
      ? source.seriesTitle!.trim()
      : (info.title.trim().isEmpty ? '网页剧集' : info.title.trim());
  final host = Uri.tryParse(url)?.host ?? '';
  final action = await showDialog<_ResolveResultAction>(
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
          child: Column(
            mainAxisSize: MainAxisSize.min,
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
                  const Expanded(
                    child: Text(
                      '解析完成 · 多集视频',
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
                    onTap: () => Navigator.of(dialogContext).pop(
                      _ResolveResultAction.cancel,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                seriesTitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '共 ${episodes.length} 集${host.isEmpty ? '' : ' · 来源 $host'}',
                style: const TextStyle(fontSize: 12, color: LColors.muted),
              ),
              const SizedBox(height: 12),
              const Text(
                '导入会创建同名视频列表，并把全部集数作为远程条目加入媒体库，不会自动下载视频。播放时右侧选集按每 100 集分组，只显示集号；之后可在「视频列表」里再次打开。',
                style: TextStyle(
                  fontSize: 12,
                  color: LColors.muted2,
                  height: 1.55,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  const Spacer(),
                  LButton(
                    label: '取消',
                    onTap: () => Navigator.of(dialogContext).pop(
                      _ResolveResultAction.cancel,
                    ),
                  ),
                  const SizedBox(width: 8),
                  LButton(
                    label: '只播放当前集',
                    onTap: () => Navigator.of(dialogContext).pop(
                      _ResolveResultAction.playOnly,
                    ),
                  ),
                  const SizedBox(width: 8),
                  LButton(
                    label: '导入并播放',
                    icon: Icons.playlist_add_check_rounded,
                    kind: LButtonKind.primary,
                    onTap: () => Navigator.of(dialogContext).pop(
                      _ResolveResultAction.importAndPlay,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
  if (action == null || action == _ResolveResultAction.cancel) return;
  if (!context.mounted) return;
  String? importError;
  String? importedTitle;
  if (action == _ResolveResultAction.importAndPlay) {
    try {
      final list = await controller.importRemoteSeries(source);
      importedTitle = list.title;
    } catch (exception) {
      importError = exception.toString().replaceFirst(
        'WebPlaybackException: ',
        '',
      );
    }
  }
  if (!context.mounted) return;
  if (importError != null) {
    await _showResolveErrorDialog(
      context,
      controller,
      url,
      '剧集导入失败：$importError',
    );
    if (!context.mounted) return;
  }
  await controller.playRemoteUrl(
    title: info.title,
    webpageUrl: url,
    streamUrl: source.streamUrl,
  );
  if (importedTitle != null) {
    controller.showNotice(
      '已导入 ${episodes.length} 集到视频列表《$importedTitle》，正在播放当前集',
    );
  }
}

Future<void> _showPlaylistResultDialog(
  BuildContext context,
  LumareelController controller,
  ResolvedInfo info,
) async {
  final goDownloads = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => Dialog(
      backgroundColor: LColors.panel,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: LColors.line),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(
                    Icons.checklist_rounded,
                    size: 20,
                    color: LColors.accent,
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '解析完成 · 视频列表',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                info.title.trim().isEmpty ? '视频列表' : info.title.trim(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '共 ${info.entries.length} 个视频',
                style: const TextStyle(fontSize: 12, color: LColors.muted),
              ),
              const SizedBox(height: 12),
              const Text(
                '这个链接由 yt-dlp 识别为视频列表。请到下载页点击「解析格式」，再勾选要下载的条目。',
                style: TextStyle(
                  fontSize: 12,
                  color: LColors.muted2,
                  height: 1.55,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  const Spacer(),
                  LButton(
                    label: '取消',
                    onTap: () => Navigator.of(dialogContext).pop(false),
                  ),
                  const SizedBox(width: 8),
                  LButton(
                    label: '去下载页选择',
                    icon: Icons.download_rounded,
                    kind: LButtonKind.primary,
                    onTap: () => Navigator.of(dialogContext).pop(true),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
  if (goDownloads == true) {
    controller.setSection(AppSection.downloads);
  }
}

/// Persistent error dialog used by URL parsing and download-preparation flows.
/// Returns true when the user chooses retry.
Future<bool> showUrlFlowErrorDialog(
  BuildContext context, {
  required String title,
  required String message,
  String retryLabel = '重试',
}) async {
  final retry = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => Dialog(
      backgroundColor: LColors.panel,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: LColors.line),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    size: 20,
                    color: LColors.danger,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 240),
                child: SingleChildScrollView(
                  child: SelectableText(
                    message.trim().isEmpty ? '无法解析这个链接。' : message.trim(),
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: LColors.muted,
                      height: 1.55,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  const Spacer(),
                  LButton(
                    label: '关闭',
                    onTap: () => Navigator.of(dialogContext).pop(false),
                  ),
                  const SizedBox(width: 8),
                  LButton(
                    label: retryLabel,
                    icon: Icons.refresh_rounded,
                    kind: LButtonKind.primary,
                    onTap: () => Navigator.of(dialogContext).pop(true),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
  return retry == true;
}

Future<void> _showResolveErrorDialog(
  BuildContext context,
  LumareelController controller,
  String rawUrl,
  String message,
) async {
  final retry = await showUrlFlowErrorDialog(
    context,
    title: '解析失败',
    message: message,
  );
  if (retry && context.mounted) {
    unawaited(resolveUrlForPlayback(context, controller, rawUrl));
  }
}

String _formatResolveDuration(double? durationMs) {
  if (durationMs == null || durationMs <= 0) return '';
  final total = (durationMs / 1000).round();
  final hours = total ~/ 3600;
  final minutes = (total % 3600) ~/ 60;
  final seconds = total % 60;
  String two(int value) => value.toString().padLeft(2, '0');
  return hours > 0
      ? '$hours:${two(minutes)}:${two(seconds)}'
      : '${two(minutes)}:${two(seconds)}';
}
