import 'dart:io';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:provider/provider.dart';

import '../services/ai_service.dart';
import '../services/parameter_registry.dart';
import '../services/settings_service.dart';
import '../state/daq_provider.dart';
import '../theme/racing_theme.dart';
import '../widgets/channel_selector_list.dart';

class AnalysisTab extends StatefulWidget {
  const AnalysisTab({super.key});

  @override
  State<AnalysisTab> createState() => _AnalysisTabState();
}

class _AnalysisTabState extends State<AnalysisTab> {
  List<String> _selectedChannels = [];
  String _lastLoadedFile = '';
  bool _isGeneratingSetup = false;
  String _setupRecommendations = '';

  void _syncSelectedChannels(DaqProvider provider) {
    if (provider.availableChannels.isEmpty) return;
    if (_lastLoadedFile == provider.loadedFileName && _selectedChannels.isNotEmpty) return;
    _lastLoadedFile = provider.loadedFileName;

    final saved = SettingsService().getSelectedChannels('analysis');
    if (saved.isEmpty) {
      _selectedChannels = List.from(provider.availableChannels);
    } else {
      _selectedChannels = saved.where((c) => provider.availableChannels.contains(c)).toList();
      if (_selectedChannels.isEmpty) {
        _selectedChannels = List.from(provider.availableChannels.take(6));
      }
    }
  }

  void _toggleChannel(String channel, bool? value) {
    setState(() {
      if (value == true) {
        if (!_selectedChannels.contains(channel)) _selectedChannels.add(channel);
      } else {
        _selectedChannels.remove(channel);
      }
      SettingsService().setSelectedChannels('analysis', _selectedChannels);
    });
  }

  void _selectAll(List<String> available) => setState(() {
        _selectedChannels = List.from(available);
        SettingsService().setSelectedChannels('analysis', _selectedChannels);
      });
  void _selectNone() => setState(() {
        _selectedChannels.clear();
        SettingsService().setSelectedChannels('analysis', _selectedChannels);
      });
  void _selectRaw(List<String> available) => setState(() {
        _selectedChannels = available.where((c) => !ParameterRegistry().getParameter(c).isDerived).toList();
        SettingsService().setSelectedChannels('analysis', _selectedChannels);
      });
  void _selectDerived(List<String> available) => setState(() {
        _selectedChannels = available.where((c) => ParameterRegistry().getParameter(c).isDerived).toList();
        SettingsService().setSelectedChannels('analysis', _selectedChannels);
      });

  Widget _buildStatCard(BuildContext context, String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: RacingTheme.border.withValues(alpha: 0.6)))),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          Text(value, style: Theme.of(context).textTheme.displaySmall?.copyWith(fontSize: 13, color: RacingTheme.primaryAccent)),
        ],
      ),
    );
  }

  Widget _buildHistogram(BuildContext context, String title, Map<String, double> data, Color color) {
    if (data.isEmpty) {
      return Center(child: Text('$title\nNo distribution available', textAlign: TextAlign.center, style: RacingTheme.chartTitleStyle));
    }

    final barGroups = <BarChartGroupData>[];
    double maxY = 0;
    int i = 0;

    final sortedKeys = data.keys.toList()
      ..sort((a, b) {
        final double numA = double.tryParse(a.split('-')[0]) ?? 0;
        final double numB = double.tryParse(b.split('-')[0]) ?? 0;
        return numA.compareTo(numB);
      });

    for (final key in sortedKeys) {
      final double val = data[key]!;
      if (val > maxY) maxY = val;
      barGroups.add(BarChartGroupData(
        x: i,
        barRods: [
          BarChartRodData(
            toY: val,
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [color, color.withValues(alpha: 0.45)],
            ),
            width: 18,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(5)),
          ),
        ],
      ));
      i++;
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: Text(title, style: RacingTheme.chartTitleStyle),
        ),
        Expanded(
          child: RepaintBoundary(
            child: BarChart(
              BarChartData(
                maxY: maxY > 0 ? maxY * 1.1 : 1.0,
                barGroups: barGroups,
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 44,
                      interval: maxY > 0 ? (maxY / 5).clamp(0.5, double.infinity) : 1.0,
                      getTitlesWidget: (val, meta) {
                        if (val == meta.max || val == meta.min) return const SizedBox.shrink();
                        final text = val >= 1000 ? '${(val / 1000).toStringAsFixed(1)}k' : val.toStringAsFixed(0);
                        return Padding(
                          padding: const EdgeInsets.only(right: 8.0),
                          child: Text(text, style: TextStyle(color: RacingTheme.textPrimary, fontSize: 11), textAlign: TextAlign.right),
                        );
                      },
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 38,
                      getTitlesWidget: (val, meta) {
                        final idx = val.toInt();
                        if (idx >= 0 && idx < sortedKeys.length) {
                          return SideTitleWidget(
                            meta: meta,
                            child: SizedBox(
                              width: 44,
                              child: Text(
                                sortedKeys[idx],
                                style: TextStyle(color: RacingTheme.textMuted, fontSize: 9),
                                textAlign: TextAlign.center,
                                overflow: TextOverflow.ellipsis,
                                maxLines: 2,
                              ),
                            ),
                          );
                        }
                        return const SizedBox.shrink();
                      },
                    ),
                  ),
                ),
                borderData: FlBorderData(show: false),
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: true,
                  getDrawingVerticalLine: (_) => FlLine(color: RacingTheme.gridLine, strokeWidth: 1),
                  getDrawingHorizontalLine: (_) => FlLine(color: RacingTheme.gridLine, strokeWidth: 1),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDesktopLayout(BuildContext context, DaqProvider provider, bool hasData) {
    return Padding(
      padding: const EdgeInsets.all(18.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(Icons.analytics_outlined, color: RacingTheme.primaryAccent, size: 18),
                  const SizedBox(width: 8),
                  Text('SESSION ANALYSIS', style: RacingTheme.chartTitleStyle.copyWith(fontSize: 14, letterSpacing: 0.8)),
                ],
              ),
              if (hasData)
                ElevatedButton.icon(
                  onPressed: () {
                    provider.askAi('Provide a comprehensive AI analysis summary for the entire session across all channels.');
                    provider.setAiSidebarMode(true);
                  },
                  icon: const Icon(Icons.auto_awesome, size: 14),
                  label: const Text('Analyze Whole Session'),
                  style: ElevatedButton.styleFrom(minimumSize: const Size(0, 34)),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _selectedChannels.isEmpty || !hasData
                      ? Center(
                          child: Text(
                            hasData ? 'Select channels on the right to inspect distributions' : 'Load a CSV session to analyze channels',
                            style: TextStyle(color: RacingTheme.textMuted),
                          ),
                        )
                      : ListView.builder(
                          itemCount: _selectedChannels.length,
                          itemBuilder: (context, index) {
                            final String channel = _selectedChannels[index];
                            final data = provider.getChannelAnalysis(channel);
                            final def = ParameterRegistry().getParameter(channel);
                            final Color color = RacingTheme.channelColor(channel);

                            if (data.isEmpty) {
                              return Container(
                                height: 120,
                                margin: const EdgeInsets.only(bottom: 14),
                                decoration: RacingTheme.cardDecoration(radius: 10),
                                alignment: Alignment.center,
                                child: Text('${def.displayName}: Data not available', style: RacingTheme.chartTitleStyle),
                              );
                            }

                            return Container(
                              height: 320,
                              margin: const EdgeInsets.only(bottom: 16),
                              child: Row(
                                children: [
                                  Expanded(
                                    flex: 1,
                                    child: Container(
                                      padding: const EdgeInsets.all(12),
                                      decoration: RacingTheme.cardDecoration(radius: 10),
                                      child: Column(
                                        children: [
                                          Row(
                                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  def.displayName.toUpperCase(),
                                                  style: RacingTheme.chartTitleStyle.copyWith(color: color),
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              ),
                                              InkWell(
                                                onTap: () {
                                                  provider.askAi('Analyze the distribution and statistics of the $channel channel for this session.');
                                                  provider.setAiSidebarMode(true);
                                                },
                                                child: Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                                  decoration: BoxDecoration(
                                                    color: color.withValues(alpha: 0.16),
                                                    borderRadius: BorderRadius.circular(6),
                                                    border: Border.all(color: color.withValues(alpha: 0.7)),
                                                  ),
                                                  child: Text('✦ Ask AI', style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.bold)),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const Divider(height: 14),
                                          _buildStatCard(context, 'Max', (data['max'] as double).toStringAsFixed(1)),
                                          _buildStatCard(context, 'Min', (data['min'] as double).toStringAsFixed(1)),
                                          _buildStatCard(context, 'Avg', (data['avg'] as double).toStringAsFixed(1)),
                                          _buildStatCard(context, 'Volatility (SD)', (data['stdDev'] as double).toStringAsFixed(2)),
                                          _buildStatCard(context, 'Aggression', (data['aggression'] as double).toStringAsFixed(2)),
                                          _buildStatCard(context, 'Time > 80%', '${(data['timeInZone'] as double).toStringAsFixed(1)}s'),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    flex: 3,
                                    child: Container(
                                      padding: const EdgeInsets.all(12),
                                      decoration: RacingTheme.cardDecoration(radius: 10),
                                      child: _buildHistogram(
                                        context,
                                        '${def.displayName.toUpperCase()} DISTRIBUTION',
                                        data['histogram'] as Map<String, double>,
                                        color,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
                const SizedBox(width: 14),
                Container(
                  width: 225,
                  decoration: RacingTheme.cardDecoration(radius: 10),
                  child: ChannelSelectorList(
                    availableChannels: provider.availableChannels,
                    selectedChannels: _selectedChannels,
                    onToggle: _toggleChannel,
                    onSelectAll: () => _selectAll(provider.availableChannels),
                    onSelectNone: _selectNone,
                    onSelectRaw: () => _selectRaw(provider.availableChannels),
                    onSelectDerived: () => _selectDerived(provider.availableChannels),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileLayout(BuildContext context, DaqProvider provider, bool hasData) {
    final bool isLandscape = MediaQuery.of(context).orientation == Orientation.landscape;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(12.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: provider.availableChannels.map((channel) {
                final selected = _selectedChannels.contains(channel);
                return Padding(
                  padding: const EdgeInsets.only(right: 8.0),
                  child: FilterChip(
                    label: Text(
                      channel,
                      style: TextStyle(
                        fontSize: 11,
                        color: selected ? RacingTheme.primaryAccentText : RacingTheme.textPrimary,
                      ),
                    ),
                    selected: selected,
                    selectedColor: RacingTheme.primaryAccent,
                    backgroundColor: RacingTheme.panel,
                    onSelected: (val) => _toggleChannel(channel, val),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 14),
          if (_selectedChannels.isEmpty || !hasData)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(32.0),
                child: Text('Select channels or load data', style: TextStyle(color: RacingTheme.textMuted)),
              ),
            )
          else
            Column(
              children: _selectedChannels.map((channel) {
                final data = provider.getChannelAnalysis(channel);
                if (data.isEmpty) return const SizedBox.shrink();
                final def = ParameterRegistry().getParameter(channel);
                final color = RacingTheme.channelColor(channel);

                return Padding(
                  padding: const EdgeInsets.only(bottom: 16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: RacingTheme.cardDecoration(radius: 10),
                        child: Column(
                          children: [
                            Text(def.displayName.toUpperCase(), style: RacingTheme.chartTitleStyle.copyWith(color: color)),
                            const Divider(),
                            GridView.count(
                              crossAxisCount: isLandscape ? 3 : 2,
                              childAspectRatio: 3,
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              children: [
                                _buildStatCard(context, 'Max', (data['max'] as double).toStringAsFixed(1)),
                                _buildStatCard(context, 'Min', (data['min'] as double).toStringAsFixed(1)),
                                _buildStatCard(context, 'Avg', (data['avg'] as double).toStringAsFixed(1)),
                                _buildStatCard(context, 'Vol (SD)', (data['stdDev'] as double).toStringAsFixed(2)),
                                _buildStatCard(context, 'Aggr.', (data['aggression'] as double).toStringAsFixed(2)),
                                _buildStatCard(context, 'T > 80%', '${(data['timeInZone'] as double).toStringAsFixed(1)}s'),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        height: 240,
                        padding: const EdgeInsets.all(10),
                        decoration: RacingTheme.cardDecoration(radius: 10),
                        child: _buildHistogram(context, '${def.displayName} DISTRIBUTION', data['histogram'] as Map<String, double>, color),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          if (hasData) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: RacingTheme.cardDecoration(radius: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.auto_awesome, color: RacingTheme.primaryAccent, size: 16),
                          const SizedBox(width: 8),
                          Text('SETUP RECOMMENDATIONS', style: RacingTheme.chartTitleStyle.copyWith(color: RacingTheme.primaryAccent)),
                        ],
                      ),
                      ElevatedButton.icon(
                        icon: _isGeneratingSetup
                            ? SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2, color: RacingTheme.primaryAccentText))
                            : const Icon(Icons.auto_awesome, size: 14),
                        label: const Text('Generate ✦', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                        style: ElevatedButton.styleFrom(minimumSize: const Size(110, 32)),
                        onPressed: _isGeneratingSetup
                            ? null
                            : () async {
                                setState(() => _isGeneratingSetup = true);
                                final contextStr = provider.buildAiContext();
                                final res = await AiService.ask(
                                  '',
                                  contextStr,
                                  [],
                                  'Based on this data, what setup changes would you recommend? Consider ride height, brake bias, and suspension data if available.',
                                );
                                if (!mounted) return;
                                setState(() {
                                  _isGeneratingSetup = false;
                                  _setupRecommendations = res;
                                });
                              },
                      ),
                    ],
                  ),
                  if (_setupRecommendations.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    MarkdownBody(
                      data: _setupRecommendations,
                      styleSheet: MarkdownStyleSheet(
                        p: TextStyle(fontSize: 12, color: RacingTheme.textPrimary, height: 1.5),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Selector<DaqProvider, ({String themeId, String file, int samples, int chCount})>(
      selector: (_, p) => (
        themeId: p.selectedThemeId,
        file: p.loadedFileName,
        samples: p.sampleCount,
        chCount: p.availableChannels.length,
      ),
      builder: (context, s, _) {
        final provider = Provider.of<DaqProvider>(context, listen: false);
        _syncSelectedChannels(provider);
        final bool hasData = provider.loadedLogData.isNotEmpty;

        if (!kIsWeb && Platform.isAndroid) {
          return _buildMobileLayout(context, provider, hasData);
        }
        return _buildDesktopLayout(context, provider, hasData);
      },
    );
  }
}
