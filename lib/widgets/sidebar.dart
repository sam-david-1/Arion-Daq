import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../services/parameter_registry.dart';
import '../services/settings_service.dart';
import '../state/daq_provider.dart';
import '../theme/racing_theme.dart';
import 'ai_chat_panel.dart';

class Sidebar extends StatefulWidget {
  const Sidebar({super.key});

  @override
  State<Sidebar> createState() => _SidebarState();
}

class _SidebarState extends State<Sidebar> {
  void _toggleGroup(String group) {
    SettingsService().toggleSidebarGroup(group).then((_) {
      if (mounted) setState(() {});
    });
  }

  Widget _buildGroupHeader(BuildContext context, String title, bool isCollapsed) {
    return InkWell(
      onTap: () => _toggleGroup(title),
      child: Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6, left: 14, right: 14),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              title,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontSize: 11,
                    letterSpacing: 1.0,
                    color: RacingTheme.primaryAccent,
                    fontWeight: FontWeight.bold,
                  ),
            ),
            Icon(
              isCollapsed ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_up,
              size: 14,
              color: RacingTheme.primaryAccent,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRow(BuildContext context, ParameterDefinition def, double? val) {
    final String valText = val != null ? '${val.toStringAsFixed(1)}${def.unit}' : '—';
    final Color paramColor = RacingTheme.channelColor(def.rawName);
    final Color valColor = val != null ? paramColor : RacingTheme.textMuted;

    return Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Container(
            width: 6,
            height: 6,
            margin: const EdgeInsets.only(right: 7),
            decoration: BoxDecoration(
              color: val != null ? paramColor : paramColor.withValues(alpha: 0.45),
              shape: BoxShape.circle,
            ),
          ),
          Expanded(
            child: Text(
              def.displayName,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 12,
                    color: RacingTheme.textPrimary,
                  ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          InkWell(
            onTap: val != null
                ? () {
                    Clipboard.setData(ClipboardData(text: val.toStringAsFixed(2)));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: const Text('Copied value!'),
                        duration: const Duration(milliseconds: 600),
                        backgroundColor: RacingTheme.success,
                      ),
                    );
                  }
                : null,
            borderRadius: BorderRadius.circular(4),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Text(
                valText,
                style: Theme.of(context).textTheme.displaySmall?.copyWith(
                      fontSize: 12.5,
                      color: valColor,
                      fontFamily: 'JetBrains Mono',
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStateBadge(String state) {
    Color bg = RacingTheme.elevatedPanel;
    Color accent = RacingTheme.textSecondary;
    if (state == 'ACCELERATING') {
      bg = RacingTheme.success.withValues(alpha: 0.16);
      accent = RacingTheme.success;
    } else if (state == 'BRAKING') {
      bg = RacingTheme.danger.withValues(alpha: 0.16);
      accent = RacingTheme.danger;
    } else if (state == 'COASTING') {
      bg = Colors.blueGrey.withValues(alpha: 0.25);
      accent = RacingTheme.textPrimary;
    } else if (state.contains('CORNERING')) {
      bg = RacingTheme.warning.withValues(alpha: 0.18);
      accent = RacingTheme.warning;
    } else if (state.contains('COMBINED')) {
      bg = RacingTheme.secondaryAccent.withValues(alpha: 0.18);
      accent = RacingTheme.secondaryAccent;
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      margin: const EdgeInsets.fromLTRB(14, 12, 14, 6),
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
      ),
      alignment: Alignment.center,
      child: Text(
        state.replaceAll('_', ' '),
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: accent, letterSpacing: 1.0),
      ),
    );
  }

  Widget _buildParamsList(DaqProvider provider, Map<String, double?> data, BuildContext context) {
    final Map<String, List<ParameterDefinition>> grouped = {};
    for (final String key in provider.availableChannels) {
      if (key == 'Time_ms' || key == 'Vehicle_State') continue;
      final def = ParameterRegistry().getParameter(key);
      grouped.putIfAbsent(def.group, () => []).add(def);
    }

    final children = <Widget>[
      _buildStateBadge(provider.currentVehicleState),
    ];

    final List<String> collapsedGroups = SettingsService().collapsedSidebarGroups;
    final sortedKeys = grouped.keys.toList()..sort();

    for (final String group in sortedKeys) {
      final bool isCollapsed = collapsedGroups.contains(group);
      children.add(_buildGroupHeader(context, group, isCollapsed));
      if (!isCollapsed) {
        for (final def in grouped[group]!) {
          children.add(_buildRow(context, def, data[def.rawName]));
        }
      }
    }

    children.add(_buildGroupHeader(context, 'SESSION', false));
    children.add(Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text('Status', style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 12, color: RacingTheme.textPrimary))),
          Text(
            provider.loadedLogData.isNotEmpty ? (provider.isPlaying ? 'PLAYING' : 'PAUSED') : 'IDLE',
            style: Theme.of(context).textTheme.displaySmall?.copyWith(fontSize: 13, color: RacingTheme.textMuted, fontFamily: 'JetBrains Mono'),
          ),
        ],
      ),
    ));
    children.add(Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text('Time', style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 12, color: RacingTheme.textPrimary))),
          Text(
            '${(provider.currentTimestampMs / 1000).toStringAsFixed(2)}s',
            style: Theme.of(context).textTheme.displaySmall?.copyWith(
                  fontSize: 13,
                  color: RacingTheme.primaryAccent,
                  fontFamily: 'JetBrains Mono',
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
          ),
        ],
      ),
    ));

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: children,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<DaqProvider>(
      builder: (context, provider, child) {
        final bool isSidebarCollapsed = SettingsService().isSidebarCollapsed;
        final double targetWidth = isSidebarCollapsed ? 48.0 : provider.sidebarWidth;
        final data = provider.currentSensorValues;

        return GestureDetector(
          onHorizontalDragEnd: (details) {
            if (details.primaryVelocity != null) {
              if (details.primaryVelocity! > 200) {
                provider.setAiSidebarMode(true);
              } else if (details.primaryVelocity! < -200) {
                provider.setAiSidebarMode(false);
              }
            }
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeInOut,
            width: targetWidth,
            decoration: BoxDecoration(
              color: RacingTheme.panel,
              border: Border(right: BorderSide(color: RacingTheme.border, width: 1)),
            ),
            child: ClipRect(
              child: OverflowBox(
                minWidth: provider.sidebarWidth,
                maxWidth: provider.sidebarWidth,
                alignment: Alignment.topLeft,
                child: Column(
                  children: [
                    Container(
                      height: 40,
                      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: RacingTheme.border))),
                      child: Row(
                        children: [
                          if (!isSidebarCollapsed)
                            Expanded(
                              child: InkWell(
                                onTap: () => provider.setAiSidebarMode(false),
                                child: Container(
                                  alignment: Alignment.center,
                                  color: !provider.isAiSidebarMode ? RacingTheme.primaryAccent.withValues(alpha: 0.16) : Colors.transparent,
                                  child: Text(
                                    'PARAMS',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: !provider.isAiSidebarMode ? RacingTheme.primaryAccent : RacingTheme.textMuted,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (!isSidebarCollapsed)
                            Expanded(
                              child: InkWell(
                                onTap: () => provider.setAiSidebarMode(true),
                                child: Container(
                                  alignment: Alignment.center,
                                  color: provider.isAiSidebarMode ? RacingTheme.primaryAccent.withValues(alpha: 0.16) : Colors.transparent,
                                  child: Text(
                                    'AI ✦',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: provider.isAiSidebarMode ? RacingTheme.primaryAccent : RacingTheme.textMuted,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          InkWell(
                            onTap: () {
                              SettingsService().setIsSidebarCollapsed(!isSidebarCollapsed).then((_) {
                                if (mounted) setState(() {});
                              });
                            },
                            child: Container(
                              width: isSidebarCollapsed ? 46.0 : 38.0,
                              alignment: Alignment.center,
                              child: Icon(
                                isSidebarCollapsed ? Icons.chevron_right : Icons.chevron_left,
                                size: 16,
                                color: RacingTheme.primaryAccent,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 180),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        child: isSidebarCollapsed
                            ? KeyedSubtree(key: const ValueKey('collapsed'), child: _buildCollapsedSidebar(provider))
                            : (provider.isAiSidebarMode
                                ? const KeyedSubtree(key: ValueKey('ai'), child: AiChatPanel())
                                : KeyedSubtree(key: const ValueKey('params'), child: _buildParamsList(provider, data, context))),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildCollapsedSidebar(DaqProvider provider) {
    return Column(
      children: [
        const SizedBox(height: 16),
        IconButton(
          tooltip: 'Parameters',
          onPressed: () {
            SettingsService().setIsSidebarCollapsed(false).then((_) {
              if (mounted) setState(() {});
            });
            provider.setAiSidebarMode(false);
          },
          icon: Icon(Icons.list, color: !provider.isAiSidebarMode ? RacingTheme.primaryAccent : RacingTheme.textMuted),
        ),
        const SizedBox(height: 12),
        IconButton(
          tooltip: 'AI Analyst',
          onPressed: () {
            SettingsService().setIsSidebarCollapsed(false).then((_) {
              if (mounted) setState(() {});
            });
            provider.setAiSidebarMode(true);
          },
          icon: Icon(Icons.smart_toy, color: provider.isAiSidebarMode ? RacingTheme.primaryAccent : RacingTheme.textMuted),
        ),
      ],
    );
  }
}
