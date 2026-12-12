import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'api_client.dart';
import 'theme.dart';

class StudioTab extends StatefulWidget {
  final AstraApi api;
  const StudioTab({super.key, required this.api});

  @override
  State<StudioTab> createState() => _StudioTabState();
}

class _StudioTabState extends State<StudioTab> {
  final TextEditingController _aiderCtrl = TextEditingController();
  JsonList _repos = [];
  String? _selected;
  String _diff = '';
  String _output = '';
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _loadRepos();
  }

  @override
  void dispose() {
    _aiderCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadRepos() async {
    setState(() => _loading = true);
    try {
      final list = await widget.api.getRepos();
      if (mounted) {
        setState(() {
          _repos = list;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _selectRepo(String name) async {
    setState(() {
      _selected = name;
      _loading = true;
      _output = '';
    });
    try {
      final d = await widget.api.getRepoDiff(name);
      if (mounted) {
        setState(() {
          _diff = (d['diff'] ?? '').toString();
          _output = (d['status'] ?? '').toString();
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _output = 'Diff load error: $e';
          _loading = false;
        });
      }
    }
  }

  Future<void> _runAider() async {
    if (_selected == null || _aiderCtrl.text.trim().isEmpty) return;
    HapticFeedback.mediumImpact();
    setState(() {
      _loading = true;
      _output = 'Running Aider AST engine on $_selected...';
    });
    try {
      final res = await widget.api.runAider(_selected!, _aiderCtrl.text.trim(), 'openai/astra-g2');
      if (mounted) {
        setState(() {
          _output = (res['output'] ?? '').toString();
          _diff = (res['diff'] ?? '').toString();
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _output = 'Aider error: $e';
          _loading = false;
        });
      }
    }
  }

  Future<void> _shareDebugBundle() async {
    HapticFeedback.mediumImpact();
    setState(() => _loading = true);
    try {
      final md = await widget.api.buildDebugBundle(
        repo: _selected,
        errorNote: _aiderCtrl.text.trim(),
      );
      if (mounted) setState(() => _loading = false);
      await Share.share(md, subject: 'Astra Debug Bundle (${_selected ?? "VPS"})');
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Bundle error: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final diffLines = _diff.isEmpty ? <String>[] : _diff.split('\n');
    return RefreshIndicator(
      onRefresh: _loadRepos,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Row(
            children: [
              const Text('VPS GIT REPOS',
                  style: TextStyle(color: kCyan, fontWeight: FontWeight.w800, fontSize: 12)),
              const Spacer(),
              TextButton.icon(
                onPressed: _shareDebugBundle,
                icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                label: const Text('Ask Gemini / GPT'),
              ),
            ],
          ),
          SizedBox(
            height: 78,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: _repos.length,
              itemBuilder: (_, i) {
                final r = _repos[i];
                final name = r['name'].toString();
                final sel = name == _selected;
                return GestureDetector(
                  onTap: () => _selectRepo(name),
                  child: Container(
                    width: 190,
                    margin: const EdgeInsets.only(right: 10),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: sel ? const Color(0xFF1A2234) : kCardBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: sel ? kCyan : kBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 4),
                        Text(
                          'Dirty: ${r['dirty_files']} • ${r['branch']}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11, color: Colors.white60),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: kCardBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: kBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _selected == null ? 'Select a repo above to launch Aider' : 'AIDER STUDIO: $_selected',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _aiderCtrl,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    hintText: 'Code change instruction ya bug note likhein...',
                    filled: true,
                    fillColor: kOledBg,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _selected == null || _loading ? null : _runAider,
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text('Run Aider'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: _loading ? null : _shareDebugBundle,
                      icon: const Icon(Icons.share_rounded, size: 16),
                      label: const Text('1-Tap Bundle'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_loading) const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator()),
          if (_output.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text('TERMINAL OUTPUT', style: TextStyle(color: kCyan, fontSize: 11, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFF0E0E15),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: kBorder),
              ),
              child: SelectableText(_output, style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5)),
            ),
          ],
          if (diffLines.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text('GIT DIFF', style: TextStyle(color: kCyan, fontSize: 11, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFF0E0E15),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: kBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: diffLines.take(200).map((line) {
                  Color c = Colors.white70;
                  if (line.startsWith('+') && !line.startsWith('+++')) c = kGreen;
                  if (line.startsWith('-') && !line.startsWith('---')) c = kRed;
                  if (line.startsWith('@@')) c = kCyan;
                  return Text(line, style: TextStyle(fontFamily: 'monospace', fontSize: 11, color: c));
                }).toList(),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
