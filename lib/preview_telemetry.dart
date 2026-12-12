import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'api_client.dart';
import 'theme.dart';

class PreviewTab extends StatefulWidget {
  final AstraApi api;
  const PreviewTab({super.key, required this.api});

  @override
  State<PreviewTab> createState() => _PreviewTabState();
}

class _PreviewTabState extends State<PreviewTab> {
  late final WebViewController _web;
  late final TextEditingController _urlCtrl;

  @override
  void initState() {
    super.initState();
    final startUrl = '${widget.api.baseUrl}/health';
    _urlCtrl = TextEditingController(text: startUrl);
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..loadRequest(Uri.parse(startUrl));
    if (_web.platform is AndroidWebViewController) {
      final androidCtrl = _web.platform as AndroidWebViewController;
      AndroidWebViewCookieManager(
        const PlatformWebViewCookieManagerCreationParams(),
      ).setAcceptThirdPartyCookies(androidCtrl, true);
    }
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  void _open(String url) {
    _urlCtrl.text = url;
    _web.loadRequest(Uri.parse(url));
  }

  @override
  Widget build(BuildContext context) {
    final host = widget.api.hostOnly;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _urlCtrl,
                  onSubmitted: _open,
                  style: const TextStyle(fontSize: 12),
                  decoration: const InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: kCardBg,
                    border: OutlineInputBorder(),
                    contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                ),
              ),
              IconButton(icon: const Icon(Icons.arrow_forward_rounded, color: kCyan), onPressed: () => _open(_urlCtrl.text.trim())),
              IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: () => _web.reload()),
            ],
          ),
        ),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            children: [
              _preset('Engine Health', 'http://$host:8100/health'),
              _preset('Gateway :4000', 'http://$host:4000/health'),
              _preset('Code IDE :8443', 'https://crypto-bot.tailceafbc.ts.net:8443'),
              _preset('SearXNG :8888', 'http://$host:8888'),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Expanded(child: WebViewWidget(controller: _web)),
      ],
    );
  }

  Widget _preset(String label, String url) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ActionChip(
        label: Text(label, style: const TextStyle(fontSize: 11)),
        backgroundColor: kCardBg,
        onPressed: () => _open(url),
      ),
    );
  }
}

class TelemetryTab extends StatefulWidget {
  final AstraApi api;
  const TelemetryTab({super.key, required this.api});

  @override
  State<TelemetryTab> createState() => _TelemetryTabState();
}

class _TelemetryTabState extends State<TelemetryTab> {
  Json? _data;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final cached = await widget.api.getCachedTelemetry();
    if (mounted && cached != null && _data == null) setState(() => _data = cached);
    setState(() => _loading = true);
    try {
      final live = await widget.api.getTelemetry();
      if (mounted) {
        setState(() {
          _data = live;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    if (d == null) {
      return Center(
        child: _loading
            ? const CircularProgressIndicator()
            : ElevatedButton(onPressed: _load, child: const Text('Load VPS Telemetry')),
      );
    }
    final ram = d['ram'] as Json;
    final disk = d['disk'] as Json;
    final svc = d['services'] as Json;
    final bot = svc['crypto-bot-v2'] as Json;
    final ramPct = (ram['used_mb'] as num) / ((ram['total_mb'] as num) == 0 ? 1 : (ram['total_mb'] as num));
    final diskPct = ((disk['pct'] as num) / 100).clamp(0.0, 1.0);

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          _meterCard('VPS RAM (12 GB ARM64)', '${ram['used_mb']} MB used • ${ram['avail_mb']} MB free',
              ramPct.toDouble().clamp(0, 1), kCyan),
          const SizedBox(height: 10),
          _meterCard('ROOT DISK', '${disk['used_gb']} / ${disk['total_gb']} GB (${disk['pct']}%) • ${disk['free_gb']} GB free',
              diskPct.toDouble(), diskPct > 0.85 ? kRed : kIndigo),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: kCardBg, borderRadius: BorderRadius.circular(12), border: Border.all(color: kBorder)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('CORE SERVICES', style: TextStyle(color: kCyan, fontSize: 11, fontWeight: FontWeight.w800)),
                const SizedBox(height: 10),
                _svcRow('crypto-bot-v2', '${bot['status']} • OOM ${bot['oom_score_adj']}', bot['status'] == 'active'),
                _svcRow('ollama (4B Always Warm)', svc['ollama'].toString(), svc['ollama'] == 'active'),
                _svcRow('astra-gateway (:4000)', svc['astra-gateway'].toString(), svc['astra-gateway'] == 'active'),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final md = await widget.api.buildDebugBundle(service: 'crypto-bot-v2');
                      await Share.share(md, subject: 'crypto-bot-v2 Debug Bundle');
                    },
                    icon: const Icon(Icons.share_rounded, size: 16),
                    label: const Text('1-Tap Bot Debug Bundle'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          _logCard('13-LANE ROUTER HEALTH', (d['router_status'] ?? '').toString()),
          const SizedBox(height: 10),
          _logCard('CRYPTO-BOT-V2 RECENT LOGS', (d['bot_logs'] ?? '').toString()),
        ],
      ),
    );
  }

  Widget _meterCard(String title, String sub, double val, Color color) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: kCardBg, borderRadius: BorderRadius.circular(12), border: Border.all(color: kBorder)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: kCyan)),
          const SizedBox(height: 4),
          Text(sub, style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(value: val, minHeight: 7, color: color, backgroundColor: kOledBg),
          ),
        ],
      ),
    );
  }

  Widget _svcRow(String name, String badge, bool ok) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(Icons.circle, size: 9, color: ok ? kGreen : kRed),
          const SizedBox(width: 8),
          Expanded(child: Text(name, style: const TextStyle(fontWeight: FontWeight.w600))),
          Text(badge, style: TextStyle(fontSize: 11, color: ok ? kGreen : kRed)),
        ],
      ),
    );
  }

  Widget _logCard(String title, String body) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: const Color(0xFF0E0E15), borderRadius: BorderRadius.circular(12), border: Border.all(color: kBorder)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(color: kCyan, fontSize: 11, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          SelectableText(body, style: const TextStyle(fontFamily: 'monospace', fontSize: 11, height: 1.35)),
        ],
      ),
    );
  }
}
