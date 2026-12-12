import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'api_client.dart';
import 'mission_tab.dart';
import 'preview_telemetry.dart';
import 'studio_tab.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: kOledBg,
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  runApp(const AstraCommandProApp());
}

class AstraCommandProApp extends StatelessWidget {
  const AstraCommandProApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Astra Command Pro',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: kOledBg,
        colorScheme: const ColorScheme.dark(primary: kCyan, secondary: kIndigo, surface: kCardBg),
        appBarTheme: const AppBarTheme(backgroundColor: kOledBg, elevation: 0, surfaceTintColor: Colors.transparent),
      ),
      home: const CommandShell(),
    );
  }
}

class CommandShell extends StatefulWidget {
  const CommandShell({super.key});

  @override
  State<CommandShell> createState() => _CommandShellState();
}

class _CommandShellState extends State<CommandShell> with WidgetsBindingObserver {
  final AstraApi _api = AstraApi();
  final GlobalKey<MissionTabState> _missionKey = GlobalKey<MissionTabState>();
  int _index = 0;
  bool _ready = false;
  bool _online = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _boot();
  }

  Future<void> _boot() async {
    await _api.loadConfig();
    if (!mounted) return;
    setState(() => _ready = true);
    _checkStatus();
  }

  Future<void> _checkStatus() async {
    final ok = await _api.checkHealth();
    if (mounted) setState(() => _online = ok);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _missionKey.currentState?.suspendForZeroBattery();
    } else if (state == AppLifecycleState.resumed) {
      _checkStatus();
      _missionKey.currentState?.resumeConnection();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _openSettings() {
    final urlCtrl = TextEditingController(text: _api.baseUrl);
    final keyCtrl = TextEditingController(text: _api.apiKey);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCardBg,
        title: const Text('Tailscale Engine Settings'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: urlCtrl, decoration: const InputDecoration(labelText: 'VPS Engine URL')),
            const SizedBox(height: 12),
            TextField(controller: keyCtrl, obscureText: true, decoration: const InputDecoration(labelText: 'Astra API Key')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              await _api.saveConfig(urlCtrl.text, keyCtrl.text);
              if (ctx.mounted) Navigator.pop(ctx);
              await _checkStatus();
              _missionKey.currentState?.resumeConnection();
            },
            child: const Text('Save & Connect'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _online ? kGreen : kRed,
                boxShadow: [BoxShadow(color: (_online ? kGreen : kRed).withAlpha(140), blurRadius: 8)],
              ),
            ),
            const SizedBox(width: 10),
            const Text('ASTRA COMMAND PRO',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh Connection',
            icon: const Icon(Icons.sync_rounded, size: 20),
            onPressed: () {
              HapticFeedback.lightImpact();
              _checkStatus();
            },
          ),
          IconButton(tooltip: 'Engine Settings', icon: const Icon(Icons.tune_rounded, size: 20), onPressed: _openSettings),
        ],
      ),
      body: IndexedStack(
        index: _index,
        children: [
          MissionTab(key: _missionKey, api: _api),
          StudioTab(api: _api),
          PreviewTab(api: _api),
          TelemetryTab(api: _api),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        backgroundColor: kCardBg,
        indicatorColor: const Color.fromRGBO(0, 229, 255, 0.16),
        selectedIndex: _index,
        onDestinationSelected: (i) {
          HapticFeedback.selectionClick();
          setState(() => _index = i);
        },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.bolt_rounded), label: 'Mission'),
          NavigationDestination(icon: Icon(Icons.code_rounded), label: 'Studio'),
          NavigationDestination(icon: Icon(Icons.web_rounded), label: 'Preview'),
          NavigationDestination(icon: Icon(Icons.monitor_heart_rounded), label: 'Telemetry'),
        ],
      ),
    );
  }
}
