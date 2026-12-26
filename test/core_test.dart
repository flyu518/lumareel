// ignore_for_file: deprecated_member_use

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumareel/models/collections.dart';
import 'package:lumareel/models/media_item.dart';
import 'package:lumareel/services/lumareel_database.dart';
import 'package:lumareel/services/series_parser.dart';
import 'package:lumareel/services/subtitle_parser.dart';
import 'package:lumareel/ui/widgets.dart';

void main() {
  group('SRT parser', () {
    test('parses BOM, CRLF, multi-line text and strips markup', () {
      const source = '\uFEFF1\r\n'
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
      const source = '2\n00:00:05,000 --> 00:00:06,000\nLater\n\n'
          'bad block\n\n'
          '1\n00:00:01,000 --> 00:00:02,000\nEarlier\n';
      final cues = parseSrt(source);
      expect(cues.map((cue) => cue.text), ['Earlier', 'Later']);
    });
  });

  group('series filename parser', () {
    test('recognises SxxExx and removes quality tags from title', () {
      final guess = parseSeriesFromFilename(r'D:\media\North Road S01E03 1080p WEB-DL.mp4');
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
    });

    test('does not group ordinary single videos', () {
      expect(parseSeriesFromFilename(r'D:\media\Holiday 2026 1080p.mp4'), isNull);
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
      final ep2 = MediaItem(path: r'D:\videos\Northbound S01E02.mp4', title: '雪线之上', durationMs: 253000, seasonNumber: 1, episodeNumber: 2, seriesId: 'series-1');
      final ep1 = MediaItem(path: r'D:\videos\Northbound S01E01.mp4', title: '出发前夜', durationMs: 253000, seasonNumber: 1, episodeNumber: 1, seriesId: 'series-1');
      db.upsertMedia(ep2);
      db.upsertMedia(ep1);
      db.upsertMedia(MediaItem(path: r'D:\videos\standalone.mp4', title: '单视频'));

      final media = db.loadMedia();
      expect(media, hasLength(3));
      final series = db.loadSeries(media);
      expect(series, hasLength(1));
      expect(series.first.title, '北境公路');
      expect(series.first.episodes.map((episode) => episode.episodeNumber), [1, 2]);
      expect(series.first.episodes.first.lastPositionMs, 0);
    });

    test('supports multiple video-list memberships and cascade cleanup', () {
      final a = MediaItem(path: r'D:\videos\a.mp4', title: 'A');
      final b = MediaItem(path: r'D:\videos\b.mp4', title: 'B');
      db.upsertMedia(a);
      db.upsertMedia(b);

      final now = DateTime.now().millisecondsSinceEpoch;
      db.createVideoList(VideoList(id: 'list-a', title: '夜间公路', description: 'demo', createdAt: now, updatedAt: now, paths: [a.path]));
      final listB = VideoList(id: 'list-b', title: '收藏', createdAt: now, updatedAt: now);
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
      fileDb.saveSettings({'volume': 0.6, 'speed': 1.25, 'subtitles': false, 'autoNext': false});
      fileDb.close();

      fileDb = LumareelDatabase(pathOverride: path);
      await fileDb.init();
      final settings = fileDb.loadSettings();
      expect(settings['volume'], 0.6);
      expect(settings['autoNext'], false);
      fileDb.close();
      await temp.delete(recursive: true);
    });
  });

  testWidgets('poster artwork renders without assets', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(width: 320, height: 180, child: LumareelPoster(variant: 0)),
        ),
      ),
    );
    expect(find.byType(LumareelPoster), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
