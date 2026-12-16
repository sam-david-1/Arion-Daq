import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../state/daq_provider.dart';
import '../../theme/mobile_theme.dart';
import '../../theme/racing_theme.dart';

class MobileHomeScreen extends StatelessWidget {
  const MobileHomeScreen({super.key});

  Widget _buildKpiCard(String title, String value, String unit, Color accent) {
    return Container(
      width: 148,
      margin: const EdgeInsets.only(right: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withValues(alpha: 0.18),
            RacingTheme.panel.withValues(alpha: 0.9),
          ],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: accent.withValues(alpha: 0.38), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.1),
            blurRadius: 16,
            spreadRadius: 1,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title,
            style: TextStyle(color: MobileTheme.textMuted, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1.1),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: Text(
                  value,
                  style: TextStyle(color: MobileTheme.textBright, fontSize: 28, fontWeight: FontWeight.w900, fontFamily: 'JetBrains Mono'),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (unit.isNotEmpty) ...[
                const SizedBox(width: 4),
                Text(unit, style: TextStyle(color: accent, fontSize: 13, fontWeight: FontWeight.bold)),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSparklineCard(BuildContext context, String title, List<FlSpot> spots, Color color) {
    return Container(
      height: 176,
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.all(18),
      decoration: MobileTheme.glassDecoration(radius: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 8)],
                ),
              ),
              const SizedBox(width: 10),
              Text(title, style: TextStyle(color: MobileTheme.textBright, fontSize: 15, fontWeight: FontWeight.bold)),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: spots.isEmpty
                ? Center(child: Text('No Data Available', style: TextStyle(color: MobileTheme.textMuted)))
                : LineChart(
                    LineChartData(
                      clipData: const FlClipData.all(),
                      lineBarsData: [
                        LineChartBarData(
                          spots: spots,
                          isCurved: true,
                          color: color,
                          barWidth: 2.5,
                          dotData: const FlDotData(show: false),
                          belowBarData: BarAreaData(
                            show: true,
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                color.withValues(alpha: 0.28),
                                color.withValues(alpha: 0.0),
                              ],
                            ),
                          ),
                        ),
                      ],
                      titlesData: const FlTitlesData(show: false),
                      borderData: FlBorderData(show: false),
                      gridData: const FlGridData(show: false),
                      lineTouchData: const LineTouchData(enabled: false),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Selector<DaqProvider, ({String themeId, String file, int samples})>(
      selector: (_, p) => (
        themeId: p.selectedThemeId,
        file: p.loadedFileName,
        samples: p.sampleCount,
      ),
      builder: (context, _, _) {
        final provider = Provider.of<DaqProvider>(context, listen: false);
        final bool hasData = provider.loadedLogData.isNotEmpty;

        final String tpsVal = provider.maxTps?.toStringAsFixed(1) ?? '--';
        final String brakeVal = provider.maxBrake?.toStringAsFixed(1) ?? '--';
        final String durVal = hasData ? (provider.totalDurationMs / 1000).toStringAsFixed(1) : '--';
        final double? maxSpeed = provider.channelStats['speed_kmh']?['max'] ?? provider.channelStats['Wheel_Speed']?['max'];
        final String speedVal = maxSpeed != null ? maxSpeed.toStringAsFixed(0) : '--';

        final tpsSpots = provider.downsampledSpots['TPS_Deg'] ?? provider.downsampledSpots['tps_pct'] ?? provider.downsampledSpots['Throttle_pc'] ?? [];
        final brakeSpots = provider.downsampledSpots['Brake_Bar'] ?? provider.downsampledSpots['FrontBrake'] ?? provider.downsampledSpots['bps_front_kpa'] ?? [];
        final speedSpots = provider.downsampledSpots['speed_kmh'] ?? provider.downsampledSpots['Wheel_Speed'] ?? [];

        final speedColor = RacingTheme.channelColor('speed_kmh');
        final tpsColor = RacingTheme.channelColor('TPS_Deg');
        final brakeColor = RacingTheme.channelColor('FrontBrake_bar');

        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
          physics: const BouncingScrollPhysics(),
          children: [
            if (!hasData) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 20),
                padding: const EdgeInsets.all(20),
                decoration: MobileTheme.glassDecoration(radius: 20, isActive: true),
                child: Row(
                  children: [
                    Icon(Icons.wifi_tethering, color: MobileTheme.primaryNeon, size: 32),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('READY FOR TELEMETRY', style: TextStyle(color: MobileTheme.textBright, fontWeight: FontWeight.bold, fontSize: 14)),
                          const SizedBox(height: 4),
                          Text(
                            'Tap the folder icon above to open a CSV, or open Pit Sync to download logs from ARION_DAQ.',
                            style: TextStyle(color: MobileTheme.textMuted, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
            Text(
              'SESSION METRICS',
              style: TextStyle(color: MobileTheme.textMuted, fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 1.4),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 112,
              child: ListView(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                clipBehavior: Clip.none,
                children: [
                  _buildKpiCard('PEAK SPEED', speedVal, 'km/h', speedColor),
                  _buildKpiCard('PEAK TPS', tpsVal, '%', tpsColor),
                  _buildKpiCard('PEAK BRAKE', brakeVal, 'bar', brakeColor),
                  _buildKpiCard('DURATION', durVal, 's', MobileTheme.secondaryNeon),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'TELEMETRY INSIGHTS',
              style: TextStyle(color: MobileTheme.textMuted, fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 1.4),
            ),
            const SizedBox(height: 12),
            if (speedSpots.isNotEmpty)
              _buildSparklineCard(context, 'Speed Trace (km/h)', speedSpots.take(120).toList(), speedColor),
            _buildSparklineCard(context, 'Throttle Trace', tpsSpots.take(120).toList(), tpsColor),
            _buildSparklineCard(context, 'Brake Pressure Trace', brakeSpots.take(120).toList(), brakeColor),
          ],
        );
      },
    );
  }
}
