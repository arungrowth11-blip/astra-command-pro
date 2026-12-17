import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'api_client.dart';
import 'theme.dart';

class AstraQuotaPanel extends StatefulWidget {
  final AstraApi api;
  final void Function(String url)? onOpenUrl;
  const AstraQuotaPanel({super.key, required this.api, this.onOpenUrl});
  @override
  State<AstraQuotaPanel> createState() => _AstraQuotaPanelState();
}

class _AstraQuotaPanelState extends State<AstraQuotaPanel> {
  Map<String, dynamic>? _data;
  bool _busy = true;
  String? _err;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { _busy = true; _err = null; });
    try {
      final d = await widget.api.fetchQuota();
      if (mounted) setState(() { _data = d; _busy = false; });
    } catch (e) {
      if (mounted) setState(() { _err = '$e'; _busy = false; });
    }
  }

  Color _stCol(String s) {
    switch (s) {
      case 'active': return AstraColors.emerald;
      case 'ready': return AstraColors.cyan;
      case 'cooldown': case 'installing': return AstraColors.amber;
      case 'limit': case 'error': return AstraColors.rose;
      default: return AstraColors.textMuted;
    }
  }

  Future<void> _fccAct(String act) async {
    try {
      await widget.api.fccAction(act);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('FCC $act triggered')));
      await Future.delayed(const Duration(seconds: 2));
      _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('FCC error: $e'), backgroundColor: AstraColors.rose));
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    final provs = ((d?['providers'] as List?) ?? const []).whereType().map((e) => e.cast<String, dynamic>()).toList();
    final fcc = (d?['fcc'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
    final v5r = (d?['v5_router'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
    final v5Roles = ((v5r['roles'] as List?) ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
    return AstraCard(
      borderColor: AstraColors.amber.withAlpha(100),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.donut_large_rounded, color: AstraColors.amber, size: 18),
          const SizedBox(width: 8),
          const Expanded(child: Text('AI Quota & Source Meter', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800))),
          if (d != null) AstraPill(label: '${d['day'] ?? ''} IST', color: AstraColors.cyan),
          IconButton(visualDensity: VisualDensity.compact, tooltip: 'Refresh', onPressed: _load, icon: const Icon(Icons.refresh_rounded, size: 18)),
          IconButton(visualDensity: VisualDensity.compact, tooltip: 'Reset Today', onPressed: () async { await widget.api.resetQuota(); _load(); }, icon: const Icon(Icons.restart_alt_rounded, size: 18, color: AstraColors.textSecondary)),
        ]),
        if (_busy && d == null) const Padding(padding: EdgeInsets.all(14), child: Center(child: CircularProgressIndicator(color: AstraColors.amber))),
        if (_err != null) Text('Quota load failed: $_err', style: const TextStyle(color: AstraColors.rose, fontSize: 12)),
        if (d != null) ...[
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 6, children: [
            AstraPill(label: 'Today: ${d['total_requests_today'] ?? 0} req', color: AstraColors.emerald),
            AstraPill(label: '~${d['total_tokens_today'] ?? 0} tok', color: AstraColors.cyan),
            AstraPill(label: 'Active: ${d['active_provider'] ?? 'gateway'}', color: AstraColors.amber),
          ]),
          const SizedBox(height: 10),
          ...provs.map((p) {
            final st = '${p['status'] ?? 'ready'}';
            final col = _stCol(st);
            final pct = ((p['used_pct'] as num?) ?? 0).toDouble();
            final req = p['requests_today'] ?? 0;
            final lim = p['daily_limit'] ?? 1000;
            final keys = p['keys_configured'] ?? 0;
            return Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text('${p['name']} ($keys key)', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700))),
                  Text('$req / $lim', style: const TextStyle(fontSize: 11.5, color: AstraColors.textSecondary, fontFamily: 'monospace')),
                  const SizedBox(width: 6),
                  AstraPill(label: st.toUpperCase(), color: col),
                ]),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(value: (pct / 100.0).clamp(0.0, 1.0), minHeight: 6, backgroundColor: AstraColors.surfaceAlt, color: col),
                ),
              ]),
            );
          }),
          const Divider(height: 16),
          Row(children: [
            const Icon(Icons.hub_rounded, size: 16, color: AstraColors.cyan),
            const SizedBox(width: 6),
            Expanded(child: Text('FCC 61-Provider Hub: ${fcc['status'] ?? 'not_installed'}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
            TextButton(onPressed: () => _fccAct(fcc['installed'] == true ? 'start' : 'install'), child: Text(fcc['installed'] == true ? 'Start' : 'Install')),
            if (widget.onOpenUrl != null)
              TextButton(onPressed: () => widget.onOpenUrl!('${fcc['admin_url'] ?? 'http://100.71.59.44:8082'}'), child: const Text('Open GUI')),
          ]),
          Row(children: [
            const Icon(Icons.auto_awesome_rounded, size: 16, color: AstraColors.emerald),
            const SizedBox(width: 6),
            const Expanded(child: Text('FreeLLMAPI Router (87 Providers)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
            if (widget.onOpenUrl != null)
              TextButton(onPressed: () => widget.onOpenUrl!('http://100.71.59.44:4010'), child: const Text('Open Hub')),
          ]),
          if (v5Roles.isNotEmpty) ...[
            const Divider(height: 16),
            Row(children: [
              const Icon(Icons.alt_route_rounded, size: 16, color: AstraColors.cyan),
              const SizedBox(width: 6),
              Expanded(child: Text('v5 Role Router (${v5r['total_calls'] ?? 0} calls)', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800))),
              AstraPill(label: v5r['freellmapi_ready'] == true ? 'HUB READY' : 'DIRECT', color: v5r['freellmapi_ready'] == true ? AstraColors.emerald : AstraColors.amber),
            ]),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: v5Roles.map((r) {
              final role = '${r['role'] ?? ''}';
              final cnt = r['total'] ?? 0;
              final sp = ((r['success_pct'] as num?) ?? 0).toStringAsFixed(0);
              final ms = ((r['avg_ms'] as num?) ?? 0).toInt();
              return AstraPill(label: '$role: $cnt | $sp% | ${ms}ms', color: AstraColors.cyan);
            }).toList()),
          ],
        ],
      ]),
    );
  }
}

class AstraQuickControlPanel extends StatefulWidget {
  final AstraApi api;
  const AstraQuickControlPanel({super.key, required this.api});
  @override
  State<AstraQuickControlPanel> createState() => _AstraQuickControlPanelState();
}

class _AstraQuickControlPanelState extends State<AstraQuickControlPanel> {
  String? _runningId;

  static const _cards = [
    ('health', 'VPS Health', 'RAM, Disk & Uptime', Icons.speed_rounded, AstraColors.emerald, 'free -h && df -h / && uptime'),
    ('svcs', 'Core Services', 'Engine & Gateway', Icons.dns_rounded, AstraColors.cyan, 'systemctl is-active astra-engine astra-gateway astra-watchdog.timer'),
    ('bot', 'Crypto Bot', 'Live Bot Status', Icons.currency_bitcoin_rounded, AstraColors.amber, 'systemctl status crypto-bot-v2 --no-pager'),
    ('logs', 'Error Logs', 'Last 25 Engine Logs', Icons.bug_report_rounded, AstraColors.rose, 'journalctl -u astra-engine -n 25 --no-pager'),
    ('disk', 'Storage Check', 'Folder Disk Usage', Icons.storage_rounded, AstraColors.cyan, 'du -sh /home/ubuntu/astra-engine /home/ubuntu/astra-command-pro /home/ubuntu/astra-gateway'),
    ('git', 'App Commits', 'Latest APK Repo Log', Icons.code_rounded, AstraColors.emerald, 'git -C /home/ubuntu/astra-command-pro log -n 5 --oneline'),
  ];

  Future<void> _runCard(String id, String title, String cmd) async {
    setState(() => _runningId = id);
    try {
      final r = await widget.api.safeExec(cmd);
      if (!mounted) return;
      final out = r['allowed'] == true ? '${r['output'] ?? ''}' : 'Blocked: ${r['reason']}';
      final ok = r['allowed'] == true && (r['exit_code'] == 0);
      showModalBottomSheet(
        context: context, isScrollControlled: true, backgroundColor: AstraColors.surface,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
        builder: (ctx) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.55,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800))),
                AstraPill(label: ok ? 'OK' : 'EXIT ${r['exit_code']}', color: ok ? AstraColors.emerald : AstraColors.amber),
                IconButton(onPressed: () { Clipboard.setData(ClipboardData(text: out)); }, icon: const Icon(Icons.copy_rounded, size: 18)),
              ]),
              const SizedBox(height: 8),
              Expanded(child: Container(
                width: double.infinity, padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0xFF04070C), borderRadius: BorderRadius.circular(12), border: Border.all(color: AstraColors.border)),
                child: SingleChildScrollView(child: SelectableText(out, style: const TextStyle(fontFamily: 'monospace', fontSize: 12))),
              )),
            ]),
          ),
        ),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e'), backgroundColor: AstraColors.rose));
    } finally {
      if (mounted) setState(() => _runningId = null);
    }
  }

  Widget _tile((String, String, String, IconData, Color, String) c) {
    final busy = _runningId == c.$1;
    return Expanded(
      child: InkWell(
        onTap: busy ? null : () => _runCard(c.$1, c.$2, c.$6),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: AstraColors.surfaceAlt, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.$5.withAlpha(80))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(c.$4, color: c.$5, size: 18),
              const Spacer(),
              if (busy) SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: c.$5)),
            ]),
            const SizedBox(height: 8),
            Text(c.$2, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
            Text(c.$3, style: const TextStyle(fontSize: 11, color: AstraColors.textSecondary), maxLines: 1, overflow: TextOverflow.ellipsis),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AstraCard(
      borderColor: AstraColors.emerald.withAlpha(90),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Row(children: [
          Icon(Icons.bolt_rounded, color: AstraColors.emerald, size: 18),
          SizedBox(width: 6),
          Expanded(child: Text('1-Tap Control Center (No Coding)', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800))),
        ]),
        const SizedBox(height: 4),
        const Text('Tap any card to run safe diagnostics instantly on your VPS.', style: TextStyle(fontSize: 11.5, color: AstraColors.textSecondary)),
        const SizedBox(height: 10),
        Row(children: [_tile(_cards[0]), const SizedBox(width: 8), _tile(_cards[1])]),
        const SizedBox(height: 8),
        Row(children: [_tile(_cards[2]), const SizedBox(width: 8), _tile(_cards[3])]),
        const SizedBox(height: 8),
        Row(children: [_tile(_cards[4]), const SizedBox(width: 8), _tile(_cards[5])]),
      ]),
    );
  }
}

void showQuotaSheet(BuildContext context, AstraApi api, void Function(String url)? onOpenUrl) {
  showModalBottomSheet(
    context: context, isScrollControlled: true, useSafeArea: true, backgroundColor: AstraColors.bg,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 18),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 42, height: 4, margin: const EdgeInsets.only(bottom: 10), decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(4))),
            Flexible(child: SingleChildScrollView(child: AstraQuotaPanel(api: api, onOpenUrl: onOpenUrl))),
          ]),
        ),
      ),
    ),
  );
}
