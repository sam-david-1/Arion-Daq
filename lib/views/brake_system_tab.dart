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

class BrakeSystemTab extends StatelessWidget {
  const BrakeSystemTab({super.key});

  static String _formatTitle(ParameterDefinition def) {
    if (def.unit.isEmpty) return def.displayName;
    if (def.displayName.contains('(${def.unit})') || def.displayName.contains(def.unit)) {
      return def.displayName;
    }
    return '${def.displayName} (${def.unit})';
  }

  Widget _buildChart(
    DaqProvider provider,
    String channel,
    String title,
    Color color,
    double minX,
    double maxX, {
    double? thresholdLine,
  }) {
    final stats = provider.channelStats[channel];
    final String? statsText = stats != null
        ? 'MIN ${stats['min']!.toStringAsFixed(1)}  ·  AVG ${stats['avg']?.toStringAsFixed(1) ?? '-'}  ·  MAX ${stats['max']!.toStringAsFixed(1)}'
        : null;
    final bool isSmoothed = SettingsService().enableTelemetrySmoothing;
    final double lineWidth = SettingsService().chartLineThickness.clamp(1.0, 2.8);
    final bool allowDots = SettingsService().showDataPoints;

    return ZoomableChart(
      originalMinX: minX,
      originalMaxX: maxX,
      channelName: title,
      accentColor: color,
      statsText: statsText,
      isSmoothed: isSmoothed,
      sampleRateHz: provider.sampleRate,
      builder: (context, currentMinX, currentMaxX) {
        final spots = provider.getWindowSpots(channel, currentMinX, currentMaxX, maxPoints: 480);
        if (spots.isEmpty) {
          return Center(child: Text('No samples in range', style: TextStyle(color: RacingTheme.textMuted)));
        }
        double minY = spots.map((s) => s.y).reduce((a, b) => a < b ? a : b);
        double maxY = spots.map((s) => s.y).reduce((a, b) => a > b ? a : b);
        if (maxY == minY) {
          minY -= 1.0;
          maxY += 1.0;
        } else {
          final double pad = (maxY - minY) * 0.14;
          minY -= pad;
          maxY += pad;
        }

        final double spanMs = (currentMaxX - currentMinX).clamp(1.0, double.infinity);
        final bool showDotsNow = allowDots && spots.length <= 125;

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
                    minY: minY,
                    maxY: maxY,
                    lineBarsData: [
                      LineChartBarData(
                        spots: spots,
                        isCurved: true,
                        curveSmoothness: 0.18,
                        preventCurveOverShooting: true,
                        isStrokeCapRound: true,
                        isStrokeJoinRound: true,
                        color: color,
                        barWidth: lineWidth,
                        dotData: FlDotData(
                          show: showDotsNow,
                          getDotPainter: (_, _, _, _) => FlDotCirclePainter(
                            radius: 2.5,
                            color: color,
                            strokeWidth: 1,
                            strokeColor: RacingTheme.background,
                          ),
                        ),
                        belowBarData: BarAreaData(
                          show: true,
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [color.withValues(alpha: 0.22), color.withValues(alpha: 0.0)],
                          ),
                        ),
                      ),
                    ],
                    extraLinesData: ExtraLinesData(
                      horizontalLines: thresholdLine != null
                          ? [
                              HorizontalLine(
                                y: thresholdLine,
                                color: RacingTheme.danger,
                                strokeWidth: 1.2,
                                dashArray: [4, 4],
                                label: HorizontalLineLabel(
                                  show: true,
                                  alignment: Alignment.topRight,
                                  style: RacingTheme.chartTextStyle.copyWith(color: RacingTheme.danger, fontSize: 10),
                                  labelResolver: (_) => 'THRESHOLD',
                                ),
                              ),
                            ]
                          : [],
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
                                style: TextStyle(color: RacingTheme.textMuted, fontSize: 10, fontFamily: 'JetBrains Mono'),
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
                          interval: ((maxY - minY) / 4).clamp(0.05, double.infinity),
                          getTitlesWidget: (val, meta) {
                            if (val == meta.max || val == meta.min) return const SizedBox.shrink();
                            final text = val.abs() >= 1000 ? '${(val / 1000).toStringAsFixed(1)}k' : val.toStringAsFixed(1);
                            return Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: Text(text, textAlign: TextAlign.right, style: TextStyle(color: RacingTheme.textMuted, fontSize: 10, fontFamily: 'JetBrains Mono')),
                            );
                          },
                        ),
                      ),
                    ),
                    borderData: FlBorderData(show: false),
                    gridData: FlGridData(
                      show: true,
                      drawVerticalLine: true,
                      horizontalInterval: ((maxY - minY) / 4).clamp(0.05, double.infinity),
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
                                FlLine(color: color.withValues(alpha: 0.5), strokeWidth: 1, dashArray: [3, 3]),
                                FlDotData(
                                  show: true,
                                  getDotPainter: (_, _, _, _) => FlDotCirclePainter(
                                    radius: 4,
                                    color: color,
                                    strokeWidth: 2,
                                    strokeColor: Colors.white,
                                  ),
                                ),
                              ))
                          .toList(),
                      touchTooltipData: LineTouchTooltipData(
                        fitInsideHorizontally: true,
                        fitInsideVertically: true,
                        tooltipBorder: BorderSide(color: color.withValues(alpha: 0.5)),
                        getTooltipColor: (_) => RacingTheme.elevatedPanel.withValues(alpha: 0.95),
                        getTooltipItems: (touchedSpots) => touchedSpots
                            .map((s) => LineTooltipItem(
                                  '${s.y.toStringAsFixed(2)}\n@ ${(s.x / 1000).toStringAsFixed(2)}s',
                                  RacingTheme.chartTextStyle.copyWith(color: color, fontWeight: FontWeight.bold, fontSize: 11),
                                ))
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
                  ),
                ),
              );
            },
          );
        },
      );
  }

  @override
  Widget build(BuildContext context) {
    return Selector<DaqProvider, ({String themeId, String file, int samples, int chartVer})>(
      selector: (_, p) => (
        themeId: p.selectedThemeId,
        file: p.loadedFileName,
        samples: p.sampleCount,
        chartVer: p.chartSettingsVersion,
      ),
      builder: (context, _, _) {
        final provider = Provider.of<DaqProvider>(context, listen: false);
        final bool hasData = provider.loadedLogData.isNotEmpty;
        const double minX = 0;
        final double maxX = hasData && provider.totalDurationMs > 0 ? provider.totalDurationMs.toDouble() : 1000;

        final charts = <Widget>[];
        if (hasData) {
          final brakeChannels = provider.availableChannels.where((c) {
            final def = ParameterRegistry().getParameter(c);
            return def.group == 'BRAKES' || (def.group == 'TEMPERATURES' && def.displayName.toLowerCase().contains('brake'));
          }).toList();

          for (int i = 0; i < brakeChannels.length; i++) {
            final channel = brakeChannels[i];
            final def = ParameterRegistry().getParameter(channel);
            final spots = provider.downsampledSpots[channel] ?? [];
            if (spots.isNotEmpty) {
              final double? threshold = (def.displayName.toLowerCase().contains('pressure') && def.unit == 'bar')
                  ? SettingsService().brakeWarningThreshold
                  : null;
              charts.add(_buildChart(
                provider,
                channel,
                _formatTitle(def),
                RacingTheme.channelColor(channel),
                minX,
                maxX,
                thresholdLine: threshold,
              ));
            }
          }
        }

        if (charts.isEmpty) {
          return Center(
            child: Container(
              padding: const EdgeInsets.all(24),
              decoration: RacingTheme.cardDecoration(radius: 12),
              child: Text('No brake data available in this log.', style: RacingTheme.chartTitleStyle),
            ),
          );
        }

        if (!kIsWeb && Platform.isAndroid) {
          final isLandscape = MediaQuery.of(context).orientation == Orientation.landscape;
          return SingleChildScrollView(
            padding: const EdgeInsets.all(10.0),
            child: isLandscape
                ? GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      childAspectRatio: 1.5,
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 10,
                    ),
                    itemCount: charts.length,
                    itemBuilder: (_, idx) => charts[idx],
                  )
                : Column(
                    children: charts
                        .map((c) => Padding(padding: const EdgeInsets.only(bottom: 10.0), child: SizedBox(height: 225, child: c)))
                        .toList(),
                  ),
          );
        }

        return Padding(
          padding: const EdgeInsets.all(16.0),
          child: GridView.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              childAspectRatio: 1.58,
              crossAxisSpacing: 16,
              mainAxisSpacing: 16,
            ),
            itemCount: charts.length,
            itemBuilder: (_, index) => charts[index],
          ),
        );
      },
    );
  }
}
