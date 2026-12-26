// ignore_for_file: prefer_initializing_formals

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/media_item.dart';

/// JSON-backed persistence for the first vertical slice.
///
/// The file layout is intentionally simple and isolated so it can be swapped
/// for the SQLite store described in docs/PRODUCT_PLAN.md without touching UI
/// code. All data stays in the local application-support directory.
class LibraryStore {
  LibraryStore({String? directoryOverride}) : _directoryOverride = directoryOverride;

  final String? _directoryOverride;

  Future<Directory> _directory() async {
    final Directory dir;
    if (_directoryOverride != null) {
      dir = Directory(_directoryOverride);
    } else {
      dir = await getApplicationSupportDirectory();
    }
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<File> _file(String name) async => File(p.join((await _directory()).path, name));

  Future<List<MediaItem>> loadLibrary() async {
    try {
      final file = await _file('library.json');
      if (!await file.exists()) return [];
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! List) return [];
      return decoded
          .whereType<Map>()
          .map((entry) => MediaItem.fromJson(Map<String, dynamic>.from(entry)))
          .where((item) => item.path.isNotEmpty)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveLibrary(List<MediaItem> items) async {
    try {
      final file = await _file('library.json');
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(jsonEncode(items.map((item) => item.toJson()).toList()), flush: true);
      if (await file.exists()) await file.delete();
      await temp.rename(file.path);
    } catch (_) {
      // Persistence failures must never interrupt playback.
    }
  }

  Future<Map<String, dynamic>> loadSettings() async {
    try {
      final file = await _file('settings.json');
      if (!await file.exists()) return {};
      final decoded = jsonDecode(await file.readAsString());
      return decoded is Map ? Map<String, dynamic>.from(decoded) : {};
    } catch (_) {
      return {};
    }
  }

  Future<void> saveSettings(Map<String, dynamic> settings) async {
    try {
      final file = await _file('settings.json');
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(jsonEncode(settings), flush: true);
      if (await file.exists()) await file.delete();
      await temp.rename(file.path);
    } catch (_) {
      // Ignore non-critical settings write failures.
    }
  }
}
