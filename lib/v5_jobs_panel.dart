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
  List> _jobs = const [];
  int _crashes = 0, _ciFixes = 0;
  bool _loading = true;
  String? _busyId, _err;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { _loading = true; _err = null; });
    try {
      final res = await Future.wait([widget.api.fetchV5Jobs(limit: 8), widget.api.fetchV5Sentinel()]);
      final jl = ((res[0]['jobs'] as List?) ?? const []).whereType().map((e) => e.cast<String, dynamic>()).toList();
      final cr = ((res[1]['crashes'] as List?) ?? const []).length;
      final ci = ((res[1]['ci_autofixes'] as List?) ?? const []).length;
      if (mounted) setState(() { _jobs = jl; _crashes = cr; _ciFixes = ci; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _err = '$e'; _loading = false; });
    }
  }

  Color _stColor(String s) {
    switch (s) {
      case 'ready': return AstraColors.amber;
      case 'applied': return AstraColors.emerald;
      case 'running': case 'queued': return AstraColors.cyan;
      case 'failed': return AstraColors.rose;
      default: return AstraColors.textMuted;
    }
  }

  void _snack(String msg, Color col) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), backgroundColor: col));
  }

  Future<void> _act(String id, bool isApply) async {
    if (isApply) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AstraColors.surface,
          title: Text('Apply Build $id?'),
          content: const Text('Verified sandbox diff will be applied live with backup & 6s canary rollback watch.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Apply Live')),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => _busyId = id);
    try {
      final r = isApply ? await widget.api.applyV5Job(id) : await widget.api.discardV5Job(id);
      final ok = r['ok'] == true;
      _snack('${r['message'] ?? (ok ? 'Done' : 'Failed')}', ok ? AstraColors.emerald : AstraColors.rose);
      await _load();
    } catch (e) {
      _snack('Action error: $e', AstraColors.rose);
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _openDiff(Map<String, dynamic> j) async {
    final id = '${j['id'] ?? ''}';
    final canAct = '${j['status']}' == 'ready' && '${j['mode']}' == 'build';
    setState(() => _busyId = id);
    String diff = '';
    try {
      final d = await widget.api.fetchV5Diff(id);
      diff = '${d['diff'] ?? '(no diff)'}';
    } catch (e) {
      diff = 'Failed to load diff: $e';
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AstraColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.difference_rounded, color: AstraColors.cyan, size: 18),
                const SizedBox(width: 8),
                Expanded(child: Text('Diff $id • ${j['repo_name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14))),
                IconButton(
                  tooltip: 'Copy Diff',
                  onPressed: () { Clipboard.setData(ClipboardData(text: diff)); _snack('Diff copied', AstraColors.cyan); },
                  icon: const Icon(Icons.copy_rounded, size: 18),
                ),
                IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded, size: 19)),
              ]),
              if ((j['summary'] ?? '').toString().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('${j['summary']}', maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: AstraColors.textSecondary)),
                ),
              Flexible(
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: AstraColors.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: AstraColors.border)),
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: diff.split('\n').map((ln) {
                        Color c = AstraColors.textPrimary;
                        if (ln.startsWith('+') && !ln.startsWith('+++')) c = AstraColors.emerald;
                        else if (ln.startsWith('-') && !ln.startsWith('---')) c = AstraColors.rose;
                        else if (ln.startsWith('@@') || ln.startsWith('diff ')) c = AstraColors.cyan;
                        return SelectableText(ln, style: TextStyle(fontFamily: 'monospace', fontSize: 11, color: c, height: 1.35));
                      }).toList(),
                    ),
                  ),
                ),
              ),
              if (canAct) ...[
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () { Navigator.pop(ctx); _act(id, false); },
                      icon: const Icon(Icons.delete_outline_rounded, size: 17, color: AstraColors.rose),
                      label: const Text('Discard', style: TextStyle(color: AstraColors.rose)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(backgroundColor: AstraColors.emerald, foregroundColor: Colors.black),
                      onPressed: () { Navigator.pop(ctx); _act(id, true); },
                      icon: const Icon(Icons.check_circle_rounded, size: 17),
                      label: const Text('Approve & Apply', style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                ]),
              ],
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AstraCard(
      borderColor: AstraColors.cyan.withAlpha(100),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.auto_fix_high_rounded, color: AstraColors.cyan, size: 18),
          const SizedBox(width: 8),
          const Expanded(child: Text('v5 Autonomous Builds & Sentinel', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800))),
          AstraPill(label: 'CI:$_ciFixes • CR:$_crashes', color: _crashes > 0 ? AstraColors.amber : AstraColors.emerald),
          IconButton(visualDensity: VisualDensity.compact, onPressed: _load, icon: const Icon(Icons.refresh_rounded, size: 18)),
        ]),
        if (_loading && _jobs.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator(color: AstraColors.cyan))),
        if (_err != null) Text('v5 jobs error: $_err', style: const TextStyle(color: AstraColors.rose, fontSize: 12)),
        if (!_loading && _jobs.isEmpty && _err == null)
          const Padding(padding: EdgeInsets.only(top: 6), child: Text('No v5 builds yet. Send /build <repo> <task> in AI Chat.', style: TextStyle(fontSize: 12, color: AstraColors.textSecondary))),
        ..._jobs.take(5).map((j) {
          final id = '${j['id'] ?? ''}';
          final st = '${j['status'] ?? ''}';
          final mode = '${j['mode'] ?? ''}';
          final canAct = st == 'ready' && mode == 'build';
          final busy = _busyId == id;
          return Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(color: AstraColors.surfaceAlt, borderRadius: BorderRadius.circular(10), border: Border.all(color: AstraColors.border)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text('$id • ${j['repo_name'] ?? ''}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, fontFamily: 'monospace')),
                const SizedBox(width: 6),
                AstraPill(label: mode.toUpperCase(), color: AstraColors.cyan),
                const Spacer(),
                AstraPill(label: st.toUpperCase(), color: _stColor(st)),
              ]),
              const SizedBox(height: 4),
              Text('${j['task'] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: AstraColors.textSecondary)),
              const SizedBox(height: 6),
              Row(children: [
                Text('Step ${j['step'] ?? 0}/${j['max_steps'] ?? 25} • ${j['lane'] ?? '-'}', style: const TextStyle(fontSize: 10.5, color: AstraColors.textMuted)),
                const Spacer(),
                if (busy) const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                else ...[
                  TextButton(style: TextButton.styleFrom(visualDensity: VisualDensity.compact), onPressed: () => _openDiff(j), child: const Text('Diff')),
                  if (canAct) ...[
                    TextButton(style: TextButton.styleFrom(visualDensity: VisualDensity.compact, foregroundColor: AstraColors.emerald), onPressed: () => _act(id, true), child: const Text('Apply')),
                    TextButton(style: TextButton.styleFrom(visualDensity: VisualDensity.compact, foregroundColor: AstraColors.rose), onPressed: () => _act(id, false), child: const Text('Discard')),
                  ],
                ],
              ]),
            ]),
          );
        }),
      ]),
    );
  }
}
