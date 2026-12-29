// ignore_for_file: prefer_initializing_formals

import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import '../models/collections.dart';
import '../models/download_task.dart';
import '../models/media_item.dart';
import '../models/bookmark.dart';
import '../models/playback_segments.dart';
import '../models/subtitle_task.dart';
import 'playback_extras.dart';
import 'video_tone.dart';

/// Local SQLite store for Lumareel.
///
/// Database access is synchronous after [init] because this desktop app uses a
/// small local database. The public methods are deliberately narrow so a future
/// background isolate migration stays mechanical.
class LumareelDatabase {
  LumareelDatabase({String? pathOverride, this.inMemory = false})
    : _pathOverride = pathOverride;

  final String? _pathOverride;
  final bool inMemory;
  Database? _db;

  bool get isOpen => _db != null;
  Database get _database => _db!;

  Future<void> init() async {
    if (_db != null) return;
    final Database database;
    if (inMemory) {
      database = sqlite3.openInMemory();
    } else {
      final String location;
      if (_pathOverride != null) {
        location = _pathOverride;
      } else {
        final support = await getApplicationSupportDirectory();
        if (!await support.exists()) await support.create(recursive: true);
        location = p.join(support.path, 'lumareel.sqlite');
      }
      database = sqlite3.open(location);
    }
    database.execute('PRAGMA foreign_keys = ON;');
    _db = database;
    _createSchema();
  }

  void _createSchema() {
    final db = _database;
    db.execute('''
      CREATE TABLE IF NOT EXISTS series (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        cover_variant INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL
      );
    ''');
    db.execute('''
      CREATE TABLE IF NOT EXISTS media (
        path TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        duration_ms INTEGER NOT NULL DEFAULT 0,
        last_position_ms INTEGER NOT NULL DEFAULT 0,
        last_played_at INTEGER NOT NULL DEFAULT 0,
        added_at INTEGER NOT NULL,
        subtitle_path TEXT,
        series_id TEXT,
        season_number INTEGER,
        episode_number INTEGER,
        cover_ms INTEGER,
        source_url TEXT,
        FOREIGN KEY (series_id) REFERENCES series(id) ON DELETE SET NULL
      );
    ''');
    db.execute('''
      CREATE TABLE IF NOT EXISTS video_lists (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        description TEXT NOT NULL DEFAULT '',
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
    ''');
    db.execute('''
      CREATE TABLE IF NOT EXISTS video_list_items (
        list_id TEXT NOT NULL,
        media_path TEXT NOT NULL,
        sort_order INTEGER NOT NULL,
        PRIMARY KEY (list_id, media_path),
        FOREIGN KEY (list_id) REFERENCES video_lists(id) ON DELETE CASCADE,
        FOREIGN KEY (media_path) REFERENCES media(path) ON DELETE CASCADE
      );
    ''');
    db.execute('''
      CREATE TABLE IF NOT EXISTS app_settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      );
    ''');
    db.execute('''
      CREATE TABLE IF NOT EXISTS download_tasks (
        id TEXT PRIMARY KEY,
        url TEXT NOT NULL,
        title TEXT NOT NULL,
        format_selector TEXT NOT NULL,
        format_label TEXT NOT NULL,
        ext TEXT NOT NULL DEFAULT 'mp4',
        partial_path TEXT,
        file_base TEXT,
        resolve_page INTEGER NOT NULL DEFAULT 0,
        watchable INTEGER NOT NULL DEFAULT 0,
        output_path TEXT,
        error TEXT,
        downloaded_bytes INTEGER NOT NULL DEFAULT 0,
        total_bytes INTEGER NOT NULL DEFAULT 0,
        speed REAL NOT NULL DEFAULT 0,
        eta INTEGER,
        progress REAL NOT NULL DEFAULT 0,
        status TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
    ''');
    db.execute('''
      CREATE TABLE IF NOT EXISTS subtitle_tasks (
        id TEXT PRIMARY KEY,
        media_path TEXT NOT NULL,
        title TEXT NOT NULL,
        target_language TEXT NOT NULL,
        use_translation INTEGER NOT NULL DEFAULT 1,
        stage TEXT NOT NULL,
        progress REAL NOT NULL DEFAULT 0,
        error TEXT,
        original_path TEXT,
        translated_path TEXT,
        dual_path TEXT,
        asr_model TEXT,
        translator_model TEXT,
        optimization_profile TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
    ''');
    db.execute('''
      CREATE TABLE IF NOT EXISTS media_segments (
        media_path TEXT PRIMARY KEY,
        intro_start_ms INTEGER NOT NULL DEFAULT 0,
        intro_end_ms INTEGER NOT NULL DEFAULT 0,
        outro_start_ms INTEGER NOT NULL DEFAULT 0,
        outro_end_ms INTEGER NOT NULL DEFAULT 0,
        outro_duration_ms INTEGER NOT NULL DEFAULT 0,
        skip_intro INTEGER NOT NULL DEFAULT 0,
        skip_outro INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY (media_path) REFERENCES media(path) ON DELETE CASCADE
      );
    ''');
    db.execute('''
      CREATE TABLE IF NOT EXISTS bookmarks (
        id TEXT PRIMARY KEY,
        media_path TEXT NOT NULL,
        time_ms INTEGER NOT NULL DEFAULT 0,
        note TEXT NOT NULL DEFAULT '',
        created_at INTEGER NOT NULL,
        FOREIGN KEY (media_path) REFERENCES media(path) ON DELETE CASCADE
      );
    ''');
    db.execute('''
      CREATE TABLE IF NOT EXISTS video_tone (
        media_path TEXT PRIMARY KEY,
        settings_json TEXT NOT NULL,
        updated_at INTEGER NOT NULL,
        FOREIGN KEY (media_path) REFERENCES media(path) ON DELETE CASCADE
      );
    ''');
    db.execute('''
      CREATE TABLE IF NOT EXISTS media_audio_pref (
        media_path TEXT PRIMARY KEY,
        pref_json TEXT NOT NULL,
        updated_at INTEGER NOT NULL,
        FOREIGN KEY (media_path) REFERENCES media(path) ON DELETE CASCADE
      );
    ''');
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_media_series ON media(series_id);',
    );
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_bookmarks_media ON bookmarks(media_path, time_ms);',
    );
    _ensureColumn('media', 'cover_ms', 'INTEGER');
    _ensureColumn('media', 'source_url', 'TEXT');
    _ensureColumn('download_tasks', 'partial_path', 'TEXT');
    _ensureColumn('download_tasks', 'file_base', 'TEXT');
    _ensureColumn('download_tasks', 'ext', "TEXT NOT NULL DEFAULT 'mp4'");
    _ensureColumn('download_tasks', 'watchable', 'INTEGER NOT NULL DEFAULT 0');
    _ensureColumn('download_tasks', 'resolved_url', 'TEXT');
    _ensureColumn(
      'download_tasks',
      'resolve_page',
      'INTEGER NOT NULL DEFAULT 0',
    );
    _ensureColumn(
      'media_segments',
      'outro_duration_ms',
      'INTEGER NOT NULL DEFAULT 0',
    );
    _ensureColumn('subtitle_tasks', 'asr_model', 'TEXT');
    _ensureColumn('subtitle_tasks', 'translator_model', 'TEXT');
    _ensureColumn('subtitle_tasks', 'optimization_profile', 'TEXT');
    db.execute('PRAGMA user_version = 14;');
  }

  void _ensureColumn(String table, String column, String definition) {
    final columns = _database.select('PRAGMA table_info($table);');
    final exists = columns.any((row) => row['name'] == column);
    if (!exists) {
      _database.execute('ALTER TABLE $table ADD COLUMN $column $definition;');
    }
  }

  // ---------------------------------------------------------------------------
  // Media
  // ---------------------------------------------------------------------------

  List<MediaItem> loadMedia() {
    final rows = _database.select(
      'SELECT * FROM media ORDER BY added_at DESC;',
    );
    return rows.map(_mediaFromRow).toList(growable: true);
  }

  MediaItem _mediaFromRow(Row row) {
    return MediaItem(
      path: row['path'] as String,
      title: row['title'] as String,
      durationMs: (row['duration_ms'] as int?) ?? 0,
      lastPositionMs: (row['last_position_ms'] as int?) ?? 0,
      lastPlayedAt: (row['last_played_at'] as int?) ?? 0,
      addedAt: (row['added_at'] as int?) ?? 0,
      subtitlePath: row['subtitle_path'] as String?,
      seriesId: row['series_id'] as String?,
      seasonNumber: row['season_number'] as int?,
      episodeNumber: row['episode_number'] as int?,
      coverMs: row['cover_ms'] as int?,
      sourceUrl: row['source_url'] as String?,
    );
  }

  void upsertMedia(MediaItem item) {
    _database.execute(
      '''
      INSERT INTO media (path, title, duration_ms, last_position_ms, last_played_at, added_at, subtitle_path, series_id, season_number, episode_number, cover_ms, source_url)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(path) DO UPDATE SET
        title = excluded.title,
        duration_ms = excluded.duration_ms,
        last_position_ms = excluded.last_position_ms,
        last_played_at = excluded.last_played_at,
        subtitle_path = excluded.subtitle_path,
        series_id = excluded.series_id,
        season_number = excluded.season_number,
        episode_number = excluded.episode_number,
        cover_ms = excluded.cover_ms,
        source_url = excluded.source_url;
    ''',
      [
        item.path,
        item.title,
        item.durationMs,
        item.lastPositionMs,
        item.lastPlayedAt,
        item.addedAt,
        item.subtitlePath,
        item.seriesId,
        item.seasonNumber,
        item.episodeNumber,
        item.coverMs,
        item.sourceUrl,
      ],
    );
  }

  /// Moves a media row and every table that references its path to a new
  /// filesystem path. Used when a completed download is renamed.
  void renameMediaPath(String oldPath, String newPath, {String? title}) {
    final db = _database;
    db.execute('PRAGMA defer_foreign_keys = ON;');
    db.execute('BEGIN IMMEDIATE;');
    try {
      db.execute(
        'UPDATE media SET path = ?, title = COALESCE(?, title) WHERE path = ?;',
        [newPath, title, oldPath],
      );
      db.execute(
        'UPDATE video_list_items SET media_path = ? WHERE media_path = ?;',
        [newPath, oldPath],
      );
      db.execute('UPDATE bookmarks SET media_path = ? WHERE media_path = ?;', [
        newPath,
        oldPath,
      ]);
      db.execute(
        'UPDATE media_segments SET media_path = ? WHERE media_path = ?;',
        [newPath, oldPath],
      );
      db.execute(
        'UPDATE subtitle_tasks SET media_path = ? WHERE media_path = ?;',
        [newPath, oldPath],
      );
      db.execute('UPDATE video_tone SET media_path = ? WHERE media_path = ?;', [
        newPath,
        oldPath,
      ]);
      db.execute(
        'UPDATE media_audio_pref SET media_path = ? WHERE media_path = ?;',
        [newPath, oldPath],
      );
      db.execute('COMMIT;');
    } catch (_) {
      try {
        db.execute('ROLLBACK;');
      } catch (_) {}
      rethrow;
    }
  }

  void deleteMedia(String path) {
    _database.execute('DELETE FROM media WHERE path = ?;', [path]);
    cleanupOrphanSeries();
  }

  /// Per-video tone overrides keyed by media path (local or remote). The table
  /// cascades on media deletion and is updated by [renameMediaPath].
  Map<String, VideoToneSettings> loadVideoTones() {
    final rows = _database.select(
      'SELECT media_path, settings_json FROM video_tone;',
    );
    final result = <String, VideoToneSettings>{};
    for (final row in rows) {
      final path = row['media_path'] as String? ?? '';
      if (path.isEmpty) continue;
      try {
        result[path] = VideoToneSettings.fromMap(
          jsonDecode(row['settings_json'] as String? ?? '{}'),
        );
      } catch (_) {
        // Ignore malformed rows; global/neutral tone remains usable.
      }
    }
    return result;
  }

  void saveVideoTone(String mediaPath, VideoToneSettings settings) {
    _database.execute(
      '''
      INSERT INTO video_tone (media_path, settings_json, updated_at)
      VALUES (?, ?, ?)
      ON CONFLICT(media_path) DO UPDATE SET
        settings_json = excluded.settings_json,
        updated_at = excluded.updated_at;
      ''',
      [
        mediaPath,
        jsonEncode(settings.normalized().toMap()),
        DateTime.now().millisecondsSinceEpoch,
      ],
    );
  }

  void deleteVideoTone(String mediaPath) {
    _database.execute('DELETE FROM video_tone WHERE media_path = ?;', [
      mediaPath,
    ]);
  }

  /// Per-video audio track preferences keyed by media path. Cascades on media
  /// deletion and is moved by [renameMediaPath].
  Map<String, AudioTrackMemory> loadAudioTrackPreferences() {
    final rows = _database.select(
      'SELECT media_path, pref_json FROM media_audio_pref;',
    );
    final result = <String, AudioTrackMemory>{};
    for (final row in rows) {
      final path = row['media_path'] as String? ?? '';
      if (path.isEmpty) continue;
      try {
        final pref = AudioTrackMemory.fromMap(
          jsonDecode(row['pref_json'] as String? ?? '{}'),
        );
        if (pref.trackId.isNotEmpty) result[path] = pref;
      } catch (_) {
        // Ignore malformed rows; the default audio track remains usable.
      }
    }
    return result;
  }

  void saveAudioTrackPreference(String mediaPath, AudioTrackMemory pref) {
    _database.execute(
      '''
      INSERT INTO media_audio_pref (media_path, pref_json, updated_at)
      VALUES (?, ?, ?)
      ON CONFLICT(media_path) DO UPDATE SET
        pref_json = excluded.pref_json,
        updated_at = excluded.updated_at;
      ''',
      [
        mediaPath,
        jsonEncode(pref.normalized().toMap()),
        DateTime.now().millisecondsSinceEpoch,
      ],
    );
  }

  void deleteAudioTrackPreference(String mediaPath) {
    _database.execute('DELETE FROM media_audio_pref WHERE media_path = ?;', [
      mediaPath,
    ]);
  }

  // ---------------------------------------------------------------------------
  // Series
  // ---------------------------------------------------------------------------

  List<Series> loadSeries(List<MediaItem> media) {
    final rows = _database.select(
      'SELECT * FROM series ORDER BY created_at DESC;',
    );
    final bySeries = <String, List<MediaItem>>{};
    for (final item in media) {
      final id = item.seriesId;
      if (id == null) continue;
      bySeries.putIfAbsent(id, () => []).add(item);
    }
    final result = <Series>[];
    for (final row in rows) {
      final id = row['id'] as String;
      final episodes = bySeries[id] ?? <MediaItem>[];
      if (episodes.isEmpty) continue;
      episodes.sort((a, b) {
        final season = (a.seasonNumber ?? 1).compareTo(b.seasonNumber ?? 1);
        if (season != 0) return season;
        return (a.episodeNumber ?? 0).compareTo(b.episodeNumber ?? 0);
      });
      result.add(
        Series(
          id: id,
          title: row['title'] as String,
          coverVariant: (row['cover_variant'] as int?) ?? 0,
          createdAt: (row['created_at'] as int?) ?? 0,
          episodes: episodes,
        ),
      );
    }
    return result;
  }

  void upsertSeries({
    required String id,
    required String title,
    int coverVariant = 0,
    int? createdAt,
  }) {
    _database.execute(
      '''
      INSERT INTO series (id, title, cover_variant, created_at)
      VALUES (?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET title = excluded.title, cover_variant = excluded.cover_variant;
    ''',
      [
        id,
        title,
        coverVariant,
        createdAt ?? DateTime.now().millisecondsSinceEpoch,
      ],
    );
  }

  void cleanupOrphanSeries() {
    _database.execute(
      'DELETE FROM series WHERE id NOT IN (SELECT DISTINCT series_id FROM media WHERE series_id IS NOT NULL);',
    );
  }

  // ---------------------------------------------------------------------------
  // Video lists
  // ---------------------------------------------------------------------------

  List<VideoList> loadVideoLists() {
    final rows = _database.select(
      'SELECT * FROM video_lists ORDER BY updated_at DESC, created_at DESC;',
    );
    final result = <VideoList>[];
    for (final row in rows) {
      final id = row['id'] as String;
      final itemRows = _database.select(
        'SELECT media_path FROM video_list_items WHERE list_id = ? ORDER BY sort_order ASC;',
        [id],
      );
      result.add(
        VideoList(
          id: id,
          title: row['title'] as String,
          description: (row['description'] as String?) ?? '',
          createdAt: (row['created_at'] as int?) ?? 0,
          updatedAt: (row['updated_at'] as int?) ?? 0,
          paths: itemRows.map((item) => item['media_path'] as String).toList(),
        ),
      );
    }
    return result;
  }

  void createVideoList(VideoList list) {
    final db = _database;
    db.execute('BEGIN;');
    try {
      db.execute(
        'INSERT INTO video_lists (id, title, description, created_at, updated_at) VALUES (?, ?, ?, ?, ?);',
        [list.id, list.title, list.description, list.createdAt, list.updatedAt],
      );
      for (var i = 0; i < list.paths.length; i++) {
        db.execute(
          'INSERT OR IGNORE INTO video_list_items (list_id, media_path, sort_order) VALUES (?, ?, ?);',
          [list.id, list.paths[i], i],
        );
      }
      db.execute('COMMIT;');
    } catch (_) {
      db.execute('ROLLBACK;');
      rethrow;
    }
  }

  void updateVideoList(VideoList list) {
    final db = _database;
    db.execute('BEGIN;');
    try {
      db.execute(
        'UPDATE video_lists SET title = ?, description = ?, updated_at = ? WHERE id = ?;',
        [list.title, list.description, list.updatedAt, list.id],
      );
      _replaceListItems(list.id, list.paths);
      db.execute('COMMIT;');
    } catch (_) {
      db.execute('ROLLBACK;');
      rethrow;
    }
  }

  void _replaceListItems(String listId, List<String> paths) {
    _database.execute('DELETE FROM video_list_items WHERE list_id = ?;', [
      listId,
    ]);
    for (var i = 0; i < paths.length; i++) {
      _database.execute(
        'INSERT OR IGNORE INTO video_list_items (list_id, media_path, sort_order) VALUES (?, ?, ?);',
        [listId, paths[i], i],
      );
    }
  }

  void deleteVideoList(String listId) {
    _database.execute('DELETE FROM video_lists WHERE id = ?;', [listId]);
  }

  /// Sets exactly which lists [path] belongs to. Membership in other lists is
  /// removed; ordering of existing members is preserved.
  void setMediaLists(String path, Set<String> listIds) {
    final lists = loadVideoLists();
    final db = _database;
    db.execute('BEGIN;');
    try {
      for (final list in lists) {
        final shouldContain = listIds.contains(list.id);
        final contains = list.paths.contains(path);
        if (shouldContain && !contains) {
          final maxRow = db.select(
            'SELECT COALESCE(MAX(sort_order), -1) AS m FROM video_list_items WHERE list_id = ?;',
            [list.id],
          );
          final next = ((maxRow.first['m'] as int?) ?? -1) + 1;
          db.execute(
            'INSERT OR IGNORE INTO video_list_items (list_id, media_path, sort_order) VALUES (?, ?, ?);',
            [list.id, path, next],
          );
          db.execute('UPDATE video_lists SET updated_at = ? WHERE id = ?;', [
            DateTime.now().millisecondsSinceEpoch,
            list.id,
          ]);
        } else if (!shouldContain && contains) {
          db.execute(
            'DELETE FROM video_list_items WHERE list_id = ? AND media_path = ?;',
            [list.id, path],
          );
          db.execute('UPDATE video_lists SET updated_at = ? WHERE id = ?;', [
            DateTime.now().millisecondsSinceEpoch,
            list.id,
          ]);
        }
      }
      db.execute('COMMIT;');
    } catch (_) {
      db.execute('ROLLBACK;');
      rethrow;
    }
  }

  // ---------------------------------------------------------------------------
  // Settings
  // ---------------------------------------------------------------------------

  // ---------------------------------------------------------------------------
  // Download tasks
  // ---------------------------------------------------------------------------

  List<DownloadTask> loadDownloadTasks() {
    final rows = _database.select(
      'SELECT * FROM download_tasks ORDER BY created_at DESC;',
    );
    return rows.map((row) {
      return DownloadTask.fromMap({
        'id': row['id'],
        'url': row['url'],
        'title': row['title'],
        'format_selector': row['format_selector'],
        'format_label': row['format_label'],
        'ext': row['ext'],
        'partial_path': row['partial_path'],
        'file_base': row['file_base'],
        'resolved_url': row['resolved_url'],
        'resolve_page': row['resolve_page'],
        'watchable': row['watchable'],
        'output_path': row['output_path'],
        'error': row['error'],
        'downloaded_bytes': row['downloaded_bytes'],
        'total_bytes': row['total_bytes'],
        'speed': row['speed'],
        'eta': row['eta'],
        'progress': row['progress'],
        'status': row['status'],
        'created_at': row['created_at'],
        'updated_at': row['updated_at'],
      });
    }).toList();
  }

  void upsertDownloadTask(DownloadTask task) {
    final data = task.toMap();
    _database.execute(
      '''
      INSERT INTO download_tasks (id, url, title, format_selector, format_label, ext, partial_path, file_base, resolved_url, resolve_page, watchable, output_path, error, downloaded_bytes, total_bytes, speed, eta, progress, status, created_at, updated_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        url = excluded.url,
        title = excluded.title,
        format_selector = excluded.format_selector,
        format_label = excluded.format_label,
        ext = excluded.ext,
        partial_path = excluded.partial_path,
        file_base = excluded.file_base,
        resolved_url = excluded.resolved_url,
        resolve_page = excluded.resolve_page,
        watchable = excluded.watchable,
        output_path = excluded.output_path,
        error = excluded.error,
        downloaded_bytes = excluded.downloaded_bytes,
        total_bytes = excluded.total_bytes,
        speed = excluded.speed,
        eta = excluded.eta,
        progress = excluded.progress,
        status = excluded.status,
        updated_at = excluded.updated_at;
    ''',
      [
        data['id'],
        data['url'],
        data['title'],
        data['format_selector'],
        data['format_label'],
        data['ext'],
        data['partial_path'],
        data['file_base'],
        data['resolved_url'],
        data['resolve_page'],
        data['watchable'],
        data['output_path'],
        data['error'],
        data['downloaded_bytes'],
        data['total_bytes'],
        data['speed'],
        data['eta'],
        data['progress'],
        data['status'],
        data['created_at'],
        data['updated_at'],
      ],
    );
  }

  void deleteDownloadTask(String id) {
    _database.execute('DELETE FROM download_tasks WHERE id = ?;', [id]);
  }

  void clearCompletedDownloads() {
    _database.execute("DELETE FROM download_tasks WHERE status = 'completed';");
  }

  // ---------------------------------------------------------------------------
  // Subtitle tasks
  // ---------------------------------------------------------------------------

  List<SubtitleTask> loadSubtitleTasks() {
    final rows = _database.select(
      'SELECT * FROM subtitle_tasks ORDER BY created_at DESC;',
    );
    return rows
        .map(
          (row) => SubtitleTask.fromMap({
            'id': row['id'],
            'media_path': row['media_path'],
            'title': row['title'],
            'target_language': row['target_language'],
            'use_translation': row['use_translation'],
            'stage': row['stage'],
            'progress': row['progress'],
            'error': row['error'],
            'original_path': row['original_path'],
            'translated_path': row['translated_path'],
            'dual_path': row['dual_path'],
            'asr_model': row['asr_model'],
            'translator_model': row['translator_model'],
            'optimization_profile': row['optimization_profile'],
            'created_at': row['created_at'],
            'updated_at': row['updated_at'],
          }),
        )
        .toList();
  }

  void upsertSubtitleTask(SubtitleTask task) {
    final data = task.toMap();
    _database.execute(
      '''
      INSERT INTO subtitle_tasks (id, media_path, title, target_language, use_translation, stage, progress, error, original_path, translated_path, dual_path, asr_model, translator_model, optimization_profile, created_at, updated_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        stage = excluded.stage,
        progress = excluded.progress,
        error = excluded.error,
        original_path = excluded.original_path,
        translated_path = excluded.translated_path,
        dual_path = excluded.dual_path,
        asr_model = excluded.asr_model,
        translator_model = excluded.translator_model,
        optimization_profile = excluded.optimization_profile,
        updated_at = excluded.updated_at;
    ''',
      [
        data['id'],
        data['media_path'],
        data['title'],
        data['target_language'],
        data['use_translation'],
        data['stage'],
        data['progress'],
        data['error'],
        data['original_path'],
        data['translated_path'],
        data['dual_path'],
        data['asr_model'],
        data['translator_model'],
        data['optimization_profile'],
        data['created_at'],
        data['updated_at'],
      ],
    );
  }

  void deleteSubtitleTask(String id) {
    _database.execute('DELETE FROM subtitle_tasks WHERE id = ?;', [id]);
  }

  // ---------------------------------------------------------------------------
  // Intro / outro segments
  // ---------------------------------------------------------------------------

  PlaybackSegments loadSegments(String mediaPath) {
    final rows = _database.select(
      'SELECT * FROM media_segments WHERE media_path = ?;',
      [mediaPath],
    );
    if (rows.isEmpty) return PlaybackSegments();
    final row = rows.first;
    return PlaybackSegments.fromMap({
      'intro_start_ms': row['intro_start_ms'],
      'intro_end_ms': row['intro_end_ms'],
      'outro_start_ms': row['outro_start_ms'],
      'outro_end_ms': row['outro_end_ms'],
      'outro_duration_ms': row['outro_duration_ms'],
      'skip_intro': row['skip_intro'],
      'skip_outro': row['skip_outro'],
    });
  }

  bool hasSegments(String mediaPath) {
    final rows = _database.select(
      'SELECT 1 FROM media_segments WHERE media_path = ? LIMIT 1;',
      [mediaPath],
    );
    return rows.isNotEmpty;
  }

  void saveSegments(String mediaPath, PlaybackSegments segments) {
    final data = segments.toMap();
    _database.execute(
      '''
      INSERT INTO media_segments (media_path, intro_start_ms, intro_end_ms, outro_start_ms, outro_end_ms, outro_duration_ms, skip_intro, skip_outro)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(media_path) DO UPDATE SET
        intro_start_ms = excluded.intro_start_ms,
        intro_end_ms = excluded.intro_end_ms,
        outro_start_ms = excluded.outro_start_ms,
        outro_end_ms = excluded.outro_end_ms,
        outro_duration_ms = excluded.outro_duration_ms,
        skip_intro = excluded.skip_intro,
        skip_outro = excluded.skip_outro;
    ''',
      [
        mediaPath,
        data['intro_start_ms'],
        data['intro_end_ms'],
        data['outro_start_ms'],
        data['outro_end_ms'],
        data['outro_duration_ms'],
        data['skip_intro'],
        data['skip_outro'],
      ],
    );
  }

  void deleteSegments(String mediaPath) {
    _database.execute('DELETE FROM media_segments WHERE media_path = ?;', [
      mediaPath,
    ]);
  }

  // ---------------------------------------------------------------------------
  // Bookmarks
  // ---------------------------------------------------------------------------

  List<Bookmark> loadBookmarks(String mediaPath) {
    final rows = _database.select(
      'SELECT * FROM bookmarks WHERE media_path = ? ORDER BY time_ms ASC, created_at ASC;',
      [mediaPath],
    );
    return rows
        .map(
          (row) => Bookmark.fromMap({
            'id': row['id'],
            'media_path': row['media_path'],
            'time_ms': row['time_ms'],
            'note': row['note'],
            'created_at': row['created_at'],
          }),
        )
        .toList();
  }

  void upsertBookmark(Bookmark bookmark) {
    final data = bookmark.toMap();
    _database.execute(
      '''
      INSERT INTO bookmarks (id, media_path, time_ms, note, created_at)
      VALUES (?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        time_ms = excluded.time_ms,
        note = excluded.note;
    ''',
      [
        data['id'],
        data['media_path'],
        data['time_ms'],
        data['note'],
        data['created_at'],
      ],
    );
  }

  void deleteBookmark(String id) {
    _database.execute('DELETE FROM bookmarks WHERE id = ?;', [id]);
  }

  // ---------------------------------------------------------------------------
  // Settings
  // ---------------------------------------------------------------------------

  Map<String, dynamic> loadSettings() {
    final rows = _database.select('SELECT key, value FROM app_settings;');
    final result = <String, dynamic>{};
    for (final row in rows) {
      try {
        result[row['key'] as String] = jsonDecode(row['value'] as String);
      } catch (_) {
        // Ignore malformed single keys.
      }
    }
    return result;
  }

  void saveSettings(Map<String, dynamic> settings) {
    final db = _database;
    db.execute('BEGIN;');
    try {
      for (final entry in settings.entries) {
        db.execute(
          'INSERT INTO app_settings (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value;',
          [entry.key, jsonEncode(entry.value)],
        );
      }
      db.execute('COMMIT;');
    } catch (_) {
      db.execute('ROLLBACK;');
      rethrow;
    }
  }

  void close() {
    _db?.close();
    _db = null;
  }
}
