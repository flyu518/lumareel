import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/subtitle_task.dart';
import 'providers.dart';
import 'subtitle_formatter.dart';

class SubtitlePipelineResult {
  const SubtitlePipelineResult({
    required this.originalPath,
    required this.segments,
    this.translatedPath,
    this.dualPath,
  });

  final String originalPath;
  final String? translatedPath;
  final String? dualPath;
  final List<SubtitleSegment> segments;
}

/// Runs the async subtitle pipeline for one video:
/// ffmpeg extract -> ASR -> optional translation -> SRT export next to video.
class SubtitlePipeline {
  SubtitlePipeline({
    required this.ffmpegPath,
    required this.asr,
    required this.translator,
    required this.targetLanguage,
    required this.useTranslation,
  });

  final String ffmpegPath;
  final AsrProvider asr;
  final TranslationProvider translator;
  final String targetLanguage;
  final bool useTranslation;

  Future<SubtitlePipelineResult> run(
    String videoPath, {
    void Function(SubtitleStage stage, double progress)? onStage,
  }) async {
    if (!await File(videoPath).exists()) throw const FormatException('找不到视频文件。');
    if (!await File(ffmpegPath).exists()) throw const FormatException('未找到 ffmpeg，请先安装到应用 tools 目录。');
    final work = await Directory.systemTemp.createTemp('lumareel_sub_');
    final audio = p.join(work.path, 'audio.wav');
    try {
      onStage?.call(SubtitleStage.extracting, 0.06);
      final extract = await Process.run(ffmpegPath, [
        '-hide_banner',
        '-loglevel',
        'error',
        '-y',
        '-i',
        videoPath,
        '-vn',
        '-ac',
        '1',
        '-ar',
        '16000',
        '-c:a',
        'pcm_s16le',
        audio,
      ]);
      if (extract.exitCode != 0 || !await File(audio).exists()) {
        throw FormatException('抽音失败：${(extract.stderr as String).trim()}');
      }

      onStage?.call(SubtitleStage.transcribing, 0.22);
      final segments = await asr.transcribe(audio);
      if (segments.isEmpty) throw const FormatException('没有识别到语音内容。');

      List<String>? translations;
      final shouldTranslate = useTranslation && translator.id != 'none';
      if (shouldTranslate) {
        onStage?.call(SubtitleStage.translating, 0.66);
        final originalTexts = segments.map((segment) => segment.text).toList();
        translations = await translator.translate(originalTexts, targetLanguage: targetLanguage);
        if (translations.length != originalTexts.length) {
          throw const FormatException('翻译返回的条目数量与原文不一致。');
        }
      }

      onStage?.call(SubtitleStage.exporting, 0.9);
      final base = p.withoutExtension(videoPath);
      final originalPath = '$base.lumareel.srt';
      await File(originalPath).writeAsString(formatSrt(segments));

      String? translatedPath;
      String? dualPath;
      if (translations != null) {
        final tag = languageTag(targetLanguage);
        translatedPath = '$base.lumareel.$tag.srt';
        final translatedSegments = <SubtitleSegment>[];
        final dualSegments = <SubtitleSegment>[];
        for (var i = 0; i < segments.length; i++) {
          translatedSegments.add(SubtitleSegment(startMs: segments[i].startMs, endMs: segments[i].endMs, text: translations[i]));
          dualSegments.add(SubtitleSegment(startMs: segments[i].startMs, endMs: segments[i].endMs, text: '${translations[i]}\n${segments[i].text}'));
        }
        await File(translatedPath).writeAsString(formatSrt(translatedSegments));
        dualPath = '$base.lumareel.dual.srt';
        await File(dualPath).writeAsString(formatSrt(dualSegments));
      }
      onStage?.call(SubtitleStage.completed, 1.0);
      return SubtitlePipelineResult(
        originalPath: originalPath,
        translatedPath: translatedPath,
        dualPath: dualPath,
        segments: segments,
      );
    } finally {
      try {
        await work.delete(recursive: true);
      } catch (_) {}
    }
  }
}
