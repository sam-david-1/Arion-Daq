import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/pit_sync_models.dart';
import '../services/pit_sync_csv_parser.dart';
import '../services/pit_sync_platform_service.dart';
import '../state/daq_provider.dart';
import '../theme/racing_theme.dart';

class PitSyncSessionView extends StatefulWidget {
  final LocalSessionBundle session;
  final PitSyncPlatformService platform;

  const PitSyncSessionView({
    super.key,
    required this.session,
    required this.platform,
  });

  @override
  State<PitSyncSessionView> createState() => _PitSyncSessionViewState();
}

class _PitSyncSessionViewState extends State<PitSyncSessionView> {
  bool _loading = true;
  String? _loadError;
  ParsedSessionLog? _parsedLog;
  ParsedSessionEvents? _parsedEvents;
  int? _selectedLap;
  int? _bestLapNumber;
  bool _mapShowChosenLapOnly = true;

  @override
  void initState() {
    super.initState();
    _loadSessionFiles();
  }

  Future<void> _loadSessionFiles() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });

    try {
      ParsedSessionLog? log;
      ParsedSessionEvents? events;

      if (widget.session.eventsPath != null) {
        events = await PitSyncCsvParser.parseSessionEventsFile(widget.session.eventsPath!);
      }
      if (widget.session.dataPath != null) {
        log = await PitSyncCsvParser.parseSessionLogFile(widget.session.dataPath!);
      }

      int? bestLap = events?.bestLap?.lap;
      final availableLaps = _collectLaps(log, events);
      if (bestLap == null && availableLaps.isNotEmpty) {
        bestLap = _inferBestLapFromLog(log, availableLaps);
      }

      int? initialLap = bestLap ?? (availableLaps.isNotEmpty ? availableLaps.first : null);
      if (availableLaps.length > 1 && initialLap == bestLap) {
        initialLap = availableLaps.firstWhere((l) => l != bestLap, orElse: () => availableLaps.first);
      }

      if (!mounted) return;
      setState(() {
        _parsedLog = log;
        _parsedEvents = events;
        _bestLapNumber = bestLap;
        _selectedLap = initialLap;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = 'Failed to parse session files: $e';
        _loading = false;
      });
    }
  }

  List<int> _collectLaps(ParsedSessionLog? log, ParsedSessionEvents? events) {
    final set = <int>{};
    if (log != null) {
      set.addAll(log.availableLaps);
    }
    if (events != null) {
      for (final l in events.laps) {
        if (l.lap != null && l.lap! > 0) set.add(l.lap!);
      }
    }
    final list = set.toList()..sort();
    return list;
  }

  int? _inferBestLapFromLog(ParsedSessionLog? log, List<int> laps) {
    if (log == null || laps.isEmpty) return null;
    int? bestLap;
    double bestDuration = double.infinity;
    for (final lap in laps) {
      final rows = log.rowsForLap(lap);
      if (rows.length < 5) continue;
      final firstMs = rows.first.lapMs ?? rows.first.tMs;
      final lastMs = rows.last.lapMs ?? rows.last.tMs;
      if (firstMs != null && lastMs != null && lastMs > firstMs) {
        final dur = lastMs - firstMs;
        if (dur < bestDuration) {
          bestDuration = dur;
          bestLap = lap;
        }
      }
    }
    return bestLap;
  }

  Future<void> _exportRawCsv() async {
    final paths = <String>[
      if (widget.session.dataPath != null) widget.session.dataPath!,
      if (widget.session.eventsPath != null) widget.session.eventsPath!,
    ];
    try {
      final result = await widget.platform.exportOrShareRawFiles(
        filePaths: paths,
        subject: 'ARION DAQ ${widget.session.sessionId} (${widget.session.carDate})',
      );
      if (result != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(result), backgroundColor: RacingTheme.success),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export failed: $e'), backgroundColor: RacingTheme.danger),
        );
      }
    }
  }

  void _openInMainTelemetry() {
    final log = _parsedLog;
    if (log == null || log.rows.isEmpty) return;

    final converted = <Map<String, dynamic>>[];
    final startMs = log.rows.first.tMs ?? 0.0;
    for (final row in log.rows) {
      final tMs = (row.tMs ?? 0.0) - startMs;
      final item = <String, dynamic>{'Time_ms': tMs};
      row.values.forEach((key, val) {
        if (val != null) {
          item[key] = val;
        }
      });
      // Populate legacy aliases so existing Overview/Brakes/Dynamics screens light up too.
      if (row.tpsPct != null) item['TPS_Deg'] = row.tpsPct!;
      if (row.bpsFrontKpa != null) item['Brake_Bar'] = row.bpsFrontKpa! / 100.0;
      if (row.speedKmh != null) item['Wheel_Speed'] = row.speedKmh!;
      if (row.latDeg != null) item['LAT'] = row.latDeg!;
      if (row.lonDeg != null) item['LON'] = row.lonDeg!;
      if (row.axG != null) item['LongAccel_G'] = row.axG!;
      if (row.ayG != null) item['LatAccel_G'] = row.ayG!;
      converted.add(item);
    }

    final durationMs = (converted.last['Time_ms'] as double).round().clamp(0, 1 << 30);
    Provider.of<DaqProvider>(context, listen: false).loadLogData(
      converted,
      durationMs,
      filename: widget.session.dataEntry?.name ?? '${widget.session.sessionId}.CSV',
      filepath: widget.session.dataPath,
    );

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Loaded ${widget.session.sessionId} (${converted.length} rows) into Main Telemetry'),
        backgroundColor: RacingTheme.success,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final header = _parsedLog?.header;
    return Scaffold(
      backgroundColor: RacingTheme.background,
      appBar: AppBar(
        backgroundColor: RacingTheme.panel,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${widget.session.sessionId} • ${widget.session.carDate}',
              style: TextStyle(color: RacingTheme.primaryAccent, fontWeight: FontWeight.bold, fontSize: 16),
            ),
            if (header?.firmware != null || header?.sampleRateHz != null)
              Text(
                [
                  if (header?.firmware != null) header!.firmware!,
                  if (header?.sampleRateHz != null) '${header!.sampleRateHz!.toStringAsFixed(0)} Hz',
                  if (_parsedLog != null) '${_parsedLog!.rows.length} rows',
                ].join(' • '),
                style: TextStyle(color: RacingTheme.textMuted, fontSize: 11),
              ),
          ],
        ),
        actions: [
          if (_parsedLog != null && _parsedLog!.rows.isNotEmpty)
            TextButton.icon(
              onPressed: _openInMainTelemetry,
              icon: Icon(Icons.analytics_outlined, size: 18, color: RacingTheme.primaryAccent),
              label: Text('LOAD TELEMETRY', style: TextStyle(color: RacingTheme.primaryAccent, fontSize: 12)),
            ),
          IconButton(
            tooltip: 'Export / Share Raw CSV',
            onPressed: _exportRawCsv,
            icon: Icon(Icons.ios_share, color: RacingTheme.primaryAccent),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: RacingTheme.primaryAccent),
            const SizedBox(height: 12),
            Text('Parsing session logs...', style: TextStyle(color: RacingTheme.textSecondary)),
          ],
        ),
      );
    }

    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, color: RacingTheme.danger, size: 42),
              const SizedBox(height: 12),
              Text(_loadError!, style: TextStyle(color: RacingTheme.danger), textAlign: TextAlign.center),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _loadSessionFiles,
                icon: const Icon(Icons.refresh),
                label: const Text('RETRY'),
              ),
            ],
          ),
        ),
      );
    }

    final availableLaps = _collectLaps(_parsedLog, _parsedEvents);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_parsedLog?.ignoredTruncatedLastLine == true || _parsedEvents?.ignoredTruncatedLastLine == true)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: RacingTheme.warning.withValues(alpha: 0.12),
              border: Border.all(color: RacingTheme.warning.withValues(alpha: 0.5)),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: RacingTheme.warning, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Incomplete trailing CSV line detected (likely power-cut at shutdown) and ignored cleanly.',
                    style: TextStyle(color: RacingTheme.warning, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),

        if (availableLaps.isNotEmpty) _buildLapSelectorBar(availableLaps),
        const SizedBox(height: 12),

        if (_parsedLog != null) ...[
          _buildSpeedVsDistanceCard(),
          const SizedBox(height: 16),
          _buildTrackMapCard(),
          const SizedBox(height: 16),
          _buildThrottleBrakeTraceCard(),
          const SizedBox(height: 16),
        ],

        if (_parsedEvents != null) ...[
          _buildLapsSection(_parsedEvents!),
          const SizedBox(height: 16),
          _buildAccelSection(_parsedEvents!),
          const SizedBox(height: 16),
          _buildBrakeSection(_parsedEvents!),
          const SizedBox(height: 16),
          if (_parsedEvents!.notes.isNotEmpty) _buildNotesSection(_parsedEvents!),
        ],
      ],
    );
  }

  Widget _buildLapSelectorBar(List<int> laps) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: RacingTheme.panel,
        border: Border.all(color: RacingTheme.border),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('ACTIVE LAP:', style: TextStyle(color: RacingTheme.textMuted, fontSize: 12, fontWeight: FontWeight.bold)),
          ...laps.map((lap) {
            final isSelected = lap == _selectedLap;
            final isBest = lap == _bestLapNumber;
            return ChoiceChip(
              label: Text(isBest ? 'L$lap ★' : 'L$lap'),
              selected: isSelected,
              selectedColor: RacingTheme.primaryAccent,
              backgroundColor: RacingTheme.background,
              labelStyle: TextStyle(
                color: isSelected ? RacingTheme.primaryAccentText : (isBest ? RacingTheme.success : RacingTheme.textPrimary),
                fontWeight: FontWeight.bold,
                fontSize: 12,
              ),
              side: BorderSide(color: isBest ? RacingTheme.success : RacingTheme.border),
              onSelected: (_) => setState(() => _selectedLap = lap),
            );
          }),
          if (_bestLapNumber != null)
            Text(
              'Best Lap: L$_bestLapNumber (overlaid in green)',
              style: TextStyle(color: RacingTheme.success, fontSize: 12),
            ),
        ],
      ),
    );
  }

  Widget _buildSectionCard({required String title, Widget? trailing, required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: RacingTheme.cardDecoration(radius: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: RacingTheme.textPrimary,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          const Divider(height: 18),
          child,
        ],
      ),
    );
  }

  List<SessionDataRow> _rowsForLapDecimated(int? lapNumber) {
    final log = _parsedLog;
    if (log == null) return const [];
    final subset = lapNumber != null ? log.rowsForLap(lapNumber) : log.rows;
    return log.decimate(targetHz: 10.0, subset: subset.isNotEmpty ? subset : log.rows);
  }

  Widget _buildSpeedVsDistanceCard() {
    final chosenRows = _rowsForLapDecimated(_selectedLap);
    final bestRows = (_bestLapNumber != null && _bestLapNumber != _selectedLap)
        ? _rowsForLapDecimated(_bestLapNumber)
        : const <SessionDataRow>[];

    List<FlSpot> toSpeedSpots(List<SessionDataRow> rows) {
      final spots = <FlSpot>[];
      double fallbackX = 0;
      for (int i = 0; i < rows.length; i++) {
        final r = rows[i];
        final spd = r.speedKmh ?? r.gpsSpeedKmh;
        if (spd == null) continue;
        final x = r.lapDistM ?? r.lapMs ?? (r.tMs != null ? r.tMs! / 1000.0 : fallbackX++);
        spots.add(FlSpot(x, spd));
      }
      return spots;
    }

    final chosenSpots = toSpeedSpots(chosenRows);
    final bestSpots = toSpeedSpots(bestRows);
    final usingDist = chosenRows.any((r) => r.lapDistM != null);

    return _buildSectionCard(
      title: 'SPEED VS ${usingDist ? 'DISTANCE' : 'TIME'} (10 HZ DECIMATED)',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_selectedLap != null) _legendDot(RacingTheme.primaryAccent, 'Lap $_selectedLap'),
          if (bestSpots.isNotEmpty) ...[
            const SizedBox(width: 12),
            _legendDot(RacingTheme.success, 'Best L$_bestLapNumber'),
          ],
        ],
      ),
      child: SizedBox(
        height: 220,
        child: chosenSpots.isEmpty
            ? Center(child: Text('No speed samples available.', style: TextStyle(color: RacingTheme.textMuted)))
            : LineChart(
                LineChartData(
                  clipData: const FlClipData.all(),
                  lineBarsData: [
                    if (bestSpots.isNotEmpty)
                      LineChartBarData(
                        spots: bestSpots,
                        isCurved: true,
                        curveSmoothness: 0.18,
                        preventCurveOverShooting: true,
                        isStrokeCapRound: true,
                        color: RacingTheme.success.withValues(alpha: 0.85),
                        barWidth: 1.8,
                        dashArray: [5, 4],
                        dotData: const FlDotData(show: false),
                      ),
                    LineChartBarData(
                      spots: chosenSpots,
                      isCurved: true,
                      curveSmoothness: 0.18,
                      preventCurveOverShooting: true,
                      isStrokeCapRound: true,
                      color: RacingTheme.primaryAccent,
                      barWidth: 2.2,
                      dotData: const FlDotData(show: false),
                      belowBarData: BarAreaData(
                        show: true,
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            RacingTheme.primaryAccent.withValues(alpha: 0.2),
                            RacingTheme.primaryAccent.withValues(alpha: 0.0),
                          ],
                        ),
                      ),
                    ),
                  ],
                  gridData: FlGridData(
                    show: true,
                    getDrawingHorizontalLine: (_) => FlLine(color: RacingTheme.gridLine, strokeWidth: 1),
                    getDrawingVerticalLine: (_) => FlLine(color: RacingTheme.gridLine, strokeWidth: 1),
                  ),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 42,
                        getTitlesWidget: (v, _) => Text(
                          '${v.toInt()}',
                          style: TextStyle(color: RacingTheme.textMuted, fontSize: 10),
                        ),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 24,
                        getTitlesWidget: (v, _) => Text(
                          usingDist ? '${v.toInt()}m' : '${v.toStringAsFixed(0)}s',
                          style: TextStyle(color: RacingTheme.textMuted, fontSize: 10),
                        ),
                      ),
                    ),
                  ),
                  lineTouchData: LineTouchData(
                    touchTooltipData: LineTouchTooltipData(
                      getTooltipColor: (_) => RacingTheme.background,
                      getTooltipItems: (spots) => spots
                          .map((s) => LineTooltipItem(
                                '${s.y.toStringAsFixed(1)} km/h @ ${s.x.toStringAsFixed(0)}${usingDist ? 'm' : 's'}',
                                TextStyle(color: s.bar.color ?? Colors.white, fontSize: 11, fontFamily: 'JetBrains Mono'),
                              ))
                          .toList(),
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildTrackMapCard() {
    final log = _parsedLog;
    final sourceRows = _mapShowChosenLapOnly && _selectedLap != null
        ? _rowsForLapDecimated(_selectedLap)
        : (log?.decimate(targetHz: 10.0) ?? const <SessionDataRow>[]);

    final points = <_TrackPoint>[];
    for (final r in sourceRows) {
      final lat = r.latDeg;
      final lon = r.lonDeg;
      if (lat == null || lon == null) continue;
      if (lat.abs() < 0.0001 && lon.abs() < 0.0001) continue;
      final spd = r.speedKmh ?? r.gpsSpeedKmh ?? 0.0;
      points.add(_TrackPoint(lat: lat, lon: lon, speedKmh: spd));
    }

    double minSpd = 0;
    double maxSpd = 100;
    if (points.isNotEmpty) {
      minSpd = points.map((p) => p.speedKmh).reduce(math.min);
      maxSpd = points.map((p) => p.speedKmh).reduce(math.max);
      if (maxSpd <= minSpd) maxSpd = minSpd + 1.0;
    }

    return _buildSectionCard(
      title: 'TRACK MAP (LAT / LON COLOURED BY SPEED)',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_mapShowChosenLapOnly ? 'Active Lap' : 'All Laps', style: TextStyle(color: RacingTheme.textMuted, fontSize: 11)),
          Switch(
            value: _mapShowChosenLapOnly,
            activeThumbColor: RacingTheme.primaryAccent,
            onChanged: (v) => setState(() => _mapShowChosenLapOnly = v),
          ),
        ],
      ),
      child: points.length < 2
          ? SizedBox(
              height: 140,
              child: Center(
                child: Text(
                  'No valid GPS coordinates (lat_deg / lon_deg) in this lap.',
                  style: TextStyle(color: RacingTheme.textMuted),
                ),
              ),
            )
          : Column(
              children: [
                SizedBox(
                  height: 240,
                  width: double.infinity,
                  child: Container(
                    decoration: BoxDecoration(
                      color: RacingTheme.background,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    padding: const EdgeInsets.all(12),
                    child: CustomPaint(
                      painter: _TrackMapPainter(
                        points: points,
                        minSpeed: minSpd,
                        maxSpeed: maxSpd,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text('${minSpd.toStringAsFixed(0)} km/h', style: TextStyle(color: Colors.lightBlueAccent, fontSize: 11)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Container(
                        height: 8,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(4),
                          gradient: const LinearGradient(
                            colors: [
                              Color(0xFF38BDF8),
                              Color(0xFF10B981),
                              Color(0xFFF59E0B),
                              Color(0xFFEF4444),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text('${maxSpd.toStringAsFixed(0)} km/h', style: TextStyle(color: RacingTheme.danger, fontSize: 11)),
                  ],
                ),
              ],
            ),
    );
  }

  Widget _buildThrottleBrakeTraceCard() {
    final rows = _rowsForLapDecimated(_selectedLap);
    final tpsSpots = <FlSpot>[];
    final brakeFrontSpots = <FlSpot>[];
    final brakeRearSpots = <FlSpot>[];

    double maxBrakeKpa = 0;
    for (final r in rows) {
      if (r.bpsFrontKpa != null && r.bpsFrontKpa! > maxBrakeKpa) maxBrakeKpa = r.bpsFrontKpa!;
      if (r.bpsRearKpa != null && r.bpsRearKpa! > maxBrakeKpa) maxBrakeKpa = r.bpsRearKpa!;
    }
    final brakeScale = maxBrakeKpa > 100.0 ? (100.0 / maxBrakeKpa) : 1.0;

    final usingDist = rows.any((r) => r.lapDistM != null);
    for (int i = 0; i < rows.length; i++) {
      final r = rows[i];
      final x = r.lapDistM ?? r.lapMs ?? (r.tMs != null ? r.tMs! / 1000.0 : i.toDouble());
      if (r.tpsPct != null) tpsSpots.add(FlSpot(x, r.tpsPct!.clamp(0.0, 100.0)));
      if (r.bpsFrontKpa != null) brakeFrontSpots.add(FlSpot(x, (r.bpsFrontKpa! * brakeScale).clamp(0.0, 100.0)));
      if (r.bpsRearKpa != null) brakeRearSpots.add(FlSpot(x, (r.bpsRearKpa! * brakeScale).clamp(0.0, 100.0)));
    }

    return _buildSectionCard(
      title: 'THROTTLE & BRAKE TRACE (10 HZ DECIMATED)',
      trailing: Wrap(
        spacing: 12,
        children: [
          _legendDot(RacingTheme.success, 'TPS %'),
          _legendDot(RacingTheme.danger, 'Brake F (${maxBrakeKpa.toStringAsFixed(0)} kPa max)'),
          if (brakeRearSpots.isNotEmpty) _legendDot(RacingTheme.warning, 'Brake R'),
        ],
      ),
      child: SizedBox(
        height: 200,
        child: (tpsSpots.isEmpty && brakeFrontSpots.isEmpty)
            ? Center(child: Text('No throttle or brake samples available.', style: TextStyle(color: RacingTheme.textMuted)))
            : LineChart(
                LineChartData(
                  minY: 0,
                  maxY: 105,
                  clipData: const FlClipData.all(),
                  lineBarsData: [
                    if (tpsSpots.isNotEmpty)
                      LineChartBarData(
                        spots: tpsSpots,
                        color: RacingTheme.success,
                        barWidth: 2,
                        isCurved: true,
                        curveSmoothness: 0.18,
                        preventCurveOverShooting: true,
                        isStrokeCapRound: true,
                        dotData: const FlDotData(show: false),
                        belowBarData: BarAreaData(
                          show: true,
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [RacingTheme.success.withValues(alpha: 0.18), RacingTheme.success.withValues(alpha: 0.0)],
                          ),
                        ),
                      ),
                    if (brakeFrontSpots.isNotEmpty)
                      LineChartBarData(
                        spots: brakeFrontSpots,
                        color: RacingTheme.danger,
                        barWidth: 2,
                        isCurved: true,
                        curveSmoothness: 0.18,
                        preventCurveOverShooting: true,
                        isStrokeCapRound: true,
                        dotData: const FlDotData(show: false),
                        belowBarData: BarAreaData(
                          show: true,
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [RacingTheme.danger.withValues(alpha: 0.16), RacingTheme.danger.withValues(alpha: 0.0)],
                          ),
                        ),
                      ),
                    if (brakeRearSpots.isNotEmpty)
                      LineChartBarData(
                        spots: brakeRearSpots,
                        color: RacingTheme.warning,
                        barWidth: 1.5,
                        dashArray: [4, 4],
                        isCurved: true,
                        curveSmoothness: 0.18,
                        preventCurveOverShooting: true,
                        isStrokeCapRound: true,
                        dotData: const FlDotData(show: false),
                      ),
                  ],
                  gridData: FlGridData(
                    show: true,
                    getDrawingHorizontalLine: (_) => FlLine(color: RacingTheme.gridLine, strokeWidth: 1),
                    getDrawingVerticalLine: (_) => FlLine(color: RacingTheme.gridLine, strokeWidth: 1),
                  ),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 38,
                        interval: 25,
                        getTitlesWidget: (v, _) => Text('${v.toInt()}%', style: TextStyle(color: RacingTheme.textMuted, fontSize: 10)),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 22,
                        getTitlesWidget: (v, _) => Text(
                          usingDist ? '${v.toInt()}m' : '${v.toStringAsFixed(0)}s',
                          style: TextStyle(color: RacingTheme.textMuted, fontSize: 10),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildLapsSection(ParsedSessionEvents events) {
    return _buildSectionCard(
      title: 'LAPS (${events.laps.length})',
      child: events.laps.isEmpty
          ? Text('No LAP rows in events file.', style: TextStyle(color: RacingTheme.textMuted))
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingTextStyle: TextStyle(color: RacingTheme.textMuted, fontSize: 11, fontWeight: FontWeight.bold),
                dataTextStyle: TextStyle(color: RacingTheme.textPrimary, fontSize: 12, fontFamily: 'JetBrains Mono'),
                columnSpacing: 16,
                columns: const [
                  DataColumn(label: Text('LAP')),
                  DataColumn(label: Text('TIME')),
                  DataColumn(label: Text('STATUS')),
                  DataColumn(label: Text('S1')),
                  DataColumn(label: Text('S2')),
                  DataColumn(label: Text('S3')),
                  DataColumn(label: Text('S4')),
                  DataColumn(label: Text('S5')),
                  DataColumn(label: Text('S6')),
                  DataColumn(label: Text('VMAX')),
                  DataColumn(label: Text('THR%')),
                  DataColumn(label: Text('BRK%')),
                ],
                rows: events.laps.map((l) {
                  final isSelected = l.lap != null && l.lap == _selectedLap;
                  String sec(int idx) {
                    if (idx >= l.sectors.length || l.sectors[idx] == null) return '-';
                    return l.sectors[idx]!.toStringAsFixed(2);
                  }
                  return DataRow(
                    selected: isSelected,
                    onSelectChanged: l.lap != null ? (_) => setState(() => _selectedLap = l.lap) : null,
                    color: WidgetStateProperty.resolveWith((states) {
                      if (l.best) return RacingTheme.success.withValues(alpha: 0.14);
                      if (isSelected) return RacingTheme.primaryAccent.withValues(alpha: 0.12);
                      return null;
                    }),
                    cells: [
                      DataCell(Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('${l.lap ?? '-'}'),
                          if (l.best) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                              decoration: BoxDecoration(
                                color: RacingTheme.success,
                                borderRadius: BorderRadius.circular(3),
                              ),
                              child: Text('BEST', style: TextStyle(color: RacingTheme.primaryAccentText, fontSize: 9, fontWeight: FontWeight.bold)),
                            ),
                          ],
                        ],
                      )),
                      DataCell(Text(_formatLapTime(l.lapS))),
                      DataCell(Text(
                        l.valid ? 'VALID' : 'INVALID',
                        style: TextStyle(color: l.valid ? RacingTheme.success : RacingTheme.warning, fontSize: 11),
                      )),
                      DataCell(Text(sec(0))),
                      DataCell(Text(sec(1))),
                      DataCell(Text(sec(2))),
                      DataCell(Text(sec(3))),
                      DataCell(Text(sec(4))),
                      DataCell(Text(sec(5))),
                      DataCell(Text(l.vmaxKmh != null ? l.vmaxKmh!.toStringAsFixed(1) : '-')),
                      DataCell(Text(l.fullThrottlePct != null ? l.fullThrottlePct!.toStringAsFixed(0) : '-')),
                      DataCell(Text(l.brakingPct != null ? l.brakingPct!.toStringAsFixed(0) : '-')),
                    ],
                  );
                }).toList(),
              ),
            ),
    );
  }

  Widget _buildAccelSection(ParsedSessionEvents events) {
    return _buildSectionCard(
      title: 'ACCELERATION RUNS (0-40 / 0-60 / 0-100)',
      child: events.accelRuns.isEmpty
          ? Text('No ACCEL runs recorded.', style: TextStyle(color: RacingTheme.textMuted))
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingTextStyle: TextStyle(color: RacingTheme.textMuted, fontSize: 11, fontWeight: FontWeight.bold),
                dataTextStyle: TextStyle(color: RacingTheme.textPrimary, fontSize: 12, fontFamily: 'JetBrains Mono'),
                columnSpacing: 20,
                columns: const [
                  DataColumn(label: Text('RUN')),
                  DataColumn(label: Text('0-40')),
                  DataColumn(label: Text('0-60')),
                  DataColumn(label: Text('0-100')),
                  DataColumn(label: Text('0-75m')),
                  DataColumn(label: Text('V@75m')),
                ],
                rows: events.accelRuns
                    .map((a) => DataRow(cells: [
                          DataCell(Text('${a.run ?? '-'}')),
                          DataCell(Text(_fmtSec(a.t040S))),
                          DataCell(Text(_fmtSec(a.t060S))),
                          DataCell(Text(_fmtSec(a.t0100S))),
                          DataCell(Text(_fmtSec(a.t075mS))),
                          DataCell(Text(a.v75mKmh != null ? '${a.v75mKmh!.toStringAsFixed(1)} km/h' : '-')),
                        ]))
                    .toList(),
              ),
            ),
    );
  }

  Widget _buildBrakeSection(ParsedSessionEvents events) {
    return _buildSectionCard(
      title: 'BRAKING STOPS (${events.brakeStops.length})',
      child: events.brakeStops.isEmpty
          ? Text('No BRAKE stops recorded.', style: TextStyle(color: RacingTheme.textMuted))
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingTextStyle: TextStyle(color: RacingTheme.textMuted, fontSize: 11, fontWeight: FontWeight.bold),
                dataTextStyle: TextStyle(color: RacingTheme.textPrimary, fontSize: 12, fontFamily: 'JetBrains Mono'),
                columnSpacing: 16,
                columns: const [
                  DataColumn(label: Text('STOP')),
                  DataColumn(label: Text('V START -> END')),
                  DataColumn(label: Text('DIST')),
                  DataColumn(label: Text('TIME')),
                  DataColumn(label: Text('PEAK G')),
                  DataColumn(label: Text('MEAN G')),
                  DataColumn(label: Text('F / R kPa')),
                  DataColumn(label: Text('100-0m')),
                  DataColumn(label: Text('60-0m')),
                ],
                rows: events.brakeStops
                    .map((b) => DataRow(cells: [
                          DataCell(Text('${b.stop ?? '-'}')),
                          DataCell(Text(
                            '${b.vStartKmh?.toStringAsFixed(0) ?? '-'} -> ${b.vEndKmh?.toStringAsFixed(0) ?? '-'} km/h',
                          )),
                          DataCell(Text(b.distM != null ? '${b.distM!.toStringAsFixed(1)} m' : '-')),
                          DataCell(Text(_fmtSec(b.timeS))),
                          DataCell(Text(b.peakDecelG != null ? '${b.peakDecelG!.toStringAsFixed(2)} g' : '-')),
                          DataCell(Text(b.meanDecelG != null ? '${b.meanDecelG!.toStringAsFixed(2)} g' : '-')),
                          DataCell(Text('${b.peakFrontKpa?.toStringAsFixed(0) ?? '-'} / ${b.peakRearKpa?.toStringAsFixed(0) ?? '-'}')),
                          DataCell(Text(b.dist100To0M != null ? '${b.dist100To0M!.toStringAsFixed(1)} m' : '-')),
                          DataCell(Text(b.dist60To0M != null ? '${b.dist60To0M!.toStringAsFixed(1)} m' : '-')),
                        ]))
                    .toList(),
              ),
            ),
    );
  }

  Widget _buildNotesSection(ParsedSessionEvents events) {
    return _buildSectionCard(
      title: 'EVENT NOTES (${events.notes.length})',
      child: Column(
        children: events.notes
            .map((n) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: RacingTheme.background,
                          border: Border.all(color: RacingTheme.border),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          n.tMs != null ? '${(n.tMs! / 1000.0).toStringAsFixed(1)}s' : '--',
                          style: TextStyle(color: RacingTheme.primaryAccent, fontSize: 11, fontFamily: 'JetBrains Mono'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(n.text, style: TextStyle(color: RacingTheme.textPrimary, fontSize: 13)),
                      ),
                    ],
                  ),
                ))
            .toList(),
      ),
    );
  }

  Widget _legendDot(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 5),
        Text(label, style: TextStyle(color: RacingTheme.textSecondary, fontSize: 11)),
      ],
    );
  }

  static String _formatLapTime(double? seconds) {
    if (seconds == null) return '-';
    final mins = (seconds ~/ 60);
    final rem = seconds - (mins * 60);
    if (mins > 0) {
      return '$mins:${rem.toStringAsFixed(3).padLeft(6, '0')}';
    }
    return '${rem.toStringAsFixed(3)}s';
  }

  static String _fmtSec(double? seconds) => seconds != null ? '${seconds.toStringAsFixed(2)}s' : '-';
}

class _TrackPoint {
  final double lat;
  final double lon;
  final double speedKmh;
  const _TrackPoint({required this.lat, required this.lon, required this.speedKmh});
}

class _TrackMapPainter extends CustomPainter {
  final List<_TrackPoint> points;
  final double minSpeed;
  final double maxSpeed;

  _TrackMapPainter({
    required this.points,
    required this.minSpeed,
    required this.maxSpeed,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;

    final avgLat = points.map((p) => p.lat).reduce((a, b) => a + b) / points.length;
    final cosLat = math.cos(avgLat * math.pi / 180.0).abs().clamp(0.1, 1.0);

    double minX = double.infinity;
    double maxX = double.negativeInfinity;
    double minY = double.infinity;
    double maxY = double.negativeInfinity;

    final projected = <Offset>[];
    for (final p in points) {
      final x = p.lon * cosLat;
      final y = p.lat;
      if (x < minX) minX = x;
      if (x > maxX) maxX = x;
      if (y < minY) minY = y;
      if (y > maxY) maxY = y;
      projected.add(Offset(x, y));
    }

    final spanX = math.max(maxX - minX, 1e-6);
    final spanY = math.max(maxY - minY, 1e-6);
    final scale = math.min(size.width / spanX, size.height / spanY) * 0.92;
    final offsetX = (size.width - spanX * scale) / 2.0;
    final offsetY = (size.height - spanY * scale) / 2.0;

    Offset toCanvas(Offset p) {
      return Offset(
        offsetX + (p.dx - minX) * scale,
        size.height - (offsetY + (p.dy - minY) * scale),
      );
    }

    final paint = Paint()
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    for (int i = 0; i < points.length - 1; i++) {
      final t = ((points[i].speedKmh - minSpeed) / (maxSpeed - minSpeed)).clamp(0.0, 1.0);
      paint.color = _speedColor(t);
      canvas.drawLine(toCanvas(projected[i]), toCanvas(projected[i + 1]), paint);
    }

    // Start marker
    final startPos = toCanvas(projected.first);
    canvas.drawCircle(startPos, 6, Paint()..color = Colors.white);
    canvas.drawCircle(startPos, 4, Paint()..color = RacingTheme.success);
  }

  static Color _speedColor(double t) {
    if (t < 0.33) {
      return Color.lerp(const Color(0xFF38BDF8), const Color(0xFF10B981), t / 0.33)!;
    } else if (t < 0.66) {
      return Color.lerp(const Color(0xFF10B981), const Color(0xFFF59E0B), (t - 0.33) / 0.33)!;
    } else {
      return Color.lerp(const Color(0xFFF59E0B), const Color(0xFFEF4444), (t - 0.66) / 0.34)!;
    }
  }

  @override
  bool shouldRepaint(covariant _TrackMapPainter oldDelegate) {
    return oldDelegate.points != points || oldDelegate.minSpeed != minSpeed || oldDelegate.maxSpeed != maxSpeed;
  }
}
