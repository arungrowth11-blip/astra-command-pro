import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'api_client.dart';
import 'theme.dart';

class PreviewTab extends StatefulWidget {
  final AstraApi api;
  final Future<void> Function([String? url]) onOpenIde;
  const PreviewTab({super.key, required this.api, required this.onOpenIde});

  @override
  State<PreviewTab> createState() => _PreviewTabState();
}

class _PreviewTabState extends State<PreviewTab> {
  late final TextEditingController _urlCtrl;
  WebViewController? _web;
  bool _showInline = false;

  @override
  void initState() {
    super.initState();
    _urlCtrl = TextEditingController(text: AstraApi.defaultIdeUrl);
  }

  void _loadInline(String url) {
    _urlCtrl.text = url;
    _web ??= WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(AstraColors.bg);
    _web!.loadRequest(Uri.parse(url));
    setState(() => _showInline = true);
  }

  @override
  Widget build(BuildContext context) {
    final host = widget.api.hostOnly;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
          child: AstraCard(
            borderColor: AstraColors.cyan.withAlpha(110),
            bgColor: const Color(0xFF0B1624),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.code_rounded, color: AstraColors.cyan, size: 22),
                    SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('VS Code Server + GitHub Copilot', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                          Text('Launches in Chrome Custom Tab — Copilot login stays 100% saved',
                              style: TextStyle(fontSize: 11.5, color: AstraColors.textSecondary)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AstraColors.cyan,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () => widget.onOpenIde(AstraApi.defaultIdeUrl),
                    icon: const Icon(Icons.rocket_launch_rounded, size: 18),
                    label: const Text('Launch Full-Screen VS Code (:8443)', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
          child: Row(children: [
            Expanded(child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(side: BorderSide(color: AstraColors.emerald.withAlpha(140)), padding: const EdgeInsets.symmetric(vertical: 11), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
              onPressed: () => widget.onOpenIde('http://100.71.59.44:8082'),
              icon: const Icon(Icons.hub_rounded, size: 16, color: AstraColors.emerald),
              label: const Text('FCC AI Hub', style: TextStyle(color: AstraColors.emerald, fontWeight: FontWeight.w700, fontSize: 12)),
            )),
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(side: BorderSide(color: AstraColors.amber.withAlpha(140)), padding: const EdgeInsets.symmetric(vertical: 11), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
              onPressed: () => widget.onOpenIde('https://app.infinall.ai'),
              icon: const Icon(Icons.auto_awesome_rounded, size: 16, color: AstraColors.amber),
              label: const Text('Infinall AI', style: TextStyle(color: AstraColors.amber, fontWeight: FontWeight.w700, fontSize: 12)),
            )),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _urlCtrl,
                  style: const TextStyle(fontSize: 12),
                  decoration: const InputDecoration(hintText: 'Any VPS URL...'),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Open in Chrome Tab',
                style: IconButton.styleFrom(backgroundColor: AstraColors.surfaceAlt),
                onPressed: () => widget.onOpenIde(_urlCtrl.text.trim()),
                icon: const Icon(Icons.open_in_browser_rounded, color: AstraColors.cyan),
              ),
              IconButton(
                tooltip: 'Inline Preview',
                style: IconButton.styleFrom(backgroundColor: AstraColors.surfaceAlt),
                onPressed: () => _loadInline(_urlCtrl.text.trim()),
                icon: const Icon(Icons.visibility_rounded, color: AstraColors.emerald),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              _quickBtn('Engine :8100', '${widget.api.baseUrl}/health', inline: true),
              const SizedBox(width: 8),
              _quickBtn('Gateway :4000', 'http://$host:4000/health', inline: true),
              const SizedBox(width: 8),
              _quickBtn('Code IDE (Chrome)', AstraApi.defaultIdeUrl, inline: false),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: _showInline && _web != null
              ? WebViewWidget(controller: _web!)
              : const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Tap "Launch Full-Screen VS Code" above for persistent Copilot login,\nor pick any endpoint to preview inline.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AstraColors.textMuted, fontSize: 13),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _quickBtn(String label, String url, {required bool inline}) {
    return ActionChip(
      label: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
      backgroundColor: AstraColors.surfaceAlt,
      side: const BorderSide(color: AstraColors.border),
      onPressed: () => inline ? _loadInline(url) : widget.onOpenIde(url),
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
  Map<String, dynamic>? _data;
  bool _loading = false;
  String _cmdOut = '';
  String _cmdTitle = 'Live Console';

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    try {
      final d = await widget.api.fetchTelemetry();
      if (!mounted) return;
      setState(() => _data = d);
    } catch (e) {
      if (!mounted) return;
      setState(() => _cmdOut = 'Telemetry error: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _runOps(String title, String cmd) async {
    setState(() {
      _cmdTitle = title;
      _cmdOut = 'Executing...';
    });
    try {
      final r = await widget.api.runShell(cmd);
      if (!mounted) return;
      setState(() => _cmdOut = '${r['output'] ?? '(done)'}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _cmdOut = 'Error: $e');
    }
  }

  Future<void> _shareBundle() async {
    setState(() {
      _cmdTitle = 'Debug Bundle';
      _cmdOut = 'Building debug bundle...';
    });
    try {
      final b = await widget.api.buildDebugBundle();
      if (!mounted) return;
      setState(() => _cmdOut = b);
      await Share.share(b);
    } catch (e) {
      if (!mounted) return;
      setState(() => _cmdOut = 'Bundle error: $e');
    }
  }

  double _numVal(dynamic v) {
    if (v is num) return v.toDouble();
    return double.tryParse('$v'.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0;
  }

  Widget _gauge(String label, double pct, String subtitle, Color color) {
    final clamped = (pct / 100).clamp(0.0, 1.0);
    return Expanded(
      child: AstraCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(label, style: const TextStyle(fontSize: 11, color: AstraColors.textSecondary, fontWeight: FontWeight.w700)),
                const Spacer(),
                Text('${pct.toStringAsFixed(0)}%', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: color)),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(value: clamped, minHeight: 7, backgroundColor: AstraColors.surfaceAlt, color: color),
            ),
            const SizedBox(height: 6),
            Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: AstraColors.textMuted)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mem = (_data?['memory'] is Map) ? _data!['memory'] as Map : (_data?['ram'] is Map ? _data!['ram'] as Map : {});
    final disk = (_data?['disk'] is Map) ? _data!['disk'] as Map : {};
    final ramPct = _numVal(mem['percent'] ?? mem['used_pct'] ?? _data?['ram_pct'] ?? 0);
    final diskPct = _numVal(disk['percent'] ?? disk['used_pct'] ?? _data?['disk_pct'] ?? 0);
    final ramSub = mem.isNotEmpty ? '${mem['used_gb'] ?? mem['used'] ?? '?'} / ${mem['total_gb'] ?? mem['total'] ?? '12'} GB' : '12 GB VPS';
    final diskSub = disk.isNotEmpty ? '${disk['used_gb'] ?? disk['used'] ?? '?'} / ${disk['total_gb'] ?? disk['total'] ?? '?'} GB' : 'Root FS';

    return RefreshIndicator(
      color: AstraColors.emerald,
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Row(
            children: [
              const Text('VPS Command Center', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
              const Spacer(),
              if (_loading) const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AstraColors.emerald)),
              IconButton(onPressed: _refresh, icon: const Icon(Icons.refresh_rounded)),
            ],
          ),
          Row(
            children: [
              _gauge('RAM', ramPct, ramSub, ramPct > 85 ? AstraColors.rose : AstraColors.emerald),
              const SizedBox(width: 10),
              _gauge('DISK', diskPct, diskSub, diskPct > 85 ? AstraColors.amber : AstraColors.cyan),
            ],
          ),
          const SizedBox(height: 12),
          AstraCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('1-Tap Operations', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _opBtn('Bot Status', Icons.smart_toy_rounded, AstraColors.emerald,
                        () => _runOps('crypto-bot-v2 Status', 'systemctl status crypto-bot-v2 --no-pager -l | head -n 25')),
                    _opBtn('Bot Logs', Icons.receipt_long_rounded, AstraColors.cyan,
                        () => _runOps('crypto-bot-v2 Logs', 'journalctl -u crypto-bot-v2 -n 35 --no-pager -o cat')),
                    _opBtn('Restart Bot', Icons.restart_alt_rounded, AstraColors.amber,
                        () => _runOps('Restart Bot', 'sudo systemctl restart crypto-bot-v2 && systemctl is-active crypto-bot-v2')),
                    _opBtn('Services', Icons.dns_rounded, AstraColors.emerald,
                        () => _runOps('Active Services', 'systemctl list-units --type=service --state=running --no-pager | grep -iE "astra|crypto"')),
                    _opBtn('Docker IDE', Icons.view_in_ar_rounded, AstraColors.cyan,
                        () => _runOps('Docker Containers', 'docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"')),
                    _opBtn('Debug Bundle', Icons.bug_report_rounded, AstraColors.rose, _shareBundle),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          AstraCard(
            bgColor: const Color(0xFF04070C),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(_cmdTitle, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AstraColors.emerald)),
                    const Spacer(),
                    if (_cmdOut.isNotEmpty)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.copy_rounded, size: 15, color: AstraColors.textMuted),
                        onPressed: () => Clipboard.setData(ClipboardData(text: _cmdOut)),
                      ),
                  ],
                ),
                const Divider(height: 12),
                SelectableText(
                  _cmdOut.isEmpty ? 'Tap any operation above to inspect live VPS telemetry or logs.' : _cmdOut,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5, height: 1.45),
                ),
              ],
            ),
          ),
          if (_data != null) ...[
            const SizedBox(height: 12),
            ExpansionTile(
              collapsedBackgroundColor: AstraColors.surface,
              backgroundColor: AstraColors.surface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: AstraColors.border)),
              collapsedShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: AstraColors.border)),
              title: const Text('Raw Telemetry JSON', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: SelectableText(const JsonEncoder.withIndent('  ').convert(_data),
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 11, color: AstraColors.textSecondary)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _opBtn(String label, IconData icon, Color color, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: color.withAlpha(24),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withAlpha(90)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 6),
            Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color)),
          ],
        ),
      ),
    );
  }
}
