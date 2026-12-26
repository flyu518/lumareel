class SubtitleSegment {
  const SubtitleSegment({required this.startMs, required this.endMs, required this.text});

  final int startMs;
  final int endMs;
  final String text;
}

String _clock(int ms) {
  final total = ms < 0 ? 0 : ms;
  final h = total ~/ 3600000;
  final m = (total % 3600000) ~/ 60000;
  final s = (total % 60000) ~/ 1000;
  final milli = total % 1000;
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(h)}:${two(m)}:${two(s)},${milli.toString().padLeft(3, '0')}';
}

String formatSrt(List<SubtitleSegment> segments) {
  final buffer = StringBuffer();
  for (var i = 0; i < segments.length; i++) {
    final segment = segments[i];
    buffer.writeln('${i + 1}');
    buffer.writeln('${_clock(segment.startMs)} --> ${_clock(segment.endMs)}');
    buffer.writeln(segment.text.trim());
    buffer.writeln();
  }
  return buffer.toString();
}

String languageTag(String language) {
  switch (language) {
    case '简体中文':
      return 'zh';
    case '繁體中文':
      return 'zh-TW';
    case 'English':
      return 'en';
    case '日本語':
      return 'ja';
    case '한국어':
      return 'ko';
    default:
      return 'translated';
  }
}
