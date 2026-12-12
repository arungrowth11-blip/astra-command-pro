import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

typedef Json = Map<String, dynamic>;
typedef JsonList = List<Json>;

class AstraApi {
  String baseUrl = 'http://100.71.59.44:8100';
  String apiKey = 'astra-local-key';

  Map<String, String> get headers => {
        'Content-Type': 'application/json',
        'X-Astra-Key': apiKey,
      };

  String get hostOnly {
    final uri = Uri.tryParse(baseUrl);
    return uri?.host.isNotEmpty == true ? uri!.host : '100.71.59.44';
  }

  String get wsUrl {
    final clean = baseUrl.replaceAll(RegExp(r'/+$'), '');
    final wsBase = clean.startsWith('https://')
        ? clean.replaceFirst('https://', 'wss://')
        : clean.replaceFirst('http://', 'ws://');
    return '$wsBase/ws/chat?token=${Uri.encodeComponent(apiKey)}';
  }

  Future<void> loadConfig() async {
    final p = await SharedPreferences.getInstance();
    baseUrl = p.getString('astra_url') ?? baseUrl;
    apiKey = p.getString('astra_key') ?? apiKey;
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
      final r = await http
          .get(Uri.parse('$baseUrl/health'))
          .timeout(const Duration(seconds: 5));
      return r.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<Json> getTelemetry() async {
    final r = await http
        .get(Uri.parse('$baseUrl/api/telemetry'), headers: headers)
        .timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    final data = jsonDecode(r.body) as Json;
    final p = await SharedPreferences.getInstance();
    await p.setString('cache_telemetry', r.body);
    return data;
  }

  Future<Json?> getCachedTelemetry() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString('cache_telemetry');
    if (raw == null) return null;
    try {
      return jsonDecode(raw) as Json;
    } catch (_) {
      return null;
    }
  }

  Future<JsonList> getHistory({String sessionId = 'default'}) async {
    final r = await http
        .get(Uri.parse('$baseUrl/api/history?session_id=$sessionId&limit=50'),
            headers: headers)
        .timeout(const Duration(seconds: 10));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    final list = ((jsonDecode(r.body)['messages'] as List?) ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    await saveCachedHistory(list);
    return list;
  }

  Future<JsonList> getCachedHistory() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString('cache_chat');
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveCachedHistory(JsonList msgs) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('cache_chat', jsonEncode(msgs));
  }

  Future<Json> sendChatHttp(String message, String model) async {
    final r = await http
        .post(
          Uri.parse('$baseUrl/api/chat'),
          headers: headers,
          body: jsonEncode(
              {'message': message, 'session_id': 'default', 'model': model}),
        )
        .timeout(const Duration(seconds: 120));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}:${r.body}');
    return jsonDecode(r.body) as Json;
  }

  Future<JsonList> getRepos() async {
    final r = await http
        .get(Uri.parse('$baseUrl/api/repos'), headers: headers)
        .timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return ((jsonDecode(r.body)['repos'] as List?) ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Future<Json> getRepoDiff(String repo) async {
    final r = await http
        .get(Uri.parse('$baseUrl/api/repos/${Uri.encodeComponent(repo)}/diff'),
            headers: headers)
        .timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return jsonDecode(r.body) as Json;
  }

  Future<Json> runAider(String repo, String instruction, String model) async {
    final r = await http
        .post(
          Uri.parse('$baseUrl/api/aider/run'),
          headers: headers,
          body: jsonEncode({
            'repo': repo,
            'instruction': instruction,
            'model': model,
            'files': []
          }),
        )
        .timeout(const Duration(seconds: 190));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}:${r.body}');
    return jsonDecode(r.body) as Json;
  }

  Future<String> buildDebugBundle({
    String? repo,
    String service = 'crypto-bot-v2',
    String errorNote = '',
  }) async {
    final r = await http
        .post(
          Uri.parse('$baseUrl/api/debug-bundle'),
          headers: headers,
          body: jsonEncode({
            'repo': repo,
            'service': service,
            'error_note': errorNote,
            'files': [],
          }),
        )
        .timeout(const Duration(seconds: 25));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return (jsonDecode(r.body)['bundle_markdown'] ?? '').toString();
  }

  Future<Json> runQuickCommand(String action) async {
    final r = await http
        .post(Uri.parse('$baseUrl/api/command/$action'), headers: headers)
        .timeout(const Duration(seconds: 35));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return jsonDecode(r.body) as Json;
  }

  Future<void> clearHistory({String sessionId = 'default'}) async {
    await http
        .delete(Uri.parse('$baseUrl/api/history?session_id=$sessionId'), headers: headers)
        .timeout(const Duration(seconds: 10));
    final p = await SharedPreferences.getInstance();
    await p.remove('cache_chat');
  }
}
