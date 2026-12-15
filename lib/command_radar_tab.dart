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
  String _latestApkUrl = 'https://github.com/arungrowth11-blip/astra-command-pro/releases/latest';
  bool _loading = true;
  String? _error;
  int _filter = 0;
  bool _autoRefresh = false;
  String? _busyService;
  final TextEditingController _agentPrompt = TextEditingController();
  String? _jobId;
  String _jobLabel = '';
  String _jobStatus = '';
  String _jobOutput = '';
  Timer? _pollTimer;
  Timer? _refreshTimer;

  @override
  void initState() { super.initState(); _loadAll(); }

  @override
  void dispose() { _pollTimer?.cancel(); _refreshTimer?.cancel(); _agentPrompt.dispose(); super.dispose(); }

  void _snack(String msg, [Color c = AstraColors.emerald]) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), backgroundColor: c, duration: const Duration(seconds: 2)));
  }

  void _toggleAutoRefresh() {
    setState(() => _autoRefresh = !_autoRefresh);
    _refreshTimer?.cancel();
    if (_autoRefresh) {
      _refreshTimer = Timer.periodic(const Duration(seconds: 15), (_) => _loadAll(silent: true));
      _snack('Auto-refresh ON (15s)', AstraColors.cyan);
    } else {
      _snack('Auto-refresh OFF', AstraColors.textMuted);
    }
  }

  Future<void> _loadAll({bool silent = false}) async {
    if (!silent && mounted) setState(() { _loading = true; _error = null; });
    try {
      final radar = await widget.api.fetchRadar();
      Map<String, dynamic>? bData;
      try { bData = await widget.api.fetchBuilds(); } catch (_) {}
      if (!mounted) return;
      setState(() {
        _radar = radar; _error = null; _loading = false;
        if (bData != null) {
          _latestApkUrl = (bData['latest_apk_url'] ?? _latestApkUrl).toString();
          _builds = ((bData['runs'] as List?) ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() { _error = e.toString(); _loading = false; });
    }
  }

  Future<void> _runServiceAction(String kind, String name, String action) async {
    setState(() => _busyService = '$kind:$name');
    try {
      final res = await widget.api.serviceAction(kind: kind, name: name, action: action);
      if (!mounted) return;
      final ok = res['ok'] == true;
      final out = (res['output'] ?? '').toString().trim();
      if (action == 'logs' || action == 'status') {
        _showOutputSheet('$name — ${action.toUpperCase()}', out.isEmpty ? '(no output)' : out);
      } else {
        _snack(ok ? '$name: $action OK' : '$name: $action failed', ok ? AstraColors.emerald : AstraColors.rose);
        if (out.isNotEmpty && !ok) _showOutputSheet('$name — error', out);
        await Future.delayed(const Duration(milliseconds: 900));
        await _loadAll(silent: true);
      }
    } catch (e) { _snack('Action error: $e', AstraColors.rose); }
    finally { if (mounted) setState(() => _busyService = null); }
  }

  Future<void> _startAutonomous(String mode, {String prompt = ''}) async {
    _pollTimer?.cancel();
    setState(() { _jobLabel = mode.toUpperCase(); _jobStatus = 'starting'; _jobOutput = 'Dispatching $mode...'; });
    try {
      final res = await widget.api.startAutonomous(mode, prompt: prompt);
      final id = (res['id'] ?? '').toString();
      if (id.isEmpty) throw Exception('No job id');
      if (!mounted) return;
      setState(() { _jobId = id; _jobStatus = 'running'; _jobOutput = 'Job $id running ($mode)...'; });
      _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) => _pollJob());
    } catch (e) {
      if (!mounted) return;
      setState(() { _jobStatus = 'error'; _jobOutput = 'Failed: $e'; });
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
      setState(() { _jobStatus = st; if (out.isNotEmpty) _jobOutput = out; });
      if (st != 'running') { _pollTimer?.cancel(); _loadAll(silent: true); }
    } catch (_) {}
  }

  Future<void> _killActiveJob() async {
    final id = _jobId;
    if (id == null) return;
    await widget.api.killJob(id);
    _pollTimer?.cancel();
    if (!mounted) return;
    setState(() => _jobStatus = 'killed');
    _snack('Job stopped', AstraColors.amber);
  }

  void _showOutputSheet(String title, String text) {
    showModalBottomSheet(
      context: context, isScrollControlled: true, backgroundColor: AstraColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false, initialChildSize: 0.72, maxChildSize: 0.94, minChildSize: 0.4,
        builder: (_, ctrl) => Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
            child: Row(children: [
              Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14))),
              IconButton(onPressed: () { Clipboard.setData(ClipboardData(text: text)); _snack('Copied'); }, icon: const Icon(Icons.copy_rounded, size: 18)),
              IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded, size: 20)),
            ]),
          ),
          const Divider(height: 1),
          Expanded(child: SingleChildScrollView(controller: ctrl, padding: const EdgeInsets.all(14), child: SelectableText(text, style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5, height: 1.4, color: AstraColors.textSecondary)))),
        ]),
      ),
    );
  }

  Color _stateColor(String st, [String sub = '']) {
    if (st == 'failed' || sub == 'auto-restart' || st == 'down') return AstraColors.rose;
    if (st == 'activating' || st == 'restarting') return AstraColors.amber;
    if (st == 'active') return AstraColors.emerald;
    return AstraColors.textMuted;
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _radar == null) return const Center(child: CircularProgressIndicator(color: AstraColors.emerald));
    final r = _radar ?? const <String, dynamic>{};
    final score = ((r['health_score'] as num?) ?? 0).toInt();
    final scoreColor = score >= 90 ? AstraColors.emerald : (score >= 70 ? AstraColors.amber : AstraColors.rose);
    final mem = (r['mem'] as Map?)?.cast<String, dynamic>() ?? const {};
    final disk = (r['disk'] as Map?)?.cast<String, dynamic>() ?? const {};
    final alerts = ((r['alerts'] as List?) ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
    final sysList = ((r['systemd'] as List?) ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
    final dockList = ((r['docker'] as List?) ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
    final daemList = ((r['daemons'] as List?) ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();

    return RefreshIndicator(
      color: AstraColors.emerald,
      onRefresh: () => _loadAll(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
        children: [
          if (_error != null) ...[
            AstraCard(borderColor: AstraColors.rose, child: Row(children: [
              const Icon(Icons.error_rounded, color: AstraColors.rose), const SizedBox(width: 10),
              Expanded(child: Text('Radar error: $_error', style: const TextStyle(color: AstraColors.rose, fontSize: 12))),
              TextButton(onPressed: _loadAll, child: const Text('Retry')),
            ])),
            const SizedBox(height: 12),
          ],
          AstraCard(
            borderColor: scoreColor.withAlpha(110),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(Icons.shield_rounded, color: scoreColor, size: 20), const SizedBox(width: 8),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${r['host'] ?? 'VPS'} • AUTONOMOUS RADAR', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                  Text('${r['uptime'] ?? '-'} • Load ${r['load'] ?? '-'} • ${r['cron_count'] ?? 0} crons', style: const TextStyle(fontSize: 11, color: AstraColors.textSecondary)),
                ])),
                AstraPill(label: '$score/100', color: scoreColor),
                IconButton(visualDensity: VisualDensity.compact, onPressed: _toggleAutoRefresh, icon: Icon(Icons.sync_rounded, size: 19, color: _autoRefresh ? AstraColors.cyan : AstraColors.textMuted)),
                IconButton(visualDensity: VisualDensity.compact, onPressed: _loadAll, icon: const Icon(Icons.refresh_rounded, size: 19)),
              ]),
              const SizedBox(height: 12),
              _metricBar(Icons.memory_rounded, 'RAM', '${mem['used_gb'] ?? 0} / ${mem['total_gb'] ?? 0} GB (${mem['pct'] ?? 0}%)', ((mem['pct'] as num?) ?? 0).toDouble() / 100.0),
              const SizedBox(height: 8),
              _metricBar(Icons.storage_rounded, 'DISK', '${disk['used_gb'] ?? 0} / ${disk['total_gb'] ?? 0} GB (${disk['pct'] ?? 0}%)', ((disk['pct'] as num?) ?? 0).toDouble() / 100.0),
            ]),
          ),
          if (alerts.isNotEmpty) ...[
            const SizedBox(height: 12),
            AstraCard(
              borderColor: AstraColors.rose.withAlpha(150), bgColor: AstraColors.rose.withAlpha(18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [const Icon(Icons.warning_amber_rounded, color: AstraColors.rose, size: 18), const SizedBox(width: 6), Text('${alerts.length} ACTIVE ALERTS', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: AstraColors.rose))]),
                const SizedBox(height: 8),
                for (final a in alerts) Padding(padding: const EdgeInsets.only(bottom: 6), child: Row(children: [
                  Expanded(child: Text('• ${a['msg']}', style: const TextStyle(fontSize: 12))),
                  if ((a['target'] ?? '').toString().endsWith('.service')) ...[
                    _miniBtn('Logs', AstraColors.cyan, () => _runServiceAction('systemd', a['target'].toString(), 'logs')),
                    const SizedBox(width: 6),
                    _miniBtn('Reset', AstraColors.amber, () => _runServiceAction('systemd', a['target'].toString(), 'reset-failed')),
                  ],
                ])),
              ]),
            ),
          ],
          const SizedBox(height: 12),
          AstraCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Row(children: [Icon(Icons.smart_toy_rounded, color: AstraColors.cyan, size: 18), SizedBox(width: 8), Text('AUTONOMOUS COMMAND CENTER', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12))]),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              _actionChip('Full Audit', Icons.fact_check_rounded, AstraColors.cyan, () => _startAutonomous('audit')),
              _actionChip('Auto-Heal', Icons.auto_fix_high_rounded, AstraColors.emerald, () => _startAutonomous('heal')),
              _actionChip('Zero-VPN ON', Icons.public_rounded, AstraColors.cyan, () => _startAutonomous('zero_vpn')),
              _actionChip('Guarded Deploy', Icons.shield_rounded, AstraColors.amber, () => _startAutonomous('guarded_deploy')),
              _actionChip('Build APK', Icons.rocket_launch_rounded, AstraColors.emerald, () => _startAutonomous('trigger_build')),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: TextField(controller: _agentPrompt, style: const TextStyle(fontSize: 13), decoration: const InputDecoration(hintText: 'OpenClaw autonomous task...', isDense: true))),
              const SizedBox(width: 8),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: AstraColors.cyan, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                onPressed: () {
                  final p = _agentPrompt.text.trim();
                  _startAutonomous('openclaw', prompt: p.isEmpty ? 'Review /home/ubuntu/astra-command-pro and /home/ubuntu/astra-engine plus /home/ubuntu/astra_audit_report.md and report top fixes.' : p);
                },
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: const Text('Run', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ]),
            if (_jobStatus.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity, padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: AstraColors.bg, borderRadius: BorderRadius.circular(12), border: Border.all(color: AstraColors.border)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    AstraPill(label: '$_jobLabel • $_jobStatus', color: _jobStatus == 'done' ? AstraColors.emerald : (_jobStatus == 'running' || _jobStatus == 'starting' ? AstraColors.cyan : AstraColors.rose)),
                    const Spacer(),
                    if (_jobStatus == 'running') _miniBtn('Kill', AstraColors.rose, _killActiveJob),
                    const SizedBox(width: 6),
                    _miniBtn('Full', AstraColors.textSecondary, () => _showOutputSheet('$_jobLabel ($_jobStatus)', _jobOutput)),
                  ]),
                  const SizedBox(height: 8),
                  ConstrainedBox(constraints: const BoxConstraints(maxHeight: 150), child: SingleChildScrollView(child: SelectableText(_jobOutput, style: const TextStyle(fontFamily: 'monospace', fontSize: 11, color: AstraColors.textSecondary)))),
                ]),
              ),
            ],
          ])),
          const SizedBox(height: 12),
          AstraCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.build_rounded, color: AstraColors.emerald, size: 17), const SizedBox(width: 8),
              const Expanded(child: Text('APK BUILDS & RELEASES', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12))),
              _miniBtn('Latest APK', AstraColors.emerald, () => widget.onOpenUrl(_latestApkUrl)),
            ]),
            const SizedBox(height: 8),
            for (final b in _builds.take(4)) Padding(
              padding: const EdgeInsets.only(top: 6),
              child: InkWell(
                onTap: () { final u = (b['url'] ?? '').toString(); if (u.isNotEmpty) widget.onOpenUrl(u); },
                child: Row(children: [
                  Icon(b['conclusion'] == 'success' ? Icons.check_circle_rounded : (b['status'] == 'in_progress' || b['status'] == 'queued' ? Icons.sync_rounded : Icons.error_rounded), size: 15, color: b['conclusion'] == 'success' ? AstraColors.emerald : (b['status'] == 'in_progress' || b['status'] == 'queued' ? AstraColors.amber : AstraColors.rose)),
                  const SizedBox(width: 8),
                  Expanded(child: Text((b['displayTitle'] ?? 'Build').toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
                  const SizedBox(width: 6),
                  Text((b['conclusion'] ?? b['status'] ?? '').toString(), style: const TextStyle(fontSize: 10.5, color: AstraColors.textMuted)),
                ]),
              ),
            ),
          ])),
          const SizedBox(height: 14),
          SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
            _filterChip(0, 'All (${sysList.length + dockList.length + daemList.length})'), const SizedBox(width: 6),
            _filterChip(1, 'Systemd (${sysList.length})'), const SizedBox(width: 6),
            _filterChip(2, 'Docker (${dockList.length})'), const SizedBox(width: 6),
            _filterChip(3, 'Ports (${daemList.length})'),
          ])),
          const SizedBox(height: 10),
          if (_filter == 0 || _filter == 1) ...[_sectionLabel('SYSTEMD SERVICES', Icons.dns_rounded), for (final s in sysList) _systemdCard(s)],
          if (_filter == 0 || _filter == 2) ...[const SizedBox(height: 6), _sectionLabel('DOCKER CONTAINERS', Icons.terminal_rounded), for (final d in dockList) _dockerCard(d)],
          if (_filter == 0 || _filter == 3) ...[
            const SizedBox(height: 6), _sectionLabel('CORE DAEMONS & PORTS', Icons.lan_rounded),
            AstraCard(child: Column(children: [
              for (final p in daemList) Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Row(children: [
                Container(width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, color: _stateColor((p['active'] ?? '').toString()))),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${p['name']}  :${p['port']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                  Text((p['desc'] ?? '').toString(), style: const TextStyle(fontSize: 11, color: AstraColors.textMuted)),
                ])),
                AstraPill(label: (p['active'] ?? 'down').toString().toUpperCase(), color: _stateColor((p['active'] ?? '').toString())),
              ])),
            ])),
          ],
        ],
      ),
    );
  }

  Widget _metricBar(IconData icon, String label, String detail, double pct) {
    final c = pct.clamp(0.0, 1.0);
    final col = c >= 0.85 ? AstraColors.rose : (c >= 0.70 ? AstraColors.amber : AstraColors.emerald);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [Icon(icon, size: 14, color: col), const SizedBox(width: 6), Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)), const Spacer(), Text(detail, style: const TextStyle(fontSize: 11, color: AstraColors.textSecondary))]),
      const SizedBox(height: 5),
      ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: c, minHeight: 6, backgroundColor: AstraColors.surfaceAlt, valueColor: AlwaysStoppedAnimation<Color>(col))),
    ]);
  }

  Widget _sectionLabel(String title, IconData icon) => Padding(padding: const EdgeInsets.only(bottom: 8, top: 4), child: Row(children: [Icon(icon, size: 14, color: AstraColors.textSecondary), const SizedBox(width: 6), Text(title, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AstraColors.textSecondary))]));

  Widget _filterChip(int idx, String label) {
    final sel = _filter == idx;
    return ChoiceChip(selected: sel, label: Text(label, style: const TextStyle(fontSize: 11.5)), selectedColor: AstraColors.emerald.withAlpha(45), backgroundColor: AstraColors.surface, side: BorderSide(color: sel ? AstraColors.emerald : AstraColors.border), onSelected: (_) => setState(() => _filter = idx));
  }

  Widget _actionChip(String label, IconData icon, Color color, VoidCallback onTap) => InkWell(
    onTap: onTap, borderRadius: BorderRadius.circular(12),
    child: Container(padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8), decoration: BoxDecoration(color: color.withAlpha(24), borderRadius: BorderRadius.circular(12), border: Border.all(color: color.withAlpha(110))), child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 15, color: color), const SizedBox(width: 6), Text(label, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700))])),
  );

  Widget _miniBtn(String label, Color color, VoidCallback onTap) => InkWell(
    onTap: onTap, borderRadius: BorderRadius.circular(8),
    child: Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5), decoration: BoxDecoration(color: color.withAlpha(24), borderRadius: BorderRadius.circular(8), border: Border.all(color: color.withAlpha(90))), child: Text(label, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700))),
  );

  Widget _systemdCard(Map<String, dynamic> s) {
    final name = (s['name'] ?? '').toString(); final active = (s['active'] ?? 'unknown').toString(); final sub = (s['sub'] ?? '').toString(); final desc = (s['desc'] ?? '').toString(); final memMb = s['mem_mb'];
    final col = _stateColor(active, sub); final busy = _busyService == 'systemd:$name';
    return Padding(padding: const EdgeInsets.only(bottom: 8), child: AstraCard(padding: const EdgeInsets.all(12), borderColor: active == 'failed' || sub == 'auto-restart' ? AstraColors.rose.withAlpha(160) : AstraColors.border, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Container(width: 9, height: 9, decoration: BoxDecoration(shape: BoxShape.circle, color: col)), const SizedBox(width: 8),
        Expanded(child: Text(name.replaceAll('.service', ''), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13))),
        if (memMb != null) ...[Text('${memMb}MB', style: const TextStyle(fontSize: 11, color: AstraColors.textMuted)), const SizedBox(width: 8)],
        AstraPill(label: sub.isNotEmpty ? '$active ($sub)' : active, color: col),
      ]),
      if (desc.isNotEmpty) ...[const SizedBox(height: 4), Text(desc, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: AstraColors.textSecondary))],
      const SizedBox(height: 8),
      if (busy) const LinearProgressIndicator(minHeight: 2, color: AstraColors.cyan)
      else Wrap(spacing: 6, runSpacing: 6, children: [
        _miniBtn('Logs', AstraColors.cyan, () => _runServiceAction('systemd', name, 'logs')),
        _miniBtn('Restart', AstraColors.amber, () => _runServiceAction('systemd', name, 'restart')),
        if (active == 'active') _miniBtn('Stop', AstraColors.rose, () => _runServiceAction('systemd', name, 'stop'))
        else _miniBtn('Start', AstraColors.emerald, () => _runServiceAction('systemd', name, 'start')),
        if (active == 'failed') _miniBtn('Reset', AstraColors.textSecondary, () => _runServiceAction('systemd', name, 'reset-failed')),
      ]),
    ])));
  }

  Widget _dockerCard(Map<String, dynamic> d) {
    final name = (d['name'] ?? '').toString(); final active = (d['active'] ?? 'exited').toString(); final status = (d['status'] ?? '').toString();
    final col = _stateColor(active); final busy = _busyService == 'docker:$name';
    return Padding(padding: const EdgeInsets.only(bottom: 8), child: AstraCard(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [Container(width: 9, height: 9, decoration: BoxDecoration(shape: BoxShape.circle, color: col)), const SizedBox(width: 8), Expanded(child: Text(name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13))), AstraPill(label: status, color: col)]),
      const SizedBox(height: 8),
      if (busy) const LinearProgressIndicator(minHeight: 2, color: AstraColors.cyan)
      else Wrap(spacing: 6, children: [
        _miniBtn('Logs', AstraColors.cyan, () => _runServiceAction('docker', name, 'logs')),
        _miniBtn('Restart', AstraColors.amber, () => _runServiceAction('docker', name, 'restart')),
        if (active == 'active') _miniBtn('Stop', AstraColors.rose, () => _runServiceAction('docker', name, 'stop'))
        else _miniBtn('Start', AstraColors.emerald, () => _runServiceAction('docker', name, 'start')),
      ]),
    ])));
  }
}
