import 'dart:math';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../state/daq_provider.dart';
import '../../theme/mobile_theme.dart';
import '../../theme/racing_theme.dart';

class MobileTelemetryScreen extends StatelessWidget {
  const MobileTelemetryScreen({super.key});

  Widget _buildGlowingProgressBar(String label, double value, double max, Color color, String unit) {
    final double pct = (max > 0 ? value / max : 0.0).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label, style: TextStyle(color: MobileTheme.textBright, fontSize: 15, fontWeight: FontWeight.bold)),
              Text(
                '${value.toStringAsFixed(1)} $unit',
                style: TextStyle(
                  color: color,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'JetBrains Mono',
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            height: 18,
            width: double.infinity,
            decoration: MobileTheme.glassDecoration(radius: 10),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: pct,
                  heightFactor: 1.0,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 90),
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: [
                        BoxShadow(color: color.withValues(alpha: 0.55), blurRadius: 10, spreadRadius: 1),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMiniGauge(String label, String value, Color accent) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
        decoration: MobileTheme.glassDecoration(radius: 18),
        child: Column(
          children: [
            Text(label, style: TextStyle(color: MobileTheme.textMuted, fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 1.0)),
            const SizedBox(height: 6),
            Text(
              value,
              style: TextStyle(
                color: accent,
                fontSize: 18,
                fontWeight: FontWeight.w800,
                fontFamily: 'JetBrains Mono',
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSteeringWheel(double angle) {
    return Column(
      children: [
        Text('STEERING', style: TextStyle(color: MobileTheme.textMuted, fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 1.4)),
        const SizedBox(height: 22),
        Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 196,
              height: 196,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: RacingTheme.border.withValues(alpha: 0.4), width: 2),
                boxShadow: [
                  BoxShadow(color: MobileTheme.primaryNeon.withValues(alpha: 0.08), blurRadius: 36, spreadRadius: 6),
                ],
              ),
            ),
            AnimatedRotation(
              turns: angle / 360,
              duration: const Duration(milliseconds: 90),
              child: CustomPaint(
                size: const Size(176, 176),
                painter: SteeringWheelPainter(
                  accentColor: MobileTheme.primaryNeon,
                  rimColor: RacingTheme.border,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: MobileTheme.glassDecoration(radius: 18),
              child: Text(
                '${angle.toStringAsFixed(1)}°',
                style: TextStyle(
                  color: MobileTheme.textBright,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  fontFamily: 'JetBrains Mono',
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<DaqProvider>(
      builder: (context, provider, child) {
        if (provider.loadedLogData.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Load a session to view live telemetry replay',
                style: TextStyle(color: MobileTheme.textMuted),
                textAlign: TextAlign.center,
              ),
            ),
          );
        }

        final vals = provider.currentSensorValues;
        final double tps = vals['TPS_Deg'] ?? vals['tps_pct'] ?? 0.0;
        final double brake = vals['Brake_Bar'] ?? (vals['bps_front_kpa'] != null ? vals['bps_front_kpa']! / 100.0 : 0.0);
        final double angle = vals['Angle'] ?? 0.0;
        final double speed = vals['speed_kmh'] ?? vals['Wheel_Speed'] ?? vals['gps_speed_kmh'] ?? 0.0;
        final double rpm = vals['rpm'] ?? vals['EngineRPM'] ?? vals['RPM'] ?? 0.0;
        final double latG = vals['ay_g'] ?? vals['LatAccel_G'] ?? vals['Ay'] ?? 0.0;

        return SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
          child: Column(
            children: [
              Row(
                children: [
                  _buildMiniGauge('SPEED', '${speed.toStringAsFixed(0)} km/h', RacingTheme.channelColor('speed_kmh')),
                  const SizedBox(width: 10),
                  _buildMiniGauge('RPM', rpm > 0 ? rpm.toStringAsFixed(0) : '--', RacingTheme.channelColor('EngineRPM')),
                  const SizedBox(width: 10),
                  _buildMiniGauge('LAT G', '${latG.toStringAsFixed(2)}g', RacingTheme.channelColor('LatAccel_G')),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: MobileTheme.glassDecoration(radius: 22),
                child: Column(
                  children: [
                    _buildGlowingProgressBar('Throttle', tps, 100, RacingTheme.channelColor('TPS_Deg'), '%'),
                    const SizedBox(height: 8),
                    _buildGlowingProgressBar('Brake Pressure', brake, 80, RacingTheme.channelColor('FrontBrake_bar'), 'bar'),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(24),
                decoration: MobileTheme.glassDecoration(radius: 22),
                child: _buildSteeringWheel(angle),
              ),
            ],
          ),
        );
      },
    );
  }
}

class SteeringWheelPainter extends CustomPainter {
  final Color accentColor;
  final Color rimColor;

  SteeringWheelPainter({required this.accentColor, required this.rimColor});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;

    final rimPaint = Paint()
      ..color = rimColor.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 11;

    final accentPaint = Paint()
      ..color = accentColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 11
      ..strokeCap = StrokeCap.round;

    final spokePaint = Paint()
      ..color = rimColor.withValues(alpha: 0.6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 20
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(center, radius - 6, rimPaint);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius - 6),
      -pi / 2 - 0.22,
      0.44,
      false,
      accentPaint,
    );
    canvas.drawLine(Offset(center.dx - radius + 12, center.dy), Offset(center.dx - 34, center.dy), spokePaint);
    canvas.drawLine(Offset(center.dx + radius - 12, center.dy), Offset(center.dx + 34, center.dy), spokePaint);
    canvas.drawLine(Offset(center.dx, center.dy + radius - 12), Offset(center.dx, center.dy + 34), spokePaint);
  }

  @override
  bool shouldRepaint(covariant SteeringWheelPainter oldDelegate) =>
      oldDelegate.accentColor != accentColor || oldDelegate.rimColor != rimColor;
}
