// ignore_for_file: deprecated_member_use

import 'dart:io';

import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../models/media_item.dart';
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
  });

  final LumareelController controller;
  final MediaItem item;
  final int fallbackVariant;
  final BoxFit fit;

  @override
  State<MediaCover> createState() => _MediaCoverState();
}

class _MediaCoverState extends State<MediaCover> {
  String? _path;
  String _key = '';
  int _revision = -1;
  int _token = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant MediaCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    final key =
        '${widget.item.path}|${widget.item.coverMs}|${widget.item.durationMs}|${widget.item.transient}';
    if (key != _key ||
        widget.controller.coverRevision != _revision ||
        oldWidget.item.path != widget.item.path) {
      _load();
    }
  }

  Future<void> _load() async {
    final item = widget.item;
    final revision = widget.controller.coverRevision;
    final key =
        '${item.path}|${item.coverMs}|${item.durationMs}|${item.transient}';
    _key = key;
    _revision = revision;
    final token = ++_token;
    if (item.isRemote || item.transient) {
      if (mounted) setState(() => _path = null);
      return;
    }
    final path = await widget.controller.coverFor(item);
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
