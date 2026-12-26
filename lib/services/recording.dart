import 'package:path/path.dart' as p;

/// Builds the ffmpeg command line for exporting the recorded playback span.
///
/// Recording a clip re-encodes the source from [startMs] to [endMs] so the cut
/// is frame-accurate and playable everywhere (H.264/AAC MP4 or animated GIF).
/// When [subtitlePath] is supplied, the subtitle is burned in with libass; the
/// process must run with [RecordingPlan.workingDirectory] so the subtitle can
/// be referenced by basename and avoid Windows drive-letter escaping issues.
class RecordingPlan {
  const RecordingPlan({required this.args, this.workingDirectory});

  final List<String> args;
  final String? workingDirectory;

  factory RecordingPlan.build({
    required String input,
    required String target,
    required int startMs,
    required int endMs,
    required String format,
    String? subtitlePath,
  }) {
    if (endMs <= startMs) {
      throw ArgumentError('endMs must be greater than startMs');
    }
    final start = (startMs / 1000).toStringAsFixed(3);
    final duration = ((endMs - startMs) / 1000).toStringAsFixed(3);
    final args = <String>[
      '-hide_banner',
      '-loglevel',
      'error',
      '-y',
      '-ss',
      start,
      '-i',
      input,
      '-t',
      duration,
    ];
    String? workingDirectory;
    String? subtitleFilter;
    if (subtitlePath != null && subtitlePath.isNotEmpty) {
      final basename = p.basename(subtitlePath).replaceAll("'", r"\'");
      workingDirectory = p.dirname(subtitlePath);
      subtitleFilter = "subtitles=filename='$basename'";
    }

    if (format == 'gif') {
      final filters = <String>[
        ?subtitleFilter,
        'fps=12',
        'scale=480:-2:flags=lanczos',
        'split[s0][s1];[s0]palettegen[p];[s1][p]paletteuse',
      ];
      args.addAll(['-an', '-vf', filters.join(','), '-loop', '0', target]);
    } else {
      if (subtitleFilter != null) {
        args.addAll(['-vf', subtitleFilter]);
      }
      args.addAll([
        '-map',
        '0:v:0?',
        '-map',
        '0:a:0?',
        '-c:v',
        'libx264',
        '-preset',
        'veryfast',
        '-crf',
        '22',
        '-pix_fmt',
        'yuv420p',
        '-c:a',
        'aac',
        '-b:a',
        '160k',
        '-movflags',
        '+faststart',
        target,
      ]);
    }
    return RecordingPlan(args: args, workingDirectory: workingDirectory);
  }
}

/// Produces a filesystem-safe file name such as `demo_20260102_153045.mp4`.
String recordingOutputName(String title, DateTime at, String format) {
  var safe = title.replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_').trim();
  if (safe.isEmpty) safe = 'clip';
  if (safe.length > 40) safe = safe.substring(0, 40).trim();
  String two(int value) => value.toString().padLeft(2, '0');
  final stamp =
      '${at.year}${two(at.month)}${two(at.day)}_${two(at.hour)}${two(at.minute)}${two(at.second)}';
  final extension = format == 'gif' ? 'gif' : 'mp4';
  return '${safe}_$stamp.$extension';
}
