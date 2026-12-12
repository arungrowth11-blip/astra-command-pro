import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'api_client.dart';
import 'theme.dart';

class MissionTab extends StatefulWidget {
  final AstraApi api;
  const MissionTab({super.key, required this.api});

  @override
  State<MissionTab> createState() => MissionTabState();
}

class MissionTabState extends State<MissionTab> {
  final TextEditingController _ctrl = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final SpeechToText _stt = SpeechToText();

  JsonList _msgs = [];
  WebSocketChannel? _ws;
  StreamSubscription? _wsSub;
  String _model = 'astra-auto';
  String _statusText = '';
  bool _busy = false;
  bool _listening = false;
  bool _sttReady = false;
  double _soundLevel = 0;

  @override
  void initState() {
    super.initState();
    _loadVaultAndSync();
    _initVoice();
  }

  Future<void> _initVoice() async {
    try {
      _sttReady = await _stt.initialize(
        onStatus: (s) {
          if (s == 'done' || s == 'notListening') {
            if (mounted) setState(() => _listening = false);
          }
        },
      );
    } catch (_) {
      _sttReady = false;
    }
  }

  Future<void> _loadVaultAndSync() async {
    final cached = await widget.api.getCachedHistory();
    if (mounted && cached.isNotEmpty) {
      setState(() => _msgs = cached);
      _scrollToEnd();
    }
    try {
      final live = await widget.api.getHistory();
      if (mounted) {
        setState(() => _msgs = live);
        _scrollToEnd();
      }
    } catch (_) {}
    _connectWs();
  }

  void _connectWs() {
    _wsSub?.cancel();
    _ws?.sink.close();
    try {
      _ws = WebSocketChannel.connect(Uri.parse(widget.api.wsUrl));
      _wsSub = _ws!.stream.listen(
        (raw) {
          final data = jsonDecode(raw.toString()) as Json;
          if (data['type'] == 'status') {
            if (mounted) setState(() => _statusText = data['text']?.toString() ?? '');
          } else if (data['type'] == 'reply') {
            if (mounted) {
              setState(() {
                _busy = false;
                _statusText = '';
                _msgs.add({
                  'role': 'assistant',
                  'content': data['reply']?.toString() ?? '',
                  'lane': data['lane']?.toString() ?? 'unknown',
                });
              });
              widget.api.saveCachedHistory(_msgs);
              _scrollToEnd();
            }
          }
        },
        onError: (_) => _ws = null,
        onDone: () => _ws = null,
      );
    } catch (_) {
      _ws = null;
    }
  }

  void suspendForZeroBattery() {
    if (_listening) {
      _stt.stop();
      if (mounted) setState(() => _listening = false);
    }
    _wsSub?.cancel();
    _ws?.sink.close();
    _ws = null;
  }

  void resumeConnection() => _connectWs();

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent + 120,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _send([String? override]) async {
    final text = (override ?? _ctrl.text).trim();
    if (text.isEmpty || _busy) return;
    HapticFeedback.lightImpact();
    _ctrl.clear();
    setState(() {
      _busy = true;
      _statusText = 'Routing across 13-lane brain...';
      _msgs.add({'role': 'user', 'content': text, 'lane': ''});
    });
    widget.api.saveCachedHistory(_msgs);
    _scrollToEnd();

    // Direct reliable HTTP over Tailscale WireGuard (zero silent WS drops)
    try {
      final res = await widget.api.sendChatHttp(text, _model);
      if (mounted) {
        setState(() {
          _busy = false;
          _statusText = '';
          _msgs.add({
            'role': 'assistant',
            'content': res['reply']?.toString() ?? '',
            'lane': res['lane']?.toString() ?? 'unknown',
          });
        });
        widget.api.saveCachedHistory(_msgs);
        _scrollToEnd();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _statusText = '';
          _msgs.add({'role': 'assistant', 'content': 'Error: $e', 'lane': 'offline'});
        });
      }
    }
  }

  Future<void> _toggleVoice() async {
    HapticFeedback.mediumImpact();
    if (!_sttReady) _sttReady = await _stt.initialize();
    if (!_sttReady) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Mic permission ya Google Speech enable karein.')),
        );
      }
      return;
    }
    if (_listening) {
      await _stt.stop();
      setState(() {
        _listening = false;
        _soundLevel = 0;
      });
    } else {
      setState(() => _listening = true);
      await _stt.listen(
        onResult: (r) => setState(() => _ctrl.text = r.recognizedWords),
        onSoundLevelChange: (lvl) {
          if (mounted) setState(() => _soundLevel = lvl.clamp(0, 12));
        },
      );
    }
  }

  void _openQuickPalette() {
    HapticFeedback.mediumImpact();
    showModalBottomSheet(
      context: context,
      backgroundColor: kCardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('QUICK COMMAND PALETTE',
                  style: TextStyle(color: kCyan, fontWeight: FontWeight.w800, letterSpacing: 1.1)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _paletteChip(ctx, 'Router Status', 'router_status'),
                  _paletteChip(ctx, 'Reset Cooldowns', 'reset_cooldowns'),
                  _paletteChip(ctx, 'Ollama Models', 'ollama_models'),
                  _paletteChip(ctx, 'Live Bot Logs', 'bot_logs'),
                  ActionChip(
                    avatar: const Icon(Icons.share_rounded, size: 16, color: kCyan),
                    label: const Text('1-Tap Debug Bundle (Gemini/GPT)'),
                    backgroundColor: const Color.fromRGBO(124, 77, 255, 0.2),
                    onPressed: () async {
                      Navigator.pop(ctx);
                      try {
                        final md = await widget.api.buildDebugBundle(errorNote: _ctrl.text.trim());
                        await Share.share(md, subject: 'Astra 1-Tap Debug Bundle');
                      } catch (e) {
                        if (mounted) {
                          ScaffoldMessenger.of(context)
                              .showSnackBar(SnackBar(content: Text('Bundle error: $e')));
                        }
                      }
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _paletteChip(BuildContext ctx, String label, String action) {
    return ActionChip(
      label: Text(label),
      backgroundColor: const Color(0xFF1D1D2B),
      onPressed: () async {
        Navigator.pop(ctx);
        setState(() => _busy = true);
        try {
          final res = await widget.api.runQuickCommand(action);
          if (mounted) {
            setState(() {
              _busy = false;
              _msgs.add({
                'role': 'assistant',
                'content': '[$label]\n${res['output']}',
                'lane': 'vps-exec',
              });
            });
            _scrollToEnd();
          }
        } catch (_) {
          if (mounted) setState(() => _busy = false);
        }
      },
    );
  }

  @override
  void dispose() {
    suspendForZeroBattery();
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const gears = [
      ('astra-auto', 'Auto'),
      ('astra-g1', 'G1 Fast'),
      ('astra-g2', 'G2 Smart'),
      ('astra-g3', 'G3 Heavy'),
    ];
    return Column(
      children: [
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              ...gears.map((g) {
                final sel = _model == g.$1;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(
                      g.$2,
                      style: TextStyle(
                        fontSize: 12,
                        color: sel ? kCyan : Colors.white70,
                        fontWeight: sel ? FontWeight.w700 : FontWeight.normal,
                      ),
                    ),
                    checkmarkColor: kCyan,
                    selected: sel,
                    selectedColor: const Color.fromRGBO(0, 229, 255, 0.18),
                    backgroundColor: kCardBg,
                    side: BorderSide(color: sel ? kCyan : kBorder),
                    onSelected: (_) => setState(() => _model = g.$1),
                  ),
                );
              }),
              ActionChip(
                avatar: const Icon(Icons.delete_outline_rounded, size: 15, color: kRed),
                label: const Text('Clear', style: TextStyle(fontSize: 12, color: Colors.white70)),
                backgroundColor: kCardBg,
                side: const BorderSide(color: kBorder),
                onPressed: () async {
                  HapticFeedback.mediumImpact();
                  try { await widget.api.clearHistory(); } catch (_) {}
                  if (mounted) setState(() => _msgs.clear());
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: _msgs.isEmpty
              ? const Center(
                  child: Text(
                    'Astra 13-Lane Brain Ready\nType ya Mic tap karke command dein',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white54),
                  ),
                )
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.all(12),
                  itemCount: _msgs.length,
                  itemBuilder: (_, i) {
                    final m = _msgs[i];
                    final isUser = m['role'] == 'user';
                    final lane = (m['lane'] ?? '').toString();
                    final content = (m['content'] ?? '').toString();
                    return Align(
                      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(12),
                        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.86),
                        decoration: BoxDecoration(
                          color: isUser ? const Color(0xFF1F1B3A) : kCardBg,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isUser ? const Color.fromRGBO(124, 77, 255, 0.5) : kBorder,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (!isUser && lane.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color.fromRGBO(0, 229, 255, 0.14),
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Text(
                                        'BRAIN: $lane',
                                        style: const TextStyle(color: kCyan, fontSize: 10, fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                    const Spacer(),
                                    InkWell(
                                      onTap: () {
                                        Clipboard.setData(ClipboardData(text: content));
                                        HapticFeedback.lightImpact();
                                      },
                                      child: const Icon(Icons.copy_rounded, size: 15, color: Colors.white54),
                                    ),
                                    const SizedBox(width: 10),
                                    InkWell(
                                      onTap: () => Share.share(content),
                                      child: const Icon(Icons.share_rounded, size: 15, color: Colors.white54),
                                    ),
                                  ],
                                ),
                              ),
                            SelectableText(content, style: const TextStyle(fontSize: 14, height: 1.4)),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        if (_busy || _listening)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            color: const Color(0xFF11111B),
            child: Row(
              children: [
                if (_listening) ...[
                  const Icon(Icons.graphic_eq_rounded, color: kCyan, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: LinearProgressIndicator(
                      value: (_soundLevel / 12).clamp(0.15, 1.0),
                      color: kCyan,
                      backgroundColor: kBorder,
                    ),
                  ),
                ] else ...[
                  const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                  const SizedBox(width: 10),
                  Text(_statusText, style: const TextStyle(fontSize: 12, color: kCyan)),
                ],
              ],
            ),
          ),
        Container(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
          decoration: const BoxDecoration(
            color: kCardBg,
            border: Border(top: BorderSide(color: kBorder)),
          ),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Quick Commands',
                icon: const Icon(Icons.flash_on_rounded, color: kCyan),
                onPressed: _openQuickPalette,
              ),
              Expanded(
                child: TextField(
                  controller: _ctrl,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  decoration: const InputDecoration(hintText: 'Command Astra...', border: InputBorder.none, isDense: true),
                ),
              ),
              IconButton(
                tooltip: 'Voice Input',
                icon: Icon(_listening ? Icons.stop_circle_rounded : Icons.mic_rounded,
                    color: _listening ? kRed : Colors.white70),
                onPressed: _toggleVoice,
              ),
              IconButton(
                tooltip: 'Send',
                icon: const Icon(Icons.send_rounded, color: kCyan),
                onPressed: _send,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
