import 'dart:io';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/parameter_registry.dart';
import '../services/settings_service.dart';
import '../state/daq_provider.dart';
import '../theme/racing_theme.dart';
import '../widgets/channel_selector_list.dart';
import '../widgets/zoomable_chart.dart';

class OverviewTab extends StatefulWidget {
  const OverviewTab({super.key});

  @override
  State<OverviewTab> createState() => _OverviewTabState();
}

class _OverviewTabState extends State<OverviewTab> {
  List<String> _selectedChannels = [];
  String _lastLoadedFile = '';
  final ScrollController _chartsScrollController = ScrollController();

  @override
  void dispose() {
    _chartsScrollController.dispose();
    super.dispose();
  }

  void _syncChannels(DaqProvider provider) {
    if (provider.availableChannels.isEmpty) return;
    if (_lastLoadedFile == provider.loadedFileName && _selectedChannels.isNotEmpty) return;
    _lastLoadedFile = provider.loadedFileName;

    final saved = SettingsService().getSelectedChannels('overview');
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
      SettingsService().setSelectedChannels('overview', _selectedChannels);
    });
  }

  void _selectAll(List<String> available) => setState(() {
        _selectedChannels = List.from(available);
        SettingsService().setSelectedChannels('overview', _selectedChannels);
      });
  void _selectNone() => setState(() {
        _selectedChannels.clear();
        SettingsService().setSelectedChannels('overview', _selectedChannels);
      });
  void _selectRaw(List<String> available) => setState(() {
        _selectedChannels = available.where((c) => !ParameterRegistry().getParameter(c).isDerived).toList();
        SettingsService().setSelectedChannels('overview', _selectedChannels);
      });
  void _selectDerived(List<String> available) => setState(() {
        _selectedChannels = available.where((c) => ParameterRegistry().getParameter(c).isDerived).toList();
        SettingsService().setSelectedChannels('overview', _selectedChannels);
      });

  static String _formatChannelTitle(ParameterDefinition def) {
    if (def.unit.isEmpty) return def.displayName;
    if (def.displayName.contains('(${def.unit})') || def.displayName.contains(def.unit)) {
      return def.displayName;
    }
    return '${def.displayName} (${def.unit})';
  }

  Widget _buildMetricCard(
    BuildContext context,
    String label,
    String value,
    String unit,
    Color color, {
    List<FlSpot>? sparklineSpots,
  }) {
    final numericVal = double.tryParse(value);
    final decimals = value.contains('.') ? value.split('.').last.length : 0;

    return Expanded(
      child: _AnimatedKpiTile(
        label: label,
        valueText: value,
        numericValue: numericVal,
        decimals: decimals,
        unit: unit,
        color: color,
        sparklineSpots: sparklineSpots,
      ),
    );
  }

  Widget _buildChart(
    DaqProvider provider,
    String channel,
    double minX,
    double maxX,
  ) {
    final def = ParameterRegistry().getParameter(channel);
    final Color color = RacingTheme.channelColor(channel);
    final allSpots = provider.downsampledSpots[channel] ?? const <FlSpot>[];

    if (allSpots.isEmpty) {
      return Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: RacingTheme.cardDecoration(radius: 12),
        child: Center(
          child: Text('${def.displayName} — Data not available', style: RacingTheme.chartTitleStyle),
        ),
      );
    }

    final stats = provider.channelStats[channel];
    final String? statsText = stats != null
        ? 'MIN ${stats['min']!.toStringAsFixed(1)}  ·  AVG ${stats['avg']?.toStringAsFixed(1) ?? '-'}  ·  MAX ${stats['max']!.toStringAsFixed(1)}'
        : null;

    final bool isSmoothed = SettingsService().enableTelemetrySmoothing;
    final double lineWidth = SettingsService().chartLineThickness.clamp(1.0, 2.8);
    final bool allowDots = SettingsService().showDataPoints;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ZoomableChart(
        originalMinX: minX,
        originalMaxX: maxX,
        channelName: _formatChannelTitle(def),
        accentColor: color,
        statsText: statsText,
        isSmoothed: isSmoothed,
        sampleRateHz: provider.sampleRate,
        builder: (context, currentMinX, currentMaxX) {
          final windowSpots = provider.getWindowSpots(channel, currentMinX, currentMaxX, maxPoints: 480);
          if (windowSpots.isEmpty) {
            return Center(child: Text('No samples in range', style: TextStyle(color: RacingTheme.textMuted)));
          }

          double minY = windowSpots.map((s) => s.y).reduce((a, b) => a < b ? a : b);
          double maxY = windowSpots.map((s) => s.y).reduce((a, b) => a > b ? a : b);
          if (minY == maxY) {
            minY -= 1.0;
            maxY += 1.0;
          } else {
            final double pad = (maxY - minY) * 0.14;
            minY -= pad;
            maxY += pad;
          }

          final double spanMs = (currentMaxX - currentMinX).clamp(1.0, double.infinity);
          final bool showDotsNow = allowDots && windowSpots.length <= 125;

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
                        spots: windowSpots,
                        isCurved: true,
                        curveSmoothness: 0.18,
                        preventCurveOverShooting: true,
                        isStrokeCapRound: true,
                        isStrokeJoinRound: true,
                        color: color,
                        barWidth: lineWidth,
                        dotData: FlDotData(
                          show: showDotsNow,
                          getDotPainter: (spot, pct, bar, idx) => FlDotCirclePainter(
                            radius: 2.6,
                            color: color,
                            strokeWidth: 1.1,
                            strokeColor: RacingTheme.background,
                          ),
                        ),
                        belowBarData: BarAreaData(
                          show: true,
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              color.withValues(alpha: 0.24),
                              color.withValues(alpha: 0.0),
                            ],
                          ),
                        ),
                      ),
                    ],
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
                            final text = val.abs() >= 1000
                                ? '${(val / 1000).toStringAsFixed(1)}k'
                                : ((maxY - minY) < 2 ? val.toStringAsFixed(2) : val.toStringAsFixed(1));
                            return Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: Text(
                                text,
                                textAlign: TextAlign.right,
                                style: TextStyle(color: RacingTheme.textMuted, fontSize: 10, fontFamily: 'JetBrains Mono'),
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
                      drawHorizontalLine: true,
                      horizontalInterval: ((maxY - minY) / 4).clamp(0.05, double.infinity),
                      verticalInterval: (spanMs / 6).clamp(100.0, double.infinity),
                      getDrawingHorizontalLine: (_) => FlLine(
                        color: RacingTheme.gridLine.withValues(alpha: 0.8),
                        strokeWidth: 0.8,
                        dashArray: [4, 4],
                      ),
                      getDrawingVerticalLine: (_) => FlLine(
                        color: RacingTheme.gridLine.withValues(alpha: 0.55),
                        strokeWidth: 0.8,
                        dashArray: [4, 4],
                      ),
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
                                  '${s.y.toStringAsFixed(2)}${def.unit.isNotEmpty ? ' ${def.unit}' : ''}\n@ ${(s.x / 1000).toStringAsFixed(2)}s',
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
      ),
    );
  }

  Widget _buildDesktopLayout(
    BuildContext context,
    DaqProvider provider,
    bool hasData,
    String tpsVal,
    String brakeVal,
    String durVal,
    String rateVal,
    String fifthLabel,
    String fifthVal,
    String fifthUnit,
    Color fifthColor,
    String samplesVal,
    List<FlSpot> tpsSpots,
    List<FlSpot> brakeSpots,
    List<FlSpot> fifthSpots,
    double minX,
    double maxX,
  ) {
    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        children: [
          Row(
            children: [
              _buildMetricCard(context, 'Peak TPS', tpsVal, '%', RacingTheme.channelColor('TPS_Deg'), sparklineSpots: tpsSpots),
              _buildMetricCard(context, 'Peak Brake', brakeVal, 'bar', RacingTheme.channelColor('FrontBrake_bar'), sparklineSpots: brakeSpots),
              _buildMetricCard(context, 'Duration', durVal, 's', RacingTheme.primaryAccent),
              _buildMetricCard(context, 'Sample Rate', rateVal, 'Hz', RacingTheme.secondaryAccent),
              _buildMetricCard(context, fifthLabel, fifthVal, fifthUnit, fifthColor, sparklineSpots: fifthSpots),
              Expanded(
                child: Container(
                  height: 86,
                  decoration: RacingTheme.cardDecoration(radius: 12),
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('TOTAL SAMPLES', style: Theme.of(context).textTheme.labelSmall?.copyWith(fontSize: 10, letterSpacing: 0.8)),
                      Text(samplesVal, style: Theme.of(context).textTheme.displayMedium?.copyWith(fontFamily: 'JetBrains Mono', fontSize: 22, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _selectedChannels.isEmpty || !hasData
                      ? Container(
                          decoration: RacingTheme.cardDecoration(radius: 12),
                          child: Center(
                            child: Text(
                              hasData ? 'Select channels on the right to view trends' : 'Load a CSV session or sync from the car via PIT SYNC',
                              style: TextStyle(color: RacingTheme.textMuted),
                            ),
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.only(right: 12.0),
                          controller: _chartsScrollController,
                          itemCount: _selectedChannels.length,
                          itemBuilder: (context, index) {
                            final String channel = _selectedChannels[index];
                            return SizedBox(
                              height: 266,
                              child: _buildChart(provider, channel, minX, maxX),
                            );
                          },
                        ),
                ),
                const SizedBox(width: 12),
                Container(
                  width: 230,
                  decoration: RacingTheme.cardDecoration(radius: 12),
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

  Widget _buildMobileLayout(BuildContext context, DaqProvider provider, bool hasData, double minX, double maxX) {
    final bool isLandscape = MediaQuery.of(context).orientation == Orientation.landscape;

    final Widget chartsContent = _selectedChannels.isEmpty || !hasData
        ? Padding(
            padding: const EdgeInsets.all(32.0),
            child: Center(child: Text(hasData ? 'Select channels above' : 'No log loaded', style: TextStyle(color: RacingTheme.textMuted))),
          )
        : isLandscape
            ? GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  childAspectRatio: 1.5,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                ),
                itemCount: _selectedChannels.length,
                itemBuilder: (context, index) => _buildChart(provider, _selectedChannels[index], minX, maxX),
              )
            : Column(
                children: [
                  for (int i = 0; i < _selectedChannels.length; i++)
                    SizedBox(
                      height: 225,
                      width: double.infinity,
                      child: _buildChart(provider, _selectedChannels[i], minX, maxX),
                    ),
                ],
              );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(10.0),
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
                    label: Text(channel, style: TextStyle(fontSize: 11, color: selected ? RacingTheme.primaryAccentText : RacingTheme.textPrimary)),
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
          chartsContent,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Selector<DaqProvider, ({String themeId, String file, int samples, int chCount, int chartVer})>(
      selector: (_, p) => (
        themeId: p.selectedThemeId,
        file: p.loadedFileName,
        samples: p.sampleCount,
        chCount: p.availableChannels.length,
        chartVer: p.chartSettingsVersion,
      ),
      builder: (context, _, _) {
        final provider = Provider.of<DaqProvider>(context, listen: false);
        _syncChannels(provider);
        final bool hasData = provider.loadedLogData.isNotEmpty;

        final String tpsVal = provider.maxTps?.toStringAsFixed(1) ?? 'N/A';
        final String brakeVal = provider.maxBrake?.toStringAsFixed(1) ?? 'N/A';
        final String durVal = hasData ? (provider.totalDurationMs / 1000).toStringAsFixed(1) : 'N/A';
        final String rateVal = hasData ? provider.sampleRate.toStringAsFixed(0) : 'N/A';
        final String samplesVal = hasData ? provider.sampleCount.toString() : 'N/A';

        final double? rpmMax = provider.channelStats['EngineRPM']?['max'] ?? provider.channelStats['rpm']?['max'];
        final String fifthLabel = provider.maxAngle != null
            ? 'Max Steering'
            : (provider.maxSpeed != null ? 'Peak Speed' : (rpmMax != null ? 'Peak RPM' : 'Max Steering'));
        final String fifthVal = provider.maxAngle != null
            ? provider.maxAngle!.toStringAsFixed(1)
            : (provider.maxSpeed != null
                ? provider.maxSpeed!.toStringAsFixed(1)
                : (rpmMax != null ? rpmMax.toStringAsFixed(0) : 'N/A'));
        final String fifthUnit = provider.maxAngle != null ? '°' : (provider.maxSpeed != null ? 'km/h' : (rpmMax != null ? 'rpm' : '°'));
        final Color fifthColor = provider.maxAngle != null
            ? RacingTheme.channelColor('Angle')
            : (provider.maxSpeed != null
                ? RacingTheme.channelColor('speed_kmh')
                : (rpmMax != null ? RacingTheme.channelColor('EngineRPM') : RacingTheme.warning));

        final List<FlSpot> tpsSpots =
            provider.downsampledSpots['TPS_Deg'] ?? provider.downsampledSpots['tps_pct'] ?? provider.downsampledSpots['Throttle_pc'] ?? [];
        final List<FlSpot> brakeSpots =
            provider.downsampledSpots['Brake_Bar'] ?? provider.downsampledSpots['FrontBrake'] ?? provider.downsampledSpots['bps_front_kpa'] ?? [];
        final List<FlSpot> fifthSpots = provider.downsampledSpots['Angle'] ??
            provider.downsampledSpots['speed_kmh'] ??
            provider.downsampledSpots['EngineRPM'] ??
            [];
        const double minX = 0;
        final double maxX = hasData && provider.totalDurationMs > 0 ? provider.totalDurationMs.toDouble() : 1000;

        if (!kIsWeb && Platform.isAndroid) {
          return _buildMobileLayout(context, provider, hasData, minX, maxX);
        }
        return _buildDesktopLayout(
          context,
          provider,
          hasData,
          tpsVal,
          brakeVal,
          durVal,
          rateVal,
          fifthLabel,
          fifthVal,
          fifthUnit,
          fifthColor,
          samplesVal,
          tpsSpots,
          brakeSpots,
          fifthSpots,
          minX,
          maxX,
        );
      },
    );
  }
}

class _AnimatedKpiTile extends StatefulWidget {
  final String label;
  final String valueText;
  final double? numericValue;
  final int decimals;
  final String unit;
  final Color color;
  final List<FlSpot>? sparklineSpots;

  const _AnimatedKpiTile({
    required this.label,
    required this.valueText,
    required this.numericValue,
    required this.decimals,
    required this.unit,
    required this.color,
    this.sparklineSpots,
  });

  @override
  State<_AnimatedKpiTile> createState() => _AnimatedKpiTileState();
}

class _AnimatedKpiTileState extends State<_AnimatedKpiTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final spots = widget.sparklineSpots;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        height: 86,
        margin: const EdgeInsets.only(right: 10),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              RacingTheme.panel,
              RacingTheme.elevatedPanel.withValues(alpha: _hovered ? 0.92 : 0.72),
            ],
          ),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: _hovered ? widget.color.withValues(alpha: 0.6) : RacingTheme.border,
          ),
          boxShadow: _hovered
              ? [BoxShadow(color: widget.color.withValues(alpha: 0.14), blurRadius: 14, spreadRadius: 0)]
              : const [],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Stack(
            children: [
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 2.5,
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [widget.color, widget.color.withValues(alpha: 0.35)],
                    ),
                  ),
                ),
              ),
              if (spots != null && spots.isNotEmpty)
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  height: 30,
                  child: IgnorePointer(
                    child: LineChart(
                      duration: Duration.zero,
                      LineChartData(
                        clipData: const FlClipData.all(),
                        lineBarsData: [
                          LineChartBarData(
                            spots: spots.take(90).toList(),
                            isCurved: true,
                            preventCurveOverShooting: true,
                            color: widget.color.withValues(alpha: 0.38),
                            barWidth: 1.5,
                            dotData: const FlDotData(show: false),
                            belowBarData: BarAreaData(
                              show: true,
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [widget.color.withValues(alpha: 0.16), widget.color.withValues(alpha: 0.0)],
                              ),
                            ),
                          ),
                        ],
                        titlesData: const FlTitlesData(show: false),
                        borderData: FlBorderData(show: false),
                        gridData: const FlGridData(show: false),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            widget.label.toUpperCase(),
                            style: Theme.of(context).textTheme.labelSmall?.copyWith(fontSize: 10, letterSpacing: 0.8),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Flexible(
                          child: widget.numericValue != null
                              ? TweenAnimationBuilder<double>(
                                  tween: Tween<double>(begin: 0, end: widget.numericValue!),
                                  duration: const Duration(milliseconds: 360),
                                  curve: Curves.easeOutCubic,
                                  builder: (context, animatedVal, _) {
                                    return Text(
                                      animatedVal.toStringAsFixed(widget.decimals),
                                      style: Theme.of(context).textTheme.displayMedium?.copyWith(
                                            fontFamily: 'JetBrains Mono',
                                            fontSize: 22,
                                            fontWeight: FontWeight.bold,
                                            fontFeatures: const [FontFeature.tabularFigures()],
                                          ),
                                      overflow: TextOverflow.ellipsis,
                                    );
                                  },
                                )
                              : Text(
                                  widget.valueText,
                                  style: Theme.of(context).textTheme.displayMedium?.copyWith(
                                        fontFamily: 'JetBrains Mono',
                                        fontSize: 22,
                                        fontWeight: FontWeight.bold,
                                      ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                        ),
                        if (widget.unit.isNotEmpty && widget.valueText != 'N/A') ...[
                          const SizedBox(width: 4),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 3),
                            child: Text(
                              widget.unit,
                              style: Theme.of(context).textTheme.labelSmall?.copyWith(fontSize: 11, color: widget.color),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
