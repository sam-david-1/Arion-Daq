import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

import 'mobile_dashboard_shell.dart';
import 'services/settings_service.dart';
import 'state/daq_provider.dart';
import 'state/pit_sync_provider.dart';
import 'theme/arion_themes.dart';
import 'theme/mobile_theme.dart';
import 'theme/racing_theme.dart';
import 'views/analysis_tab.dart';
import 'views/brake_system_tab.dart';
import 'views/channels_tab.dart';
import 'views/convert_tab.dart';
import 'views/dynamics_tab.dart';
import 'views/overview_tab.dart';
import 'views/pit_sync_tab.dart';
import 'views/serial_tab.dart';
import 'views/session_history_tab.dart';
import 'views/settings_tab.dart';
import 'views/splash_screen.dart';
import 'views/track_map_tab.dart';
import 'widgets/bottom_replay_bar.dart';
import 'widgets/custom_title_bar.dart';
import 'widgets/sidebar.dart';
import 'widgets/status_bar.dart';
import 'widgets/top_bar.dart';

final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SettingsService().init();
  RacingTheme.applyPreset(ArionThemes.byId(SettingsService().selectedThemeId));

  if (!kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
    await windowManager.ensureInitialized();
    const WindowOptions windowOptions = WindowOptions(
      size: Size(1440, 900),
      minimumSize: Size(1100, 680),
      center: true,
      backgroundColor: Color(0xFF080B10),
      title: 'ARION DAQ - AR27',
      titleBarStyle: TitleBarStyle.hidden,
    );
    windowManager.waitUntilReadyToShow(windowOptions, () async {
      await windowManager.show();
      await windowManager.focus();
      await windowManager.maximize();
    });
  }

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => DaqProvider()),
        ChangeNotifierProvider(create: (_) => PitSyncProvider()),
      ],
      child: const ArionDaqApp(),
    ),
  );
}

bool _hasSeenSplash = false;

class ArionDaqApp extends StatefulWidget {
  const ArionDaqApp({super.key});

  @override
  State<ArionDaqApp> createState() => _ArionDaqAppState();
}

class _ArionDaqAppState extends State<ArionDaqApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!_hasSeenSplash) {
      Future.delayed(const Duration(milliseconds: 1900), () {
        _hasSeenSplash = true;
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    Provider.of<PitSyncProvider>(context, listen: false).handleAppLifecycleState(state);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Selector<DaqProvider, String>(
      selector: (_, p) => p.selectedThemeId,
      builder: (context, themeId, child) {
        final bool isDesktop = kIsWeb || (Platform.isWindows || Platform.isMacOS || Platform.isLinux);
        return MaterialApp(
          scaffoldMessengerKey: scaffoldMessengerKey,
          title: 'ARION DAQ',
          theme: isDesktop ? RacingTheme.getTheme() : MobileTheme.getTheme(),
          themeAnimationDuration: const Duration(milliseconds: 220),
          home: _hasSeenSplash
              ? (isDesktop ? const MainDashboardShell() : const MobileDashboardShell())
              : const SplashScreen(),
          debugShowCheckedModeBanner: false,
        );
      },
    );
  }
}

class MainDashboardShell extends StatefulWidget {
  const MainDashboardShell({super.key});

  @override
  State<MainDashboardShell> createState() => _MainDashboardShellState();
}

class _MainDashboardShellState extends State<MainDashboardShell> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  int _currentTabIndex = 0;

  static const List<String> _tabNames = [
    'ANALYSIS',
    'OVERVIEW',
    'BRAKES',
    'DYNAMICS',
    'CHANNELS',
    'HISTORY',
    'CONVERT',
    'MAP',
    'SERIAL',
    'PIT SYNC',
    'SETTINGS',
  ];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: _tabNames.length, vsync: this);
    _tabController.addListener(_onTabChanged);
  }

  void _onTabChanged() {
    if (!mounted) return;
    if (_currentTabIndex != _tabController.index) {
      setState(() => _currentTabIndex = _tabController.index);
    }
    if (!_tabController.indexIsChanging) {
      Provider.of<DaqProvider>(context, listen: false)
          .setActiveTabName(_tabNames[_tabController.index]);
    }
  }

  @override
  void dispose() {
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Selector<DaqProvider, String>(
      selector: (_, p) => p.selectedThemeId,
      builder: (context, _, _) {
        return Scaffold(
          backgroundColor: RacingTheme.background,
          body: AnimatedContainer(
            duration: const Duration(milliseconds: 280),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  RacingTheme.background,
                  RacingTheme.current.backgroundGradientEnd,
                ],
              ),
            ),
            child: Column(
              children: [
                const CustomTitleBar(),
                TopBar(tabController: _tabController),
                Expanded(
                  child: Row(
                    children: [
                      const Sidebar(),
                      MouseRegion(
                        cursor: SystemMouseCursors.resizeLeftRight,
                        child: GestureDetector(
                          onHorizontalDragUpdate: (details) {
                            final provider = Provider.of<DaqProvider>(context, listen: false);
                            double maxW = MediaQuery.of(context).size.width * 0.4;
                            if (maxW < 300) maxW = 300;
                            if (maxW > 600) maxW = 600;
                            double newW = provider.sidebarWidth + details.delta.dx;
                            if (newW > maxW) newW = maxW;
                            provider.setSidebarWidth(newW);
                          },
                          child: Container(
                            width: 4,
                            color: Colors.transparent,
                          ),
                        ),
                      ),
                      Expanded(
                        child: TweenAnimationBuilder<double>(
                          key: ValueKey(_currentTabIndex),
                          tween: Tween(begin: 0.0, end: 1.0),
                          duration: const Duration(milliseconds: 210),
                          curve: Curves.easeOutCubic,
                          builder: (context, v, child) => Opacity(
                            opacity: v,
                            child: Transform.translate(
                              offset: Offset(0, (1.0 - v) * 8.0),
                              child: child,
                            ),
                          ),
                          child: TabBarView(
                            controller: _tabController,
                            physics: const NeverScrollableScrollPhysics(),
                            children: const [
                              AnalysisTab(),
                              OverviewTab(),
                              BrakeSystemTab(),
                              DynamicsTab(),
                              ChannelsTab(),
                              SessionHistoryTab(),
                              ConvertTab(),
                              TrackMapTab(),
                              SerialTab(),
                              PitSyncTab(isMobile: false),
                              SettingsTab(),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const BottomReplayBar(),
                const StatusBar(),
              ],
            ),
          ),
        );
      },
    );
  }
}
