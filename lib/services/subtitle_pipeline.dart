import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/subtitle_task.dart';
import 'providers.dart';
import 'subtitle_filter.dart';
import 'subtitle_formatter.dart';
import 'subtitle_parser.dart';
import 'subtitle_audio.dart';

/// Output of the recognition half of the subtitle pipeline: the original SRT
/// has already been written next to the video, and timed segments are kept in
/// memory so translation can run later (possibly while another task is being
/// recognized).
class SubtitleRecognitionResult {
  const SubtitleRecognitionResult({
    required this.originalPath,
    required this.segments,
    this.warnings = const [],
  });

  final String originalPath;
  final List<SubtitleSegment> segments;
  final List<String> warnings;
}

class SubtitlePipelineResult {
  const SubtitlePipelineResult({
    required this.originalPath,
    required this.segments,
    this.translatedPath,
    this.dualPath,
    this.warnings = const [],
  });

  final String originalPath;
  final String? translatedPath;
  final String? dualPath;
  final List<SubtitleSegment> segments;
  final List<String> warnings;
}

/// Reads an already-exported original SRT so a failed / interrupted translation
/// can be retried without running Whisper again. Returns null when the file is
/// missing, unreadable or empty.
Future<SubtitleRecognitionResult?> loadRecognizedSubtitle(
  String originalPath, {
  SubtitleOptimizationProfile? profile,
}) async {
  try {
    final file = File(originalPath);
    if (!await file.exists()) return null;
    final cues = parseSrt(await file.readAsString());
    if (cues.isEmpty) return null;
    final segments = filterSubtitleSegments([
      for (final cue in cues)
        SubtitleSegment(startMs: cue.startMs, endMs: cue.endMs, text: cue.text),
    ], profile: profile);
    if (segments.isEmpty) return null;
    return SubtitleRecognitionResult(
      originalPath: file.path,
      segments: segments,
    );
  } catch (_) {
    return null;
  }
}

String _shortPromptError(Object exception) {
  final text = exception
      .toString()
      .replaceFirst('FormatException: ', '')
      .trim();
  return text.length > 120 ? '${text.substring(0, 120)}…' : text;
}

/// Subtitle pipeline split into two independently runnable stages so the task
/// queue can stagger work:
///
/// 1. [recognize]: ffmpeg extraction → ASR → original SRT export;
/// 2. [translateAndExport]: optional translation → translated / bilingual SRT.
///
/// [run] keeps the original single-task sequence for callers that want a
/// complete pipeline in one call.
class SubtitlePipeline {
  SubtitlePipeline({
    this.ffmpegPath = '',
    this.asr,
    this.translator,
    this.targetLanguage = '',
    this.useTranslation = false,
    this.profile,
    this.promptOptimizer,
    this.promptStagesEnabled = true,
    this.audioEnhanceMode = SubtitleAudioEnhanceMode.off,
  });

  final String ffmpegPath;
  final AsrProvider? asr;
  final TranslationProvider? translator;
  final String targetLanguage;
  final bool useTranslation;
  final SubtitleOptimizationProfile? profile;
  final SubtitlePromptOptimizer? promptOptimizer;

  /// When false, configured prompt stages are skipped silently (used when the
  /// user disables local prompt optimization for speed; cloud tasks keep true).
  final bool promptStagesEnabled;
  final SubtitleAudioEnhanceMode audioEnhanceMode;

  /// Extracts 16 kHz mono audio, transcribes it and writes the original SRT.
  /// The temporary WAV is deleted before returning; the original SRT is kept so
  /// translation can retry without re-recognizing.
  Future<SubtitleRecognitionResult> recognize(
    String videoPath, {
    void Function(SubtitleStage stage, double progress)? onStage,
  }) async {
    final recognizer = asr;
    if (recognizer == null) {
      throw StateError('字幕识别失败：缺少语音识别提供方。');
    }
    if (!await File(videoPath).exists()) {
      throw const FormatException('找不到视频文件。');
    }
    if (ffmpegPath.isEmpty || !await File(ffmpegPath).exists()) {
      throw const FormatException('未找到 ffmpeg，请先安装到应用 tools 目录。');
    }
    final work = await Directory.systemTemp.createTemp('lumareel_sub_');
    // Local Whisper reads WAV; cloud transcription endpoints get a compact MP3
    // so a normal episode stays well below the 25 MB upload limit.
    final cloudAudio = !recognizer.isLocal;
    final audio = p.join(work.path, cloudAudio ? 'audio.mp3' : 'audio.wav');
    try {
      onStage?.call(SubtitleStage.extracting, 0.06);
      final audioFilter = subtitleAudioFilterChain(audioEnhanceMode);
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
        if (audioFilter.isNotEmpty) ...['-af', audioFilter],
        '-c:a',
        cloudAudio ? 'libmp3lame' : 'pcm_s16le',
        if (cloudAudio) ...['-b:a', '32k'],
        audio,
      ]);
      if (extract.exitCode != 0 || !await File(audio).exists()) {
        throw FormatException('抽音失败：${(extract.stderr as String).trim()}');
      }

      onStage?.call(SubtitleStage.transcribing, 0.22);
      final rawSegments = await recognizer.transcribe(audio);
      if (rawSegments.isEmpty) throw const FormatException('没有识别到语音内容。');
      var segments = filterSubtitleSegments(rawSegments, profile: profile);
      if (segments.isEmpty) {
        throw const FormatException('没有识别到有效语音内容（环境音与标记已过滤）。');
      }
      final warnings = <String>[];
      final recognizePrompt = profile?.recognizeUserPrompt.trim() ?? '';
      if (promptStagesEnabled && recognizePrompt.isNotEmpty) {
        final optimizer = promptOptimizer;
        if (optimizer == null) {
          warnings.add('未找到可用的提示词模型，识别后校对已跳过。');
        } else {
          onStage?.call(SubtitleStage.optimizing, 0.36);
          try {
            final result = await optimizer.optimizeLines(
              stage: SubtitlePromptStage.recognize,
              texts: segments.map((segment) => segment.text).toList(),
              targetLanguage: '',
              userPrompt: recognizePrompt,
              sceneContext: profile?.description ?? '',
              terms: profile?.termRemaps ?? const [],
            );
            final revised = <SubtitleSegment>[];
            for (var i = 0; i < segments.length; i++) {
              final original = segments[i];
              final candidate = i < result.lines.length
                  ? result.lines[i]
                  : original.text;
              var text = cleanSubtitleText(candidate, profile: profile);
              if (text.isEmpty) text = original.text;
              revised.add(
                SubtitleSegment(
                  startMs: original.startMs,
                  endMs: original.endMs,
                  text: text,
                ),
              );
            }
            segments = revised;
            if (result.fallbackCount > 0) {
              warnings.add('识别后校对有 ${result.fallbackCount} 行未通过校验，已保留规则清理结果。');
            }
          } catch (exception) {
            warnings.add(
              '识别后提示词校对失败，已保留规则清理结果：${_shortPromptError(exception)}',
            );
          }
        }
      }

      final base = p.withoutExtension(videoPath);
      final originalPath = '$base.lumareel.srt';
      await File(originalPath).writeAsString(formatSrt(segments));
      return SubtitleRecognitionResult(
        originalPath: originalPath,
        segments: segments,
        warnings: warnings,
      );
    } finally {
      try {
        await work.delete(recursive: true);
      } catch (_) {}
    }
  }

  /// Translates the recognized segments (when requested) and exports the
  /// translated / bilingual SRT files. The original SRT from [recognition] is
  /// already on disk. Emits `translating`, `exporting` and returns the result
  /// without emitting `completed`; [run] adds the final event.
  Future<SubtitlePipelineResult> translateAndExport(
    SubtitleRecognitionResult recognition,
    String videoPath, {
    void Function(SubtitleStage stage, double progress)? onStage,
  }) async {
    final activeProfile = profile;
    final segments = filterSubtitleSegments(
      recognition.segments,
      profile: activeProfile,
    );
    if (segments.isEmpty) {
      throw const FormatException('没有识别到有效语音内容（环境音与标记已过滤）。');
    }
    // Re-write the original SRT from the cleaned segments. This also upgrades
    // an old file reused by a translation retry.
    await File(recognition.originalPath).writeAsString(formatSrt(segments));
    final warnings = <String>[...recognition.warnings];
    final translationProvider = translator;
    final shouldTranslate =
        useTranslation &&
        translationProvider != null &&
        translationProvider.id != 'none';
    List<String>? translations;
    if (shouldTranslate) {
      onStage?.call(SubtitleStage.translating, 0.66);
      final originalTexts = segments.map((segment) => segment.text).toList();
      final rawTranslations = await translationProvider.translate(
        originalTexts,
        targetLanguage: targetLanguage,
        promptSuffix: subtitleTranslationGuidance(profile),
        glossary: activeProfile?.termRemaps ?? const [],
      );
      if (rawTranslations.length != originalTexts.length) {
        throw const FormatException('翻译返回的条目数量与原文不一致。');
      }
      translations = [];
      for (var i = 0; i < rawTranslations.length; i++) {
        var cleaned = cleanSubtitleText(
          rawTranslations[i],
          profile: profile,
          translated: true,
        );
        if (activeProfile != null &&
            cleaned.isNotEmpty &&
            activeProfile.termRemaps.isNotEmpty) {
          cleaned = applySubtitleTermRemaps(
            cleaned,
            segments[i].text,
            activeProfile.termRemaps,
          );
        }
        translations.add(cleaned.isEmpty ? segments[i].text : cleaned);
      }
    }

    final postPrompt = promptStagesEnabled
        ? (activeProfile?.postTranslateUserPrompt.trim() ?? '')
        : '';
    if (translations != null && postPrompt.isNotEmpty) {
      final optimizer = promptOptimizer;
      if (optimizer == null) {
        warnings.add('未找到可用的提示词模型，译后润色已跳过。');
      } else {
        onStage?.call(SubtitleStage.optimizing, 0.82);
        final beforePrompt = List<String>.from(translations);
        try {
          final result = await optimizer.optimizeLines(
            stage: SubtitlePromptStage.postTranslate,
            texts: beforePrompt,
            sources: segments.map((segment) => segment.text).toList(),
            targetLanguage: targetLanguage,
            userPrompt: postPrompt,
            sceneContext: activeProfile?.description ?? '',
            terms: activeProfile?.termRemaps ?? const [],
          );
          var fallbackCount = result.fallbackCount;
          final polished = <String>[];
          for (var i = 0; i < beforePrompt.length; i++) {
            final candidate = i < result.lines.length
                ? result.lines[i]
                : beforePrompt[i];
            var text = cleanSubtitleText(
              candidate,
              profile: activeProfile,
              translated: true,
            );
            if (text.isNotEmpty &&
                activeProfile != null &&
                activeProfile.termRemaps.isNotEmpty) {
              text = applySubtitleTermRemaps(
                text,
                segments[i].text,
                activeProfile.termRemaps,
              );
            }
            if (text.isEmpty) {
              text = beforePrompt[i];
              fallbackCount++;
            }
            polished.add(text);
          }
          translations = polished;
          if (fallbackCount > 0) {
            warnings.add('译后润色有 $fallbackCount 行未通过校验，已保留润色前译文。');
          }
        } catch (exception) {
          warnings.add('译后提示词润色失败，已保留润色前译文：${_shortPromptError(exception)}');
        }
      }
    }

    onStage?.call(SubtitleStage.exporting, 0.9);
    String? translatedPath;
    String? dualPath;
    if (translations != null) {
      final base = p.withoutExtension(videoPath);
      final tag = languageTag(targetLanguage);
      translatedPath = '$base.lumareel.$tag.srt';
      final translatedSegments = <SubtitleSegment>[];
      final dualSegments = <SubtitleSegment>[];
      for (var i = 0; i < segments.length; i++) {
        final segment = segments[i];
        translatedSegments.add(
          SubtitleSegment(
            startMs: segment.startMs,
            endMs: segment.endMs,
            text: translations[i],
          ),
        );
        dualSegments.add(
          SubtitleSegment(
            startMs: segment.startMs,
            endMs: segment.endMs,
            text: '${translations[i]}\n${segment.text}',
          ),
        );
      }
      await File(translatedPath).writeAsString(formatSrt(translatedSegments));
      dualPath = '$base.lumareel.dual.srt';
      await File(dualPath).writeAsString(formatSrt(dualSegments));
    }
    return SubtitlePipelineResult(
      originalPath: recognition.originalPath,
      translatedPath: translatedPath,
      dualPath: dualPath,
      segments: segments,
      warnings: warnings,
    );
  }

  /// Full single-task sequence: recognition followed by translation/export.
  Future<SubtitlePipelineResult> run(
    String videoPath, {
    void Function(SubtitleStage stage, double progress)? onStage,
  }) async {
    final recognition = await recognize(videoPath, onStage: onStage);
    final result = await translateAndExport(
      recognition,
      videoPath,
      onStage: onStage,
    );
    onStage?.call(SubtitleStage.completed, 1.0);
    return result;
  }
}
