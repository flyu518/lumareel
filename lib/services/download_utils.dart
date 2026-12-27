import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/download_task.dart';

/// Normalizes a download source URL so the same video cannot be queued twice
/// because of whitespace, host casing, a trailing slash or a fragment.
String normalizeDownloadUrl(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  final uri = Uri.tryParse(trimmed);
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) return trimmed;
  var path = uri.path;
  if (path.length > 1 && path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  return Uri(
    scheme: uri.scheme.toLowerCase(),
    userInfo: uri.userInfo.isEmpty ? null : uri.userInfo,
    host: uri.host.toLowerCase(),
    port: uri.hasPort ? uri.port : null,
    path: path,
    query: uri.hasQuery ? uri.query : null,
  ).toString();
}

/// Finds an existing non-cancelled task for [url].
DownloadTask? findDuplicateDownloadTask(
  List<DownloadTask> tasks,
  String url,
) {
  final key = normalizeDownloadUrl(url);
  if (key.isEmpty) return null;
  for (final task in tasks) {
    if (task.status == DownloadStatus.canceled) continue;
    if (normalizeDownloadUrl(task.url) == key) return task;
  }
  return null;
}

/// Produces a safe, human-readable filename base (without extension).
String sanitizeFileName(String raw, {String fallback = '未命名视频'}) {
  var value = raw
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  value = value.replaceAll(RegExp(r'[. ]+$'), '');
  if (value.isEmpty) value = fallback;
  if (value.length > 90) value = value.substring(0, 90).trim();
  if (value.isEmpty) value = fallback;
  const reserved = <String>{
    'CON',
    'PRN',
    'AUX',
    'NUL',
    'COM1',
    'COM2',
    'COM3',
    'COM4',
    'COM5',
    'COM6',
    'COM7',
    'COM8',
    'COM9',
    'LPT1',
    'LPT2',
    'LPT3',
    'LPT4',
    'LPT5',
    'LPT6',
    'LPT7',
    'LPT8',
    'LPT9',
  };
  if (reserved.contains(value.toUpperCase())) value = '_$value';
  return value;
}

/// Returns a non-colliding file path inside [directory] for [baseName] and
/// [extension]. Existing files (except [ignorePath]) cause ` (2)`, ` (3)` …
/// suffixes to be appended.
String uniqueFilePath(
  String directory,
  String baseName,
  String extension, {
  bool Function(String path)? exists,
  String? ignorePath,
}) {
  final check = exists ?? (path) => File(path).existsSync();
  final ext = extension.isEmpty
      ? ''
      : (extension.startsWith('.') ? extension : '.$extension');
  var number = 1;
  while (true) {
    final suffix = number == 1 ? '' : ' ($number)';
    final candidate = p.join(directory, '$baseName$suffix$ext');
    if (candidate == ignorePath || !check(candidate)) return candidate;
    number++;
  }
}
