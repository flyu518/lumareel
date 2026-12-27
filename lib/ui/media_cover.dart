// ignore_for_file: deprecated_member_use

import 'dart:io';

import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../models/media_item.dart';
import '../services/media_cover.dart' show displayedProgressFrameMs;
import 'widgets.dart';

/// Shows the real frame extracted from a local video, with the old generated
/// poster as a graceful fallback while the cover is being produced.
class MediaCover extends StatefulWidget {
  const MediaCover({
    super.key,
    required this.controller,
    required this.item,
    this.fallbackVariant = 0,
    this.fit = BoxFit.cover,
    this.useProgressFrame = true,
  });

  final LumareelController controller;
  final MediaItem item;
  final int fallbackVariant;
  final BoxFit fit;
  /// When true, an in-progress video shows the frame at its current playback
  /// progress instead of the configured cover. Unplayed and finished videos
  /// always show the configured cover.
  final bool useProgressFrame;

  @override
  State<MediaCover> createState() => _MediaCoverState();
}

class _MediaCoverState extends State<MediaCover> {
  String? _path;
  String _key = '';
  int _revision = -1;
  int _token = 0;
  /// Progress frame currently displayed by this thumbnail. It is kept while
  /// the current video plays so the picture stays still instead of switching
  /// to a freshly extracted frame on every progress bucket.
  int? _progressMs;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant MediaCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.path != widget.item.path) {
      _progressMs = null;
    }
    final progressMs = _displayedProgressMs(widget.item);
    final key = _keyFor(widget.item, progressMs);
    if (key != _key ||
        widget.controller.coverRevision != _revision ||
        oldWidget.item.path != widget.item.path ||
        oldWidget.useProgressFrame != widget.useProgressFrame) {
      _load();
    }
  }

  int? _displayedProgressMs(MediaItem item) {
    final controller = widget.controller;
    return displayedProgressFrameMs(
      item: item,
      isCurrent: controller.current?.path == item.path,
      isPlaying: controller.playing,
      frozenMs: _progressMs,
      useProgressFrame: widget.useProgressFrame,
    );
  }

  String _keyFor(MediaItem item, int? progressMs) {
    return '${item.path}|${item.coverMs}|${item.durationMs}|${item.transient}|${progressMs ?? 'cover'}';
  }

  Future<void> _load() async {
    final item = widget.item;
    final revision = widget.controller.coverRevision;
    final progressMs = _displayedProgressMs(item);
    final key = _keyFor(item, progressMs);
    _key = key;
    _revision = revision;
    _progressMs = progressMs;
    final token = ++_token;
    if (item.isRemote || item.transient) {
      if (mounted) setState(() => _path = null);
      return;
    }
    var path = progressMs == null
        ? null
        : await widget.controller.progressCoverFor(item, progressMs);
    path ??= await widget.controller.coverFor(item);
    if (!mounted || token != _token) return;
    if (path != _path) {
      setState(() => _path = path);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fallback = LumareelPoster(
      variant: widget.fallbackVariant,
      fit: widget.fit,
    );
    final path = _path;
    return Stack(
      fit: StackFit.expand,
      children: [
        fallback,
        AnimatedOpacity(
          opacity: path == null ? 0 : 1,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          child: path == null
              ? const SizedBox.shrink()
              : Image.file(
                  File(path),
                  key: ValueKey(path),
                  fit: widget.fit,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => fallback,
                ),
        ),
      ],
    );
  }
}
