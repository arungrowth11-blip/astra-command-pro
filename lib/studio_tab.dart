import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'api_client.dart';
import 'theme.dart';

class StudioTab extends StatefulWidget {
  final AstraApi api;
  final Future<void> Function([String? url]) onOpenIde;
  const StudioTab({super.key, required this.api, required this.onOpenIde});

  @override
  State<StudioTab> createState() => _StudioTabState();
}

class _StudioTabState extends State<StudioTab> {
  final List<String> _hist = [];
  String? _jobId;
  int _mode = 0; // 0=Aider, 1=Shell, 2=Diff
  List<String> _repos = [];
  String? _repo;
  bool _busy = false;
  String _output = '';
  int? _exitCode;

  final TextEditingController _aiderInstr = TextEditingController();
  final TextEditingController _aiderFiles = TextEditingController();
  final TextEditingController _shellCmd = TextEditingController();
  String _aiderModel = 'openai/astra-g2';
  final List<AstraAttachment> _atts = [];

  @override
  void initState() {
    super.initState();
    _loadRepos();
  }

  Future<void> _loadRepos() async {
    final r = await widget.api.fetchRepos();
    if (!mounted) return;
    setState(() {
      _repos = r;
      if (_repo == null && r.isNotEmpty) _repo = r.first;
    });
  }

  void _snack(String msg, [Color c = AstraColors.emerald]) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), backgroundColor: c, duration: const Duration(seconds: 2)));
  }

  Future<void> _attachDoc() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.any);
    if (res == null || res.files.single.path == null) return;
    setState(() => _busy = true);
    try {
      final a = await widget.api.uploadFile(res.files.single.path!, res.files.single.name);
      if (!mounted) return;
      setState(() => _atts.add(a));
      _snack('Attached to Aider: ${a.filename}');
    } catch (e) {
      _snack('Upload failed: $e', AstraColors.rose);
    } finally {
      if (mounted) setState(() { _busy = false; _jobId = null; });
    }
  }

  Future<void> _runAider() async {
    if (_repo == null || _aiderInstr.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _output = 'Running Aider on $_repo...';
      _exitCode = null;
    });
    try {
      final files = _aiderFiles.text.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
      final res = await widget.api.runAider(
        repo: _repo!,
        instruction: _aiderInstr.text.trim(),
        files: files,
        model: _aiderModel,
        attachmentIds: _atts.map((e) => e.id).toList(),
      );
      if (!mounted) return;
      setState(() {
        _exitCode = int.tryParse('${res['exit_code']}');
        _output = '${res['output'] ?? ''}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _output = 'Error: $e');
    } finally {
      if (mounted) setState(() { _busy = false; _jobId = null; });
    }
  }

  Future<void> _runShell([String? cmd]) async {
    final c = (cmd ?? _shellCmd.text).trim();
    if (c.isEmpty) return;
    _shellCmd.clear();
    if (c.length <= 140) { _hist.remove(c); _hist.insert(0, c); if (_hist.length > 5) _hist.removeLast(); }
    setState(() {
      _busy = true;
      _output = '\$ $c\nRunning...';
      _exitCode = null;
    });
    try {
      final cwd = _repo != null ? '/home/ubuntu/$_repo' : '/home/ubuntu';
      Map<String, dynamic> res;
      try {
        final st = await widget.api.startJob(c, cwd: cwd);
        final jid = '${st['job_id'] ?? ''}';
        if (jid.isNotEmpty) {
          if (mounted) setState(() => _jobId = jid);
          Map<String, dynamic> cur = st;
          for (int i = 0; i < 300; i++) {
            await Future.delayed(const Duration(milliseconds: 700));
            cur = await widget.api.getJob(jid);
            final s = '${cur['status'] ?? ''}';
            if (mounted) setState(() => _output = '\$ $c [$s]\n${cur['output'] ?? ''}');
            if (s != 'running') break;
          }
          res = cur;
        } else { res = await widget.api.runShell(c, cwd: cwd); }
      } catch (_) { res = await widget.api.runShell(c, cwd: cwd); }
      if (!mounted) return;
      setState(() {
        _exitCode = int.tryParse('${res['exit_code']}');
        _output = '${res['output'] ?? ''}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _output = 'Error: $e');
    } finally {
      if (mounted) setState(() { _busy = false; _jobId = null; });
    }
  }

  Future<void> _loadDiff() async {
    if (_repo == null) return;
    setState(() {
      _busy = true;
      _output = 'Fetching git diff...';
      _exitCode = null;
    });
    try {
      final d = await widget.api.fetchRepoDiff(_repo!);
      if (!mounted) return;
      setState(() => _output = d.trim().isEmpty ? '(No uncommitted changes in $_repo)' : d);
    } catch (e) {
      if (!mounted) return;
      setState(() => _output = 'Error: $e');
    } finally {
      if (mounted) setState(() { _busy = false; _jobId = null; });
    }
  }

  Widget _renderDiff(String diff) {
    final lines = diff.split('\n');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: lines.map((line) {
        Color color = AstraColors.textPrimary;
        Color? bg;
        if (line.startsWith('+') && !line.startsWith('+++')) {
          color = AstraColors.emerald;
          bg = const Color(0x1810B981);
        } else if (line.startsWith('-') && !line.startsWith('---')) {
          color = AstraColors.rose;
          bg = const Color(0x18F43F5E);
        } else if (line.startsWith('@@')) {
          color = AstraColors.cyan;
        }
        return Container(
          width: double.infinity,
          color: bg,
          padding: const EdgeInsets.symmetric(vertical: 1, horizontal: 4),
          child: Text(line, style: TextStyle(fontFamily: 'monospace', fontSize: 11.5, color: color)),
        );
      }).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        AstraCard(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              const Icon(Icons.folder_special_rounded, color: AstraColors.emerald, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _repos.contains(_repo) ? _repo : null,
                    hint: const Text('Select Repo', style: TextStyle(fontSize: 13)),
                    isExpanded: true,
                    dropdownColor: AstraColors.surfaceAlt,
                    items: _repos.map((r) => DropdownMenuItem(value: r, child: Text(r, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)))).toList(),
                    onChanged: (v) => setState(() => _repo = v),
                  ),
                ),
              ),
              IconButton(onPressed: _loadRepos, icon: const Icon(Icons.refresh_rounded, size: 19)),
              FilledButton.tonalIcon(
                onPressed: () => widget.onOpenIde(),
                style: FilledButton.styleFrom(backgroundColor: const Color(0x2206B6D4), foregroundColor: AstraColors.cyan),
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: const Text('VS Code', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 0, icon: Icon(Icons.smart_toy_outlined, size: 16), label: Text('Aider')),
            ButtonSegment(value: 1, icon: Icon(Icons.terminal_rounded, size: 16), label: Text('VPS Shell')),
            ButtonSegment(value: 2, icon: Icon(Icons.difference_outlined, size: 16), label: Text('Git Diff')),
          ],
          selected: {_mode},
          onSelectionChanged: (s) {
            setState(() => _mode = s.first);
            if (s.first == 2) _loadDiff();
          },
        ),
        const SizedBox(height: 12),
        if (_mode == 0)
          AstraCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text('Aider Autonomous Task', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                    const Spacer(),
                    DropdownButton<String>(
                      value: _aiderModel,
                      underline: const SizedBox(),
                      dropdownColor: AstraColors.surfaceAlt,
                      style: const TextStyle(fontSize: 12, color: AstraColors.emerald, fontWeight: FontWeight.w700),
                      items: const [
                        DropdownMenuItem(value: 'openai/astra-g2', child: Text('astra-g2')),
                        DropdownMenuItem(value: 'openai/astra-g1', child: Text('astra-g1')),
                        DropdownMenuItem(value: 'openai/astra-auto', child: Text('astra-auto')),
                      ],
                      onChanged: (v) => setState(() => _aiderModel = v ?? 'openai/astra-g2'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _aiderInstr,
                  maxLines: 3,
                  decoration: const InputDecoration(hintText: 'Describe code change, bug fix, or feature...'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _aiderFiles,
                  decoration: const InputDecoration(hintText: 'Target files (optional, comma separated)'),
                ),
                if (_atts.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    children: _atts
                        .map((a) => InputChip(
                              label: Text(a.filename, style: const TextStyle(fontSize: 11)),
                              onDeleted: () => setState(() => _atts.remove(a)),
                            ))
                        .toList(),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _attachDoc,
                      icon: const Icon(Icons.attach_file_rounded, size: 17),
                      label: const Text('Attach Spec/Log'),
                    ),
                    const Spacer(),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: AstraColors.emerald, foregroundColor: Colors.black),
                      onPressed: _busy ? null : _runAider,
                      icon: (_busy && _jobId != null) ? const Icon(Icons.stop_rounded) : const Icon(Icons.play_arrow_rounded),
                      label: const Text('Run Aider', style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        if (_mode == 1)
          AstraCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  const Expanded(child: Text('Direct VPS Shell', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14))),
                  TextButton.icon(
                    onPressed: _busy ? null : () async {
                      final d = await Clipboard.getData(Clipboard.kTextPlain);
                      final txt = d?.text ?? '';
                      if (txt.isEmpty) { _snack('Clipboard empty', AstraColors.amber); return; }
                      _shellCmd.text = txt;
                      _shellCmd.selection = TextSelection.collapsed(offset: txt.length);
                      _snack('Pasted ${txt.length} chars', AstraColors.cyan);
                    },
                    icon: const Icon(Icons.content_paste_rounded, size: 14),
                    label: const Text('Paste', style: TextStyle(fontSize: 11)),
                  ),
                  if (_hist.isNotEmpty) TextButton(onPressed: () => setState(() => _hist.clear()), child: const Text('Clear', style: TextStyle(fontSize: 11, color: AstraColors.textMuted))),
                ]),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final q in [..._hist, 'git status -s', 'docker ps', 'free -h', 'df -h /'].toSet().take(6))
                      ActionChip(
                        label: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 210), child: Text(q, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: 'monospace', fontSize: 11))),
                        backgroundColor: AstraColors.surfaceAlt,
                        onPressed: _busy ? null : () {
                          _shellCmd.text = q;
                          _shellCmd.selection = TextSelection.collapsed(offset: q.length);
                          _snack('Loaded into box — tap Run to execute', AstraColors.cyan);
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _shellCmd,
                        minLines: 2,
                        maxLines: 10,
                        keyboardType: TextInputType.multiline,
                        textInputAction: TextInputAction.newline,
                        style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
                        decoration: const InputDecoration(hintText: 'Enter bash command or multiline script...'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: (_busy && _jobId != null) ? AstraColors.rose : AstraColors.emerald, foregroundColor: Colors.black, padding: const EdgeInsets.all(14)),
                      onPressed: (_busy && _jobId != null) ? () async { if (_jobId != null) await widget.api.killJob(_jobId!); } : (_busy ? null : () => _runShell()),
                      child: Icon((_busy && _jobId != null) ? Icons.stop_rounded : Icons.send_rounded, size: 18),
                    ),
                  ],
                ),
              ],
            ),
          ),
        if (_mode == 2)
          Row(
            children: [
              FilledButton.tonalIcon(onPressed: _busy ? null : _loadDiff, icon: const Icon(Icons.refresh_rounded, size: 17), label: const Text('Refresh Diff')),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _output.isEmpty ? null : () => Share.share(_output),
                icon: const Icon(Icons.share_rounded, size: 17),
                label: const Text('Share'),
              ),
            ],
          ),
        const SizedBox(height: 12),
        AstraCard(
          bgColor: const Color(0xFF04070C),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text('OUTPUT', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AstraColors.textMuted, letterSpacing: 1.2)),
                  const SizedBox(width: 8),
                  if (_exitCode != null) AstraPill(label: 'EXIT $_exitCode', color: _exitCode == 0 ? AstraColors.emerald : AstraColors.rose),
                  if (_busy) const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: AstraColors.emerald)),
                  const Spacer(),
                  if (_output.isNotEmpty)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.copy_rounded, size: 16, color: AstraColors.textMuted),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: _output));
                        _snack('Output copied');
                      },
                    ),
                ],
              ),
              const Divider(height: 14),
              if (_mode == 2 && _output.isNotEmpty)
                SingleChildScrollView(scrollDirection: Axis.horizontal, child: _renderDiff(_output))
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 380),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      _output.isEmpty ? 'Ready.' : _output,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 12, height: 1.45, color: AstraColors.textPrimary),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
