import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'api_client.dart';
import 'theme.dart';

class _MsgSegment {
  final bool isCode;
  final String lang;
  final String text;
  _MsgSegment({required this.isCode, this.lang = '', required this.text});
}

class MissionTab extends StatefulWidget {
  final AstraApi api;
  final Future<void> Function([String? url]) onOpenIde;
  const MissionTab({super.key, required this.api, required this.onOpenIde});

  @override
  State<MissionTab> createState() => _MissionTabState();
}

class _MissionTabState extends State<MissionTab> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final SpeechToText _speech = SpeechToText();
  final ImagePicker _imgPicker = ImagePicker();

  String _sessionId = 'default';
  String _model = 'astra-auto';
  List<String> _models = ['astra-auto', 'astra-g1', 'astra-g2', 'astra-g3'];
  List<AstraMessage> _messages = [];
  final List<AstraAttachment> _pending = [];

  bool _sending = false;
  bool _autoSafeRun = true;
  bool _uploading = false;
  bool _listening = false;
  String? _lastEventId; // For SSE resume

  @override
  void initState() {
    super.initState();
    _initData();
  }

  @override
  void dispose() {
    _speech.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _initData() async {
    final m = await widget.api.fetchModels();
    final h = await widget.api.fetchHistory(_sessionId);
    if (!mounted) return;
    setState(() {
      _models = m;
      if (!_models.contains(_model) && _models.isNotEmpty) _model = _models.first;
      _messages = h;
    });
    _jumpBottom();
  }

  void _jumpBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
      }
    });
  }

  void _snack(String msg, [Color c = AstraColors.emerald]) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), backgroundColor: c, duration: const Duration(seconds: 2)));
  }

  Future<void> _uploadPath(String path, String name) async {
    setState(() => _uploading = true);
    try {
      final att = await widget.api.uploadFile(path, name);
      if (!mounted) return;
      setState(() => _pending.add(att));
      _snack('Attached: ${att.filename} (${att.kind})');
    } catch (e) {
      _snack('Upload failed: $e', AstraColors.rose);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _pickImage(ImageSource src) async {
    try {
      final x = await _imgPicker.pickImage(source: src, imageQuality: 85, maxWidth: 1600, maxHeight: 1600);
      if (x != null) await _uploadPath(x.path, x.name);
    } catch (e) {
      _snack('Image picker error: $e', AstraColors.rose);
    }
  }

  Future<void> _pickFiles() async {
    try {
      final res = await FilePicker.platform.pickFiles(type: FileType.any, allowMultiple: true);
      if (res == null) return;
      for (final f in res.files) {
        if (f.path != null) await _uploadPath(f.path!, f.name);
      }
    } catch (e) {
      _snack('File picker error: $e', AstraColors.rose);
    }
  }

  void _openAttachTray() {
    showModalBottomSheet(
      context: context,
      backgroundColor: AstraColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Attach to Mission', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              const Text('Supports Images, Word (.docx), PDF, Excel (.xlsx/.csv), Code & Logs',
                  style: TextStyle(fontSize: 12, color: AstraColors.textSecondary)),
              const SizedBox(height: 16),
              Row(
                children: [
                  _attachOption(ctx, Icons.camera_alt_rounded, 'Camera', AstraColors.emerald, () => _pickImage(ImageSource.camera)),
                  const SizedBox(width: 10),
                  _attachOption(ctx, Icons.photo_library_rounded, 'Gallery', AstraColors.cyan, () => _pickImage(ImageSource.gallery)),
                  const SizedBox(width: 10),
                  _attachOption(ctx, Icons.description_rounded, 'Docs / Files', AstraColors.amber, _pickFiles),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _attachOption(BuildContext ctx, IconData icon, String label, Color color, Future<void> Function() action) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          Navigator.pop(ctx);
          action();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            color: AstraColors.surfaceAlt,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: color.withAlpha(90)),
          ),
          child: Column(
            children: [
              Icon(icon, color: color, size: 26),
              const SizedBox(height: 8),
              Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _toggleMic() async {
    if (_listening) {
      await _speech.stop();
      setState(() => _listening = false);
      return;
    }
    final ok = await _speech.initialize();
    if (!ok) {
      _snack('Mic not available', AstraColors.rose);
      return;
    }
    setState(() => _listening = true);
    await _speech.listen(onResult: (r) {
      if (!mounted) return;
      setState(() => _input.text = r.recognizedWords);
    });
  }

  Future<void> _send([String? quickPrompt]) async {
    final text = (quickPrompt ?? _input.text).trim();
    if (text.isEmpty && _pending.isEmpty) return;
    if (_sending) return;

    final atts = List<AstraAttachment>.from(_pending);
    _input.clear();
    setState(() {
      _pending.clear();
      _sending = true;
      _messages.add(AstraMessage(role: 'user', content: text.isEmpty ? 'Analyze attached file(s)' : text, attachments: atts));
    });
    _jumpBottom();

    try {
      final prompt = text.isEmpty ? 'Analyze attached file(s)' : text;
      final attIds = atts.map((a) => a.id).toList();
      final prev = _messages.length > 1 ? _messages.sublist(0, _messages.length - 1) : <AstraMessage>[];
      final hist = (prev.length > 10 ? prev.sublist(prev.length - 10) : prev).map((m) => {'role': m.role, 'content': m.content}).toList();
      Map<String, dynamic> res = {};
      bool streamed = false, added = false;
      try {
        final sb = StringBuffer();
        String mdl = 'v3-stream';
        await for (final ev in widget.api.streamChatResilient(prompt, history: hist, attachmentIds: attIds, sessionId: _sessionId, model: _model, lastEventId: _lastEventId)) {
          // Handle reconnection events
          if (ev['reconnecting'] == true) {
            if (mounted) {
              _snack('Reconnecting... (attempt ${ev['attempt']})', AstraColors.amber);
            }
            continue;
          }
          if (ev['error'] != null) {
            throw Exception('Stream error: ${ev['error']}');
          }
          if (ev['model'] != null && '${ev['model']}'.isNotEmpty) mdl = '${ev['model']}';
          if (ev['event_id'] != null) _lastEventId = '${ev['event_id']}';
          final d = ev['delta'];
          if (d != null && '$d'.isNotEmpty) {
            streamed = true; sb.write('$d');
            if (mounted) setState(() {
              final msg = AstraMessage(role: 'assistant', content: sb.toString(), model: mdl);
              if (!added) { _messages.add(msg); added = true; } else { _messages[_messages.length - 1] = msg; }
            });
          }
          if (ev['done'] == true) res = {'reply': sb.toString(), 'model': mdl};
        }
        if (streamed && ('${res['reply'] ?? ''}').trim().isEmpty) res = {'reply': sb.toString(), 'model': mdl};
      } catch (_) { streamed = false; }
      if (!streamed || ('${res['reply'] ?? ''}').trim().isEmpty) {
        res = await widget.api.sendChat(message: prompt, sessionId: _sessionId, model: _model, attachmentIds: attIds);
        if (!mounted) return;
        setState(() {
          final msg = AstraMessage(role: 'assistant', content: '${res['reply'] ?? ''}', model: '${res['model'] ?? _model}', latencyMs: int.tryParse('${res['latency_ms'] ?? 0}') ?? 0);
          if (added && _messages.isNotEmpty && _messages.last.role == 'assistant') _messages[_messages.length - 1] = msg; else _messages.add(msg);
        });
      } else if (mounted && added && _messages.isNotEmpty && _messages.last.role == 'assistant') {
        setState(() => _messages[_messages.length - 1] = AstraMessage(role: 'assistant', content: '${res['reply'] ?? ''}', model: '${res['model'] ?? _model}'));
      }
      final finalReply = '${res['reply'] ?? ''}';
      if (finalReply.trim().isNotEmpty) { _maybeAutoSafeRun(finalReply); }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _messages.add(AstraMessage(role: 'assistant', content: '**Error:** `$e`', model: 'error'));
      });
    } finally {
      if (mounted) {
        setState(() => _sending = false);
        _jumpBottom();
      }
    }
  }

  Future<void> _maybeAutoSafeRun(String reply) async {
    if (!_autoSafeRun || !mounted) return;
    final segs = _splitBlocks(reply);
    String? cmd;
    for (final seg in segs) {
      final okLang = seg.lang.isEmpty || ['bash', 'sh', 'shell', 'zsh'].contains(seg.lang.toLowerCase());
      if (seg.isCode && okLang && seg.text.trim().isNotEmpty) { cmd = seg.text.trim(); break; }
    }
    if (cmd == null) return;
    try {
      final r = await widget.api.safeExec(cmd);
      if (!mounted) return;
      final idx = _messages.lastIndexWhere((m) => m.role == 'assistant' && m.content == reply);
      if (idx < 0) return;
      final cur = _messages[idx];
      final extra = r['allowed'] == true
          ? '\n\n⚡ **Auto-Run Output (EXIT ${r['exit_code']})**\n```output\n${r['output'] ?? ''}\n```'
          : '\n\n🛡️ *Auto-Run Safety Lock: ${r['reason'] ?? 'Tap Run to confirm'}*';
      setState(() => _messages[idx] = AstraMessage(role: cur.role, content: '${cur.content}$extra', model: cur.model, latencyMs: cur.latencyMs));
      _jumpBottom();
    } catch (_) {}
  }

  Future<void> _openSessions() async {
    final sessions = await widget.api.fetchSessions();
    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      backgroundColor: AstraColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Text('Mission Sessions', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  const Spacer(),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: AstraColors.emerald, foregroundColor: Colors.black),
                    onPressed: () {
                      Navigator.pop(ctx);
                      setState(() {
                        _sessionId = 's_${DateTime.now().millisecondsSinceEpoch}';
                        _messages = [];
                        _lastEventId = null;
                      });
                    },
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('New Chat', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (sessions.isEmpty)
                const Padding(padding: EdgeInsets.all(20), child: Text('No saved sessions yet', style: TextStyle(color: AstraColors.textMuted)))
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 320),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: sessions.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final s = sessions[i];
                      final active = s.id == _sessionId;
                      return ListTile(
                        dense: true,
                        leading: Icon(Icons.chat_bubble_outline_rounded, color: active ? AstraColors.emerald : AstraColors.textMuted, size: 18),
                        title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: active ? FontWeight.w800 : FontWeight.w500)),
                        subtitle: Text(s.model, style: const TextStyle(fontSize: 11, color: AstraColors.textMuted)),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline_rounded, size: 18, color: AstraColors.rose),
                          onPressed: () async {
                            await widget.api.deleteSession(s.id);
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (s.id == _sessionId) {
                              setState(() {
                                _sessionId = 'default';
                                _messages = [];
                                _lastEventId = null;
                              });
                            }
                          },
                        ),
                        onTap: () async {
                          Navigator.pop(ctx);
                          final h = await widget.api.fetchHistory(s.id);
                          if (!mounted) return;
                          setState(() {
                            _sessionId = s.id;
                            _messages = h;
                            _lastEventId = null;
                          });
                          _jumpBottom();
                        },
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _openModelPicker() {
    showModalBottomSheet(
      context: context,
      backgroundColor: AstraColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Select AI Lane / Model', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _models.map((m) {
                  final sel = m == _model;
                  return ChoiceChip(
                    label: Text(m),
                    selected: sel,
                    selectedColor: AstraColors.emerald,
                    labelStyle: TextStyle(color: sel ? Colors.black : AstraColors.textPrimary, fontWeight: FontWeight.w700, fontSize: 12),
                    backgroundColor: AstraColors.surfaceAlt,
                    onSelected: (_) {
                      setState(() => _model = m);
                      Navigator.pop(ctx);
                    },
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _runCodeOnVps(String code) async {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AstraColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => FutureBuilder<Map<String, dynamic>>(
        future: widget.api.runShell(code),
        builder: (_, snap) {
          final done = snap.connectionState == ConnectionState.done;
          final exitCode = snap.data?['exit_code'];
          final out = snap.hasError ? '${snap.error}' : '${snap.data?['output'] ?? 'Running on VPS...'}';
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 26),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.terminal_rounded, color: AstraColors.emerald, size: 20),
                    const SizedBox(width: 8),
                    const Text('VPS Execution Result', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                    const Spacer(),
                    if (done) AstraPill(label: 'EXIT $exitCode', color: exitCode == 0 ? AstraColors.emerald : AstraColors.rose),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(maxHeight: 340),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF040609),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AstraColors.border),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(out, style: const TextStyle(fontFamily: 'monospace', fontSize: 12, color: AstraColors.textPrimary)),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  List<_MsgSegment> _splitBlocks(String text) {
    final reg = RegExp(r'```(\w*)\n([\s\S]*?)```');
    final out = <_MsgSegment>[];
    int last = 0;
    for (final m in reg.allMatches(text)) {
      if (m.start > last) {
        final pre = text.substring(last, m.start).trim();
        if (pre.isNotEmpty) out.add(_MsgSegment(isCode: false, text: pre));
      }
      out.add(_MsgSegment(isCode: true, lang: m.group(1) ?? '', text: (m.group(2) ?? '').trimRight()));
      last = m.end;
    }
    if (last < text.length) {
      final tail = text.substring(last).trim();
      if (tail.isNotEmpty) out.add(_MsgSegment(isCode: false, text: tail));
    }
    if (out.every((e) => !e.isCode)) {
      final inl = RegExp(r'`([^`\n]{4,240})`');
      final cmdRx = RegExp(r'^(free|df|uptime|systemctl|journalctl|ps|ss|du|ls|git|docker|tailscale|cat|curl|top|bash|python3?|sudo|pkill|kill|rm|cp|mv)\b');
      final matches = inl.allMatches(text).where((m) => cmdRx.hasMatch((m.group(1) ?? '').trim())).toList();
      if (matches.isNotEmpty) {
        out.clear();
        int p2 = 0;
        for (final m in matches) {
          if (m.start > p2) { final pre = text.substring(p2, m.start).trim(); if (pre.isNotEmpty) out.add(_MsgSegment(isCode: false, text: pre)); }
          out.add(_MsgSegment(isCode: true, lang: 'bash', text: (m.group(1) ?? '').trim()));
          p2 = m.end;
        }
        if (p2 < text.length) { final tl = text.substring(p2).trim(); if (tl.isNotEmpty) out.add(_MsgSegment(isCode: false, text: tl)); }
      }
    }
    if (out.isEmpty) out.add(_MsgSegment(isCode: false, text: text));
    return out;
  }

  IconData _kindIcon(String kind) {
    switch (kind) {
      case 'image':
        return Icons.image_rounded;
      case 'docx':
        return Icons.article_rounded;
      case 'pdf':
        return Icons.picture_as_pdf_rounded;
      case 'xlsx':
        return Icons.table_chart_rounded;
      default:
        return Icons.insert_drive_file_rounded;
    }
  }

  Widget _buildMessage(AstraMessage m) {
    final isUser = m.role == 'user';
    if (isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(bottom: 12, left: 42),
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: const Color(0xFF102A26),
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(16),
              topRight: Radius.circular(16),
              bottomLeft: Radius.circular(16),
              bottomRight: Radius.circular(4),
            ),
            border: Border.all(color: AstraColors.emerald.withAlpha(90)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (m.attachments.isNotEmpty) ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: m.attachments
                      .map((a) => AstraPill(label: a.filename, icon: _kindIcon(a.kind), color: AstraColors.cyan))
                      .toList(),
                ),
                const SizedBox(height: 8),
              ],
              SelectableText(m.content, style: const TextStyle(fontSize: 14, height: 1.45, color: AstraColors.textPrimary)),
            ],
          ),
        ),
      );
    }

    final segs = _splitBlocks(m.content);
    return Container(
      margin: const EdgeInsets.only(bottom: 14, right: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AstraColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AstraColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_awesome_rounded, size: 15, color: AstraColors.emerald),
              const SizedBox(width: 6),
              Text(m.model.isEmpty ? 'ASTRA' : m.model,
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AstraColors.emerald)),
              if (m.latencyMs > 0) ...[
                const SizedBox(width: 8),
                Text('${(m.latencyMs / 1000).toStringAsFixed(1)}s', style: const TextStyle(fontSize: 11, color: AstraColors.textMuted)),
              ],
              const Spacer(),
              InkWell(
                onTap: () {
                  Clipboard.setData(ClipboardData(text: m.content));
                  _snack('Response copied');
                },
                child: const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.copy_rounded, size: 15, color: AstraColors.textMuted)),
              ),
              const SizedBox(width: 6),
              InkWell(
                onTap: () => Share.share(m.content),
                child: const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.share_rounded, size: 15, color: AstraColors.textMuted)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...segs.map((seg) {
            if (!seg.isCode) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: MarkdownBody(
                  data: seg.text,
                  selectable: true,
                  styleSheet: MarkdownStyleSheet(
                    p: const TextStyle(fontSize: 14, height: 1.5, color: AstraColors.textPrimary),
                    code: const TextStyle(fontFamily: 'monospace', fontSize: 12, backgroundColor: Color(0xFF1A2538), color: AstraColors.cyan),
                    h1: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AstraColors.textPrimary),
                    h2: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AstraColors.textPrimary),
                    h3: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AstraColors.emerald),
                    listBullet: const TextStyle(color: AstraColors.emerald),
                  ),
                ),
              );
            }
            final runnable = seg.lang.isEmpty || ['bash', 'sh', 'shell', 'zsh'].contains(seg.lang.toLowerCase());
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: const Color(0xFF04070C),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AstraColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: const BoxDecoration(
                      color: Color(0xFF101826),
                      borderRadius: BorderRadius.vertical(top: Radius.circular(11)),
                    ),
                    child: Row(
                      children: [
                        Text(seg.lang.isEmpty ? 'code' : seg.lang,
                            style: const TextStyle(fontSize: 11, fontFamily: 'monospace', color: AstraColors.cyan, fontWeight: FontWeight.w700)),
                        const Spacer(),
                        if (runnable)
                          InkWell(
                            onTap: () => _runCodeOnVps(seg.text),
                            child: const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              child: Row(children: [
                                Icon(Icons.play_arrow_rounded, size: 15, color: AstraColors.emerald),
                                SizedBox(width: 2),
                                Text('Run', style: TextStyle(fontSize: 11, color: AstraColors.emerald, fontWeight: FontWeight.w700)),
                              ]),
                            ),
                          ),
                        InkWell(
                          onTap: () {
                            Clipboard.setData(ClipboardData(text: seg.text));
                            _snack('Code copied');
                          },
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            child: Row(children: [
                              Icon(Icons.copy_rounded, size: 13, color: AstraColors.textSecondary),
                              SizedBox(width: 4),
                              Text('Copy', style: TextStyle(fontSize: 11, color: AstraColors.textSecondary)),
                            ]),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.all(10),
                    child: SelectableText(seg.text, style: const TextStyle(fontFamily: 'monospace', fontSize: 12, height: 1.45, color: AstraColors.textPrimary)),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: const BoxDecoration(
            color: AstraColors.surface,
            border: Border(bottom: BorderSide(color: AstraColors.border)),
          ),
          child: Row(
            children: [
              InkWell(
                onTap: _openSessions,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(color: AstraColors.surfaceAlt, borderRadius: BorderRadius.circular(10), border: Border.all(color: AstraColors.border)),
                  child: const Row(children: [
                    Icon(Icons.history_rounded, size: 15, color: AstraColors.textSecondary),
                    SizedBox(width: 6),
                    Text('Sessions', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: _openModelPicker,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0x1810B981),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0x6610B981)),
                  ),
                  child: Row(children: [
                    const Icon(Icons.memory_rounded, size: 14, color: AstraColors.emerald),
                    const SizedBox(width: 6),
                    Text(_model, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AstraColors.emerald)),
                    const SizedBox(width: 4),
                    const Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: AstraColors.emerald),
                  ]),
                ),
              ),
              const SizedBox(width: 6),
              InkWell(
                onTap: () => setState(() => _autoSafeRun = !_autoSafeRun),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  decoration: BoxDecoration(
                    color: _autoSafeRun ? const Color(0x1806B6D4) : AstraColors.surfaceAlt,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _autoSafeRun ? AstraColors.cyan : AstraColors.border),
                  ),
                  child: Row(children: [
                    Icon(Icons.bolt_rounded, size: 13, color: _autoSafeRun ? AstraColors.cyan : AstraColors.textMuted),
                    const SizedBox(width: 3),
                    Text(_autoSafeRun ? 'Auto' : 'Manual', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _autoSafeRun ? AstraColors.cyan : AstraColors.textMuted)),
                  ]),
                ),
              ),
              const Spacer(),
              IconButton(
                tooltip: 'New Session',
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() {
                  _sessionId = 's_${DateTime.now().millisecondsSinceEpoch}';
                  _messages = [];
                  _lastEventId = null;
                }),
                icon: const Icon(Icons.add_comment_outlined, size: 19, color: AstraColors.textSecondary),
              ),
            ],
          ),
        ),
        Container(
          height: 38,
          width: double.infinity,
          decoration: const BoxDecoration(color: AstraColors.surface, border: Border(bottom: BorderSide(color: AstraColors.border))),
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            children: [
              for (final b in [
                ('v5 Jobs', AstraColors.emerald, '/jobs', true),
                ('Diff', AstraColors.cyan, 'diff dikhao', true),
                ('Apply', AstraColors.emerald, 'apply kar do', true),
                ('Plan', AstraColors.amber, '/plan ', false),
                ('Build', AstraColors.amber, '/build ', false),
                ('X-Ray', AstraColors.cyan, '/repomap ', false),
                ('Memory', AstraColors.emerald, '/remember ', false),
                ('v5 Help', AstraColors.textSecondary, '/v5help', true),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: InkWell(
                    onTap: () {
                      if (b.$4) { _send(b.$3); } else { _input.text = b.$3; _input.selection = TextSelection.collapsed(offset: b.$3.length); }
                    },
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(color: AstraColors.surfaceAlt, borderRadius: BorderRadius.circular(8), border: Border.all(color: b.$2.withAlpha(110))),
                      child: Text(b.$1, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: b.$2)),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: _messages.isEmpty
              ? ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    const SizedBox(height: 18),
                    const Icon(Icons.bolt_rounded, size: 42, color: AstraColors.emerald),
                    const SizedBox(height: 10),
                    const Text('Astra Mission Control v5.0', textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 6),
                    const Text('v5.0: Sandbox Builder, Canary Deploy, AST X-Ray, Memory & FreeLLMAPI Router.',
                        textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: AstraColors.textSecondary)),
                    const SizedBox(height: 22),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        _starterChip('Check VPS RAM & Disk commands', 'Give me a single bash command to check VPS RAM, disk, and crypto-bot-v2 status.'),
                        _starterChip('Crypto Bot Health Plan', 'Summarize the key risk checks I should verify on crypto-bot-v2 before scaling capital.'),
                        _starterChip('v5.0 Command Guide', '/v5help'),
                        _starterChip('Sandbox Build Jobs', '/jobs'),
                        _starterChip('AST X-Ray (ManusBot)', '/repomap ManusBot'),
                        _starterChip('Attach & Analyze Doc', null, isAttach: true),
                      ],
                    ),
                  ],
                )
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                  itemCount: _messages.length + (_sending ? 1 : 0),
                  itemBuilder: (_, i) {
                    if (i == _messages.length) {
                      return const Padding(
                        padding: EdgeInsets.symmetric(vertical: 10),
                        child: Row(children: [
                          SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AstraColors.emerald)),
                          SizedBox(width: 10),
                          Text('Astra thinking...', style: TextStyle(color: AstraColors.textSecondary, fontSize: 12)),
                        ]),
                      );
                    }
                    return _buildMessage(_messages[i]);
                  },
                ),
        ),
        if (_pending.isNotEmpty || _uploading)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            color: AstraColors.surface,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  if (_uploading)
                    const Padding(
                      padding: EdgeInsets.only(right: 10),
                      child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AstraColors.cyan)),
                    ),
                  ..._pending.map((a) => Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: InputChip(
                          avatar: Icon(_kindIcon(a.kind), size: 15, color: AstraColors.cyan),
                          label: Text(a.filename, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
                          backgroundColor: AstraColors.surfaceAlt,
                          onDeleted: () => setState(() => _pending.remove(a)),
                        ),
                      )),
                ],
              ),
            ),
          ),
        Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
          decoration: const BoxDecoration(
            color: AstraColors.surface,
            border: Border(top: BorderSide(color: AstraColors.border)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              IconButton(
                onPressed: _uploading ? null : _openAttachTray,
                style: IconButton.styleFrom(backgroundColor: AstraColors.surfaceAlt, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                icon: const Icon(Icons.add_rounded, color: AstraColors.emerald),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _input,
                  minLines: 1,
                  maxLines: 5,
                  textInputAction: TextInputAction.newline,
                  decoration: InputDecoration(
                    hintText: _pending.isEmpty ? 'Ask Astra or attach Word/PDF/Image...' : 'Add instructions for attached file(s)...',
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                onPressed: _toggleMic,
                icon: Icon(_listening ? Icons.mic_rounded : Icons.mic_none_rounded, color: _listening ? AstraColors.rose : AstraColors.textSecondary),
              ),
              IconButton(
                onPressed: _sending ? null : () => _send(),
                style: IconButton.styleFrom(backgroundColor: AstraColors.emerald, foregroundColor: Colors.black, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                icon: const Icon(Icons.arrow_upward_rounded, weight: 700),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _starterChip(String label, String? prompt, {bool isAttach = false}) {
    return ActionChip(
      label: Text(label, style: const TextStyle(fontSize: 12)),
      backgroundColor: AstraColors.surfaceAlt,
      side: const BorderSide(color: AstraColors.border),
      onPressed: () {
        if (isAttach) {
          _openAttachTray();
        } else if (prompt != null) {
          _send(prompt);
        }
      },
    );
  }
}