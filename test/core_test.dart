// ignore_for_file: deprecated_member_use

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumareel/models/media_item.dart';
import 'package:lumareel/services/library_store.dart';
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

  group('LibraryStore', () {
    late Directory temp;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('lumareel_test_');
    });

    tearDown(() async {
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    test('round-trips media items and settings', () async {
      final store = LibraryStore(directoryOverride: temp.path);
      final item = MediaItem(
        path: r'D:\videos\Northbound.mp4',
        title: 'Northbound',
        durationMs: 253000,
        lastPositionMs: 84000,
        lastPlayedAt: 1234,
        subtitlePath: r'D:\videos\Northbound.dual.srt',
      );

      await store.saveLibrary([item]);
      final loaded = await store.loadLibrary();

      expect(loaded, hasLength(1));
      expect(loaded.first.path, item.path);
      expect(loaded.first.lastPositionMs, 84000);
      expect(loaded.first.subtitlePath, item.subtitlePath);
      expect(loaded.first.progress, closeTo(84000 / 253000, 0.0001));

      await store.saveSettings({'volume': 0.6, 'speed': 1.25, 'subtitles': false});
      final settings = await store.loadSettings();
      expect(settings['volume'], 0.6);
      expect(settings['subtitles'], false);
    });

    test('returns empty data when files are missing or corrupt', () async {
      final store = LibraryStore(directoryOverride: temp.path);
      expect(await store.loadLibrary(), isEmpty);
      expect(await store.loadSettings(), isEmpty);

      await File('${temp.path}/library.json').writeAsString('{not json');
      expect(await store.loadLibrary(), isEmpty);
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
