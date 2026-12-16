import 'dart:io';

import 'package:arion_daq/services/pdf_service.dart';
import 'package:arion_daq/services/settings_service.dart';
import 'package:arion_daq/state/daq_provider.dart';
import 'package:arion_daq/theme/arion_themes.dart';
import 'package:arion_daq/theme/racing_theme.dart';
import 'package:arion_daq/widgets/zoomable_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService().init();
  });

  test('supports all 8 motorsport themes, legacy aliases, and light/dark toggling', () async {
    expect(ArionThemes.presets.length, 8);

    final provider = DaqProvider();
    await provider.setTheme('mclaren_papaya');
    expect(provider.currentTheme.id, 'mclaren_papaya');
    expect(RacingTheme.current.name, 'Papaya Telemetry');
    expect(provider.isLightMode, isFalse);

    // Legacy preset IDs upgrade cleanly
    expect(ArionThemes.byId('pitwall_carbon').id, 'mclaren_papaya');

    await provider.toggleLightMode();
    expect(provider.selectedThemeId, ArionThemes.lightThemeId);
    expect(provider.isLightMode, isTrue);
    expect(RacingTheme.isLight, isTrue);

    // Toggling back from daylight returns to last selected dark theme
    await provider.toggleLightMode();
    expect(provider.selectedThemeId, 'mclaren_papaya');
    expect(provider.isLightMode, isFalse);

    provider.dispose();
  });

  test('handles single-row logs, channel aliases, smoothing filter, and zoom window slicing', () async {
    await SettingsService().setEnableTelemetrySmoothing(true);
    final provider = DaqProvider();

    provider.loadLogData(
      [
        {'Time_ms': 0.0, 'Throttle_pc': 10.0, 'FrontBrake': 5.0, 'EngineRPM': 4000.0},
        {'Time_ms': 100.0, 'Throttle_pc': 90.0, 'FrontBrake': 5.0, 'EngineRPM': 5000.0},
        {'Time_ms': 200.0, 'Throttle_pc': 10.0, 'FrontBrake': 45.0, 'EngineRPM': 6000.0},
        {'Time_ms': 300.0, 'Throttle_pc': 50.0, 'FrontBrake': 25.0, 'EngineRPM': 7000.0},
        {'Time_ms': 400.0, 'Throttle_pc': 95.0, 'FrontBrake': 0.0, 'EngineRPM': 8200.0},
      ],
      400,
      filename: 'DAQ1.CSV',
    );

    expect(provider.maxTps, 95.0);
    expect(provider.maxBrake, 45.0);
    expect(provider.getChannelAnalysis('EngineRPM')['max'], 8200.0);

    // Smoothing filter averages middle spike on Throttle_pc
    final full = provider.cachedSpots['Throttle_pc']!;
    expect(full.length, 5);
    expect(full[2].y, lessThan(90.0));
    expect(full[2].y, greaterThan(10.0));

    // Zoom window slicing returns the bounded slice with 1-sample boundary padding
    final slice = provider.getWindowSpots('Throttle_pc', 150.0, 250.0);
    expect(slice.first.x, lessThanOrEqualTo(150.0));
    expect(slice.last.x, greaterThanOrEqualTo(250.0));
    expect(slice.length, 3);

    // Single-row zero-duration safety
    provider.loadLogData(
      [
        {'Time_ms': 0.0, 'speed_kmh': 42.0, 'tps_pct': 75.0, 'bps_front_kpa': 0.0},
      ],
      0,
      filename: 'SINGLE_ROW.CSV',
    );
    expect(provider.sampleRate, 0.0);
    expect(() => provider.seekTo(500), returnsNormally);
    expect(provider.currentTimestampMs, 0);

    provider.clearSession();
    expect(provider.loadedLogData, isEmpty);
    provider.dispose();
  });

  test('provides canonical channel colors, clean sample-0 derivatives, and default zoom spans', () {
    RacingTheme.applyPreset(ArionThemes.byId('cyber_pitwall'));

    // Canonical color aliases match while sibling brake/IMU channels remain distinct
    expect(RacingTheme.channelColor('FrontBrake'), RacingTheme.channelColor('FrontBrake_bar'));
    expect(RacingTheme.channelColor('FrontBrake'), RacingTheme.channelColor('bps_front_kpa'));
    final brakeColors = {
      RacingTheme.channelColor('FrontBrake_bar'),
      RacingTheme.channelColor('RearBrake_bar'),
      RacingTheme.channelColor('Brake Bias (Front %)'),
      RacingTheme.channelColor('Brake Rate'),
    };
    expect(brakeColors.length, 4);

    final imuColors = {
      RacingTheme.channelColor('LongAccel_'),
      RacingTheme.channelColor('LatAccel_'),
      RacingTheme.channelColor('Pitch_deg'),
      RacingTheme.channelColor('Roll_deg'),
      RacingTheme.channelColor('Yaw_deg'),
    };
    expect(imuColors.length, 5);

    // Raw IMU columns do not emit duplicate Longitudinal G / Lateral G channels, and sample-0 derivative is 0
    final provider = DaqProvider();
    provider.loadLogData(
      [
        {'Time_ms': 0.0, 'FrontBrake': 10.6, 'RearBrake': 9.4, 'LongAccel_': -0.8, 'LatAccel_': 0.1},
        {'Time_ms': 100.0, 'FrontBrake': 10.8, 'RearBrake': 9.6, 'LongAccel_': -0.7, 'LatAccel_': 0.2},
      ],
      100,
      filename: 'IMU_TEST.CSV',
    );
    expect(provider.availableChannels.contains('Longitudinal G'), isFalse);
    expect(provider.availableChannels.contains('Lateral G'), isFalse);
    expect(provider.loadedLogData.first['Brake Rate'], 0.0);
    provider.dispose();

    // Long sessions default to a readable detail zoom window (~3.8s - 9.0s); short sessions fit full
    final detailSpan = ZoomableChart.computeDefaultSpanMs(fullSpanMs: 198550.0, sampleRateHz: 14.0);
    expect(detailSpan, greaterThanOrEqualTo(3800.0));
    expect(detailSpan, lessThanOrEqualTo(9000.0));
    expect(ZoomableChart.computeDefaultSpanMs(fullSpanMs: 5000.0, sampleRateHz: 14.0), 5000.0);
  });

  test('exports stylized AR27 motorsport PDF report with active & flat channels', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final tempDir = await Directory.systemTemp.createTemp('arion_pdf_test_');
    final outPath = '${tempDir.path}${Platform.pathSeparator}report.pdf';

    final provider = DaqProvider();
    final rows = List<Map<String, dynamic>>.generate(40, (i) {
      final t = i * 250.0;
      return {
        'Time_ms': t,
        'Throttle_percent': 25.0 + (i % 10) * 6.5,
        'FrontBrake_bar': 10.0 + (i % 5) * 4.2,
        'RearBrake_bar': 8.0 + (i % 5) * 3.1,
        'LongAccel_G': -0.9 + (i % 8) * 0.2,
        'LatAccel_G': -0.5 + (i % 7) * 0.2,
        'Pitch_deg': 40.0 + (i % 6) * 5.0,
        'Battery_V': 12.2 + (i % 3) * 0.1,
        'EngineRPM': 0.0,
        'Wheel_Speed': 0.0,
      };
    });
    provider.loadLogData(rows, 9750, filename: 'AR27_TEST.CSV');

    await PdfService.exportPdf(provider, outPath, 'AR27_TEST.CSV');

    final pdfFile = File(outPath);
    expect(await pdfFile.exists(), isTrue);
    final bytes = await pdfFile.readAsBytes();
    expect(bytes.length, greaterThan(5000));
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');

    provider.dispose();
    await tempDir.delete(recursive: true);
  });
}
