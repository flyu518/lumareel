import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'subtitle_formatter.dart';
import 'subtitle_parser.dart';
import 'ytdlp_service.dart';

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

class OpenAiCompatibleTranslationProvider implements TranslationProvider {
  OpenAiCompatibleTranslationProvider({
    required this.apiKey,
    required this.baseUrl,
    required this.model,
  });

  @override
  String get id => 'openai-compatible';
  @override
  String get displayName => '云端翻译（OpenAI 兼容）';
  @override
  bool get isLocal => false;
  @override
  bool get isAvailable => apiKey.trim().isNotEmpty;

  final String apiKey;
  final String baseUrl;
  final String model;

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
    if (!isAvailable) return (ok: false, message: '请先填写并保存 API Key');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final endpoint = Uri.parse(
        '${normalizeOpenAiBaseUrl(baseUrl)}/chat/completions',
      );
      final request = await client
          .postUrl(endpoint)
          .timeout(const Duration(seconds: 12));
      request.headers
        ..set(HttpHeaders.authorizationHeader, 'Bearer ${apiKey.trim()}')
        ..set(HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8');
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
                  '连接成功 · HTTP ${response.statusCode} · 模型 ${effectiveOpenAiModel(model)}',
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
      return (ok: false, message: '连接超时，请检查 Base URL 或网络');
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
  }) async {
    if (!isAvailable) throw const FormatException('未配置云端翻译 API 密钥。');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final endpoint = Uri.parse(
        '${normalizeOpenAiBaseUrl(baseUrl)}/chat/completions',
      );
      final request = await client
          .postUrl(endpoint)
          .timeout(const Duration(seconds: 20));
      request.headers
        ..set(HttpHeaders.authorizationHeader, 'Bearer $apiKey')
        ..set(HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8');
      final payload = {
        'model': model,
        'temperature': 0.2,
        'messages': [
          {
            'role': 'system',
            'content':
                'You translate subtitle lines into $targetLanguage. Return ONLY a JSON array of strings, one translated item per input item, preserving order and count. Do not add commentary.',
          },
          {'role': 'user', 'content': jsonEncode(texts)},
        ],
      };
      request.add(utf8.encode(jsonEncode(payload)));
      final response = await request.close().timeout(
        const Duration(seconds: 90),
      );
      final body = await utf8.decoder.bind(response).join();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw FormatException(
          '云端翻译失败（${response.statusCode}）：${body.substring(0, body.length.clamp(0, 260))}',
        );
      }
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      final content =
          (((decoded['choices'] as List?)?.first as Map?)?['message']
                  as Map?)?['content']
              ?.toString() ??
          '';
      final cleaned = content
          .replaceAll('```json', '')
          .replaceAll('```', '')
          .trim();
      final start = cleaned.indexOf('[');
      final end = cleaned.lastIndexOf(']');
      if (start >= 0 && end > start) {
        final list = jsonDecode(cleaned.substring(start, end + 1));
        if (list is List && list.length == texts.length) {
          return list.map((entry) => entry.toString().trim()).toList();
        }
      }
      throw const FormatException('云端翻译返回格式不正确。');
    } finally {
      client.close(force: true);
    }
  }
}
