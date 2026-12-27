/// Copyable rule-pack examples shown in the in-app resolver guide. Every
/// example is a valid [WebPlaybackRulePack] JSON document (verified by tests)
/// and only targets `example.com`-style demo hosts, so importing one does not
/// affect real sites until the user edits it.
class ResolverRuleExample {
  const ResolverRuleExample({
    required this.id,
    required this.title,
    required this.description,
    required this.json,
  });

  final String id;
  final String title;
  final String description;
  final String json;

  String get fileName => '$id.json';
}

const List<ResolverRuleExample> resolverRuleExamples = [
  ResolverRuleExample(
    id: 'example.html-regex',
    title: 'htmlRegex：从页面文本提取直链（可带选集）',
    description: '适合播放地址直接出现在 HTML 里的站点。修改 hosts / pathRegex / htmlContains 命中页面，再用 pattern 的捕获组取出 m3u8 或 mp4；episodes.htmlLinks 会扫描页面链接生成选集。',
    json: r'''{
  "id": "example.html-regex",
  "name": "示例：从页面文本提取直链",
  "version": "1.0.0",
  "priority": 50,
  "match": {
    "hosts": ["example.com", "*.example.com"],
    "pathRegex": "^/video/\\d+$",
    "htmlContains": ["player_ok"]
  },
  "extract": {
    "mode": "htmlRegex",
    "pattern": "streamUrl\\s*=\\s*\"(https?://[^\"]+)\"",
    "group": 1
  },
  "episodes": {
    "mode": "htmlLinks",
    "hrefRegex": "/video/\\d+/(\\d+)",
    "numberGroup": 1
  }
}''',
  ),
  ResolverRuleExample(
    id: 'example.player-config',
    title: 'jsonScript：对应内置 player_aaaa / player_data 模板',
    description: '适合把播放地址放在内嵌 JS 配置里的站点。scriptId 可填 <script id="..."> 的 id，也可填 var player_aaaa = {...} 这样的变量名；encryptPath 对应的值非 0 时会拒绝解析。',
    json: r'''{
  "id": "example.player-config",
  "name": "示例：player_aaaa 直链 + 选集",
  "version": "1.0.0",
  "priority": 50,
  "match": {
    "hosts": ["example.com"],
    "htmlContains": ["player_aaaa"]
  },
  "extract": {
    "mode": "jsonScript",
    "scriptId": "player_aaaa",
    "path": "url",
    "encryptPath": "encrypt"
  },
  "episodes": {
    "mode": "htmlLinks",
    "hrefRegex": "/vodplay/6-1-(\\d+)\\.html",
    "numberGroup": 1
  }
}''',
  ),
  ResolverRuleExample(
    id: 'example.nine-play',
    title: 'postJson：对应内置 ninePlayData 模板',
    description: '适合需要读取内嵌配置、再 POST 播放接口才拿到地址的站点。先按 scriptId 读取配置，再向 endpointKey 指向的地址（为空时用 endpoint）发送 body，并从 responsePath 取值。当前规则包的选集只支持 htmlLinks，此模板不含选集。',
    json: r'''{
  "id": "example.nine-play",
  "name": "示例：读取配置后 POST 播放接口",
  "version": "1.0.0",
  "priority": 50,
  "match": {
    "hosts": ["drama.example.com"],
    "htmlContains": ["ninePlayData"]
  },
  "extract": {
    "mode": "postJson",
    "scriptId": "ninePlayData",
    "endpointKey": "playbackEndpoint",
    "endpoint": "/api/videos/42/episodes/{ep}/playback",
    "episodeKey": "startEp",
    "body": {},
    "responsePath": "data.streams.main",
    "titlePath": "title"
  }
}''',
  ),
];
