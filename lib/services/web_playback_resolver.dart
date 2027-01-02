import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// A playable stream extracted from a webpage whose player yt-dlp does not
/// have an extractor for (for example a self-hosted short-drama or MacCMS
/// template).
class WebPlaybackSource {
  const WebPlaybackSource({
    required this.pageUrl,
    required this.streamUrl,
    required this.title,
    this.episode = 1,
    this.providerId,
    this.providerName,
    this.seriesTitle,
    this.episodes = const [],
  });

  final String pageUrl;
  final String streamUrl;
  final String title;
  final int episode;

  /// Provider that produced this source. Filled by the resolver orchestrator
  /// (built-in providers and rule packs leave these null themselves).
  final String? providerId;
  final String? providerName;

  /// Series name when the page carries a whole episode list.
  final String? seriesTitle;

  /// Episodes discovered on the page, sorted by number. Empty when the page
  /// does not expose an episode list.
  final List<WebPlaybackEpisode> episodes;
}

class WebPlaybackEpisode {
  const WebPlaybackEpisode({
    required this.number,
    required this.label,
    required this.url,
  });

  final int number;
  final String label;
  final String url;
}

class WebPlaybackException implements Exception {
  const WebPlaybackException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Parameters for the POST request used by the `ninePlayData` player template.
class NinePlaybackRequest {
  const NinePlaybackRequest({
    required this.endpoint,
    required this.episode,
    required this.episodeCount,
    required this.title,
  });

  final Uri endpoint;
  final int episode;
  final int episodeCount;
  final String title;
}

/// Minimal HTTP request used by providers. Headers (User-Agent, Referer,
/// Origin, JSON content type) and same-origin cookies are added by the
/// resolver's request transport, so rule packs never control arbitrary headers.
class WebPlaybackRequest {
  const WebPlaybackRequest({required this.uri, this.method = 'GET', this.body});

  final Uri uri;
  final String method;
  final String? body;
}

class WebPlaybackResponse {
  const WebPlaybackResponse({required this.statusCode, required this.body});

  final int statusCode;
  final String body;
}

/// Everything a [MediaResolverProvider] needs to resolve one page. The page
/// is fetched once by the orchestrator; providers may issue additional
/// same-origin (or cross-origin, without cookies) HTTP requests through
/// [request].
class WebPlaybackContext {
  const WebPlaybackContext({
    required this.pageUri,
    required this.html,
    required this.cookies,
    required this.request,
  });

  final Uri pageUri;
  final String html;
  final List<String> cookies;
  final Future<WebPlaybackResponse> Function(WebPlaybackRequest request)
  request;
}

/// Pluggable webpage playback resolver. Built-in providers cover the two
/// built-in templates; JSON rule packs implement the same interface without
/// executing code. Later a JSON-RPC subprocess provider can implement this
/// interface as well.
abstract class MediaResolverProvider {
  String get id;
  String get name;
  String get version;
  int get defaultPriority;
  bool get builtIn;
  String? get filePath => null;

  bool supports(WebPlaybackContext context);

  Future<WebPlaybackSource?> resolve(WebPlaybackContext context);
}

/// Runtime view of one provider: effective priority / enabled state may be
/// overridden by the user and persisted in the resolver directory.
class WebPlaybackProviderInfo {
  WebPlaybackProviderInfo({
    required this.provider,
    required this.priority,
    required this.enabled,
    required this.builtIn,
    this.filePath,
  });

  final MediaResolverProvider provider;
  int priority;
  bool enabled;
  final bool builtIn;
  final String? filePath;

  String get id => provider.id;
  String get name => provider.name;
  String get version => provider.version;
}

class WebPlaybackRuleIssue {
  const WebPlaybackRuleIssue({required this.file, required this.message});

  final String file;
  final String message;
}

class WebPlaybackProviderCatalog {
  const WebPlaybackProviderCatalog({
    required this.entries,
    required this.issues,
    required this.directoryPath,
  });

  final List<WebPlaybackProviderInfo> entries;
  final List<WebPlaybackRuleIssue> issues;
  final String directoryPath;

  List<WebPlaybackProviderInfo> get enabledByPriority {
    final result = entries.where((entry) => entry.enabled).toList()
      ..sort(_compareProviderEntries);
    return result;
  }
}

int _compareProviderEntries(
  WebPlaybackProviderInfo a,
  WebPlaybackProviderInfo b,
) {
  final priority = b.priority.compareTo(a.priority);
  if (priority != 0) return priority;
  if (a.builtIn != b.builtIn) return a.builtIn ? -1 : 1;
  return a.id.compareTo(b.id);
}

enum WebPlaybackRuleMode { htmlRegex, jsonScript, postJson }

/// Declarative rule-pack definition (loaded from
/// `%APPDATA%\com.lumareel\lumareel\resolvers\*.json`).
///
/// No code from a rule pack is executed. A rule may:
///  * match a page by host / path regex / HTML markers;
///  * extract a direct stream URL from the HTML with a regex (`htmlRegex`);
///  * read a JSON value from an inline `<script id="...">` / variable
///    (`jsonScript`);
///  * POST to a JSON playback endpoint discovered from the inline config and
///    read the stream URL from the JSON response (`postJson`).
class WebPlaybackRulePack {
  WebPlaybackRulePack({
    required this.id,
    required this.name,
    required this.version,
    required this.priority,
    required this.enabled,
    required this.hosts,
    required this.pathRegex,
    required this.htmlContains,
    required this.mode,
    this.pattern,
    this.group = 0,
    this.scriptId,
    this.jsonPath,
    this.encryptPath,
    this.endpointKey,
    this.endpoint,
    this.episodeKey,
    this.requestBody = '{}',
    this.responsePath = 'data.streams.main',
    this.titlePath,
    this.episodeHrefRegex,
    this.episodeNumberGroup = 1,
  });

  final String id;
  final String name;
  final String version;
  final int priority;
  final bool enabled;
  final List<String> hosts;
  final String pathRegex;
  final List<String> htmlContains;
  final WebPlaybackRuleMode mode;

  // htmlRegex
  final String? pattern;
  final int group;

  // jsonScript / postJson config source and extraction
  final String? scriptId;
  final String? jsonPath;
  final String? encryptPath;

  // postJson
  final String? endpointKey;
  final String? endpoint;
  final String? episodeKey;
  final String requestBody;
  final String responsePath;
  final String? titlePath;
  final String? episodeHrefRegex;
  final int episodeNumberGroup;

  static WebPlaybackRulePack fromJson(Map<String, dynamic> json) {
    final id = _requireText(json['id'], 'id');
    if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{1,63}$').hasMatch(id)) {
      throw const WebPlaybackException('规则包 id 只能包含字母、数字、点、下划线和连字符，长度 2–64。');
    }
    if (id.startsWith('builtin.')) {
      throw const WebPlaybackException('规则包 id 不能使用 builtin. 前缀。');
    }
    final name = _optionalText(json['name']);
    final version = _optionalText(json['version']);
    final priority = _toInt(json['priority'], 50).clamp(1, 999).toInt();
    final enabled = json['enabled'] is bool ? json['enabled'] as bool : true;

    final matchRaw = json['match'];
    if (matchRaw is! Map) {
      throw const WebPlaybackException('规则包缺少 match 匹配条件。');
    }
    final match = Map<String, dynamic>.from(matchRaw);
    final hosts = _stringList(match['hosts']);
    final pathRegex = _optionalText(match['pathRegex']);
    final htmlContains = _stringList(match['htmlContains']);
    if (hosts.isEmpty && pathRegex.isEmpty && htmlContains.isEmpty) {
      throw const WebPlaybackException(
        'match 至少需要 hosts、pathRegex、htmlContains 中的一项，避免规则匹配所有页面。',
      );
    }
    if (pathRegex.isNotEmpty) {
      try {
        RegExp(pathRegex, caseSensitive: false);
      } catch (_) {
        throw const WebPlaybackException('match.pathRegex 不是合法的正则表达式。');
      }
    }

    final extractRaw = json['extract'];
    if (extractRaw is! Map) {
      throw const WebPlaybackException('规则包缺少 extract 提取配置。');
    }
    final extract = Map<String, dynamic>.from(extractRaw);
    final modeText = _optionalText(extract['mode']).toLowerCase();
    final mode = switch (modeText) {
      'htmlregex' => WebPlaybackRuleMode.htmlRegex,
      'jsonscript' => WebPlaybackRuleMode.jsonScript,
      'postjson' => WebPlaybackRuleMode.postJson,
      _ => throw WebPlaybackException(
        'extract.mode 不支持：${modeText.isEmpty ? '(空)' : modeText}，可用 htmlRegex / jsonScript / postJson。',
      ),
    };

    String? pattern;
    var group = 0;
    String? scriptId;
    String? jsonPath;
    String? encryptPath;
    String? endpointKey;
    String? endpoint;
    String? episodeKey;
    var requestBody = '{}';
    var responsePath = 'data.streams.main';
    String? titlePath;
    String? episodeHrefRegex;
    var episodeNumberGroup = 1;

    switch (mode) {
      case WebPlaybackRuleMode.htmlRegex:
        pattern = _requireText(extract['pattern'], 'extract.pattern');
        try {
          RegExp(pattern, caseSensitive: false, dotAll: true);
        } catch (_) {
          throw const WebPlaybackException('extract.pattern 不是合法的正则表达式。');
        }
        group = _toInt(extract['group'], 0).clamp(0, 20).toInt();
      case WebPlaybackRuleMode.jsonScript:
        scriptId = _requireText(extract['scriptId'], 'extract.scriptId');
        jsonPath = _requireText(extract['path'], 'extract.path');
        final encrypt = _optionalText(extract['encryptPath']);
        encryptPath = encrypt.isEmpty ? null : encrypt;
        final title = _optionalText(extract['titlePath']);
        titlePath = title.isEmpty ? null : title;
      case WebPlaybackRuleMode.postJson:
        scriptId = _requireText(extract['scriptId'], 'extract.scriptId');
        final endpointKeyValue = _optionalText(extract['endpointKey']);
        endpointKey = endpointKeyValue.isEmpty
            ? 'playbackEndpoint'
            : endpointKeyValue;
        final endpointValue = _optionalText(extract['endpoint']);
        endpoint = endpointValue.isEmpty ? null : endpointValue;
        if (endpointKey.isEmpty && endpoint == null) {
          throw const WebPlaybackException(
            'postJson 需要 extract.endpointKey 或 extract.endpoint。',
          );
        }
        final episodeKeyValue = _optionalText(extract['episodeKey']);
        episodeKey = episodeKeyValue.isEmpty ? 'startEp' : episodeKeyValue;
        final bodyRaw = extract['body'];
        requestBody = bodyRaw == null
            ? '{}'
            : (bodyRaw is String ? bodyRaw : jsonEncode(bodyRaw));
        final responsePathValue = _optionalText(extract['responsePath']);
        responsePath = responsePathValue.isEmpty
            ? 'data.streams.main'
            : responsePathValue;
        final title = _optionalText(extract['titlePath']);
        titlePath = title.isEmpty ? null : title;
    }

    final episodesRaw = json['episodes'];
    if (episodesRaw is Map) {
      final episodes = Map<String, dynamic>.from(episodesRaw);
      final episodeMode = _optionalText(episodes['mode']).toLowerCase();
      if (episodeMode.isNotEmpty && episodeMode != 'htmllinks') {
        throw WebPlaybackException(
          'episodes.mode 不支持：$episodeMode，目前支持 htmlLinks。',
        );
      }
      final hrefRegex = _optionalText(episodes['hrefRegex']);
      if (hrefRegex.isNotEmpty) {
        try {
          RegExp(hrefRegex, caseSensitive: false);
        } catch (_) {
          throw const WebPlaybackException('episodes.hrefRegex 不是合法的正则表达式。');
        }
        episodeHrefRegex = hrefRegex;
        episodeNumberGroup = _toInt(
          episodes['numberGroup'],
          1,
        ).clamp(1, 9).toInt();
      }
    }

    return WebPlaybackRulePack(
      id: id,
      name: name.isEmpty ? id : name,
      version: version.isEmpty ? '1' : version,
      priority: priority,
      enabled: enabled,
      hosts: hosts,
      pathRegex: pathRegex,
      htmlContains: htmlContains,
      mode: mode,
      pattern: pattern,
      group: group,
      scriptId: scriptId,
      jsonPath: jsonPath,
      encryptPath: encryptPath,
      endpointKey: endpointKey,
      endpoint: endpoint,
      episodeKey: episodeKey,
      requestBody: requestBody,
      responsePath: responsePath,
      titlePath: titlePath,
      episodeHrefRegex: episodeHrefRegex,
      episodeNumberGroup: episodeNumberGroup,
    );
  }

  bool matches(Uri pageUri, String html) {
    if (hosts.isNotEmpty) {
      final host = pageUri.host.toLowerCase();
      var matched = false;
      for (final rawPattern in hosts) {
        final hostPattern = rawPattern.trim().toLowerCase();
        if (hostPattern.isEmpty) continue;
        if (hostPattern == host) {
          matched = true;
          break;
        }
        if (hostPattern.startsWith('*.')) {
          final base = hostPattern.substring(2);
          if (base.isNotEmpty && (host == base || host.endsWith('.$base'))) {
            matched = true;
            break;
          }
        }
      }
      if (!matched) return false;
    }
    if (pathRegex.isNotEmpty) {
      final path = pageUri.hasQuery
          ? '${pageUri.path}?${pageUri.query}'
          : pageUri.path;
      if (!RegExp(pathRegex, caseSensitive: false).hasMatch(path)) {
        return false;
      }
    }
    for (final marker in htmlContains) {
      if (!html.contains(marker)) return false;
    }
    return true;
  }

  Future<WebPlaybackSource?> resolve(WebPlaybackContext context) async {
    switch (mode) {
      case WebPlaybackRuleMode.htmlRegex:
        return _resolveHtmlRegex(context);
      case WebPlaybackRuleMode.jsonScript:
        return _resolveJsonScript(context);
      case WebPlaybackRuleMode.postJson:
        return _resolvePostJson(context);
    }
  }

  WebPlaybackSource? _resolveHtmlRegex(WebPlaybackContext context) {
    final regex = RegExp(pattern ?? '', caseSensitive: false, dotAll: true);
    final match = regex.firstMatch(context.html);
    if (match == null) {
      throw WebPlaybackException('规则包「$name」未在页面中找到匹配的视频地址。');
    }
    final groupIndex = group <= match.groupCount ? group : 0;
    final raw = _unescapeJsString((match.group(groupIndex) ?? '').trim());
    final stream = _resolveStreamUri(context.pageUri, raw);
    if (stream == null || !_looksLikeDirectMedia(stream)) {
      throw WebPlaybackException('规则包「$name」提取到的地址不是可播放的视频流。');
    }
    return WebPlaybackSource(
      pageUrl: context.pageUri.toString(),
      streamUrl: stream.toString(),
      title: _ruleTitle(context.html),
      episode: _episodeForPage(context.pageUri, const {}),
      seriesTitle: _seriesTitleFromHtml(context.html),
      episodes: _ruleEpisodes(context),
    );
  }

  WebPlaybackSource? _resolveJsonScript(WebPlaybackContext context) {
    final config = _extractJsonConfig(context.html, scriptId ?? '');
    if (config == null) {
      throw WebPlaybackException('规则包「$name」未找到配置 JSON：${scriptId ?? ''}');
    }
    if (encryptPath != null && encryptPath!.isNotEmpty) {
      final encrypt = _jsonPath(config, encryptPath!);
      if (encrypt != null &&
          encrypt != 0 &&
          encrypt != '0' &&
          encrypt != false) {
        throw WebPlaybackException('规则包「$name」标记该页面已加密，暂不支持直接在线播放。');
      }
    }
    final rawValue = _jsonPath(config, jsonPath ?? '');
    final text = rawValue?.toString().trim() ?? '';
    final stream = _resolveStreamUri(context.pageUri, text);
    if (stream == null || !_looksLikeDirectMedia(stream)) {
      throw WebPlaybackException('规则包「$name」未找到可播放的视频流。');
    }
    return WebPlaybackSource(
      pageUrl: context.pageUri.toString(),
      streamUrl: stream.toString(),
      title: _ruleTitle(context.html, config: config, titlePath: titlePath),
      episode: _episodeForPage(context.pageUri, config),
      seriesTitle: _seriesTitleFromHtml(context.html),
      episodes: _ruleEpisodes(context),
    );
  }

  Future<WebPlaybackSource?> _resolvePostJson(
    WebPlaybackContext context,
  ) async {
    final config = _extractJsonConfig(context.html, scriptId ?? '');
    if (config == null) {
      throw WebPlaybackException('规则包「$name」未找到配置 JSON：${scriptId ?? ''}');
    }
    final episode = _episodeForPage(context.pageUri, config);
    var endpointText = '';
    if (endpointKey != null && endpointKey!.isNotEmpty) {
      endpointText = _jsonPath(config, endpointKey!)?.toString().trim() ?? '';
    }
    if (endpointText.isEmpty) endpointText = endpoint ?? '';
    if (endpointText.isEmpty) {
      throw WebPlaybackException('规则包「$name」未找到播放接口地址。');
    }
    endpointText = endpointText
        .replaceAll('__EP__', '$episode')
        .replaceAll('{ep}', '$episode');
    final endpointUri = context.pageUri.resolve(endpointText);
    if (endpointUri.scheme != 'http' && endpointUri.scheme != 'https') {
      throw WebPlaybackException('规则包「$name」的播放接口地址无效。');
    }
    final body = requestBody
        .replaceAll('__EP__', '$episode')
        .replaceAll('{ep}', '$episode');
    final WebPlaybackResponse response;
    try {
      response = await context.request(
        WebPlaybackRequest(uri: endpointUri, method: 'POST', body: body),
      );
    } on WebPlaybackException {
      rethrow;
    } catch (_) {
      throw const WebPlaybackException('网页播放接口请求失败，请检查网络或稍后重试。');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw WebPlaybackException('网页播放地址解析失败（HTTP ${response.statusCode}）。');
    }
    dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } catch (_) {
      throw const WebPlaybackException('网页返回了无法识别的播放数据。');
    }
    final targetPath = responsePath.isEmpty
        ? 'data.streams.main'
        : responsePath;
    final rawValue = _jsonPath(decoded, targetPath);
    final text = rawValue?.toString().trim() ?? '';
    final stream = _resolveStreamUri(context.pageUri, text);
    if (stream == null || !_looksLikeDirectMedia(stream)) {
      throw WebPlaybackException('规则包「$name」未找到可播放的视频流。');
    }
    return WebPlaybackSource(
      pageUrl: context.pageUri.toString(),
      streamUrl: stream.toString(),
      title: _ruleTitle(context.html, config: config, titlePath: titlePath),
      episode: episode,
      seriesTitle: _seriesTitleFromHtml(context.html),
      episodes: _ruleEpisodes(context),
    );
  }

  List<WebPlaybackEpisode> _ruleEpisodes(WebPlaybackContext context) {
    final regex = episodeHrefRegex;
    if (regex == null || regex.isEmpty) return const [];
    return _episodesFromLinks(
      context.pageUri,
      context.html,
      hrefRegex: regex,
      numberGroup: episodeNumberGroup,
    );
  }
}

class _RulePlaybackProvider implements MediaResolverProvider {
  _RulePlaybackProvider(this.rule, this.filePath);

  final WebPlaybackRulePack rule;

  @override
  final String filePath;

  @override
  String get id => rule.id;

  @override
  String get name => rule.name;

  @override
  String get version => rule.version;

  @override
  int get defaultPriority => rule.priority;

  @override
  bool get builtIn => false;

  @override
  bool supports(WebPlaybackContext context) =>
      rule.matches(context.pageUri, context.html);

  @override
  Future<WebPlaybackSource?> resolve(WebPlaybackContext context) =>
      rule.resolve(context);
}

class NinePlayDataProvider implements MediaResolverProvider {
  const NinePlayDataProvider();

  @override
  String get id => 'builtin.nine-play';

  @override
  String get name => '网页播放接口（ninePlayData）';

  @override
  String get version => '1.0.0';

  @override
  int get defaultPriority => 90;

  @override
  bool get builtIn => true;

  @override
  String? get filePath => null;

  @override
  bool supports(WebPlaybackContext context) =>
      context.html.contains('ninePlayData');

  @override
  Future<WebPlaybackSource?> resolve(WebPlaybackContext context) async {
    final data = WebPlaybackResolver.extractNinePlayData(context.html);
    if (data == null) return null;
    final direct = WebPlaybackResolver._nineDirectSource(
      context.pageUri,
      data,
      context.html,
    );
    if (direct != null) return direct;
    final request = WebPlaybackResolver.ninePlaybackRequest(
      context.pageUri.toString(),
      data,
      html: context.html,
    );
    if (request == null) return null;
    final WebPlaybackResponse response;
    try {
      response = await context.request(
        WebPlaybackRequest(uri: request.endpoint, method: 'POST', body: '{}'),
      );
    } on WebPlaybackException {
      rethrow;
    } catch (_) {
      throw const WebPlaybackException('网页播放接口请求失败，请检查网络或稍后重试。');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw WebPlaybackException('网页播放地址解析失败（HTTP ${response.statusCode}）。');
    }
    Map<String, dynamic>? root;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map) root = Map<String, dynamic>.from(decoded);
    } catch (_) {}
    if (root == null) {
      throw const WebPlaybackException('网页返回了无法识别的播放数据。');
    }
    final payloadRaw = root['data'];
    final payload = payloadRaw is Map
        ? Map<String, dynamic>.from(payloadRaw)
        : root;
    final manifestMethod = payload['manifest_method'];
    if (manifestMethod != null && manifestMethod.toString() != 'GET') {
      throw const WebPlaybackException('该网页的播放列表需要特殊处理，暂不支持直接在线播放。');
    }
    final streamsRaw = payload['streams'];
    final streams = streamsRaw is Map
        ? Map<String, dynamic>.from(streamsRaw)
        : const <String, dynamic>{};
    final rawStream = (streams['main'] ?? payload['src'] ?? '')
        .toString()
        .trim();
    if (rawStream.isEmpty) {
      throw const WebPlaybackException('未找到可播放的视频流，页面可能需要登录或已经更新。');
    }
    final stream = _resolveStreamUri(context.pageUri, rawStream);
    if (stream == null || !_looksLikeDirectMedia(stream)) {
      throw const WebPlaybackException('网页返回的视频流地址无法识别。');
    }
    return WebPlaybackSource(
      pageUrl: context.pageUri.toString(),
      streamUrl: stream.toString(),
      title: request.title,
      episode: int.tryParse('${payload['n'] ?? ''}') ?? request.episode,
      seriesTitle: _nineSeriesTitle(data, context.html),
      episodes: _episodesFromNine(data, context.pageUri),
    );
  }
}

class PlayerConfigProvider implements MediaResolverProvider {
  const PlayerConfigProvider();

  @override
  String get id => 'builtin.player-config';

  @override
  String get name => '网页播放配置（player_aaaa / player_data）';

  @override
  String get version => '1.0.0';

  @override
  int get defaultPriority => 80;

  @override
  bool get builtIn => true;

  @override
  String? get filePath => null;

  @override
  bool supports(WebPlaybackContext context) =>
      context.html.contains('player_aaaa') ||
      context.html.contains('player_data');

  @override
  Future<WebPlaybackSource?> resolve(WebPlaybackContext context) async =>
      WebPlaybackResolver._playerConfigSource(context.pageUri, context.html);
}

/// Resolves HTTP(S) pages that expose their stream through an inline player
/// config instead of a standard HTML5 video tag. Returns null for unknown
/// pages so callers can keep the original yt-dlp error; throws
/// [WebPlaybackException] when a recognized page fails to yield a stream.
class WebPlaybackResolver {
  WebPlaybackResolver._();

  static const String _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';
  static const int _maxPageBytes = 4 * 1024 * 1024;
  static const Duration _cacheTtl = Duration(seconds: 60);
  static final Map<String, _CachedWebPlayback> _cache = {};
  static const List<MediaResolverProvider> _builtInProviders = [
    NinePlayDataProvider(),
    PlayerConfigProvider(),
  ];

  static WebPlaybackProviderCatalog? _catalog;
  static Future<WebPlaybackProviderCatalog>? _catalogLoading;
  static Map<String, bool> _stateEnabled = {};
  static Map<String, int> _statePriority = {};

  static Future<WebPlaybackSource?> resolve(String rawUrl) async {
    final key = rawUrl.trim();
    final cached = _cache[key];
    if (cached != null &&
        DateTime.now().difference(cached.createdAt) < _cacheTtl) {
      return cached.source;
    }
    final pageUri = Uri.tryParse(key);
    if (pageUri == null ||
        (pageUri.scheme != 'http' && pageUri.scheme != 'https')) {
      return null;
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..idleTimeout = const Duration(seconds: 20);
    try {
      final page = await _fetchPage(client, pageUri);
      if (page == null) return null;
      final catalog = await loadCatalog();
      final context = WebPlaybackContext(
        pageUri: pageUri,
        html: page.body,
        cookies: page.cookies,
        request: (request) =>
            _sendRequest(client, pageUri, page.cookies, request),
      );
      String? firstError;
      for (final entry in catalog.enabledByPriority) {
        final provider = entry.provider;
        try {
          if (!provider.supports(context)) continue;
          final source = await provider.resolve(context);
          if (source == null) continue;
          final annotated = _annotateSource(source, provider);
          _cache[key] = _CachedWebPlayback(annotated, DateTime.now());
          return annotated;
        } on WebPlaybackException catch (exception) {
          firstError ??= exception.message;
        } catch (_) {
          firstError ??= '网页解析提供方「${provider.name}」请求失败，请检查网络或稍后重试。';
        }
      }
      if (firstError != null) throw WebPlaybackException(firstError);
      return null;
    } on WebPlaybackException {
      rethrow;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Drops the cached resolution for [rawUrl] so the next [resolve] fetches
  /// the webpage and playback endpoint again. Used by manual refresh / retry.
  static void invalidate(String rawUrl) {
    _cache.remove(rawUrl.trim());
  }

  static WebPlaybackSource _annotateSource(
    WebPlaybackSource source,
    MediaResolverProvider provider,
  ) {
    return WebPlaybackSource(
      pageUrl: source.pageUrl,
      streamUrl: source.streamUrl,
      title: source.title,
      episode: source.episode,
      providerId: provider.id,
      providerName: provider.name,
      seriesTitle: source.seriesTitle,
      episodes: source.episodes,
    );
  }

  /// Loads built-in providers plus JSON rule packs from the resolver
  /// directory. The directory can be overridden by `LUMAREEL_RESOLVERS_DIR`
  /// (handy for tests and portable setups).
  static Future<WebPlaybackProviderCatalog> loadCatalog({bool reload = false}) {
    if (!reload && _catalog != null) {
      return Future.value(_catalog!);
    }
    final existing = _catalogLoading;
    if (existing != null) return existing;
    final future = _loadCatalogImpl();
    _catalogLoading = future;
    return future.whenComplete(() {
      if (identical(_catalogLoading, future)) _catalogLoading = null;
    });
  }

  static Future<WebPlaybackProviderCatalog> _loadCatalogImpl() async {
    final directory = await _resolversDirectory();
    try {
      await directory.create(recursive: true);
    } catch (_) {}
    final state = await _readState(directory);
    _stateEnabled = state.$1;
    _statePriority = state.$2;

    final entries = <WebPlaybackProviderInfo>[
      for (final provider in _builtInProviders)
        WebPlaybackProviderInfo(
          provider: provider,
          priority: _statePriority[provider.id] ?? provider.defaultPriority,
          enabled: _stateEnabled[provider.id] ?? true,
          builtIn: true,
        ),
    ];
    final issues = <WebPlaybackRuleIssue>[];
    try {
      final files = await directory
          .list()
          .where((entity) => entity is File)
          .cast<File>()
          .toList();
      files.sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));
      for (final file in files) {
        final base = p.basename(file.path);
        if (base.startsWith('.') || !base.toLowerCase().endsWith('.json')) {
          continue;
        }
        try {
          final decoded = jsonDecode(await file.readAsString());
          if (decoded is! Map) {
            throw const WebPlaybackException('规则包顶层必须是 JSON 对象。');
          }
          final rule = WebPlaybackRulePack.fromJson(
            Map<String, dynamic>.from(decoded),
          );
          if (entries.any((entry) => entry.id == rule.id)) {
            throw WebPlaybackException('提供方 id 重复：${rule.id}');
          }
          entries.add(
            WebPlaybackProviderInfo(
              provider: _RulePlaybackProvider(rule, file.path),
              priority: _statePriority[rule.id] ?? rule.priority,
              enabled: _stateEnabled[rule.id] ?? rule.enabled,
              builtIn: false,
              filePath: file.path,
            ),
          );
        } catch (exception) {
          issues.add(
            WebPlaybackRuleIssue(
              file: base,
              message: exception.toString().replaceFirst(
                'WebPlaybackException: ',
                '',
              ),
            ),
          );
        }
      }
    } catch (exception) {
      issues.add(
        WebPlaybackRuleIssue(
          file: p.basename(directory.path),
          message: '无法读取规则目录：$exception',
        ),
      );
    }
    entries.sort(_compareProviderEntries);
    _catalog = WebPlaybackProviderCatalog(
      entries: entries,
      issues: issues,
      directoryPath: directory.path,
    );
    _cache.clear();
    return _catalog!;
  }

  static Future<Directory> _resolversDirectory() async {
    final override = (Platform.environment['LUMAREEL_RESOLVERS_DIR'] ?? '')
        .trim();
    if (override.isNotEmpty) return Directory(override);
    final support = await getApplicationSupportDirectory();
    return Directory(p.join(support.path, 'resolvers'));
  }

  static Future<(Map<String, bool>, Map<String, int>)> _readState(
    Directory directory,
  ) async {
    final enabled = <String, bool>{};
    final priority = <String, int>{};
    try {
      final file = File(p.join(directory.path, '.state.json'));
      if (await file.exists()) {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map) {
          final enabledRaw = decoded['enabled'];
          if (enabledRaw is Map) {
            for (final entry in enabledRaw.entries) {
              if (entry.value is bool) {
                enabled[entry.key.toString()] = entry.value as bool;
              }
            }
          }
          final priorityRaw = decoded['priority'];
          if (priorityRaw is Map) {
            for (final entry in priorityRaw.entries) {
              final value = _toInt(entry.value, 0);
              if (value > 0) priority[entry.key.toString()] = value;
            }
          }
        }
      }
    } catch (_) {}
    return (enabled, priority);
  }

  static Future<void> _saveState() async {
    final catalog = _catalog;
    if (catalog == null) return;
    final directory = Directory(catalog.directoryPath);
    await directory.create(recursive: true);
    final target = File(p.join(directory.path, '.state.json'));
    final temp = File('${target.path}.tmp');
    await temp.writeAsString(
      jsonEncode({'enabled': _stateEnabled, 'priority': _statePriority}),
      flush: true,
    );
    if (await target.exists()) await target.delete();
    await temp.rename(target.path);
  }

  static Future<WebPlaybackProviderCatalog> setProviderEnabled(
    String id,
    bool enabled,
  ) async {
    final catalog = await loadCatalog();
    final entry = _findEntry(catalog, id);
    if (entry == null) throw WebPlaybackException('未找到解析提供方：$id');
    entry.enabled = enabled;
    _stateEnabled[id] = enabled;
    await _saveState();
    catalog.entries.sort(_compareProviderEntries);
    _cache.clear();
    return catalog;
  }

  static Future<WebPlaybackProviderCatalog> setProviderPriority(
    String id,
    int priority,
  ) async {
    final catalog = await loadCatalog();
    final entry = _findEntry(catalog, id);
    if (entry == null) throw WebPlaybackException('未找到解析提供方：$id');
    final value = priority.clamp(1, 999).toInt();
    entry.priority = value;
    _statePriority[id] = value;
    await _saveState();
    catalog.entries.sort(_compareProviderEntries);
    _cache.clear();
    return catalog;
  }

  static Future<WebPlaybackProviderCatalog> reloadCatalog() =>
      loadCatalog(reload: true);

  static Future<WebPlaybackProviderCatalog> importRulePack(
    String sourcePath,
  ) async {
    final source = File(sourcePath);
    if (!await source.exists()) {
      throw const WebPlaybackException('找不到规则包文件。');
    }
    final ruleText = await source.readAsString();
    return _saveImportedRuleText(ruleText);
  }

  /// Imports a rule pack from JSON pasted in the UI. The body is validated with
  /// the same parser and duplicate checks as a file import, then written under
  /// the rule directory and returned as a refreshed catalog.
  static Future<WebPlaybackProviderCatalog> importRuleJson(
    String rawJson,
  ) async => _saveImportedRuleText(rawJson);

  static Future<WebPlaybackProviderCatalog> _saveImportedRuleText(
    String rawJson,
  ) async {
    final normalized = _normalizeJsonMarkdown(rawJson);
    if (normalized.isEmpty) {
      throw const WebPlaybackException('规则包内容为空。');
    }
    dynamic decoded;
    try {
      decoded = jsonDecode(normalized);
    } catch (exception) {
      throw WebPlaybackException('JSON 语法错误：$exception');
    }
    if (decoded is! Map) {
      throw const WebPlaybackException('规则包顶层必须是 JSON 对象。');
    }
    final rule = WebPlaybackRulePack.fromJson(
      Map<String, dynamic>.from(decoded),
    );
    final catalog = await loadCatalog();
    if (_builtInProviders.any((provider) => provider.id == rule.id) ||
        catalog.entries.any((entry) => entry.id == rule.id)) {
      throw WebPlaybackException('已存在相同 id 的提供方：${rule.id}');
    }
    final directory = Directory(catalog.directoryPath);
    await directory.create(recursive: true);
    final safeName = rule.id.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final target = File(p.join(directory.path, '$safeName.json'));
    if (await target.exists()) {
      throw WebPlaybackException('规则目录中已存在同名文件：${p.basename(target.path)}');
    }
    await target.writeAsString(normalized, flush: true);
    return reloadCatalog();
  }

  /// AI chats often wrap JSON in a ```json fence; accept that convenience while
  /// keeping the stored file plain JSON. Anything beyond one fenced block is
  /// rejected as malformed JSON.
  static String _normalizeJsonMarkdown(String raw) {
    var text = raw.replaceAll('\uFEFF', '').trim();
    final fence = RegExp(
      r'^```(?:json)?\s*\n([\s\S]*?)\n```$',
      caseSensitive: false,
    ).firstMatch(text);
    if (fence != null) text = fence.group(1)!.trim();
    return text;
  }

  static Future<WebPlaybackProviderCatalog> removeRulePack(String id) async {
    final catalog = await loadCatalog();
    final entry = _findEntry(catalog, id);
    if (entry == null) throw WebPlaybackException('未找到解析提供方：$id');
    if (entry.builtIn) {
      throw const WebPlaybackException('内置提供方不能删除，只能停用。');
    }
    final filePath = entry.filePath;
    if (filePath != null) {
      final file = File(filePath);
      if (await file.exists()) await file.delete();
    }
    _stateEnabled.remove(id);
    _statePriority.remove(id);
    await _saveState();
    return reloadCatalog();
  }

  /// Copies a custom rule-pack file to [targetPath] so it can be shared or
  /// edited as an example. Built-in providers are code, not rule files.
  static Future<String> exportRulePack(String id, String targetPath) async {
    final catalog = await loadCatalog();
    final entry = _findEntry(catalog, id);
    if (entry == null) throw WebPlaybackException('未找到解析提供方：$id');
    if (entry.builtIn) {
      throw const WebPlaybackException(
        '内置提供方由代码实现，没有可导出的 JSON 规则文件；可在「说明与示例」查看对应示例。',
      );
    }
    final sourcePath = entry.filePath;
    if (sourcePath == null) {
      throw const WebPlaybackException('规则包文件不存在或已被移动。');
    }
    final source = File(sourcePath);
    if (!await source.exists()) {
      throw const WebPlaybackException('规则包文件不存在或已被移动。');
    }
    final target = File(targetPath);
    if (p.equals(p.canonicalize(source.path), p.canonicalize(target.path))) {
      return target.path;
    }
    await target.parent.create(recursive: true);
    await source.copy(target.path);
    return target.path;
  }

  static WebPlaybackProviderInfo? _findEntry(
    WebPlaybackProviderCatalog catalog,
    String id,
  ) {
    for (final entry in catalog.entries) {
      if (entry.id == id) return entry;
    }
    return null;
  }

  /// Parses page templates whose stream URL is already present in the HTML.
  ///
  /// Supported:
  ///  * `player_aaaa` / `player_data` JSON objects with a direct `url`
  ///    (`m3u8` / `mp4` etc.) and `encrypt: 0`.
  ///  * `ninePlayData` blocks that already carry `current.src`.
  static WebPlaybackSource? resolveFromHtml(String pageUrl, String html) {
    final pageUri = Uri.tryParse(pageUrl);
    if (pageUri == null) return null;
    final playerConfig = _playerConfigSource(pageUri, html);
    if (playerConfig != null) return playerConfig;
    final nine = extractNinePlayData(html);
    if (nine != null) return _nineDirectSource(pageUri, nine, html);
    return null;
  }

  static WebPlaybackSource? _playerConfigSource(Uri pageUri, String html) {
    final title = _htmlTitle(html);
    final episode = _episodeFromUrl(pageUri) ?? 1;
    for (final name in const ['player_aaaa', 'player_data']) {
      final match = RegExp(
        '(?:var\\s+|window\\.)?$name\\s*=\\s*(\\{[\\s\\S]*?\\})\\s*;?',
        caseSensitive: false,
      ).firstMatch(html);
      if (match == null) continue;
      final raw = match.group(1)!;
      Map<String, dynamic>? data;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) data = Map<String, dynamic>.from(decoded);
      } catch (_) {
        data = null;
      }
      if (data == null) {
        final urlMatch = RegExp(r'''["']url["']\s*:\s*["']([^"']+)["']''')
            .firstMatch(raw);
        final encryptMatch = RegExp(r'''["']encrypt["']\s*:\s*(\d+)''')
            .firstMatch(raw);
        if (urlMatch != null) {
          data = <String, dynamic>{
            'url': _unescapeJsString(urlMatch.group(1)!),
            'encrypt': int.tryParse(encryptMatch?.group(1) ?? '0') ?? 0,
          };
        }
      }
      if (data == null) continue;
      final encrypt = (data['encrypt'] as num?)?.toInt() ?? 0;
      if (encrypt != 0) {
        throw const WebPlaybackException('该网页的视频地址经过加密，暂不支持直接在线播放。');
      }
      final rawStream = (data['url'] ?? '').toString().trim();
      final stream = _resolveStreamUri(pageUri, rawStream);
      if (stream == null || !_looksLikeDirectMedia(stream)) continue;
      return WebPlaybackSource(
        pageUrl: pageUri.toString(),
        streamUrl: stream.toString(),
        title: title,
        episode: episode,
        seriesTitle: _seriesTitleFromHtml(html),
        episodes: _episodesFromLinks(
          pageUri,
          html,
          hrefRegex: _episodeLinkPatternForPage(pageUri),
        ),
      );
    }
    return null;
  }

  /// Returns the JSON inside `<script id="ninePlayData">`, or null.
  static Map<String, dynamic>? extractNinePlayData(String html) {
    final match = RegExp(
      r'''<script\b[^>]*\bid\s*=\s*["']ninePlayData["'][^>]*>([\s\S]*?)</script>''',
      caseSensitive: false,
    ).firstMatch(html);
    if (match == null) return null;
    try {
      final decoded = jsonDecode(match.group(1)!.trim());
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  /// Extracts the cookie set by a tiny JS anti-spider challenge such as
  /// `<script>document.cookie='name=value; path=/'; location.reload();</script>`.
  static String? extractChallengeCookie(String body) {
    if (body.length > 2000 || !body.contains('document.cookie')) return null;
    if (!body.contains('location.reload') &&
        !body.contains('location.href') &&
        !body.contains('window.location')) {
      return null;
    }
    final match = RegExp(
      r'''document\.cookie\s*=\s*['"]([^'"]+)['"]''',
      caseSensitive: false,
    ).firstMatch(body);
    if (match == null) return null;
    final pair = match.group(1)!.split(';').first.trim();
    return pair.contains('=') ? pair : null;
  }

  /// Builds the episode playback request used by the `ninePlayData` template.
  static NinePlaybackRequest? ninePlaybackRequest(
    String pageUrl,
    Map<String, dynamic> data, {
    String? html,
  }) {
    final pageUri = Uri.tryParse(pageUrl);
    if (pageUri == null) return null;
    final episode = _episodeForPage(pageUri, data);
    var endpoint = (data['playbackEndpoint'] ?? '').toString().trim();
    if (endpoint.isEmpty) {
      final id = (data['id'] ?? '').toString().trim();
      if (id.isNotEmpty) {
        endpoint = '/api/videos/$id/episodes/__EP__/playback';
      }
    }
    if (endpoint.isEmpty) return null;
    endpoint = endpoint
        .replaceAll('__EP__', '$episode')
        .replaceAll('{ep}', '$episode');
    final endpointUri = pageUri.resolve(endpoint);
    if (endpointUri.scheme != 'http' && endpointUri.scheme != 'https') {
      return null;
    }
    final count =
        int.tryParse('${data['epTotal'] ?? ''}') ??
        (data['eps'] is List ? (data['eps'] as List).length : 0);
    return NinePlaybackRequest(
      endpoint: endpointUri,
      episode: episode,
      episodeCount: count,
      title: _nineTitle(data, html ?? ''),
    );
  }

  static WebPlaybackSource? _nineDirectSource(
    Uri pageUri,
    Map<String, dynamic> data,
    String html,
  ) {
    final current = data['current'];
    final currentMap = current is Map
        ? Map<String, dynamic>.from(current)
        : const <String, dynamic>{};
    final requested = _episodeForPage(pageUri, data);
    final currentEpisode = int.tryParse('${currentMap['n'] ?? ''}');
    if (currentEpisode != null && currentEpisode != requested) return null;
    final raw = (currentMap['src'] ?? data['src'] ?? '').toString().trim();
    final stream = _resolveStreamUri(pageUri, raw);
    if (stream == null || !_looksLikeDirectMedia(stream)) return null;
    return WebPlaybackSource(
      pageUrl: pageUri.toString(),
      streamUrl: stream.toString(),
      title: _nineTitle(data, html),
      episode: requested,
      seriesTitle: _nineSeriesTitle(data, html),
      episodes: _episodesFromNine(data, pageUri),
    );
  }

  static Future<WebPlaybackResponse> _sendRequest(
    HttpClient client,
    Uri pageUri,
    List<String> cookies,
    WebPlaybackRequest request,
  ) async {
    final uri = request.uri;
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      throw const WebPlaybackException('不支持的请求地址。');
    }
    final method = request.method.toUpperCase();
    final post = await client
        .openUrl(method, uri)
        .timeout(const Duration(seconds: 20));
    post.followRedirects = true;
    post.maxRedirects = 3;
    post.headers.set(HttpHeaders.userAgentHeader, _userAgent);
    post.headers.set(
      HttpHeaders.acceptHeader,
      'application/json, text/plain, */*',
    );
    post.headers.set(
      HttpHeaders.acceptLanguageHeader,
      'zh-CN,zh;q=0.9,en;q=0.8',
    );
    post.headers.set(HttpHeaders.refererHeader, pageUri.toString());
    post.headers.set('Origin', '${pageUri.scheme}://${pageUri.authority}');
    post.headers.set('X-Requested-With', 'XMLHttpRequest');
    if (uri.origin == pageUri.origin && cookies.isNotEmpty) {
      post.headers.set(HttpHeaders.cookieHeader, cookies.join('; '));
    }
    final body = request.body;
    if (body != null) {
      post.headers.set(
        HttpHeaders.contentTypeHeader,
        'application/json; charset=utf-8',
      );
      post.add(utf8.encode(body));
    }
    final response = await post.close().timeout(const Duration(seconds: 20));
    final text = await _readBody(response);
    return WebPlaybackResponse(statusCode: response.statusCode, body: text);
  }

  static Future<_FetchedPage?> _fetchPage(HttpClient client, Uri uri) async {
    var cookies = <String>[];
    const maxAttempts = 3;
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      try {
        final request = await client
            .getUrl(uri)
            .timeout(const Duration(seconds: 15));
        request.followRedirects = true;
        request.maxRedirects = 5;
        request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
        request.headers.set(
          HttpHeaders.acceptHeader,
          'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        );
        request.headers.set(
          HttpHeaders.acceptLanguageHeader,
          'zh-CN,zh;q=0.9,en;q=0.8',
        );
        request.headers.set(HttpHeaders.refererHeader, uri.toString());
        if (cookies.isNotEmpty) {
          request.headers.set(HttpHeaders.cookieHeader, cookies.join('; '));
        }
        final response = await request.close().timeout(
          const Duration(seconds: 20),
        );
        final mime = (response.headers.contentType?.mimeType ?? '')
            .trim()
            .toLowerCase();
        if (_isClearlyMediaContentType(mime)) {
          await response.listen((_) {}).cancel();
          return null;
        }
        final status = response.statusCode;
        if (status < 200 || status >= 300) {
          await response.listen((_) {}).cancel();
          if (attempt + 1 < maxAttempts && status != 404 && status != 410) {
            await Future<void>.delayed(
              Duration(milliseconds: 350 * (attempt + 1)),
            );
            continue;
          }
          return null;
        }
        final body = await _readBody(response);
        final responseCookies = [
          for (final cookie in response.cookies)
            '${cookie.name}=${cookie.value}',
        ];
        cookies = _mergeCookies([...cookies, ...responseCookies]);
        final challenge = extractChallengeCookie(body);
        if (challenge == null) {
          return _FetchedPage(body: body, cookies: cookies);
        }
        cookies = _mergeCookies([...cookies, challenge]);
      } catch (_) {
        // Slow CDN / transient connection errors: retry briefly before giving
        // up so an intermittent stall does not abort the whole parse.
        if (attempt + 1 >= maxAttempts) return null;
        await Future<void>.delayed(Duration(milliseconds: 350 * (attempt + 1)));
      }
    }
    return null;
  }

  static Future<String> _readBody(HttpClientResponse response) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(const Duration(seconds: 25))) {
      if (builder.length + chunk.length > _maxPageBytes) break;
      builder.add(chunk);
    }
    return utf8.decode(builder.takeBytes(), allowMalformed: true);
  }

  static List<String> _mergeCookies(Iterable<String> pairs) {
    final values = <String, String>{};
    for (final pair in pairs) {
      final index = pair.indexOf('=');
      if (index <= 0) continue;
      values[pair.substring(0, index).trim()] = pair
          .substring(index + 1)
          .trim();
    }
    return [for (final entry in values.entries) '${entry.key}=${entry.value}'];
  }
}

class _FetchedPage {
  const _FetchedPage({required this.body, required this.cookies});

  final String body;
  final List<String> cookies;
}

class _CachedWebPlayback {
  const _CachedWebPlayback(this.source, this.createdAt);

  final WebPlaybackSource source;
  final DateTime createdAt;
}

// ---------------------------------------------------------------------------
// Shared helpers (also used by the built-in providers and unit tests through
// WebPlaybackResolver's public helpers).
// ---------------------------------------------------------------------------

String _requireText(dynamic value, String field) {
  final text = value?.toString().trim() ?? '';
  if (text.isEmpty) {
    throw WebPlaybackException('缺少必填字段：$field');
  }
  return text;
}

String _optionalText(dynamic value) => value?.toString().trim() ?? '';

int _toInt(dynamic value, int fallback) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? fallback;
}

List<String> _stringList(dynamic value) {
  if (value is List) {
    return [
      for (final item in value)
        if (item != null && item.toString().trim().isNotEmpty)
          item.toString().trim(),
    ];
  }
  if (value is String && value.trim().isNotEmpty) return [value.trim()];
  return const [];
}

Map<String, dynamic>? _extractJsonConfig(String html, String name) {
  if (name.isEmpty) return null;
  final script = RegExp(
    '<script\\b[^>]*\\bid\\s*=\\s*["\']${RegExp.escape(name)}["\'][^>]*>([\\s\\S]*?)</script>',
    caseSensitive: false,
  ).firstMatch(html);
  if (script != null) {
    try {
      final decoded = jsonDecode(script.group(1)!.trim());
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
  }
  final variable = RegExp(
    '(?:var\\s+|window\\.)?${RegExp.escape(name)}\\s*=\\s*(\\{[\\s\\S]*?\\})\\s*;?',
    caseSensitive: false,
  ).firstMatch(html);
  if (variable != null) {
    try {
      final decoded = jsonDecode(variable.group(1)!);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
  }
  return null;
}

dynamic _jsonPath(dynamic value, String path) {
  final trimmed = path.trim();
  if (trimmed.isEmpty) return value;
  dynamic current = value;
  for (final part in trimmed.split('.')) {
    if (current is Map) {
      if (!current.containsKey(part)) return null;
      current = current[part];
    } else if (current is List) {
      final index = int.tryParse(part);
      if (index == null || index < 0 || index >= current.length) return null;
      current = current[index];
    } else {
      return null;
    }
  }
  return current;
}

String _ruleTitle(
  String html, {
  Map<String, dynamic>? config,
  String? titlePath,
}) {
  if (config != null && titlePath != null && titlePath.isNotEmpty) {
    final value = _jsonPath(config, titlePath);
    if (value != null && value.toString().trim().isNotEmpty) {
      return _cleanText(value.toString());
    }
  }
  final title = _htmlTitle(html);
  return title.isEmpty ? '在线视频' : title;
}

Uri? _resolveStreamUri(Uri pageUri, String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  final uri = pageUri.resolve(text);
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  return uri;
}

bool _looksLikeDirectMedia(Uri uri) {
  final path = uri.path.toLowerCase();
  const extensions = [
    '.m3u8',
    '.mp4',
    '.flv',
    '.m4v',
    '.webm',
    '.mkv',
    '.mov',
    '.ts',
  ];
  return extensions.any(path.endsWith) || path.contains('m3u8');
}

int _episodeForPage(Uri pageUri, Map<String, dynamic> data) {
  for (final name in const ['ep', 'n', 'episode']) {
    final value = int.tryParse(pageUri.queryParameters[name] ?? '');
    if (value != null && value > 0) return value;
  }
  final pathEpisode = _episodeFromUrl(pageUri);
  if (pathEpisode != null) return pathEpisode;
  final startEp = int.tryParse('${data['startEp'] ?? ''}');
  if (startEp != null && startEp > 0) return startEp;
  final current = data['current'];
  if (current is Map) {
    final n = int.tryParse('${current['n'] ?? ''}');
    if (n != null && n > 0) return n;
  }
  return 1;
}

int? _episodeFromUrl(Uri pageUri) {
  final segments = pageUri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  for (var i = 0; i + 2 < segments.length; i++) {
    if (segments[i].toLowerCase() != 'video') continue;
    final id = int.tryParse(segments[i + 1]);
    final episode = int.tryParse(segments[i + 2]);
    if (id != null && episode != null && episode > 0) return episode;
  }
  return null;
}

String _nineTitle(Map<String, dynamic> data, String html) {
  final titleTag = _htmlTitle(html);
  if (titleTag.isNotEmpty) return titleTag;
  final current = data['current'];
  if (current is Map) {
    final value = (current['title'] ?? '').toString().trim();
    if (value.isNotEmpty) return _cleanText(value);
  }
  final dataTitle = (data['title'] ?? '').toString().trim();
  if (dataTitle.isNotEmpty) return _cleanText(dataTitle);
  return '在线视频';
}

String _htmlTitle(String html) {
  final match = RegExp(
    r'<title[^>]*>([\s\S]*?)</title>',
    caseSensitive: false,
  ).firstMatch(html);
  return _cleanText(match?.group(1) ?? '');
}

String _cleanText(String raw) {
  var text = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  text = text
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&nbsp;', ' ');
  return text;
}

String _unescapeJsString(String raw) {
  return raw
      .replaceAll(r'\/', '/')
      .replaceAll(r'\u0026', '&')
      .replaceAll(r'\u003d', '=');
}

/// Direct media links should not be downloaded as HTML pages just to look for
/// a player template (e.g. when the episode loader runs for a direct MP4).
bool _isClearlyMediaContentType(String mime) {
  if (mime.isEmpty) return false;
  return mime.startsWith('video/') ||
      mime.startsWith('audio/') ||
      mime.startsWith('image/') ||
      mime == 'application/octet-stream' ||
      mime == 'application/vnd.apple.mpegurl' ||
      mime == 'application/x-mpegurl' ||
      mime == 'application/dash+xml';
}

String? _episodeLinkPatternForPage(Uri pageUri) {
  final path = pageUri.path;
  final match = RegExp(r'^(.*?)(\d+)(\.[A-Za-z0-9]+)?$').firstMatch(path);
  if (match == null) return null;
  final prefix = match.group(1) ?? '';
  final suffix = match.group(3) ?? '';
  return '^${RegExp.escape(prefix)}(\\d+)${RegExp.escape(suffix)}\$';
}

List<WebPlaybackEpisode> _episodesFromLinks(
  Uri pageUri,
  String html, {
  String? hrefRegex,
  int numberGroup = 1,
}) {
  if (hrefRegex == null || hrefRegex.isEmpty) return const [];
  final RegExp regex;
  try {
    regex = RegExp(hrefRegex, caseSensitive: false);
  } catch (_) {
    return const [];
  }
  final anchors = RegExp(
    r'''<a\b[^>]*\bhref\s*=\s*["']([^"']+)["'][^>]*>''',
    caseSensitive: false,
  ).allMatches(html);
  final seen = <int>{};
  final episodes = <WebPlaybackEpisode>[];
  for (final anchor in anchors) {
    final rawHref = (anchor.group(1) ?? '').trim().replaceAll('&amp;', '&');
    if (rawHref.isEmpty) continue;
    final resolved = pageUri.resolve(rawHref);
    if (resolved.scheme != 'http' && resolved.scheme != 'https') continue;
    final url = resolved.toString();
    final match = regex.firstMatch(url) ?? regex.firstMatch(resolved.path);
    if (match == null || match.groupCount < 1) continue;
    final groupIndex = numberGroup.clamp(1, match.groupCount);
    final number = int.tryParse(match.group(groupIndex) ?? '');
    if (number == null || number <= 0 || !seen.add(number)) continue;
    episodes.add(
      WebPlaybackEpisode(number: number, label: '第$number集', url: url),
    );
  }
  episodes.sort((a, b) => a.number.compareTo(b.number));
  return episodes;
}

List<WebPlaybackEpisode> _episodesFromNine(
  Map<String, dynamic> data,
  Uri pageUri,
) {
  final raw = data['eps'];
  if (raw is! List) return const [];
  final seen = <int>{};
  final episodes = <WebPlaybackEpisode>[];
  for (final item in raw) {
    if (item is! Map) continue;
    final number = _toInt(item['n'], 0);
    if (number <= 0 || !seen.add(number)) continue;
    final rawUrl = (item['url'] ?? '').toString().trim();
    if (rawUrl.isEmpty) continue;
    final resolved = pageUri.resolve(rawUrl);
    if (resolved.scheme != 'http' && resolved.scheme != 'https') continue;
    episodes.add(
      WebPlaybackEpisode(
        number: number,
        label: '第$number集',
        url: resolved.toString(),
      ),
    );
  }
  episodes.sort((a, b) => a.number.compareTo(b.number));
  return episodes;
}

String? _seriesTitleFromHtml(String html) {
  final h1 = RegExp(
    r'<h1[^>]*>([\s\S]*?)</h1>',
    caseSensitive: false,
  ).firstMatch(html);
  if (h1 != null) {
    final text = _cleanText(h1.group(1)!);
    if (text.isNotEmpty) return text;
  }
  final pageTitle = _htmlTitle(html);
  if (pageTitle.isEmpty) return null;
  final stripped = pageTitle
      .replaceAll(RegExp(r'\s*第\s*\d+\s*[集话話].*$'), '')
      .trim();
  return stripped.isEmpty ? pageTitle : stripped;
}

String? _nineSeriesTitle(Map<String, dynamic> data, String html) {
  final title = (data['title'] ?? '').toString().trim();
  if (title.isNotEmpty) return _cleanText(title);
  return _seriesTitleFromHtml(html);
}
