import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/subtitle_cue.dart';
import 'subtitle_filter.dart';

class SubtitleTrack {
  const SubtitleTrack({
    required this.name,
    required this.cues,
    this.path,
  });

  final String name;
  final String? path;
  final List<SubtitleCue> cues;
}

/// Parses an SRT document into cues sorted by start time.
///
/// Supports BOM, CRLF, comma/dot millisecond separators, multi-line cues and
/// basic HTML/SRT markup stripping.
List<SubtitleCue> parseSrt(String source) {
  var text = source.replaceFirst('\uFEFF', '').replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final blocks = text.split(RegExp(r'\n{2,}'));
  final timing = RegExp(
    r'(\d{1,3}):(\d{2}):(\d{2})[.,](\d{1,3})\s*-->\s*(\d{1,3}):(\d{2}):(\d{2})[.,](\d{1,3})',
  );
  final cues = <SubtitleCue>[];

  for (final block in blocks) {
    final lines = block.split('\n');
    if (lines.isEmpty) continue;

    var timingIndex = -1;
    RegExpMatch? match;
    for (var i = 0; i < lines.length; i++) {
      final m = timing.firstMatch(lines[i]);
      if (m != null) {
        timingIndex = i;
        match = m;
        break;
      }
    }
    if (match == null) continue;

    final startMs = _toMs(match.group(1)!, match.group(2)!, match.group(3)!, match.group(4)!);
    final endMs = _toMs(match.group(5)!, match.group(6)!, match.group(7)!, match.group(8)!);
    final textLines = lines
        .skip(timingIndex + 1)
        .map(_cleanLine)
        .where((line) => line.isNotEmpty)
        .toList();

    if (textLines.isEmpty || endMs <= startMs) continue;
    cues.add(SubtitleCue(startMs: startMs, endMs: endMs, text: textLines.join('\n')));
  }

  cues.sort((a, b) => a.startMs.compareTo(b.startMs));
  return cues;
}

int _toMs(String h, String m, String s, String frac) {
  var f = frac;
  if (f.length == 1) f = '${f}00';
  if (f.length == 2) f = '${f}0';
  if (f.length > 3) f = f.substring(0, 3);
  return int.parse(h) * 3600000 + int.parse(m) * 60000 + int.parse(s) * 1000 + int.parse(f);
}

String _cleanLine(String raw) {
  var line = raw.trim();
  line = line.replaceAll(RegExp(r'<[^>]+>'), '');
  line = line.replaceAll(RegExp(r'\{\\[^}]*\}'), '');
  return line.trim();
}

/// Loads any SRT file from disk. Returns null when it cannot be read or parsed.
Future<SubtitleTrack?> loadSubtitleFile(
  String path, {
  SubtitleOptimizationProfile? profile,
}) async {
  try {
    final file = File(path);
    if (!await file.exists()) return null;
    final cues = filterSubtitleCues(
      parseSrt(await file.readAsString()),
      profile: profile,
    );
    if (cues.isEmpty) return null;
    return SubtitleTrack(name: p.basename(path), cues: cues, path: path);
  } catch (_) {
    return null;
  }
}

/// Finds a sidecar SRT next to [videoPath], preferring a bilingual/translated
/// file over the raw original.
Future<SubtitleTrack?> findSidecarSubtitle(
  String videoPath, {
  SubtitleOptimizationProfile? profile,
}) async {
  final base = p.withoutExtension(videoPath);
  final candidates = [
    '$base.dual.srt',
    '$base.zh.srt',
    '$base.zh-CN.srt',
    '$base.srt',
    '$base.en.srt',
  ];
  for (final candidate in candidates) {
    if (await File(candidate).exists()) {
      final track = await loadSubtitleFile(candidate, profile: profile);
      if (track != null) return track;
    }
  }
  return null;
}
