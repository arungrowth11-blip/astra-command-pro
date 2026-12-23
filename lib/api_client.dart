import 'dart:async';
import 'dart:convert';
import 'dart:io' show HandshakeException, HttpClient, SocketException;
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'defaults.dart';

class AstraAttachment {
  final String id;
  final String filename;
  final String kind;
  final int size;
  final String preview;

  AstraAttachment({
    required this.id,
    required this.filename,
    required this.kind,
    required this.size,
    this.preview = '',
  });

  factory AstraAttachment.fromJson(Map<String, dynamic> j) => AstraAttachment(
        id: '${j['id'] ?? ''}',
        filename: '${j['filename'] ?? 'file'}',
        kind: '${j['kind'] ?? 'file'}',
        size: int.tryParse('${j['size'] ?? 0}') ?? 0,
        preview: '${j['preview'] ?? ''}',
      );
}

class AstraMessage {
  final String role;
  final String content;
  final List<AstraAttachment> attachments;
  final String model;
  final int latencyMs;

  AstraMessage({
    required this.role,
    required this.content,
    this.attachments = const [],
    this.model = '',
    this.latencyMs = 0,
  });

  factory AstraMessage.fromJson(Map<String, dynamic> j) {
    final m = j['meta'] is Map ? j['meta'] as Map : {};
    final a = (j['attachments'] is List ? j['attachments'] as List : [])
        .whereType<Map>()
        .map((e) => AstraAttachment.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    return AstraMessage(
      role: '${j['role'] ?? 'assistant'}',
      content: '${j['content'] ?? ''}',
      attachments: a,
      model: '${m['model'] ?? ''}',
      latencyMs: int.tryParse('${m['latency_ms'] ?? 0}') ?? 0,
    );
  }
}

class AstraSession {
  final String id;
  final String title;
  final String model;
  final double updatedAt;

  AstraSession({required this.id, required this.title, required this.model, required this.updatedAt});

  factory AstraSession.fromJson(Map<String, dynamic> j) => AstraSession(
        id: '${j['id'] ?? 'default'}',
        title: '${j['title'] ?? 'Chat'}',
        model: '${j['model'] ?? 'astra-auto'}',
        updatedAt: (j['updated_at'] is num) ? (j['updated_at'] as num).toDouble() : 0,
      );
}

class AstraApi {
  static const String kPrimaryRoute = 'https://crypto-bot.tailceafbc.ts.net';
  static const String kFallbackRoute = 'http://100.71.59.44:8100';
  late final _AstraFailoverClient _http = _AstraFailoverClient(this);

  bool _isManagedRoute(String u) =>
      u == kPrimaryRoute || u == kFallbackRoute;

  bool _isNetErr(Object e) {
    if (e is SocketException ||
        e is HandshakeException ||
        e is TimeoutException ||
        e is http.ClientException) {
      return true;
    }
    final s = e.toString().toLowerCase();
    return s.contains('socketexception') ||
        s.contains('failed host lookup') ||
        s.contains('errno = 7') ||
        s.contains('connection refused') ||
        s.contains('connection reset') ||
        s.contains('network is unreachable') ||
        s.contains('handshake');
  }

  List<String> _routeCandidates() {
    final cur = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final out = <String>[];
    if (cur.isNotEmpty) out.add(cur);
    if (cur.contains('100.71.59.44')) {
      if (!out.contains(kPrimaryRoute)) out.add(kPrimaryRoute);
    } else if (cur.contains('crypto-bot.tailceafbc.ts.net') || cur.isEmpty) {
      if (!out.contains(kPrimaryRoute)) out.add(kPrimaryRoute);
      if (!out.contains(kFallbackRoute)) out.add(kFallbackRoute);
    } else {
      if (!out.contains(kPrimaryRoute)) out.add(kPrimaryRoute);
      if (!out.contains(kFallbackRoute)) out.add(kFallbackRoute);
    }
    return out;
  }

  Future<void> autoSelectRoute() async {
    final candidates = _routeCandidates();
    if (candidates.length < 2) return;
    final completer = Completer<String?>();
    int remaining = candidates.length;
    for (final root in candidates) {
      () async {
        final c = IOClient(
          HttpClient()..connectionTimeout = const Duration(seconds: 3),
        );
        try {
          final r = await c
              .get(Uri.parse('$root/health'))
              .timeout(const Duration(seconds: 4));
          if (r.statusCode == 200 && !completer.isCompleted) {
            completer.complete(root);
          }
        } catch (_) {
        } finally {
          c.close();
          remaining--;
          if (remaining == 0 && !completer.isCompleted) {
            completer.complete(null);
          }
        }
      }();
    }
    final winner = await completer.future.timeout(
      const Duration(seconds: 4),
      onTimeout: () => null,
    );
    if (winner != null && winner.isNotEmpty) {
      baseUrl = winner;
    }
  }
  static const String defaultIdeUrl = 'https://crypto-bot.tailceafbc.ts.net:8443';
  String baseUrl = kDefaultBaseUrl;
  String apiKey = kDefaultApiKey;
  String v3Token = "";

  Map<String, String> get headers => _hdrs();

  String get hostOnly => Uri.tryParse(baseUrl)?.host.isNotEmpty == true ? Uri.parse(baseUrl).host : '100.71.59.44';

  Future<void> loadConfig() async {
    final p = await SharedPreferences.getInstance();
    baseUrl = p.getString('astra_url') ?? baseUrl;
    apiKey = p.getString('astra_key') ?? apiKey;
    v3Token = p.getString(kPrefV3Token) ?? v3Token;
    if (baseUrl.trim().isEmpty) {
      baseUrl = 'https://crypto-bot.tailceafbc.ts.net';
      await p.setString('astra_url', baseUrl);
    }
    if (apiKey.trim().isEmpty) {
      apiKey = 'astra-local-key';
      await p.setString('astra_key', apiKey);
    }
    if (v3Token.trim().length < 32) {
      v3Token = 'e2621850a123fde9dc2d35813e0a3d2ee352b28e15c09e9ca00905028e5b7ba7';
      await p.setString(kPrefV3Token, v3Token);
    }
    await autoSelectRoute();
  }

  Future<void> saveConfig(String url, String key) async {
    baseUrl = url.trim().replaceAll(RegExp(r'/+$'), '');
    apiKey = key.trim();
    final p = await SharedPreferences.getInstance();
    await p.setString('astra_url', baseUrl);
    await p.setString('astra_key', apiKey);
  }

  Future<bool> checkHealth() async {
    try {
      final r = await _http.get(Uri.parse('$baseUrl/api/v3/health'), headers: _hdrs(jsonBody: false)).timeout(const Duration(seconds: 12));
      if (r.statusCode == 200) return true;
    } catch (_) {}
    try {
      final r2 = await _http.get(Uri.parse('$baseUrl/health')).timeout(const Duration(seconds: 8));
      return r2.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<List<String>> fetchModels() async {
    try {
      final r = await _http.get(Uri.parse('$baseUrl/api/v2/models'), headers: headers).timeout(const Duration(seconds: 8));
      if (r.statusCode == 200) {
        final l = ((jsonDecode(r.body)['models'] as List?) ?? []).map((e) => '$e').toList();
        if (l.isNotEmpty) return l;
      }
    } catch (_) {}
    return ['astra-auto', 'astra-g1', 'astra-g2', 'astra-g3'];
  }

  Future<AstraAttachment> uploadFile(String path, String name) async {
    final candidates = _routeCandidates();
    Object? lastErr;
    for (var i = 0; i < candidates.length; i++) {
      final root = candidates[i];
      final c = IOClient(
        HttpClient()..connectionTimeout = const Duration(seconds: 4),
      );
      try {
        final req = http.MultipartRequest('POST', Uri.parse('$root/api/upload'));
        req.headers.addAll(_hdrs(jsonBody: false));
        req.headers['X-Astra-Key'] = apiKey;
        req.files.add(await http.MultipartFile.fromPath('file', path, filename: name));
        final res = await c.send(req).timeout(const Duration(seconds: 60));
        final body = await res.stream.bytesToString();
        if (_isManagedRoute(root) && baseUrl != root) baseUrl = root;
        if (res.statusCode != 200) throw Exception('Upload ${res.statusCode}: $body');
        return AstraAttachment.fromJson(jsonDecode(body) as Map<String, dynamic>);
      } catch (e) {
        lastErr = e;
        if (i == candidates.length - 1 || !_isNetErr(e)) rethrow;
      } finally {
        c.close();
      }
    }
    throw lastErr ?? Exception('Upload failed on all routes');
  }

  Future<List<AstraSession>> fetchSessions() async {
    final r = await _http.get(Uri.parse('$baseUrl/api/v2/sessions'), headers: headers).timeout(const Duration(seconds: 10));
    if (r.statusCode != 200) return [];
    return ((jsonDecode(r.body)['sessions'] as List?) ?? [])
        .whereType<Map>()
        .map((e) => AstraSession.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<List<AstraMessage>> fetchHistory(String sid) async {
    final r = await _http
        .get(Uri.parse('$baseUrl/api/v2/history?session_id=${Uri.encodeComponent(sid)}&limit=60'), headers: headers)
        .timeout(const Duration(seconds: 10));
    if (r.statusCode != 200) return [];
    return ((jsonDecode(r.body)['messages'] as List?) ?? [])
        .whereType<Map>()
        .map((e) => AstraMessage.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<void> deleteSession(String sid) async {
    await _http
        .delete(Uri.parse('$baseUrl/api/v2/history?session_id=${Uri.encodeComponent(sid)}'), headers: headers)
        .timeout(const Duration(seconds: 10));
  }

  Future<Map<String, dynamic>> sendChat({
    required String message,
    required String sessionId,
    required String model,
    List<String> attachmentIds = const [],
  }) async {
    final r = await _http
        .post(
          Uri.parse('$baseUrl/api/v2/chat'),
          headers: headers,
          body: jsonEncode({
            'message': message,
            'session_id': sessionId,
            'model': model,
            'attachment_ids': attachmentIds,
          }),
        )
        .timeout(const Duration(seconds: 150));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}: ${r.body}');
    return jsonDecode(r.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> runShell(String cmd, {String? cwd}) async {
    final r = await _http
        .post(
          Uri.parse('$baseUrl/api/v2/shell'),
          headers: headers,
          body: jsonEncode({'cmd': cmd, if (cwd != null) 'cwd': cwd}),
        )
        .timeout(const Duration(seconds: 40));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}: ${r.body}');
    return jsonDecode(r.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> runAider({
    required String repo,
    required String instruction,
    List<String> files = const [],
    String model = 'openai/astra-g2',
    List<String> attachmentIds = const [],
  }) async {
    final r = await _http
        .post(
          Uri.parse('$baseUrl/api/v2/aider'),
          headers: headers,
          body: jsonEncode({
            'repo': repo,
            'instruction': instruction,
            'files': files,
            'model': model,
            'attachment_ids': attachmentIds,
          }),
        )
        .timeout(const Duration(seconds: 190));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}: ${r.body}');
    return jsonDecode(r.body) as Map<String, dynamic>;
  }

  Future<List<String>> fetchRepos() async {
    final r = await _http.get(Uri.parse('$baseUrl/api/repos'), headers: headers).timeout(const Duration(seconds: 10));
    if (r.statusCode != 200) return [];
    final d = jsonDecode(r.body);
    final raw = d is List ? d : ((d['repos'] as List?) ?? []);
    return raw.map((e) => e is Map ? '${e['name'] ?? ''}' : '$e').where((s) => s.isNotEmpty).toList();
  }

  Future<String> fetchRepoDiff(String repo) async {
    final r = await _http
        .get(Uri.parse('$baseUrl/api/repos/${Uri.encodeComponent(repo)}/diff'), headers: headers)
        .timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) return 'HTTP ${r.statusCode}: ${r.body}';
    final d = jsonDecode(r.body);
    return '${d['diff'] ?? d['output'] ?? r.body}';
  }

  Future<Map<String, dynamic>> fetchTelemetry() async {
    final r = await _http.get(Uri.parse('$baseUrl/api/telemetry'), headers: headers).timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return jsonDecode(r.body) as Map<String, dynamic>;
  }

  Future<String> buildDebugBundle({String? repo, String service = 'crypto-bot-v2', String errorNote = ''}) async {
    final r = await _http
        .post(
          Uri.parse('$baseUrl/api/debug-bundle'),
          headers: headers,
          body: jsonEncode({'repo': repo, 'service': service, 'error_note': errorNote}),
        )
        .timeout(const Duration(seconds: 30));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    final d = jsonDecode(r.body);
    return '${d['bundle'] ?? d['text'] ?? r.body}';
  }

  Future<void> saveV3Token(String tok) async {
    final p = await SharedPreferences.getInstance();
    v3Token = tok.trim();
    await p.setString(kPrefV3Token, v3Token);
  }

  Map<String, String> _hdrs({bool jsonBody = true}) {
    if (baseUrl.trim().isEmpty) {
      baseUrl = 'https://crypto-bot.tailceafbc.ts.net';
    }
    if (apiKey.trim().isEmpty) apiKey = 'astra-local-key';
    if (v3Token.trim().isEmpty) v3Token = 'e2621850a123fde9dc2d35813e0a3d2ee352b28e15c09e9ca00905028e5b7ba7';
    final m = <String, String>{'X-API-Key': apiKey, 'X-Astra-Key': apiKey};
    if (jsonBody) m['Content-Type'] = 'application/json';
    if (v3Token.isNotEmpty) {
      m['X-Astra-Token'] = v3Token;
      m['Authorization'] = 'Bearer $v3Token';
    }
    return m;
  }
  Future<Map<String, dynamic>> startJob(String cmd, {String cwd = '/home/ubuntu', int timeout = 600}) async {
    final r = await _http.post(Uri.parse('$baseUrl/api/v3/jobs'), headers: _hdrs(), body: jsonEncode({'cmd': cmd, 'cwd': cwd, 'timeout': timeout}));
    return jsonDecode(r.body) as Map<String, dynamic>;
  }
  Future<Map<String, dynamic>> getJob(String id) async {
    final r = await _http.get(Uri.parse('$baseUrl/api/v3/jobs/$id'), headers: _hdrs(jsonBody: false));
    return jsonDecode(r.body) as Map<String, dynamic>;
  }
  Future<bool> killJob(String id) async {
    final r = await _http.post(Uri.parse('$baseUrl/api/v3/jobs/$id/kill'), headers: _hdrs(jsonBody: false));
    return r.statusCode == 200;
  }
  /// Resilient SSE stream with auto-reconnect and Last-Event-ID support.
  /// Emits events with 'delta', 'done', 'model', 'error', 'reconnecting' keys.
  Stream<Map<String, dynamic>> streamChatResilient(
    String message, {
    List<Map<String, dynamic>> history = const [],
    List<String> attachmentIds = const [],
    String sessionId = 'default',
    String model = 'astra-auto',
    String? lastEventId,
    int maxRetries = 5,
  }) async* {
    int attempt = 0;
    String? eventId = lastEventId;
    final backoffMs = [1000, 2000, 4000, 8000, 16000, 30000];

    while (attempt <= maxRetries) {
      final client = _AstraFailoverClient(this);
      try {
        final req = http.Request('POST', Uri.parse('$baseUrl/api/v3/chat/stream'));
        req.headers.addAll(_hdrs());
        if (eventId != null && eventId.isNotEmpty) {
          req.headers['Last-Event-ID'] = eventId;
        }
        req.body = jsonEncode({
          'message': message,
          'history': history,
          'attachment_ids': attachmentIds,
          'session_id': sessionId,
          'model': model,
          'resume_event_id': eventId,
        });
        final resp = await client.send(req).timeout(const Duration(seconds: 30));
        
        if (resp.statusCode == 429) {
          final retryAfter = resp.headers['retry-after'];
          final waitSec = retryAfter != null ? int.tryParse(retryAfter) ?? 5 : 5;
          yield {'reconnecting': true, 'wait_seconds': waitSec, 'attempt': attempt + 1};
          await Future.delayed(Duration(seconds: waitSec));
          attempt++;
          continue;
        }
        if (resp.statusCode != 200) {
          throw Exception('Stream HTTP ${resp.statusCode}');
        }

        // Stream successfully connected - reset attempt counter on sustained connection
        attempt = 0;
        await for (final line in resp.stream.transform(utf8.decoder).transform(const LineSplitter())) {
          if (line.isEmpty) continue;
          if (line.startsWith('data: ')) {
            final data = line.substring(6);
            try {
              final evt = jsonDecode(data) as Map<String, dynamic>;
              // Track event ID for resume
              if (evt['event_id'] != null) {
                eventId = '${evt['event_id']}';
              }
              yield evt;
              if (evt['done'] == true) return;
            } catch (_) {
              // Ignore malformed SSE lines
            }
          } else if (line.startsWith('id:')) {
            // Server-sent event ID for resume
            eventId = line.substring(3).trim();
          }
        }
        // Stream ended without 'done' - treat as disconnect
        yield {'reconnecting': true, 'reason': 'stream_ended', 'attempt': attempt + 1};
      } on TimeoutException {
        yield {'reconnecting': true, 'reason': 'timeout', 'attempt': attempt + 1};
      } catch (e) {
        yield {'reconnecting': true, 'reason': '$e', 'attempt': attempt + 1};
      } finally {
        client.close();
      }

      if (attempt > maxRetries) {
        yield {'error': 'Max retries exceeded', 'last_event_id': eventId};
        return;
      }
      final waitMs = attempt < backoffMs.length ? backoffMs[attempt] : backoffMs.last;
      await Future.delayed(Duration(milliseconds: waitMs));
      attempt++;
    }
  }

  /// Legacy streamChat kept for compatibility - delegates to resilient version
  Stream<Map<String, dynamic>> streamChat(
    String message, {
    List<Map<String, dynamic>> history = const [],
    List<String> attachmentIds = const [],
    String sessionId = 'default',
    String model = 'astra-auto',
  }) async* {
    await for (final evt in streamChatResilient(
      message,
      history: history,
      attachmentIds: attachmentIds,
      sessionId: sessionId,
      model: model,
    )) {
      yield evt;
    }
  }
  Future<Map<String, dynamic>> fetchRadar() async {
    final r = await _http.get(Uri.parse('$baseUrl/api/v3/radar'), headers: _hdrs(jsonBody: false));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return jsonDecode(r.body) as Map<String, dynamic>;
  }
  Future<Map<String, dynamic>> serviceAction({required String kind, required String name, required String action}) async {
    final r = await _http.post(Uri.parse('$baseUrl/api/v3/service/action'), headers: _hdrs(), body: jsonEncode({'kind': kind, 'name': name, 'action': action}));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return jsonDecode(r.body) as Map<String, dynamic>;
  }
  Future<Map<String, dynamic>> startAutonomous(String mode, {String prompt = '', String cwd = '/home/ubuntu/astra-command-pro'}) async {
    final r = await _http.post(Uri.parse('$baseUrl/api/v3/autonomous/run'), headers: _hdrs(), body: jsonEncode({'mode': mode, 'prompt': prompt, 'cwd': cwd}));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return jsonDecode(r.body) as Map<String, dynamic>;
  }
  Future<Map<String, dynamic>> fetchBuilds() async {
    final r = await _http.get(Uri.parse('$baseUrl/api/v3/builds'), headers: _hdrs(jsonBody: false));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return jsonDecode(r.body) as Map<String, dynamic>;
  }
  Future<Map<String, dynamic>> fetchQuota() async {
    final r = await _http.get(Uri.parse('$baseUrl/api/v4/quota'), headers: _hdrs(jsonBody: false)).timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return jsonDecode(r.body) as Map<String, dynamic>;
  }
  Future<Map<String, dynamic>> resetQuota() async {
    final r = await _http.post(Uri.parse('$baseUrl/api/v4/quota/reset'), headers: _hdrs(), body: '{}').timeout(const Duration(seconds: 10));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return jsonDecode(r.body) as Map<String, dynamic>;
  }
  Future<Map<String, dynamic>> safeExec(String cmd) async {
    final r = await _http.post(Uri.parse('$baseUrl/api/v4/safe-exec'), headers: _hdrs(), body: jsonEncode({'cmd': cmd})).timeout(const Duration(seconds: 18));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return jsonDecode(r.body) as Map<String, dynamic>;
  }
  Future<Map<String, dynamic>> fccAction(String action) async {
    final r = await _http.post(Uri.parse('$baseUrl/api/v4/fcc/action'), headers: _hdrs(), body: jsonEncode({'action': action})).timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return jsonDecode(r.body) as Map<String, dynamic>;
  }
  Future<Map<String, dynamic>> fetchV5Jobs({int limit = 10}) async {
    final r = await _http.get(Uri.parse('$baseUrl/api/v5/jobs?limit=$limit'), headers: _hdrs(jsonBody: false)).timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return Map<String, dynamic>.from(jsonDecode(r.body) as Map);
  }
  Future<Map<String, dynamic>> fetchV5Diff(String id) async {
    final r = await _http.get(Uri.parse('$baseUrl/api/v5/jobs/$id/diff'), headers: _hdrs(jsonBody: false)).timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return Map<String, dynamic>.from(jsonDecode(r.body) as Map);
  }
  Future<Map<String, dynamic>> applyV5Job(String id) async {
    final r = await _http.post(Uri.parse('$baseUrl/api/v5/jobs/$id/apply'), headers: _hdrs(), body: '{}').timeout(const Duration(seconds: 30));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return Map<String, dynamic>.from(jsonDecode(r.body) as Map);
  }
  Future<Map<String, dynamic>> discardV5Job(String id) async {
    final r = await _http.post(Uri.parse('$baseUrl/api/v5/jobs/$id/discard'), headers: _hdrs(), body: '{}').timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return Map<String, dynamic>.from(jsonDecode(r.body) as Map);
  }
  Future<Map<String, dynamic>> fetchV5Sentinel() async {
    final r = await _http.get(Uri.parse('$baseUrl/api/v5/sentinel'), headers: _hdrs(jsonBody: false)).timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return Map<String, dynamic>.from(jsonDecode(r.body) as Map);
  }
  Future<Map<String, dynamic>> fetchV5Repos() async {
    final r = await _http.get(Uri.parse('$baseUrl/api/v5/repos'), headers: _hdrs(jsonBody: false)).timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return Map<String, dynamic>.from(jsonDecode(r.body) as Map);
  }
  Future<Map<String, dynamic>> fetchV5JobDetail(String id) async {
    final r = await _http.get(Uri.parse('$baseUrl/api/v5/jobs/$id'), headers: _hdrs(jsonBody: false)).timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return Map<String, dynamic>.from(jsonDecode(r.body) as Map);
  }
  Future<Map<String, dynamic>> startV5Job({required String repo, required String task, String mode = 'build', int maxSteps = 35}) async {
    final r = await _http.post(Uri.parse('$baseUrl/api/v5/jobs'), headers: _hdrs(), body: jsonEncode({'repo': repo, 'task': task, 'mode': mode, 'max_steps': maxSteps})).timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) {
      String msg = 'HTTP ${r.statusCode}';
      try { final e = jsonDecode(r.body); if (e is Map && e['detail'] != null) msg = '${e['detail']}'; } catch (_) {}
      throw Exception(msg);
    }
    return Map<String, dynamic>.from(jsonDecode(r.body) as Map);
  }
  Future<Map<String, dynamic>> rollbackV5Job(String id) async {
    final r = await _http.post(Uri.parse('$baseUrl/api/v5/jobs/$id/rollback'), headers: _hdrs(), body: '{}').timeout(const Duration(seconds: 30));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return Map<String, dynamic>.from(jsonDecode(r.body) as Map);
  }
  Future<Map<String, dynamic>> fetchV5Events(String id, {int afterId = 0, int limit = 80}) async {
    final r = await _http.get(Uri.parse('$baseUrl/api/v5/jobs/$id/events?after_id=$afterId&limit=$limit'), headers: _hdrs(jsonBody: false)).timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return Map<String, dynamic>.from(jsonDecode(r.body) as Map);
  }
}

class _AstraFailoverClient extends http.BaseClient {
  final AstraApi api;
  final http.Client _inner;

  _AstraFailoverClient(this.api)
      : _inner = IOClient(
          HttpClient()..connectionTimeout = const Duration(seconds: 4),
        );

  http.BaseRequest _cloneForRoot(http.BaseRequest req, String root) {
    final base = Uri.parse(root);
    final newUri = req.url.replace(
      scheme: base.scheme,
      host: base.host,
      port: base.port,
    );
    if (req is http.Request) {
      final copy = http.Request(req.method, newUri)
        ..encoding = req.encoding
        ..followRedirects = req.followRedirects
        ..maxRedirects = req.maxRedirects
        ..persistentConnection = req.persistentConnection;
      if (req.bodyBytes.isNotEmpty) {
        copy.bodyBytes = req.bodyBytes;
      }
      copy.headers.addAll(req.headers);
      return copy;
    }
    throw UnsupportedError('Unsupported request: ${req.runtimeType}');
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final candidates = api._routeCandidates();
    Object? lastErr;
    for (var i = 0; i < candidates.length; i++) {
      final root = candidates[i];
      try {
        final req = _cloneForRoot(request, root);
        final resp = await _inner.send(req);
        if (api._isManagedRoute(root) && api.baseUrl != root) {
          api.baseUrl = root;
        }
        return resp;
      } catch (e) {
        lastErr = e;
        if (i == candidates.length - 1 || !api._isNetErr(e)) rethrow;
      }
    }
    throw lastErr ?? Exception('All Astra routes unreachable');
  }

  @override
  void close() => _inner.close();
}
