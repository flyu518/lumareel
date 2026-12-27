import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'web_playback_resolver.dart';

class FormatOption {
  const FormatOption({
    required this.selector,
    required this.label,
    required this.ext,
    this.height,
    this.sizeBytes,
    this.requiresFfmpeg = false,
  });

  final String selector;
  final String label;
  final String ext;
  final int? height;
  final int? sizeBytes;
  final bool requiresFfmpeg;
}

class PlaylistEntry {
  const PlaylistEntry({
    required this.title,
    required this.url,
    this.durationMs,
  });

  final String title;
  final String url;
  final int? durationMs;
}

class ResolvedInfo {
  const ResolvedInfo({
    required this.url,
    required this.title,
    required this.durationMs,
    required this.uploader,
    required this.isPlaylist,
    required this.formats,
    required this.entries,
    this.resolvedUrl,
    this.playUrl,
  });

  final String url;
  final String title;
  final double? durationMs;
  final String uploader;
  final bool isPlaylist;
  final List<FormatOption> formats;
  final List<PlaylistEntry> entries;
  /// Direct stream URL extracted from a webpage template that yt-dlp cannot
  /// resolve itself. Downloads should use (and refresh) this URL.
  final String? resolvedUrl;
  /// Directly playable URL prepared during this resolve. Playback actions reuse
  /// it so clicking Play after a successful parse does not resolve the page a
  /// second time. Null when no single playable URL could be prepared.
  final String? playUrl;
}

class YtDlpException implements Exception {
  const YtDlpException(this.message);
  final String message;

  @override
  String toString() => message;
}

class YtDlpService {
  YtDlpService._();

  static String? _cachedExecutable;
  static String? _cachedFfmpeg;
  static String? _cachedFfprobe;

  /// Clears cached executable paths after the tools directory is modified
  /// (install/delete from the in-app tool manager).
  static void resetCache() {
    _cachedExecutable = null;
    _cachedFfmpeg = null;
    _cachedFfprobe = null;
  }

  static Future<String?> executable({bool refresh = false}) async {
    if (!refresh && _cachedExecutable != null) return _cachedExecutable;
    final candidates = <String>[
      if ((Platform.environment['LUMAREEL_YTDLP'] ?? '').isNotEmpty)
        Platform.environment['LUMAREEL_YTDLP']!,
    ];
    final tools = await appToolsDirectory();
    final exeName = Platform.isWindows ? 'yt-dlp.exe' : 'yt-dlp';
    candidates.add(p.join(tools.path, exeName));
    if (!Platform.isWindows) candidates.add(p.join(tools.path, 'yt-dlp.exe'));
    final appDir = p.dirname(Platform.resolvedExecutable);
    candidates.add(p.join(appDir, exeName));
    candidates.add(p.join(appDir, 'tools', exeName));
    candidates.add(p.join(Directory.current.path, 'tools', exeName));

    for (final candidate in candidates) {
      if (candidate.isEmpty) continue;
      if (await File(candidate).exists()) {
        _cachedExecutable = candidate;
        return candidate;
      }
    }
    // Last resort: rely on PATH.
    try {
      final result = await Process.run(
        Platform.isWindows ? 'yt-dlp.exe' : 'yt-dlp',
        ['--version'],
        runInShell: true,
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      ).timeout(const Duration(seconds: 8));
      if (result.exitCode == 0) {
        _cachedExecutable = Platform.isWindows ? 'yt-dlp.exe' : 'yt-dlp';
        return _cachedExecutable;
      }
    } catch (_) {}
    return null;
  }

  static Future<String?> ffmpegPath() async {
    if (_cachedFfmpeg != null) return _cachedFfmpeg;
    final candidates = <String>[
      if ((Platform.environment['LUMAREEL_FFMPEG'] ?? '').isNotEmpty)
        Platform.environment['LUMAREEL_FFMPEG']!,
    ];
    final tools = await appToolsDirectory();
    candidates.add(
      p.join(tools.path, Platform.isWindows ? 'ffmpeg.exe' : 'ffmpeg'),
    );
    final appDir = p.dirname(Platform.resolvedExecutable);
    candidates.add(
      p.join(appDir, Platform.isWindows ? 'ffmpeg.exe' : 'ffmpeg'),
    );
    for (final candidate in candidates) {
      if (candidate.isNotEmpty && await File(candidate).exists()) {
        _cachedFfmpeg = candidate;
        return candidate;
      }
    }
    // Last resort: rely on PATH (common on macOS/Linux with Homebrew or a
    // system package manager). Mirrors executable() above.
    try {
      final result = await Process.run(
        Platform.isWindows ? 'ffmpeg.exe' : 'ffmpeg',
        ['-version'],
        runInShell: true,
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      ).timeout(const Duration(seconds: 8));
      if (result.exitCode == 0) {
        _cachedFfmpeg = Platform.isWindows ? 'ffmpeg.exe' : 'ffmpeg';
        return _cachedFfmpeg;
      }
    } catch (_) {}
    return null;
  }

  static Future<String?> ffprobePath() async {
    if (_cachedFfprobe != null) return _cachedFfprobe;
    final candidates = <String>[
      if ((Platform.environment['LUMAREEL_FFPROBE'] ?? '').isNotEmpty)
        Platform.environment['LUMAREEL_FFPROBE']!,
    ];
    final tools = await appToolsDirectory();
    candidates.add(
      p.join(tools.path, Platform.isWindows ? 'ffprobe.exe' : 'ffprobe'),
    );
    final appDir = p.dirname(Platform.resolvedExecutable);
    candidates.add(
      p.join(appDir, Platform.isWindows ? 'ffprobe.exe' : 'ffprobe'),
    );
    for (final candidate in candidates) {
      if (candidate.isNotEmpty && await File(candidate).exists()) {
        _cachedFfprobe = candidate;
        return candidate;
      }
    }
    try {
      final result = await Process.run(
        Platform.isWindows ? 'ffprobe.exe' : 'ffprobe',
        ['-version'],
        runInShell: true,
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      ).timeout(const Duration(seconds: 8));
      if (result.exitCode == 0) {
        _cachedFfprobe = Platform.isWindows ? 'ffprobe.exe' : 'ffprobe';
        return _cachedFfprobe;
      }
    } catch (_) {}
    return null;
  }

  static Future<Directory> appToolsDirectory() async {
    final support = await getApplicationSupportDirectory();
    final dir = Directory(p.join(support.path, 'tools'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  static Future<Directory> downloadsDirectory() async {
    final override = (Platform.environment['LUMAREEL_DOWNLOADS_DIR'] ?? '')
        .trim();
    if (override.isNotEmpty) {
      final dir = Directory(override);
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir;
    }
    Directory base;
    try {
      base =
          await getDownloadsDirectory() ??
          await getApplicationSupportDirectory();
    } catch (_) {
      base = await getApplicationSupportDirectory();
    }
    final dir = Directory(p.join(base.path, 'Lumareel'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  static Future<ResolvedInfo> resolve(String url) async {
    try {
      final info = await _resolveWithYtDlp(url);
      if (info.isPlaylist) return info;
      String? playUrl;
      try {
        playUrl = await _directUrlWithYtDlp(url);
      } on YtDlpException {
        playUrl = null;
      }
      return ResolvedInfo(
        url: info.url,
        title: info.title,
        durationMs: info.durationMs,
        uploader: info.uploader,
        isPlaylist: info.isPlaylist,
        formats: info.formats,
        entries: info.entries,
        resolvedUrl: info.resolvedUrl,
        playUrl: playUrl,
      );
    } on YtDlpException {
      final source = await _resolveWebPlayback(url);
      if (source == null) rethrow;
      ResolvedInfo? pageInfo;
      try {
        pageInfo = await _resolveWithYtDlp(source.streamUrl);
      } on YtDlpException {
        pageInfo = null;
      }
      final canMerge = await ffmpegPath() != null;
      final formats = pageInfo?.formats ?? const <FormatOption>[];
      return ResolvedInfo(
        url: url,
        title: source.title.isNotEmpty
            ? source.title
            : (pageInfo?.title ?? '在线视频'),
        durationMs: pageInfo?.durationMs,
        uploader: pageInfo?.uploader ?? '',
        isPlaylist: false,
        formats: formats.isNotEmpty
            ? formats
            : [
                FormatOption(
                  selector: canMerge
                      ? 'bestvideo*+bestaudio/best'
                      : 'best[ext=mp4]/best',
                  label: canMerge
                      ? '最佳画质 · 自动选择（必要时合并音视频）'
                      : '最佳可用 · 单文件',
                  ext: 'mp4',
                  requiresFfmpeg: canMerge,
                ),
              ],
        entries: const [],
        resolvedUrl: source.streamUrl,
        playUrl: source.streamUrl,
      );
    }
  }

  /// Builds download options for a remote stream that is already known (for
  /// example the stream currently playing in the player). This deliberately
  /// does not fetch the webpage or call its playback endpoint again, so it
  /// cannot disturb the active playback or invalidate a signed URL.
  static Future<ResolvedInfo> resolveKnownStream({
    required String webpageUrl,
    required String streamUrl,
    required String title,
    double? durationMs,
  }) async {
    final canMerge = await ffmpegPath() != null;
    final stream = streamUrl.trim();
    final looksHls = stream.toLowerCase().contains('.m3u8');
    final requiresFfmpeg = canMerge || looksHls;
    return ResolvedInfo(
      url: webpageUrl,
      title: title.trim().isEmpty ? '在线视频' : title.trim(),
      durationMs: durationMs,
      uploader: '',
      isPlaylist: false,
      formats: [
        FormatOption(
          selector: canMerge
              ? 'bestvideo*+bestaudio/best'
              : 'best[ext=mp4]/best',
          label: '最佳可用 · 当前远程视频',
          ext: 'mp4',
          requiresFfmpeg: requiresFfmpeg,
        ),
      ],
      entries: const [],
      resolvedUrl: stream,
      playUrl: stream,
    );
  }

  static Future<WebPlaybackSource?> _resolveWebPlayback(String url) async {
    try {
      return await WebPlaybackResolver.resolve(url);
    } on WebPlaybackException catch (exception) {
      throw YtDlpException(exception.message);
    }
  }

  static Future<ResolvedInfo> _resolveWithYtDlp(String url) async {
    final exe = await executable();
    if (exe == null) {
      throw const YtDlpException(
        '未找到 yt-dlp。请把 yt-dlp.exe 放到应用数据目录的 tools 文件夹，或加入系统 PATH。',
      );
    }
    final useShell =
        !exe.contains(Platform.pathSeparator) && !exe.contains('/');
    final ProcessResult result;
    try {
      result = await Process.run(
        exe,
        [
          '--dump-single-json',
          '--skip-download',
          '--no-warnings',
          '--socket-timeout',
          '20',
          url,
        ],
        runInShell: useShell,
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      ).timeout(const Duration(seconds: 90));
    } on TimeoutException {
      throw const YtDlpException('解析超时。请检查网络或稍后重试。');
    } on ProcessException catch (exception) {
      throw YtDlpException('无法启动 yt-dlp：${exception.message}');
    }
    if (result.exitCode != 0) {
      final message = (result.stderr as String).trim();
      throw YtDlpException(_tail(message.isEmpty ? '解析失败，请检查链接与网络。' : message));
    }
    final stdout = result.stdout as String;
    final start = stdout.indexOf('{');
    final end = stdout.lastIndexOf('}');
    if (start < 0 || end <= start) {
      throw const YtDlpException('yt-dlp 返回了无法识别的数据。');
    }
    Map<String, dynamic> data;
    try {
      data = Map<String, dynamic>.from(
        jsonDecode(stdout.substring(start, end + 1)) as Map,
      );
    } catch (_) {
      throw const YtDlpException('解析 yt-dlp 返回数据失败。');
    }

    final isPlaylist = data['_type'] == 'playlist' && data['entries'] is List;
    if (isPlaylist) {
      final entries = <PlaylistEntry>[];
      for (final raw in (data['entries'] as List)) {
        if (raw is! Map) continue;
        final map = Map<String, dynamic>.from(raw);
        final entryUrl = (map['url'] ?? map['webpage_url'] ?? '').toString();
        if (entryUrl.isEmpty) continue;
        final duration = _toDouble(map['duration']);
        entries.add(
          PlaylistEntry(
            title: (map['title'] ?? '未命名视频').toString(),
            url: entryUrl,
            durationMs: duration == null ? null : (duration * 1000).round(),
          ),
        );
      }
      return ResolvedInfo(
        url: url,
        title: (data['title'] ?? '视频列表').toString(),
        durationMs: null,
        uploader: (data['uploader'] ?? data['channel'] ?? '').toString(),
        isPlaylist: true,
        formats: const [],
        entries: entries,
      );
    }

    final hasFfmpeg = await ffmpegPath() != null;
    final formats = buildFormats(data, hasFfmpeg: hasFfmpeg);
    final duration = _toDouble(data['duration']);
    return ResolvedInfo(
      url: url,
      title: (data['title'] ?? '未命名视频').toString(),
      durationMs: duration == null ? null : duration * 1000,
      uploader: (data['uploader'] ?? data['channel'] ?? '').toString(),
      isPlaylist: false,
      formats: formats,
      entries: const [],
    );
  }

  /// Resolves a single directly playable URL for the given page URL.
  ///
  /// Uses a progressive/merged selector so only one URL is expected. If a
  /// format needs separate audio+video streams, the caller is asked to download
  /// instead of streaming.
  static Future<String> directUrl(
    String url, {
    String selector = 'best[ext=mp4]/best',
  }) async {
    try {
      return await _directUrlWithYtDlp(url, selector: selector);
    } on YtDlpException {
      final source = await _resolveWebPlayback(url);
      if (source != null) return source.streamUrl;
      rethrow;
    }
  }

  static Future<String> _directUrlWithYtDlp(
    String url, {
    String selector = 'best[ext=mp4]/best',
  }) async {
    final exe = await executable();
    if (exe == null) {
      throw const YtDlpException('未找到 yt-dlp，无法解析在线播放地址。');
    }
    final useShell =
        !exe.contains(Platform.pathSeparator) && !exe.contains('/');
    final ProcessResult result;
    try {
      result = await Process.run(
        exe,
        [
          '-g',
          '--no-playlist',
          '--no-warnings',
          '--socket-timeout',
          '20',
          '-f',
          selector,
          url,
        ],
        runInShell: useShell,
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      ).timeout(const Duration(seconds: 75));
    } on TimeoutException {
      throw const YtDlpException('解析在线播放地址超时。');
    } on ProcessException catch (exception) {
      throw YtDlpException('无法启动 yt-dlp：${exception.message}');
    }
    if (result.exitCode != 0) {
      final message = (result.stderr as String).trim();
      throw YtDlpException(_tail(message.isEmpty ? '无法解析在线播放地址。' : message));
    }
    final urls = (result.stdout as String)
        .split('\n')
        .map((line) => line.trim())
        .where(
          (line) => line.startsWith('http://') || line.startsWith('https://'),
        )
        .toList();
    if (urls.length == 1) return urls.first;
    if (urls.length > 1) {
      throw const YtDlpException('所选画质需要分别下载音视频再合并；请先下载，或在下载格式中选择单文件格式。');
    }
    throw const YtDlpException('没有找到可在线播放的直链。');
  }

  /// Refreshes a signed webpage stream URL before starting or resuming a
  /// download. Falls back to [fallbackUrl] when the page cannot be resolved.
  static Future<String> refreshDownloadUrl(
    String pageUrl,
    String fallbackUrl,
  ) async {
    try {
      final source = await WebPlaybackResolver.resolve(pageUrl);
      return source?.streamUrl ?? fallbackUrl;
    } catch (_) {
      return fallbackUrl;
    }
  }

  /// Builds the yt-dlp arguments used by the download worker. Resume is always
  /// enabled (`--continue`); [concurrentFragments] maps to
  /// `--concurrent-fragments` for HLS / DASH streams (ignored by yt-dlp for
  /// ordinary progressive files).
  static List<String> buildDownloadArgs({
    required String formatSelector,
    required String outputTemplate,
    required String downloadUrl,
    required bool watchable,
    String? ffmpegPath,
    int concurrentFragments = 1,
  }) {
    return <String>[
      '--no-playlist',
      '--no-warnings',
      '--newline',
      '--continue',
      if (watchable) '--no-part',
      if (concurrentFragments > 1) ...[
        '--concurrent-fragments',
        '$concurrentFragments',
      ],
      '--progress',
      '--progress-template',
      'download:%(progress.downloaded_bytes)s|%(progress.total_bytes)s|%(progress.total_bytes_estimate)s|%(progress.speed)s|%(progress.eta)s|%(progress._percent_str)s',
      '--print',
      'after_move:__LUMAREEL_FILE__:%(filepath)s',
      '-f',
      formatSelector,
      '-o',
      outputTemplate,
      if (ffmpegPath != null) ...['--ffmpeg-location', ffmpegPath],
      downloadUrl,
    ];
  }

  /// Builds the format options shown in the UI. Exposed for tests.
  static List<FormatOption> buildFormats(
    Map<String, dynamic> data, {
    required bool hasFfmpeg,
  }) {
    final result = <FormatOption>[];
    if (hasFfmpeg) {
      result.add(
        const FormatOption(
          selector: 'bestvideo*+bestaudio/best',
          label: '最佳画质 · 自动选择（必要时合并音视频）',
          ext: 'mp4',
          requiresFfmpeg: true,
        ),
      );
    } else {
      result.add(
        const FormatOption(
          selector: 'best[ext=mp4]/best',
          label: '最佳可用 · 单文件',
          ext: 'mp4',
        ),
      );
    }

    final rawFormats =
        (data['formats'] as List?)?.whereType<Map>().map(
          (entry) => Map<String, dynamic>.from(entry),
        ) ??
        const <Map<String, dynamic>>[];
    final progressive = <FormatOption>[];
    final seen = <String>{};
    const allowedExt = {'mp4', 'webm', 'mkv', 'mov', 'flv', 'ts'};
    for (final format in rawFormats) {
      final formatId = format['format_id']?.toString();
      if (formatId == null || formatId.isEmpty) continue;
      final vcodec = format['vcodec']?.toString() ?? '';
      final acodec = format['acodec']?.toString() ?? '';
      if (vcodec.isEmpty || vcodec == 'none') continue;
      if (acodec.isEmpty || acodec == 'none') continue;
      final ext = (format['ext']?.toString() ?? '').toLowerCase();
      if (!allowedExt.contains(ext)) continue;
      if (!seen.add(formatId)) continue;
      final height = _toInt(format['height']);
      final size =
          _toInt(format['filesize']) ?? _toInt(format['filesize_approx']);
      final resolution = format['resolution']?.toString();
      final note = format['format_note']?.toString();
      final quality = height != null && height > 0
          ? '${height}p'
          : (resolution != null &&
                    resolution.isNotEmpty &&
                    resolution != 'audio only'
                ? resolution
                : (note ?? formatId));
      final parts = <String>[quality, ext.toUpperCase(), '单文件'];
      if (size != null && size > 0) parts.add(formatBytes(size));
      progressive.add(
        FormatOption(
          selector: formatId,
          label: parts.join(' · '),
          ext: ext,
          height: height,
          sizeBytes: size,
        ),
      );
    }
    progressive.sort((a, b) {
      final height = (b.height ?? 0).compareTo(a.height ?? 0);
      if (height != 0) return height;
      return (b.sizeBytes ?? 0).compareTo(a.sizeBytes ?? 0);
    });
    result.addAll(progressive.take(10));
    return result;
  }

  /// Parses a `--progress-template` line. Returns null for other output lines.
  static Map<String, dynamic>? parseProgressLine(String line) {
    var raw = line.trim();
    if (raw.startsWith('download:')) raw = raw.substring('download:'.length);
    if (!raw.contains('|')) return null;
    final parts = raw.split('|');
    if (parts.length < 5) return null;
    final downloaded = _toInt(parts[0]);
    final total = (_toInt(parts[1]) ?? 0) > 0
        ? _toInt(parts[1])
        : _toInt(parts[2]);
    final speed = _toDouble(parts[3]);
    final eta = _toInt(parts[4]);
    double? percent;
    if (parts.length >= 6) {
      final raw = parts[5].replaceAll('%', '').trim();
      percent = double.tryParse(raw);
    }
    final double computed;
    if (percent != null && percent >= 0 && percent <= 100) {
      computed = percent / 100;
    } else if (downloaded != null && total != null && total > 0) {
      computed = (downloaded / total).clamp(0.0, 1.0);
    } else {
      computed = 0;
    }
    return {
      'downloaded': downloaded ?? 0,
      'total': total ?? 0,
      'speed': speed ?? 0.0,
      'eta': eta,
      'progress': computed,
    };
  }

  static String formatBytes(num? bytes) {
    if (bytes == null || bytes <= 0) return '未知大小';
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var value = bytes.toDouble();
    var unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    return '${value.toStringAsFixed(value >= 100 || unit == 0 ? 0 : 1)} ${units[unit]}';
  }

  static int? _toInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.round();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  static double? _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value.trim());
    return null;
  }

  static String _tail(String text) {
    final normalized = text.replaceAll('\r\n', '\n').trim();
    if (normalized.length <= 420) return normalized;
    return '…${normalized.substring(normalized.length - 420)}';
  }
}

/// Extracts the first http(s) URL from arbitrary clipboard text.
String? extractFirstUrl(String text) {
  final match = RegExp(
    r'https?://[^\s<>"　，。；、）】]+',
    caseSensitive: false,
  ).firstMatch(text.trim());
  if (match == null) return null;
  return match.group(0)?.replaceAll(RegExp(r'[),.;!?]+$'), '');
}
