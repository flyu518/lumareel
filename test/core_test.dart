// ignore_for_file: deprecated_member_use

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumareel/models/collections.dart';
import 'package:lumareel/models/audio_track_option.dart';
import 'package:lumareel/models/bookmark.dart';
import 'package:lumareel/models/download_task.dart';
import 'package:lumareel/models/media_item.dart';
import 'package:lumareel/models/playback_segments.dart';
import 'package:lumareel/models/subtitle_cue.dart';
import 'package:lumareel/models/subtitle_task.dart';
import 'package:lumareel/services/lumareel_database.dart';
import 'package:lumareel/services/library_filter.dart';
import 'package:lumareel/services/loop_range.dart';
import 'package:lumareel/services/local_translation.dart';
import 'package:lumareel/services/download_utils.dart';
import 'package:lumareel/services/media_cover.dart'
    show displayedProgressFrameMs, progressFrameMsFor;
import 'package:lumareel/services/playlist_queue.dart';
import 'package:lumareel/services/providers.dart';
import 'package:lumareel/services/player_gestures.dart';
import 'package:lumareel/services/playback_buffer.dart';
import 'package:lumareel/services/playback_extras.dart';
import 'package:lumareel/services/playback_loop_mode.dart';
import 'package:lumareel/services/playback_control_spec.dart';
import 'package:lumareel/services/playback_shortcuts.dart';
import 'package:lumareel/services/mini_window_geometry.dart';
import 'package:lumareel/services/ai_config_guides.dart';
import 'package:lumareel/services/recording.dart';
import 'package:lumareel/services/resolver_rule_examples.dart';
import 'package:lumareel/services/series_parser.dart';
import 'package:lumareel/services/series_grouping.dart';
import 'package:lumareel/services/sleep_timer.dart';
import 'package:lumareel/services/subtitle_formatter.dart';
import 'package:lumareel/services/subtitle_filter.dart';
import 'package:lumareel/services/subtitle_layout.dart';
import 'package:lumareel/services/subtitle_audio.dart';
import 'package:lumareel/services/subtitle_mode.dart';
import 'package:lumareel/services/subtitle_pipeline.dart';
import 'package:lumareel/services/subtitle_parser.dart';
import 'package:lumareel/services/subtitle_profile_store.dart';
import 'package:lumareel/services/subtitle_timing.dart';
import 'package:lumareel/ui/subtitle_overlay.dart';
import 'package:lumareel/services/tool_manager.dart';
import 'package:lumareel/services/translation_quality.dart';
import 'package:lumareel/services/video_tone.dart';
import 'package:lumareel/services/web_playback_resolver.dart';
import 'package:lumareel/services/ytdlp_service.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:lumareel/theme.dart';
import 'package:lumareel/ui/loop_timeline.dart';
import 'package:lumareel/ui/draggable_dialog.dart';
import 'package:lumareel/ui/widgets.dart';

void main() {
  group('SRT parser', () {
    test('parses BOM, CRLF, multi-line text and strips markup', () {
      const source =
          '\uFEFF1\r\n'
          '00:00:01,000 --> 00:00:03,500\r\n'
          '<i>Hello</i> world\r\n'
          'Second line\r\n'
          '\r\n'
          '2\r\n'
          '00:00:04.250 --> 00:00:06.000\r\n'
          'Next cue\r\n';

      final cues = parseSrt(source);

      expect(cues, hasLength(2));
      expect(cues.first.startMs, 1000);
      expect(cues.first.endMs, 3500);
      expect(cues.first.text, 'Hello world\nSecond line');
      expect(cues.last.startMs, 4250);
      expect(cues.last.text, 'Next cue');
    });

    test('ignores invalid blocks and sorts by start time', () {
      const source =
          '2\n00:00:05,000 --> 00:00:06,000\nLater\n\n'
          'bad block\n\n'
          '1\n00:00:01,000 --> 00:00:02,000\nEarlier\n';
      final cues = parseSrt(source);
      expect(cues.map((cue) => cue.text), ['Earlier', 'Later']);
    });
  });

  group('series filename parser', () {
    test('recognises SxxExx and removes quality tags from title', () {
      final guess = parseSeriesFromFilename(
        r'D:\media\North Road S01E03 1080p WEB-DL.mp4',
      );
      expect(guess, isNotNull);
      expect(guess!.title, 'North Road');
      expect(guess.season, 1);
      expect(guess.episode, 3);
    });

    test('recognises Chinese 第 N 集 and EP markers', () {
      final cn = parseSeriesFromFilename(r'D:\media\北境公路 第03集.mp4');
      expect(cn!.title, '北境公路');
      expect(cn.episode, 3);

      final ep = parseSeriesFromFilename('Some Show EP7.mkv');
      expect(ep!.title, 'Some Show');
      expect(ep.episode, 7);

      final separator = parseSeriesFromFilename('示例剧 · 第3集.mp4');
      expect(separator!.title, '示例剧');
      expect(separator.episode, 3);
    });

    test('does not group ordinary single videos', () {
      expect(
        parseSeriesFromFilename(r'D:\media\Holiday 2026 1080p.mp4'),
        isNull,
      );
      expect(parseSeriesFromFilename(r'D:\media\holiday.mp4'), isNull);
    });
  });

  group('SQLite database', () {
    late LumareelDatabase db;

    setUp(() async {
      db = LumareelDatabase(inMemory: true);
      await db.init();
    });

    tearDown(() {
      db.close();
    });

    test('stores media and groups episodes into a series', () {
      db.upsertSeries(id: 'series-1', title: '北境公路');
      final ep2 = MediaItem(
        path: r'D:\videos\Northbound S01E02.mp4',
        title: '雪线之上',
        durationMs: 253000,
        seasonNumber: 1,
        episodeNumber: 2,
        seriesId: 'series-1',
      );
      final ep1 = MediaItem(
        path: r'D:\videos\Northbound S01E01.mp4',
        title: '出发前夜',
        durationMs: 253000,
        seasonNumber: 1,
        episodeNumber: 1,
        seriesId: 'series-1',
      );
      db.upsertMedia(ep2);
      db.upsertMedia(ep1);
      db.upsertMedia(
        MediaItem(path: r'D:\videos\standalone.mp4', title: '单视频'),
      );

      final media = db.loadMedia();
      expect(media, hasLength(3));
      final series = db.loadSeries(media);
      expect(series, hasLength(1));
      expect(series.first.title, '北境公路');
      expect(series.first.episodes.map((episode) => episode.episodeNumber), [
        1,
        2,
      ]);
      expect(series.first.episodes.first.lastPositionMs, 0);
    });

    test('supports multiple video-list memberships and cascade cleanup', () {
      final a = MediaItem(path: r'D:\videos\a.mp4', title: 'A');
      final b = MediaItem(path: r'D:\videos\b.mp4', title: 'B');
      db.upsertMedia(a);
      db.upsertMedia(b);

      final now = DateTime.now().millisecondsSinceEpoch;
      db.createVideoList(
        VideoList(
          id: 'list-a',
          title: '夜间公路',
          description: 'demo',
          createdAt: now,
          updatedAt: now,
          paths: [a.path],
        ),
      );
      final listB = VideoList(
        id: 'list-b',
        title: '收藏',
        createdAt: now,
        updatedAt: now,
      );
      db.createVideoList(listB);

      db.setMediaLists(a.path, {'list-a', 'list-b'});
      db.setMediaLists(b.path, {'list-b'});
      db.upsertMedia(MediaItem(path: r'D:\videos\c.mp4', title: 'C'));

      var lists = db.loadVideoLists();
      expect(lists, hasLength(2));
      final night = lists.firstWhere((list) => list.id == 'list-a');
      final favorites = lists.firstWhere((list) => list.id == 'list-b');
      expect(night.paths, [a.path]);
      expect(favorites.paths, containsAll([a.path, b.path]));

      // Removing a media item also removes it from every list and cleans the list.
      db.deleteMedia(a.path);
      lists = db.loadVideoLists();
      expect(lists.firstWhere((list) => list.id == 'list-a').paths, isEmpty);
      expect(lists.firstWhere((list) => list.id == 'list-b').paths, [b.path]);

      db.deleteVideoList('list-b');
      expect(db.loadVideoLists().where((list) => list.id == 'list-b'), isEmpty);
    });

    test('persists settings and survives reopening a file database', () async {
      final temp = await Directory.systemTemp.createTemp('lumareel_db_test_');
      final path = '${temp.path}/lumareel.sqlite';
      var fileDb = LumareelDatabase(pathOverride: path);
      await fileDb.init();
      fileDb.saveSettings({
        'volume': 0.6,
        'speed': 1.25,
        'subtitles': false,
        'loopPlaylist': false,
      });
      fileDb.close();

      fileDb = LumareelDatabase(pathOverride: path);
      await fileDb.init();
      final settings = fileDb.loadSettings();
      expect(settings['volume'], 0.6);
      expect(settings['loopPlaylist'], false);
      fileDb.close();
      await temp.delete(recursive: true);
    });

    test('stores download tasks and clears only completed ones', () {
      final now = DateTime.now().millisecondsSinceEpoch;
      final running = DownloadTask(
        id: 'dl-1',
        url: 'https://example.com/video',
        title: '测试视频',
        formatSelector: 'best',
        formatLabel: '最佳可用 · 单文件',
        progress: 0.42,
        downloadedBytes: 1024,
        totalBytes: 2048,
        status: DownloadStatus.downloading,
        createdAt: now,
        updatedAt: now,
      );
      final done = DownloadTask(
        id: 'dl-2',
        url: 'https://example.com/done',
        title: '已完成',
        formatSelector: 'best',
        formatLabel: '最佳可用 · 单文件',
        outputPath: r'D:\downloads\done.mp4',
        progress: 1,
        status: DownloadStatus.completed,
        createdAt: now - 10,
        updatedAt: now,
      );
      db.upsertDownloadTask(running);
      db.upsertDownloadTask(done);

      var tasks = db.loadDownloadTasks();
      expect(tasks, hasLength(2));
      expect(tasks.firstWhere((task) => task.id == 'dl-1').progress, 0.42);
      expect(
        tasks.firstWhere((task) => task.id == 'dl-2').outputPath,
        r'D:\downloads\done.mp4',
      );

      db.clearCompletedDownloads();
      tasks = db.loadDownloadTasks();
      expect(tasks.map((task) => task.id), ['dl-1']);
    });

    test('stores cover frame and watch-while-downloading fields', () {
      final now = DateTime.now().millisecondsSinceEpoch;
      db.upsertMedia(
        MediaItem(
          path: r'D:\videos\cover.mp4',
          title: '封面测试',
          durationMs: 20000,
          coverMs: 7500,
          sourceUrl: 'https://example.com/watch/cover',
        ),
      );
      final media = db.loadMedia().single;
      expect(media.coverMs, 7500);
      expect(media.sourceUrl, 'https://example.com/watch/cover');

      db.upsertDownloadTask(
        DownloadTask(
          id: 'dl-watch',
          url: 'https://example.com/watch',
          title: '边下边看',
          formatSelector: 'best[ext=mp4]',
          formatLabel: '单文件',
          partialPath: r'D:\downloads\边下边看.mp4',
          fileBase: '边下边看',
          resolvedUrl: 'https://cdn.example.com/video/index.m3u8?sign=abc',
          watchable: true,
          status: DownloadStatus.downloading,
          createdAt: now,
          updatedAt: now,
        ),
      );
      final task = db.loadDownloadTasks().single;
      expect(task.partialPath, r'D:\downloads\边下边看.mp4');
      expect(task.fileBase, '边下边看');
      expect(
        task.resolvedUrl,
        'https://cdn.example.com/video/index.m3u8?sign=abc',
      );
      expect(task.watchable, isTrue);
    });

    test('stores the lazy webpage resolution flag for batch downloads', () {
      final now = DateTime.now().millisecondsSinceEpoch;
      db.upsertDownloadTask(
        DownloadTask(
          id: 'dl-batch',
          url: 'https://example.com/vodplay/6-1-1.html',
          title: '示例剧 · 第1集',
          formatSelector: 'bestvideo*+bestaudio/best',
          formatLabel: '批量下载',
          resolvePage: true,
          status: DownloadStatus.queued,
          createdAt: now,
          updatedAt: now,
        ),
      );
      db.upsertDownloadTask(
        DownloadTask(
          id: 'dl-direct',
          url: 'https://example.com/direct',
          title: '普通任务',
          formatSelector: 'best',
          formatLabel: '普通',
          createdAt: now + 1,
          updatedAt: now + 1,
        ),
      );
      final tasks = db.loadDownloadTasks();
      expect(
        tasks.firstWhere((task) => task.id == 'dl-batch').resolvePage,
        isTrue,
      );
      expect(
        tasks.firstWhere((task) => task.id == 'dl-direct').resolvePage,
        isFalse,
      );
    });

    test('renames a media path across lists and bookmarks', () {
      const oldPath = r'D:\downloads\old.mp4';
      const newPath = r'D:\downloads\new.mp4';
      final now = DateTime.now().millisecondsSinceEpoch;
      db.upsertMedia(MediaItem(path: oldPath, title: '旧名称'));
      db.createVideoList(
        VideoList(
          id: 'list-rename',
          title: '重命名测试',
          createdAt: now,
          updatedAt: now,
          paths: const [oldPath],
        ),
      );
      db.upsertBookmark(
        Bookmark(
          id: 'bm-rename',
          mediaPath: oldPath,
          timeMs: 3000,
          note: '保留',
          createdAt: now,
        ),
      );

      db.renameMediaPath(oldPath, newPath, title: '新名称');

      final media = db.loadMedia().single;
      expect(media.path, newPath);
      expect(media.title, '新名称');
      expect(db.loadVideoLists().single.paths, [newPath]);
      final bookmark = db.loadBookmarks(newPath).single;
      expect(bookmark.id, 'bm-rename');
      expect(db.loadBookmarks(oldPath), isEmpty);
    });

    test(
      'migrates an existing database with old media/download tables',
      () async {
        final temp = await Directory.systemTemp.createTemp(
          'lumareel_migration_',
        );
        final file = p.join(temp.path, 'old.sqlite');
        final raw = sqlite.sqlite3.open(file);
        raw.execute('''
        CREATE TABLE media (
          path TEXT PRIMARY KEY,
          title TEXT NOT NULL,
          duration_ms INTEGER NOT NULL DEFAULT 0,
          last_position_ms INTEGER NOT NULL DEFAULT 0,
          last_played_at INTEGER NOT NULL DEFAULT 0,
          added_at INTEGER NOT NULL,
          subtitle_path TEXT,
          series_id TEXT,
          season_number INTEGER,
          episode_number INTEGER
        );
      ''');
        raw.execute('''
        CREATE TABLE download_tasks (
          id TEXT PRIMARY KEY,
          url TEXT NOT NULL,
          title TEXT NOT NULL,
          format_selector TEXT NOT NULL,
          format_label TEXT NOT NULL,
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
        raw.execute('''
        CREATE TABLE media_segments (
          media_path TEXT PRIMARY KEY,
          intro_start_ms INTEGER NOT NULL DEFAULT 0,
          intro_end_ms INTEGER NOT NULL DEFAULT 0,
          outro_start_ms INTEGER NOT NULL DEFAULT 0,
          outro_end_ms INTEGER NOT NULL DEFAULT 0,
          skip_intro INTEGER NOT NULL DEFAULT 0,
          skip_outro INTEGER NOT NULL DEFAULT 0
        );
      ''');
        raw.execute(
          "INSERT INTO media_segments (media_path, intro_end_ms, skip_intro) VALUES (?, ?, ?);",
          [r'D:\videos\old-seg.mp4', 5000, 1],
        );
        raw.dispose();

        final oldDb = LumareelDatabase(pathOverride: file);
        await oldDb.init();
        try {
          oldDb.upsertMedia(
            MediaItem(path: r'D:\videos\old.mp4', title: '旧库媒体', coverMs: 4200),
          );
          expect(oldDb.loadMedia().single.coverMs, 4200);
          expect(oldDb.loadMedia().single.sourceUrl, isNull);
          final oldSegments = oldDb.loadSegments(r'D:\videos\old-seg.mp4');
          expect(oldSegments.introEndMs, 5000);
          expect(oldSegments.skipIntro, isTrue);
          expect(oldSegments.outroDurationMs, 0);
          oldDb.upsertDownloadTask(
            DownloadTask(
              id: 'dl-old',
              url: 'https://example.com/old',
              title: '旧下载',
              formatSelector: 'best',
              formatLabel: '单文件',
              partialPath: r'D:\downloads\旧下载.mp4',
              fileBase: '旧下载',
              watchable: true,
              createdAt: 1,
              updatedAt: 2,
            ),
          );
          final task = oldDb.loadDownloadTasks().single;
          expect(task.partialPath, r'D:\downloads\旧下载.mp4');
          expect(task.fileBase, '旧下载');
          expect(task.watchable, isTrue);
          expect(task.resolvePage, isFalse);
        } finally {
          oldDb.close();
          await temp.delete(recursive: true);
        }
      },
    );

    test('stores subtitle tasks and stage transitions', () {
      final now = DateTime.now().millisecondsSinceEpoch;
      final task = SubtitleTask(
        id: 'st-1',
        mediaPath: r'D:\videos\demo.mp4',
        title: 'demo',
        targetLanguage: '简体中文',
        useTranslation: true,
        createdAt: now,
        updatedAt: now,
      );
      db.upsertSubtitleTask(task);
      task.stage = SubtitleStage.transcribing;
      task.progress = 0.4;
      task.updatedAt = now + 10;
      db.upsertSubtitleTask(task);

      final loaded = db.loadSubtitleTasks();
      expect(loaded, hasLength(1));
      expect(loaded.first.stage, SubtitleStage.transcribing);
      expect(loaded.first.progress, 0.4);
      expect(loaded.first.useTranslation, isTrue);

      task.stage = SubtitleStage.waitingTranslation;
      task.progress = 0.66;
      task.originalPath = r'D:\videos\demo.lumareel.srt';
      task.asrModel = '本地 Whisper · ggml-tiny.bin';
      task.translatorModel = '本地 · translategemma-4b-it-Q4_K_M.gguf';
      task.optimizationProfile = '私人场景';
      task.updatedAt = now + 20;
      db.upsertSubtitleTask(task);
      final waiting = db.loadSubtitleTasks().first;
      expect(waiting.stage, SubtitleStage.waitingTranslation);
      expect(waiting.originalPath, r'D:\videos\demo.lumareel.srt');
      expect(waiting.useTranslation, isTrue);
      expect(waiting.asrModel, '本地 Whisper · ggml-tiny.bin');
      expect(waiting.translatorModel, '本地 · translategemma-4b-it-Q4_K_M.gguf');
      expect(waiting.optimizationProfile, '私人场景');

      db.deleteSubtitleTask('st-1');
      expect(db.loadSubtitleTasks(), isEmpty);
    });

    test('stores intro/outro segments and removes them with media', () {
      db.upsertMedia(MediaItem(path: r'D:\videos\seg.mp4', title: 'seg'));
      db.saveSegments(
        r'D:\videos\seg.mp4',
        PlaybackSegments(
          introStartMs: 0,
          introEndMs: 18000,
          outroStartMs: 235000,
          outroEndMs: 253000,
          outroDurationMs: 18000,
          skipIntro: true,
          skipOutro: true,
        ),
      );
      final loaded = db.loadSegments(r'D:\videos\seg.mp4');
      expect(loaded.introEndMs, 18000);
      expect(loaded.outroStartMs, 235000);
      expect(loaded.outroDurationMs, 18000);
      expect(loaded.skipIntro, isTrue);
      db.deleteMedia(r'D:\videos\seg.mp4');
      expect(db.loadSegments(r'D:\videos\seg.mp4').hasIntro, isFalse);
    });

    test('resolves relative outro length across different video durations', () {
      final segments = PlaybackSegments(
        introEndMs: 15000,
        outroDurationMs: 30000,
        skipIntro: true,
        skipOutro: true,
      );
      expect(segments.hasIntro, isTrue);
      expect(segments.hasOutro, isTrue);
      expect(segments.resolvedOutroStartMs(600000), 570000);
      expect(segments.resolvedOutroEndMs(600000), 600000);
      expect(segments.resolvedOutroStartMs(90000), 60000);
      expect(segments.resolvedOutroEndMs(90000), 90000);
      expect(segments.resolvedOutroStartMs(20000), 0);
      expect(segments.resolvedOutroEndMs(20000), 20000);

      final restored = PlaybackSegments.fromMap(segments.toMap());
      expect(restored.outroDurationMs, 30000);
      expect(restored.resolvedOutroStartMs(120000), 90000);

      final absolute = PlaybackSegments(
        outroStartMs: 235000,
        outroEndMs: 253000,
      );
      expect(absolute.resolvedOutroStartMs(300000), 235000);
      expect(absolute.resolvedOutroEndMs(300000), 253000);
    });

    test('detects saved intro/outro without creating a default row', () {
      const path = r'D:\videos\inherit.mp4';
      db.upsertMedia(MediaItem(path: path, title: 'inherit'));
      expect(db.hasSegments(path), isFalse);
      db.saveSegments(
        path,
        PlaybackSegments(introEndMs: 3000, skipIntro: true),
      );
      expect(db.hasSegments(path), isTrue);
      db.deleteSegments(path);
      expect(db.hasSegments(path), isFalse);
    });

    test('orders previous episodes first for intro/outro fallback', () {
      const episodes = ['ep1', 'ep2', 'ep3', 'ep4'];
      expect(segmentFallbackCandidates(episodes, 'ep3'), ['ep2', 'ep1', 'ep4']);
      expect(segmentFallbackCandidates(episodes, 'ep1'), ['ep2', 'ep3', 'ep4']);
      expect(segmentFallbackCandidates(episodes, 'ep4'), ['ep3', 'ep2', 'ep1']);
      expect(segmentFallbackCandidates(episodes, 'unknown'), [
        'ep1',
        'ep2',
        'ep3',
        'ep4',
      ]);
    });

    test(
      'stores bookmarks per media, edits notes and cascades on media delete',
      () {
        final path = r'D:\videos\bookmarks.mp4';
        db.upsertMedia(MediaItem(path: path, title: 'bookmarks'));
        final late = Bookmark(
          id: 'bm-late',
          mediaPath: path,
          timeMs: 5000,
          note: '第二处',
          createdAt: 2,
        );
        final early = Bookmark(
          id: 'bm-early',
          mediaPath: path,
          timeMs: 2000,
          note: '',
          createdAt: 1,
        );
        db.upsertBookmark(late);
        db.upsertBookmark(early);

        final loaded = db.loadBookmarks(path);
        expect(loaded.map((bookmark) => bookmark.id), ['bm-early', 'bm-late']);
        expect(loaded.first.note, isEmpty);

        db.upsertBookmark(late.copyWith(note: '已编辑'));
        expect(db.loadBookmarks(path).last.note, '已编辑');

        db.deleteBookmark('bm-early');
        expect(db.loadBookmarks(path).single.id, 'bm-late');

        db.deleteMedia(path);
        expect(db.loadBookmarks(path), isEmpty);
      },
    );
  });

  group('subtitle formatting', () {
    test(
      'falls back to original-only local subtitles without cloud translation',
      () {
        expect(defaultSubtitleTargetLanguage(cloudReady: false), '仅识别原文');
        expect(defaultSubtitleTargetLanguage(cloudReady: true), '简体中文');
        expect(
          effectiveSubtitleTargetLanguage('English', cloudReady: false),
          '仅识别原文',
        );
        expect(
          effectiveSubtitleTargetLanguage('English', cloudReady: true),
          'English',
        );
        expect(
          effectiveSubtitleTargetLanguage('仅识别原文', cloudReady: true),
          '仅识别原文',
        );
        expect(subtitleNeedsTranslation('仅识别原文'), isFalse);
        expect(subtitleNeedsTranslation('English'), isTrue);
      },
    );

    test('formats and round-trips SRT segments', () {
      final srt = formatSrt(const [
        SubtitleSegment(startMs: 1000, endMs: 3500, text: '第一句'),
        SubtitleSegment(startMs: 3661000, endMs: 3665000, text: 'Second line'),
      ]);
      final cues = parseSrt(srt);
      expect(cues, hasLength(2));
      expect(cues.first.startMs, 1000);
      expect(cues.first.endMs, 3500);
      expect(cues.first.text, '第一句');
      expect(cues.last.startMs, 3661000);
      expect(srt, contains('01:01:01,000 --> 01:01:05,000'));
    });

    test('maps target languages to sidecar tags', () {
      expect(languageTag('简体中文'), 'zh');
      expect(languageTag('繁體中文'), 'zh-TW');
      expect(languageTag('English'), 'en');
    });

    test('no-translation provider preserves texts', () async {
      final provider = NoTranslationProvider();
      expect(provider.isAvailable, isTrue);
      expect(await provider.translate(['a', 'b'], targetLanguage: '简体中文'), [
        'a',
        'b',
      ]);
    });

    test('pipeline runs ffmpeg extraction, providers and SRT export', () async {
      final appData = Platform.environment['APPDATA'];
      final ffmpeg = appData == null
          ? ''
          : p.join(appData, 'com.lumareel', 'lumareel', 'tools', 'ffmpeg.exe');
      if (ffmpeg.isEmpty || !File(ffmpeg).existsSync()) {
        markTestSkipped('ffmpeg tool not installed on this machine');
        return;
      }
      final temp = await Directory.systemTemp.createTemp(
        'lumareel_pipeline_test_',
      );
      try {
        final video = p.join(temp.path, 'demo.mp4');
        final make = await Process.run(ffmpeg, [
          '-hide_banner',
          '-loglevel',
          'error',
          '-y',
          '-f',
          'lavfi',
          '-i',
          'color=c=black:s=64x64:d=1',
          '-f',
          'lavfi',
          '-i',
          'sine=frequency=440:duration=1',
          '-shortest',
          video,
        ]);
        expect(make.exitCode, 0, reason: make.stderr.toString());
        final stages = <SubtitleStage>[];
        final pipeline = SubtitlePipeline(
          ffmpegPath: ffmpeg,
          asr: _FakeAsr(),
          translator: _FakeTranslator(),
          targetLanguage: '简体中文',
          useTranslation: true,
        );
        final result = await pipeline.run(
          video,
          onStage: (stage, _) => stages.add(stage),
        );

        expect(stages, contains(SubtitleStage.extracting));
        expect(stages.last, SubtitleStage.completed);
        expect(await File(result.originalPath).exists(), isTrue);
        expect(result.translatedPath, isNotNull);
        expect(await File(result.translatedPath!).exists(), isTrue);
        expect(result.dualPath, isNotNull);
        final original = parseSrt(
          await File(result.originalPath).readAsString(),
        );
        expect(original, hasLength(2));
        final dual = parseSrt(await File(result.dualPath!).readAsString());
        expect(dual.first.text, '你好\n你好');
      } finally {
        await temp.delete(recursive: true);
      }
    });

    test(
      'pipeline recognizes first and reuses original SRT for translation',
      () async {
        final appData = Platform.environment['APPDATA'];
        final ffmpeg = appData == null
            ? ''
            : p.join(
                appData,
                'com.lumareel',
                'lumareel',
                'tools',
                'ffmpeg.exe',
              );
        if (ffmpeg.isEmpty || !File(ffmpeg).existsSync()) {
          markTestSkipped('ffmpeg tool not installed on this machine');
          return;
        }
        final temp = await Directory.systemTemp.createTemp(
          'lumareel_pipeline_split_test_',
        );
        try {
          final video = p.join(temp.path, 'demo.mp4');
          final make = await Process.run(ffmpeg, [
            '-hide_banner',
            '-loglevel',
            'error',
            '-y',
            '-f',
            'lavfi',
            '-i',
            'color=c=black:s=64x64:d=1',
            '-f',
            'lavfi',
            '-i',
            'sine=frequency=440:duration=1',
            '-shortest',
            video,
          ]);
          expect(make.exitCode, 0, reason: make.stderr.toString());

          final recognizeStages = <SubtitleStage>[];
          final recognizer = SubtitlePipeline(
            ffmpegPath: ffmpeg,
            asr: _FakeAsr(),
          );
          final recognition = await recognizer.recognize(
            video,
            onStage: (stage, _) => recognizeStages.add(stage),
          );
          expect(recognizeStages, [
            SubtitleStage.extracting,
            SubtitleStage.transcribing,
          ]);
          expect(await File(recognition.originalPath).exists(), isTrue);
          final base = p.withoutExtension(video);
          expect(await File('$base.lumareel.zh.srt').exists(), isFalse);
          expect(await File('$base.lumareel.dual.srt').exists(), isFalse);

          // The original SRT is enough to resume translation without Whisper.
          final reloaded = await loadRecognizedSubtitle(
            recognition.originalPath,
          );
          expect(reloaded, isNotNull);
          expect(reloaded!.segments.map((segment) => segment.text).toList(), [
            '你好',
            '世界',
          ]);

          final translateStages = <SubtitleStage>[];
          final translatorPipeline = SubtitlePipeline(
            translator: _FakeTranslator(),
            targetLanguage: '简体中文',
            useTranslation: true,
          );
          final result = await translatorPipeline.translateAndExport(
            reloaded,
            video,
            onStage: (stage, _) => translateStages.add(stage),
          );
          expect(translateStages, [
            SubtitleStage.translating,
            SubtitleStage.exporting,
          ]);
          expect(result.originalPath, recognition.originalPath);
          expect(await File(result.translatedPath!).exists(), isTrue);
          final dual = parseSrt(await File(result.dualPath!).readAsString());
          expect(dual.first.text, '你好\n你好');
        } finally {
          await temp.delete(recursive: true);
        }
      },
    );

    test('pipeline sends compressed audio to cloud ASR', () async {
      final appData = Platform.environment['APPDATA'];
      final ffmpeg = appData == null
          ? ''
          : p.join(appData, 'com.lumareel', 'lumareel', 'tools', 'ffmpeg.exe');
      if (ffmpeg.isEmpty || !File(ffmpeg).existsSync()) {
        markTestSkipped('ffmpeg tool not installed on this machine');
        return;
      }
      final temp = await Directory.systemTemp.createTemp(
        'lumareel_pipeline_cloud_test_',
      );
      try {
        final video = p.join(temp.path, 'demo.mp4');
        final make = await Process.run(ffmpeg, [
          '-hide_banner',
          '-loglevel',
          'error',
          '-y',
          '-f',
          'lavfi',
          '-i',
          'color=c=black:s=64x64:d=1',
          '-f',
          'lavfi',
          '-i',
          'sine=frequency=440:duration=1',
          '-shortest',
          video,
        ]);
        expect(make.exitCode, 0, reason: make.stderr.toString());
        final fake = _CloudFakeAsr();
        final stages = <SubtitleStage>[];
        final pipeline = SubtitlePipeline(ffmpegPath: ffmpeg, asr: fake);
        final recognition = await pipeline.recognize(
          video,
          onStage: (stage, _) => stages.add(stage),
        );
        expect(stages, [SubtitleStage.extracting, SubtitleStage.transcribing]);
        expect(fake.audioSeen, isNotNull);
        expect(p.extension(fake.audioSeen!), '.mp3');
        expect(await File(recognition.originalPath).exists(), isTrue);
        expect(recognition.segments.first.text, '云端口播');
      } finally {
        await temp.delete(recursive: true);
      }
    });
  });

  group('yt-dlp helpers', () {
    test('builds download args with resume and fragment concurrency', () {
      final parallel = YtDlpService.buildDownloadArgs(
        formatSelector: 'best',
        outputTemplate: r'D:\downloads\out.%(ext)s',
        downloadUrl: 'https://example.com/video',
        watchable: true,
        ffmpegPath: r'D:\tools\ffmpeg.exe',
        concurrentFragments: 4,
      );
      expect(parallel, contains('--continue'));
      expect(parallel, containsAllInOrder(['--concurrent-fragments', '4']));
      expect(parallel, contains('--no-part'));
      expect(
        parallel,
        containsAllInOrder(['--ffmpeg-location', r'D:\tools\ffmpeg.exe']),
      );
      expect(parallel.last, 'https://example.com/video');

      final sequential = YtDlpService.buildDownloadArgs(
        formatSelector: 'best[ext=mp4]/best',
        outputTemplate: r'D:\downloads\out.%(ext)s',
        downloadUrl: 'https://example.com/video',
        watchable: false,
        concurrentFragments: 1,
      );
      expect(sequential, isNot(contains('--concurrent-fragments')));
      expect(sequential, isNot(contains('--no-part')));
      expect(sequential, contains('--continue'));
    });

    test(
      'builds best + progressive format choices without video-only formats',
      () {
        final options = YtDlpService.buildFormats({
          'formats': [
            {
              'format_id': '137',
              'ext': 'mp4',
              'height': 1080,
              'vcodec': 'avc1',
              'acodec': 'none',
              'filesize': 50000000,
            },
            {
              'format_id': '22',
              'ext': 'mp4',
              'height': 720,
              'vcodec': 'avc1',
              'acodec': 'mp4a',
              'filesize': 20000000,
            },
            {
              'format_id': '18',
              'ext': 'mp4',
              'height': 360,
              'vcodec': 'avc1',
              'acodec': 'mp4a',
              'filesize': 5000000,
            },
            {
              'format_id': '251',
              'ext': 'webm',
              'height': null,
              'vcodec': 'none',
              'acodec': 'opus',
            },
          ],
        }, hasFfmpeg: true);

        expect(options.first.selector, 'bestvideo*+bestaudio/best');
        expect(options.where((option) => option.selector == '137'), isEmpty);
        expect(options.where((option) => option.selector == '251'), isEmpty);
        expect(options.skip(1).map((option) => option.height), [720, 360]);
        expect(options[1].label, contains('720p'));
        expect(options[1].label, contains('MP4'));
      },
    );

    test('falls back to single-file best when ffmpeg is missing', () {
      final options = YtDlpService.buildFormats({
        'formats': const [],
      }, hasFfmpeg: false);
      expect(options.single.selector, 'best[ext=mp4]/best');
    });

    test('parses progress template output', () {
      final parsed = YtDlpService.parseProgressLine(
        'download:1048576|2097152|NA|524288|4| 50.0%',
      );
      expect(parsed, isNotNull);
      expect(parsed!['downloaded'], 1048576);
      expect(parsed['total'], 2097152);
      expect(parsed['speed'], 524288.0);
      expect(parsed['eta'], 4);
      expect(parsed['progress'], closeTo(0.5, 0.001));
      final raw = YtDlpService.parseProgressLine('1024|2048|NA|512|4| 50.0%');
      expect(raw!['progress'], closeTo(0.5, 0.001));
      expect(
        YtDlpService.parseProgressLine('[download] Destination: test.mp4'),
        isNull,
      );
    });

    test('extracts the first URL from copied text', () {
      expect(
        extractFirstUrl('看看这个 https://example.com/watch/video?id=1 不错'),
        'https://example.com/watch/video?id=1',
      );
      expect(
        extractFirstUrl('https://example.com/a.mp4'),
        'https://example.com/a.mp4',
      );
      expect(extractFirstUrl('没有链接的一段文本'), isNull);
      expect(extractFirstUrl('  '), isNull);
    });
  });

  group('recording plans', () {
    test('builds frame-accurate MP4 args and escapes subtitle path', () {
      final plan = RecordingPlan.build(
        input: r'D:\videos\demo.mp4',
        target: r'D:\Docs\clip.mp4',
        startMs: 1500,
        endMs: 4500,
        format: 'mp4',
        subtitlePath: r"D:\subs\it's a test.srt",
      );
      expect(
        plan.args,
        containsAllInOrder([
          '-ss',
          '1.500',
          '-i',
          r'D:\videos\demo.mp4',
          '-t',
          '3.000',
        ]),
      );
      expect(
        plan.args,
        containsAllInOrder([
          '-c:v',
          'libx264',
          '-c:a',
          'aac',
          '-movflags',
          '+faststart',
        ]),
      );
      expect(plan.workingDirectory, r'D:\subs');
      final vf = plan.args[plan.args.indexOf('-vf') + 1];
      expect(vf, r"subtitles=filename='it\'s a test.srt'");
      expect(vf, isNot(contains(r'D:')));
    });

    test('builds GIF args with palette filters and no audio', () {
      final plan = RecordingPlan.build(
        input: 'in.mp4',
        target: 'out.gif',
        startMs: 0,
        endMs: 2000,
        format: 'gif',
      );
      expect(plan.args, containsAll(['-an', '-vf', '-loop', '0', 'out.gif']));
      expect(plan.args.join(' '), contains('palettegen'));
      expect(plan.args.join(' '), contains('paletteuse'));
      expect(plan.args, isNot(contains('libx264')));
      expect(plan.workingDirectory, isNull);
    });

    test('rejects empty or reversed spans', () {
      expect(
        () => RecordingPlan.build(
          input: 'a.mp4',
          target: 'b.mp4',
          startMs: 2000,
          endMs: 2000,
          format: 'mp4',
        ),
        throwsArgumentError,
      );
      expect(
        () => RecordingPlan.build(
          input: 'a.mp4',
          target: 'b.mp4',
          startMs: 2000,
          endMs: 1000,
          format: 'mp4',
        ),
        throwsArgumentError,
      );
    });

    test('creates safe recording file names', () {
      final at = DateTime(2026, 1, 2, 15, 30, 45);
      expect(
        recordingOutputName('Demo: Part 1/2', at, 'mp4'),
        'Demo_ Part 1_2_20260102_153045.mp4',
      );
      expect(recordingOutputName('   ', at, 'gif'), 'clip_20260102_153045.gif');
      expect(recordingOutputName('x' * 80, at, 'mp4').length, lessThan(70));
    });

    test(
      'exports real MP4, GIF and subtitle-burned clips with ffmpeg',
      () async {
        final appData = Platform.environment['APPDATA'];
        final tools = appData == null
            ? ''
            : p.join(appData, 'com.lumareel', 'lumareel', 'tools');
        final ffmpeg = p.join(tools, 'ffmpeg.exe');
        final ffprobe = p.join(tools, 'ffprobe.exe');
        if (tools.isEmpty || !File(ffmpeg).existsSync()) {
          markTestSkipped('ffmpeg tool not installed on this machine');
          return;
        }
        final temp = await Directory.systemTemp.createTemp(
          'lumareel_record_test_',
        );
        try {
          final video = p.join(temp.path, 'source.mp4');
          final make = await Process.run(ffmpeg, [
            '-hide_banner',
            '-loglevel',
            'error',
            '-y',
            '-f',
            'lavfi',
            '-i',
            'testsrc2=size=320x180:rate=25:duration=4',
            '-f',
            'lavfi',
            '-i',
            'sine=frequency=440:duration=4',
            '-shortest',
            '-c:v',
            'libx264',
            '-pix_fmt',
            'yuv420p',
            '-c:a',
            'aac',
            video,
          ]);
          expect(make.exitCode, 0, reason: make.stderr.toString());

          final mp4 = p.join(temp.path, 'clip.mp4');
          final mp4Plan = RecordingPlan.build(
            input: video,
            target: mp4,
            startMs: 1000,
            endMs: 3000,
            format: 'mp4',
          );
          final mp4Run = await Process.run(ffmpeg, mp4Plan.args);
          expect(mp4Run.exitCode, 0, reason: mp4Run.stderr.toString());
          expect(await File(mp4).exists(), isTrue);
          final probe = await Process.run(ffprobe, [
            '-v',
            'error',
            '-show_entries',
            'format=duration:stream=codec_type',
            '-of',
            'default=nw=1:nk=1',
            mp4,
          ]);
          final lines = (probe.stdout as String)
              .trim()
              .split('\n')
              .map((line) => line.trim())
              .toList();
          expect(lines, contains('video'));
          expect(lines, contains('audio'));
          final seconds = double.parse(
            lines.firstWhere((line) => double.tryParse(line) != null),
          );
          expect(seconds, closeTo(2.0, 0.25));

          final gif = p.join(temp.path, 'clip.gif');
          final gifPlan = RecordingPlan.build(
            input: video,
            target: gif,
            startMs: 1000,
            endMs: 3000,
            format: 'gif',
          );
          final gifRun = await Process.run(ffmpeg, gifPlan.args);
          expect(gifRun.exitCode, 0, reason: gifRun.stderr.toString());
          expect(await File(gif).length(), greaterThan(1000));

          final srt = p.join(temp.path, 'burn test.srt');
          await File(
            srt,
          ).writeAsString('1\n00:00:00,000 --> 00:00:04,000\nHello Lumareel\n');
          final burned = p.join(temp.path, 'burned.mp4');
          final burnPlan = RecordingPlan.build(
            input: video,
            target: burned,
            startMs: 1000,
            endMs: 3000,
            format: 'mp4',
            subtitlePath: srt,
          );
          final burnRun = await Process.run(
            ffmpeg,
            burnPlan.args,
            workingDirectory: burnPlan.workingDirectory,
          );
          expect(burnRun.exitCode, 0, reason: burnRun.stderr.toString());
          expect(await File(burned).length(), greaterThan(1000));
        } finally {
          await temp.delete(recursive: true);
        }
      },
    );
  });

  group('subtitle timing', () {
    test('positive delay shows subtitles later and negative delay shows them earlier', () {
      expect(subtitleLookupMs(10000, 0), 10000);
      expect(subtitleLookupMs(10000, 500), 9500);
      expect(subtitleLookupMs(10000, -300), 10300);
      expect(subtitleLookupMs(10000, 2500), 7500);
    });

    test('formats delay labels with one decimal and sign', () {
      expect(formatSubtitleDelay(0), '0.0s');
      expect(formatSubtitleDelay(500), '+0.5s');
      expect(formatSubtitleDelay(-100), '-0.1s');
      expect(formatSubtitleDelay(1000), '+1.0s');
    });
  });

  group('sleep timer', () {
    test('formats remaining durations as mm:ss or h:mm:ss', () {
      expect(formatSleepRemaining(const Duration(minutes: 15)), '15:00');
      expect(
        formatSleepRemaining(const Duration(minutes: 89, seconds: 5)),
        '1:29:05',
      );
      expect(formatSleepRemaining(Duration.zero), '00:00');
      expect(formatSleepRemaining(const Duration(seconds: -4)), '00:00');
    });
  });

  test('audio track option formats its display name', () {
    expect(
      const AudioTrackOption(id: '1', label: '英语', details: 'AAC').displayName,
      '英语 · AAC',
    );
    expect(const AudioTrackOption(id: '2', label: '音轨 1').displayName, '音轨 1');
  });

  group('cloud translation config', () {
    test('normalizes base URL and model defaults', () {
      expect(normalizeOpenAiBaseUrl(null), 'https://api.openai.com/v1');
      expect(normalizeOpenAiBaseUrl('   '), 'https://api.openai.com/v1');
      expect(
        normalizeOpenAiBaseUrl(' https://example.com/v1/// '),
        'https://example.com/v1',
      );
      expect(effectiveOpenAiModel(null), 'gpt-4o-mini');
      expect(effectiveOpenAiModel('  '), 'gpt-4o-mini');
      expect(effectiveOpenAiModel('  qwen-plus  '), 'qwen-plus');
    });

    test('provider requires a non-empty key before testing', () async {
      final empty = OpenAiCompatibleTranslationProvider(
        apiKey: '   ',
        baseUrl: '',
        model: '',
      );
      expect(empty.isAvailable, isFalse);
      final result = await empty.testConnection();
      expect(result.ok, isFalse);
      expect(result.message, contains('API Key'));
    });
  });

  group('library filter and sort', () {
    MediaItem item(
      String path,
      String title, {
      int durationMs = 0,
      int lastPositionMs = 0,
      int lastPlayedAt = 0,
      int addedAt = 0,
      String? subtitlePath,
    }) => MediaItem(
      path: path,
      title: title,
      durationMs: durationMs,
      lastPositionMs: lastPositionMs,
      lastPlayedAt: lastPlayedAt,
      addedAt: addedAt,
      subtitlePath: subtitlePath,
    );

    final items = [
      item(
        r'D:\v\North Road S01E01.mp4',
        'North Road S01E01',
        durationMs: 45 * 60 * 1000,
        lastPositionMs: 10 * 60 * 1000,
        lastPlayedAt: 300,
        addedAt: 1,
        subtitlePath: r'D:\v\a.srt',
      ),
      item(
        r'D:\v\Holiday 2026.mp4',
        'Holiday 2026',
        durationMs: 5 * 60 * 1000,
        addedAt: 3,
      ),
      item(
        r'D:\v\North Road S01E02.mp4',
        'North Road S01E02',
        durationMs: 2 * 60 * 60 * 1000,
        lastPositionMs: 30 * 60 * 1000,
        lastPlayedAt: 200,
        addedAt: 2,
        subtitlePath: r'D:\v\b.srt',
      ),
      item(
        r'D:\v\Unstarted Long Film.MP4',
        'Unstarted Long Film',
        durationMs: 70 * 60 * 1000,
        lastPlayedAt: 100,
        addedAt: 4,
      ),
    ];

    test(
      'searches title and file name with case-insensitive multi-term queries',
      () {
        expect(
          filterAndSortLibrary(
            items,
            query: 'north',
          ).map((entry) => entry.title),
          ['North Road S01E01', 'North Road S01E02'],
        );
        expect(
          filterAndSortLibrary(items, query: 'road 02').single.title,
          'North Road S01E02',
        );
        expect(
          filterAndSortLibrary(items, query: 'HOLIDAY').single.title,
          'Holiday 2026',
        );
        expect(filterAndSortLibrary(items, query: '  mp4  '), hasLength(4));
        expect(filterAndSortLibrary(items, query: 'missing'), isEmpty);
      },
    );

    test('filters by subtitle state, progress and duration buckets', () {
      expect(
        filterAndSortLibrary(
          items,
          filter: 'subtitles',
        ).map((entry) => entry.fileName),
        ['North Road S01E01.mp4', 'North Road S01E02.mp4'],
      );
      expect(
        filterAndSortLibrary(
          items,
          filter: 'noSubtitles',
        ).map((entry) => entry.fileName),
        ['Unstarted Long Film.MP4', 'Holiday 2026.mp4'],
      );
      expect(
        filterAndSortLibrary(
          items,
          filter: 'inProgress',
        ).map((entry) => entry.fileName),
        ['North Road S01E01.mp4', 'North Road S01E02.mp4'],
      );
      expect(
        filterAndSortLibrary(
          items,
          filter: 'unstarted',
        ).map((entry) => entry.fileName),
        ['Unstarted Long Film.MP4', 'Holiday 2026.mp4'],
      );
      expect(
        filterAndSortLibrary(items, durationFilter: 'short').single.title,
        'Holiday 2026',
      );
      expect(
        filterAndSortLibrary(items, durationFilter: 'medium').single.title,
        'North Road S01E01',
      );
      expect(
        filterAndSortLibrary(
          items,
          durationFilter: 'long',
        ).map((entry) => entry.fileName),
        ['North Road S01E02.mp4', 'Unstarted Long Film.MP4'],
      );
    });

    test('sorts by recent added, title, duration and progress', () {
      expect(
        filterAndSortLibrary(
          items,
          sort: 'recentAdded',
        ).map((entry) => entry.fileName),
        [
          'Unstarted Long Film.MP4',
          'Holiday 2026.mp4',
          'North Road S01E02.mp4',
          'North Road S01E01.mp4',
        ],
      );
      expect(
        filterAndSortLibrary(
          items,
          sort: 'title',
        ).map((entry) => entry.fileName),
        [
          'Holiday 2026.mp4',
          'North Road S01E01.mp4',
          'North Road S01E02.mp4',
          'Unstarted Long Film.MP4',
        ],
      );
      expect(
        filterAndSortLibrary(
          items,
          sort: 'duration',
        ).map((entry) => entry.fileName),
        [
          'North Road S01E02.mp4',
          'Unstarted Long Film.MP4',
          'North Road S01E01.mp4',
          'Holiday 2026.mp4',
        ],
      );
      expect(
        filterAndSortLibrary(
          items,
          sort: 'progress',
        ).map((entry) => entry.fileName),
        [
          'North Road S01E02.mp4',
          'North Road S01E01.mp4',
          'Unstarted Long Film.MP4',
          'Holiday 2026.mp4',
        ],
      );
    });

    test('combines query, filters and sort', () {
      final result = filterAndSortLibrary(
        items,
        query: 'north',
        filter: 'subtitles',
        durationFilter: 'medium',
        sort: 'title',
      );
      expect(result.single.title, 'North Road S01E01');
      expect(libraryFilterLabels, hasLength(5));
      expect(libraryDurationFilterLabels, hasLength(4));
      expect(librarySortLabel('unknown'), '最近播放');
    });
  });

  test('mouse wheel notches adjust volume in 5% steps and clamp to range', () {
    expect(volumeAfterNotch(0.5, 1), closeTo(0.55, 1e-9));
    expect(volumeAfterNotch(0.5, -1), closeTo(0.45, 1e-9));
    expect(volumeAfterNotch(0.5, 2), closeTo(0.60, 1e-9));
    expect(volumeAfterNotch(0.98, 1), 1.0);
    expect(volumeAfterNotch(0.02, -1), 0.0);
    expect(volumeAfterNotch(0.5, 0), 0.5);
  });

  test('maps normalized volume to media_kit 0-100 scale', () {
    expect(playerVolumeFromNormalized(0.0), 0.0);
    expect(playerVolumeFromNormalized(0.8), closeTo(80.0, 1e-9));
    expect(playerVolumeFromNormalized(1.0), 100.0);
    expect(playerVolumeFromNormalized(1.5), 100.0);
  });

  group('tool manager', () {
    test('parses the requested file from SHA2-256SUMS', () {
      const sums =
          'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad  yt-dlp.exe\n'
          'dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd  yt-dlp.tar.gz\n';
      expect(
        ToolManager.parseSha256FromSums(sums, 'yt-dlp.exe'),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      expect(ToolManager.parseSha256FromSums(sums, 'missing.exe'), isNull);
      expect(
        ToolManager.parseSha256FromSums('not a checksum file', 'yt-dlp.exe'),
        isNull,
      );
    });

    test('computes SHA-256 for a file', () async {
      final temp = await Directory.systemTemp.createTemp('lumareel_hash_test_');
      try {
        final file = File(p.join(temp.path, 'abc.txt'));
        await file.writeAsString('abc');
        expect(
          await ToolManager.sha256File(file),
          'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
        );
      } finally {
        await temp.delete(recursive: true);
      }
    });

    test('formats tool sizes', () {
      expect(formatToolBytes(0), '0 B');
      expect(formatToolBytes(2048), '2 KB');
      expect(formatToolBytes(5 * 1024 * 1024), '5.0 MB');
    });
  });

  testWidgets('poster artwork renders without assets', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            height: 180,
            child: LumareelPoster(variant: 0),
          ),
        ),
      ),
    );
    expect(find.byType(LumareelPoster), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('A-B loop range inline editor', () {
    test('creates a five second range starting at the current position', () {
      final draft = initialLoopDraft(totalMs: 60000, positionMs: 12000);
      expect(draft, const LoopDraft(aMs: 12000, bMs: 17000));
      expect(draft.lengthMs, 5000);
    });

    test('shifts default range backwards near the end of the video', () {
      final draft = initialLoopDraft(totalMs: 15000, positionMs: 15000);
      expect(draft, const LoopDraft(aMs: 10000, bMs: 15000));
    });

    test('keeps existing points and fills or repairs missing points', () {
      expect(
        initialLoopDraft(
          totalMs: 60000,
          positionMs: 1000,
          aMs: 4000,
          bMs: 9000,
        ),
        const LoopDraft(aMs: 4000, bMs: 9000),
      );
      expect(
        initialLoopDraft(totalMs: 60000, positionMs: 1000, aMs: 4000),
        const LoopDraft(aMs: 4000, bMs: 9000),
      );
      final repaired = initialLoopDraft(
        totalMs: 60000,
        positionMs: 1000,
        aMs: 9000,
        bMs: 9100,
      );
      expect(repaired.aMs, 9000);
      expect(repaired.bMs, 9300);
    });

    test('clamps each dragged handle without crossing the other', () {
      expect(clampLoopA(-100, 5000, 60000), 0);
      expect(clampLoopA(9000, 5000, 60000), 4700);
      expect(clampLoopB(100, 5000, 60000), 5300);
      expect(clampLoopB(99999, 5000, 60000), 60000);
      expect(clampLoopA(99999, 60000, 60000), 59700);
    });

    test('formats loop timestamps with tenths', () {
      expect(formatClockTenths(0), '00:00.0');
      expect(formatClockTenths(8320), '00:08.3');
      expect(formatClockTenths(3725800), '1:02:05.8');
      expect(formatClockTenths(-50), '00:00.0');
    });

    testWidgets('timeline handles report drags and keep A before B', (
      tester,
    ) async {
      var aMs = 5000;
      var bMs = 30000;
      LoopHandle? started;
      LoopHandle? ended;
      final updates = <(LoopHandle, int)>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 500,
                height: 64,
                child: StatefulBuilder(
                  builder: (context, setState) {
                    return LoopTimelineHandles(
                      width: 500,
                      height: 64,
                      trackTop: 44,
                      totalMs: 60000,
                      aMs: aMs,
                      bMs: bMs,
                      onHandleDragStart: (handle) => started = handle,
                      onHandleDragUpdate: (handle, ms) {
                        updates.add((handle, ms));
                        setState(() {
                          if (handle == LoopHandle.a) {
                            aMs = clampLoopA(ms, bMs, 60000);
                          } else {
                            bMs = clampLoopB(ms, aMs, 60000);
                          }
                        });
                      },
                      onHandleDragEnd: (handle) => ended = handle,
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );

      final aHandle = find.byKey(const ValueKey('loop-handle-a'));
      expect(aHandle, findsOneWidget);
      // Dragging A far right must stop 300 ms before B.
      await tester.drag(aHandle, const Offset(700, 0));
      await tester.pumpAndSettle();
      expect(started, LoopHandle.a);
      expect(ended, LoopHandle.a);
      expect(updates, isNotEmpty);
      expect(updates.last.$1, LoopHandle.a);
      expect(updates.last.$2, greaterThan(30000));
      expect(aMs, 29700);
      expect(bMs, 30000);

      updates.clear();
      started = null;
      ended = null;
      final bHandle = find.byKey(const ValueKey('loop-handle-b'));
      expect(bHandle, findsOneWidget);
      // Dragging B left reports raw milliseconds, which the harness clamps.
      await tester.drag(bHandle, const Offset(-100, 0));
      await tester.pumpAndSettle();
      expect(started, LoopHandle.b);
      expect(ended, LoopHandle.b);
      expect(updates.last.$1, LoopHandle.b);
      expect(updates.last.$2, lessThan(30000));
      expect(bMs, clampLoopB(updates.last.$2, aMs, 60000));
      expect(aMs, 29700);
    });
  });

  group('playback modes', () {
    test('orders queue advancement with and without wrap', () {
      expect(playlistAdvanceOrder(3, 0, wrap: false), [1, 2]);
      expect(playlistAdvanceOrder(3, 1, wrap: false), [2]);
      expect(playlistAdvanceOrder(3, 1, wrap: true), [2, 0, 1]);
      expect(playlistAdvanceOrder(3, 2, wrap: true), [0, 1, 2]);
      expect(playlistAdvanceOrder(1, 0, wrap: true), [0]);
      expect(playlistAdvanceOrder(0, 0, wrap: true), isEmpty);
    });

    test('orders manual previous-item navigation with and without wrap', () {
      expect(playlistPreviousOrder(3, 2, wrap: false), [1, 0]);
      expect(playlistPreviousOrder(3, 2, wrap: true), [1, 0, 2]);
      expect(playlistPreviousOrder(3, 0, wrap: true), [2, 1, 0]);
      expect(playlistPreviousOrder(3, 0, wrap: false), isEmpty);
      expect(playlistPreviousOrder(1, 0, wrap: true), [0]);
      expect(playlistPreviousOrder(0, 0, wrap: true), isEmpty);
    });

    test('uses progress frame only for in-progress videos', () {
      expect(
        progressFrameMsFor(
          MediaItem(
            path: r'D:\videos\fresh.mp4',
            title: 'fresh',
            durationMs: 60000,
          ),
        ),
        isNull,
      );
      expect(
        progressFrameMsFor(
          MediaItem(
            path: r'D:\videos\half.mp4',
            title: 'half',
            durationMs: 60000,
            lastPositionMs: 23400,
          ),
        ),
        20000,
      );
      expect(
        progressFrameMsFor(
          MediaItem(
            path: r'D:\videos\short.mp4',
            title: 'short',
            durationMs: 15000,
            lastPositionMs: 3900,
          ),
        ),
        3000,
      );
      expect(
        progressFrameMsFor(
          MediaItem(
            path: r'D:\videos\done.mp4',
            title: 'done',
            durationMs: 60000,
            lastPositionMs: 59500,
          ),
        ),
        isNull,
      );
      expect(
        progressFrameMsFor(
          MediaItem(
            path: r'D:\videos\barely.mp4',
            title: 'barely',
            durationMs: 60000,
            lastPositionMs: 900,
          ),
        ),
        isNull,
      );
      expect(
        progressFrameMsFor(
          MediaItem(
            path: r'D:\videos\unknown.mp4',
            title: 'unknown',
            durationMs: 0,
            lastPositionMs: 5000,
          ),
        ),
        isNull,
      );
    });

    test(
      'freezes the current thumbnail while playing and catches up on pause',
      () {
        final item = MediaItem(
          path: r'D:\videos\long.mp4',
          title: 'long',
          durationMs: 60000,
          lastPositionMs: 12000,
        );
        // Paused: the thumbnail follows the saved position bucket.
        expect(
          displayedProgressFrameMs(
            item: item,
            isCurrent: true,
            isPlaying: false,
            frozenMs: null,
          ),
          10000,
        );
        // Playing: keep the frame that was already on screen.
        expect(
          displayedProgressFrameMs(
            item: item,
            isCurrent: true,
            isPlaying: true,
            frozenMs: 10000,
          ),
          10000,
        );
        // ...even after playback has moved into later progress buckets.
        item.lastPositionMs = 23000;
        expect(
          displayedProgressFrameMs(
            item: item,
            isCurrent: true,
            isPlaying: true,
            frozenMs: 10000,
          ),
          10000,
        );
        // Starting playback before a progress frame was rendered keeps the
        // configured cover instead of switching mid-playback.
        expect(
          displayedProgressFrameMs(
            item: item,
            isCurrent: true,
            isPlaying: true,
            frozenMs: null,
          ),
          isNull,
        );
        // Pausing catches the thumbnail up with the paused position.
        expect(
          displayedProgressFrameMs(
            item: item,
            isCurrent: true,
            isPlaying: false,
            frozenMs: 10000,
          ),
          20000,
        );
        // Non-current playlist entries still show their own saved progress.
        expect(
          displayedProgressFrameMs(
            item: item,
            isCurrent: false,
            isPlaying: true,
            frozenMs: 10000,
          ),
          20000,
        );
        // Finished videos fall back to the configured cover.
        item.lastPositionMs = 59500;
        expect(
          displayedProgressFrameMs(
            item: item,
            isCurrent: false,
            isPlaying: true,
            frozenMs: 10000,
          ),
          isNull,
        );
        // The local-only opt-out still disables progress frames entirely.
        expect(
          displayedProgressFrameMs(
            item: item,
            isCurrent: false,
            isPlaying: false,
            frozenMs: null,
            useProgressFrame: false,
          ),
          isNull,
        );
      },
    );
  });

  group('download helpers', () {
    test('parses series title and episode number for grouped views', () {
      final generated = parseEpisodeTitle('示例剧 · 第2集');
      expect(generated?.seriesTitle, '示例剧');
      expect(generated?.episodeNumber, 2);

      final spaced = parseEpisodeTitle('示例剧 第12话');
      expect(spaced?.seriesTitle, '示例剧');
      expect(spaced?.episodeNumber, 12);

      final suffixed = parseEpisodeTitle('示例剧 第2集 - 演示站点');
      expect(suffixed?.seriesTitle, '示例剧');
      expect(suffixed?.episodeNumber, 2);

      final withSuffix = parseEpisodeTitle('示例剧 · 第2集 高清');
      expect(withSuffix?.seriesTitle, '示例剧');
      expect(withSuffix?.episodeNumber, 2);

      expect(parseEpisodeTitle('demo'), isNull);
      expect(parseEpisodeTitle('第3集'), isNull);
      expect(parseEpisodeTitle('示例剧 · 第0集'), isNull);

      expect(missingEpisodeNumbers([1, 2, 4, 6, 7]), [3, 5]);
      expect(missingEpisodeNumbers([3, 4]), isEmpty);
      expect(missingEpisodeNumbers([0, -1]), isEmpty);
    });

    test('groups player playlist by series, imported lists and titles', () {
      final series = Series(id: 's1', title: '示例剧', createdAt: 1);
      final first = MediaItem(
        path: r'D:\videos\s1e1.mp4',
        title: '示例剧 第1集',
        seriesId: 's1',
        episodeNumber: 1,
      );
      final second = MediaItem(
        path: r'D:\videos\s1e2.mp4',
        title: '示例剧 第2集',
        seriesId: 's1',
        episodeNumber: 2,
      );
      final importedList = VideoList(
        id: 'l1',
        title: '导入剧集',
        description: '网页解析导入 · 演示',
        createdAt: 1,
        updatedAt: 1,
        paths: ['https://example.com/e1', 'https://example.com/e2'],
      );
      final remoteFirst = MediaItem(
        path: 'https://example.com/e1',
        title: '导入剧集 · 第1集',
      );
      final remoteSecond = MediaItem(
        path: 'https://example.com/e2',
        title: '导入剧集 · 第2集',
      );
      final standalone = MediaItem(path: r'D:\videos\movie.mp4', title: '电影');
      final source = [first, standalone, remoteFirst, second, remoteSecond];
      expect(
        mediaSeriesGroupKey(
          first,
          seriesList: [series],
          videoLists: [importedList],
        ),
        'series:s1',
      );
      expect(
        mediaSeriesGroupKey(
          remoteFirst,
          seriesList: [series],
          videoLists: [importedList],
        ),
        'import:l1',
      );
      expect(
        hasGroupableMediaSeries(
          source,
          seriesList: [series],
          videoLists: [importedList],
        ),
        isTrue,
      );
      final entries = buildGroupedMediaEntries(
        source,
        seriesList: [series],
        videoLists: [importedList],
        sortEpisodes: false,
      );
      expect(entries.length, 3);
      expect(entries[0].title, '示例剧');
      expect(entries[0].items.map((item) => item.episodeNumber), [1, 2]);
      expect(entries[1].item?.path, standalone.path);
      expect(entries[2].title, '导入剧集');
      expect(entries[2].items.map((item) => item.path), [
        remoteFirst.path,
        remoteSecond.path,
      ]);
      expect(
        buildGroupedMediaEntries(
          source,
          seriesList: [series],
          videoLists: [importedList],
          group: false,
        ).length,
        source.length,
      );

      final byTitle = buildGroupedMediaEntries(
        [
          MediaItem(path: 'b', title: '标题剧 第2集'),
          MediaItem(path: 'a', title: '标题剧 第1集'),
          MediaItem(path: 'c', title: '单集电影'),
        ],
        seriesList: const [],
        videoLists: const [],
      );
      expect(byTitle.length, 2);
      expect(byTitle[0].title, '标题剧');
      expect(byTitle[0].items.map((item) => item.path), ['a', 'b']);
      expect(byTitle[1].item?.path, 'c');
    });

    test('normalizes URLs for duplicate detection', () {
      expect(
        normalizeDownloadUrl('  HTTPS://Example.COM/video/?a=1#t=2  '),
        'https://example.com/video?a=1',
      );
      expect(
        normalizeDownloadUrl('https://example.com/video'),
        normalizeDownloadUrl('https://example.com/video/#fragment'),
      );
      expect(normalizeDownloadUrl(''), '');
    });

    test('finds an existing active task for the same URL', () {
      DownloadTask task(String id, String url, DownloadStatus status) =>
          DownloadTask(
            id: id,
            url: url,
            title: id,
            formatSelector: 'best',
            formatLabel: '单文件',
            status: status,
            createdAt: 1,
            updatedAt: 1,
          );
      final tasks = [
        task('canceled', 'https://example.com/a', DownloadStatus.canceled),
        task(
          'active',
          'https://example.com/video/',
          DownloadStatus.downloading,
        ),
        task('done', 'https://example.com/done', DownloadStatus.completed),
      ];
      expect(
        findDuplicateDownloadTask(tasks, 'https://EXAMPLE.com/video')?.id,
        'active',
      );
      expect(
        findDuplicateDownloadTask(tasks, 'https://example.com/done')?.id,
        'done',
      );
      expect(findDuplicateDownloadTask(tasks, 'https://example.com/a'), isNull);
      expect(
        findDuplicateDownloadTask(tasks, 'https://example.com/other'),
        isNull,
      );
    });

    test('sanitizes filenames for Windows and avoids reserved names', () {
      expect(sanitizeFileName('  我的:视频? / 第1集*  '), '我的 视频 第1集');
      expect(sanitizeFileName('...'), '未命名视频');
      expect(sanitizeFileName('CON'), '_CON');
      expect(sanitizeFileName('a' * 120).length, 90);
    });

    test('generates unique file paths without overwriting', () {
      const dir = r'D:\downloads';
      final existing = <String>{
        p.join(dir, '标题.mp4'),
        p.join(dir, '标题 (2).mp4'),
      };
      expect(
        uniqueFilePath(dir, '标题', 'mp4', exists: existing.contains),
        p.join(dir, '标题 (3).mp4'),
      );
      expect(
        uniqueFilePath(
          dir,
          '标题',
          '.mp4',
          exists: existing.contains,
          ignorePath: p.join(dir, '标题.mp4'),
        ),
        p.join(dir, '标题.mp4'),
      );
    });
  });

  group('web playback resolver', () {
    test('extracts JS anti-spider challenge cookie', () {
      const body =
          "<script>document.cookie='antispider=verified; path=/; max-age=86400'; window.location.reload();</script>";
      expect(
        WebPlaybackResolver.extractChallengeCookie(body),
        'antispider=verified',
      );
      expect(
        WebPlaybackResolver.extractChallengeCookie('<html>normal</html>'),
        isNull,
      );
    });

    test('reads a direct HLS URL from a player config block', () {
      const html =
          '<html><head><title>示例视频</title></head><body>'
          '<script type="text/javascript">var player_aaaa={"flag":"play","encrypt":0,"url":"https:\\/\\/cdn.example.com\\/video\\/index.m3u8","url_next":"https:\\/\\/cdn.example.com\\/next\\/index.m3u8"}</script>'
          '</body></html>';
      final source = WebPlaybackResolver.resolveFromHtml(
        'https://example.com/vodplay/6-1-1.html',
        html,
      );
      expect(source, isNotNull);
      expect(source!.streamUrl, 'https://cdn.example.com/video/index.m3u8');
      expect(source.title, '示例视频');
    });

    test('rejects encrypted player configs', () {
      const html =
          '<script>var player_aaaa={"encrypt":1,"url":"https://cdn.example.com/a.m3u8"}</script>';
      expect(
        () => WebPlaybackResolver.resolveFromHtml(
          'https://example.com/vodplay/6-1-1.html',
          html,
        ),
        throwsA(isA<WebPlaybackException>()),
      );
    });

    test('builds the episode playback POST request and keeps its title', () {
      const html =
          '<html><head><title>示例短剧 第2集</title></head><body>'
          '<script id="ninePlayData" type="application/json">'
          '{"id":"13601","title":"示例短剧","playBase":"/video/13601/",'
          '"playbackEndpoint":"/api/videos/13601/episodes/__EP__/playback",'
          '"startEp":2,"epTotal":29,"current":{"n":2,"src":"","title":""},'
          '"eps":[{"n":1},{"n":2}]}'
          '</script></body></html>';
      final data = WebPlaybackResolver.extractNinePlayData(html);
      expect(data, isNotNull);
      final request = WebPlaybackResolver.ninePlaybackRequest(
        'https://example.com/video/13601/2/',
        data!,
        html: html,
      );
      expect(request, isNotNull);
      expect(
        request!.endpoint.toString(),
        'https://example.com/api/videos/13601/episodes/2/playback',
      );
      expect(request.episode, 2);
      expect(request.episodeCount, 29);
      expect(request.title, '示例短剧 第2集');
    });

    test('uses an inline ninePlayData stream when one is already present', () {
      const html =
          '<script id="ninePlayData" type="application/json">'
          '{"id":"42","title":"示例","startEp":1,'
          '"current":{"n":1,"src":"https://cdn.example.com/stream/index.m3u8"}}'
          '</script>';
      final source = WebPlaybackResolver.resolveFromHtml(
        'https://example.com/video/42/',
        html,
      );
      expect(source?.streamUrl, 'https://cdn.example.com/stream/index.m3u8');
    });

    test('discovers MacCMS episode links and the series title', () {
      const html =
          '<html><head><title>示例剧 第1集</title></head><body><h1>示例剧</h1>'
          '<a href="/vodplay/6-1-1.html">第01集</a>'
          '<a href="/vodplay/6-1-2.html">第02集</a>'
          '<a href="/vodplay/6-1-3.html">第03集</a>'
          '<a href="/vodplay/6-2-1.html">线路二</a>'
          '<script>var player_aaaa={"encrypt":0,"url":"https://cdn.example.com/video/index.m3u8"}</script>'
          '</body></html>';
      final source = WebPlaybackResolver.resolveFromHtml(
        'https://example.com/vodplay/6-1-1.html',
        html,
      );
      expect(source, isNotNull);
      expect(source!.seriesTitle, '示例剧');
      expect(source.episodes.map((episode) => episode.number).toList(), [
        1,
        2,
        3,
      ]);
      expect(source.episodes[1].url, 'https://example.com/vodplay/6-1-2.html');
      expect(source.episodes[1].label, '第2集');
    });

    test('discovers ninePlayData episodes and marks the current one', () {
      const html =
          '<script id="ninePlayData" type="application/json">'
          '{"title":"示例短剧","playBase":"/video/42/","startEp":2,'
          '"current":{"n":2,"src":"https://cdn.example.com/stream/2.m3u8"},'
          '"eps":[{"n":2,"url":"/video/42/2/"},{"n":1,"url":"/video/42/"}]}'
          '</script>';
      final source = WebPlaybackResolver.resolveFromHtml(
        'https://example.com/video/42/2/',
        html,
      );
      expect(source, isNotNull);
      expect(source!.seriesTitle, '示例短剧');
      expect(source.episode, 2);
      expect(source.episodes.map((episode) => episode.number).toList(), [1, 2]);
      expect(source.episodes[1].url, 'https://example.com/video/42/2/');
    });
  });

  group('web playback rule packs', () {
    WebPlaybackContext contextFor(
      String pageUrl,
      String html, {
      Future<WebPlaybackResponse> Function(WebPlaybackRequest)? request,
    }) {
      return WebPlaybackContext(
        pageUri: Uri.parse(pageUrl),
        html: html,
        cookies: const [],
        request:
            request ??
            (_) async => const WebPlaybackResponse(statusCode: 200, body: ''),
      );
    }

    test(
      'matches hosts, path and markers and extracts with htmlRegex',
      () async {
        final rule = WebPlaybackRulePack.fromJson({
          'id': 'example.regex',
          'name': '示例正则规则',
          'version': 2,
          'match': {
            'hosts': ['example.com', '*.example.com', '*.example.org'],
            'pathRegex': r'/video/\d+',
            'htmlContains': ['player_ok'],
          },
          'extract': {
            'mode': 'htmlRegex',
            'pattern': r'https?://[^"\s]+\.m3u8[^"\s]*',
          },
        });
        expect(rule.name, '示例正则规则');
        expect(rule.version, '2');
        expect(rule.priority, 50);
        const html =
            '<html><head><title>示例视频</title></head><body>player_ok '
            '<script>var s="https://cdn.example.com/video/index.m3u8";</script>'
            '</body></html>';
        expect(
          rule.matches(Uri.parse('https://www.example.com/video/12/'), html),
          isTrue,
        );
        expect(
          rule.matches(Uri.parse('https://example.org/video/12/'), html),
          isTrue,
        );
        expect(
          rule.matches(Uri.parse('https://other.com/video/12/'), html),
          isFalse,
        );
        expect(
          rule.matches(Uri.parse('https://www.example.com/other/'), html),
          isFalse,
        );
        expect(
          rule.matches(
            Uri.parse('https://www.example.com/video/12/'),
            html.replaceAll('player_ok', 'x'),
          ),
          isFalse,
        );
        final source = await rule.resolve(
          contextFor('https://www.example.com/video/12/', html),
        );
        expect(source?.streamUrl, 'https://cdn.example.com/video/index.m3u8');
        expect(source?.title, '示例视频');
      },
    );

    test('reads an inline JSON script and rejects encrypted configs', () async {
      final rule = WebPlaybackRulePack.fromJson({
        'id': 'example.json',
        'name': '示例 JSON 规则',
        'match': {
          'htmlContains': ['player_cfg'],
        },
        'extract': {
          'mode': 'jsonScript',
          'scriptId': 'player_cfg',
          'path': 'url',
          'encryptPath': 'encrypt',
          'titlePath': 'title',
        },
      });
      const html =
          '<html><head><title>页面标题</title></head><body>'
          '<script id="player_cfg" type="application/json">'
          '{"encrypt":0,"title":"配置标题","url":"https:\\/\\/cdn.example.com\\/a.m3u8"}'
          '</script></body></html>';
      final source = await rule.resolve(
        contextFor('https://example.com/play', html),
      );
      expect(source?.streamUrl, 'https://cdn.example.com/a.m3u8');
      expect(source?.title, '配置标题');
      const encrypted =
          '<html><body><script id="player_cfg" type="application/json">'
          '{"encrypt":1,"url":"https://cdn.example.com/a.m3u8"}'
          '</script></body></html>';
      await expectLater(
        rule.resolve(contextFor('https://example.com/play', encrypted)),
        throwsA(isA<WebPlaybackException>()),
      );
    });

    test(
      'posts to a configured playback endpoint and reads the response',
      () async {
        final rule = WebPlaybackRulePack.fromJson({
          'id': 'example.post',
          'name': '示例 POST 规则',
          'priority': 70,
          'match': {
            'hosts': ['example.com'],
            'htmlContains': ['playbackEndpoint'],
          },
          'extract': {
            'mode': 'postJson',
            'scriptId': 'cfg',
            'endpointKey': 'playbackEndpoint',
            'episodeKey': 'startEp',
            'responsePath': 'data.streams.main',
            'titlePath': 'title',
          },
        });
        const html =
            '<script id="cfg" type="application/json">'
            '{"startEp":2,"title":"示例短剧","playbackEndpoint":"/api/play/__EP__"}'
            '</script>';
        WebPlaybackRequest? captured;
        final context = contextFor(
          'https://example.com/video/2/',
          html,
          request: (request) async {
            captured = request;
            return const WebPlaybackResponse(
              statusCode: 200,
              body: '{"data":{"streams":{"main":"https://cdn.example.com/ep2/index.m3u8"}}}',
            );
          },
        );
        final source = await rule.resolve(context);
        expect(captured?.method, 'POST');
        expect(captured?.uri.toString(), 'https://example.com/api/play/2');
        expect(captured?.body, '{}');
        expect(source?.streamUrl, 'https://cdn.example.com/ep2/index.m3u8');
        expect(source?.title, '示例短剧');
        expect(source?.episode, 2);
      },
    );

    test('validates rule pack fields', () {
      expect(
        () => WebPlaybackRulePack.fromJson({'id': 'x'}),
        throwsA(isA<WebPlaybackException>()),
      );
      expect(
        () => WebPlaybackRulePack.fromJson({
          'id': 'example.bad',
          'match': {
            'hosts': ['example.com'],
          },
          'extract': {'mode': 'unknown'},
        }),
        throwsA(isA<WebPlaybackException>()),
      );
      expect(
        () => WebPlaybackRulePack.fromJson({
          'id': 'example.bad',
          'match': {
            'hosts': ['example.com'],
          },
          'extract': {'mode': 'htmlRegex', 'pattern': '['},
        }),
        throwsA(isA<WebPlaybackException>()),
      );
      expect(
        () => WebPlaybackRulePack.fromJson({
          'id': 'example.bad',
          'match': {},
          'extract': {'mode': 'htmlRegex', 'pattern': 'x'},
        }),
        throwsA(isA<WebPlaybackException>()),
      );
      expect(
        () => WebPlaybackRulePack.fromJson({
          'id': 'builtin.fake',
          'match': {
            'hosts': ['example.com'],
          },
          'extract': {'mode': 'htmlRegex', 'pattern': 'x'},
        }),
        throwsA(isA<WebPlaybackException>()),
      );
    });

    test('extracts declared episode links for a rule pack', () async {
      final rule = WebPlaybackRulePack.fromJson({
        'id': 'example.episodes',
        'match': {
          'hosts': ['example.com'],
        },
        'extract': {
          'mode': 'htmlRegex',
          'pattern': r'https://cdn\.example\.com/[^"\s]+\.m3u8',
        },
        'episodes': {
          'mode': 'htmlLinks',
          'hrefRegex': r'/watch/(\d+)',
          'numberGroup': 1,
        },
      });
      const html =
          '<html><head><title>示例剧 第2集</title></head><body>'
          '<a href="/watch/2">第2集</a><a href="/watch/1">第1集</a>'
          '<script>var s="https://cdn.example.com/video/index.m3u8"</script>'
          '</body></html>';
      final source = await rule.resolve(
        contextFor('https://example.com/watch/2', html),
      );
      expect(source, isNotNull);
      expect(source!.episodes.map((episode) => episode.number).toList(), [
        1,
        2,
      ]);
      expect(source.episodes.first.url, 'https://example.com/watch/1');
      expect(source.seriesTitle, '示例剧');
    });

    test('all in-app rule examples are valid rule packs', () {
      expect(resolverRuleExamples, isNotEmpty);
      final ids = <String>{};
      for (final example in resolverRuleExamples) {
        final decoded = jsonDecode(example.json);
        expect(decoded, isA<Map>());
        final rule = WebPlaybackRulePack.fromJson(
          Map<String, dynamic>.from(decoded as Map),
        );
        expect(rule.id, example.id);
        expect(rule.name, isNotEmpty);
        expect(ids.add(rule.id), isTrue);
      }
    });
  });

  group('timeline downloaded segment', () {
    test('local videos are fully available', () {
      final local = MediaItem(path: r'D:\videos\local.mp4', title: '本地');
      expect(
        downloadedRatioFor(
          media: local,
          partialDownload: null,
          buffered: Duration.zero,
          duration: const Duration(seconds: 60),
        ),
        1.0,
      );
      expect(
        downloadedRatioFor(
          media: null,
          partialDownload: null,
          buffered: Duration.zero,
          duration: const Duration(seconds: 60),
        ),
        0,
      );
      expect(
        downloadedRatioFor(
          media: local,
          partialDownload: null,
          buffered: Duration.zero,
          duration: Duration.zero,
        ),
        0,
      );
    });

    test('growing downloads use the active task progress', () {
      final now = DateTime.now().millisecondsSinceEpoch;
      final transient = MediaItem(
        path: r'D:\downloads\growing.mp4',
        title: '下载中',
        transient: true,
      );
      final task = DownloadTask(
        id: 'dl-ratio',
        url: 'https://example.com/video',
        title: '下载中',
        formatSelector: 'best',
        formatLabel: '',
        progress: 0.42,
        status: DownloadStatus.downloading,
        createdAt: now,
        updatedAt: now,
      );
      expect(
        downloadedRatioFor(
          media: transient,
          partialDownload: task,
          buffered: Duration.zero,
          duration: const Duration(seconds: 60),
        ),
        closeTo(0.42, 1e-9),
      );
      expect(
        downloadedRatioFor(
          media: transient,
          partialDownload: null,
          buffered: Duration.zero,
          duration: const Duration(seconds: 60),
        ),
        0,
      );
    });

    test('remote streams use the mpv buffer end', () {
      final remote = MediaItem(path: 'https://example.com/video', title: '远程');
      expect(
        downloadedRatioFor(
          media: remote,
          partialDownload: null,
          buffered: const Duration(seconds: 15),
          duration: const Duration(seconds: 60),
        ),
        closeTo(0.25, 1e-9),
      );
      expect(
        downloadedRatioFor(
          media: remote,
          partialDownload: null,
          buffered: Duration.zero,
          duration: const Duration(seconds: 60),
        ),
        0,
      );
      expect(
        downloadedRatioFor(
          media: remote,
          partialDownload: null,
          buffered: const Duration(seconds: 90),
          duration: const Duration(seconds: 60),
        ),
        1,
      );
    });
  });

  group('local translation provider', () {
    test('local provider needs no API key while cloud remains key-gated', () {
      final local = OpenAiCompatibleTranslationProvider(
        apiKey: '',
        baseUrl: 'http://127.0.0.1:39281/v1',
        model: 'hymt',
        local: true,
      );
      expect(local.isLocal, isTrue);
      expect(local.isAvailable, isTrue);
      expect(local.id, 'local-llama-server');
      final cloud = OpenAiCompatibleTranslationProvider(
        apiKey: '',
        baseUrl: 'https://api.openai.com/v1',
        model: 'gpt-4o-mini',
      );
      expect(cloud.isLocal, isFalse);
      expect(cloud.isAvailable, isFalse);
    });

    test('parses translated JSON arrays and strips reasoning/fences', () {
      expect(parseTranslatedBatch('```json\n["你好", "世界"]\n```', 2), [
        '你好',
        '世界',
      ]);
      expect(
        parseTranslatedBatch(
          ' thinking\nreasoning here\n</think>\n```json\n["第一句", "第二句"]\n```',
          2,
        ),
        ['第一句', '第二句'],
      );
      expect(parseTranslatedBatch('["只有一条"]', 2), isNull);
      expect(parseTranslatedBatch('没有 JSON', 1), isNull);
      expect(parseTranslatedBatch('{"translations": ["一行"]}', 1), ['一行']);
      expect(cleanTranslationContent('  译文  '), '译文');
      expect(cleanSingleTranslation('译文：你好'), '你好');
      expect(cleanSingleTranslation('"Hello"'), 'Hello');
      expect(cleanSingleTranslation('["你好"]'), '你好');
    });
  });

  group('translation consistency and audio preparation', () {
    test('builds local llama-server args with optional parallel slots', () {
      final single = buildLocalLlamaArgs(
        modelPath: 'model.gguf',
        port: 48800,
        ngl: 99,
        isTranslateGemma: true,
      );
      expect(single, containsAll(['-c', '4096', '-ngl', '99']));
      expect(single, isNot(contains('-np')));
      expect(single, contains('--no-jinja'));
      final parallel = buildLocalLlamaArgs(
        modelPath: 'model.gguf',
        port: 48800,
        ngl: 99,
        parallelSlots: 2,
        isTranslateGemma: true,
      );
      expect(parallel, containsAll(['-np', '2', '--cont-batching']));
      expect(parallel, containsAll(['-c', '8192']));
      final four = buildLocalLlamaArgs(
        modelPath: 'model.gguf',
        port: 48800,
        ngl: 40,
        parallelSlots: 4,
      );
      expect(four, containsAll(['-np', '4', '--cont-batching']));
      expect(four, containsAll(['-c', '16384']));
    });

    test(
      'builds Whisper args with non-speech suppression and optional VAD',
      () {
        final base = whisperCliArgs(
          modelPath: 'ggml-tiny.bin',
          audioPath: 'audio.wav',
          outBase: 'out',
        );
        expect(base, contains('--suppress-nst'));
        expect(base, isNot(contains('--vad')));
        final withVad = whisperCliArgs(
          modelPath: 'ggml-tiny.bin',
          audioPath: 'audio.wav',
          outBase: 'out',
          vadModelPath: 'vad.bin',
        );
        expect(withVad, contains('--vad'));
        expect(withVad, contains('-vm'));
        expect(withVad, contains('vad.bin'));
      },
    );

    test('builds audio enhancement filter chains for off / light / voice', () {
      expect(subtitleAudioFilterChain(SubtitleAudioEnhanceMode.off), '');
      final light = subtitleAudioFilterChain(SubtitleAudioEnhanceMode.light);
      expect(light, contains('highpass=f=80'));
      expect(light, contains('acompressor'));
      expect(light, contains('alimiter'));
      expect(light, isNot(contains('afftdn')));
      final voice = subtitleAudioFilterChain(SubtitleAudioEnhanceMode.voice);
      expect(voice, contains('highpass=f=100'));
      expect(voice, contains('afftdn'));
      expect(voice, contains('acompressor'));
      expect(
        subtitleAudioEnhanceModeFromSetting('voice'),
        SubtitleAudioEnhanceMode.voice,
      );
      expect(
        subtitleAudioEnhanceModeFromSetting('off'),
        SubtitleAudioEnhanceMode.off,
      );
      expect(subtitleAudioEnhanceLabel(SubtitleAudioEnhanceMode.voice), '人声优先');
    });

    test(
      'sanitizes prompt leaks, refusals, numbering and wrong-script output',
      () {
        expect(
          sanitizeTranslationOutput('以下是翻译：你好', targetLanguage: '简体中文').text,
          '你好',
        );
        expect(
          sanitizeTranslationOutput('1. 你好', targetLanguage: '简体中文').text,
          '你好',
        );
        expect(
          sanitizeTranslationOutput('你好 你好 你好 你好', targetLanguage: '简体中文').text,
          '你好',
        );
        final refused = sanitizeTranslationOutput(
          '抱歉，我无法翻译这段内容。',
          targetLanguage: '简体中文',
        );
        expect(refused.text, '');
        expect(refused.refusal, isTrue);
        final wrongScript = sanitizeTranslationOutput(
          'This is still English.',
          targetLanguage: '简体中文',
        );
        expect(wrongScript.text, '');
        expect(wrongScript.wrongScript, isTrue);
        final normal = sanitizeTranslationOutput(
          '这是一个正常的字幕翻译。',
          targetLanguage: '简体中文',
        );
        expect(normal.text, '这是一个正常的字幕翻译。');
        expect(normal.hadIssue, isFalse);
        expect(
          looksLikeWrongTargetScript('This is English', 'English'),
          isFalse,
        );
        expect(looksLikeWrongTargetScript('这是中文', 'English'), isTrue);
        expect(
          sanitizeTranslationOutput(
            'I cannot translate this content.',
            targetLanguage: 'English',
          ).text,
          '',
        );
      },
    );

    test(
      'builds contiguous long-audio chunk plans with read-ahead overlap',
      () {
        final plans = buildAudioChunkPlans(
          durationMs: 4200,
          chunkSeconds: 2,
          overlapSeconds: 1,
        );
        expect(plans.map((plan) => plan.startMs).toList(), [0, 2000]);
        expect(plans.map((plan) => plan.includeMs).toList(), [2000, 2200]);
        expect(plans.map((plan) => plan.lengthMs).toList(), [3000, 2200]);
        expect(plans.map((plan) => plan.isLast).toList(), [false, true]);
        expect(wavDurationMsFromBytes(44 + 32000), 1000);
      },
    );

    test('pipeline chunks long local audio and offsets timestamps', () async {
      final appData = Platform.environment['APPDATA'];
      final ffmpeg = appData == null
          ? ''
          : p.join(appData, 'com.lumareel', 'lumareel', 'tools', 'ffmpeg.exe');
      if (ffmpeg.isEmpty || !File(ffmpeg).existsSync()) {
        markTestSkipped('ffmpeg tool not installed on this machine');
        return;
      }
      final temp = await Directory.systemTemp.createTemp(
        'lumareel_chunk_pipeline_test_',
      );
      try {
        final video = p.join(temp.path, 'long.mp4');
        final make = await Process.run(ffmpeg, [
          '-hide_banner',
          '-loglevel',
          'error',
          '-y',
          '-f',
          'lavfi',
          '-i',
          'color=c=black:s=64x64:d=4',
          '-f',
          'lavfi',
          '-i',
          'sine=frequency=440:duration=4',
          '-shortest',
          video,
        ]);
        expect(make.exitCode, 0, reason: make.stderr.toString());
        final asr = _ChunkFakeAsr();
        final pipeline = SubtitlePipeline(
          ffmpegPath: ffmpeg,
          asr: asr,
          chunkLongAudio: true,
          audioChunkSeconds: 2,
          audioChunkOverlapSeconds: 0,
          audioChunkConcurrency: 2,
        );
        final result = await pipeline.recognize(video);
        expect(asr.seen, hasLength(2));
        expect(result.segments, hasLength(2));
        expect(result.segments.first.startMs, 0);
        expect(result.segments.first.endMs, closeTo(2000, 100));
        expect(result.segments.last.startMs, closeTo(2000, 100));
        expect(result.segments.last.endMs, closeTo(4000, 150));
        expect(
          result.segments.map((segment) => segment.text).join(' '),
          contains('chunk_0.wav'),
        );
        expect(
          result.segments.map((segment) => segment.text).join(' '),
          contains('chunk_1.wav'),
        );
      } finally {
        await temp.delete(recursive: true);
      }
    });

    test(
      'injects whole-subtitle terms and prior context into translation batches',
      () async {
        final previousOverrides = HttpOverrides.current;
        HttpOverrides.global = null;
        final systems = <String>[];
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) async {
          final body = await utf8.decoder.bind(request).join();
          final payload = jsonDecode(body) as Map<String, dynamic>;
          final messages = payload['messages'] as List;
          systems.add(messages.first['content'] as String);
          final user = messages.last['content'] as String;
          final items = (jsonDecode(user) as List).cast<String>();
          request.response.headers.contentType = ContentType.json;
          request.response.write(
            jsonEncode({
              'choices': [
                {
                  'message': {
                    'content': jsonEncode([
                      for (final item in items) '译:$item',
                    ]),
                  },
                },
              ],
            }),
          );
          await request.response.close();
        });
        try {
          final provider = OpenAiCompatibleTranslationProvider(
            apiKey: '',
            baseUrl: 'http://127.0.0.1:${server.port}/v1',
            model: 'hymt',
            local: true,
          );
          final texts = <String>[
            for (var i = 1; i <= 10; i++)
              i.isEven ? 'Line $i Kaito and Mika' : 'Line $i Kaito',
          ];
          final results = await provider.translate(
            texts,
            targetLanguage: '简体中文',
            promptSuffix: '翻译要求：自然口语。术语：Mika => 米卡。',
            glossary: const [
              SubtitleTermRemap(
                sourceTerms: ['Mika'],
                target: '米卡',
                aliases: ['Mika'],
              ),
            ],
          );
          expect(results, hasLength(10));
          expect(results.first, '译:Line 1 Kaito');
          expect(results.last, '译:Line 10 Kaito and Mika');
          expect(systems, hasLength(2));
          expect(systems.every((system) => system.contains('全片一致性要求')), isTrue);
          expect(systems.every((system) => system.contains('Kaito')), isTrue);
          expect(systems.every((system) => system.contains('用户术语表优先')), isTrue);
          expect(systems[0], isNot(contains('前文参考')));
          expect(systems[1], contains('前文参考'));
          expect(systems[1], contains('Line 8'));
        } finally {
          HttpOverrides.global = previousOverrides;
          await server.close(force: true);
        }
      },
    );

    test(
      'reassembles parallel translation batches in original order',
      () async {
        final previousOverrides = HttpOverrides.current;
        HttpOverrides.global = null;
        var requestCount = 0;
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) async {
          requestCount++;
          final body = await utf8.decoder.bind(request).join();
          final payload = jsonDecode(body) as Map<String, dynamic>;
          final user = (payload['messages'] as List).last['content'] as String;
          final items = (jsonDecode(user) as List).cast<String>();
          if (items.first.contains('Line 1 ')) {
            await Future<void>.delayed(const Duration(milliseconds: 250));
          } else {
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
          request.response.headers.contentType = ContentType.json;
          request.response.write(
            jsonEncode({
              'choices': [
                {
                  'message': {
                    'content': jsonEncode([
                      for (final item in items) 'T:$item',
                    ]),
                  },
                },
              ],
            }),
          );
          await request.response.close();
        });
        try {
          final provider = OpenAiCompatibleTranslationProvider(
            apiKey: '',
            baseUrl: 'http://127.0.0.1:${server.port}/v1',
            model: 'hymt',
            local: true,
            batchConcurrency: 2,
          );
          final texts = [for (var i = 1; i <= 16; i++) 'Line $i text'];
          final results = await provider.translate(
            texts,
            targetLanguage: '简体中文',
          );
          expect(requestCount, 2);
          expect(results, [for (final text in texts) 'T:$text']);
        } finally {
          HttpOverrides.global = previousOverrides;
          await server.close(force: true);
        }
      },
    );

    test(
      'pipeline applies the translation quality gate and falls back to source',
      () async {
        final temp = await Directory.systemTemp.createTemp(
          'lumareel_quality_gate_test_',
        );
        try {
          final video = p.join(temp.path, 'demo.mp4');
          await File(video).writeAsBytes([0]);
          final originalPath = p.join(temp.path, 'demo.lumareel.srt');
          const segments = [
            SubtitleSegment(startMs: 100, endMs: 900, text: 'Hello'),
            SubtitleSegment(startMs: 1000, endMs: 1800, text: 'Sorry line'),
            SubtitleSegment(startMs: 2000, endMs: 2800, text: 'World'),
          ];
          await File(originalPath).writeAsString(formatSrt(segments));
          final pipeline = SubtitlePipeline(
            translator: _MapTranslator([
              '以下是翻译：你好',
              '抱歉，我无法翻译这段内容。',
              'This is still English.',
            ]),
            targetLanguage: '简体中文',
            useTranslation: true,
          );
          final result = await pipeline.translateAndExport(
            SubtitleRecognitionResult(
              originalPath: originalPath,
              segments: segments,
            ),
            video,
          );
          final translated = parseSrt(
            await File(result.translatedPath!).readAsString(),
          );
          expect(translated.map((cue) => cue.text).toList(), [
            '你好',
            'Sorry line',
            'World',
          ]);
          expect(
            result.warnings.any((line) => line.contains('译后质量门禁：3 行')),
            isTrue,
          );
        } finally {
          await temp.delete(recursive: true);
        }
      },
    );
  });

  group('cloud ASR provider', () {
    test('sends multipart audio and parses verbose_json segments', () async {
      final previousOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      final requests = <Map<String, Object?>>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final body = await utf8.decoder.bind(request).join();
        requests.add({
          'path': request.uri.path,
          'auth': request.headers.value(HttpHeaders.authorizationHeader),
          'contentType': request.headers.value(HttpHeaders.contentTypeHeader),
          'body': body,
        });
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'text': '第一句 第二句',
            'segments': [
              {'start': 0.0, 'end': 1.5, 'text': '第一句'},
              {'start': 1.5, 'end': 3.0, 'text': '第二句'},
            ],
          }),
        );
        await request.response.close();
      });
      final temp = await Directory.systemTemp.createTemp('lumareel_asr_test_');
      try {
        final audio = File(p.join(temp.path, 'audio.mp3'));
        await audio.writeAsBytes([1, 2, 3, 4]);
        final provider = OpenAiCompatibleAsrProvider(
          apiKey: 'test-key',
          baseUrl: 'http://127.0.0.1:${server.port}/v1',
          model: 'whisper-1',
        );
        final segments = await provider.transcribe(audio.path);
        expect(segments, hasLength(2));
        expect(segments.first.text, '第一句');
        expect(segments.first.startMs, 0);
        expect(segments.first.endMs, 1500);
        expect(segments.last.startMs, 1500);
        expect(requests, hasLength(1));
        expect(requests.first['path'], '/v1/audio/transcriptions');
        expect(requests.first['auth'], 'Bearer test-key');
        final body = requests.first['body'] as String;
        expect(body, contains('name="model"'));
        expect(body, contains('whisper-1'));
        expect(body, contains('name="response_format"'));
        expect(body, contains('verbose_json'));
        expect(body, contains('filename="audio.mp3"'));
        expect(body, contains('audio/mpeg'));
      } finally {
        HttpOverrides.global = previousOverrides;
        await server.close(force: true);
        await temp.delete(recursive: true);
      }
    });

    test(
      'falls back to srt response format when verbose_json is rejected',
      () async {
        final previousOverrides = HttpOverrides.current;
        HttpOverrides.global = null;
        final formats = <String>[];
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) async {
          final body = await utf8.decoder.bind(request).join();
          final srt = body.contains('response_format"\r\n\r\nsrt');
          formats.add(srt ? 'srt' : 'other');
          if (!srt) {
            request.response.statusCode = HttpStatus.badRequest;
            request.response.write('{"error":"unsupported response_format"}');
          } else {
            request.response.headers.contentType = ContentType.text;
            request.response.write(
              '1\n00:00:00,000 --> 00:00:01,500\n云端口播第一句\n\n'
              '2\n00:00:01,500 --> 00:00:03,000\n云端口播第二句\n\n',
            );
          }
          await request.response.close();
        });
        final temp = await Directory.systemTemp.createTemp('lumareel_asr_srt_');
        try {
          final audio = File(p.join(temp.path, 'audio.mp3'));
          await audio.writeAsBytes([1, 2, 3, 4]);
          final provider = OpenAiCompatibleAsrProvider(
            apiKey: 'test-key',
            baseUrl: 'http://127.0.0.1:${server.port}/v1',
            model: 'whisper-large-v3',
          );
          final segments = await provider.transcribe(audio.path);
          expect(segments, hasLength(2));
          expect(segments.first.text, '云端口播第一句');
          expect(segments.last.endMs, 3000);
          expect(formats, ['other', 'srt']);
        } finally {
          HttpOverrides.global = previousOverrides;
          await server.close(force: true);
          await temp.delete(recursive: true);
        }
      },
    );
  });

  group('subtitle filter', () {
    test(
      'removes non-speech annotations, speaker markers and noise-only cues',
      () {
        expect(cleanSubtitleText('[Music]'), '');
        expect(cleanSubtitleText('[音乐] · [MUSIC]'), '');
        expect(cleanSubtitleText('[无音频] · [BLANK_AUDIO]'), '');
        expect(cleanSubtitleText('[音乐] . [MUSIC]'), '');
        expect(cleanSubtitleText('>>'), '');
        expect(cleanSubtitleText('>> 你好'), '你好');
        expect(cleanSubtitleText('Hello >> world'), 'Hello world');
        expect(cleanSubtitleText('>> [Music] >>'), '');
        expect(cleanSubtitleText('[Music] Hello'), 'Hello');
        expect(cleanSubtitleText('(applause)'), '');
        expect(cleanSubtitleText('♪ La la ♪'), 'La la');
        expect(cleanSubtitleText('Hello.'), 'Hello.');
        expect(cleanSubtitleText('音乐'), '');
        expect(cleanSubtitleText('你好，[音乐]'), '你好');
        expect(cleanSubtitleText('第一行\n[音乐]\n第二行'), '第一行\n第二行');
      },
    );

    test('filters segments and loaded cues while keeping kept timings', () {
      final segments = filterSubtitleSegments([
        const SubtitleSegment(startMs: 0, endMs: 1000, text: '[音乐]'),
        const SubtitleSegment(startMs: 1000, endMs: 2000, text: '>> 你好'),
        const SubtitleSegment(
          startMs: 2000,
          endMs: 3000,
          text: '[BLANK_AUDIO]',
        ),
      ]);
      expect(segments, hasLength(1));
      expect(segments.first.text, '你好');
      expect(segments.first.startMs, 1000);
      expect(segments.first.endMs, 2000);
      final cues = filterSubtitleCues([
        const SubtitleCue(startMs: 0, endMs: 1000, text: '[音乐] · [MUSIC]'),
        const SubtitleCue(startMs: 1000, endMs: 2000, text: '>> Hello'),
      ]);
      expect(cues, hasLength(1));
      expect(cues.first.text, 'Hello');
      expect(cues.first.startMs, 1000);
    });

    test('drops pure moan and panting lines while keeping short dialogue', () {
      expect(cleanSubtitleText('Ahh... ahh...'), '');
      expect(cleanSubtitleText('Hmm...'), '');
      expect(cleanSubtitleText('あぁ…あぁ…'), '');
      expect(cleanSubtitleText('はぁはぁ'), '');
      expect(cleanSubtitleText('啊……啊……'), '');
      expect(cleanSubtitleText('Ah, I see.'), 'Ah, I see.');
      expect(cleanSubtitleText('No, no!'), 'No, no!');
      expect(cleanSubtitleText('Oh my god'), 'Oh my god');
      expect(cleanSubtitleText('啊？'), '啊？');
      expect(cleanSubtitleText('嗯。'), '嗯。');
      expect(cleanSubtitleText('うん、そうだよ'), 'うん、そうだよ');
      expect(cleanSubtitleText('あん'), 'あん');
    });

    test(r'expands $1 / ${1} backreferences in replacement rules', () {
      final profile = SubtitleOptimizationProfile(
        id: 'private.backref',
        name: '反向引用测试',
        sourceReplacements: [
          SubtitleReplacement(
            pattern: RegExp(r'(\w+)-(\w+)'),
            replacement: r'$2 $1',
          ),
          SubtitleReplacement(
            pattern: RegExp(r'num_(\d+)'),
            replacement: r'<${1}>',
          ),
        ],
      );
      expect(
        cleanSubtitleText('sub-title test', profile: profile),
        'title sub test',
      );
      expect(cleanSubtitleText('num_7', profile: profile), '<7>');
    });
  });

  group('subtitle optimization profiles', () {
    test(
      'batch enable / disable keeps order and never leaves an empty selection',
      () {
        const base = [subtitleProfileAutoId, 'private.a', 'private.b'];
        final enabled = batchUpdateEnabledSubtitleProfiles(base, [
          'private.c',
          'private.a',
        ], enabled: true);
        expect(enabled, [
          subtitleProfileAutoId,
          'private.a',
          'private.b',
          'private.c',
        ]);
        final disabled = batchUpdateEnabledSubtitleProfiles(enabled, [
          'private.a',
          'private.b',
        ], enabled: false);
        expect(disabled, [subtitleProfileAutoId, 'private.c']);
        expect(
          batchUpdateEnabledSubtitleProfiles(
            ['private.a'],
            ['private.a'],
            enabled: false,
          ),
          [subtitleDefaultProfileId],
        );
        expect(
          batchUpdateEnabledSubtitleProfiles(const [], [
            ' private.d ',
          ], enabled: true),
          ['private.d'],
        );
      },
    );

    test('loads private JSON profiles with strip, drop, noise and replacement rules', () async {
      final temp = await Directory.systemTemp.createTemp(
        'lumareel_profile_test_',
      );
      try {
        await File(p.join(temp.path, 'scene.json')).writeAsString(
          jsonEncode({
            'version': 1,
            'id': 'private.scene',
            'name': '私人场景',
            'description': '测试场景',
            'stripPatterns': ['^◆\\s*'],
            'dropPatterns': ['订阅关注'],
            'noisePhrases': ['广告时间'],
            'sourceReplacements': [
              {'pattern': '旧人名', 'replacement': '标准人名', 'caseSensitive': false},
            ],
            'translationReplacements': [
              {'pattern': '旧译名', 'replacement': '标准译名'},
            ],
            'promptSuffix': '使用自然、口语化的字幕语气。',
            'glossary': [
              {
                'source': ['Whisper'],
                'target': '语音识别',
                'aliases': ['耳语'],
              },
            ],
            'filenameKeywords': ['scene-match'],
          }),
        );
        await File(p.join(temp.path, 'scene-v2.json')).writeAsString(
          jsonEncode({
            'version': 2,
            'id': 'private.v2',
            'name': '分阶段场景',
            'description': 'v2 分阶段示例',
            'match': {
              'filenameKeywords': ['SPECIAL-Show', 'keyword-b'],
              'priority': 20,
            },
            'stages': {
              'recognize': {
                'stripPatterns': ['^★\\s*'],
                'dropPatterns': ['^赞助'],
                'noisePhrases': ['片尾曲'],
                'sourceReplacements': [
                  {'pattern': '错误名', 'replacement': '正确名'},
                ],
                'userPrompt': '修正同音错词并补全标点。',
              },
              'translate': {
                'promptSuffix': '保持自然的字幕语气。',
                'glossary': [
                  {
                    'source': ['正确名'],
                    'target': '标准译名',
                    'aliases': ['错误译名'],
                  },
                ],
              },
              'postTranslate': {
                'translationReplacements': [
                  {'pattern': '旧译', 'replacement': '新译'},
                ],
                'userPrompt': '让译文更口语化。',
              },
            },
          }),
        );
        await File(p.join(temp.path, 'broken.json')).writeAsString('{bad json');
        await File(p.join(temp.path, 'bad-regex.json')).writeAsString(
          jsonEncode({
            'id': 'bad.regex',
            'stripPatterns': ['['],
          }),
        );
        final catalog = await loadSubtitleProfileCatalog(directory: temp);
        expect(catalog.profiles.first.id, subtitleDefaultProfileId);
        final profile = catalog.profiles.firstWhere(
          (candidate) => candidate.id == 'private.scene',
        );
        expect(profile.name, '私人场景');
        expect(
          catalog.issues.any((issue) => issue.contains('broken.json')),
          isTrue,
        );
        expect(
          catalog.issues.any((issue) => issue.contains('bad-regex.json')),
          isTrue,
        );
        expect(cleanSubtitleText('◆ [音乐] 广告', profile: profile), '广告');
        expect(cleanSubtitleText('订阅关注 [音乐]', profile: profile), '');
        expect(cleanSubtitleText('广告时间', profile: profile), '');
        expect(cleanSubtitleText('[音乐] 旧人名来了', profile: profile), '标准人名来了');
        expect(
          cleanSubtitleText('旧译名', profile: profile, translated: true),
          '标准译名',
        );
        expect(cleanSubtitleText('旧译名', profile: profile), '旧译名');
        expect(
          cleanSubtitleText(
            '[音乐] 旧人名',
            profile: profile,
            applyReplacements: false,
          ),
          '旧人名',
        );
        expect(profile.translationPromptSuffix, '使用自然、口语化的字幕语气。');
        expect(profile.termRemaps, hasLength(1));
        final guidance = subtitleTranslationGuidance(profile);
        expect(guidance, contains('使用自然、口语化的字幕语气。'));
        expect(guidance, contains('Whisper => 语音识别'));
        expect(
          applySubtitleTermRemaps(
            '耳语可以转写字幕',
            'Whisper can transcribe subtitles',
            profile.termRemaps,
          ),
          '语音识别可以转写字幕',
        );
        expect(
          applySubtitleTermRemaps('耳语可以转写字幕', '其他内容', profile.termRemaps),
          '耳语可以转写字幕',
        );
        expect(
          applySubtitleTermRemaps(
            '耳语可以转写字幕',
            'Whisperer can transcribe',
            profile.termRemaps,
          ),
          '耳语可以转写字幕',
        );
        final v2 = catalog.profiles.firstWhere(
          (candidate) => candidate.id == 'private.v2',
        );
        expect(v2.filenameKeywords, contains('special-show'));
        expect(v2.priority, 20);
        expect(cleanSubtitleText('★ [音乐] 错误名来了', profile: v2), '正确名来了');
        expect(cleanSubtitleText('赞助 [音乐]', profile: v2), '');
        expect(cleanSubtitleText('片尾曲', profile: v2), '');
        expect(v2.translationPromptSuffix, '保持自然的字幕语气。');
        expect(v2.recognizeUserPrompt, '修正同音错词并补全标点。');
        expect(v2.postTranslateUserPrompt, '让译文更口语化。');
        expect(v2.hasAnyPromptStage, isTrue);
        expect(v2.termRemaps, hasLength(1));
        expect(cleanSubtitleText('旧译', profile: v2, translated: true), '新译');
        expect(
          matchSubtitleProfileByFilename(
            catalog.profiles,
            'SPECIAL-show_ep01.mp4',
          )?.id,
          'private.v2',
        );
        expect(
          matchSubtitleProfileByFilename(
            catalog.profiles,
            'scene-match_ep02.mp4',
          )?.id,
          'private.scene',
        );
        expect(
          matchSubtitleProfileByFilename(catalog.profiles, 'unrelated.mp4'),
          isNull,
        );
      } finally {
        await temp.delete(recursive: true);
      }
    });

    test('imports, exports and removes private subtitle profiles', () async {
      final temp = await Directory.systemTemp.createTemp(
        'lumareel_profile_io_test_',
      );
      try {
        final sourceDir = Directory(p.join(temp.path, 'source'))
          ..createSync(recursive: true);
        final libraryDir = Directory(p.join(temp.path, 'library'))
          ..createSync(recursive: true);
        final raw = jsonEncode({
          'version': 2,
          'id': 'private.io',
          'name': '导入导出测试',
          'match': {
            'filenameKeywords': ['io-test'],
            'priority': 3,
          },
          'stages': {
            'recognize': {
              'stripPatterns': ['^◆\\s*'],
            },
            'translate': {'promptSuffix': '保持自然语气。'},
          },
        });
        final sourceFile = File(p.join(sourceDir.path, 'my-private.json'));
        await sourceFile.writeAsString(raw);

        final importedId = await importSubtitleProfile(
          sourceFile.path,
          directory: libraryDir,
        );
        expect(importedId, 'private.io');
        final importedFile = File(p.join(libraryDir.path, 'private.io.json'));
        expect(await importedFile.exists(), isTrue);
        expect(
          jsonDecode(await importedFile.readAsString()),
          containsPair('id', 'private.io'),
        );

        final exported = File(p.join(temp.path, 'exported', 'backup.json'));
        await exportSubtitleProfile(
          'private.io',
          exported.path,
          directory: libraryDir,
        );
        expect(await exported.exists(), isTrue);
        expect(await exported.readAsString(), raw);

        await expectLater(
          importSubtitleProfile(sourceFile.path, directory: libraryDir),
          throwsA(isA<SubtitleProfileException>()),
        );
        await expectLater(
          exportSubtitleProfile(
            subtitleDefaultProfileId,
            exported.path,
            directory: libraryDir,
          ),
          throwsA(isA<SubtitleProfileException>()),
        );
        await expectLater(
          removeSubtitleProfile(
            subtitleDefaultProfileId,
            directory: libraryDir,
          ),
          throwsA(isA<SubtitleProfileException>()),
        );

        await removeSubtitleProfile('private.io', directory: libraryDir);
        expect(await importedFile.exists(), isFalse);
        final catalog = await loadSubtitleProfileCatalog(directory: libraryDir);
        expect(
          catalog.profiles.any((profile) => profile.id == 'private.io'),
          isFalse,
        );
      } finally {
        await temp.delete(recursive: true);
      }
    });

    test('saves user prompts into private profiles and rejects invalid prompt types', () async {
      final temp = await Directory.systemTemp.createTemp(
        'lumareel_profile_prompt_test_',
      );
      try {
        final profileFile = File(p.join(temp.path, 'private.prompt.json'));
        await profileFile.writeAsString(
          jsonEncode({
            'version': 2,
            'id': 'private.prompt',
            'name': '提示词测试',
            'stages': {
              'recognize': {
                'stripPatterns': ['^◆\\s*'],
              },
              'translate': {'promptSuffix': '保持自然语气。'},
              'postTranslate': {
                'translationReplacements': [
                  {'pattern': '旧译', 'replacement': '新译'},
                ],
              },
            },
          }),
        );
        final savedId = await saveSubtitleProfilePrompts(
          'private.prompt',
          recognizeUserPrompt: '  修正同音错词。 ',
          postTranslateUserPrompt: '让译文更口语化。',
          translationPromptSuffix: '保持自然的字幕语气。',
          directory: temp,
        );
        expect(savedId, 'private.prompt');
        var catalog = await loadSubtitleProfileCatalog(directory: temp);
        var profile = catalog.profiles.firstWhere(
          (candidate) => candidate.id == 'private.prompt',
        );
        expect(profile.recognizeUserPrompt, '修正同音错词。');
        expect(profile.postTranslateUserPrompt, '让译文更口语化。');
        expect(profile.stripPatterns, hasLength(1));
        expect(profile.translationPromptSuffix, '保持自然的字幕语气。');
        expect(profile.translationReplacements, hasLength(1));

        await saveSubtitleProfilePrompts(
          'private.prompt',
          recognizeUserPrompt: '',
          postTranslateUserPrompt: '只保留润色提示词',
          translationPromptSuffix: '',
          directory: temp,
        );
        catalog = await loadSubtitleProfileCatalog(directory: temp);
        profile = catalog.profiles.firstWhere(
          (candidate) => candidate.id == 'private.prompt',
        );
        expect(profile.recognizeUserPrompt, isEmpty);
        expect(profile.translationPromptSuffix, isEmpty);
        expect(profile.postTranslateUserPrompt, '只保留润色提示词');

        await File(p.join(temp.path, 'bad-prompt.json')).writeAsString(
          jsonEncode({
            'version': 2,
            'id': 'private.badprompt',
            'stages': {
              'recognize': {'userPrompt': 123},
            },
          }),
        );
        catalog = await loadSubtitleProfileCatalog(directory: temp);
        expect(
          catalog.issues.any(
            (issue) =>
                issue.contains('bad-prompt.json') &&
                issue.contains('stages.recognize.userPrompt 必须是字符串'),
          ),
          isTrue,
        );
        expect(
          catalog.profiles.any((item) => item.id == 'private.badprompt'),
          isFalse,
        );
        await expectLater(
          saveSubtitleProfilePrompts(
            subtitleDefaultProfileId,
            recognizeUserPrompt: 'x',
            postTranslateUserPrompt: '',
            directory: temp,
          ),
          throwsA(isA<SubtitleProfileException>()),
        );
      } finally {
        await temp.delete(recursive: true);
      }
    });

    test(
      'creates a private prompt profile without hand-writing JSON',
      () async {
        final temp = await Directory.systemTemp.createTemp(
          'lumareel_profile_create_test_',
        );
        try {
          final firstId = await createSubtitleProfileWithPrompts(
            name: '  我的提示词配置  ',
            recognizeUserPrompt: '修正同音错词。',
            postTranslateUserPrompt: '让对白更口语化。',
            translationPromptSuffix: '保持自然的字幕语气。',
            filenameKeywords: const ['pipeline_', '  ', '访谈'],
            directory: temp,
          );
          expect(firstId, startsWith('private.prompts-'));
          final catalog = await loadSubtitleProfileCatalog(directory: temp);
          final created = catalog.profiles.firstWhere(
            (candidate) => candidate.id == firstId,
          );
          expect(created.name, '我的提示词配置');
          expect(created.recognizeUserPrompt, '修正同音错词。');
          expect(created.postTranslateUserPrompt, '让对白更口语化。');
          expect(created.translationPromptSuffix, '保持自然的字幕语气。');
          expect(created.filenameKeywords, ['pipeline_', '访谈']);
          expect(created.hasAnyPromptStage, isTrue);
          expect(
            matchSubtitleProfileByFilename(
              catalog.profiles,
              'pipeline_demo.mp4',
            )?.id,
            firstId,
          );
          final file = File(p.join(temp.path, '$firstId.json'));
          expect(await file.exists(), isTrue);
          final decoded =
              jsonDecode(await file.readAsString()) as Map<String, dynamic>;
          expect(decoded['version'], 2);
          expect(decoded['stages']['recognize']['userPrompt'], '修正同音错词。');
          final secondId = await createSubtitleProfileWithPrompts(
            name: '第二个配置',
            recognizeUserPrompt: '',
            postTranslateUserPrompt: '只润色。',
            directory: temp,
          );
          expect(secondId, isNot(firstId));
          final after = await loadSubtitleProfileCatalog(directory: temp);
          expect(
            after.profiles.any((profile) => profile.id == secondId),
            isTrue,
          );
        } finally {
          await temp.delete(recursive: true);
        }
      },
    );

    test('starter profile template is valid JSON with prompt fields', () {
      final decoded =
          jsonDecode(subtitleProfileExampleTemplate) as Map<String, dynamic>;
      final stages = decoded['stages'] as Map<String, dynamic>;
      expect(stages['recognize']['userPrompt'], isNotEmpty);
      expect(stages['translate']['promptSuffix'], isNotEmpty);
      expect(stages['postTranslate']['userPrompt'], isNotEmpty);
    });

    test(
      'loads all shipped AV packs and composes a stacked selection',
      () async {
        final catalog = await loadSubtitleProfileCatalog(
          directory: Directory('packs/av'),
        );
        expect(catalog.issues, isEmpty);
        final privatePacks = catalog.profiles
            .where((profile) => !profile.builtin)
            .toList();
        expect(privatePacks, hasLength(19));
        const expectedIds = {
          'av.cleanup-base',
          'av.dialogue-consistent',
          'av.names-actors',
          'av.bilingual',
          'av.drama',
          'av.romance',
          'av.taboo',
          'av.power-play',
          'av.fantasy-roleplay',
          'av.amateur-live',
          'av.interview-bts',
          'av.ensemble',
          'av.anime-cg',
          'av.heavy',
          'av.same-sex',
          'av.vintage',
          'av.mature-family',
          'av.fansub-style',
          'av.multilang',
        };
        expect(privatePacks.map((profile) => profile.id).toSet(), expectedIds);
        final stacked = composeSubtitleProfiles(
          privatePacks.where(
            (profile) =>
                profile.id == 'av.cleanup-base' ||
                profile.id == 'av.drama' ||
                profile.id == 'av.names-actors',
          ),
        );
        expect(stacked.id, contains('av.cleanup-base'));
        expect(
          stacked.stripPatterns.isNotEmpty ||
              stacked.dropPatterns.isNotEmpty ||
              stacked.noisePhrases.isNotEmpty,
          isTrue,
        );
        expect(stacked.translationPromptSuffix, isNotEmpty);
        expect(stacked.recognizeUserPrompt, isNotEmpty);
        expect(stacked.postTranslateUserPrompt, isNotEmpty);
      },
    );
  });

  group('subtitle prompt optimizer', () {
    test('composes stacked profiles with ordered rules and glossary conflict diagnostics', () {
      final first = SubtitleOptimizationProfile(
        id: 'private.one',
        name: '包一',
        description: '场景一',
        filenameKeywords: const ['drama'],
        priority: 5,
        stripPatterns: [RegExp('A')],
        dropPatterns: [RegExp('DROP1')],
        noisePhrases: const {'noise1'},
        sourceReplacements: [
          SubtitleReplacement(pattern: RegExp('x'), replacement: 'y'),
        ],
        translationReplacements: [
          SubtitleReplacement(pattern: RegExp('t1'), replacement: 'T1'),
        ],
        translationPromptSuffix: '自然口语',
        recognizeUserPrompt: '校对一',
        postTranslateUserPrompt: '润色一',
        termRemaps: const [
          SubtitleTermRemap(
            sourceTerms: ['Hero'],
            target: '英雄',
            aliases: ['勇者'],
          ),
        ],
      );
      final second = SubtitleOptimizationProfile(
        id: 'private.two',
        name: '包二',
        description: '场景二',
        filenameKeywords: const ['drama', 'action'],
        priority: 9,
        stripPatterns: [RegExp('B')],
        noisePhrases: const {'noise1', 'noise2'},
        sourceReplacements: [
          SubtitleReplacement(pattern: RegExp('x'), replacement: 'z'),
        ],
        translationPromptSuffix: '更紧凑',
        recognizeUserPrompt: '校对二',
        postTranslateUserPrompt: '润色二',
        termRemaps: const [
          SubtitleTermRemap(
            sourceTerms: ['Hero'],
            target: '主角',
            aliases: ['主人'],
          ),
        ],
      );
      final diagnostics = <String>[];
      final merged = composeSubtitleProfiles([
        first,
        second,
      ], diagnostics: diagnostics);
      expect(merged.id, 'composite:private.one+private.two');
      expect(merged.name, '包一 + 包二');
      expect(merged.stripPatterns.map((pattern) => pattern.pattern), [
        'A',
        'B',
      ]);
      expect(merged.dropPatterns.map((pattern) => pattern.pattern), ['DROP1']);
      expect(merged.noisePhrases, {'noise1', 'noise2'});
      expect(merged.sourceReplacements, hasLength(2));
      expect(merged.termRemaps, hasLength(2));
      expect(merged.translationPromptSuffix, contains('【包一】自然口语'));
      expect(merged.translationPromptSuffix, contains('【包二】更紧凑'));
      expect(merged.recognizeUserPrompt, contains('【包一】校对一'));
      expect(merged.recognizeUserPrompt, contains('【包二】校对二'));
      expect(merged.postTranslateUserPrompt, contains('【包一】润色一'));
      expect(merged.postTranslateUserPrompt, contains('【包二】润色二'));
      expect(
        diagnostics.any(
          (line) => line.contains('术语冲突') && line.contains('Hero'),
        ),
        isTrue,
      );
      expect(diagnostics.any((line) => line.contains('替换冲突')), isTrue);
      var text = applySubtitleTermRemaps('勇者', 'Hero', merged.termRemaps);
      expect(text, '主角');
      final guidance = subtitleTranslationGuidance(merged);
      expect(guidance, contains('【包一】自然口语'));
      expect(guidance, contains('【包二】更紧凑'));
      expect(guidance, contains('Hero => 主角'));

      expect(composeSubtitleProfiles([first]).id, 'private.one');
      expect(
        composeSubtitleProfiles([subtitleDefaultProfile]).id,
        subtitleDefaultProfileId,
      );
    });

    test('returns every filename-matched pack in priority order', () {
      final profiles = [
        SubtitleOptimizationProfile(
          id: 'private.low',
          name: '低优先级',
          filenameKeywords: const ['drama'],
          priority: 1,
        ),
        SubtitleOptimizationProfile(
          id: 'private.high',
          name: '高优先级',
          filenameKeywords: const ['drama', 'action'],
          priority: 20,
        ),
        SubtitleOptimizationProfile(
          id: 'private.tie',
          name: '同优先级',
          filenameKeywords: const ['action'],
          priority: 20,
        ),
        SubtitleOptimizationProfile(
          id: 'private.none',
          name: '不命中',
          filenameKeywords: const ['comedy'],
          priority: 99,
        ),
      ];
      final matches = matchSubtitleProfilesByFilename(
        profiles,
        'My_Drama_Action_01.mp4',
      );
      expect(matches.map((profile) => profile.id).toList(), [
        'private.high',
        'private.tie',
        'private.low',
      ]);
      expect(
        matchSubtitleProfileByFilename(profiles, 'My_Drama_Action_01.mp4')?.id,
        'private.high',
      );
      expect(
        matchSubtitleProfilesByFilename(profiles, 'unrelated.mp4'),
        isEmpty,
      );
    });

    test('builds fixed system constraints and custom user prompts', () {
      final recognizeSystem = buildSubtitleOptimizerSystemPrompt(
        stage: SubtitlePromptStage.recognize,
        lineCount: 2,
      );
      expect(recognizeSystem, contains('exactly 2'));
      expect(
        recognizeSystem,
        contains('Never merge, split, drop, add, reorder or renumber lines'),
      );
      expect(recognizeSystem, contains('Do not translate'));
      expect(recognizeSystem, contains('cannot override these hard rules'));

      final postSystem = buildSubtitleOptimizerSystemPrompt(
        stage: SubtitlePromptStage.postTranslate,
        lineCount: 3,
        targetLanguage: '简体中文',
      );
      expect(postSystem, contains('exactly 3'));
      expect(postSystem, contains('Keep the target language (简体中文)'));
      expect(postSystem, contains('"source"'));
      expect(postSystem, contains('"translation"'));
      expect(
        postSystem,
        contains('Never merge, split, drop, add, reorder or renumber items'),
      );

      const terms = [
        SubtitleTermRemap(
          sourceTerms: ['Whisper'],
          target: '语音识别',
          aliases: ['耳语'],
        ),
      ];
      final recognizeUser = buildSubtitleOptimizerUserPrompt(
        stage: SubtitlePromptStage.recognize,
        texts: ['hello', 'world'],
        userPrompt: '修正同音错词。',
        sceneContext: '悬疑剧对白',
        terms: terms,
      );
      expect(recognizeUser, contains('修正同音错词。'));
      expect(recognizeUser, contains('悬疑剧对白'));
      expect(recognizeUser, contains('Keep these source spellings: Whisper'));
      expect(recognizeUser, contains('["hello","world"]'));
      expect(
        recognizeUser,
        contains('Return ONLY the JSON array of 2 revised source lines'),
      );

      final postUser = buildSubtitleOptimizerUserPrompt(
        stage: SubtitlePromptStage.postTranslate,
        texts: ['你好'],
        sources: ['Hello'],
        userPrompt: '让对白更口语化。',
        sceneContext: '悬疑剧对白',
        terms: terms,
      );
      expect(postUser, contains('让对白更口语化。'));
      expect(postUser, contains('"source":"Hello"'));
      expect(postUser, contains('"translation":"你好"'));
      expect(postUser, contains('Whisper => 语音识别'));
      expect(
        postUser,
        contains('Return ONLY the JSON array of 1 revised translations'),
      );
    });

    test(
      'sends system/user prompts to chat completions and parses results',
      () async {
        final previousOverrides = HttpOverrides.current;
        HttpOverrides.global = null;
        final requests = <Map<String, dynamic>>[];
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) async {
          final body = await utf8.decoder.bind(request).join();
          requests.add({
            'path': request.uri.path,
            'auth': request.headers.value(HttpHeaders.authorizationHeader),
            'body': jsonDecode(body) as Map<String, dynamic>,
          });
          request.response.headers.contentType = ContentType.json;
          request.response.write(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': '["润色一","润色二"]'},
                },
              ],
            }),
          );
          await request.response.close();
        });
        try {
          final provider = OpenAiCompatibleTranslationProvider(
            apiKey: 'test-key',
            baseUrl: 'http://127.0.0.1:${server.port}/v1',
            model: 'mock-polish',
          );
          final result = await provider.optimizeLines(
            stage: SubtitlePromptStage.postTranslate,
            texts: ['译文一', '译文二'],
            sources: ['Source one', 'Source two'],
            targetLanguage: '简体中文',
            userPrompt: '让对白更口语化。',
            sceneContext: '悬疑剧对白',
            terms: const [
              SubtitleTermRemap(sourceTerms: ['Whisper'], target: '语音识别'),
            ],
          );
          expect(result.lines, ['润色一', '润色二']);
          expect(result.fallbackCount, 0);
          expect(requests, hasLength(1));
          expect(requests.first['path'], '/v1/chat/completions');
          expect(requests.first['auth'], 'Bearer test-key');
          final payload = requests.first['body'] as Map<String, dynamic>;
          expect(payload['model'], 'mock-polish');
          expect(payload['temperature'], 0.2);
          final messages = payload['messages'] as List;
          expect(messages, hasLength(2));
          expect(messages[0]['role'], 'system');
          expect(messages[0]['content'], contains('HARD RULES'));
          expect(
            messages[0]['content'],
            contains('Keep the target language (简体中文)'),
          );
          expect(messages[1]['role'], 'user');
          expect(messages[1]['content'], contains('让对白更口语化。'));
          expect(messages[1]['content'], contains('"source":"Source one"'));
          expect(messages[1]['content'], contains('Whisper => 语音识别'));
        } finally {
          HttpOverrides.global = previousOverrides;
          await server.close(force: true);
        }
      },
    );

    test(
      'keeps originals and splits batches when model output is malformed',
      () async {
        final previousOverrides = HttpOverrides.current;
        HttpOverrides.global = null;
        var requestCount = 0;
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) async {
          requestCount++;
          await utf8.decoder.bind(request).join();
          request.response.headers.contentType = ContentType.json;
          request.response.write(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': '{"not":"an array"}'},
                },
              ],
            }),
          );
          await request.response.close();
        });
        try {
          final provider = OpenAiCompatibleTranslationProvider(
            apiKey: 'test-key',
            baseUrl: 'http://127.0.0.1:${server.port}/v1',
            model: 'mock-polish',
          );
          final result = await provider.optimizeLines(
            stage: SubtitlePromptStage.recognize,
            texts: ['原文一', '原文二'],
            targetLanguage: '',
            userPrompt: '修正错词。',
          );
          expect(result.lines, ['原文一', '原文二']);
          expect(result.fallbackCount, 2);
          expect(requestCount, 3);
        } finally {
          HttpOverrides.global = previousOverrides;
          await server.close(force: true);
        }
      },
    );

    test('optimizes prompt batches in parallel and keeps order', () async {
      final previousOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      var requestCount = 0;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        requestCount++;
        final body = await utf8.decoder.bind(request).join();
        final payload = jsonDecode(body) as Map<String, dynamic>;
        final user = (payload['messages'] as List).last['content'] as String;
        final marker = user.indexOf('Input JSON array');
        final start = user.indexOf('[', marker);
        final end = user.lastIndexOf(']');
        final items = (jsonDecode(user.substring(start, end + 1)) as List)
            .cast<String>();
        if (items.first.contains('Line 1')) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
        } else {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'content': jsonEncode([for (final item in items) 'P:$item']),
                },
              },
            ],
          }),
        );
        await request.response.close();
      });
      try {
        final provider = OpenAiCompatibleTranslationProvider(
          apiKey: '',
          baseUrl: 'http://127.0.0.1:${server.port}/v1',
          model: 'hymt',
          local: true,
          batchConcurrency: 2,
        );
        final texts = [for (var i = 1; i <= 8; i++) 'Line $i'];
        final result = await provider.optimizeLines(
          stage: SubtitlePromptStage.recognize,
          texts: texts,
          targetLanguage: '',
          userPrompt: '修正错词。',
        );
        expect(requestCount, 2);
        expect(result.lines, [for (final text in texts) 'P:$text']);
        expect(result.fallbackCount, 0);
      } finally {
        HttpOverrides.global = previousOverrides;
        await server.close(force: true);
      }
    });

    test('pipeline polishes translations and re-applies term rules after the prompt', () async {
      final temp = await Directory.systemTemp.createTemp(
        'lumareel_prompt_pipeline_test_',
      );
      try {
        final video = p.join(temp.path, 'demo.mp4');
        await File(video).writeAsBytes([0]);
        final originalPath = p.join(temp.path, 'demo.lumareel.srt');
        const segments = [
          SubtitleSegment(
            startMs: 100,
            endMs: 900,
            text: 'Whisper can transcribe',
          ),
          SubtitleSegment(startMs: 1000, endMs: 1800, text: 'Hello world'),
        ];
        await File(originalPath).writeAsString(formatSrt(segments));
        final profile = SubtitleOptimizationProfile(
          id: 'private.prompt',
          name: '提示词测试',
          description: '悬疑剧对白',
          postTranslateUserPrompt: '让对白更口语化。',
          termRemaps: const [
            SubtitleTermRemap(
              sourceTerms: ['Whisper'],
              target: '语音识别',
              aliases: ['耳语'],
            ),
          ],
          translationReplacements: [
            SubtitleReplacement(pattern: RegExp('旧译'), replacement: '新译'),
          ],
        );
        final optimizer = _FakePromptOptimizer(
          transform: (stage, texts, sources) => ['耳语可以转写字幕', '新译你好世界'],
        );
        final stages = <SubtitleStage>[];
        final pipeline = SubtitlePipeline(
          translator: _MapTranslator(['耳语可以转写', '旧译你好']),
          targetLanguage: '简体中文',
          useTranslation: true,
          profile: profile,
          promptOptimizer: optimizer,
        );
        final result = await pipeline.translateAndExport(
          SubtitleRecognitionResult(
            originalPath: originalPath,
            segments: segments,
          ),
          video,
          onStage: (stage, _) => stages.add(stage),
        );
        expect(stages, [
          SubtitleStage.translating,
          SubtitleStage.optimizing,
          SubtitleStage.exporting,
        ]);
        expect(optimizer.lastStage, SubtitlePromptStage.postTranslate);
        expect(optimizer.lastUserPrompt, '让对白更口语化。');
        expect(optimizer.lastSceneContext, '悬疑剧对白');
        expect(optimizer.lastTargetLanguage, '简体中文');
        expect(optimizer.lastSources, [
          'Whisper can transcribe',
          'Hello world',
        ]);
        expect(optimizer.lastTexts, ['语音识别可以转写', '新译你好']);
        expect(optimizer.lastTerms, hasLength(1));
        expect(result.warnings, isEmpty);
        final translated = parseSrt(
          await File(result.translatedPath!).readAsString(),
        );
        expect(translated.map((cue) => cue.text).toList(), [
          '语音识别可以转写字幕',
          '新译你好世界',
        ]);
        expect(translated.first.startMs, 100);
        expect(translated.last.endMs, 1800);
        final dual = parseSrt(await File(result.dualPath!).readAsString());
        expect(dual.first.text, '语音识别可以转写字幕\nWhisper can transcribe');
      } finally {
        await temp.delete(recursive: true);
      }
    });

    test('pipeline keeps unpolished translations and warns when prompt stage fails', () async {
      final temp = await Directory.systemTemp.createTemp(
        'lumareel_prompt_fallback_test_',
      );
      try {
        final video = p.join(temp.path, 'demo.mp4');
        await File(video).writeAsBytes([0]);
        final originalPath = p.join(temp.path, 'demo.lumareel.srt');
        const segments = [
          SubtitleSegment(startMs: 100, endMs: 900, text: 'Hello'),
          SubtitleSegment(startMs: 1000, endMs: 1800, text: 'World'),
        ];
        await File(originalPath).writeAsString(formatSrt(segments));
        final pipeline = SubtitlePipeline(
          translator: _MapTranslator(['译文一', '译文二']),
          targetLanguage: '简体中文',
          useTranslation: true,
          profile: const SubtitleOptimizationProfile(
            id: 'private.promptfail',
            name: '提示词回退测试',
            postTranslateUserPrompt: '让对白更口语化。',
          ),
          promptOptimizer: _FakePromptOptimizer(
            error: const FormatException('mock timeout'),
          ),
        );
        final result = await pipeline.translateAndExport(
          SubtitleRecognitionResult(
            originalPath: originalPath,
            segments: segments,
          ),
          video,
        );
        expect(
          parseSrt(await File(result.translatedPath!).readAsString())
              .map((cue) => cue.text)
              .toList(),
          ['译文一', '译文二'],
        );
        expect(result.warnings, hasLength(1));
        expect(result.warnings.first, contains('译后提示词润色失败'));
        expect(result.warnings.first, contains('mock timeout'));
      } finally {
        await temp.delete(recursive: true);
      }
    });

    test(
      'pipeline reports partial prompt fallback counts as warnings',
      () async {
        final temp = await Directory.systemTemp.createTemp(
          'lumareel_prompt_partial_test_',
        );
        try {
          final video = p.join(temp.path, 'demo.mp4');
          await File(video).writeAsBytes([0]);
          final originalPath = p.join(temp.path, 'demo.lumareel.srt');
          const segments = [
            SubtitleSegment(startMs: 100, endMs: 900, text: 'Hello'),
          ];
          await File(originalPath).writeAsString(formatSrt(segments));
          final pipeline = SubtitlePipeline(
            translator: _MapTranslator(['译文一']),
            targetLanguage: '简体中文',
            useTranslation: true,
            profile: const SubtitleOptimizationProfile(
              id: 'private.promptpartial',
              name: '提示词部分回退测试',
              postTranslateUserPrompt: '让对白更口语化。',
            ),
            promptOptimizer: _FakePromptOptimizer(fallbackCount: 1),
          );
          final result = await pipeline.translateAndExport(
            SubtitleRecognitionResult(
              originalPath: originalPath,
              segments: segments,
            ),
            video,
          );
          expect(result.warnings, hasLength(1));
          expect(result.warnings.first, contains('译后润色有 1 行未通过校验'));
        } finally {
          await temp.delete(recursive: true);
        }
      },
    );

    test(
      'pipeline proofs source lines before writing the original SRT',
      () async {
        final appData = Platform.environment['APPDATA'];
        final ffmpeg = appData == null
            ? ''
            : p.join(
                appData,
                'com.lumareel',
                'lumareel',
                'tools',
                'ffmpeg.exe',
              );
        if (ffmpeg.isEmpty || !File(ffmpeg).existsSync()) {
          markTestSkipped('ffmpeg tool not installed on this machine');
          return;
        }
        final temp = await Directory.systemTemp.createTemp(
          'lumareel_prompt_recognize_test_',
        );
        try {
          final video = p.join(temp.path, 'demo.mp4');
          final make = await Process.run(ffmpeg, [
            '-hide_banner',
            '-loglevel',
            'error',
            '-y',
            '-f',
            'lavfi',
            '-i',
            'color=c=black:s=64x64:d=1',
            '-f',
            'lavfi',
            '-i',
            'sine=frequency=440:duration=1',
            '-shortest',
            video,
          ]);
          expect(make.exitCode, 0, reason: make.stderr.toString());
          final optimizer = _FakePromptOptimizer(
            transform: (stage, texts, sources) => ['你好呀', '世界啊'],
          );
          final stages = <SubtitleStage>[];
          final pipeline = SubtitlePipeline(
            ffmpegPath: ffmpeg,
            asr: _FakeAsr(),
            profile: const SubtitleOptimizationProfile(
              id: 'private.recognize',
              name: '识别校对测试',
              recognizeUserPrompt: '修正识别错误并补全标点。',
            ),
            promptOptimizer: optimizer,
          );
          final result = await pipeline.recognize(
            video,
            onStage: (stage, _) => stages.add(stage),
          );
          expect(stages, contains(SubtitleStage.optimizing));
          expect(optimizer.lastStage, SubtitlePromptStage.recognize);
          expect(optimizer.lastUserPrompt, '修正识别错误并补全标点。');
          expect(optimizer.lastTexts, ['你好', '世界']);
          expect(optimizer.lastSources, isEmpty);
          expect(optimizer.lastTargetLanguage, '');
          expect(result.warnings, isEmpty);
          final original = parseSrt(
            await File(result.originalPath).readAsString(),
          );
          expect(original.map((cue) => cue.text).toList(), ['你好呀', '世界啊']);
          expect(original.first.startMs, 100);
          expect(original.last.endMs, 1800);
        } finally {
          await temp.delete(recursive: true);
        }
      },
    );

    test(
      'pipeline keeps source lines and warns when recognize prompt fails',
      () async {
        final appData = Platform.environment['APPDATA'];
        final ffmpeg = appData == null
            ? ''
            : p.join(
                appData,
                'com.lumareel',
                'lumareel',
                'tools',
                'ffmpeg.exe',
              );
        if (ffmpeg.isEmpty || !File(ffmpeg).existsSync()) {
          markTestSkipped('ffmpeg tool not installed on this machine');
          return;
        }
        final temp = await Directory.systemTemp.createTemp(
          'lumareel_prompt_recognize_fail_test_',
        );
        try {
          final video = p.join(temp.path, 'demo.mp4');
          final make = await Process.run(ffmpeg, [
            '-hide_banner',
            '-loglevel',
            'error',
            '-y',
            '-f',
            'lavfi',
            '-i',
            'color=c=black:s=64x64:d=1',
            '-f',
            'lavfi',
            '-i',
            'sine=frequency=440:duration=1',
            '-shortest',
            video,
          ]);
          expect(make.exitCode, 0, reason: make.stderr.toString());
          final pipeline = SubtitlePipeline(
            ffmpegPath: ffmpeg,
            asr: _FakeAsr(),
            profile: const SubtitleOptimizationProfile(
              id: 'private.recognizefail',
              name: '识别校对回退测试',
              recognizeUserPrompt: '修正识别错误。',
            ),
            promptOptimizer: _FakePromptOptimizer(
              error: const FormatException('mock proofread failure'),
            ),
          );
          final result = await pipeline.recognize(video);
          final original = parseSrt(
            await File(result.originalPath).readAsString(),
          );
          expect(original.map((cue) => cue.text).toList(), ['你好', '世界']);
          expect(result.warnings, hasLength(1));
          expect(result.warnings.first, contains('识别后提示词校对失败'));
          expect(result.warnings.first, contains('mock proofread failure'));
        } finally {
          await temp.delete(recursive: true);
        }
      },
    );
  });

  group('video tone', () {
    test(
      'normalizes tone settings, maps mpv properties and matches presets',
      () {
        const tone = VideoToneSettings(
          brightness: 12,
          contrast: 150,
          saturation: -8,
          gamma: 4,
          hue: -3,
        );
        final normalized = tone.normalized();
        expect(normalized.contrast, 100);
        expect(normalized.brightness, 12);
        expect(normalized.toMpvProperties(), {
          'brightness': '12',
          'contrast': '100',
          'saturation': '-8',
          'gamma': '4',
          'hue': '-3',
        });
        expect(VideoToneSettings.fromMap(tone.toMap()), normalized);
        expect(VideoToneSettings.fromMap({'brightness': '5'}).brightness, 5);
        expect(VideoToneSettings.fromMap(null), VideoToneSettings.neutral);
        expect(VideoToneSettings.neutral.isNeutral, isTrue);
        expect(
          videoTonePresetIdFor(
            videoTonePresets
                .firstWhere((preset) => preset.id == 'vivid')
                .settings,
          ),
          'vivid',
        );
        expect(videoToneSummary(VideoToneSettings.neutral), '原片');
        expect(videoToneSummary(normalized), contains('亮度 +12'));
      },
    );

    test(
      'builds v2 lavfi chains for temperature, curves, sharpness and LUT',
      () {
        const tone = VideoToneSettings(
          temperature: 20,
          highlights: 15,
          shadows: -10,
          sharpness: 25,
          lutPath: r'C:\temp\my lut.cube',
          lutStrength: 60,
        );
        final chain = videoToneFilterChain(tone);
        expect(chain, contains('colortemperature=temperature=6860'));
        expect(chain, contains('curves=master='));
        expect(chain, contains('unsharp=5:5:0.30:5:5:0'));
        expect(
          chain,
          contains("lut3d=file='C:/temp/my lut.cube':interp=tetrahedral"),
        );
        expect(chain, contains('split=2[toneA][toneB];'));
        expect(chain, contains('blend=all_mode=normal:all_opacity=0.60'));

        const full = VideoToneSettings(
          sharpness: 10,
          lutPath: 'x.cube',
          lutStrength: 100,
        );
        final fullChain = videoToneFilterChain(full);
        expect(fullChain, contains('unsharp=5:5:0.12:5:5:0'));
        expect(fullChain, contains("lut3d=file='x.cube'"));
        expect(fullChain, isNot(contains('split=')));
        expect(videoToneFilterChain(VideoToneSettings.neutral), '');
        expect(
          videoToneFilterChain(const VideoToneSettings(brightness: 12)),
          '',
        );
      },
    );

    test('detects HDR indicators conservatively', () {
      expect(
        mpvParamsIndicateHdr(
          primaries: 'bt.709',
          gamma: 'bt.1886',
          sigPeak: '1.0',
        ),
        isFalse,
      );
      expect(
        mpvParamsIndicateHdr(primaries: 'bt.2020', gamma: 'bt.1886'),
        isTrue,
      );
      expect(mpvParamsIndicateHdr(gamma: 'pq'), isTrue);
      expect(mpvParamsIndicateHdr(gamma: 'hlg'), isTrue);
      expect(mpvParamsIndicateHdr(sigPeak: '4.0'), isTrue);
    });

    test('quick tone presets keep the current LUT except 原片', () {
      const current = VideoToneSettings(
        brightness: 3,
        lutPath: r'C:\temp\my.cube',
        lutStrength: 60,
      );
      final vivid = videoTonePresets.firstWhere(
        (preset) => preset.id == 'vivid',
      );
      final quickVivid = quickTonePresetFor(vivid, current);
      expect(quickVivid.saturation, vivid.settings.saturation);
      expect(quickVivid.brightness, 0);
      if (videoToneRealtimeFiltersEnabled) {
        expect(quickVivid.lutPath, r'C:\temp\my.cube');
        expect(quickVivid.lutStrength, 60);
      } else {
        expect(quickVivid.lutPath, '');
        expect(quickVivid.usesLut, isFalse);
      }
      final original = videoTonePresets.firstWhere(
        (preset) => preset.id == 'original',
      );
      final quickOriginal = quickTonePresetFor(original, current);
      expect(quickOriginal, VideoToneSettings.neutral);
      expect(quickOriginal.usesLut, isFalse);
      const raw = VideoToneSettings(
        brightness: 7,
        temperature: 20,
        highlights: 15,
        shadows: -10,
        sharpness: 25,
        lutPath: r'C:\temp\my.cube',
        lutStrength: 60,
      );
      final playback = raw.forPlayback();
      expect(playback.brightness, 7);
      if (!videoToneRealtimeFiltersEnabled) {
        expect(playback.temperature, 0);
        expect(playback.highlights, 0);
        expect(playback.shadows, 0);
        expect(playback.sharpness, 0);
        expect(playback.lutPath, '');
        expect(playback.usesLut, isFalse);
        expect(playback.isNeutral, isFalse);
      }
    });

    test(
      'persists per-video tone overrides across rename and delete',
      () async {
        final db = LumareelDatabase(inMemory: true);
        await db.init();
        try {
          final item = MediaItem(path: r'D:\videos\a.mp4', title: 'A');
          db.upsertMedia(item);
          const tone = VideoToneSettings(
            brightness: 8,
            contrast: 12,
            saturation: -4,
            gamma: 2,
            hue: 1,
          );
          db.saveVideoTone(item.path, tone);
          expect(db.loadVideoTones()[item.path], tone);

          const moved = r'D:\videos\b.mp4';
          db.renameMediaPath(item.path, moved);
          expect(db.loadVideoTones().containsKey(item.path), isFalse);
          expect(db.loadVideoTones()[moved], tone);

          db.deleteMedia(moved);
          expect(db.loadVideoTones(), isEmpty);
        } finally {
          db.close();
        }
      },
    );
  });

  group('playback extras', () {
    test('formats audio delay, playback speed and chapter navigation', () {
      expect(formatAudioDelayMs(0), '0.0 s');
      expect(formatAudioDelayMs(300), '+0.3 s');
      expect(formatAudioDelayMs(-300), '-0.3 s');
      expect(formatPlaybackSpeed(1.0), '1.0x');
      expect(formatPlaybackSpeed(0.25), '0.25x');
      expect(formatPlaybackSpeed(0.75), '0.75x');
      expect(formatPlaybackSpeed(1.25), '1.25x');
      expect(formatPlaybackSpeed(1.75), '1.75x');
      expect(formatPlaybackSpeed(2.0), '2.0x');
      expect(formatPlaybackSpeed(3.0), '3.0x');
      expect(replayGainModeFromSetting('track'), ReplayGainMode.track);
      expect(replayGainModeFromSetting('album'), ReplayGainMode.album);
      expect(replayGainModeFromSetting('off'), ReplayGainMode.off);
      expect(replayGainModeFromSetting('bogus'), ReplayGainMode.off);
      expect(ReplayGainMode.values.map((mode) => mode.mpvValue).toList(), [
        'no',
        'track',
        'album',
      ]);

      const chapters = [
        PlaybackChapter(index: 0, title: '开场', timeMs: 0),
        PlaybackChapter(index: 1, title: '', timeMs: 3000),
        PlaybackChapter(index: 2, title: '结尾', timeMs: 8000),
      ];
      expect(chapterIndexAt(chapters, 0), 0);
      expect(chapterIndexAt(chapters, 2999), 0);
      expect(chapterIndexAt(chapters, 3000), 1);
      expect(chapterIndexAt(chapters, 9000), 2);
      expect(chapterIndexAt(const [], 0), -1);
      expect(nextPlaybackChapter(chapters, 0)?.index, 1);
      expect(nextPlaybackChapter(chapters, 3000)?.index, 2);
      expect(nextPlaybackChapter(chapters, 8000), isNull);
      expect(previousPlaybackChapter(chapters, 8000)?.index, 1);
      expect(previousPlaybackChapter(chapters, 3000)?.index, 0);
      expect(previousPlaybackChapter(chapters, 1000), isNull);
      expect(chapters[1].displayTitle, '第 2 章');
      expect(previousPlaybackChapter(const [], 0), isNull);
    });

    test('normalizes audio track memory and survives JSON maps', () {
      const memory = AudioTrackMemory(
        trackId: ' 2 ',
        language: ' jpn ',
        title: ' 日语原声 ',
        order: 1,
      );
      final normalized = memory.normalized();
      expect(normalized.trackId, '2');
      expect(normalized.language, 'jpn');
      expect(normalized.title, '日语原声');
      expect(normalized.order, 1);
      final roundTrip = AudioTrackMemory.fromMap(normalized.toMap());
      expect(roundTrip, normalized);
      expect(roundTrip.hashCode, normalized.hashCode);
      expect(
        AudioTrackMemory.fromMap(null),
        const AudioTrackMemory(trackId: ''),
      );
      expect(AudioTrackMemory.fromMap({'trackId': 'x', 'order': -4}).order, 0);
    });

    test('formats privacy-safe playback diagnostics', () {
      const diagnostics = PlaybackDiagnostics(
        hwdecCurrent: 'd3d11va',
        hwdecRequested: 'auto-safe',
        vo: 'gpu',
        pixelFormat: 'nv12',
        primaries: 'bt.709',
        gamma: 'bt.1886',
        sigPeak: '1.0',
        videoCodec: 'h264',
        audioCodec: 'aac',
        containerFps: '30',
        estimatedVfFps: '30.0',
        frameDrops: 2,
        decoderDrops: 1,
        width: 1920,
        height: 1080,
        audioChannels: 2,
        firstFrameMs: 123,
        isHdr: false,
      );
      final text = diagnostics.toCopyText(version: '0.37.17-test');
      expect(text, contains('Lumareel 播放诊断 · 0.37.17-test'));
      expect(text, contains('d3d11va'));
      expect(text, contains('auto-safe'));
      expect(text, contains('1920×1080'));
      expect(text, contains('bt.709/bt.1886'));
      expect(text, contains('HDR=否'));
      expect(text, contains('丢帧=2'));
      expect(text, contains('解码丢帧=1'));
      expect(text, contains('123 ms'));
      expect(text, contains('声道=2'));
      expect(diagnostics.resolution, '1920×1080');
      expect(const PlaybackDiagnostics().resolution, '未知');
      expect(text, isNot(contains(r'D:\')));
    });

    test(
      'persists per-video audio preference across rename and delete',
      () async {
        final db = LumareelDatabase(inMemory: true);
        await db.init();
        try {
          final item = MediaItem(path: r'D:\videos\a.mkv', title: 'A');
          db.upsertMedia(item);
          const pref = AudioTrackMemory(
            trackId: '2',
            language: 'jpn',
            title: '日语原声',
            order: 1,
          );
          db.saveAudioTrackPreference(item.path, pref);
          expect(db.loadAudioTrackPreferences()[item.path], pref);

          const moved = r'D:\videos\b.mkv';
          db.renameMediaPath(item.path, moved);
          expect(
            db.loadAudioTrackPreferences().containsKey(item.path),
            isFalse,
          );
          expect(db.loadAudioTrackPreferences()[moved], pref);

          db.deleteMedia(moved);
          expect(db.loadAudioTrackPreferences(), isEmpty);
        } finally {
          db.close();
        }
      },
    );
  });

  group('playback space shortcut', () {
    test('toggles only during plain playback outside inputs and edits', () {
      expect(
        const PlaybackShortcutGuard(hasMedia: true).allowsSpaceToggle,
        isTrue,
      );
      expect(
        const PlaybackShortcutGuard(hasMedia: false).allowsSpaceToggle,
        isFalse,
      );
      expect(
        const PlaybackShortcutGuard(
          hasMedia: true,
          loopEditing: true,
        ).allowsSpaceToggle,
        isFalse,
      );
      expect(
        const PlaybackShortcutGuard(
          hasMedia: true,
          segmentEditing: true,
        ).allowsSpaceToggle,
        isFalse,
      );
      expect(
        const PlaybackShortcutGuard(
          hasMedia: true,
          editingText: true,
        ).allowsSpaceToggle,
        isFalse,
      );
      expect(
        const PlaybackShortcutGuard(
          hasMedia: true,
          hasActiveModal: true,
        ).allowsSpaceToggle,
        isFalse,
      );
    });
  });

  group('draggable dialog', () {
    testWidgets('drags aside and double-tap resets the position', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () {
                  showDialog<void>(
                    context: context,
                    builder: (_) => const DraggableDialog(
                      child: SizedBox(
                        key: ValueKey('drag-content'),
                        width: 300,
                        height: 200,
                      ),
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final content = find.byKey(const ValueKey('drag-content'));
      expect(content, findsOneWidget);
      final before = tester.getTopLeft(content);
      final handle = find.byKey(const ValueKey('draggable-dialog-handle'));
      expect(handle, findsOneWidget);
      await tester.drag(handle, const Offset(140, 70));
      await tester.pumpAndSettle();
      final after = tester.getTopLeft(content);
      expect(after.dx, greaterThan(before.dx + 80));
      expect(after.dy, greaterThan(before.dy + 30));
      await tester.tap(handle);
      await tester.pump(const Duration(milliseconds: 40));
      await tester.tap(handle);
      await tester.pumpAndSettle();
      final reset = tester.getTopLeft(content);
      expect(reset.dx, closeTo(before.dx, 1.0));
      expect(reset.dy, closeTo(before.dy, 1.0));
    });

    testWidgets('tapping outside closes the dialog', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () {
                  showDialog<void>(
                    context: context,
                    builder: (_) => const DraggableDialog(
                      child: SizedBox(width: 300, height: 200),
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(DraggableDialog), findsOneWidget);
      await tester.tapAt(const Offset(40, 40));
      await tester.pumpAndSettle();
      expect(find.byType(DraggableDialog), findsNothing);
    });
  });

  group('info disclosure', () {
    testWidgets('shows details only after tapping and collapses again', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: LInfoDisclosure(label: '说明', text: '这里是详细说明'),
          ),
        ),
      );
      expect(find.text('查看说明'), findsOneWidget);
      expect(find.text('这里是详细说明'), findsNothing);
      await tester.tap(find.text('查看说明'));
      await tester.pump();
      expect(find.text('收起说明'), findsOneWidget);
      expect(find.text('这里是详细说明'), findsOneWidget);
      await tester.tap(find.text('收起说明'));
      await tester.pump();
      expect(find.text('查看说明'), findsOneWidget);
      expect(find.text('这里是详细说明'), findsNothing);
    });
  });

  group('playback loop mode', () {
    test('cycles off -> list -> single -> off with distinct labels', () {
      expect(PlaybackLoopMode.off.next, PlaybackLoopMode.list);
      expect(PlaybackLoopMode.list.next, PlaybackLoopMode.single);
      expect(PlaybackLoopMode.single.next, PlaybackLoopMode.off);
      expect(PlaybackLoopMode.values.map((mode) => mode.label).toList(), [
        '不循环',
        '列表循环',
        '单视频循环',
      ]);
      expect(PlaybackLoopMode.values.map((mode) => mode.shortLabel).toList(), [
        '不循环',
        '列表',
        '单视频',
      ]);
      expect(PlaybackLoopMode.single.description, contains('重播'));
    });
  });

  group('playback control specs', () {
    PlaybackControlSpec spec({
      bool enabled = true,
      bool loaded = true,
      PlaybackLoopMode loop = PlaybackLoopMode.off,
    }) => PlaybackControlSpec.forState(
      subtitlesEnabled: enabled,
      hasSubtitles: loaded,
      loopMode: loop,
      accent: const Color(0xFF6FBAFF),
      normal: const Color(0xFFFFFFFF),
      muted: const Color(0x99FFFFFF),
      disabled: const Color(0xFF7E858D),
    );

    test('separates loaded visible, hidden, and missing subtitles', () {
      final active = spec();
      final hidden = spec(enabled: false);
      final missing = spec(loaded: false);
      expect(active.subtitleState, SubtitleButtonState.active);
      expect(hidden.subtitleState, SubtitleButtonState.hidden);
      expect(missing.subtitleState, SubtitleButtonState.noSubtitle);
      expect(active.subtitleIcon, isNot(hidden.subtitleIcon));
      expect(hidden.subtitleIcon, isNot(missing.subtitleIcon));
      expect(active.subtitleTooltip, startsWith('隐藏字幕'));
      expect(hidden.subtitleTooltip, startsWith('显示字幕'));
      expect(missing.subtitleTooltip, contains('未加载字幕'));
    });

    test('gives each loop mode a distinct icon and a menu hint', () {
      final off = spec(loop: PlaybackLoopMode.off);
      final list = spec(loop: PlaybackLoopMode.list);
      final single = spec(loop: PlaybackLoopMode.single);
      expect({off.loopIcon, list.loopIcon, single.loopIcon}.length, 3);
      expect({off.loopColor, list.loopColor, single.loopColor}.length, 2);
      expect(list.loopShortLabel, '列表循环');
      expect(single.loopShortLabel, '单视频循环');
      expect(single.loopTooltip, contains('右键 / 长按'));
    });
  });

  group('mini window geometry', () {
    test('round-trips finite bounds and rejects malformed settings', () {
      const saved = MiniWindowGeometry(
        width: 620,
        height: 380,
        left: 120,
        top: 80,
      );
      expect(MiniWindowGeometry.fromMap(saved.toMap()), saved);
      expect(MiniWindowGeometry.fromMap(null), isNull);
      expect(MiniWindowGeometry.fromMap({'width': 1}), isNull);
      expect(
        MiniWindowGeometry.fromMap({
          'width': double.nan,
          'height': 200,
          'left': 0,
          'top': 0,
        }),
        isNull,
      );
    });

    test('keeps a usable frame when the saved position is off-screen', () {
      const saved = MiniWindowGeometry(
        width: 600,
        height: 360,
        left: 3000,
        top: -240,
      );
      final fitted = saved.fitTo(const Rect.fromLTWH(0, 0, 1920, 1040));
      expect(fitted.size, const Size(600, 360));
      expect(fitted.left, 1320);
      expect(fitted.top, 0);
    });

    test('shrinks and moves a window restored onto a smaller monitor', () {
      const saved = MiniWindowGeometry(
        width: 2400,
        height: 1300,
        left: 400,
        top: 300,
      );
      final fitted = saved.fitTo(const Rect.fromLTWH(-1280, 0, 1280, 720));
      expect(fitted.width, 1280);
      expect(fitted.height, 720);
      expect(fitted.left, -1280);
      expect(fitted.top, greaterThanOrEqualTo(0));
      expect(fitted.left + fitted.width, lessThanOrEqualTo(0));
    });
  });

  group('AI configuration guides and pasted JSON import', () {
    test('prompts explain strict JSON and do not claim code execution', () {
      expect(AiHelpCopy.genericOpening, contains('只输出一个合法 JSON 对象'));
      expect(AiHelpCopy.genericOpening, contains('Markdown'));
      for (final prompt in [
        ResolverAiGuide.copyPrompt,
        SubtitleAiGuide.copyPrompt,
      ]) {
        expect(prompt, contains('只输出一个合法 JSON 对象'));
        expect(prompt, contains('不要解释'));
        expect(prompt, contains('不要输出 Markdown'));
        expect(prompt, contains('不能'));
      }
      expect(ResolverAiGuide.copyPrompt, contains('htmlRegex'));
      expect(ResolverAiGuide.copyPrompt, contains('jsonScript'));
      expect(ResolverAiGuide.copyPrompt, contains('postJson'));
      expect(ResolverAiGuide.copyPrompt, contains('htmlLinks'));
      expect(SubtitleAiGuide.copyPrompt, contains('recognize'));
      expect(SubtitleAiGuide.copyPrompt, contains('translate'));
      expect(SubtitleAiGuide.copyPrompt, contains('postTranslate'));
      expect(SubtitleAiGuide.copyPrompt, contains('userPrompt'));
      expect(SubtitleAiGuide.copyPrompt, contains('glossary'));
    });

    test('public subtitle docs and bundled asset stay in sync', () {
      final doc = File('docs/SUBTITLE_PROFILE_RULES.md').readAsStringSync();
      final asset = File('assets/docs/SUBTITLE_PROFILE_RULES.md')
          .readAsStringSync();
      expect(asset, doc);
      expect(doc, contains('AI 生成提示词（可复制）'));
      expect(doc, contains('private.cleanup-demo'));
      expect(doc, contains('private.drama-style'));
      expect(doc, contains('private.prompt-polish'));
      expect(doc, contains('只输出一个合法 JSON 对象'));
      final resolverDoc = File('docs/RESOLVER_RULES.md').readAsStringSync();
      final resolverAsset = File('assets/docs/RESOLVER_RULES.md')
          .readAsStringSync();
      expect(resolverAsset, resolverDoc);
    });

    test(
      'pasted subtitle profile imports with validation and rejects duplicates',
      () async {
        final temp = await Directory.systemTemp.createTemp(
          'lumareel-ai-profile-',
        );
        try {
          final id = await importSubtitleProfileJson(
            '```json\n${jsonEncode({
              'version': 2,
              'id': 'private.ai-cleanup',
              'name': 'AI 生成清理',
              'stages': {
                'recognize': {
                  'stripPatterns': [r'^◆\s*'],
                  'noisePhrases': ['广告时间'],
                },
                'translate': {'promptSuffix': '保持自然口语。'},
                'postTranslate': {},
              },
            })}\n```',
            directory: temp,
          );
          expect(id, 'private.ai-cleanup');
          final saved = File(p.join(temp.path, 'private.ai-cleanup.json'))
              .readAsStringSync();
          expect(saved, isNot(contains('```')));
          final catalog = await loadSubtitleProfileCatalog(directory: temp);
          final profile = catalog.profiles.firstWhere(
            (candidate) => candidate.id == 'private.ai-cleanup',
          );
          expect(profile.name, 'AI 生成清理');
          expect(profile.stripPatterns, hasLength(1));
          expect(profile.translationPromptSuffix, '保持自然口语。');
          await expectLater(
            importSubtitleProfileJson(
              jsonEncode({
                'version': 2,
                'id': 'private.ai-cleanup',
                'stages': {},
              }),
              directory: temp,
            ),
            throwsA(isA<SubtitleProfileException>()),
          );
          await expectLater(
            importSubtitleProfileJson(
              '{"version": 2, "id": "private.bad", "stages": {"recognize": {"stripPatterns": "[unclosed"}}}',
              directory: temp,
            ),
            throwsA(isA<SubtitleProfileException>()),
          );
        } finally {
          await temp.delete(recursive: true);
        }
      },
    );

    test(
      'pasted web rule validates malformed JSON with a clear error',
      () async {
        await expectLater(
          WebPlaybackResolver.importRuleJson('not json'),
          throwsA(isA<WebPlaybackException>()),
        );
        await expectLater(
          WebPlaybackResolver.importRuleJson(
            jsonEncode({
              'id': 'example.ai-paste-bad',
              'match': {
                'hosts': ['example.com'],
              },
              'extract': {'mode': 'htmlRegex', 'pattern': '[unclosed'},
            }),
          ),
          throwsA(isA<WebPlaybackException>()),
        );
      },
    );
  });

  group('subtitle layout', () {
    test('migrates the old default position but keeps explicit choices', () {
      expect(loadSubtitlePosition(null), 0);
      expect(loadSubtitlePosition(20), 0);
      expect(
        loadSubtitlePosition(20, layoutVersion: subtitlePositionLayoutVersion),
        20,
      );
      expect(loadSubtitlePosition(7), 7);
      expect(loadSubtitlePosition(100), 100);
    });

    test('finds the picture inset inside a letterboxed stage', () {
      final topInset = subtitleVideoTopInset(
        stageWidth: 980,
        stageHeight: 802,
        aspectRatio: 16 / 9,
      );
      expect(topInset, closeTo(125.375, 0.01));
      expect(
        subtitleVideoTopInset(
          stageWidth: 980,
          stageHeight: 802,
          aspectRatio: null,
        ),
        0,
      );
    });

    test('anchors near the picture bottom and responds linearly', () {
      const width = 980.0;
      const height = 802.0;
      const ratio = 16 / 9;
      final low = subtitleBottomOffset(
        stageWidth: width,
        stageHeight: height,
        position: 0,
        controlsVisible: true,
        videoAspectRatio: ratio,
      );
      final high = subtitleBottomOffset(
        stageWidth: width,
        stageHeight: height,
        position: 100,
        controlsVisible: true,
        videoAspectRatio: ratio,
      );
      // Windowed controls sit in the letterbox below the 16:9 picture, so the
      // lowest subtitle stays just inside the picture (about 26px above it),
      // not 190-300px up in the middle.
      expect(low, greaterThan(125.375));
      expect(low, lessThan(160));
      expect(high, closeTo(height - 125.375 - 72, 0.01));
      final mid = subtitleBottomOffset(
        stageWidth: width,
        stageHeight: height,
        position: 50,
        controlsVisible: true,
        videoAspectRatio: ratio,
      );
      expect(mid, closeTo((low + high) / 2, 0.01));
    });

    test('lifts only when chrome overlaps the picture', () {
      double offset({
        required bool controls,
        double width = 1280,
        double height = 720,
        double? aspect = 16 / 9,
        double editing = 0,
      }) => subtitleBottomOffset(
        stageWidth: width,
        stageHeight: height,
        position: 0,
        controlsVisible: controls,
        videoAspectRatio: aspect,
        editingExtra: editing,
      );
      final fullscreenVisible = offset(controls: true);
      final fullscreenHidden = offset(controls: false);
      expect(fullscreenVisible - fullscreenHidden, closeTo(104, 0.01));
      expect(fullscreenHidden, closeTo(23.04, 0.01));

      final letterboxedHidden = offset(
        controls: false,
        width: 980,
        height: 802,
      );
      final letterboxedVisible = offset(
        controls: true,
        width: 980,
        height: 802,
      );
      // Windowed controls sit in the letterbox below the 16:9 picture, so
      // showing them must not move subtitles that are already above the bar.
      expect(letterboxedVisible, letterboxedHidden);
      expect(letterboxedHidden, closeTo(125.375 + 802 * 0.032, 0.01));
      expect(
        offset(controls: true, editing: 118),
        greaterThan(fullscreenVisible),
      );
    });

    test('computes responsive subtitle metrics for windowed, fullscreen and mini stages', () {
      final windowed = subtitleDisplayMetrics(
        baseFontSize: 26,
        stageWidth: 1100,
        stageHeight: 620,
      );
      final fullscreen = subtitleDisplayMetrics(
        baseFontSize: 26,
        stageWidth: 1920,
        stageHeight: 1080,
        mode: SubtitleDisplayMode.fullscreen,
      );
      final mini = subtitleDisplayMetrics(
        baseFontSize: 26,
        stageWidth: 440,
        stageHeight: 280,
        mode: SubtitleDisplayMode.mini,
      );
      final miniMin = subtitleDisplayMetrics(
        baseFontSize: 26,
        stageWidth: 320,
        stageHeight: 180,
        mode: SubtitleDisplayMode.mini,
      );
      expect(windowed.fontSize, closeTo(26, 0.01));
      expect(fullscreen.fontSize, closeTo(26 * 1920 / 1440, 0.1));
      expect(fullscreen.fontSize, greaterThan(windowed.fontSize));
      expect(
        fullscreen.horizontalPadding,
        greaterThan(windowed.horizontalPadding),
      );
      expect(mini.fontSize, closeTo(13, 0.1));
      expect(mini.fontSize, lessThan(16));
      expect(mini.horizontalPadding, lessThan(windowed.horizontalPadding));
      expect(miniMin.fontSize, closeTo(10.5, 0.01));
      final miniLarge = subtitleDisplayMetrics(
        baseFontSize: 44,
        stageWidth: 600,
        stageHeight: 350,
        mode: SubtitleDisplayMode.mini,
      );
      expect(miniLarge.fontSize, closeTo(18, 0.01));
      final full4k = subtitleDisplayMetrics(
        baseFontSize: 26,
        stageWidth: 3840,
        stageHeight: 2160,
        mode: SubtitleDisplayMode.fullscreen,
      );
      expect(full4k.fontSize, closeTo(26 * 1.5, 0.01));
    });

    testWidgets(
      'wraps a long subtitle line in the mini window without overflow',
      (tester) async {
        final metrics = subtitleDisplayMetrics(
          baseFontSize: 26,
          stageWidth: 440,
          stageHeight: 280,
          mode: SubtitleDisplayMode.mini,
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 440,
                height: 280,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: metrics.horizontalPadding,
                  ),
                  child: SubtitleOverlay(
                    key: const ValueKey('mini-long-subtitle'),
                    cue: const SubtitleCue(
                      startMs: 0,
                      endMs: 1000,
                      text: '这是一句很长很长的中文字幕，用来确认迷你小窗中会自动换行而不会撑破窗口或产生溢出错误。',
                    ),
                    fontSize: metrics.fontSize,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        final textWidgets = tester.widgetList<Text>(
          find.descendant(
            of: find.byKey(const ValueKey('mini-long-subtitle')),
            matching: find.byType(Text),
          ),
        );
        expect(textWidgets, isNotEmpty);
        for (final text in textWidgets) {
          final painter = TextPainter(
            text: TextSpan(text: text.data, style: text.style),
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: 440 - metrics.horizontalPadding * 2);
          expect(
            painter.width,
            lessThanOrEqualTo(440 - metrics.horizontalPadding * 2),
          );
          painter.dispose();
        }
      },
    );

    testWidgets('keeps the subtitle bottom edge fixed across cue heights', (
      tester,
    ) async {
      const stageWidth = 800.0;
      const stageHeight = 450.0;
      const ratio = 16 / 9;
      Future<double> pumpCue(String text, {double position = 0}) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: stageWidth,
                height: stageHeight,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final bottom = subtitleBottomOffset(
                          stageWidth: constraints.maxWidth,
                          stageHeight: constraints.maxHeight,
                          position: position,
                          controlsVisible: true,
                          videoAspectRatio: ratio,
                        );
                        return Align(
                          alignment: Alignment.bottomCenter,
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(24, 0, 24, bottom),
                            child: SubtitleOverlay(
                              key: const ValueKey('test-subtitle'),
                              cue: SubtitleCue(
                                startMs: 0,
                                endMs: 1000,
                                text: text,
                              ),
                              fontSize: 26,
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final box = tester.renderObject<RenderBox>(
          find.byKey(const ValueKey('test-subtitle')),
        );
        final corner = box.localToGlobal(Offset(0, box.size.height));
        return corner.dy;
      }

      final oneLineBottom = await pumpCue('一行字幕');
      final threeLineBottom = await pumpCue('第一行\n第二行\n第三行');
      expect(threeLineBottom, closeTo(oneLineBottom, 0.01));
      final expectedLow =
          stageHeight -
          (104.0 + stageHeight * 0.032); // controls + bottom gap, no inset
      expect(oneLineBottom, closeTo(expectedLow, 0.5));
      expect(oneLineBottom, greaterThan(stageHeight * 0.65));

      final highBottom = await pumpCue('第一行\n第二行', position: 100);
      expect(highBottom, closeTo(72.0, 0.5));
      expect(oneLineBottom - highBottom, greaterThan(200));
    });
  });
}

class _FakeAsr implements AsrProvider {
  @override
  String get id => 'fake-asr';
  @override
  String get displayName => 'Fake ASR';
  @override
  bool get isLocal => true;
  @override
  Future<bool> isAvailable() async => true;
  @override
  Future<List<SubtitleSegment>> transcribe(String audioPath) async => const [
    SubtitleSegment(startMs: 100, endMs: 900, text: '你好'),
    SubtitleSegment(startMs: 1000, endMs: 1800, text: '世界'),
  ];
}

class _CloudFakeAsr implements AsrProvider {
  String? audioSeen;

  @override
  String get id => 'fake-cloud-asr';
  @override
  String get displayName => 'Fake Cloud ASR';
  @override
  bool get isLocal => false;
  @override
  Future<bool> isAvailable() async => true;
  @override
  Future<List<SubtitleSegment>> transcribe(String audioPath) async {
    audioSeen = audioPath;
    return const [SubtitleSegment(startMs: 0, endMs: 1000, text: '云端口播')];
  }
}

class _ChunkFakeAsr implements AsrProvider {
  final List<String> seen = [];

  @override
  String get id => 'chunk-fake-asr';
  @override
  String get displayName => 'Chunk Fake ASR';
  @override
  bool get isLocal => true;
  @override
  Future<bool> isAvailable() async => true;
  @override
  Future<List<SubtitleSegment>> transcribe(String audioPath) async {
    seen.add(audioPath);
    final bytes = await File(audioPath).length();
    final ms = wavDurationMsFromBytes(bytes);
    return [
      SubtitleSegment(startMs: 0, endMs: ms, text: p.basename(audioPath)),
    ];
  }
}

class _FakeTranslator implements TranslationProvider {
  @override
  String get id => 'fake-mt';
  @override
  String get displayName => 'Fake Translator';
  @override
  bool get isLocal => true;
  @override
  bool get isAvailable => true;
  @override
  Future<List<String>> translate(
    List<String> texts, {
    required String targetLanguage,
    String? promptSuffix,
    List<SubtitleTermRemap> glossary = const [],
  }) async => texts.map((text) => '翻译：$text').toList();
}

class _MapTranslator implements TranslationProvider {
  _MapTranslator(this.results);

  final List<String> results;

  @override
  String get id => 'fake-map-mt';
  @override
  String get displayName => 'Map Translator';
  @override
  bool get isLocal => true;
  @override
  bool get isAvailable => true;
  @override
  Future<List<String>> translate(
    List<String> texts, {
    required String targetLanguage,
    String? promptSuffix,
    List<SubtitleTermRemap> glossary = const [],
  }) async => List<String>.from(results);
}

class _FakePromptOptimizer implements SubtitlePromptOptimizer {
  _FakePromptOptimizer({this.transform, this.fallbackCount = 0, this.error});

  final List<String> Function(
    SubtitlePromptStage stage,
    List<String> texts,
    List<String> sources,
  )?
  transform;
  final int fallbackCount;
  final Object? error;

  SubtitlePromptStage? lastStage;
  List<String>? lastTexts;
  List<String>? lastSources;
  String? lastTargetLanguage;
  String? lastUserPrompt;
  String? lastSceneContext;
  List<SubtitleTermRemap>? lastTerms;

  @override
  Future<SubtitlePromptOptimizationResult> optimizeLines({
    required SubtitlePromptStage stage,
    required List<String> texts,
    required String targetLanguage,
    required String userPrompt,
    String sceneContext = '',
    List<String> sources = const [],
    List<SubtitleTermRemap> terms = const [],
  }) async {
    lastStage = stage;
    lastTexts = List<String>.from(texts);
    lastSources = List<String>.from(sources);
    lastTargetLanguage = targetLanguage;
    lastUserPrompt = userPrompt;
    lastSceneContext = sceneContext;
    lastTerms = List<SubtitleTermRemap>.from(terms);
    if (error != null) throw error!;
    final revised = transform == null
        ? List<String>.from(texts)
        : transform!(stage, texts, sources);
    return SubtitlePromptOptimizationResult(
      lines: revised,
      fallbackCount: fallbackCount,
    );
  }
}
