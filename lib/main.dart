import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'services/system_file_bridge.dart';
import 'state/app_state.dart';
import 'ui/screens/automation_screen.dart';
import 'ui/screens/drives_screen.dart';
import 'ui/screens/quick_pdf_screen.dart';
import 'ui/screens/settings_screen.dart';
import 'ui/screens/tasks_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final appState = AppState();
  await appState.init();
  final fileBridge = SystemFileBridge();
  runApp(CloudPdfPilotApp(appState: appState, fileBridge: fileBridge));
}

class CloudPdfPilotApp extends StatelessWidget {
  const CloudPdfPilotApp({
    super.key,
    required this.appState,
    this.fileBridge,
  });

  final AppState appState;
  final SystemFileBridge? fileBridge;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CloudPDF Pilot',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF2563EB),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF3B82F6),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: HomeShell(
        appState: appState,
        fileBridge: fileBridge ?? SystemFileBridge(),
      ),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.appState,
    required this.fileBridge,
  });

  final AppState appState;
  final SystemFileBridge fileBridge;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tabIndex = 0;
  List<IncomingPdfFile> _pendingIncoming = [];
  StreamSubscription<List<IncomingPdfFile>>? _incomingSub;

  @override
  void initState() {
    super.initState();
    _initIncomingFiles();
  }

  Future<void> _initIncomingFiles() async {
    _incomingSub = widget.fileBridge.onIncomingFiles.listen((files) {
      if (!mounted || files.isEmpty) return;
      setState(() {
        _pendingIncoming = [..._pendingIncoming, ...files];
        _tabIndex = 0;
      });
    });

    final initial = await widget.fileBridge.consumePendingIncomingFiles();
    if (!mounted || initial.isEmpty) return;
    setState(() {
      _pendingIncoming = [..._pendingIncoming, ...initial];
      _tabIndex = 0;
    });
  }

  @override
  void dispose() {
    _incomingSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.appState,
      builder: (context, _) {
        final activeCount = widget.appState.activeTasks.length;
        final pages = [
          QuickPdfScreen(
            appState: widget.appState,
            fileBridge: widget.fileBridge,
            incomingFiles: _pendingIncoming,
            onClearIncoming: () {
              if (_pendingIncoming.isNotEmpty) {
                setState(() => _pendingIncoming = []);
              }
            },
          ),
          DrivesScreen(appState: widget.appState),
          AutomationScreen(appState: widget.appState),
          TasksScreen(appState: widget.appState),
          SettingsScreen(appState: widget.appState),
        ];

        return Scaffold(
          body: IndexedStack(index: _tabIndex, children: pages),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _tabIndex,
            onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
            destinations: [
              const NavigationDestination(
                icon: Icon(Icons.bolt_outlined),
                selectedIcon: Icon(Icons.bolt),
                label: '快捷',
              ),
              const NavigationDestination(
                icon: Icon(Icons.cloud_outlined),
                selectedIcon: Icon(Icons.cloud),
                label: '网盘',
              ),
              const NavigationDestination(
                icon: Icon(Icons.auto_mode_outlined),
                selectedIcon: Icon(Icons.auto_mode),
                label: '自动化',
              ),
              NavigationDestination(
                icon: Badge(
                  isLabelVisible: activeCount > 0,
                  label: Text('$activeCount'),
                  child: const Icon(Icons.task_alt_outlined),
                ),
                selectedIcon: Badge(
                  isLabelVisible: activeCount > 0,
                  label: Text('$activeCount'),
                  child: const Icon(Icons.task_alt),
                ),
                label: '任务',
              ),
              const NavigationDestination(
                icon: Icon(Icons.settings_outlined),
                selectedIcon: Icon(Icons.settings),
                label: '设置',
              ),
            ],
          ),
        );
      },
    );
  }
}
