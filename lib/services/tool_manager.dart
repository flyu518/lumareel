import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'ytdlp_service.dart';

/// Snapshot of one managed tool/model file set.
class ToolSnapshot {
  const ToolSnapshot({
    required this.installed,
    required this.sizeBytes,
    required this.detail,
  });

  final bool installed;
  final int sizeBytes;
  final String detail;
}

/// Result of an install attempt from [ToolManager.install].
class ToolInstallOutcome {
  const ToolInstallOutcome({
    required this.ok,
    required this.message,
    this.sha256,
    this.checksumVerified = false,
    this.cancelled = false,
  });

  final bool ok;
  final String message;
  final String? sha256;
  final bool checksumVerified;
  final bool cancelled;
}

class _ToolCancelled implements Exception {
  const _ToolCancelled();
}

/// Formats byte counts for tool status/progress rows.
String formatToolBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

/// Downloads, verifies (SHA-256), inspects and removes Lumareel's optional
/// runtime tools and the bundled tiny Whisper model.
///
/// Components live in `%APPDATA%\com.lumareel\lumareel\tools` on Windows and
/// are intentionally not shipped with the app package.
class ToolManager {
  ToolManager._();

  static const String ytDlpUrl =
      'https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe';
  static const String ytDlpChecksumUrl =
      'https://github.com/yt-dlp/yt-dlp/releases/latest/download/SHA2-256SUMS';
  static const String ffmpegZipUrl =
      'https://www.gyan.dev/ffmpeg/builds/ffmpeg-release-essentials.zip';
  static const String ffmpegChecksumUrl =
      'https://www.gyan.dev/ffmpeg/builds/ffmpeg-release-essentials.zip.sha256';
  static const String whisperTinyModelUrl =
      'https://hf-mirror.com/ggerganov/whisper.cpp/resolve/main/ggml-tiny.bin';
  static const String whisperTinyModelSha256 =
      'be07e048e1e599ad46341c8d2a135645097a538221678b7acdd1b1919c6e1b21';

  static const List<String> managedIds = [
    'ytDlp',
    'ffmpeg',
    'whisperModel',
    'whisperCli',
  ];

  static bool canAutoInstall(String id) {
    if (id == 'whisperModel') return true;
    return Platform.isWindows && (id == 'ytDlp' || id == 'ffmpeg');
  }

  static bool canDelete(String id) =>
      id == 'ytDlp' || id == 'ffmpeg' || id == 'whisperModel';

  static String _exeName(String base) =>
      Platform.isWindows ? '$base.exe' : base;

  static Future<int> _sizeOrZero(File file) async {
    try {
      return await file.exists() ? await file.length() : 0;
    } catch (_) {
      return 0;
    }
  }

  static Future<ToolSnapshot> snapshot(String id) async {
    final tools = await YtDlpService.appToolsDirectory();
    switch (id) {
      case 'ytDlp':
        final file = File(p.join(tools.path, _exeName('yt-dlp')));
        final size = await _sizeOrZero(file);
        return ToolSnapshot(
          installed: size > 0,
          sizeBytes: size,
          detail: Platform.isWindows ? 'yt-dlp.exe' : 'yt-dlp',
        );
      case 'ffmpeg':
        final ff = File(p.join(tools.path, _exeName('ffmpeg')));
        final probe = File(p.join(tools.path, _exeName('ffprobe')));
        final ffSize = await _sizeOrZero(ff);
        final probeSize = await _sizeOrZero(probe);
        return ToolSnapshot(
          installed: ffSize > 0 && probeSize > 0,
          sizeBytes: ffSize + probeSize,
          detail: '${_exeName('ffmpeg')} + ${_exeName('ffprobe')}',
        );
      case 'whisperModel':
        final file = File(p.join(tools.path, 'ggml-tiny.bin'));
        final size = await _sizeOrZero(file);
        return ToolSnapshot(
          installed: size > 0,
          sizeBytes: size,
          detail: 'ggml-tiny.bin',
        );
      case 'whisperCli':
        final exe = File(p.join(tools.path, _exeName('whisper-cli')));
        final dll = File(p.join(tools.path, 'whisper.dll'));
        final exeSize = await _sizeOrZero(exe);
        final dllSize = await _sizeOrZero(dll);
        return ToolSnapshot(
          installed: exeSize > 0,
          sizeBytes: exeSize + dllSize,
          detail: '${_exeName('whisper-cli')} + DLL',
        );
      default:
        return const ToolSnapshot(installed: false, sizeBytes: 0, detail: '');
    }
  }

  static Future<String> sha256File(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }

  /// Parses a line such as `<sha256>  yt-dlp.exe` from a SHA2-256SUMS file.
  static String? parseSha256FromSums(String sums, String fileName) {
    for (final line in const LineSplitter().convert(sums)) {
      final parts = line.trim().split(RegExp(r'\s+'));
      if (parts.length < 2) continue;
      final name = parts.last.replaceFirst(RegExp(r'^\*'), '');
      if (name != fileName) continue;
      final hash = parts.first.toLowerCase();
      if (RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) return hash;
    }
    return null;
  }

  static String? _firstSha256(String text) {
    final match = RegExp(r'[0-9a-fA-F]{64}').firstMatch(text);
    return match?.group(0)?.toLowerCase();
  }

  static Future<String?> _fetchText(
    HttpClient client,
    String url, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    try {
      final request = await client.getUrl(Uri.parse(url)).timeout(timeout);
      request.headers.set(HttpHeaders.userAgentHeader, 'Lumareel');
      final response = await request.close().timeout(timeout);
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) return null;
      return body;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _download(
    HttpClient client,
    String url,
    File target, {
    required String label,
    required void Function(double? progress, String message) onProgress,
    required bool Function() isCancelled,
  }) async {
    final request = await client
        .getUrl(Uri.parse(url))
        .timeout(const Duration(seconds: 30));
    request.headers.set(HttpHeaders.userAgentHeader, 'Lumareel');
    request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    final response = await request.close().timeout(const Duration(seconds: 30));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('下载失败（HTTP ${response.statusCode}）');
    }
    final total = response.contentLength;
    var received = 0;
    final sink = target.openWrite();
    try {
      await for (final chunk in response.timeout(const Duration(seconds: 45))) {
        if (isCancelled()) throw const _ToolCancelled();
        sink.add(chunk);
        received += chunk.length;
        final progress = total > 0
            ? (received / total).clamp(0.0, 1.0).toDouble()
            : null;
        final percent = progress == null
            ? ''
            : ' · ${(progress * 100).round()}%';
        onProgress(
          progress,
          '$label ${formatToolBytes(received)}${total > 0 ? ' / ${formatToolBytes(total)}' : ''}$percent',
        );
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
  }

  static Future<void> _tryDelete(FileSystemEntity entity) async {
    try {
      if (await entity.exists()) await entity.delete(recursive: true);
    } catch (_) {}
  }

  static Future<ToolInstallOutcome> install(
    String id, {
    required void Function(double? progress, String message) onProgress,
    required bool Function() isCancelled,
  }) async {
    switch (id) {
      case 'ytDlp':
        return _installYtDlp(onProgress: onProgress, isCancelled: isCancelled);
      case 'ffmpeg':
        return _installFfmpeg(onProgress: onProgress, isCancelled: isCancelled);
      case 'whisperModel':
        return _installWhisperModel(
          onProgress: onProgress,
          isCancelled: isCancelled,
        );
      default:
        return const ToolInstallOutcome(ok: false, message: '该组件不支持自动安装。');
    }
  }

  static Future<ToolInstallOutcome> _installYtDlp({
    required void Function(double? progress, String message) onProgress,
    required bool Function() isCancelled,
  }) async {
    if (!Platform.isWindows) {
      return const ToolInstallOutcome(
        ok: false,
        message: 'yt-dlp 自动安装目前仅支持 Windows；macOS 请使用 brew 或手动放到 PATH。',
      );
    }
    final tools = await YtDlpService.appToolsDirectory();
    final temp = File(p.join(tools.path, '.download-yt-dlp.exe'));
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      onProgress(0, '获取 yt-dlp 校验文件…');
      final sums = await _fetchText(client, ytDlpChecksumUrl);
      if (sums == null) {
        return const ToolInstallOutcome(
          ok: false,
          message: '无法获取 yt-dlp SHA2-256SUMS 校验文件，请检查网络后重试。',
        );
      }
      final expected = parseSha256FromSums(sums, 'yt-dlp.exe');
      if (expected == null) {
        return const ToolInstallOutcome(
          ok: false,
          message: '校验文件中未找到 yt-dlp.exe。',
        );
      }
      await _download(
        client,
        ytDlpUrl,
        temp,
        label: '下载 yt-dlp…',
        onProgress: onProgress,
        isCancelled: isCancelled,
      );
      onProgress(1, '校验 SHA-256…');
      final actual = await sha256File(temp);
      if (actual != expected) {
        await _tryDelete(temp);
        return const ToolInstallOutcome(
          ok: false,
          message: 'yt-dlp SHA-256 校验失败，已丢弃下载文件。',
        );
      }
      final target = File(p.join(tools.path, 'yt-dlp.exe'));
      if (await target.exists()) await target.delete();
      await temp.rename(target.path);
      return ToolInstallOutcome(
        ok: true,
        message: '已安装 yt-dlp，SHA-256 校验通过。',
        sha256: actual,
        checksumVerified: true,
      );
    } on _ToolCancelled {
      await _tryDelete(temp);
      return const ToolInstallOutcome(
        ok: false,
        cancelled: true,
        message: '已取消下载。',
      );
    } catch (exception) {
      await _tryDelete(temp);
      return ToolInstallOutcome(ok: false, message: 'yt-dlp 安装失败：$exception');
    } finally {
      client.close(force: true);
    }
  }

  static Future<ToolInstallOutcome> _installFfmpeg({
    required void Function(double? progress, String message) onProgress,
    required bool Function() isCancelled,
  }) async {
    if (!Platform.isWindows) {
      return const ToolInstallOutcome(
        ok: false,
        message: 'ffmpeg 自动安装目前仅支持 Windows；macOS 请手动安装 ffmpeg 或放入 tools 目录。',
      );
    }
    final tools = await YtDlpService.appToolsDirectory();
    final tempZip = File(p.join(tools.path, '.download-ffmpeg.zip'));
    final extractDir = Directory(p.join(tools.path, '.ffmpeg-extract'));
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      onProgress(0, '获取 ffmpeg 校验文件…');
      final checksumText = await _fetchText(client, ffmpegChecksumUrl);
      final expected = checksumText == null ? null : _firstSha256(checksumText);
      if (expected == null) {
        return const ToolInstallOutcome(
          ok: false,
          message: '无法获取 ffmpeg 官方 SHA-256 校验文件，请检查网络后重试。',
        );
      }
      await _download(
        client,
        ffmpegZipUrl,
        tempZip,
        label: '下载 ffmpeg…',
        onProgress: onProgress,
        isCancelled: isCancelled,
      );
      onProgress(1, '校验 SHA-256…');
      final actual = await sha256File(tempZip);
      if (actual != expected) {
        await _tryDelete(tempZip);
        return const ToolInstallOutcome(
          ok: false,
          message: 'ffmpeg SHA-256 校验失败，已丢弃下载文件。',
        );
      }
      onProgress(null, '解压 ffmpeg…');
      await _tryDelete(extractDir);
      await extractDir.create(recursive: true);
      final extract = await Process.run('tar.exe', [
        '-xf',
        tempZip.path,
        '-C',
        extractDir.path,
      ]).timeout(const Duration(minutes: 3));
      if (extract.exitCode != 0) {
        return ToolInstallOutcome(
          ok: false,
          message: 'ffmpeg 解压失败：${(extract.stderr as String).trim()}',
        );
      }
      File? ffmpegFile;
      File? ffprobeFile;
      await for (final entity in extractDir.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is! File) continue;
        final name = p.basename(entity.path).toLowerCase();
        if (name == 'ffmpeg.exe' && ffmpegFile == null) ffmpegFile = entity;
        if (name == 'ffprobe.exe' && ffprobeFile == null) ffprobeFile = entity;
      }
      if (ffmpegFile == null) {
        return const ToolInstallOutcome(
          ok: false,
          message: '压缩包中未找到 ffmpeg.exe。',
        );
      }
      final ffTarget = File(p.join(tools.path, 'ffmpeg.exe'));
      final probeTarget = File(p.join(tools.path, 'ffprobe.exe'));
      if (await ffTarget.exists()) await ffTarget.delete();
      await ffmpegFile.copy(ffTarget.path);
      if (ffprobeFile != null) {
        if (await probeTarget.exists()) await probeTarget.delete();
        await ffprobeFile.copy(probeTarget.path);
      }
      final verify = await Process.run(ffTarget.path, [
        '-version',
      ]).timeout(const Duration(seconds: 15));
      if (verify.exitCode != 0) {
        return ToolInstallOutcome(
          ok: false,
          message: 'ffmpeg 已复制但运行验证失败：${(verify.stderr as String).trim()}',
        );
      }
      return ToolInstallOutcome(
        ok: true,
        message: '已安装 ffmpeg + ffprobe，SHA-256 校验通过。',
        sha256: actual,
        checksumVerified: true,
      );
    } on _ToolCancelled {
      await _tryDelete(tempZip);
      await _tryDelete(extractDir);
      return const ToolInstallOutcome(
        ok: false,
        cancelled: true,
        message: '已取消下载。',
      );
    } catch (exception) {
      await _tryDelete(tempZip);
      await _tryDelete(extractDir);
      return ToolInstallOutcome(ok: false, message: 'ffmpeg 安装失败：$exception');
    } finally {
      await _tryDelete(tempZip);
      await _tryDelete(extractDir);
      client.close(force: true);
    }
  }

  static Future<ToolInstallOutcome> _installWhisperModel({
    required void Function(double? progress, String message) onProgress,
    required bool Function() isCancelled,
  }) async {
    final tools = await YtDlpService.appToolsDirectory();
    final temp = File(p.join(tools.path, '.download-ggml-tiny.bin'));
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      onProgress(0, '下载 Whisper tiny 模型…');
      await _download(
        client,
        whisperTinyModelUrl,
        temp,
        label: '下载 ggml-tiny.bin…',
        onProgress: onProgress,
        isCancelled: isCancelled,
      );
      onProgress(1, '校验 SHA-256…');
      final actual = await sha256File(temp);
      if (actual != whisperTinyModelSha256) {
        await _tryDelete(temp);
        return const ToolInstallOutcome(
          ok: false,
          message: 'Whisper 模型 SHA-256 校验失败，已丢弃下载文件。',
        );
      }
      final target = File(p.join(tools.path, 'ggml-tiny.bin'));
      if (await target.exists()) await target.delete();
      await temp.rename(target.path);
      return ToolInstallOutcome(
        ok: true,
        message: '已安装 Whisper tiny 模型，SHA-256 校验通过。',
        sha256: actual,
        checksumVerified: true,
      );
    } on _ToolCancelled {
      await _tryDelete(temp);
      return const ToolInstallOutcome(
        ok: false,
        cancelled: true,
        message: '已取消下载。',
      );
    } catch (exception) {
      await _tryDelete(temp);
      return ToolInstallOutcome(
        ok: false,
        message: 'Whisper 模型安装失败：$exception',
      );
    } finally {
      client.close(force: true);
    }
  }

  static Future<void> uninstall(String id) async {
    final tools = await YtDlpService.appToolsDirectory();
    switch (id) {
      case 'ytDlp':
        await _tryDelete(File(p.join(tools.path, _exeName('yt-dlp'))));
      case 'ffmpeg':
        await _tryDelete(File(p.join(tools.path, _exeName('ffmpeg'))));
        await _tryDelete(File(p.join(tools.path, _exeName('ffprobe'))));
      case 'whisperModel':
        await _tryDelete(File(p.join(tools.path, 'ggml-tiny.bin')));
        await _tryDelete(File(p.join(tools.path, 'models', 'ggml-tiny.bin')));
      case 'whisperCli':
        throw StateError('Whisper 本地运行时需要手动管理。');
      default:
        throw ArgumentError.value(id);
    }
  }
}
