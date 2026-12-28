import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'ytdlp_service.dart';

/// Local llama.cpp runtime + translation GGUF discovered on this machine.
class LocalTranslationAssets {
  const LocalTranslationAssets({
    required this.serverExe,
    required this.modelPath,
    required this.sourceLabel,
  });

  final String serverExe;
  final String modelPath;
  final String sourceLabel;

  String get modelLabel => p.basename(modelPath);
  bool get isTranslateGemma =>
      modelLabel.toLowerCase().contains('translategemma');
  bool get isMurasaki => modelLabel.toLowerCase().contains('murasaki');
}

/// Finds a llama-server executable and a translation GGUF without downloading
/// anything. Priority: explicit env overrides, Lumareel tools, then local
/// Transub Player/Transub runtime folders. The public tree never bundles models.
Future<LocalTranslationAssets?> discoverLocalTranslationAssets() async {
  final envExe = (Platform.environment['LUMAREEL_LLAMA_SERVER'] ?? '').trim();
  final envModel = (Platform.environment['LUMAREEL_LLAMA_MODEL'] ?? '').trim();
  String? exe;
  String? model;
  if (envExe.isNotEmpty && await File(envExe).exists()) exe = envExe;
  if (envModel.isNotEmpty && await File(envModel).exists()) model = envModel;

  final installRootEnv =
      (Platform.environment['LUMAREEL_LOCAL_LLM_INSTALL_ROOT'] ?? '').trim();
  if (installRootEnv.isNotEmpty) {
    exe ??= await _firstExisting([
      p.join(installRootEnv, 'runtime', 'llama-server.exe'),
      p.join(installRootEnv, 'runtime', 'llama-server'),
    ]);
    model ??= await _pickTranslationModel([
      Directory(p.join(installRootEnv, 'models')),
    ]);
    if (exe != null && model != null) {
      return LocalTranslationAssets(
        serverExe: exe,
        modelPath: model,
        sourceLabel: 'Lumareel 本地翻译安装',
      );
    }
  }

  // Test-only switch used by installer/UI smokes to simulate a clean machine
  // without an existing Transub Player or Lumareel tools installation.
  if ((Platform.environment['LUMAREEL_LOCAL_LLM_IGNORE_EXTERNAL'] ?? '') ==
      '1') {
    return null;
  }

  final tools = await YtDlpService.appToolsDirectory();
  exe ??= await _firstExisting([
    p.join(tools.path, 'llama-server.exe'),
    p.join(tools.path, 'llama-server'),
    p.join(tools.path, 'local-translate', 'runtime', 'llama-server.exe'),
    p.join(tools.path, 'local-translate', 'runtime', 'llama-server'),
  ]);
  model ??= await _pickTranslationModel([
    Directory(p.join(tools.path, 'local-translate', 'models')),
    Directory(p.join(tools.path, 'models')),
    tools,
  ]);

  if (exe != null && model != null) {
    return LocalTranslationAssets(
      serverExe: exe,
      modelPath: model,
      sourceLabel: 'Lumareel tools',
    );
  }

  final roots = <String>[];
  final localAppData = (Platform.environment['LOCALAPPDATA'] ?? '').trim();
  if (localAppData.isNotEmpty) {
    final programs = p.join(localAppData, 'Programs');
    roots.addAll([
      p.join(programs, 'Transub Player', 'data', 'advanced-llm'),
      p.join(localAppData, 'Transub Player', 'data', 'advanced-llm'),
      p.join(programs, 'Transub Player', 'advanced-llm'),
      p.join(programs, 'Transub', 'advanced-llm'),
      p.join(localAppData, 'Transub', 'advanced-llm'),
    ]);
  }
  for (final root in roots) {
    if (!await Directory(root).exists()) continue;
    exe ??= await _firstExisting([
      p.join(root, 'runtime', 'llama-server.exe'),
      p.join(root, 'runtime', 'llama-server'),
    ]);
    model ??= await _pickTranslationModel([Directory(p.join(root, 'models'))]);
    if (exe != null && model != null) {
      return LocalTranslationAssets(
        serverExe: exe,
        modelPath: model,
        sourceLabel: '本机 Transub Player 运行时',
      );
    }
  }
  return null;
}

Future<String?> _firstExisting(List<String> candidates) async {
  for (final path in candidates) {
    if (await File(path).exists()) return path;
  }
  return null;
}

Future<String?> _pickTranslationModel(List<Directory> dirs) async {
  final candidates = <File>[];
  final allowSmall =
      (Platform.environment['LUMAREEL_LOCAL_LLM_ALLOW_SMALL'] ?? '') == '1';
  final minBytes = allowSmall ? 1024 : 64 * 1024 * 1024;
  for (final dir in dirs) {
    if (!await dir.exists()) continue;
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        if (!entity.path.toLowerCase().endsWith('.gguf')) continue;
        try {
          if (await entity.length() < minBytes) continue;
        } catch (_) {
          continue;
        }
        candidates.add(entity);
      }
    } catch (_) {}
  }
  if (candidates.isEmpty) return null;
  int score(File file) {
    final name = p.basename(file.path).toLowerCase();
    var value = 0;
    if (name.contains('translategemma')) value += 100;
    if (name.contains('translategemma-4b-it-q4_k_m')) value += 20;
    if (name.contains('murasaki')) value += 80;
    if (name.contains('12b') || name.contains('9b') || name.contains('27b')) {
      value -= 30;
    }
    return value;
  }

  candidates.sort((a, b) {
    final byScore = score(b).compareTo(score(a));
    if (byScore != 0) return byScore;
    try {
      return a.lengthSync().compareTo(b.lengthSync());
    } catch (_) {
      return a.path.compareTo(b.path);
    }
  });
  return candidates.first.path;
}

/// Owns a llama-server child process started on demand for subtitle
/// translation (OpenAI-compatible `/v1/chat/completions`, alias `hymt`).
/// Mirrors the local llama.cpp + GGUF approach used by Transub Player, but is
/// implemented independently for Lumareel and only reuses an already installed
/// runtime/model if present.
class LocalLlamaServer {
  Process? _process;
  StreamSubscription<String>? _stdoutSub;
  StreamSubscription<String>? _stderrSub;
  String? _baseUrl;
  String? _modelAlias;
  LocalTranslationAssets? _assets;
  Future<LocalTranslationAssets?>? _starting;
  final List<String> _stderrTail = [];

  /// Number of server slots / concurrent requests supported by the local
  /// llama-server. Default 1 preserves previous behavior; 2/4 are exposed as
  /// an opt-in setting after benchmarking.
  int parallelSlots = 1;

  LocalTranslationAssets? get assets => _assets;
  String? get baseUrl => _baseUrl;
  String? get modelAlias => _modelAlias;
  bool get isRunning => _process != null;

  Future<LocalTranslationAssets?> refreshAssets() async {
    _assets = await discoverLocalTranslationAssets();
    if (_assets == null) await stop();
    return _assets;
  }

  /// Ensures a healthy llama-server is running and returns its assets.
  Future<LocalTranslationAssets?> ensureReady() async {
    _assets ??= await discoverLocalTranslationAssets();
    if (_assets == null) return null;
    if (_process != null && _baseUrl != null) {
      if (await _healthy(_baseUrl!)) return _assets;
      await stop();
    }
    final inFlight = _starting;
    if (inFlight != null) return inFlight;
    final future = _start();
    _starting = future;
    try {
      return await future;
    } finally {
      if (identical(_starting, future)) _starting = null;
    }
  }

  Future<LocalTranslationAssets?> _start() async {
    final assets = _assets;
    if (assets == null) return null;
    var port = 0;
    ServerSocket? socket;
    try {
      socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      port = socket.port;
    } catch (_) {
      return null;
    } finally {
      await socket?.close();
    }
    for (final ngl in const [99, 40, 20, 0]) {
      await stop();
      Process? process;
      try {
        final args = buildLocalLlamaArgs(
          modelPath: assets.modelPath,
          port: port,
          ngl: ngl,
          parallelSlots: parallelSlots,
          isTranslateGemma: assets.isTranslateGemma,
          isMurasaki: assets.isMurasaki,
        );
        process = await Process.start(
          assets.serverExe,
          args,
          workingDirectory: p.dirname(assets.serverExe),
        );
        _process = process;
        _stderrTail.clear();
        var exited = false;
        unawaited(process.exitCode.then((_) => exited = true));
        _stdoutSub = process.stdout
            .transform(utf8.decoder)
            .listen((_) {}, onError: (_) {});
        _stderrSub = process.stderr.transform(utf8.decoder).listen((chunk) {
          _stderrTail.add(chunk);
          if (_stderrTail.length > 20) _stderrTail.removeAt(0);
        }, onError: (_) {});
        final base = 'http://127.0.0.1:$port';
        final deadline = DateTime.now().add(
          Duration(seconds: ngl > 0 ? 75 : 120),
        );
        while (DateTime.now().isBefore(deadline) && !exited) {
          await Future<void>.delayed(const Duration(milliseconds: 400));
          if (exited) break;
          if (await _healthy(base)) {
            _baseUrl = base;
            _modelAlias = 'hymt';
            return assets;
          }
        }
      } catch (_) {
        // Try the next ngl value.
      }
      await stop();
      process = null;
    }
    return null;
  }

  Future<bool> _healthy(String base) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final request = await client
          .getUrl(Uri.parse('$base/v1/models'))
          .timeout(const Duration(seconds: 2));
      final response = await request.close().timeout(
        const Duration(seconds: 3),
      );
      final body = await utf8.decoder.bind(response).join();
      return response.statusCode >= 200 &&
          response.statusCode < 300 &&
          body.contains('"data"');
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  String get lastError => _stderrTail.join().trim();

  Future<void> stop() async {
    final process = _process;
    _process = null;
    await _stdoutSub?.cancel();
    await _stderrSub?.cancel();
    _stdoutSub = null;
    _stderrSub = null;
    if (process != null) {
      try {
        process.kill();
      } catch (_) {}
    }
    _baseUrl = null;
    _modelAlias = null;
  }
}

/// Builds llama-server arguments for local translation. Parallel slots are
/// opt-in (2/4) and require a llama.cpp build that supports `-np` and
/// `--cont-batching` (current llama.cpp/Transub runtimes do). The context is
/// sized per slot so a concurrent batch keeps the same usable context.
List<String> buildLocalLlamaArgs({
  required String modelPath,
  required int port,
  required int ngl,
  int parallelSlots = 1,
  bool isTranslateGemma = false,
  bool isMurasaki = false,
}) {
  final slots = parallelSlots.clamp(1, 4);
  final contextSize = slots > 1 ? 4096 * slots : 4096;
  final args = <String>[
    '-m',
    modelPath,
    '--host',
    '127.0.0.1',
    '--port',
    '$port',
    '-c',
    '$contextSize',
    '-ngl',
    '$ngl',
    if (slots > 1) ...['-np', '$slots', '--cont-batching'],
    '-a',
    'hymt',
  ];
  if (isTranslateGemma) {
    args.addAll(['--no-jinja', '--chat-template', 'gemma']);
  } else if (isMurasaki) {
    args.addAll(['--no-jinja', '--chat-template', 'chatml']);
  }
  return args;
}
