import 'dart:io';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/parameter_registry.dart';
import '../services/settings_service.dart';
import '../state/daq_provider.dart';
import '../theme/racing_theme.dart';
import '../widgets/zoomable_chart.dart';

class ChannelsTab extends StatefulWidget {
  const ChannelsTab({super.key});

  @override
  State<ChannelsTab> createState() => _ChannelsTabState();
}

class _ChannelsTabState extends State<ChannelsTab> {
  String? _editingChannel;
  final TextEditingController _editCtrl = TextEditingController();

  @override
  void dispose() {
    _editCtrl.dispose();
    super.dispose();
  }

  Widget _buildOverlayChart(
    DaqProvider provider,
    List<String> selected,
    double minX,
    double maxX,
  ) {
    final bool isSmoothed = SettingsService().enableTelemetrySmoothing;
    final double lineWidth = SettingsService().chartLineThickness.clamp(1.0, 2.8);
    final bool allowDots = SettingsService().showDataPoints;
    final Color primaryColor = selected.isNotEmpty
        ? RacingTheme.channelColor(selected.first)
        : RacingTheme.primaryAccent;

    return selected.isEmpty
        ? Container(
            decoration: RacingTheme.cardDecoration(radius: 12),
            child: Center(child: Text('Select channels to overlay', style: Theme.of(context).textTheme.bodySmall)),
          )
        : ZoomableChart(
            originalMinX: minX,
            originalMaxX: maxX,
            accentColor: primaryColor,
            isSmoothed: isSmoothed,
            sampleRateHz: provider.sampleRate,
            channelName: selected.length <= 3
                ? selected.map((c) => ParameterRegistry().getParameter(c).displayName).join('  ·  ')
                : '${selected.length} Channels Overlaid',
            builder: (context, currentMinX, currentMaxX) {
              final barData = <LineChartBarData>[];
              int maxCount = 0;
              for (int i = 0; i < selected.length; i++) {
                final spots = provider.getWindowSpots(selected[i], currentMinX, currentMaxX, maxPoints: 450);
                if (spots.length > maxCount) maxCount = spots.length;
                if (spots.isNotEmpty) {
                  final color = RacingTheme.channelColor(selected[i]);
                  barData.add(LineChartBarData(
                    spots: spots,
                    isCurved: true,
                    curveSmoothness: 0.18,
                    preventCurveOverShooting: true,
                    isStrokeCapRound: true,
                    isStrokeJoinRound: true,
                    color: color,
                    barWidth: lineWidth,
                    dotData: FlDotData(
                      show: allowDots && maxCount <= 125,
                      getDotPainter: (_, _, _, _) => FlDotCirclePainter(
                        radius: 2.4,
                        color: color,
                        strokeWidth: 1,
                        strokeColor: RacingTheme.background,
                      ),
                    ),
                    belowBarData: selected.length == 1
                        ? BarAreaData(
                            show: true,
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [color.withValues(alpha: 0.22), color.withValues(alpha: 0.0)],
                            ),
                          )
                        : BarAreaData(show: false),
                  ));
                }
              }

              final double spanMs = (currentMaxX - currentMinX).clamp(1.0, double.infinity);

              return AnimatedBuilder(
                animation: Listenable.merge([provider.playbackTimeNotifier, provider.crosshairTimeNotifier]),
                builder: (context, _) {
                  final crosshair = provider.crosshairTimeNotifier.value;
                  final playhead = provider.playbackTimeNotifier.value.toDouble();
                  return RepaintBoundary(
                    child: LineChart(
                      duration: Duration.zero,
                      LineChartData(
                          clipData: const FlClipData.all(),
                          minX: currentMinX,
                          maxX: currentMaxX,
                          lineBarsData: barData,
                          titlesData: FlTitlesData(
                            bottomTitles: AxisTitles(
                              sideTitles: SideTitles(
                                showTitles: true,
                                reservedSize: 24,
                                interval: (spanMs / 6).clamp(100.0, double.infinity),
                                getTitlesWidget: (val, meta) {
                                  if (val <= currentMinX || val >= currentMaxX) return const SizedBox.shrink();
                                  return Padding(
                                    padding: const EdgeInsets.only(top: 6),
                                    child: Text(
                                      spanMs < 10000 ? '${(val / 1000).toStringAsFixed(1)}s' : '${(val / 1000).round()}s',
                                      style: TextStyle(fontFamily: 'JetBrains Mono', fontSize: 10, color: RacingTheme.textMuted),
                                    ),
                                  );
                                },
                              ),
                            ),
                            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                            leftTitles: AxisTitles(
                              sideTitles: SideTitles(
                                showTitles: true,
                                reservedSize: 48,
                                getTitlesWidget: (val, meta) {
                                  if (val == meta.max || val == meta.min) return const SizedBox.shrink();
                                  return Padding(
                                    padding: const EdgeInsets.only(right: 8.0),
                                    child: Text(
                                      val.abs() >= 1000 ? '${(val / 1000).toStringAsFixed(1)}k' : val.toStringAsFixed(1),
                                      style: TextStyle(fontFamily: 'JetBrains Mono', fontSize: 10, color: RacingTheme.textMuted),
                                      textAlign: TextAlign.right,
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                          borderData: FlBorderData(show: false),
                          gridData: FlGridData(
                            show: true,
                            drawVerticalLine: true,
                            verticalInterval: (spanMs / 6).clamp(100.0, double.infinity),
                            getDrawingHorizontalLine: (_) => FlLine(color: RacingTheme.gridLine.withValues(alpha: 0.8), strokeWidth: 0.8, dashArray: [4, 4]),
                            getDrawingVerticalLine: (_) => FlLine(color: RacingTheme.gridLine.withValues(alpha: 0.55), strokeWidth: 0.8, dashArray: [4, 4]),
                          ),
                          lineTouchData: LineTouchData(
                            enabled: true,
                            handleBuiltInTouches: true,
                            getTouchLineEnd: (b, i) => double.infinity,
                            getTouchedSpotIndicator: (bar, spots) => spots
                                .map((_) => TouchedSpotIndicatorData(
                                      FlLine(color: RacingTheme.primaryAccent.withValues(alpha: 0.45), strokeWidth: 1, dashArray: [3, 3]),
                                      const FlDotData(show: false),
                                    ))
                                .toList(),
                            touchTooltipData: LineTouchTooltipData(
                              fitInsideHorizontally: true,
                              fitInsideVertically: true,
                              tooltipBorder: BorderSide(color: RacingTheme.border),
                              getTooltipColor: (_) => RacingTheme.elevatedPanel.withValues(alpha: 0.95),
                            getTooltipItems: (touchedSpots) => touchedSpots
                                .map((s) {
                                  final ch = selected[s.barIndex];
                                  return LineTooltipItem(
                                    '${ParameterRegistry().getParameter(ch).displayName}: ${s.y.toStringAsFixed(2)}',
                                    Theme.of(context).textTheme.bodySmall!.copyWith(
                                          color: RacingTheme.channelColor(ch),
                                          fontFamily: 'JetBrains Mono',
                                          fontSize: 11,
                                        ),
                                  );
                                })
                                .toList(),
                            ),
                            touchCallback: (e, r) {
                              if (r?.lineBarSpots != null && r!.lineBarSpots!.isNotEmpty) {
                                provider.setCrosshairTime(r.lineBarSpots!.first.x);
                              } else {
                                provider.setCrosshairTime(null);
                              }
                            },
                          ),
                          extraLinesData: ExtraLinesData(
                            verticalLines: [
                              if (crosshair != null && crosshair >= currentMinX && crosshair <= currentMaxX)
                                VerticalLine(
                                  x: crosshair,
                                  color: RacingTheme.textSecondary.withValues(alpha: 0.45),
                                  strokeWidth: 1,
                                  dashArray: [4, 4],
                                ),
                              if (playhead > 0 && playhead >= currentMinX && playhead <= currentMaxX)
                                VerticalLine(
                                  x: playhead,
                                  color: RacingTheme.danger,
                                  strokeWidth: 1.8,
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
              );
            },
          );
  }

  Widget _buildChannelList(BuildContext context, DaqProvider provider, List<String> available, List<String> selected) {
    return ListView.builder(
      itemCount: available.length,
      itemBuilder: (context, index) {
        final String ch = available[index];
        final bool isSelected = selected.contains(ch);
        final Color paramColor = RacingTheme.channelColor(ch);
        final Color dotColor = isSelected ? paramColor : paramColor.withValues(alpha: 0.45);

        return InkWell(
          onTap: () {
            if (_editingChannel != ch) {
              provider.toggleOverlayChannel(ch);
            }
          },
          child: Container(
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: RacingTheme.border.withValues(alpha: 0.5), width: 1)),
              color: isSelected ? dotColor.withValues(alpha: 0.1) : Colors.transparent,
            ),
            child: Row(
              children: [
                Container(width: 10, height: 10, decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle)),
                const SizedBox(width: 10),
                Expanded(
                  child: _editingChannel == ch
                      ? TextField(
                          controller: _editCtrl,
                          autofocus: true,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: RacingTheme.textPrimary),
                          decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.zero, border: InputBorder.none),
                          onSubmitted: (newVal) {
                            if (newVal.isNotEmpty) {
                              ParameterRegistry().getParameter(ch).displayName = newVal;
                              setState(() => _editingChannel = null);
                            }
                          },
                        )
                      : Text(
                          ParameterRegistry().getParameter(ch).displayName,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: isSelected ? RacingTheme.textPrimary : RacingTheme.textSecondary,
                                fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                              ),
                          overflow: TextOverflow.ellipsis,
                        ),
                ),
                if (_editingChannel != ch)
                  IconButton(
                    icon: const Icon(Icons.edit, size: 14),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                    onPressed: () {
                      setState(() {
                        _editingChannel = ch;
                        _editCtrl.text = ParameterRegistry().getParameter(ch).displayName;
                      });
                    },
                  ),
                ValueListenableBuilder<int>(
                  valueListenable: provider.playbackTimeNotifier,
                  builder: (_, _, _) {
                    final currentVal = provider.currentSensorValues[ch];
                    if (currentVal == null || _editingChannel == ch) return const SizedBox.shrink();
                    return Text(
                      currentVal.toStringAsFixed(1),
                      style: Theme.of(context).textTheme.displaySmall?.copyWith(
                            fontSize: 12,
                            color: isSelected ? dotColor : RacingTheme.primaryAccent,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildActionChips(BuildContext context, DaqProvider provider) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: RacingTheme.border, width: 1))),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          _ActionChip('ALL', () {
            provider.clearOverlayChannels();
            for (final ch in provider.availableChannels.take(18)) {
              provider.toggleOverlayChannel(ch);
            }
          }),
          _ActionChip('NONE', provider.clearOverlayChannels),
          _ActionChip('RAW', () {
            provider.clearOverlayChannels();
            for (final ch in provider.availableChannels.where((c) => !ParameterRegistry().getParameter(c).isDerived).take(18)) {
              provider.toggleOverlayChannel(ch);
            }
          }),
          _ActionChip('DERIVED', () {
            provider.clearOverlayChannels();
            for (final ch in provider.availableChannels.where((c) => ParameterRegistry().getParameter(c).isDerived).take(18)) {
              provider.toggleOverlayChannel(ch);
            }
          }),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Selector<DaqProvider, ({String themeId, String file, int samples, List<String> selected, int chCount, int chartVer})>(
      selector: (_, p) => (
        themeId: p.selectedThemeId,
        file: p.loadedFileName,
        samples: p.sampleCount,
        selected: List<String>.from(p.selectedOverlayChannels),
        chCount: p.availableChannels.length,
        chartVer: p.chartSettingsVersion,
      ),
      builder: (context, s, _) {
        final provider = Provider.of<DaqProvider>(context, listen: false);
        final bool hasData = provider.loadedLogData.isNotEmpty;
        final available = provider.availableChannels;
        final selected = s.selected;

        const double minX = 0;
        final double maxX = hasData && provider.totalDurationMs > 0 ? provider.totalDurationMs.toDouble() : 1000;

        if (!kIsWeb && Platform.isAndroid) {
          return Column(
            children: [
              SizedBox(
                height: 290,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: _buildOverlayChart(provider, selected, minX, maxX),
                ),
              ),
              _buildActionChips(context, provider),
              Expanded(
                child: Container(
                  color: RacingTheme.panel,
                  child: !hasData
                      ? Center(child: Text('No Data', style: Theme.of(context).textTheme.bodySmall))
                      : _buildChannelList(context, provider, available, selected),
                ),
              ),
            ],
          );
        }

        return Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(child: _buildOverlayChart(provider, selected, minX, maxX)),
              const SizedBox(width: 14),
              Container(
                width: 280,
                decoration: RacingTheme.cardDecoration(radius: 12),
                child: !hasData
                    ? Center(child: Text('No Data', style: Theme.of(context).textTheme.bodySmall))
                    : Column(
                        children: [
                          _buildActionChips(context, provider),
                          Expanded(child: _buildChannelList(context, provider, available, selected)),
                        ],
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ActionChip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _ActionChip(this.label, this.onTap);

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: RacingTheme.primaryAccent.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: RacingTheme.primaryAccent.withValues(alpha: 0.6)),
        ),
        child: Text(label, style: TextStyle(color: RacingTheme.primaryAccent, fontSize: 10, fontWeight: FontWeight.bold)),
      ),
    );
  }
}
