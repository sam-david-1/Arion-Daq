import 'package:arion_daq/services/pit_sync_csv_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PitSyncCsvParser - S####.CSV', () {
    test('parses # metadata, looks up columns by name, keeps empty fields as null, and ignores truncated last line', () {
      const csv = '# ARION DAQ session 12, start 2026-12-16T09:41:07Z, firmware ARION-DISP v7.0, 50 Hz. Empty field = not available.\r\n'
          't_ms,speed_kmh,tps_pct,utc_ms,lap,lat_deg,lon_deg,flags,extra_future_col\r\n'
          '1000,45.5,0,,1,52.12345,-1.54321,31,99.1\r\n'
          '1020,,82.0,1797414068020,1,,,9,\r\n'
          '1040,48.2,100\r\n'; // truncated last line: wrong field count

      final parsed = PitSyncCsvParser.parseSessionLogString(csv);

      expect(parsed.header.sessionNumber, 12);
      expect(parsed.header.carDate, '2026-12-16');
      expect(parsed.header.firmware, 'ARION-DISP v7.0');
      expect(parsed.header.sampleRateHz, 50.0);
      expect(parsed.ignoredTruncatedLastLine, isTrue);

      // Truncated 3rd row must be ignored; only 2 complete rows remain.
      expect(parsed.rows.length, 2);

      // Row 0: explicit 0 stays 0.0, empty utc_ms stays null (never 0).
      final r0 = parsed.rows[0];
      expect(r0['t_ms'], 1000.0);
      expect(r0['speed_kmh'], 45.5);
      expect(r0['tps_pct'], 0.0);
      expect(r0['utc_ms'], isNull);
      expect(r0.lap, 1);
      expect(r0.latDeg, 52.12345);
      expect(r0.lonDeg, -1.54321);
      expect(r0['extra_future_col'], 99.1);
      expect(r0.hasDaqOk, isTrue);
      expect(r0.hasGpsFix, isTrue);
      expect(r0.isLapValid, isTrue);

      // Row 1: empty speed_kmh, lat_deg, lon_deg, extra_future_col must all be null, NOT 0.
      final r1 = parsed.rows[1];
      expect(r1['t_ms'], 1020.0);
      expect(r1['speed_kmh'], isNull);
      expect(r1['tps_pct'], 82.0);
      expect(r1['utc_ms'], 1797414068020.0);
      expect(r1['lat_deg'], isNull);
      expect(r1['lon_deg'], isNull);
      expect(r1['extra_future_col'], isNull);
      expect(r1.hasDaqOk, isTrue);
      expect(r1.hasGpsFix, isFalse);
      expect(r1.isLapTimingActive, isTrue);
    });

    test('decimates 50 Hz data to ~10 Hz while preserving lap boundaries', () {
      final sb = StringBuffer()
        ..writeln('# ARION DAQ session 1, start 2026-12-16T10:00:00Z, 50 Hz')
        ..writeln('t_ms,lap,speed_kmh');
      for (int i = 0; i < 100; i++) {
        final tMs = i * 20; // 50 Hz
        final lap = i < 50 ? 1 : 2;
        sb.writeln('$tMs,$lap,${40.0 + i * 0.5}');
      }

      final parsed = PitSyncCsvParser.parseSessionLogString(sb.toString());
      expect(parsed.rows.length, 100);

      final decimated = parsed.decimate(targetHz: 10.0);
      expect(decimated.length, lessThan(30));
      expect(decimated.first.tMs, 0.0);
      expect(decimated.last.tMs, 1980.0);
      expect(decimated.any((r) => r.lap == 1), isTrue);
      expect(decimated.any((r) => r.lap == 2), isTrue);
    });
  });

  group('PitSyncCsvParser - S####E.CSV', () {
    test('uses # schema lines as source of truth when column order differs from default', () {
      const eventsCsv = '# LAP: t_ms,utc_ms,lap,valid,best,lap_s,s1_s,vmax_kmh\r\n'
          '# ACCEL,t_ms,utc_ms,run,t0_60_s,t0_40_s,t0_100_s\r\n'
          'type,t_ms,utc_ms,a,b,c,d,e\r\n'
          'LAP,65000,,1,1,1,58.432,19.110,114.5\r\n'
          'ACCEL,90000,,1,3.21,1.88,\r\n'
          'BRAKE,110000,,1,102.0,0.0,38.4,2.35,1.28,1.05,4200,2600,37.2,13.5,1\r\n'
          'NOTE,120000,,ENGINE HOT\r\n';

      final events = PitSyncCsvParser.parseSessionEventsString(eventsCsv);

      expect(events.laps.length, 1);
      final lap = events.laps.first;
      expect(lap.lap, 1);
      expect(lap.valid, isTrue);
      expect(lap.best, isTrue);
      expect(lap.lapS, closeTo(58.432, 0.0001));
      expect(lap.sectors.first, closeTo(19.110, 0.0001));
      expect(lap.vmaxKmh, closeTo(114.5, 0.01));

      expect(events.accelRuns.length, 1);
      final accel = events.accelRuns.first;
      expect(accel.run, 1);
      expect(accel.t060S, closeTo(3.21, 0.001));
      expect(accel.t040S, closeTo(1.88, 0.001));
      expect(accel.t0100S, isNull); // empty field must stay null

      expect(events.brakeStops.length, 1);
      expect(events.brakeStops.first.peakDecelG, closeTo(1.28, 0.001));
      expect(events.brakeStops.first.toStop, isTrue);

      expect(events.notes.length, 1);
      expect(events.notes.first.text, 'ENGINE HOT');
    });
  });
}
