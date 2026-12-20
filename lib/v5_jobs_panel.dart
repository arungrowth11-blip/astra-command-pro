import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'api_client.dart';
import 'theme.dart';

class AstraV5JobsPanel extends StatefulWidget {
  final AstraApi api;
  const AstraV5JobsPanel({super.key, required this.api});
  @override
  State<AstraV5JobsPanel> createState() => _AstraV5JobsPanelState();
}

class _AstraV5JobsPanelState extends State<AstraV5JobsPanel> {
  List<Map<String, dynamic>> _jobs = const [];
  List<Map<String, dynamic>> _repos = const [];
  Timer? _pollTimer;
  int _crashes = 0, _ciFixes = 0;
  bool _loading = true;
  String? _busyId, _err;

  @override
  void initState() { super.initState(); _load(); }

  @override
  void dispose() { _pollTimer?.cancel(); super.dispose(); }

  void _syncPolling() {
    final active = _jobs.any((j) => '${j['status']}' == 'running' || '${j['status']}' == 'queued');
    if (active && _pollTimer == null) {
      _pollTimer = Timer.periodic(const Duration(seconds: 5), (_) { if (mounted) _load(silent: true); });
    } else if (!active && _pollTimer != null) {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() { _loading = true; _err = null; });
    try {
      final res = await Future.wait<Map<String, dynamic>>([
        widget.api.fetchV5Jobs(limit: 8),
        widget.api.fetchV5Sentinel(),
      ]);
      final jl = ((res[0]['jobs'] as List?) ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
      final cr = ((res[1]['crashes'] as List?) ?? const []).length;
      final ci = ((res[1]['ci_autofixes'] as List?) ?? const []).length;
      if (_repos.isEmpty) {
        try {
          final rr = await widget.api.fetchV5Repos();
          _repos = ((rr['repos'] as List?) ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
        } catch (_) {}
      }
      if (mounted) {
        setState(() { _jobs = jl; _crashes = cr; _ciFixes = ci; _loading = false; _err = null; });
        _syncPolling();
      }
    } catch (e) {
      if (mounted && !silent) setState(() { _err = '$e'; _loading = false; });
    }
  }

  Color _stColor(String s) {
    switch (s) {
      case 'ready': return AstraColors.amber;
      case 'applied': return AstraColors.emerald;
      case 'rolled_back': return AstraColors.amber;
      case 'running': case 'queued': return AstraColors.cyan;
      case 'failed': return AstraColors.rose;
      default: return AstraColors.textMuted;
    }
  }

  void _snack(String msg, Color col) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), backgroundColor: col));
  }

  Future<bool> _confirm(String title, String body, String okLabel, Color okBg) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AstraColors.surface,
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: okBg, foregroundColor: Colors.black), onPressed: () => Navigator.pop(ctx, true), child: Text(okLabel)),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _act(String id, bool isApply) async {
    if (isApply && !await _confirm('Apply Build $id?', 'Verified sandbox diff will be applied live with backup and 6s canary rollback watch.', 'Apply Live', AstraColors.emerald)) return;
    setState(() => _busyId = id);
    try {
      final r = isApply ? await widget.api.applyV5Job(id) : await widget.api.discardV5Job(id);
      _snack('${r['message'] ?? (r['ok'] == true ? 'Done' : 'Failed')}', r['ok'] == true ? AstraColors.emerald : AstraColors.rose);
      await _load();
    } catch (e) { _snack('Action error: $e', AstraColors.rose); }
    finally { if (mounted) setState(() => _busyId = null); }
  }

  Future<void> _rollback(String id) async {
    if (!await _confirm('Rollback Build $id?', 'Restore backed-up files, remove newly created files from this build, and restart the service?', 'Rollback Now', AstraColors.amber)) return;
    setState(() => _busyId = id);
    try {
      final r = await widget.api.rollbackV5Job(id);
      _snack('${r['message'] ?? 'Rollback finished'}', r['ok'] == true ? AstraColors.amber : AstraColors.rose);
      await _load();
    } catch (e) { _snack('Rollback error: $e', AstraColors.rose); }
    finally { if (mounted) setState(() => _busyId = null); }
  }

  Future<void> _promotePlan(Map<String, dynamic> detail, String planText) async {
    final repoArg = '${detail['repo'] ?? detail['repo_name'] ?? ''}'.trim();
    final baseTask = '${detail['task'] ?? ''}'.trim();
    if (repoArg.isEmpty || baseTask.isEmpty) { _snack('Missing repo or task', AstraColors.rose); return; }
    if (!await _confirm('Start Build from Plan?', 'Launch an isolated sandbox /build on ${detail['repo_name'] ?? repoArg} using this plan?', 'Start Build', AstraColors.emerald)) return;
    String fullTask = planText.trim().isNotEmpty ? '$baseTask\n\nApproved Plan:\n${planText.trim()}' : baseTask;
    if (fullTask.length > 1800) fullTask = fullTask.substring(0, 1800);
    setState(() => _busyId = '${detail['id'] ?? ''}');
    try {
      final r = await widget.api.startV5Job(repo: repoArg, task: fullTask, mode: 'build');
      _snack('${r['message'] ?? 'Build started'}', r['ok'] == true ? AstraColors.emerald : AstraColors.amber);
      await _load();
    } catch (e) { _snack('Start build error: $e', AstraColors.rose); }
    finally { if (mounted) setState(() => _busyId = null); }
  }

  Future<void> _openLauncher() async {
    final repoList = _repos.isNotEmpty ? _repos : const [
      {'id': 'astra-engine', 'label': 'astra-engine'},
      {'id': 'astra-ops', 'label': 'astra-ops'},
      {'id': 'astra-gateway', 'label': 'astra-gateway'},
      {'id': 'astra-command-pro', 'label': 'astra-command-pro'},
    ];
    String selRepo = '${repoList.first['id']}';
    String mode = 'plan';
    bool sending = false;
    String? errTxt;
    final ctrl = TextEditingController();
    await showModalBottomSheet(
      context: context, isScrollControlled: true, useSafeArea: true, backgroundColor: AstraColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => StatefulBuilder(builder: (ctx, setM) => Padding(
        padding: EdgeInsets.fromLTRB(14, 12, 14, MediaQuery.of(ctx).viewInsets.bottom + 14),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.rocket_launch_rounded, color: AstraColors.emerald, size: 18), const SizedBox(width: 8),
            const Expanded(child: Text('Launch v5 Autonomous Job', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5))),
            IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded, size: 19)),
          ]),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            value: selRepo, dropdownColor: AstraColors.surfaceAlt,
            decoration: const InputDecoration(labelText: 'Target Repository'),
            items: repoList.map((r) => DropdownMenuItem<String>(value: '${r['id']}', child: Text('${r['label'] ?? r['id']}'))).toList(),
            onChanged: sending ? null : (v) { if (v != null) setM(() => selRepo = v); },
          ),
          const SizedBox(height: 10),
          Row(children: [
            ChoiceChip(label: const Text('PLAN (Read-only)'), selected: mode == 'plan', onSelected: sending ? null : (_) => setM(() => mode = 'plan')),
            const SizedBox(width: 8),
            ChoiceChip(label: const Text('BUILD (Sandbox)'), selected: mode == 'build', onSelected: sending ? null : (_) => setM(() => mode = 'build')),
          ]),
          const SizedBox(height: 10),
          TextField(
            controller: ctrl, minLines: 3, maxLines: 6, keyboardType: TextInputType.multiline,
            decoration: const InputDecoration(hintText: 'Describe exact feature or bugfix (6+ chars)...'),
          ),
          if (errTxt != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(errTxt!, style: const TextStyle(color: AstraColors.rose, fontSize: 12))),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: AstraColors.emerald, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 12)),
              onPressed: sending ? null : () async {
                final task = ctrl.text.trim();
                if (task.length < 6) { setM(() => errTxt = 'Enter at least 6 characters.'); return; }
                setM(() { sending = true; errTxt = null; });
                try {
                  final r = await widget.api.startV5Job(repo: selRepo, task: task, mode: mode);
                  if (ctx.mounted) Navigator.pop(ctx);
                  _snack('${r['message'] ?? 'Started'}', r['ok'] == true ? AstraColors.emerald : AstraColors.amber);
                  await _load();
                } catch (e) { setM(() { sending = false; errTxt = '$e'; }); }
              },
              icon: sending ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black)) : const Icon(Icons.play_arrow_rounded),
              label: Text(sending ? 'Starting...' : 'Start ${mode.toUpperCase()} Job', style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          ),
        ]),
      )),
    );
    ctrl.dispose();
  }

  Future<void> _openPlan(Map<String, dynamic> j) async {
    final id = '${j['id'] ?? ''}';
    setState(() => _busyId = id);
    Map<String, dynamic> detail = j;
    try {
      final r = await widget.api.fetchV5JobDetail(id);
      if (r['job'] is Map) detail = Map<String, dynamic>.from(r['job'] as Map);
    } catch (_) {}
    finally { if (mounted) setState(() => _busyId = null); }
    if (!mounted) return;
    final planText = '${detail['summary'] ?? ''}'.trim();
    final canPromote = '${detail['status']}' == 'ready' && planText.isNotEmpty;
    showModalBottomSheet(
      context: context, isScrollControlled: true, useSafeArea: true, backgroundColor: AstraColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => SafeArea(child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
        child: Padding(padding: const EdgeInsets.fromLTRB(14, 12, 14, 14), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.description_rounded, color: AstraColors.cyan, size: 18), const SizedBox(width: 8),
            Expanded(child: Text('Plan $id | ${detail['repo_name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14))),
            IconButton(tooltip: 'Copy', onPressed: () { Clipboard.setData(ClipboardData(text: planText)); _snack('Plan copied', AstraColors.cyan); }, icon: const Icon(Icons.copy_rounded, size: 18)),
            IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded, size: 19)),
          ]),
          Flexible(child: Container(
            width: double.infinity, padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: AstraColors.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: AstraColors.border)),
            child: SingleChildScrollView(child: SelectableText(planText.isEmpty ? '(Plan not ready yet)' : planText, style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5, color: AstraColors.textPrimary, height: 1.4))),
          )),
          if (canPromote) ...[
            const SizedBox(height: 10),
            SizedBox(width: double.infinity, child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: AstraColors.emerald, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 11)),
              onPressed: () { Navigator.pop(ctx); _promotePlan(detail, planText); },
              icon: const Icon(Icons.rocket_launch_rounded, size: 17),
              label: const Text('Start Build from Plan', style: TextStyle(fontWeight: FontWeight.w800)),
            )),
          ],
        ])),
      )),
    );
  }

  Future<void> _openDiff(Map<String, dynamic> j) async {
    final id = '${j['id'] ?? ''}';
    final canAct = '${j['status']}' == 'ready' && '${j['mode']}' == 'build';
    final canRb = '${j['status']}' == 'applied' && j['can_rollback'] == true;
    setState(() => _busyId = id);
    String diff = '';
    try {
      final d = await widget.api.fetchV5Diff(id);
      diff = '${d['diff'] ?? '(no diff)'}';
    } catch (e) { diff = 'Failed to load diff: $e'; }
    finally { if (mounted) setState(() => _busyId = null); }
    if (!mounted) return;
    showModalBottomSheet(
      context: context, isScrollControlled: true, useSafeArea: true, backgroundColor: AstraColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => SafeArea(child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
        child: Padding(padding: const EdgeInsets.fromLTRB(14, 12, 14, 14), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.code_rounded, color: AstraColors.cyan, size: 18), const SizedBox(width: 8),
            Expanded(child: Text('Diff $id | ${j['repo_name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14))),
            IconButton(tooltip: 'Copy', onPressed: () { Clipboard.setData(ClipboardData(text: diff)); _snack('Diff copied', AstraColors.cyan); }, icon: const Icon(Icons.copy_rounded, size: 18)),
            IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded, size: 19)),
          ]),
          if ((j['summary'] ?? '').toString().isNotEmpty)
            Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('${j['summary']}', maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: AstraColors.textSecondary))),
          Flexible(child: Container(
            width: double.infinity, padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: AstraColors.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: AstraColors.border)),
            child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: diff.split('\n').map((ln) {
              Color c = AstraColors.textPrimary;
              if (ln.startsWith('+') && !ln.startsWith('+++')) c = AstraColors.emerald;
              else if (ln.startsWith('-') && !ln.startsWith('---')) c = AstraColors.rose;
              else if (ln.startsWith('@@') || ln.startsWith('diff ')) c = AstraColors.cyan;
              return SelectableText(ln, style: TextStyle(fontFamily: 'monospace', fontSize: 11, color: c, height: 1.35));
            }).toList())),
          )),
          if (canAct) ...[
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: OutlinedButton.icon(onPressed: () { Navigator.pop(ctx); _act(id, false); }, icon: const Icon(Icons.delete_outline_rounded, size: 17, color: AstraColors.rose), label: const Text('Discard', style: TextStyle(color: AstraColors.rose)))),
              const SizedBox(width: 10),
              Expanded(child: ElevatedButton.icon(style: ElevatedButton.styleFrom(backgroundColor: AstraColors.emerald, foregroundColor: Colors.black), onPressed: () { Navigator.pop(ctx); _act(id, true); }, icon: const Icon(Icons.check_circle_rounded, size: 17), label: const Text('Approve & Apply', style: TextStyle(fontWeight: FontWeight.w800)))),
            ]),
          ] else if (canRb) ...[
            const SizedBox(height: 10),
            SizedBox(width: double.infinity, child: OutlinedButton.icon(onPressed: () { Navigator.pop(ctx); _rollback(id); }, icon: const Icon(Icons.history_rounded, size: 17, color: AstraColors.amber), label: const Text('Rollback Live Apply', style: TextStyle(color: AstraColors.amber, fontWeight: FontWeight.w800)))),
          ],
        ])),
      )),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isPolling = _pollTimer != null;
    return AstraCard(borderColor: AstraColors.cyan.withAlpha(100), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const Icon(Icons.auto_fix_high_rounded, color: AstraColors.cyan, size: 18), const SizedBox(width: 6),
        const Expanded(child: Text('v5 Autonomous Builds', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800))),
        if (isPolling) const Padding(padding: EdgeInsets.only(right: 6), child: SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2, color: AstraColors.cyan))),
        AstraPill(label: 'CI:$_ciFixes | CR:$_crashes', color: _crashes > 0 ? AstraColors.amber : AstraColors.emerald),
        IconButton(visualDensity: VisualDensity.compact, tooltip: 'New Job', onPressed: _openLauncher, icon: const Icon(Icons.add_circle_outline_rounded, size: 19, color: AstraColors.emerald)),
        IconButton(visualDensity: VisualDensity.compact, tooltip: 'Refresh', onPressed: _load, icon: const Icon(Icons.refresh_rounded, size: 18)),
      ]),
      if (_loading && _jobs.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator(color: AstraColors.cyan))),
      if (_err != null) Text('v5 jobs error: $_err', style: const TextStyle(color: AstraColors.rose, fontSize: 12)),
      if (!_loading && _jobs.isEmpty && _err == null)
        const Padding(padding: EdgeInsets.only(top: 6), child: Text('No v5 builds yet. Tap + to launch a Plan or Build.', style: TextStyle(fontSize: 12, color: AstraColors.textSecondary))),
      ..._jobs.take(5).map((j) {
        final id = '${j['id'] ?? ''}'; final st = '${j['status'] ?? ''}'; final mode = '${j['mode'] ?? ''}';
        final canAct = st == 'ready' && mode == 'build';
        final canRb = st == 'applied' && j['can_rollback'] == true;
        final busy = _busyId == id;
        return Container(
          margin: const EdgeInsets.only(top: 8), padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(color: AstraColors.surfaceAlt, borderRadius: BorderRadius.circular(10), border: Border.all(color: AstraColors.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text('$id | ${j['repo_name'] ?? ''}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, fontFamily: 'monospace')),
              const SizedBox(width: 6), AstraPill(label: mode.toUpperCase(), color: AstraColors.cyan), const Spacer(), AstraPill(label: st.toUpperCase(), color: _stColor(st)),
            ]),
            const SizedBox(height: 4),
            Text('${j['task'] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: AstraColors.textSecondary)),
            const SizedBox(height: 6),
            Row(children: [
              Text('Step ${j['step'] ?? 0}/${j['max_steps'] ?? 25} | ${j['lane'] ?? '-'}', style: const TextStyle(fontSize: 10.5, color: AstraColors.textMuted)),
              const Spacer(),
              if (busy) const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              else ...[
                TextButton(style: TextButton.styleFrom(visualDensity: VisualDensity.compact), onPressed: () => mode == 'plan' ? _openPlan(j) : _openDiff(j), child: Text(mode == 'plan' ? 'View Plan' : 'Diff')),
                if (canAct) ...[
                  TextButton(style: TextButton.styleFrom(visualDensity: VisualDensity.compact, foregroundColor: AstraColors.emerald), onPressed: () => _act(id, true), child: const Text('Apply')),
                  TextButton(style: TextButton.styleFrom(visualDensity: VisualDensity.compact, foregroundColor: AstraColors.rose), onPressed: () => _act(id, false), child: const Text('Discard')),
                ],
                if (canRb)
                  TextButton(style: TextButton.styleFrom(visualDensity: VisualDensity.compact, foregroundColor: AstraColors.amber), onPressed: () => _rollback(id), child: const Text('Rollback')),
              ],
            ]),
          ]),
        );
      }),
    ]));
  }
}
