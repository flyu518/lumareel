import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:path/path.dart' as p;

import 'subtitle_formatter.dart';
import 'subtitle_filter.dart';
import 'subtitle_parser.dart';
import 'subtitle_prompt_optimizer.dart';
import 'ytdlp_service.dart';

export 'subtitle_prompt_optimizer.dart'
    show
        SubtitlePromptStage,
        SubtitlePromptOptimizationResult,
        SubtitlePromptOptimizer,
        buildSubtitleOptimizerSystemPrompt,
        buildSubtitleOptimizerUserPrompt,
        cleanTranslationContent,
        parseTranslatedBatch,
        cleanSingleTranslation;

abstract class AsrProvider {
  String get id;
  String get displayName;
  bool get isLocal;
  Future<bool> isAvailable();
  Future<List<SubtitleSegment>> transcribe(String audioPath);
}

abstract class TranslationProvider {
  String get id;
  String get displayName;
  bool get isLocal;
  bool get isAvailable;
  Future<List<String>> translate(
    List<String> texts, {
    required String targetLanguage,
    String? promptSuffix,
  });
}

/// Local whisper.cpp adapter. Looks for whisper-cli.exe / main.exe and a
/// ggml-*.bin model in the Lumareel tools directory.
class WhisperCppAsrProvider implements AsrProvider {
  WhisperCppAsrProvider({required this.executable, required this.modelPath});

  @override
  String get id => 'whisper.cpp';
  @override
  String get displayName => '本地 Whisper（whisper.cpp）';
  @override
  bool get isLocal => true;

  final String executable;
  final String modelPath;

  static Future<WhisperCppAsrProvider?> discover() async {
    String? exe;
    String? model;
    final envExe = Platform.environment['LUMAREEL_WHISPER'];
    final envModel = Platform.environment['LUMAREEL_WHISPER_MODEL'];
    if (envExe != null &&
        envModel != null &&
        await File(envExe).exists() &&
        await File(envModel).exists()) {
      return WhisperCppAsrProvider(executable: envExe, modelPath: envModel);
    }
    final tools = await YtDlpService.appToolsDirectory();
    const exeNames = [
      'whisper-cli.exe',
      'whisper.exe',
      'main.exe',
      'whisper-cli',
      'whisper',
      'main',
    ];
    for (final name in exeNames) {
      final candidate = p.join(tools.path, name);
      if (await File(candidate).exists()) {
        exe = candidate;
        break;
      }
    }
    final modelCandidates = <String>[];
    for (final dir in [tools, Directory(p.join(tools.path, 'models'))]) {
      if (!await dir.exists()) continue;
      for (final entity in dir.listSync()) {
        if (entity is File &&
            p.basename(entity.path).startsWith('ggml-') &&
            entity.path.endsWith('.bin')) {
          modelCandidates.add(entity.path);
        }
      }
    }
    if (exe == null || modelCandidates.isEmpty) return null;
    model = modelCandidates.first;
    return WhisperCppAsrProvider(executable: exe, modelPath: model);
  }

  @override
  Future<bool> isAvailable() async =>
      await File(executable).exists() && await File(modelPath).exists();

  @override
  Future<List<SubtitleSegment>> transcribe(String audioPath) async {
    if (!await isAvailable()) {
      throw const FormatException('未找到 whisper.cpp 或模型文件。');
    }
    final tempDir = await Directory.systemTemp.createTemp('lumareel_whisper_');
    final outBase = p.join(tempDir.path, 'out');
    try {
      final result = await Process.run(
        executable,
        [
          '-m',
          modelPath,
          '-f',
          audioPath,
          '-l',
          'auto',
          '-osrt',
          '-of',
          outBase,
          '-np',
        ],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      ).timeout(const Duration(minutes: 10));
      if (result.exitCode != 0) {
        throw FormatException(
          'Whisper 识别失败：${(result.stderr as String).trim()}',
        );
      }
      final srt = File('$outBase.srt');
      if (!await srt.exists()) throw const FormatException('Whisper 没有生成字幕文件。');
      final cues = parseSrt(await srt.readAsString());
      if (cues.isEmpty) throw const FormatException('Whisper 没有识别到语音内容。');
      return cues
          .map(
            (cue) => SubtitleSegment(
              startMs: cue.startMs,
              endMs: cue.endMs,
              text: cue.text,
            ),
          )
          .toList();
    } finally {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    }
  }
}

/// Cloud speech recognition through an OpenAI-compatible
/// `POST {baseUrl}/audio/transcriptions` endpoint. The subtitle pipeline hands
/// this provider a compressed MP3; local Whisper still receives WAV.
class OpenAiCompatibleAsrProvider implements AsrProvider {
  OpenAiCompatibleAsrProvider({
    required this.apiKey,
    required this.baseUrl,
    required this.model,
  });

  @override
  String get id => 'openai-asr';
  @override
  String get displayName => '云端 ASR（OpenAI 兼容）';
  @override
  bool get isLocal => false;

  final String apiKey;
  final String baseUrl;
  final String model;

  @override
  Future<bool> isAvailable() async =>
      apiKey.trim().isNotEmpty && model.trim().isNotEmpty;

  @override
  Future<List<SubtitleSegment>> transcribe(String audioPath) async {
    if (!await isAvailable()) {
      throw const FormatException(
        '云端识别未配置 API Key 或 ASR 模型。请在 设置 → 云端翻译 中填写并保存。',
      );
    }
    final audio = File(audioPath);
    if (!await audio.exists()) {
      throw const FormatException('找不到待识别的音频文件。');
    }
    final bytes = await audio.readAsBytes();
    if (bytes.length > 25 * 1024 * 1024) {
      throw const FormatException('音频超过云端转写接口的 25 MB 限制；请缩短视频，或改用本地 Whisper。');
    }
    final endpoint = Uri.parse(
      '${normalizeOpenAiBaseUrl(baseUrl)}/audio/transcriptions',
    );
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final first = await _postTranscription(
        client,
        endpoint,
        audio,
        bytes,
        responseFormat: 'verbose_json',
      );
      List<SubtitleSegment>? segments;
      if (first.ok) segments = _parseCloudAsrBody(first.body);
      if (segments == null) {
        final retryable =
            first.ok ||
            first.status == 400 ||
            first.status == 415 ||
            first.status == 422;
        if (!retryable) {
          throw FormatException(
            '云端识别失败（${first.status}）：${_asrSnippet(first.body)}',
          );
        }
        final second = await _postTranscription(
          client,
          endpoint,
          audio,
          bytes,
          responseFormat: 'srt',
        );
        if (second.ok) segments = _parseCloudAsrBody(second.body);
        if (segments == null) {
          if (first.ok && second.ok) {
            throw const FormatException(
              '云端识别返回内容缺少分段时间戳；请使用支持 verbose_json / srt 的转写模型（如 whisper-1 / whisper-large-v3）。',
            );
          }
          final failure = second.ok ? first : second;
          throw FormatException(
            '云端识别失败（${failure.status}）：${_asrSnippet(failure.body)}',
          );
        }
      }
      if (segments.isEmpty) {
        throw const FormatException('云端识别没有返回有效字幕分段。');
      }
      segments.sort((a, b) => a.startMs.compareTo(b.startMs));
      return segments;
    } on FormatException {
      rethrow;
    } catch (exception) {
      throw FormatException('云端识别请求失败：$exception');
    } finally {
      client.close(force: true);
    }
  }

  Future<_CloudAsrResponse> _postTranscription(
    HttpClient client,
    Uri endpoint,
    File audio,
    List<int> bytes, {
    required String responseFormat,
  }) async {
    final boundary = '----LumareelAsr${DateTime.now().microsecondsSinceEpoch}';
    final body = BytesBuilder(copy: false);
    void addField(String name, String value) {
      body.add(
        utf8.encode(
          '--$boundary\r\nContent-Disposition: form-data; name="$name"\r\n\r\n$value\r\n',
        ),
      );
    }

    addField('model', model.trim());
    addField('response_format', responseFormat);
    final extension = p.extension(audio.path).toLowerCase();
    final mime = extension == '.mp3' ? 'audio/mpeg' : 'audio/wav';
    body.add(
      utf8.encode(
        '--$boundary\r\nContent-Disposition: form-data; name="file"; filename="${p.basename(audio.path)}"\r\nContent-Type: $mime\r\n\r\n',
      ),
    );
    body.add(bytes);
    body.add(utf8.encode('\r\n--$boundary--\r\n'));
    final payload = body.takeBytes();
    final request = await client
        .postUrl(endpoint)
        .timeout(const Duration(seconds: 20));
    request.headers.set(
      HttpHeaders.contentTypeHeader,
      'multipart/form-data; boundary=$boundary',
    );
    request.headers.set(
      HttpHeaders.acceptHeader,
      'application/json, text/plain, */*',
    );
    if (apiKey.trim().isNotEmpty) {
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer ${apiKey.trim()}',
      );
    }
    request.contentLength = payload.length;
    request.add(payload);
    final response = await request.close().timeout(
      const Duration(seconds: 300),
    );
    final bodyText = await utf8.decoder
        .bind(response)
        .join()
        .timeout(const Duration(seconds: 300));
    return _CloudAsrResponse(status: response.statusCode, body: bodyText);
  }
}

class _CloudAsrResponse {
  const _CloudAsrResponse({required this.status, required this.body});

  final int status;
  final String body;
  bool get ok => status >= 200 && status < 300;
}

String _asrSnippet(String body) {
  final text = body.replaceAll(RegExp(r'\s+'), ' ').trim();
  return text.length > 260 ? '${text.substring(0, 260)}…' : text;
}

List<SubtitleSegment>? _parseCloudAsrBody(String body) {
  final text = body.trim();
  if (text.isEmpty) return null;
  if (text.contains('-->')) {
    final cues = parseSrt(text);
    if (cues.isNotEmpty) {
      return [
        for (final cue in cues)
          SubtitleSegment(
            startMs: cue.startMs,
            endMs: cue.endMs,
            text: cue.text,
          ),
      ];
    }
  }
  dynamic decoded;
  try {
    decoded = jsonDecode(text);
  } catch (_) {
    return null;
  }
  List<SubtitleSegment>? fromList(dynamic value) {
    if (value is! List) return null;
    final segments = <SubtitleSegment>[];
    for (final entry in value) {
      if (entry is! Map) continue;
      final segmentText = (entry['text']?.toString() ?? '').trim();
      if (segmentText.isEmpty) continue;
      final start = _cloudSecondsToMs(entry['start']);
      final end = _cloudSecondsToMs(entry['end']);
      if (start == null || end == null || end <= start) continue;
      segments.add(
        SubtitleSegment(startMs: start, endMs: end, text: segmentText),
      );
    }
    return segments.isEmpty ? null : segments;
  }

  List<SubtitleSegment>? fromMap(dynamic value) {
    if (value is! Map) return null;
    final direct = fromList(value['segments']);
    if (direct != null) return direct;
    for (final key in ['data', 'result', 'transcription']) {
      final nested = fromMap(value[key]);
      if (nested != null) return nested;
    }
    return null;
  }

  return fromMap(decoded);
}

int? _cloudSecondsToMs(dynamic value) {
  double? seconds;
  if (value is num) {
    seconds = value.toDouble();
  } else if (value is String) {
    seconds = double.tryParse(value.trim());
  }
  if (seconds == null || !seconds.isFinite || seconds < 0) return null;
  return (seconds * 1000).round();
}

/// Leaves the transcript unchanged. Used for "仅识别原文".
class NoTranslationProvider implements TranslationProvider {
  @override
  String get id => 'none';
  @override
  String get displayName => '仅识别原文';
  @override
  bool get isLocal => true;
  @override
  bool get isAvailable => true;
  @override
  Future<List<String>> translate(
    List<String> texts, {
    required String targetLanguage,
    String? promptSuffix,
  }) async => texts;
}

/// Optional cloud translation through an OpenAI-compatible chat-completions
/// endpoint. Configure with LUMAREEL_OPENAI_API_KEY, LUMAREEL_OPENAI_BASE_URL and
/// LUMAREEL_OPENAI_MODEL (no key is stored in the repository).
String normalizeOpenAiBaseUrl(String? raw) {
  final value = (raw ?? '').trim();
  if (value.isEmpty) return 'https://api.openai.com/v1';
  return value.replaceAll(RegExp(r'/+$'), '');
}

String effectiveOpenAiModel(String? raw) {
  final value = (raw ?? '').trim();
  return value.isEmpty ? 'gpt-4o-mini' : value;
}

class OpenAiCompatibleTranslationProvider
    implements TranslationProvider, SubtitlePromptOptimizer {
  OpenAiCompatibleTranslationProvider({
    required this.apiKey,
    required this.baseUrl,
    required this.model,
    this.local = false,
  });

  @override
  String get id => local ? 'local-llama-server' : 'openai-compatible';
  @override
  String get displayName => local ? '本地翻译（llama-server）' : '云端翻译（OpenAI 兼容）';
  @override
  bool get isLocal => local;
  @override
  bool get isAvailable => local
      ? baseUrl.trim().isNotEmpty && model.trim().isNotEmpty
      : apiKey.trim().isNotEmpty;

  final String apiKey;
  final String baseUrl;
  final String model;
  final bool local;

  factory OpenAiCompatibleTranslationProvider.fromEnvironment() {
    final env = Platform.environment;
    return OpenAiCompatibleTranslationProvider(
      apiKey: env['LUMAREEL_OPENAI_API_KEY'] ?? '',
      baseUrl: normalizeOpenAiBaseUrl(env['LUMAREEL_OPENAI_BASE_URL']),
      model: effectiveOpenAiModel(env['LUMAREEL_OPENAI_MODEL']),
    );
  }

  /// Sends a minimal chat completion request to verify the endpoint, API key
  /// and model. Returns a user-facing message without exposing the key.
  Future<({bool ok, String message})> testConnection() async {
    if (!isAvailable) {
      return (ok: false, message: local ? '本地翻译服务地址或模型为空' : '请先填写并保存 API Key');
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final endpoint = Uri.parse(
        '${normalizeOpenAiBaseUrl(baseUrl)}/chat/completions',
      );
      final request = await client
          .postUrl(endpoint)
          .timeout(const Duration(seconds: 12));
      request.headers.set(
        HttpHeaders.contentTypeHeader,
        'application/json; charset=utf-8',
      );
      if (apiKey.trim().isNotEmpty) {
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer ${apiKey.trim()}',
        );
      }
      request.add(
        utf8.encode(
          jsonEncode({
            'model': effectiveOpenAiModel(model),
            'messages': [
              {'role': 'user', 'content': 'ping'},
            ],
            'max_tokens': 1,
            'temperature': 0,
          }),
        ),
      );
      final response = await request.close().timeout(
        const Duration(seconds: 30),
      );
      final body = await utf8.decoder.bind(response).join();
      if (response.statusCode >= 200 && response.statusCode < 300) {
        try {
          final decoded = jsonDecode(body);
          if (decoded is Map && decoded['choices'] is List) {
            return (
              ok: true,
              message:
                  '${local ? '本地翻译服务连接成功' : '连接成功'} · HTTP ${response.statusCode} · 模型 ${local ? model : effectiveOpenAiModel(model)}',
            );
          }
        } catch (_) {}
        return (ok: false, message: '接口已响应，但返回格式不符合 OpenAI Chat Completions');
      }
      final detail = body.replaceAll(RegExp(r'\s+'), ' ').trim();
      final clipped = detail.length > 180
          ? '${detail.substring(0, 180)}…'
          : detail;
      return (
        ok: false,
        message:
            'HTTP ${response.statusCode}${clipped.isEmpty ? '' : '：$clipped'}',
      );
    } on TimeoutException {
      return (
        ok: false,
        message: local ? '连接超时，请稍后重试（本地模型首次加载可能较慢）' : '连接超时，请检查 Base URL 或网络',
      );
    } catch (exception) {
      return (ok: false, message: '连接失败：$exception');
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<List<String>> translate(
    List<String> texts, {
    required String targetLanguage,
    String? promptSuffix,
  }) async {
    if (!isAvailable) {
      throw FormatException(local ? '本地翻译服务未就绪。' : '未配置云端翻译 API 密钥。');
    }
    if (texts.isEmpty) return const [];
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final endpoint = Uri.parse(
        '${normalizeOpenAiBaseUrl(baseUrl)}/chat/completions',
      );
      // Local 4B translation models are much more reliable with small batches.
      final batchLimit = local ? 8 : 40;
      final maxChars = local ? 900 : 3600;
      final results = <String>[];
      var index = 0;
      while (index < texts.length) {
        final batch = <String>[];
        var chars = 0;
        while (index < texts.length && batch.length < batchLimit) {
          final item = texts[index];
          if (batch.isNotEmpty && chars + item.length > maxChars) break;
          batch.add(item);
          chars += item.length;
          index++;
        }
        results.addAll(
          await _translateBatch(
            client,
            endpoint,
            batch,
            targetLanguage,
            promptSuffix: promptSuffix,
          ),
        );
      }
      return results;
    } finally {
      client.close(force: true);
    }
  }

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
    if (!isAvailable) {
      throw FormatException(
        local ? '本地提示词优化服务未就绪，请检查 设置 → 本地翻译。' : '未配置云端翻译 API 密钥，无法运行提示词优化。',
      );
    }
    if (texts.isEmpty) {
      return const SubtitlePromptOptimizationResult(lines: []);
    }
    final prompt = userPrompt.trim();
    if (prompt.isEmpty) {
      return SubtitlePromptOptimizationResult(lines: List<String>.from(texts));
    }
    if (stage == SubtitlePromptStage.postTranslate &&
        sources.length != texts.length) {
      throw ArgumentError('postTranslate 需要与译文一一对应的原文。');
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final endpoint = Uri.parse(
        '${normalizeOpenAiBaseUrl(baseUrl)}/chat/completions',
      );
      // Local 4B models follow the strict schema far more reliably in tiny
      // batches; cloud models can handle more subtitle lines per call.
      final batchLimit = local
          ? (stage == SubtitlePromptStage.recognize ? 6 : 4)
          : (stage == SubtitlePromptStage.recognize ? 20 : 12);
      final maxChars = local ? 700 : 2800;
      final lines = <String>[];
      var fallbackCount = 0;
      var index = 0;
      while (index < texts.length) {
        final batchTexts = <String>[];
        final batchSources = <String>[];
        var chars = 0;
        while (index < texts.length && batchTexts.length < batchLimit) {
          final text = texts[index];
          final source = stage == SubtitlePromptStage.postTranslate
              ? sources[index]
              : '';
          final weight = text.length + source.length + 32;
          if (batchTexts.isNotEmpty && chars + weight > maxChars) break;
          batchTexts.add(text);
          if (stage == SubtitlePromptStage.postTranslate) {
            batchSources.add(source);
          }
          chars += weight;
          index++;
        }
        final result = await _optimizePromptBatch(
          client,
          endpoint,
          stage,
          batchTexts,
          batchSources,
          targetLanguage,
          prompt,
          sceneContext,
          terms,
        );
        lines.addAll(result.lines);
        fallbackCount += result.fallbackCount;
      }
      return SubtitlePromptOptimizationResult(
        lines: lines,
        fallbackCount: fallbackCount,
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<SubtitlePromptOptimizationResult> _optimizePromptBatch(
    HttpClient client,
    Uri endpoint,
    SubtitlePromptStage stage,
    List<String> texts,
    List<String> sources,
    String targetLanguage,
    String userPrompt,
    String sceneContext,
    List<SubtitleTermRemap> terms, {
    int depth = 0,
  }) async {
    if (texts.isEmpty) {
      return const SubtitlePromptOptimizationResult(lines: []);
    }
    final systemPrompt = buildSubtitleOptimizerSystemPrompt(
      stage: stage,
      lineCount: texts.length,
      targetLanguage: targetLanguage,
    );
    final userContent = buildSubtitleOptimizerUserPrompt(
      stage: stage,
      texts: texts,
      userPrompt: userPrompt,
      sceneContext: sceneContext,
      sources: sources,
      terms: terms,
    );
    final content = await _requestChatCompletion(
      client,
      endpoint,
      systemPrompt,
      userContent,
      errorLabel: local ? '本地提示词优化' : '云端提示词优化',
      responseTimeout: Duration(seconds: local ? 240 : 90),
    );
    final parsed = parseTranslatedBatch(content, texts.length);
    if (parsed != null) {
      return _sanitizePromptLines(stage, parsed, texts);
    }
    // The strict array contract failed. Split the batch and retry with smaller
    // groups; at a single line, keep the pre-prompt text instead of failing the
    // whole subtitle job.
    if (texts.length > 1 && depth < 4) {
      final mid = texts.length ~/ 2;
      final leftSources = sources.isEmpty
          ? const <String>[]
          : sources.sublist(0, mid);
      final rightSources = sources.isEmpty
          ? const <String>[]
          : sources.sublist(mid);
      final left = await _optimizePromptBatch(
        client,
        endpoint,
        stage,
        texts.sublist(0, mid),
        leftSources,
        targetLanguage,
        userPrompt,
        sceneContext,
        terms,
        depth: depth + 1,
      );
      final right = await _optimizePromptBatch(
        client,
        endpoint,
        stage,
        texts.sublist(mid),
        rightSources,
        targetLanguage,
        userPrompt,
        sceneContext,
        terms,
        depth: depth + 1,
      );
      return SubtitlePromptOptimizationResult(
        lines: [...left.lines, ...right.lines],
        fallbackCount: left.fallbackCount + right.fallbackCount,
      );
    }
    return SubtitlePromptOptimizationResult(
      lines: List<String>.from(texts),
      fallbackCount: texts.length,
    );
  }

  SubtitlePromptOptimizationResult _sanitizePromptLines(
    SubtitlePromptStage stage,
    List<String> parsed,
    List<String> originals,
  ) {
    final lines = <String>[];
    var fallbackCount = 0;
    for (var i = 0; i < originals.length; i++) {
      final original = originals[i];
      var candidate = i < parsed.length ? parsed[i].trim() : '';
      final maxLength = stage == SubtitlePromptStage.recognize
          ? original.length * 3 + 120
          : original.length * 4 + 160;
      // Reject empty or runaway rewrites; keep the pre-prompt line instead.
      if (candidate.isEmpty || candidate.length > maxLength) {
        candidate = original;
        fallbackCount++;
      }
      lines.add(candidate);
    }
    return SubtitlePromptOptimizationResult(
      lines: lines,
      fallbackCount: fallbackCount,
    );
  }

  Future<List<String>> _translateBatch(
    HttpClient client,
    Uri endpoint,
    List<String> texts,
    String targetLanguage, {
    int depth = 0,
    String? promptSuffix,
  }) async {
    if (texts.isEmpty) return const [];
    if (texts.length == 1) {
      return [
        await _translateSingleLine(
          client,
          endpoint,
          texts.first,
          targetLanguage,
          promptSuffix: promptSuffix,
        ),
      ];
    }
    final content = await _requestTranslation(
      client,
      endpoint,
      texts,
      targetLanguage,
      single: false,
      promptSuffix: promptSuffix,
    );
    final parsed = parseTranslatedBatch(content, texts.length);
    if (parsed != null) return parsed;
    // The model did not return the requested JSON-array contract. Rather than
    // failing the whole subtitle job, split the batch (and eventually fall
    // back to one plain-text request per line). This keeps order intact and
    // tolerates occasional prose/markdown/miscount responses from small local
    // translation models.
    if (depth >= 4) {
      final fallback = <String>[];
      for (final line in texts) {
        fallback.add(
          await _translateSingleLine(
            client,
            endpoint,
            line,
            targetLanguage,
            promptSuffix: promptSuffix,
          ),
        );
      }
      return fallback;
    }
    final mid = texts.length ~/ 2;
    final left = await _translateBatch(
      client,
      endpoint,
      texts.sublist(0, mid),
      targetLanguage,
      depth: depth + 1,
      promptSuffix: promptSuffix,
    );
    final right = await _translateBatch(
      client,
      endpoint,
      texts.sublist(mid),
      targetLanguage,
      depth: depth + 1,
      promptSuffix: promptSuffix,
    );
    return [...left, ...right];
  }

  Future<String> _translateSingleLine(
    HttpClient client,
    Uri endpoint,
    String text,
    String targetLanguage, {
    String? promptSuffix,
  }) async {
    if (text.trim().isEmpty) return text;
    final content = await _requestTranslation(
      client,
      endpoint,
      [text],
      targetLanguage,
      single: true,
      promptSuffix: promptSuffix,
    );
    final cleaned = cleanSingleTranslation(content);
    if (cleaned.isEmpty) {
      throw FormatException('${local ? '本地翻译' : '云端翻译'}返回了空内容。');
    }
    return cleaned;
  }

  Future<String> _requestTranslation(
    HttpClient client,
    Uri endpoint,
    List<String> texts,
    String targetLanguage, {
    required bool single,
    String? promptSuffix,
  }) async {
    final baseSystem = single
        ? 'You are a professional subtitle translator. Translate the user subtitle line into $targetLanguage. Return ONLY the translated text, with no quotes, numbering, notes or extra lines.'
        : 'You are a professional subtitle translator. Translate each of the ${texts.length} subtitle lines into $targetLanguage. The user message is a JSON array of ${texts.length} strings. Return ONLY a valid JSON array of exactly ${texts.length} translated strings in the same order. Keep each item as one string, escape quotes and line breaks correctly, and do not add numbering, explanations, notes or markdown fences.';
    final extra = (promptSuffix ?? '').trim();
    final systemPrompt = extra.isEmpty ? baseSystem : '$baseSystem\n\n$extra';
    return _requestChatCompletion(
      client,
      endpoint,
      systemPrompt,
      single ? texts.first : jsonEncode(texts),
      errorLabel: local ? '本地翻译' : '云端翻译',
      responseTimeout: Duration(seconds: local ? 240 : 90),
    );
  }

  Future<String> _requestChatCompletion(
    HttpClient client,
    Uri endpoint,
    String systemPrompt,
    String userContent, {
    required String errorLabel,
    required Duration responseTimeout,
  }) async {
    final request = await client
        .postUrl(endpoint)
        .timeout(const Duration(seconds: 20));
    request.headers.set(
      HttpHeaders.contentTypeHeader,
      'application/json; charset=utf-8',
    );
    if (apiKey.trim().isNotEmpty) {
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer ${apiKey.trim()}',
      );
    }
    final payload = {
      'model': model,
      'temperature': 0.2,
      'messages': [
        {'role': 'system', 'content': systemPrompt},
        {'role': 'user', 'content': userContent},
      ],
    };
    request.add(utf8.encode(jsonEncode(payload)));
    final response = await request.close().timeout(responseTimeout);
    final body = await utf8.decoder.bind(response).join();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw FormatException(
        '$errorLabel失败（${response.statusCode}）：${body.substring(0, body.length.clamp(0, 260))}',
      );
    }
    try {
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      final message =
          ((decoded['choices'] as List?)?.first as Map?)?['message'] as Map?;
      return message?['content']?.toString() ?? '';
    } catch (_) {
      throw FormatException(
        '$errorLabel响应无法解析（接口未返回 OpenAI Chat Completions 格式）。',
      );
    }
  }
}
