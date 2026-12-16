import 'quota_control_panel.dart';
import 'command_radar_tab.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'api_client.dart';
import 'mission_tab.dart';
import 'preview_telemetry.dart';
import 'studio_tab.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const AstraApp());
}

class AstraApp extends StatelessWidget {
  const AstraApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Astra Command Pro',
        debugShowCheckedModeBanner: false,
        theme: AstraTheme.dark(),
        home: const AstraShell(),
      );
}

class AstraShell extends StatefulWidget {
  const AstraShell({super.key});
  @override
  State<AstraShell> createState() => _AstraShellState();
}

class _AstraShellState extends State<AstraShell> {
  final AstraApi _api = AstraApi();
  int _tab = 0;
  bool _ready = false;
  bool _online = false;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    await _api.loadConfig();
    final ok = await _api.checkHealth();
    if (!mounted) return;
    setState(() {
      _online = ok;
      _ready = true;
    });
  }

  Future<void> _refreshHealth() async {
    final ok = await _api.checkHealth();
    if (!mounted) return;
    setState(() => _online = ok);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(ok ? 'Astra Engine Online (:8100)' : 'Cannot reach Astra Engine'),
      backgroundColor: ok ? AstraColors.emerald : AstraColors.rose,
      duration: const Duration(seconds: 2),
    ));
  }

  Future<void> _openChromeTab([String? url]) async {
    final uri = Uri.parse(url ?? AstraApi.defaultIdeUrl);
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.inAppBrowserView);
      if (!ok) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (_) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  void _showSettings() {
    final u = TextEditingController(text: _api.baseUrl);
    final k = TextEditingController(text: _api.apiKey);
    final t = TextEditingController(text: _api.v3Token);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AstraColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 18, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('VPS Connection Config', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 14),
            TextField(controller: u, decoration: const InputDecoration(labelText: 'Engine Base URL (:8100)')),
            const SizedBox(height: 12),
            TextField(controller: k, obscureText: true, decoration: const InputDecoration(labelText: 'X-Astra-Key')),
            const SizedBox(height: 12),
            TextField(controller: t, obscureText: true, decoration: const InputDecoration(labelText: 'V3 Token (X-Astra-Token)')),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AstraColors.emerald,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () async {
                  await _api.saveConfig(u.text, k.text);
                  await _api.saveV3Token(t.text);
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _refreshHealth();
                },
                icon: const Icon(Icons.save_rounded),
                label: const Text('Save & Test Connection', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const Scaffold(body: Center(child: CircularProgressIndicator(color: AstraColors.emerald)));
    }
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 14,
        title: Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _online ? AstraColors.emerald : AstraColors.rose,
                boxShadow: [
                  BoxShadow(
                    color: _online ? const Color(0x8810B981) : const Color(0x88F43F5E),
                    blurRadius: 8,
                    spreadRadius: 1,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            const Text('ASTRA', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.6, fontSize: 16)),
            const SizedBox(width: 6),
            const AstraPill(label: 'PRO v5.0'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'AI Quota & Sources',
            onPressed: () => showQuotaSheet(context, _api, (u) { _openChromeTab(u); }),
            icon: const Icon(Icons.donut_large_rounded, color: AstraColors.amber),
          ),
          IconButton(
            tooltip: 'Open VS Code (Chrome Tab)',
            onPressed: () => _openChromeTab(),
            icon: const Icon(Icons.code_rounded, color: AstraColors.cyan),
          ),
          IconButton(tooltip: 'Health', onPressed: _refreshHealth, icon: const Icon(Icons.sync_rounded, size: 21)),
          IconButton(tooltip: 'Settings', onPressed: _showSettings, icon: const Icon(Icons.tune_rounded, size: 21)),
        ],
      ),
      body: IndexedStack(
        index: _tab,
        children: [
          MissionTab(api: _api, onOpenIde: _openChromeTab),
          StudioTab(api: _api, onOpenIde: _openChromeTab),
          PreviewTab(api: _api, onOpenIde: _openChromeTab),
          CommandRadarTab(api: _api, onOpenUrl: _openChromeTab),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: AstraColors.surface,
          border: Border(top: BorderSide(color: AstraColors.border)),
        ),
        child: NavigationBar(
          height: 64,
          backgroundColor: AstraColors.surface,
          indicatorColor: const Color(0x2610B981),
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.bolt_outlined), selectedIcon: Icon(Icons.bolt_rounded, color: AstraColors.emerald), label: 'AI Chat'),
            NavigationDestination(icon: Icon(Icons.terminal_outlined), selectedIcon: Icon(Icons.terminal_rounded, color: AstraColors.emerald), label: 'Tools'),
            NavigationDestination(icon: Icon(Icons.web_asset_outlined), selectedIcon: Icon(Icons.web_asset_rounded, color: AstraColors.emerald), label: 'Web & IDE'),
            NavigationDestination(icon: Icon(Icons.monitor_heart_outlined), selectedIcon: Icon(Icons.monitor_heart_rounded, color: AstraColors.emerald), label: 'Control'),
          ],
        ),
      ),
    );
  }
}
