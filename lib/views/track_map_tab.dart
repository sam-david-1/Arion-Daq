import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/daq_provider.dart';
import '../theme/racing_theme.dart';

class TrackMapTab extends StatefulWidget {
  const TrackMapTab({super.key});

  @override
  State<TrackMapTab> createState() => _TrackMapTabState();
}

class _TrackMapTabState extends State<TrackMapTab> {
  int? _selectedLap;

  static String? _findCol(List<String> cols, List<String> candidates) {
    for (final c in candidates) {
      for (final col in cols) {
        if (col.toLowerCase() == c.toLowerCase()) return col;
      }
    }
    return null;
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
        final rows = provider.loadedLogData;
        final cols = rows.isNotEmpty ? rows.first.keys.toList() : const <String>[];

        final latCol = _findCol(cols, ['lat_deg', 'LAT', 'latitude', 'lat']);
        final lonCol = _findCol(cols, ['lon_deg', 'LON', 'longitude', 'lon']);
        final spdCol = _findCol(cols, ['speed_kmh', 'GPS_Speed', 'gps_speed_kmh', 'Wheel_Speed', 'Vehicle Speed']);
        final lapCol = _findCol(cols, ['lap']);

        if (rows.isEmpty || latCol == null || lonCol == null) {
          return Container(
            color: RacingTheme.background,
            child: Center(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 420),
                padding: const EdgeInsets.all(28),
                decoration: RacingTheme.cardDecoration(radius: 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.satellite_alt_rounded, size: 54, color: RacingTheme.primaryAccent),
                    const SizedBox(height: 16),
                    Text(
                      rows.isEmpty ? 'No Telemetry Loaded' : 'No GPS Coordinates in Session',
                      style: Theme.of(context).textTheme.displaySmall?.copyWith(color: RacingTheme.textPrimary),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      rows.isEmpty
                          ? 'Load a log or download a session via PIT SYNC to render the speed-coloured track map.'
                          : 'Include lat_deg / lon_deg (or LAT / LON) columns to visualize the circuit.',
                      style: Theme.of(context).textTheme.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        final laps = <int>{};
        if (lapCol != null) {
          for (final r in rows) {
            final l = (r[lapCol] as num?)?.round();
            if (l != null && l > 0) laps.add(l);
          }
        }
        final sortedLaps = laps.toList()..sort();

        final points = <_MapPoint>[];
        for (final r in rows) {
          if (_selectedLap != null && lapCol != null) {
            final l = (r[lapCol] as num?)?.round();
            if (l != _selectedLap) continue;
          }
          final lat = (r[latCol] as num?)?.toDouble();
          final lon = (r[lonCol] as num?)?.toDouble();
          if (lat == null || lon == null) continue;
          if (lat.abs() < 0.0001 && lon.abs() < 0.0001) continue;
          final tMs = (r['Time_ms'] as num?)?.toDouble() ?? 0.0;
          final spd = spdCol != null ? ((r[spdCol] as num?)?.toDouble() ?? 0.0) : 0.0;
          points.add(_MapPoint(tMs: tMs, lat: lat, lon: lon, speedKmh: spd));
        }

        final double minSpd = points.isEmpty ? 0 : points.map((p) => p.speedKmh).reduce(math.min);
        double maxSpd = points.isEmpty ? 100 : points.map((p) => p.speedKmh).reduce(math.max);
        if (maxSpd <= minSpd) maxSpd = minSpd + 1.0;

        return Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: RacingTheme.cardDecoration(radius: 10),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Icon(Icons.route_rounded, color: RacingTheme.primaryAccent, size: 18),
                    Text(
                      'GPS TRACK MAP',
                      style: RacingTheme.chartTitleStyle.copyWith(letterSpacing: 0.8),
                    ),
                    const SizedBox(width: 8),
                    if (sortedLaps.isNotEmpty) ...[
                      ChoiceChip(
                        label: const Text('All Laps'),
                        selected: _selectedLap == null,
                        selectedColor: RacingTheme.primaryAccent,
                        labelStyle: TextStyle(
                          color: _selectedLap == null ? RacingTheme.primaryAccentText : RacingTheme.textPrimary,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                        onSelected: (_) => setState(() => _selectedLap = null),
                      ),
                      ...sortedLaps.map((lap) {
                        final sel = _selectedLap == lap;
                        return ChoiceChip(
                          label: Text('L$lap'),
                          selected: sel,
                          selectedColor: RacingTheme.primaryAccent,
                          labelStyle: TextStyle(
                            color: sel ? RacingTheme.primaryAccentText : RacingTheme.textPrimary,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                          onSelected: (_) => setState(() => _selectedLap = lap),
                        );
                      }),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(20),
                  decoration: RacingTheme.cardDecoration(radius: 12),
                  child: points.length < 2
                      ? Center(
                          child: Text(
                            'Not enough valid GPS points for this selection.',
                            style: TextStyle(color: RacingTheme.textMuted),
                          ),
                        )
                      : ValueListenableBuilder<int>(
                          valueListenable: provider.playbackTimeNotifier,
                          builder: (context, currentMs, _) {
                            _MapPoint? activePoint;
                            if (points.isNotEmpty) {
                              activePoint = points.first;
                              double bestDiff = double.infinity;
                              for (final p in points) {
                                final d = (p.tMs - currentMs).abs();
                                if (d < bestDiff) {
                                  bestDiff = d;
                                  activePoint = p;
                                }
                              }
                            }
                            return Column(
                              children: [
                                if (activePoint != null)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 12),
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          'LAT ${activePoint.lat.toStringAsFixed(6)}°  •  LON ${activePoint.lon.toStringAsFixed(6)}°',
                                          style: TextStyle(
                                            color: RacingTheme.textSecondary,
                                            fontFamily: 'JetBrains Mono',
                                            fontSize: 12,
                                          ),
                                        ),
                                        Text(
                                          '${activePoint.speedKmh.toStringAsFixed(1)} km/h',
                                          style: TextStyle(
                                            color: RacingTheme.primaryAccent,
                                            fontFamily: 'JetBrains Mono',
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                Expanded(
                                  child: CustomPaint(
                                    size: Size.infinite,
                                    painter: _LiveTrackPainter(
                                      points: points,
                                      minSpeed: minSpd,
                                      maxSpeed: maxSpd,
                                      activePoint: activePoint,
                                      accentColor: RacingTheme.primaryAccent,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Row(
                                  children: [
                                    Text('${minSpd.toStringAsFixed(0)} km/h', style: TextStyle(color: const Color(0xFF38BDF8), fontSize: 11)),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Container(
                                        height: 8,
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(4),
                                          gradient: const LinearGradient(
                                            colors: [Color(0xFF38BDF8), Color(0xFF10B981), Color(0xFFF59E0B), Color(0xFFEF4444)],
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text('${maxSpd.toStringAsFixed(0)} km/h', style: TextStyle(color: RacingTheme.danger, fontSize: 11)),
                                  ],
                                ),
                              ],
                            );
                          },
                        ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MapPoint {
  final double tMs;
  final double lat;
  final double lon;
  final double speedKmh;
  const _MapPoint({required this.tMs, required this.lat, required this.lon, required this.speedKmh});
}

class _LiveTrackPainter extends CustomPainter {
  final List<_MapPoint> points;
  final double minSpeed;
  final double maxSpeed;
  final _MapPoint? activePoint;
  final Color accentColor;

  _LiveTrackPainter({
    required this.points,
    required this.minSpeed,
    required this.maxSpeed,
    required this.activePoint,
    required this.accentColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    final avgLat = points.map((p) => p.lat).reduce((a, b) => a + b) / points.length;
    final cosLat = math.cos(avgLat * math.pi / 180.0).abs().clamp(0.1, 1.0);

    double minX = double.infinity, maxX = double.negativeInfinity;
    double minY = double.infinity, maxY = double.negativeInfinity;
    final proj = <Offset>[];
    for (final p in points) {
      final x = p.lon * cosLat;
      final y = p.lat;
      if (x < minX) minX = x;
      if (x > maxX) maxX = x;
      if (y < minY) minY = y;
      if (y > maxY) maxY = y;
      proj.add(Offset(x, y));
    }

    final spanX = math.max(maxX - minX, 1e-6);
    final spanY = math.max(maxY - minY, 1e-6);
    final scale = math.min(size.width / spanX, size.height / spanY) * 0.92;
    final ox = (size.width - spanX * scale) / 2.0;
    final oy = (size.height - spanY * scale) / 2.0;

    Offset toCanvas(double lon, double lat) {
      final x = lon * cosLat;
      return Offset(ox + (x - minX) * scale, size.height - (oy + (lat - minY) * scale));
    }

    final stroke = Paint()
      ..strokeWidth = 4.0
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    for (int i = 0; i < points.length - 1; i++) {
      final t = ((points[i].speedKmh - minSpeed) / (maxSpeed - minSpeed)).clamp(0.0, 1.0);
      stroke.color = _speedColor(t);
      canvas.drawLine(toCanvas(points[i].lon, points[i].lat), toCanvas(points[i + 1].lon, points[i + 1].lat), stroke);
    }

    if (activePoint != null) {
      final pos = toCanvas(activePoint!.lon, activePoint!.lat);
      canvas.drawCircle(pos, 10, Paint()..color = accentColor.withValues(alpha: 0.35));
      canvas.drawCircle(pos, 6, Paint()..color = Colors.white);
      canvas.drawCircle(pos, 4, Paint()..color = accentColor);
    }
  }

  static Color _speedColor(double t) {
    if (t < 0.33) return Color.lerp(const Color(0xFF38BDF8), const Color(0xFF10B981), t / 0.33)!;
    if (t < 0.66) return Color.lerp(const Color(0xFF10B981), const Color(0xFFF59E0B), (t - 0.33) / 0.33)!;
    return Color.lerp(const Color(0xFFF59E0B), const Color(0xFFEF4444), (t - 0.66) / 0.34)!;
  }

  @override
  bool shouldRepaint(covariant _LiveTrackPainter oldDelegate) {
    return oldDelegate.activePoint != activePoint || oldDelegate.points != points;
  }
}
