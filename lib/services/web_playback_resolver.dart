import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// A playable stream extracted from a webpage whose player yt-dlp does not
/// have an extractor for (for example a self-hosted short-drama or MacCMS
/// template).
class WebPlaybackSource {
  const WebPlaybackSource({
    required this.pageUrl,
    required this.streamUrl,
    required this.title,
    this.episode = 1,
  });

  final String pageUrl;
  final String streamUrl;
  final String title;
  final int episode;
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
      ..idleTimeout = const Duration(seconds: 15);
    try {
      final page = await _fetchPage(client, pageUri);
      if (page == null) return null;
      var source = resolveFromHtml(pageUri.toString(), page.body);
      if (source == null && page.body.contains('ninePlayData')) {
        try {
          source = await _resolveNinePlay(client, pageUri, page, page.body);
        } on WebPlaybackException {
          rethrow;
        } catch (_) {
          throw const WebPlaybackException(
            '网页播放接口请求失败，请检查网络或稍后重试。',
          );
        }
      }
      if (source != null) {
        _cache[key] = _CachedWebPlayback(source, DateTime.now());
      }
      return source;
    } on WebPlaybackException {
      rethrow;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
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
        final urlMatch = RegExp(
          r'''["']url["']\s*:\s*["']([^"']+)["']''',
        ).firstMatch(raw);
        final encryptMatch = RegExp(
          r'''["']encrypt["']\s*:\s*(\d+)''',
        ).firstMatch(raw);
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
      );
    }
    final nine = extractNinePlayData(html);
    if (nine != null) return _nineDirectSource(pageUri, nine, html);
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
    endpoint = endpoint.replaceAll('__EP__', '$episode');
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

  static Future<WebPlaybackSource?> _resolveNinePlay(
    HttpClient client,
    Uri pageUri,
    _FetchedPage page,
    String html,
  ) async {
    final data = extractNinePlayData(html);
    if (data == null) return null;
    final request = ninePlaybackRequest(
      pageUri.toString(),
      data,
      html: html,
    );
    if (request == null) return null;
    final sameOrigin = request.endpoint.origin == pageUri.origin;
    final post = await client
        .postUrl(request.endpoint)
        .timeout(const Duration(seconds: 20));
    post.followRedirects = true;
    post.maxRedirects = 3;
    post.headers.set(
      HttpHeaders.contentTypeHeader,
      'application/json; charset=utf-8',
    );
    post.headers.set(
      HttpHeaders.acceptHeader,
      'application/json, text/plain, */*',
    );
    post.headers.set(HttpHeaders.refererHeader, pageUri.toString());
    post.headers.set(HttpHeaders.userAgentHeader, _userAgent);
    post.headers.set(
      HttpHeaders.acceptLanguageHeader,
      'zh-CN,zh;q=0.9,en;q=0.8',
    );
    post.headers.set('Origin', '${pageUri.scheme}://${pageUri.authority}');
    post.headers.set('X-Requested-With', 'XMLHttpRequest');
    if (sameOrigin && page.cookies.isNotEmpty) {
      post.headers.set(HttpHeaders.cookieHeader, page.cookies.join('; '));
    }
    post.add(utf8.encode('{}'));
    final response = await post.close().timeout(const Duration(seconds: 20));
    final body = await _readBody(response);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw WebPlaybackException(
        '网页播放地址解析失败（HTTP ${response.statusCode}）。',
      );
    }
    Map<String, dynamic>? root;
    try {
      final decoded = jsonDecode(body);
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
    final stream = _resolveStreamUri(pageUri, rawStream);
    if (stream == null || !_looksLikeDirectMedia(stream)) {
      throw const WebPlaybackException('网页返回的视频流地址无法识别。');
    }
    return WebPlaybackSource(
      pageUrl: pageUri.toString(),
      streamUrl: stream.toString(),
      title: request.title,
      episode: int.tryParse('${payload['n'] ?? ''}') ?? request.episode,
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
    );
  }

  static Future<_FetchedPage?> _fetchPage(
    HttpClient client,
    Uri uri,
  ) async {
    var cookies = <String>[];
    for (var attempt = 0; attempt < 3; attempt++) {
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 20));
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
      final body = await _readBody(response);
      if (response.statusCode < 200 || response.statusCode >= 300) return null;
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
    }
    return null;
  }

  static Future<String> _readBody(HttpClientResponse response) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response) {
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
      values[pair.substring(0, index).trim()] = pair.substring(index + 1).trim();
    }
    return [for (final entry in values.entries) '${entry.key}=${entry.value}'];
  }

  static Uri? _resolveStreamUri(Uri pageUri, String raw) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    final uri = pageUri.resolve(text);
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;
    return uri;
  }

  static bool _looksLikeDirectMedia(Uri uri) {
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

  static int _episodeForPage(Uri pageUri, Map<String, dynamic> data) {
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

  static int? _episodeFromUrl(Uri pageUri) {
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

  static String _nineTitle(Map<String, dynamic> data, String html) {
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

  static String _htmlTitle(String html) {
    final match = RegExp(
      r'<title[^>]*>([\s\S]*?)</title>',
      caseSensitive: false,
    ).firstMatch(html);
    return _cleanText(match?.group(1) ?? '');
  }

  static String _cleanText(String raw) {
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

  static String _unescapeJsString(String raw) {
    return raw
        .replaceAll(r'\/', '/')
        .replaceAll(r'\u0026', '&')
        .replaceAll(r'\u003d', '=');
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
