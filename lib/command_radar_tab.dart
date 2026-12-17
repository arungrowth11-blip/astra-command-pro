import 'quota_control_panel.dart';
import 'v5_jobs_panel.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'api_client.dart';
import 'theme.dart';

class CommandRadarTab extends StatefulWidget {
  final AstraApi api;
  final Future<void> Function([String? url]) onOpenUrl;
  const CommandRadarTab({super.key, required this.api, required this.onOpenUrl});
  @override
  State<CommandRadarTab> createState() => _CommandRadarTabState();
}

class _CommandRadarTabState extends State<CommandRadarTab> {
  Map<String, dynamic>? _radar;
  List<Map<String, dynamic>> _builds = [];
  String _apkUrl = 'https://github.com/arungrowth11-blip/astra-command-pro/releases/latest';
  bool _loading = true, _auto = false;
  String? _error, _busySvc, _jobId;
  int _filter = 0;
  final TextEditingController _prompt = TextEditingController();
  String _jLabel = '', _jStatus = '', _jOut = '';
  Timer? _poll, _refresh;

  // Job progress tracking
  int _jobProgress = 0;
  String _jobStage = '';
  String _jobLastLines = '';
  DateTime? _jobHeartbeat;

  @override
  void initState() { super.initState(); _loadAll(); }

  @override
  void dispose() { _poll?.cancel(); _refresh?.cancel(); _prompt.dispose(); super.dispose(); }

  void _snack(String m, [Color c = AstraColors.emerald]) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), backgroundColor: c, duration: const Duration(seconds: 2)));
  }

  List<Map<String, dynamic>> _maps(dynamic v) =>
      v is List ? v.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList() : [];

  Future<void> _loadAll({bool silent = false}) async {
    if (!silent && mounted) setState(() { _loading = true; _error = null; });
    try {
      final r = await widget.api.fetchRadar();
      Map<String, dynamic>? b;
      try { b = await widget.api.fetchBuilds(); } catch (_) {}
      if (!mounted) return;
      setState(() {
        _radar = r; _error = null; _loading = false;
        if (b != null) {
          _apkUrl = (b['latest_apk_url'] ?? _apkUrl).toString();
          _builds = _maps(b['runs']);
        }
      });
    } catch (e) {
      if (mounted) setState(() { _error = '$e'; _loading = false; });
    }
  }

  Future<void> _svc(String kind, String name, String act) async {
    setState(() => _busySvc = '$kind:$name');
    try {
      final res = await widget.api.serviceAction(kind: kind, name: name, action: act);
      if (!mounted) return;
      final ok = res['ok'] == true;
      final out = (res['output'] ?? '').toString().trim();
      if (act == 'logs' || act == 'status') {
        _sheet('$name • ${act.toUpperCase()}', out.isEmpty ? '(no output)' : out);
      } else {
        _snack(ok ? '$name: $act OK' : '$name: $act failed', ok ? AstraColors.emerald : AstraColors.rose);
        if (out.isNotEmpty && !ok) _sheet('$name • error', out);
        await Future.delayed(const Duration(milliseconds: 900));
        await _loadAll(silent: true);
      }
    } catch (e) { _snack('Error: $e', AstraColors.rose); }
    finally { if (mounted) setState(() => _busySvc = null); }
  }

  Future<void> _runAuto(String mode, {String prompt = ''}) async {
    _poll?.cancel();
    setState(() { 
      _jLabel = mode.toUpperCase(); 
      _jStatus = 'starting'; 
      _jOut = 'Dispatching $mode...'; 
      _jobProgress = 0;
      _jobStage = 'starting';
      _jobLastLines = '';
      _jobHeartbeat = null;
    });
    try {
      final res = await widget.api.startAutonomous(mode, prompt: prompt);
      final id = (res['id'] ?? '').toString();
      if (id.isEmpty) throw Exception('No job id');
      if (!mounted) return;
      setState(() { _jobId = id; _jStatus = 'running'; _jOut = 'Job $id running...'; });
      _poll = Timer.periodic(const Duration(seconds: 2), (_) => _pollJob());
    } catch (e) {
      if (mounted) setState(() { _jStatus = 'error'; _jOut = 'Failed: $e'; });
    }
  }

  Future<void> _pollJob() async {
    final id = _jobId;
    if (id == null) return;
    try {
      final d = await widget.api.getJob(id);
      if (!mounted) return;
      final st = (d['status'] ?? 'running').toString();
      final out = (d['output'] ?? '').toString();
      final progress = (d['progress_pct'] as num?)?.toInt() ?? 0;
      final stage = (d['stage'] ?? '').toString();
      final lastLines = (d['last_lines'] ?? '').toString();
      final heartbeat = (d['heartbeat_ts'] as num?)?.toDouble();
      
      setState(() { 
        _jStatus = st; 
        if (out.isNotEmpty) _jOut = out; 
        _jobProgress = progress;
        _jobStage = stage;
        _jobLastLines = lastLines;
        _jobHeartbeat = heartbeat != null ? DateTime.fromMillisecondsSinceEpoch((heartbeat * 1000).round()) : null;
      });
      if (st != 'running') { _poll?.cancel(); _loadAll(silent: true); }
    } catch (_) {}
  }

  void _sheet(String title, String text) {
    showModalBottomSheet(
      context: context, isScrollControlled: true, backgroundColor: AstraColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false, initialChildSize: 0.72, maxChildSize: 0.94, minChildSize: 0.4,
        builder: (_, c) => Column(children: [
          Padding(padding: const EdgeInsets.fromLTRB(16, 12, 8, 6), child: Row(children: [
            Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14))),
            IconButton(onPressed: () { Clipboard.setData(ClipboardData(text: text)); _snack('Copied'); }, icon: const Icon(Icons.copy_rounded, size: 18)),
            IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded, size: 20)),
          ])),
          const Divider(height: 1),
          Expanded(child: SingleChildScrollView(controller: c, padding: const EdgeInsets.all(14), child: SelectableText(text, style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5, color: AstraColors.textSecondary)))),
        ]),
      ),
    );
  }

  Color _col(String st, [String sub = '']) => (st == 'failed' || sub == 'auto-restart' || st == 'down')
      ? AstraColors.rose : ((st == 'activating' || st == 'restarting') ? AstraColors.amber : (st == 'active' ? AstraColors.emerald : AstraColors.textMuted));

  @override
  Widget build(BuildContext context) {
    if (_loading && _radar == null) return const Center(child: CircularProgressIndicator(color: AstraColors.emerald));
    final r = _radar ?? const <String, dynamic>{};
    final sc = ((r['health_score'] as num?) ?? 0).toInt();
    final scCol = sc >= 90 ? AstraColors.emerald : (sc >= 70 ? AstraColors.amber : AstraColors.rose);
    final mem = (r['mem'] as Map?)?.cast<String, dynamic>() ?? const {};
    final disk = (r['disk'] as Map?)?.cast<String, dynamic>() ?? const {};
    final alerts = _maps(r['alerts']);
    final sysList = _maps(r['systemd']);
    final dockList = _maps(r['docker']);
    final daemList = _maps(r['daemons']);

    return RefreshIndicator(
      color: AstraColors.emerald,
      onRefresh: () => _loadAll(),
      child: ListView(padding: const EdgeInsets.fromLTRB(14, 12, 14, 28), children: [
        if (_error != null) ...[
          AstraCard(borderColor: AstraColors.rose, child: Row(children: [
            Expanded(child: Text('Radar error: $_error', style: const TextStyle(color: AstraColors.rose, fontSize: 12))),
            TextButton(onPressed: _loadAll, child: const Text('Retry')),
          ])),
          const SizedBox(height: 10),
        ],
        AstraQuotaPanel(api: widget.api, onOpenUrl: (u) { widget.onOpenUrl(u); }),
        const SizedBox(height: 12),
        AstraV5JobsPanel(api: widget.api),
        const SizedBox(height: 12),
        AstraQuickControlPanel(api: widget.api),
        const SizedBox(height: 12),
        AstraCard(borderColor: scCol.withAlpha(110), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.shield_rounded, color: scCol, size: 20), const SizedBox(width: 8),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${r['host'] ?? 'VPS'} • RADAR', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
              Text('${r['uptime'] ?? '-'} • Load ${r['load'] ?? '-'}', style: const TextStyle(fontSize: 11, color: AstraColors.textSecondary)),
            ])),
            AstraPill(label: '$sc/100', color: scCol),
            IconButton(visualDensity: VisualDensity.compact, onPressed: () {
              setState(() => _auto = !_auto);
              _refresh?.cancel();
              if (_auto) _refresh = Timer.periodic(const Duration(seconds: 15), (_) => _loadAll(silent: true));
              _snack(_auto ? 'Auto-refresh ON' : 'Auto-refresh OFF', AstraColors.cyan);
            }, icon: Icon(Icons.sync_rounded, size: 19, color: _auto ? AstraColors.cyan : AstraColors.textMuted)),
            IconButton(visualDensity: VisualDensity.compact, onPressed: _loadAll, icon: const Icon(Icons.refresh_rounded, size: 19)),
          ]),
          const SizedBox(height: 10),
          _bar('RAM', '${mem['used_gb'] ?? 0}/${mem['total_gb'] ?? 0}GB (${mem['pct'] ?? 0}%)', ((mem['pct'] as num?) ?? 0) / 100.0),
          const SizedBox(height: 6),
          _bar('DISK', '${disk['used_gb'] ?? 0}/${disk['total_gb'] ?? 0}GB (${disk['pct'] ?? 0}%)', ((disk['pct'] as num?) ?? 0) / 100.0),
        ])),
        if (alerts.isNotEmpty) ...[
          const SizedBox(height: 10),
          AstraCard(borderColor: AstraColors.rose.withAlpha(150), bgColor: AstraColors.rose.withAlpha(18), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${alerts.length} ALERTS', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: AstraColors.rose)),
            for (final a in alerts) Padding(padding: const EdgeInsets.only(top: 6), child: Row(children: [
              Expanded(child: Text('• ${a['msg']}', style: const TextStyle(fontSize: 12))),
              if ((a['target'] ?? '').toString().endsWith('.service')) _btn('Reset', AstraColors.amber, () => _svc('systemd', a['target'].toString(), 'reset-failed')),
            ])),
          ])),
        ],
        const SizedBox(height: 10),
        AstraCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('AUTONOMOUS COMMAND CENTER', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            _btn('Full Audit', AstraColors.cyan, () => _runAuto('audit')),
            _btn('Auto-Heal', AstraColors.emerald, () => _runAuto('heal')),
            _btn('Zero-VPN ON', AstraColors.cyan, () => _runAuto('zero_vpn')),
            _btn('Guarded Deploy', AstraColors.amber, () => _runAuto('guarded_deploy')),
            _btn('Build APK', AstraColors.emerald, () => _runAuto('trigger_build')),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: TextField(controller: _prompt, style: const TextStyle(fontSize: 13), decoration: const InputDecoration(hintText: 'OpenClaw autonomous task...', isDense: true))),
            const SizedBox(width: 8),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AstraColors.cyan, foregroundColor: Colors.black),
              onPressed: () { final p = _prompt.text.trim(); _runAuto('openclaw', prompt: p.isEmpty ? 'Review /home/ubuntu/astra-command-pro and /home/ubuntu/astra-engine and report fixes.' : p); },
              child: const Text('Run', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ]),
          if (_jStatus.isNotEmpty) ...[
            const SizedBox(height: 10),
            // Job Progress Card
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: AstraColors.bg, borderRadius: BorderRadius.circular(12), border: Border.all(color: AstraColors.border)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text('$_jLabel • $_jStatus', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
                  if (_jobProgress > 0) ...[
                    const SizedBox(width: 12),
                    SizedBox(width: 80, child: Text('$_jobProgress%', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AstraColors.emerald))),
                  ],
                ]),
                const SizedBox(height: 8),
                // Progress bar
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: _jobProgress > 0 ? _jobProgress / 100.0 : null,
                    minHeight: 6,
                    backgroundColor: AstraColors.surfaceAlt,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      _jStatus == 'done' ? AstraColors.emerald : 
                      _jStatus == 'error' ? AstraColors.rose : AstraColors.cyan),
                  ),
                ),
                if (_jobStage.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text('Stage: $_jobStage', style: const TextStyle(fontSize: 11, color: AstraColors.textSecondary)),
                ],
                const SizedBox(height: 10),
                Row(children: [
                  if (_jStatus == 'running' && _jobId != null) 
                    _btn('Kill', AstraColors.rose, () async { 
                      await widget.api.killJob(_jobId!); 
                      _poll?.cancel(); 
                      if (mounted) setState(() => _jStatus = 'killed'); 
                    }),
                  const SizedBox(width: 6),
                  _btn('Full Log', AstraColors.textSecondary, () => _sheet('$_jLabel ($_jStatus)', _jOut)),
                  const Spacer(),
                  if (_jobHeartbeat != null)
                    Text('Updated: ${_formatTime(_jobHeartbeat!)}', style: const TextStyle(fontSize: 10, color: AstraColors.textMuted)),
                ]),
                if (_jobLastLines.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const Divider(height: 1),
                  const SizedBox(height: 4),
                  Text('Live Output:', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AstraColors.textSecondary)),
                  const SizedBox(height: 4),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 120),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        _jobLastLines,
                        style: const TextStyle(fontFamily: 'monospace', fontSize: 10.5, color: AstraColors.textSecondary),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            ),
          ],
        ])),
        const SizedBox(height: 10),
        AstraCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [const Expanded(child: Text('APK BUILDS & RELEASES', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12))), _btn('Latest APK', AstraColors.emerald, () => widget.onOpenUrl(_apkUrl))]),
          for (final b in _builds.take(4)) Padding(padding: const EdgeInsets.only(top: 6), child: InkWell(
            onTap: () { final u = (b['url'] ?? '').toString(); if (u.isNotEmpty) widget.onOpenUrl(u); },
            child: Row(children: [
              Expanded(child: Text((b['displayTitle'] ?? 'Build').toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
              Text((b['conclusion'] ?? b['status'] ?? '').toString(), style: const TextStyle(fontSize: 10.5, color: AstraColors.textMuted)),
            ]),
          )),
        ])),
        const SizedBox(height: 10),
        Wrap(spacing: 6, children: [
          _fChip(0, 'All (${sysList.length + dockList.length + daemList.length})'),
          _fChip(1, 'Systemd (${sysList.length})'),
          _fChip(2, 'Docker (${dockList.length})'),
          _fChip(3, 'Ports (${daemList.length})'),
        ]),
        const SizedBox(height: 8),
        if (_filter == 0 || _filter == 1) for (final s in sysList) _unitCard('systemd', (s['name'] ?? '').toString(), (s['active'] ?? '').toString(), (s['sub'] ?? '').toString()),
        if (_filter == 0 || _filter == 2) for (final d in dockList) _unitCard('docker', (d['name'] ?? '').toString(), (d['active'] ?? '').toString(), (d['status'] ?? '').toString()),
        if (_filter == 0 || _filter == 3) AstraCard(child: Column(children: [
          for (final p in daemList) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [
            Expanded(child: Text('${p['name']} :${p['port']}', style: const TextStyle(fontSize: 12))),
            AstraPill(label: (p['active'] ?? 'down').toString().toUpperCase(), color: _col((p['active'] ?? '').toString())),
          ])),
        ])),
      ]),
    );
  }

  String _formatTime(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt).inSeconds;
    if (diff < 60) return '${diff}s ago';
    if (diff < 3600) return '${diff ~/ 60}m ago';
    return '${diff ~/ 3600}h ago';
  }

  Widget _bar(String l, String d, double p) {
    final c = p.clamp(0.0, 1.0);
    final col = c >= 0.85 ? AstraColors.rose : (c >= 0.70 ? AstraColors.amber : AstraColors.emerald);
    return Column(children: [
      Row(children: [Text(l, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)), const Spacer(), Text(d, style: const TextStyle(fontSize: 11, color: AstraColors.textSecondary))]),
      const SizedBox(height: 3),
      ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: c, minHeight: 5, backgroundColor: AstraColors.surfaceAlt, valueColor: AlwaysStoppedAnimation<Color>(col))),
    ]);
  }

  Widget _fChip(int i, String l) => ChoiceChip(selected: _filter == i, label: Text(l, style: const TextStyle(fontSize: 11)), onSelected: (_) => setState(() => _filter = i));

  Widget _btn(String l, Color c, VoidCallback tap) => InkWell(
    onTap: tap, borderRadius: BorderRadius.circular(8),
    child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), decoration: BoxDecoration(color: c.withAlpha(24), borderRadius: BorderRadius.circular(8), border: Border.all(color: c.withAlpha(95))), child: Text(l, style: TextStyle(color: c, fontSize: 11.5, fontWeight: FontWeight.w700))),
  );

  Widget _unitCard(String kind, String name, String act, String sub) {
    final col = _col(act, sub);
    final busy = _busySvc == '$kind:$name';
    return Padding(padding: const EdgeInsets.only(bottom: 8), child: AstraCard(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text(name.replaceAll('.service', ''), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13))),
        AstraPill(label: sub.isNotEmpty && kind == 'systemd' ? '$act ($sub)' : (sub.isNotEmpty ? sub : act), color: col),
      ]),
      const SizedBox(height: 8),
      if (busy) const LinearProgressIndicator(minHeight: 2, color: AstraColors.cyan)
      else Wrap(spacing: 6, children: [
        _btn('Logs', AstraColors.cyan, () => _svc(kind, name, 'logs')),
        _btn('Restart', AstraColors.amber, () => _svc(kind, name, 'restart')),
        _btn(act == 'active' ? 'Stop' : 'Start', act == 'active' ? AstraColors.rose : AstraColors.emerald, () => _svc(kind, name, act == 'active' ? 'stop' : 'start')),
        if (act == 'failed' && kind == 'systemd') _btn('Reset', AstraColors.textSecondary, () => _svc(kind, name, 'reset-failed')),
      ]),
    ])));
  }
}
