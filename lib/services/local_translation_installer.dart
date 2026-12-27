import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'local_translation.dart';
import 'ytdlp_service.dart';

const String defaultLocalTranslationRuntimeUrl =
    'https://github.com/ggml-org/llama.cpp/releases/download/b12921/llama-b12921-bin-win-vulkan-x64.zip';
const String defaultLocalTranslationModelUrl =
    'https://huggingface.co/bullerwins/translategemma-4b-it-GGUF/resolve/main/translategemma-4b-it-Q4_K_M.gguf';
const String localTranslationModelFileName =
    'translategemma-4b-it-Q4_K_M.gguf';
const int _minModelBytes = 1700 * 1024 * 1024;
const int _minRuntimeZipBytes = 10 * 1024 * 1024;

class LocalTranslationInstallCanceled implements Exception {
  const LocalTranslationInstallCanceled();
}

class LocalTranslationInstallException implements Exception {
  const LocalTranslationInstallException(this.message);
  final String message;

  @override
  String toString() => message;
}

bool _allowSmallTestDownloads() =>
    (Platform.environment['LUMAREEL_LOCAL_LLM_ALLOW_SMALL'] ?? '') == '1';

/// Optional one-click install location. Defaults to
/// `<Lumareel tools>/local-translate/` so llama.cpp's `ggml*.dll` files never
/// overwrite Whisper's DLLs. `LUMAREEL_LOCAL_LLM_INSTALL_ROOT` overrides it
/// (useful for tests / portable layouts).
Future<Directory> localTranslationInstallRoot() async {
  final override =
      (Platform.environment['LUMAREEL_LOCAL_LLM_INSTALL_ROOT'] ?? '').trim();
  if (override.isNotEmpty) return Directory(override);
  final tools = await YtDlpService.appToolsDirectory();
  return Directory(p.join(tools.path, 'local-translate'));
}

/// Downloads llama-server and TranslateGemma 4B into [localTranslationInstallRoot]
/// when the user explicitly clicks the one-click install action. Existing files
/// are reused. No model/runtime is bundled with the app.
Future<LocalTranslationAssets> installLocalTranslationBundle({
  required void Function(String stage, double? progress) onProgress,
  required bool Function() isCancelled,
  Directory? installRoot,
}) async {
  if (!Platform.isWindows) {
    throw const LocalTranslationInstallException(
      '一键安装目前只支持 Windows（需要 Windows 版 llama-server 与 Vulkan 运行时）；其他系统可手动启动 llama-server 并设置环境变量。',
    );
  }
  final root = installRoot ?? await localTranslationInstallRoot();
  await root.create(recursive: true);
  final runtimeDir = Directory(p.join(root.path, 'runtime'));
  final modelsDir = Directory(p.join(root.path, 'models'));
  await modelsDir.create(recursive: true);
  final serverExe = File(p.join(runtimeDir.path, 'llama-server.exe'));
  final modelFile = File(p.join(modelsDir.path, localTranslationModelFileName));
  final allowSmall = _allowSmallTestDownloads();
  final env = Platform.environment;
  final runtimeUrl = (env['LUMAREEL_LOCAL_LLM_RUNTIME_URL'] ?? '').trim();
  final modelUrlOverride = (env['LUMAREEL_LOCAL_LLM_MODEL_URL'] ?? '').trim();

  Future<void> ensureRuntime() async {
    if (await serverExe.exists()) return;
    final zipFile = File(p.join(root.path, 'llama-server-vulkan.zip'));
    onProgress('正在下载 llama-server 运行时（约 50 MB）…', 0);
    await _downloadFile(
      url: runtimeUrl.isEmpty ? defaultLocalTranslationRuntimeUrl : runtimeUrl,
      dest: zipFile,
      stage: '正在下载 llama-server 运行时（约 50 MB）…',
      minBytes: _minRuntimeZipBytes,
      allowSmall: allowSmall,
      onProgress: onProgress,
      isCancelled: isCancelled,
    );
    onProgress('正在解压 llama-server 运行时…', null);
    final extract = Directory(p.join(root.path, 'runtime-extract'));
    if (await extract.exists()) await extract.delete(recursive: true);
    await extract.create(recursive: true);
    try {
      final result = await Process.run(
        'tar.exe',
        ['-xf', zipFile.path, '-C', extract.path],
      ).timeout(const Duration(minutes: 3));
      if (result.exitCode != 0) {
        throw LocalTranslationInstallException(
          '解压 llama-server 失败：${(result.stderr as String).trim()}',
        );
      }
      File? found;
      await for (final entity in extract.list(recursive: true, followLinks: false)) {
        if (entity is File && p.basename(entity.path) == 'llama-server.exe') {
          found = entity;
          break;
        }
      }
      if (found == null) {
        throw const LocalTranslationInstallException(
          '下载的运行时中没有找到 llama-server.exe。',
        );
      }
      if (await runtimeDir.exists()) await runtimeDir.delete(recursive: true);
      await runtimeDir.create(recursive: true);
      final exeDir = Directory(p.dirname(found.path));
      await for (final entity in exeDir.list(followLinks: false)) {
        if (entity is! File) continue;
        await entity.copy(p.join(runtimeDir.path, p.basename(entity.path)));
      }
    } finally {
      try {
        await extract.delete(recursive: true);
      } catch (_) {}
      try {
        await zipFile.delete();
      } catch (_) {}
    }
    if (!await serverExe.exists()) {
      throw const LocalTranslationInstallException('llama-server.exe 安装失败。');
    }
  }

  Future<void> ensureModel() async {
    if (await modelFile.exists()) {
      final length = await modelFile.length();
      if (allowSmall || length >= _minModelBytes) return;
    }
    final defaultUrl = defaultLocalTranslationModelUrl;
    final candidates = <String>[
      if (modelUrlOverride.isNotEmpty) modelUrlOverride,
      if (modelUrlOverride.isEmpty) defaultUrl,
      if (modelUrlOverride.isEmpty)
        defaultUrl.replaceFirst(
          'https://huggingface.co/',
          'https://hf-mirror.com/',
        ),
    ];
    Object? lastError;
    for (final url in candidates) {
      try {
        await _downloadFile(
          url: url,
          dest: modelFile,
          stage: '正在下载 TranslateGemma 4B 翻译模型（约 2.5 GB）…',
          minBytes: _minModelBytes,
          allowSmall: allowSmall,
          onProgress: onProgress,
          isCancelled: isCancelled,
        );
        return;
      } on LocalTranslationInstallCanceled {
        rethrow;
      } catch (error) {
        lastError = error;
        if (isCancelled()) throw const LocalTranslationInstallCanceled();
      }
    }
    throw LocalTranslationInstallException(
      '翻译模型下载失败：${lastError ?? '未知错误'}。可稍后重试，或把已有的翻译 GGUF 放入 tools/local-translate/models/。',
    );
  }

  await ensureRuntime();
  await ensureModel();
  onProgress('本地翻译安装完成，正在重新检测…', 1);
  return LocalTranslationAssets(
    serverExe: serverExe.path,
    modelPath: modelFile.path,
    sourceLabel: 'Lumareel 本地翻译安装',
  );
}

Future<void> _downloadFile({
  required String url,
  required File dest,
  required String stage,
  required int minBytes,
  required bool allowSmall,
  required void Function(String stage, double? progress) onProgress,
  required bool Function() isCancelled,
}) async {
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
    throw const LocalTranslationInstallException('下载地址无效。');
  }
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 30)
    ..idleTimeout = const Duration(seconds: 30);
  IOSink? sink;
  File? partial;
  try {
    final request = await client
        .getUrl(uri)
        .timeout(const Duration(seconds: 30));
    request.headers.set(HttpHeaders.userAgentHeader, 'Lumareel/0.37.7');
    final response = await request.close().timeout(
      const Duration(seconds: 60),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw LocalTranslationInstallException(
        '下载失败（HTTP ${response.statusCode}）：$url',
      );
    }
    final total = response.contentLength > 0 ? response.contentLength : null;
    await dest.parent.create(recursive: true);
    partial = File('${dest.path}.partial');
    if (await partial.exists()) await partial.delete();
    sink = partial.openWrite();
    var received = 0;
    await for (final chunk in response) {
        if (isCancelled()) throw const LocalTranslationInstallCanceled();
      sink.add(chunk);
      received += chunk.length;
      if (total != null) {
        onProgress(
          stage,
          (received / total).clamp(0.0, 1.0).toDouble(),
        );
      }
    }
    await sink.close();
    sink = null;
    if (!allowSmall && received < minBytes) {
      throw LocalTranslationInstallException(
        '下载文件不完整（$received 字节），请检查网络后重试。',
      );
    }
    if (await dest.exists()) await dest.delete();
    await partial.rename(dest.path);
    partial = null;
  } on LocalTranslationInstallCanceled {
    rethrow;
  } on LocalTranslationInstallException {
    rethrow;
  } on TimeoutException {
    throw const LocalTranslationInstallException('下载超时，请检查网络后重试。');
  } catch (exception) {
    throw LocalTranslationInstallException('下载失败：$exception');
  } finally {
    try {
      await sink?.close();
    } catch (_) {}
    client.close(force: true);
    if (partial != null) {
      try {
        if (await partial.exists()) await partial.delete();
      } catch (_) {}
    }
  }
}
