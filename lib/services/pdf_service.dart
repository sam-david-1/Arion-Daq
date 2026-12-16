import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../services/parameter_registry.dart';
import '../services/settings_service.dart';
import '../state/daq_provider.dart';
import '../theme/racing_theme.dart';

class _XyPt {
  final double x;
  final double y;
  const _XyPt(this.x, this.y);
}

class _ChannelSummary {
  final String rawKey;
  final ParameterDefinition def;
  final String unit;
  final double min;
  final double max;
  final double avg;
  final double stdDev;
  final List<_XyPt> allPts;
  final PdfColor color;

  const _ChannelSummary({
    required this.rawKey,
    required this.def,
    required this.unit,
    required this.min,
    required this.max,
    required this.avg,
    required this.stdDev,
    required this.allPts,
    required this.color,
  });

  bool get hasVariation => (max - min).abs() > 1e-6 || max.abs() > 1e-6;
}

class PdfService {
  static PdfColor _toPdf(Color c, {double? alphaOverride}) {
    final a = (alphaOverride ?? c.a).clamp(0.0, 1.0);
    return PdfColor(c.r, c.g, c.b, a);
  }

  /// Ensures channel colors remain high-contrast and legible on white paper.
  static PdfColor _printInk(Color c) {
    double r = c.r;
    double g = c.g;
    double b = c.b;
    final lum = 0.2126 * r + 0.7152 * g + 0.0722 * b;
    if (lum > 0.38) {
      final scale = (0.34 / lum).clamp(0.42, 0.85);
      r *= scale;
      g *= scale;
      b *= scale;
    }
    return PdfColor(r.clamp(0.0, 1.0), g.clamp(0.0, 1.0), b.clamp(0.0, 1.0));
  }

  /// Pre-blends [fg] over [bg] at [opacity] so every PDF viewer renders soft
  /// translucent fills consistently without relying on PDF alpha masks.
  static PdfColor _blendOver(PdfColor fg, PdfColor bg, double opacity) {
    final t = opacity.clamp(0.0, 1.0);
    return PdfColor(
      bg.red + (fg.red - bg.red) * t,
      bg.green + (fg.green - bg.green) * t,
      bg.blue + (fg.blue - bg.blue) * t,
    );
  }

  static Future<pw.MemoryImage?> _loadTeamLogo() async {
    try {
      final data = await rootBundle.load('assets/images/team_logo.png');
      return pw.MemoryImage(data.buffer.asUint8List());
    } catch (_) {
      try {
        final file = File('assets/images/team_logo.png');
        if (await file.exists()) {
          return pw.MemoryImage(await file.readAsBytes());
        }
      } catch (_) {}
      return null;
    }
  }

  static Future<void> exportPdf(
    DaqProvider provider,
    String outputPath,
    String filename,
  ) async {
    final s = SettingsService();
    final preset = RacingTheme.current;
    final logoImage = await _loadTeamLogo();

    // Crisp white engineering paper palette paired with theme-matched ink accents.
    const pageBg = PdfColors.white;
    final panelBg = PdfColor.fromHex('#F8FAFC');
    final elevatedBg = PdfColor.fromHex('#F1F5F9');
    final borderCol = PdfColor.fromHex('#CBD5E1');
    final mastheadBg = PdfColor.fromHex('#0F172A');
    final mastheadChipBg = PdfColor.fromHex('#1E293B');
    final primaryCol = _printInk(preset.primaryAccent);
    final heroAccent = _toPdf(preset.primaryAccent);
    final secondaryCol = _printInk(preset.secondaryAccent);
    final successCol = _printInk(preset.success);
    final warningCol = _printInk(preset.warning);
    final dangerCol = _printInk(preset.danger);
    final textPrimary = PdfColor.fromHex('#0F172A');
    final textSecondary = PdfColor.fromHex('#334155');
    final textMuted = PdfColor.fromHex('#64748B');
    final gridCol = PdfColor.fromHex('#E2E8F0');

    // Collect channel statistics and clean time-series vectors safely.
    final summaries = <String, _ChannelSummary>{};
    if (provider.availableChannels.isNotEmpty &&
        provider.loadedLogData.isNotEmpty) {
      for (final channel in provider.availableChannels) {
        double minVal = double.infinity;
        double maxVal = double.negativeInfinity;
        double sum = 0;
        final pts = <_XyPt>[];

        for (final item in provider.loadedLogData) {
          final rawVal = item[channel];
          final rawT = item['Time_ms'];
          if (rawVal is num && rawT is num) {
            final v = rawVal.toDouble();
            final tSec = rawT.toDouble() / 1000.0;
            if (v < minVal) minVal = v;
            if (v > maxVal) maxVal = v;
            sum += v;
            pts.add(_XyPt(tSec, v));
          }
        }

        if (pts.isEmpty) continue;

        final avg = sum / pts.length;
        double sumSq = 0;
        for (final p in pts) {
          final d = p.y - avg;
          sumSq += d * d;
        }
        final stdDev = math.sqrt(sumSq / pts.length);
        final def = ParameterRegistry().getParameter(channel);
        final unit = _resolveUnit(channel, def);
        final chColor = _printInk(RacingTheme.channelColor(channel));

        summaries[channel] = _ChannelSummary(
          rawKey: channel,
          def: def,
          unit: unit,
          min: minVal,
          max: maxVal,
          avg: avg,
          stdDev: stdDev,
          allPts: pts,
          color: chColor,
        );
      }
    }

    final activeSummaries =
        summaries.values.where((c) => c.hasVariation).toList();
    final inactiveCount = summaries.length - activeSummaries.length;

    final durationSec = provider.totalDurationMs / 1000.0;
    final dateStr = DateTime.now().toIso8601String().split('T')[0];

    // Resolve key signals for Hero KPIs & Dynamics visuals.
    final latCh = _findChannelKey(provider.availableChannels, [
      'lataccel_g',
      'lat_g',
      'lateral g',
      'ay_g',
      'accel_y',
      'ay',
    ]);
    final longCh = _findChannelKey(provider.availableChannels, [
      'longaccel_g',
      'long_g',
      'longitudinal g',
      'ax_g',
      'accel_x',
      'ax',
    ]);
    final tpsCh = _findChannelKey(provider.availableChannels, [
      'tps_deg',
      'tps_pct',
      'throttle_percent',
      'throttle_pc',
    ]);
    final frontBrakeCh = _findChannelKey(provider.availableChannels, [
      'frontbrake_bar',
      'frontbrake',
      'brake_bar',
      'bps_front_kpa',
    ]);
    final rearBrakeCh = _findChannelKey(provider.availableChannels, [
      'rearbrake_bar',
      'rearbrake',
      'brake_rear',
      'bps_rear_kpa',
    ]);
    final brakeBiasCh = _findChannelKey(provider.availableChannels, [
      'brake bias (front %)',
    ]);
    final speedCh = _findChannelKey(provider.availableChannels, [
      'speed_kmh',
      'wheel_speed',
      'vehicle speed',
      'gps_speed',
      'gps_speed_kmh',
    ]);
    final batCh = _findChannelKey(provider.availableChannels, [
      'battery_v',
    ]);
    final latGpsCh = _findChannelKey(provider.availableChannels, [
      'lat_deg',
      'lat',
    ]);
    final lonGpsCh = _findChannelKey(provider.availableChannels, [
      'lon_deg',
      'lon',
    ]);

    // Extract G-G points & friction stats.
    final ggPoints = <_XyPt>[];
    double maxTotalG = 0.0;
    if (latCh != null && longCh != null) {
      final step = math.max(1, (provider.loadedLogData.length / 450).floor());
      for (int i = 0; i < provider.loadedLogData.length; i += step) {
        final row = provider.loadedLogData[i];
        final la = row[latCh];
        final lo = row[longCh];
        if (la is num && lo is num) {
          final x = la.toDouble();
          final y = lo.toDouble();
          ggPoints.add(_XyPt(x, y));
          final tg = math.sqrt(x * x + y * y);
          if (tg > maxTotalG) maxTotalG = tg;
        }
      }
    }

    // Extract GPS track points if non-trivial coordinates exist.
    final gpsPoints = <_XyPt>[];
    final gpsSpeeds = <double>[];
    if (latGpsCh != null && lonGpsCh != null) {
      for (final row in provider.loadedLogData) {
        final la = row[latGpsCh];
        final lo = row[lonGpsCh];
        if (la is num && lo is num) {
          final lat = la.toDouble();
          final lon = lo.toDouble();
          if (lat.abs() > 0.01 && lon.abs() > 0.01) {
            gpsPoints.add(_XyPt(lon, lat));
            final sp = speedCh != null && row[speedCh] is num
                ? (row[speedCh] as num).toDouble()
                : 0.0;
            gpsSpeeds.add(sp);
          }
        }
      }
    }
    final hasGpsTrack = gpsPoints.length >= 10;

    // Driver state breakdown counts across log.
    final stateCounts = <String, int>{};
    for (final row in provider.loadedLogData) {
      final st = row['Vehicle_State']?.toString() ?? 'STATIONARY';
      stateCounts[st] = (stateCounts[st] ?? 0) + 1;
    }

    final pageTheme = pw.PageTheme(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(26, 36, 26, 34),
      buildBackground: (pw.Context ctx) => pw.FullPage(
        ignoreMargins: true,
        child: pw.Container(color: pageBg),
      ),
    );

    final pdf = pw.Document(
      title: 'ARION DAQ AR27 - $filename',
      author: 'Team Arion Telemetry (${s.driverName})',
    );

    pw.Widget buildPageHeader(pw.Context ctx, String sectionTag) {
      return pw.Container(
        padding: const pw.EdgeInsets.only(bottom: 8),
        margin: const pw.EdgeInsets.only(bottom: 12),
        decoration: pw.BoxDecoration(
          border: pw.Border(
            bottom: pw.BorderSide(color: borderCol, width: 0.8),
          ),
        ),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Row(
              children: [
                pw.Container(
                  width: 6,
                  height: 6,
                  decoration: pw.BoxDecoration(
                    color: primaryCol,
                    shape: pw.BoxShape.circle,
                  ),
                ),
                pw.SizedBox(width: 6),
                pw.Text(
                  'TEAM ARION | AR27',
                  style: pw.TextStyle(
                    color: primaryCol,
                    fontSize: 8.5,
                    fontWeight: pw.FontWeight.bold,
                    letterSpacing: 1.2,
                  ),
                ),
                pw.SizedBox(width: 8),
                pw.Text(
                  '-  $sectionTag',
                  style: pw.TextStyle(
                    color: textMuted,
                    fontSize: 8,
                    letterSpacing: 0.8,
                  ),
                ),
              ],
            ),
            pw.Text(
              filename,
              style: pw.TextStyle(
                color: textMuted,
                fontSize: 8,
                font: pw.Font.courier(),
              ),
            ),
          ],
        ),
      );
    }

    pw.Widget buildPageFooter(pw.Context ctx) {
      return pw.Container(
        padding: const pw.EdgeInsets.only(top: 8),
        margin: const pw.EdgeInsets.only(top: 10),
        decoration: pw.BoxDecoration(
          border: pw.Border(
            top: pw.BorderSide(color: borderCol, width: 0.8),
          ),
        ),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              'ARION DAQ Telemetry Suite  |  Driver: ${s.driverName} #${s.driverNumber}  |  $dateStr',
              style: pw.TextStyle(color: textMuted, fontSize: 7.5),
            ),
            pw.Text(
              'Page ${ctx.pageNumber} of ${ctx.pagesCount}',
              style: pw.TextStyle(
                color: primaryCol,
                fontSize: 8,
                fontWeight: pw.FontWeight.bold,
                font: pw.Font.courier(),
              ),
            ),
          ],
        ),
      );
    }

    // ─────────────────────────────────────────────────────────────────────────
    // PAGE 1: PITWALL EXECUTIVE BRIEFING
    // ─────────────────────────────────────────────────────────────────────────
    final peakTps = tpsCh != null ? summaries[tpsCh]?.max : provider.maxTps;
    final avgTps = tpsCh != null ? summaries[tpsCh]?.avg : provider.avgTps;
    final peakFrontBrake = frontBrakeCh != null
        ? summaries[frontBrakeCh]?.max
        : provider.maxBrake;
    final avgBias = brakeBiasCh != null ? summaries[brakeBiasCh]?.avg : null;
    final peakSpeed =
        speedCh != null ? summaries[speedCh]?.max : provider.maxSpeed;
    final pitchSummary = summaries['Pitch_deg'] ?? summaries['PitchRate_dps'];
    final batSummary = batCh != null ? summaries[batCh] : null;
    final warnAlerts = provider.alerts
        .where((a) => a['severity'] == 'warning' || a['severity'] == 'danger')
        .length;

    pdf.addPage(
      pw.Page(
        pageTheme: pageTheme,
        build: (pw.Context ctx) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              // Hero Masthead Banner
              pw.Container(
                padding: const pw.EdgeInsets.all(14),
                decoration: pw.BoxDecoration(
                  color: panelBg,
                  borderRadius: pw.BorderRadius.circular(10),
                  border: pw.Border.all(color: borderCol, width: 1.0),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: [
                    pw.Container(
                      padding: const pw.EdgeInsets.all(14),
                      decoration: pw.BoxDecoration(
                        color: mastheadBg,
                        borderRadius: pw.BorderRadius.circular(8),
                        border: pw.Border.all(color: heroAccent, width: 1.2),
                      ),
                      child: pw.Row(
                        crossAxisAlignment: pw.CrossAxisAlignment.center,
                        children: [
                          if (logoImage != null) ...[
                            pw.Container(
                              width: 42,
                              height: 42,
                              padding: const pw.EdgeInsets.all(5),
                              decoration: pw.BoxDecoration(
                                color: mastheadChipBg,
                                borderRadius: pw.BorderRadius.circular(8),
                                border: pw.Border.all(color: heroAccent),
                              ),
                              child: pw.Image(logoImage, fit: pw.BoxFit.contain),
                            ),
                            pw.SizedBox(width: 12),
                          ],
                          pw.Expanded(
                            child: pw.Column(
                              crossAxisAlignment: pw.CrossAxisAlignment.start,
                              children: [
                                pw.Row(
                                  children: [
                                    pw.Text(
                                      'ARION DAQ',
                                      style: pw.TextStyle(
                                        color: PdfColors.white,
                                        fontSize: 19,
                                        fontWeight: pw.FontWeight.bold,
                                        letterSpacing: 1.5,
                                      ),
                                    ),
                                    pw.SizedBox(width: 8),
                                    pw.Container(
                                      padding: const pw.EdgeInsets.symmetric(
                                          horizontal: 7, vertical: 2),
                                      decoration: pw.BoxDecoration(
                                        color: mastheadChipBg,
                                        borderRadius: pw.BorderRadius.circular(4),
                                        border: pw.Border.all(color: heroAccent),
                                      ),
                                      child: pw.Text(
                                        'AR27',
                                        style: pw.TextStyle(
                                          color: heroAccent,
                                          fontSize: 9,
                                          fontWeight: pw.FontWeight.bold,
                                          font: pw.Font.courier(),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                pw.SizedBox(height: 3),
                                pw.Text(
                                  'ENGINEERING TELEMETRY DEBRIEF  |  THEME: ${preset.name.toUpperCase()}',
                                  style: pw.TextStyle(
                                    color: PdfColor.fromHex('#94A3B8'),
                                    fontSize: 8.2,
                                    letterSpacing: 1.0,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          pw.Container(
                            padding: const pw.EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            decoration: pw.BoxDecoration(
                              color: mastheadChipBg,
                              borderRadius: pw.BorderRadius.circular(6),
                              border: pw.Border.all(
                                  color: PdfColor.fromHex('#334155')),
                            ),
                            child: pw.Column(
                              crossAxisAlignment: pw.CrossAxisAlignment.end,
                              children: [
                                pw.Text(
                                  'DRIVER ${s.driverName.toUpperCase()} #${s.driverNumber}',
                                  style: pw.TextStyle(
                                    color: PdfColors.white,
                                    fontSize: 9,
                                    fontWeight: pw.FontWeight.bold,
                                  ),
                                ),
                                pw.SizedBox(height: 2),
                                pw.Text(
                                  '$dateStr  |  ${provider.sampleCount} pts @ ${provider.sampleRate.toStringAsFixed(0)} Hz',
                                  style: pw.TextStyle(
                                    color: PdfColor.fromHex('#CBD5E1'),
                                    fontSize: 8,
                                    font: pw.Font.courier(),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    pw.SizedBox(height: 10),
                    pw.Container(
                      padding: const pw.EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: pw.BoxDecoration(
                        color: PdfColors.white,
                        borderRadius: pw.BorderRadius.circular(6),
                        border: pw.Border.all(color: borderCol, width: 0.7),
                      ),
                      child: pw.Row(
                        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                        children: [
                          _metaChip('FILE', filename, primaryCol, textPrimary),
                          _metaChip(
                            'DURATION',
                            '${durationSec.toStringAsFixed(1)} s',
                            secondaryCol,
                            textPrimary,
                          ),
                          _metaChip(
                            'ACTIVE CHANNELS',
                            '${activeSummaries.length} / ${summaries.length}',
                            successCol,
                            textPrimary,
                          ),
                          _metaChip(
                            'ALERTS',
                            '${provider.alerts.length} ($warnAlerts crit)',
                            warnAlerts > 0 ? warningCol : successCol,
                            textPrimary,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 12),

              // 6-Card KPI Bento Grid (2 rows x 3 cards)
              pw.Row(
                children: [
                  pw.Expanded(
                    child: _kpiCard(
                      title: 'PEAK THROTTLE',
                      value: peakTps != null
                          ? peakTps.toStringAsFixed(1)
                          : 'N/A',
                      unit: '%',
                      sub: avgTps != null
                          ? 'Avg ${avgTps.toStringAsFixed(1)}%  |  WOT ${provider.wotTime.toStringAsFixed(1)}s'
                          : 'No throttle channel',
                      accent: successCol,
                      panelBg: panelBg,
                      borderCol: borderCol,
                      textPrimary: textPrimary,
                      textMuted: textMuted,
                    ),
                  ),
                  pw.SizedBox(width: 8),
                  pw.Expanded(
                    child: _kpiCard(
                      title: 'PEAK FRONT BRAKE',
                      value: peakFrontBrake != null
                          ? peakFrontBrake.toStringAsFixed(1)
                          : 'N/A',
                      unit: 'bar',
                      sub: avgBias != null
                          ? 'Avg Front Bias ${avgBias.toStringAsFixed(1)}%'
                          : '${provider.brakeSpikeCount} spikes > threshold',
                      accent: dangerCol,
                      panelBg: panelBg,
                      borderCol: borderCol,
                      textPrimary: textPrimary,
                      textMuted: textMuted,
                    ),
                  ),
                  pw.SizedBox(width: 8),
                  pw.Expanded(
                    child: _kpiCard(
                      title: (peakSpeed != null && peakSpeed > 0.5)
                          ? 'PEAK SPEED'
                          : 'PITCH / ATTITUDE',
                      value: (peakSpeed != null && peakSpeed > 0.5)
                          ? peakSpeed.toStringAsFixed(1)
                          : (pitchSummary != null
                              ? pitchSummary.max.toStringAsFixed(1)
                              : durationSec.toStringAsFixed(1)),
                      unit: (peakSpeed != null && peakSpeed > 0.5)
                          ? 'km/h'
                          : (pitchSummary != null ? 'deg' : 's'),
                      sub: (peakSpeed != null && peakSpeed > 0.5)
                          ? 'Max wheel / GPS speed'
                          : (pitchSummary != null
                              ? 'Avg ${pitchSummary.avg.toStringAsFixed(1)} deg'
                              : 'Bench / stationary run'),
                      accent: primaryCol,
                      panelBg: panelBg,
                      borderCol: borderCol,
                      textPrimary: textPrimary,
                      textMuted: textMuted,
                    ),
                  ),
                ],
              ),
              pw.SizedBox(height: 8),
              pw.Row(
                children: [
                  pw.Expanded(
                    child: _kpiCard(
                      title: 'PEAK COMBINED G',
                      value: maxTotalG > 0
                          ? maxTotalG.toStringAsFixed(2)
                          : 'N/A',
                      unit: 'g',
                      sub: latCh != null && longCh != null
                          ? 'Lat ${summaries[latCh]!.max.toStringAsFixed(2)}g | Long ${summaries[longCh]!.min.toStringAsFixed(2)}g'
                          : 'No IMU G data',
                      accent: warningCol,
                      panelBg: panelBg,
                      borderCol: borderCol,
                      textPrimary: textPrimary,
                      textMuted: textMuted,
                    ),
                  ),
                  pw.SizedBox(width: 8),
                  pw.Expanded(
                    child: _kpiCard(
                      title: 'BRAKE BALANCE',
                      value: avgBias != null
                          ? avgBias.toStringAsFixed(1)
                          : 'N/A',
                      unit: '%',
                      sub: brakeBiasCh != null
                          ? '${summaries[brakeBiasCh]!.min.toStringAsFixed(1)}% - ${summaries[brakeBiasCh]!.max.toStringAsFixed(1)}% front'
                          : 'Rear sensor N/A',
                      accent: _printInk(RacingTheme.channelColor('Brake Bias (Front %)')),
                      panelBg: panelBg,
                      borderCol: borderCol,
                      textPrimary: textPrimary,
                      textMuted: textMuted,
                    ),
                  ),
                  pw.SizedBox(width: 8),
                  pw.Expanded(
                    child: _kpiCard(
                      title: 'ELECTRICAL BUS',
                      value: batSummary != null
                          ? batSummary.avg.toStringAsFixed(2)
                          : '${activeSummaries.length}',
                      unit: batSummary != null ? 'V' : 'ch',
                      sub: batSummary != null
                          ? 'Min ${batSummary.min.toStringAsFixed(2)}V - Max ${batSummary.max.toStringAsFixed(2)}V'
                          : '$inactiveCount stationary channels',
                      accent: secondaryCol,
                      panelBg: panelBg,
                      borderCol: borderCol,
                      textPrimary: textPrimary,
                      textMuted: textMuted,
                    ),
                  ),
                ],
              ),
              pw.SizedBox(height: 12),

              // Visual Diagnostics Duo: G-G Friction Circle + GPS Map / Brake-Input Analytics
              pw.Expanded(
                child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: [
                    pw.Expanded(
                      flex: 52,
                      child: pw.Container(
                        padding: const pw.EdgeInsets.all(12),
                        decoration: pw.BoxDecoration(
                          color: panelBg,
                          borderRadius: pw.BorderRadius.circular(10),
                          border: pw.Border.all(color: borderCol),
                        ),
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Row(
                              mainAxisAlignment:
                                  pw.MainAxisAlignment.spaceBetween,
                              children: [
                                pw.Text(
                                  'TRACTION CIRCLE (G-G DIAGRAM)',
                                  style: pw.TextStyle(
                                    color: textPrimary,
                                    fontSize: 10,
                                    fontWeight: pw.FontWeight.bold,
                                    letterSpacing: 0.7,
                                  ),
                                ),
                                pw.Text(
                                  'Limit ${math.max(1.5, maxTotalG * 1.1).toStringAsFixed(2)} g',
                                  style: pw.TextStyle(
                                    color: primaryCol,
                                    fontSize: 8.5,
                                    font: pw.Font.courier(),
                                  ),
                                ),
                              ],
                            ),
                            pw.SizedBox(height: 6),
                            pw.Expanded(
                              child: ggPoints.isEmpty
                                  ? pw.Center(
                                      child: pw.Text(
                                        'No IMU G-force axes in log',
                                        style: pw.TextStyle(
                                            color: textMuted, fontSize: 9),
                                      ),
                                    )
                                  : pw.LayoutBuilder(
                                      builder: (c, constraints) {
                                        final w = constraints?.maxWidth ?? 220;
                                        final h = constraints?.maxHeight ?? 200;
                                        return pw.CustomPaint(
                                          size: PdfPoint(w, h),
                                          painter: (canvas, sz) =>
                                              _paintGgCircle(
                                            canvas,
                                            sz,
                                            ggPoints,
                                            math.max(1.5, maxTotalG * 1.1),
                                            gridCol,
                                            panelBg,
                                            dangerCol,
                                            successCol,
                                            warningCol,
                                            primaryCol,
                                          ),
                                        );
                                      },
                                    ),
                            ),
                            pw.SizedBox(height: 6),
                            pw.Row(
                              mainAxisAlignment:
                                  pw.MainAxisAlignment.spaceBetween,
                              children: [
                                _legendDot('Accel', successCol, textMuted),
                                _legendDot('Brake', dangerCol, textMuted),
                                _legendDot('Corner', warningCol, textMuted),
                                _legendDot('Coast', primaryCol, textMuted),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    pw.SizedBox(width: 10),
                    pw.Expanded(
                      flex: 48,
                      child: pw.Container(
                        padding: const pw.EdgeInsets.all(12),
                        decoration: pw.BoxDecoration(
                          color: panelBg,
                          borderRadius: pw.BorderRadius.circular(10),
                          border: pw.Border.all(color: borderCol),
                        ),
                        child: hasGpsTrack
                            ? _buildGpsCardContent(
                                gpsPoints: gpsPoints,
                                gpsSpeeds: gpsSpeeds,
                                textPrimary: textPrimary,
                                textMuted: textMuted,
                                primaryCol: primaryCol,
                                successCol: successCol,
                                dangerCol: dangerCol,
                                borderCol: borderCol,
                              )
                            : _buildSessionDynamicsCard(
                                stateCounts: stateCounts,
                                totalSamples: provider.loadedLogData.length,
                                frontSummary: frontBrakeCh != null
                                    ? summaries[frontBrakeCh]
                                    : null,
                                rearSummary: rearBrakeCh != null
                                    ? summaries[rearBrakeCh]
                                    : null,
                                textPrimary: textPrimary,
                                textSecondary: textSecondary,
                                textMuted: textMuted,
                                gridCol: gridCol,
                                primaryCol: primaryCol,
                                successCol: successCol,
                                warningCol: warningCol,
                                dangerCol: dangerCol,
                                secondaryCol: secondaryCol,
                              ),
                      ),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 10),

              // Engineering Note Footer Strip
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                    horizontal: 12, vertical: 8),
                decoration: pw.BoxDecoration(
                  color: elevatedBg,
                  borderRadius: pw.BorderRadius.circular(8),
                  border: pw.Border.all(color: borderCol),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Expanded(
                      child: pw.Text(
                        inactiveCount > 0
                            ? 'Signal Audit: ${activeSummaries.length} active telemetry channels plotted cleanly; $inactiveCount constant-zero channels summarized in the matrix only.'
                            : 'Signal Audit: All ${activeSummaries.length} telemetry channels active and plotted with LTTB curve fidelity.',
                        style: pw.TextStyle(color: textSecondary, fontSize: 8.5),
                      ),
                    ),
                    pw.SizedBox(width: 10),
                    pw.Text(
                      'Page 1',
                      style: pw.TextStyle(
                        color: primaryCol,
                        fontSize: 8.5,
                        fontWeight: pw.FontWeight.bold,
                        font: pw.Font.courier(),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );

    // ─────────────────────────────────────────────────────────────────────────
    // PAGE 2: SYNCHRONIZED MULTI-TRACE ENGINEERING STRIP & ZOOMED DETAIL EXCERPT
    // ─────────────────────────────────────────────────────────────────────────
    if (activeSummaries.isNotEmpty) {
      final driverGroup = <_ChannelSummary>[
        if (tpsCh != null && summaries[tpsCh] != null && summaries[tpsCh]!.hasVariation)
          summaries[tpsCh]!,
        if (frontBrakeCh != null &&
            summaries[frontBrakeCh] != null &&
            summaries[frontBrakeCh]!.hasVariation)
          summaries[frontBrakeCh]!,
        if (rearBrakeCh != null &&
            summaries[rearBrakeCh] != null &&
            summaries[rearBrakeCh]!.hasVariation)
          summaries[rearBrakeCh]!,
      ];

      final imuGroup = <_ChannelSummary>[
        if (longCh != null && summaries[longCh] != null && summaries[longCh]!.hasVariation)
          summaries[longCh]!,
        if (latCh != null && summaries[latCh] != null && summaries[latCh]!.hasVariation)
          summaries[latCh]!,
        if (summaries['Total G'] != null && summaries['Total G']!.hasVariation)
          summaries['Total G']!,
      ];

      // Pick the most dynamic signal for an enlarged ~7s detail waveform zoom window
      final _ChannelSummary? detailPick =
          summaries['Pitch_deg'] ??
              summaries['Throttle_percent'] ??
              summaries['Throttle_pc'] ??
              summaries['tps_pct'] ??
              (activeSummaries.isNotEmpty ? activeSummaries.first : null);

      pdf.addPage(
        pw.MultiPage(
          pageTheme: pageTheme,
          header: (ctx) =>
              buildPageHeader(ctx, 'SYNCHRONIZED TELEMETRY STRIP & DETAIL ZOOM'),
          footer: buildPageFooter,
          build: (pw.Context ctx) {
            final widgets = <pw.Widget>[];

            if (driverGroup.isNotEmpty) {
              widgets.add(
                _buildVectorStripCard(
                  title: 'DRIVER INPUTS  (THROTTLE & HYDRAULIC BRAKE TRACE)',
                  channels: driverGroup,
                  durationSec: durationSec,
                  height: 155,
                  panelBg: panelBg,
                  borderCol: borderCol,
                  gridCol: gridCol,
                  textPrimary: textPrimary,
                  textMuted: textMuted,
                ),
              );
              widgets.add(pw.SizedBox(height: 12));
            }

            if (imuGroup.isNotEmpty) {
              widgets.add(
                _buildVectorStripCard(
                  title: 'CHASSIS DYNAMICS  (G-FORCE AXES)',
                  channels: imuGroup,
                  durationSec: durationSec,
                  height: 155,
                  panelBg: panelBg,
                  borderCol: borderCol,
                  gridCol: gridCol,
                  textPrimary: textPrimary,
                  textMuted: textMuted,
                ),
              );
              widgets.add(pw.SizedBox(height: 12));
            }

            if (detailPick != null) {
              final double windowSpan = math.min(durationSec, 7.5);
              final double startT = durationSec > windowSpan * 2
                  ? (durationSec * 0.48)
                  : 0.0;
              final double endT =
                  (startT + windowSpan).clamp(0.1, math.max(0.1, durationSec));
              final slice = detailPick.allPts
                  .where((p) => p.x >= startT && p.x <= endT)
                  .toList();

              widgets.add(
                _buildSingleDetailCard(
                  summary: detailPick,
                  customTitle:
                      'HIGH-RESOLUTION WAVEFORM EXCERPT  -  ${detailPick.def.displayName.toUpperCase()} (${startT.toStringAsFixed(1)}s - ${endT.toStringAsFixed(1)}s)',
                  pts: slice.isNotEmpty ? slice : detailPick.allPts,
                  xMin: slice.isNotEmpty ? startT : 0.0,
                  xMax: slice.isNotEmpty ? endT : durationSec,
                  height: 175,
                  panelBg: panelBg,
                  borderCol: borderCol,
                  gridCol: gridCol,
                  textPrimary: textPrimary,
                  textMuted: textMuted,
                ),
              );
            }

            return widgets;
          },
        ),
      );
    }

    // ─────────────────────────────────────────────────────────────────────────
    // PAGES 3+: FULL-WIDTH ACTIVE CHANNEL STACK (3 CHARTS PER PAGE, 1 BELOW OTHER)
    // ─────────────────────────────────────────────────────────────────────────
    if (activeSummaries.isNotEmpty) {
      final chartCards = activeSummaries
          .map((ch) => _buildFullWidthChartCard(
                ch,
                durationSec,
                panelBg,
                borderCol,
                gridCol,
                textPrimary,
                textMuted,
              ))
          .toList();

      for (int i = 0; i < chartCards.length; i += 3) {
        final slice = chartCards.sublist(i, math.min(i + 3, chartCards.length));

        pdf.addPage(
          pw.Page(
            pageTheme: pageTheme,
            build: (pw.Context ctx) {
              return pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  buildPageHeader(ctx, 'ACTIVE TELEMETRY CHANNELS'),
                  for (int idx = 0; idx < slice.length; idx++) ...[
                    slice[idx],
                    if (idx + 1 < slice.length) pw.SizedBox(height: 12),
                  ],
                  pw.Spacer(),
                  buildPageFooter(ctx),
                ],
              );
            },
          ),
        );
      }
    }

    // ─────────────────────────────────────────────────────────────────────────
    // CHANNEL DIAGNOSTICS MATRIX (GROUPED, COLORED, NO 1-ROW ORPHAN PAGES)
    // ─────────────────────────────────────────────────────────────────────────
    if (summaries.isNotEmpty) {
      final sorted = summaries.values.toList()
        ..sort((a, b) {
          final gCmp = a.def.group.compareTo(b.def.group);
          if (gCmp != 0) return gCmp;
          return a.def.displayName.compareTo(b.def.displayName);
        });

      pdf.addPage(
        pw.MultiPage(
          pageTheme: pageTheme,
          header: (ctx) => buildPageHeader(ctx, 'CHANNEL DIAGNOSTICS MATRIX'),
          footer: buildPageFooter,
          build: (pw.Context ctx) {
            return [
              pw.Table(
                border: pw.TableBorder.all(color: borderCol, width: 0.6),
                columnWidths: {
                  0: const pw.FlexColumnWidth(2.6),
                  1: const pw.FlexColumnWidth(1.2),
                  2: const pw.FlexColumnWidth(1.0),
                  3: const pw.FlexColumnWidth(1.0),
                  4: const pw.FlexColumnWidth(1.0),
                  5: const pw.FlexColumnWidth(1.0),
                  6: const pw.FlexColumnWidth(0.8),
                  7: const pw.FlexColumnWidth(0.9),
                },
                children: [
                  pw.TableRow(
                    decoration: pw.BoxDecoration(color: elevatedBg),
                    children: [
                      _tHeader('Channel', primaryCol, alignLeft: true),
                      _tHeader('Group', primaryCol, alignLeft: true),
                      _tHeader('Min', primaryCol),
                      _tHeader('Avg', primaryCol),
                      _tHeader('Max', primaryCol),
                      _tHeader('StdDev', primaryCol),
                      _tHeader('Unit', primaryCol),
                      _tHeader('State', primaryCol),
                    ],
                  ),
                  for (int i = 0; i < sorted.length; i++)
                    _buildStatsRow(
                      sorted[i],
                      i.isEven ? panelBg : pageBg,
                      textPrimary,
                      textSecondary,
                      textMuted,
                      successCol,
                    ),
                ],
              ),
            ];
          },
        ),
      );
    }

    // ─────────────────────────────────────────────────────────────────────────
    // ALERTS & EVENTS BRIEFING
    // ─────────────────────────────────────────────────────────────────────────
    if (provider.alerts.isNotEmpty) {
      final alertsToShow = provider.alerts.take(65).toList();
      final dangerCount =
          provider.alerts.where((a) => a['severity'] == 'danger').length;
      final warningCount =
          provider.alerts.where((a) => a['severity'] == 'warning').length;
      final infoCount =
          provider.alerts.length - dangerCount - warningCount;

      pdf.addPage(
        pw.MultiPage(
          pageTheme: pageTheme,
          header: (ctx) => buildPageHeader(ctx, 'DETECTED ALERTS & THRESHOLDS'),
          footer: buildPageFooter,
          build: (pw.Context ctx) {
            return [
              pw.Row(
                children: [
                  _alertSummaryPill('DANGER', dangerCount, dangerCol, panelBg),
                  pw.SizedBox(width: 8),
                  _alertSummaryPill('WARNING', warningCount, warningCol, panelBg),
                  pw.SizedBox(width: 8),
                  _alertSummaryPill('INFO', infoCount, primaryCol, panelBg),
                  pw.Spacer(),
                  if (provider.alerts.length > alertsToShow.length)
                    pw.Text(
                      'Showing first ${alertsToShow.length} of ${provider.alerts.length} events',
                      style: pw.TextStyle(color: textMuted, fontSize: 8),
                    ),
                ],
              ),
              pw.SizedBox(height: 10),
              pw.Table(
                border: pw.TableBorder.all(color: borderCol, width: 0.6),
                columnWidths: {
                  0: const pw.FlexColumnWidth(0.9),
                  1: const pw.FlexColumnWidth(2.0),
                  2: const pw.FlexColumnWidth(2.0),
                  3: const pw.FlexColumnWidth(1.0),
                  4: const pw.FlexColumnWidth(1.0),
                },
                children: [
                  pw.TableRow(
                    decoration: pw.BoxDecoration(color: elevatedBg),
                    children: [
                      _tHeader('Time (s)', primaryCol, alignLeft: true),
                      _tHeader('Channel', primaryCol, alignLeft: true),
                      _tHeader('Event', primaryCol, alignLeft: true),
                      _tHeader('Value', primaryCol),
                      _tHeader('Severity', primaryCol),
                    ],
                  ),
                  for (int i = 0; i < alertsToShow.length; i++)
                    _buildAlertRow(
                      alertsToShow[i],
                      i.isEven ? panelBg : pageBg,
                      textPrimary,
                      textSecondary,
                      primaryCol,
                      warningCol,
                      dangerCol,
                    ),
                ],
              ),
            ];
          },
        ),
      );
    }

    final file = File(outputPath);
    await file.writeAsBytes(await pdf.save());
  }

  static pw.Widget _metaChip(
    String label,
    String val,
    PdfColor accent,
    PdfColor textCol,
  ) {
    return pw.Row(
      mainAxisSize: pw.MainAxisSize.min,
      children: [
        pw.Container(
          width: 5,
          height: 5,
          decoration: pw.BoxDecoration(color: accent, shape: pw.BoxShape.circle),
        ),
        pw.SizedBox(width: 5),
        pw.Text(
          '$label: ',
          style: pw.TextStyle(color: PdfColor.fromHex('#7B8FA8'), fontSize: 7.5),
        ),
        pw.Text(
          val,
          style: pw.TextStyle(
            color: textCol,
            fontSize: 8,
            fontWeight: pw.FontWeight.bold,
            font: pw.Font.courier(),
          ),
        ),
      ],
    );
  }

  static pw.Widget _kpiCard({
    required String title,
    required String value,
    required String unit,
    required String sub,
    required PdfColor accent,
    required PdfColor panelBg,
    required PdfColor borderCol,
    required PdfColor textPrimary,
    required PdfColor textMuted,
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: pw.BoxDecoration(
        color: panelBg,
        borderRadius: pw.BorderRadius.circular(8),
        border: pw.Border.all(color: borderCol),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Container(
            height: 2,
            decoration: pw.BoxDecoration(
              color: accent,
              borderRadius: pw.BorderRadius.circular(1),
            ),
          ),
          pw.SizedBox(height: 6),
          pw.Text(
            title,
            style: pw.TextStyle(
              color: textMuted,
              fontSize: 7.5,
              fontWeight: pw.FontWeight.bold,
              letterSpacing: 0.7,
            ),
          ),
          pw.SizedBox(height: 4),
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text(
                value,
                style: pw.TextStyle(
                  color: textPrimary,
                  fontSize: 17,
                  fontWeight: pw.FontWeight.bold,
                  font: pw.Font.courier(),
                ),
              ),
              if (unit.isNotEmpty && value != 'N/A') ...[
                pw.SizedBox(width: 4),
                pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 2),
                  child: pw.Text(
                    unit,
                    style: pw.TextStyle(
                      color: accent,
                      fontSize: 8.5,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ],
          ),
          pw.SizedBox(height: 3),
          pw.Text(
            sub,
            style: pw.TextStyle(color: textMuted, fontSize: 7.2),
            maxLines: 1,
          ),
        ],
      ),
    );
  }

  static pw.Widget _legendDot(String label, PdfColor col, PdfColor textMuted) {
    return pw.Row(
      mainAxisSize: pw.MainAxisSize.min,
      children: [
        pw.Container(
          width: 6,
          height: 6,
          decoration: pw.BoxDecoration(color: col, shape: pw.BoxShape.circle),
        ),
        pw.SizedBox(width: 4),
        pw.Text(label, style: pw.TextStyle(color: textMuted, fontSize: 7.5)),
      ],
    );
  }

  static pw.Widget _buildGpsCardContent({
    required List<_XyPt> gpsPoints,
    required List<double> gpsSpeeds,
    required PdfColor textPrimary,
    required PdfColor textMuted,
    required PdfColor primaryCol,
    required PdfColor successCol,
    required PdfColor dangerCol,
    required PdfColor borderCol,
  }) {
    final maxSpd =
        gpsSpeeds.isNotEmpty ? gpsSpeeds.reduce(math.max) : 0.0;
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              'GPS CIRCUIT TRACE',
              style: pw.TextStyle(
                color: textPrimary,
                fontSize: 10,
                fontWeight: pw.FontWeight.bold,
                letterSpacing: 0.7,
              ),
            ),
            pw.Text(
              '${gpsPoints.length} fixes',
              style: pw.TextStyle(
                color: primaryCol,
                fontSize: 8.5,
                font: pw.Font.courier(),
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 6),
        pw.Expanded(
          child: pw.LayoutBuilder(
            builder: (ctx, constraints) {
              final w = constraints?.maxWidth ?? 200;
              final h = constraints?.maxHeight ?? 180;
              return pw.CustomPaint(
                size: PdfPoint(w, h),
                painter: (canvas, sz) => _paintGpsTrack(
                  canvas,
                  sz,
                  gpsPoints,
                  gpsSpeeds,
                  maxSpd,
                  borderCol,
                  primaryCol,
                  successCol,
                  dangerCol,
                ),
              );
            },
          ),
        ),
        pw.SizedBox(height: 6),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            _legendDot('Low Speed', primaryCol, textMuted),
            _legendDot('Mid Speed', successCol, textMuted),
            _legendDot('Peak / Fast', dangerCol, textMuted),
          ],
        ),
      ],
    );
  }

  static pw.Widget _buildSessionDynamicsCard({
    required Map<String, int> stateCounts,
    required int totalSamples,
    required _ChannelSummary? frontSummary,
    required _ChannelSummary? rearSummary,
    required PdfColor textPrimary,
    required PdfColor textSecondary,
    required PdfColor textMuted,
    required PdfColor gridCol,
    required PdfColor primaryCol,
    required PdfColor successCol,
    required PdfColor warningCol,
    required PdfColor dangerCol,
    required PdfColor secondaryCol,
  }) {
    final sortedStates = stateCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final topStates = sortedStates.take(5).toList();

    PdfColor colorForState(String st) {
      if (st.contains('BRAKE')) return dangerCol;
      if (st.contains('ACCEL')) return successCol;
      if (st.contains('CORNER')) return warningCol;
      if (st.contains('COAST')) return primaryCol;
      return secondaryCol;
    }

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          'VEHICLE STATE & BRAKE PROFILE',
          style: pw.TextStyle(
            color: textPrimary,
            fontSize: 10,
            fontWeight: pw.FontWeight.bold,
            letterSpacing: 0.7,
          ),
        ),
        pw.SizedBox(height: 10),
        for (final st in topStates) ...[
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                st.key.replaceAll('_', ' '),
                style: pw.TextStyle(
                  color: textSecondary,
                  fontSize: 7.5,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.Text(
                '${((st.value / math.max(1, totalSamples)) * 100).toStringAsFixed(1)}%',
                style: pw.TextStyle(
                  color: colorForState(st.key),
                  fontSize: 8,
                  font: pw.Font.courier(),
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 3),
          pw.LayoutBuilder(
            builder: (ctx, c) {
              final w = c?.maxWidth ?? 180;
              final pct = (st.value / math.max(1, totalSamples)).clamp(0.02, 1.0);
              return pw.Container(
                height: 6,
                width: w,
                decoration: pw.BoxDecoration(
                  color: gridCol,
                  borderRadius: pw.BorderRadius.circular(3),
                ),
                child: pw.Align(
                  alignment: pw.Alignment.centerLeft,
                  child: pw.Container(
                    width: w * pct,
                    height: 6,
                    decoration: pw.BoxDecoration(
                      color: colorForState(st.key),
                      borderRadius: pw.BorderRadius.circular(3),
                    ),
                  ),
                ),
              );
            },
          ),
          pw.SizedBox(height: 7),
        ],
        pw.Spacer(),
        if (frontSummary != null || rearSummary != null)
          pw.Container(
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(
              color: PdfColors.white,
              border: pw.Border.all(color: gridCol, width: 0.7),
              borderRadius: pw.BorderRadius.circular(6),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'HYDRAULIC BRAKE CIRCUIT',
                  style: pw.TextStyle(
                    color: primaryCol,
                    fontSize: 7.5,
                    fontWeight: pw.FontWeight.bold,
                    letterSpacing: 0.6,
                  ),
                ),
                pw.SizedBox(height: 4),
                if (frontSummary != null)
                  pw.Text(
                    'Front: ${frontSummary.min.toStringAsFixed(1)} - ${frontSummary.max.toStringAsFixed(1)} bar (avg ${frontSummary.avg.toStringAsFixed(1)})',
                    style: pw.TextStyle(color: textSecondary, fontSize: 7.5),
                  ),
                if (rearSummary != null)
                  pw.Text(
                    'Rear:  ${rearSummary.min.toStringAsFixed(1)} - ${rearSummary.max.toStringAsFixed(1)} bar (avg ${rearSummary.avg.toStringAsFixed(1)})',
                    style: pw.TextStyle(color: textSecondary, fontSize: 7.5),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  static pw.Widget _buildVectorStripCard({
    required String title,
    required List<_ChannelSummary> channels,
    required double durationSec,
    required double height,
    required PdfColor panelBg,
    required PdfColor borderCol,
    required PdfColor gridCol,
    required PdfColor textPrimary,
    required PdfColor textMuted,
  }) {
    double gMinY = double.infinity;
    double gMaxY = double.negativeInfinity;
    for (final c in channels) {
      if (c.min < gMinY) gMinY = c.min;
      if (c.max > gMaxY) gMaxY = c.max;
    }
    if (gMaxY <= gMinY) {
      gMinY -= 1;
      gMaxY += 1;
    } else {
      final pad = (gMaxY - gMinY) * 0.12;
      gMinY -= pad;
      gMaxY += pad;
    }

    return pw.Container(
      height: height,
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(
        color: panelBg,
        borderRadius: pw.BorderRadius.circular(10),
        border: pw.Border.all(color: borderCol),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(
            children: [
              pw.Expanded(
                child: pw.Text(
                  title,
                  style: pw.TextStyle(
                    color: textPrimary,
                    fontSize: 9.5,
                    fontWeight: pw.FontWeight.bold,
                    letterSpacing: 0.7,
                  ),
                ),
              ),
              for (final ch in channels) ...[
                pw.SizedBox(width: 8),
                _legendDot(ch.def.displayName, ch.color, textMuted),
              ],
            ],
          ),
          pw.SizedBox(height: 6),
          pw.Expanded(
            child: pw.LayoutBuilder(
              builder: (ctx, c) {
                final w = c?.maxWidth ?? 480;
                final h = c?.maxHeight ?? 110;
                return pw.Stack(
                  children: [
                    pw.Positioned.fill(
                      child: pw.Padding(
                        padding: const pw.EdgeInsets.only(left: 34, bottom: 14),
                        child: pw.CustomPaint(
                          size: PdfPoint(math.max(10, w - 34), math.max(10, h - 14)),
                          painter: (canvas, sz) {
                            final decList = [
                              for (final ch in channels)
                                _lttbDownsample(ch.allPts, 200),
                            ];
                            if (channels.isNotEmpty) {
                              _paintAreaFill(
                                canvas,
                                sz,
                                decList.first,
                                0,
                                math.max(0.1, durationSec),
                                gMinY,
                                gMaxY,
                                _blendOver(channels.first.color, panelBg, 0.09),
                              );
                            }
                            _paintGrid(canvas, sz, gridCol);
                            for (int idx = 0; idx < channels.length; idx++) {
                              _paintStroke(
                                canvas,
                                sz,
                                decList[idx],
                                0,
                                math.max(0.1, durationSec),
                                gMinY,
                                gMaxY,
                                channels[idx].color,
                                strokeWidth: 1.45,
                              );
                            }
                          },
                        ),
                      ),
                    ),
                    _yAxisOverlay(gMinY, gMaxY, textMuted),
                    _xAxisOverlay(0, durationSec, textMuted),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildSingleDetailCard({
    required _ChannelSummary summary,
    required String customTitle,
    required List<_XyPt> pts,
    required double xMin,
    required double xMax,
    required double height,
    required PdfColor panelBg,
    required PdfColor borderCol,
    required PdfColor gridCol,
    required PdfColor textPrimary,
    required PdfColor textMuted,
  }) {
    double minY = double.infinity;
    double maxY = double.negativeInfinity;
    for (final p in pts) {
      if (p.y < minY) minY = p.y;
      if (p.y > maxY) maxY = p.y;
    }
    if (maxY <= minY) {
      minY -= 1;
      maxY += 1;
    } else {
      final pad = (maxY - minY) * 0.14;
      minY -= pad;
      maxY += pad;
    }
    final dec = _lttbDownsample(pts, 150);

    return pw.Container(
      height: height,
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(
        color: panelBg,
        borderRadius: pw.BorderRadius.circular(10),
        border: pw.Border.all(color: borderCol),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(
            children: [
              pw.Container(
                width: 7,
                height: 7,
                decoration: pw.BoxDecoration(
                  color: summary.color,
                  shape: pw.BoxShape.circle,
                ),
              ),
              pw.SizedBox(width: 6),
              pw.Expanded(
                child: pw.Text(
                  customTitle,
                  style: pw.TextStyle(
                    color: textPrimary,
                    fontSize: 9.5,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ),
              pw.Text(
                'MIN ${summary.min.toStringAsFixed(1)} | AVG ${summary.avg.toStringAsFixed(1)} | MAX ${summary.max.toStringAsFixed(1)} ${summary.unit}',
                style: pw.TextStyle(
                  color: summary.color,
                  fontSize: 8,
                  font: pw.Font.courier(),
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 6),
          pw.Expanded(
            child: pw.LayoutBuilder(
              builder: (ctx, c) {
                final w = c?.maxWidth ?? 480;
                final h = c?.maxHeight ?? 120;
                return pw.Stack(
                  children: [
                    pw.Positioned.fill(
                      child: pw.Padding(
                        padding: const pw.EdgeInsets.only(left: 34, bottom: 14),
                        child: pw.CustomPaint(
                          size: PdfPoint(math.max(10, w - 34), math.max(10, h - 14)),
                          painter: (canvas, sz) {
                            _paintAreaFill(
                              canvas,
                              sz,
                              dec,
                              xMin,
                              math.max(xMin + 0.1, xMax),
                              minY,
                              maxY,
                              _blendOver(summary.color, panelBg, 0.10),
                            );
                            _paintGrid(canvas, sz, gridCol);
                            _paintStroke(
                              canvas,
                              sz,
                              dec,
                              xMin,
                              math.max(xMin + 0.1, xMax),
                              minY,
                              maxY,
                              summary.color,
                              strokeWidth: 1.65,
                            );
                          },
                        ),
                      ),
                    ),
                    _yAxisOverlay(minY, maxY, textMuted),
                    _xAxisOverlay(xMin, xMax, textMuted),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildFullWidthChartCard(
    _ChannelSummary ch,
    double durationSec,
    PdfColor panelBg,
    PdfColor borderCol,
    PdfColor gridCol,
    PdfColor textPrimary,
    PdfColor textMuted,
  ) {
    final pts = _lttbDownsample(ch.allPts, 240);
    double minY = ch.min;
    double maxY = ch.max;
    if (maxY <= minY) {
      minY -= 1;
      maxY += 1;
    } else {
      final pad = (maxY - minY) * 0.12;
      minY -= pad;
      maxY += pad;
    }
    final title = ch.unit.isEmpty
        ? ch.def.displayName
        : '${ch.def.displayName} (${ch.unit})';

    return pw.Container(
      height: 214,
      padding: const pw.EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: pw.BoxDecoration(
        color: panelBg,
        borderRadius: pw.BorderRadius.circular(9),
        border: pw.Border.all(color: borderCol),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Row(
            children: [
              pw.Container(
                width: 7,
                height: 7,
                decoration: pw.BoxDecoration(
                  color: ch.color,
                  shape: pw.BoxShape.circle,
                ),
              ),
              pw.SizedBox(width: 7),
              pw.Expanded(
                child: pw.Text(
                  title,
                  style: pw.TextStyle(
                    color: textPrimary,
                    fontSize: 10.5,
                    fontWeight: pw.FontWeight.bold,
                  ),
                  maxLines: 1,
                ),
              ),
              pw.SizedBox(width: 8),
              pw.Text(
                'MIN ${ch.min.toStringAsFixed(1)}  |  AVG ${ch.avg.toStringAsFixed(1)}  |  MAX ${ch.max.toStringAsFixed(1)}  |  SD ${ch.stdDev.toStringAsFixed(2)}',
                style: pw.TextStyle(
                  color: textMuted,
                  fontSize: 8,
                  font: pw.Font.courier(),
                ),
                maxLines: 1,
              ),
            ],
          ),
          pw.SizedBox(height: 8),
          pw.Expanded(
            child: pw.LayoutBuilder(
              builder: (ctx, c) {
                final w = c?.maxWidth ?? 510;
                final h = c?.maxHeight ?? 155;
                return pw.Stack(
                  children: [
                    pw.Positioned.fill(
                      child: pw.Padding(
                        padding: const pw.EdgeInsets.only(left: 34, bottom: 14),
                        child: pw.CustomPaint(
                          size: PdfPoint(math.max(10, w - 34), math.max(10, h - 14)),
                          painter: (canvas, sz) {
                            _paintAreaFill(
                              canvas,
                              sz,
                              pts,
                              0,
                              math.max(0.1, durationSec),
                              minY,
                              maxY,
                              _blendOver(ch.color, panelBg, 0.09),
                            );
                            _paintGrid(canvas, sz, gridCol);
                            _paintStroke(
                              canvas,
                              sz,
                              pts,
                              0,
                              math.max(0.1, durationSec),
                              minY,
                              maxY,
                              ch.color,
                              strokeWidth: 1.45,
                            );
                          },
                        ),
                      ),
                    ),
                    _yAxisOverlay(minY, maxY, textMuted),
                    _xAxisOverlay(0, durationSec, textMuted),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _yAxisOverlay(
    double minY,
    double maxY,
    PdfColor textMuted, {
    bool compact = false,
  }) {
    String fmt(double v) {
      if (v.abs() >= 1000) return '${(v / 1000).toStringAsFixed(1)}k';
      if ((maxY - minY) < 2) return v.toStringAsFixed(2);
      return v.toStringAsFixed(1);
    }

    final mid = (minY + maxY) * 0.5;
    return pw.Positioned(
      left: 0,
      top: 0,
      bottom: 14,
      child: pw.SizedBox(
        width: compact ? 28 : 32,
        child: pw.Column(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            pw.Text(fmt(maxY),
                style: pw.TextStyle(
                    color: textMuted, fontSize: 6.8, font: pw.Font.courier())),
            pw.Text(fmt(mid),
                style: pw.TextStyle(
                    color: textMuted, fontSize: 6.8, font: pw.Font.courier())),
            pw.Text(fmt(minY),
                style: pw.TextStyle(
                    color: textMuted, fontSize: 6.8, font: pw.Font.courier())),
          ],
        ),
      ),
    );
  }

  static pw.Widget _xAxisOverlay(
    double minX,
    double maxX,
    PdfColor textMuted,
  ) {
    final mid = (minX + maxX) * 0.5;
    return pw.Positioned(
      left: 32,
      right: 0,
      bottom: 0,
      child: pw.SizedBox(
        height: 11,
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text('${minX.toStringAsFixed(1)}s',
                style: pw.TextStyle(
                    color: textMuted, fontSize: 6.8, font: pw.Font.courier())),
            pw.Text('${mid.toStringAsFixed(1)}s',
                style: pw.TextStyle(
                    color: textMuted, fontSize: 6.8, font: pw.Font.courier())),
            pw.Text('${maxX.toStringAsFixed(1)}s',
                style: pw.TextStyle(
                    color: textMuted, fontSize: 6.8, font: pw.Font.courier())),
          ],
        ),
      ),
    );
  }

  static void _paintGrid(PdfGraphics canvas, PdfPoint size, PdfColor gridCol) {
    canvas.saveContext();
    canvas.setStrokeColor(gridCol);
    canvas.setLineWidth(0.5);
    canvas.setLineDashPattern([3, 3]);
    for (int i = 0; i <= 4; i++) {
      final y = (size.y / 4) * i;
      canvas.moveTo(0, y);
      canvas.lineTo(size.x, y);
    }
    for (int i = 0; i <= 4; i++) {
      final x = (size.x / 4) * i;
      canvas.moveTo(x, 0);
      canvas.lineTo(x, size.y);
    }
    canvas.strokePath();
    canvas.restoreContext();
  }

  static void _paintAreaFill(
    PdfGraphics canvas,
    PdfPoint size,
    List<_XyPt> pts,
    double minX,
    double maxX,
    double minY,
    double maxY,
    PdfColor fillColor,
  ) {
    if (pts.length < 2) return;
    final xSpan = math.max(1e-6, maxX - minX);
    final ySpan = math.max(1e-6, maxY - minY);

    double mapX(double x) => (((x - minX) / xSpan) * size.x).clamp(0.0, size.x);
    double mapY(double y) => (((y - minY) / ySpan) * size.y).clamp(0.0, size.y);

    canvas.saveContext();
    canvas.setFillColor(fillColor);
    final x0 = mapX(pts.first.x);
    canvas.moveTo(x0, 0);
    canvas.lineTo(x0, mapY(pts.first.y));
    for (int i = 1; i < pts.length; i++) {
      canvas.lineTo(mapX(pts[i].x), mapY(pts[i].y));
    }
    canvas.lineTo(mapX(pts.last.x), 0);
    canvas.closePath();
    canvas.fillPath();
    canvas.restoreContext();
  }

  static void _paintStroke(
    PdfGraphics canvas,
    PdfPoint size,
    List<_XyPt> pts,
    double minX,
    double maxX,
    double minY,
    double maxY,
    PdfColor color, {
    double strokeWidth = 1.45,
  }) {
    if (pts.length < 2) return;
    final xSpan = math.max(1e-6, maxX - minX);
    final ySpan = math.max(1e-6, maxY - minY);

    double mapX(double x) => (((x - minX) / xSpan) * size.x).clamp(0.0, size.x);
    double mapY(double y) => (((y - minY) / ySpan) * size.y).clamp(0.0, size.y);

    canvas.saveContext();
    canvas.setStrokeColor(color);
    canvas.setLineWidth(strokeWidth);
    canvas.moveTo(mapX(pts.first.x), mapY(pts.first.y));
    for (int i = 1; i < pts.length; i++) {
      canvas.lineTo(mapX(pts[i].x), mapY(pts[i].y));
    }
    canvas.strokePath();
    canvas.restoreContext();
  }

  static void _paintGgCircle(
    PdfGraphics canvas,
    PdfPoint size,
    List<_XyPt> pts,
    double radiusG,
    PdfColor gridCol,
    PdfColor surfaceBg,
    PdfColor dangerCol,
    PdfColor successCol,
    PdfColor warningCol,
    PdfColor primaryCol,
  ) {
    final cx = size.x / 2;
    final cy = size.y / 2;
    final rPx = math.min(size.x, size.y) * 0.44;
    final scale = rPx / math.max(0.5, radiusG);

    // Subtle range rings
    canvas.saveContext();
    canvas.setStrokeColor(gridCol);
    canvas.setLineWidth(0.7);
    canvas.drawEllipse(cx, cy, rPx * 0.5, rPx * 0.5);
    canvas.strokePath();
    canvas.moveTo(cx - rPx, cy);
    canvas.lineTo(cx + rPx, cy);
    canvas.moveTo(cx, cy - rPx);
    canvas.lineTo(cx, cy + rPx);
    canvas.strokePath();
    canvas.restoreContext();

    // Dashed outer friction limit circle
    canvas.saveContext();
    canvas.setStrokeColor(dangerCol);
    canvas.setLineWidth(1.1);
    canvas.setLineDashPattern([4, 4]);
    canvas.drawEllipse(cx, cy, rPx, rPx);
    canvas.strokePath();
    canvas.restoreContext();

    // Scatter points colored by driving regime (pre-blended over surfaceBg)
    for (final p in pts) {
      PdfColor c = primaryCol;
      if (p.y < -0.15) {
        c = dangerCol;
      } else if (p.y > 0.15) {
        c = successCol;
      } else if (p.x.abs() > 0.15) {
        c = warningCol;
      }
      final px = (cx + p.x * scale).clamp(4.0, size.x - 4.0);
      final py = (cy + p.y * scale).clamp(4.0, size.y - 4.0);
      canvas.saveContext();
      canvas.setFillColor(_blendOver(c, surfaceBg, 0.78));
      canvas.drawEllipse(px, py, 1.8, 1.8);
      canvas.fillPath();
      canvas.restoreContext();
    }
  }

  static void _paintGpsTrack(
    PdfGraphics canvas,
    PdfPoint size,
    List<_XyPt> gpsPts,
    List<double> speeds,
    double maxSpd,
    PdfColor borderCol,
    PdfColor lowCol,
    PdfColor midCol,
    PdfColor highCol,
  ) {
    if (gpsPts.length < 2) return;
    double minX = double.infinity;
    double maxX = double.negativeInfinity;
    double minY = double.infinity;
    double maxY = double.negativeInfinity;
    for (final p in gpsPts) {
      if (p.x < minX) minX = p.x;
      if (p.x > maxX) maxX = p.x;
      if (p.y < minY) minY = p.y;
      if (p.y > maxY) maxY = p.y;
    }
    final spanX = math.max(1e-7, maxX - minX);
    final spanY = math.max(1e-7, maxY - minY);
    final pad = 12.0;
    final drawW = math.max(10.0, size.x - pad * 2);
    final drawH = math.max(10.0, size.y - pad * 2);
    final s = math.min(drawW / spanX, drawH / spanY);
    final offX = (size.x - spanX * s) * 0.5;
    final offY = (size.y - spanY * s) * 0.5;

    final step = math.max(1, (gpsPts.length / 450).floor());
    for (int i = step; i < gpsPts.length; i += step) {
      final p0 = gpsPts[i - step];
      final p1 = gpsPts[i];
      final spd = i < speeds.length ? speeds[i] : 0.0;
      final t = maxSpd > 0 ? (spd / maxSpd).clamp(0.0, 1.0) : 0.0;
      final segCol = t < 0.4 ? lowCol : (t < 0.75 ? midCol : highCol);

      canvas.saveContext();
      canvas.setStrokeColor(segCol);
      canvas.setLineWidth(2.0);
      canvas.moveTo(offX + (p0.x - minX) * s, offY + (p0.y - minY) * s);
      canvas.lineTo(offX + (p1.x - minX) * s, offY + (p1.y - minY) * s);
      canvas.strokePath();
      canvas.restoreContext();
    }

    // Start marker
    final st = gpsPts.first;
    canvas.saveContext();
    canvas.setFillColor(midCol);
    canvas.drawEllipse(offX + (st.x - minX) * s, offY + (st.y - minY) * s, 3.5, 3.5);
    canvas.fillPath();
    canvas.restoreContext();
  }

  static List<_XyPt> _lttbDownsample(List<_XyPt> data, int targetCount) {
    if (data.length <= targetCount || targetCount < 3) return data;
    final result = <_XyPt>[data.first];
    final bucketSize = (data.length - 2) / (targetCount - 2);
    int a = 0;

    for (int i = 1; i < targetCount - 1; i++) {
      final bucketStart = ((i - 1) * bucketSize).floor() + 1;
      final bucketEnd =
          math.min(data.length - 1, (i * bucketSize).floor() + 1);
      final nextStart = bucketEnd;
      final nextEnd =
          math.min(data.length - 1, ((i + 1) * bucketSize).floor() + 1);

      double avgX = 0;
      double avgY = 0;
      int cnt = 0;
      for (int j = nextStart; j < nextEnd && j < data.length; j++) {
        avgX += data[j].x;
        avgY += data[j].y;
        cnt++;
      }
      if (cnt > 0) {
        avgX /= cnt;
        avgY /= cnt;
      }

      double maxArea = -1;
      int maxIdx = bucketStart;
      for (int j = bucketStart; j < bucketEnd && j < data.length; j++) {
        final area = ((data[a].x - avgX) * (data[j].y - data[a].y) -
                (data[a].x - data[j].x) * (avgY - data[a].y))
            .abs();
        if (area > maxArea) {
          maxArea = area;
          maxIdx = j;
        }
      }
      result.add(data[maxIdx]);
      a = maxIdx;
    }
    result.add(data.last);
    return result;
  }

  static pw.Widget _tHeader(
    String text,
    PdfColor color, {
    bool alignLeft = false,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      child: pw.Text(
        text,
        textAlign: alignLeft ? pw.TextAlign.left : pw.TextAlign.right,
        style: pw.TextStyle(
          color: color,
          fontSize: 8,
          fontWeight: pw.FontWeight.bold,
          letterSpacing: 0.4,
        ),
      ),
    );
  }

  static pw.TableRow _buildStatsRow(
    _ChannelSummary c,
    PdfColor bg,
    PdfColor textPrimary,
    PdfColor textSecondary,
    PdfColor textMuted,
    PdfColor activeCol,
  ) {
    final active = c.hasVariation;
    return pw.TableRow(
      decoration: pw.BoxDecoration(color: bg),
      children: [
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: pw.Row(
            children: [
              pw.Container(
                width: 5,
                height: 5,
                decoration: pw.BoxDecoration(
                  color: c.color,
                  shape: pw.BoxShape.circle,
                ),
              ),
              pw.SizedBox(width: 5),
              pw.Expanded(
                child: pw.Text(
                  c.def.displayName,
                  style: pw.TextStyle(
                    color: active ? textPrimary : textMuted,
                    fontSize: 8,
                  ),
                ),
              ),
            ],
          ),
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: pw.Text(
            c.def.group,
            style: pw.TextStyle(color: textMuted, fontSize: 7),
          ),
        ),
        _numCell(c.min.toStringAsFixed(2), textSecondary),
        _numCell(c.avg.toStringAsFixed(2), textSecondary),
        _numCell(c.max.toStringAsFixed(2), textPrimary),
        _numCell(c.stdDev.toStringAsFixed(2), textMuted),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: pw.Text(
            c.unit,
            textAlign: pw.TextAlign.right,
            style: pw.TextStyle(color: textMuted, fontSize: 7.5),
          ),
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: pw.Text(
            active ? 'ACTIVE' : 'FLAT',
            textAlign: pw.TextAlign.right,
            style: pw.TextStyle(
              color: active ? activeCol : textMuted,
              fontSize: 7,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }

  static pw.Widget _numCell(String val, PdfColor color) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: pw.Text(
        val,
        textAlign: pw.TextAlign.right,
        style: pw.TextStyle(
          color: color,
          fontSize: 7.8,
          font: pw.Font.courier(),
        ),
      ),
    );
  }

  static pw.Widget _alertSummaryPill(
    String label,
    int count,
    PdfColor color,
    PdfColor panelBg,
  ) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: pw.BoxDecoration(
        color: panelBg,
        borderRadius: pw.BorderRadius.circular(6),
        border: pw.Border.all(color: color),
      ),
      child: pw.Text(
        '$label: $count',
        style: pw.TextStyle(
          color: color,
          fontSize: 8.5,
          fontWeight: pw.FontWeight.bold,
          font: pw.Font.courier(),
        ),
      ),
    );
  }

  static pw.TableRow _buildAlertRow(
    Map<String, dynamic> a,
    PdfColor bg,
    PdfColor textPrimary,
    PdfColor textSecondary,
    PdfColor primaryCol,
    PdfColor warnCol,
    PdfColor dangerCol,
  ) {
    final sev = (a['severity'] ?? 'info').toString().toUpperCase();
    final sevCol = sev == 'DANGER'
        ? dangerCol
        : (sev == 'WARNING' ? warnCol : primaryCol);
    final rawCh = a['channel']?.toString() ?? '';
    final chName = ParameterRegistry().getParameter(rawCh).displayName;
    final val = (a['value'] is num) ? (a['value'] as num).toDouble() : 0.0;
    final t = (a['time'] is num) ? (a['time'] as num).toDouble() / 1000.0 : 0.0;

    return pw.TableRow(
      decoration: pw.BoxDecoration(color: bg),
      children: [
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: pw.Text(
            t.toStringAsFixed(2),
            style: pw.TextStyle(
                color: textSecondary, fontSize: 8, font: pw.Font.courier()),
          ),
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: pw.Text(chName,
              style: pw.TextStyle(color: textPrimary, fontSize: 8)),
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: pw.Text(a['event']?.toString() ?? '',
              style: pw.TextStyle(color: textSecondary, fontSize: 8)),
        ),
        _numCell(val.toStringAsFixed(2), textPrimary),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: pw.Text(
            sev,
            textAlign: pw.TextAlign.right,
            style: pw.TextStyle(
              color: sevCol,
              fontSize: 7.5,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }

  static String? _findChannelKey(
    List<String> channels,
    List<String> candidates,
  ) {
    for (final cand in candidates) {
      for (final ch in channels) {
        if (ch.toLowerCase() == cand) return ch;
      }
    }
    return null;
  }

  static String _resolveUnit(String channel, ParameterDefinition def) {
    if (def.unit.isNotEmpty) {
      return def.unit.replaceAll('°', 'deg').trim();
    }
    final lower = channel.toLowerCase();
    if (lower.endsWith('_v') || lower.contains('volt')) return 'V';
    if (lower.contains('tps') || lower.contains('throttle') || lower.contains('bias')) {
      return '%';
    }
    if (lower.contains('bar')) return 'bar';
    if (lower.contains('kpa')) return 'kPa';
    if (lower.contains('dps') || lower.contains('rate') && lower.contains('gyro')) {
      return 'deg/s';
    }
    if (lower.contains('_deg') || lower.contains('angle')) return 'deg';
    if (lower.contains('accel') || lower.endsWith('_g')) return 'g';
    if (lower.contains('temp')) return 'degC';
    if (lower.contains('kph') || lower.contains('kmh') || lower.contains('speed')) {
      return 'km/h';
    }
    if (lower.contains('hz')) return 'Hz';
    if (lower.contains('rpm')) return 'rpm';
    if (lower.contains('mm') || lower.contains('ride')) return 'mm';
    return '';
  }
}
