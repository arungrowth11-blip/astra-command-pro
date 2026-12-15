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
