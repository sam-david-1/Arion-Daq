import 'dart:ui';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';

import 'services/file_service.dart';
import 'services/parameter_registry.dart';
import 'state/daq_provider.dart';
import 'theme/mobile_theme.dart';
import 'theme/racing_theme.dart';
import 'views/mobile/mobile_history_screen.dart';
import 'views/mobile/mobile_home_screen.dart';
import 'views/mobile/mobile_settings_screen.dart';
import 'views/mobile/mobile_telemetry_screen.dart';
import 'views/pit_sync_tab.dart';
import 'widgets/smart_detection_dialog.dart';
import 'widgets/theme_picker_sheet.dart';

class MobileDashboardShell extends StatefulWidget {
  const MobileDashboardShell({super.key});

  @override
  State<MobileDashboardShell> createState() => _MobileDashboardShellState();
}

class _MobileDashboardShellState extends State<MobileDashboardShell> {
  int _bottomNavIndex = 0;
  final FileService _fileService = FileService();

  static const List<Widget> _mainTabs = [
    MobileHomeScreen(),
    MobileTelemetryScreen(),
    PitSyncTab(isMobile: true),
    MobileHistoryScreen(),
    MobileSettingsScreen(),
  ];

  @override
  void initState() {
    super.initState();
    _syncSystemUiOverlay();
  }

  void _syncSystemUiOverlay() {
    final isLight = RacingTheme.isLight;
    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isLight ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: RacingTheme.panel,
      systemNavigationBarIconBrightness: isLight ? Brightness.dark : Brightness.light,
    ));
  }

  Future<void> _pickAndLoadFile(DaqProvider provider) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv', 'txt'],
    );

    if (result != null && result.files.single.path != null) {
      try {
        final path = result.files.single.path!;
        final filename = result.files.single.name;
        final data = await _fileService.parseCsvLog(path);
        if (data.isNotEmpty) {
          final int duration = data.last['Time_ms']?.toInt() ?? 0;
          provider.loadLogData(data, duration, filename: filename, filepath: path);

          final unknown = ParameterRegistry().unknownRawNames;
          if (unknown.isNotEmpty && mounted && !provider.hasShownSmartDetection) {
            provider.markSmartDetectionShown();
            showDialog(
              context: context,
              barrierDismissible: false,
              builder: (context) => SmartDetectionDialog(unknownChannels: unknown),
            );
          }
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to load file: $e'), backgroundColor: MobileTheme.dangerGlow),
          );
        }
      }
    }
  }

  PreferredSizeWidget _buildAppBar(BuildContext context, DaqProvider provider) {
    final bool hasData = provider.loadedLogData.isNotEmpty;
    final String statusText = hasData ? (provider.isPlaying ? 'REPLAY' : 'PAUSED') : 'NO LOG';
    final Color statusColor = hasData ? MobileTheme.successGlow : RacingTheme.textMuted;

    return AppBar(
      backgroundColor: Colors.transparent,
      elevation: 0,
      flexibleSpace: ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: Container(
            decoration: BoxDecoration(
              color: RacingTheme.panel.withValues(alpha: 0.72),
              border: Border(bottom: BorderSide(color: RacingTheme.border.withValues(alpha: 0.5))),
            ),
          ),
        ),
      ),
      title: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: MobileTheme.primaryNeon,
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: MobileTheme.primaryNeon.withValues(alpha: 0.6), blurRadius: 8)],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            'ARION DAQ',
            style: Theme.of(context).textTheme.displaySmall?.copyWith(
                  color: MobileTheme.textBright,
                  fontSize: 16,
                  letterSpacing: 1.2,
                ),
          ),
        ],
      ),
      actions: [
        Center(
          child: Container(
            margin: const EdgeInsets.only(right: 4),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: MobileTheme.glassDecoration(radius: 10, isActive: hasData),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: statusColor,
                    shape: BoxShape.circle,
                    boxShadow: [BoxShadow(color: statusColor.withValues(alpha: 0.5), blurRadius: 5)],
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  statusText,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: MobileTheme.textBright,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ],
            ),
          ),
        ),
        IconButton(
          tooltip: 'Display Themes',
          icon: Icon(Icons.palette_outlined, size: 22, color: MobileTheme.primaryNeon),
          onPressed: () => showArionThemePicker(context, asSheet: true),
        ),
        IconButton(
          tooltip: 'Open CSV Log',
          icon: Icon(Icons.folder_open_rounded, size: 22, color: MobileTheme.primaryNeon),
          onPressed: () => _pickAndLoadFile(provider),
        ),
      ],
    );
  }

  Widget _buildCompactReplayBar() {
    return Consumer<DaqProvider>(
      builder: (context, provider, _) {
        if (provider.loadedLogData.isEmpty) return const SizedBox.shrink();

        final double maxMs = provider.totalDurationMs > 0 ? provider.totalDurationMs.toDouble() : 1.0;
        final double currentMs = provider.currentTimestampMs.toDouble().clamp(0.0, maxMs);
        final String timeStr = '${(currentMs / 1000).toStringAsFixed(1)}s';

        return Container(
          height: 54,
          decoration: BoxDecoration(
            color: RacingTheme.panel,
            border: Border(top: BorderSide(color: RacingTheme.border)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              IconButton(
                icon: Icon(Icons.stop_rounded, size: 24, color: RacingTheme.textPrimary),
                onPressed: provider.stopPlayback,
              ),
              IconButton(
                icon: Icon(
                  provider.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: 28,
                  color: RacingTheme.primaryAccent,
                ),
                onPressed: provider.togglePlayback,
              ),
              SizedBox(
                width: 48,
                child: Text(
                  timeStr,
                  style: TextStyle(
                    fontFamily: 'JetBrains Mono',
                    fontSize: 12,
                    color: RacingTheme.textPrimary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Expanded(
                child: SliderTheme(
                  data: SliderThemeData(
                    trackHeight: 4,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                    overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                    activeTrackColor: RacingTheme.primaryAccent,
                    inactiveTrackColor: RacingTheme.border,
                    thumbColor: RacingTheme.primaryAccent,
                  ),
                  child: Slider(
                    value: currentMs,
                    min: 0,
                    max: maxMs,
                    onChanged: provider.totalDurationMs > 0
                        ? (val) => provider.seekTo(val.toInt())
                        : null,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Selector<DaqProvider, ({String themeId, bool hasData, bool isPlaying})>(
      selector: (_, p) => (
        themeId: p.selectedThemeId,
        hasData: p.loadedLogData.isNotEmpty,
        isPlaying: p.isPlaying,
      ),
      builder: (context, state, _) {
        _syncSystemUiOverlay();
        final provider = Provider.of<DaqProvider>(context, listen: false);
        return Scaffold(
          backgroundColor: MobileTheme.backgroundStart,
          appBar: _buildAppBar(context, provider),
          body: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [MobileTheme.backgroundStart, MobileTheme.backgroundEnd],
              ),
            ),
            child: Stack(
              children: [
                Column(
                  children: [
                    Expanded(
                      child: IndexedStack(
                        index: _bottomNavIndex,
                        children: _mainTabs,
                      ).animate(key: ValueKey(_bottomNavIndex)).fadeIn(duration: 180.ms),
                    ),
                    _buildCompactReplayBar(),
                    const SizedBox(height: 86),
                  ],
                ),
                Positioned(
                  bottom: 16,
                  left: 14,
                  right: 14,
                  child: SafeArea(
                    top: false,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(28),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                        child: Container(
                          height: 64,
                          decoration: MobileTheme.glassDecoration(radius: 28, isActive: false),
                          child: Row(
                            children: [
                              Expanded(child: _buildNavItem(Icons.dashboard_rounded, 'Home', 0)),
                              Expanded(child: _buildNavItem(Icons.speed_rounded, 'Live', 1)),
                              Expanded(child: _buildNavItem(Icons.wifi_tethering, 'Pit Sync', 2)),
                              Expanded(child: _buildNavItem(Icons.history_rounded, 'History', 3)),
                              Expanded(child: _buildNavItem(Icons.settings_rounded, 'Settings', 4)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildNavItem(IconData icon, String label, int index) {
    final bool isSelected = _bottomNavIndex == index;
    return GestureDetector(
      onTap: () => setState(() => _bottomNavIndex = index),
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? MobileTheme.primaryNeon.withValues(alpha: 0.14) : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              color: isSelected ? MobileTheme.primaryNeon : MobileTheme.textMuted,
              size: isSelected ? 24 : 21,
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                color: isSelected ? MobileTheme.textBright : MobileTheme.textMuted,
                fontSize: 10,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
