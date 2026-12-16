import 'dart:io';
import 'dart:isolate';

import '../models/pit_sync_models.dart';

class PitSyncCsvParser {
  static final RegExp _isoTimestampRegex = RegExp(
    r'(\d{4}-\d{2}-\d{2})(?:T\d{2}:\d{2}:\d{2}(?:\.\d+)?Z?)?',
  );
  static final RegExp _sessionRegex = RegExp(r'session\s+(\d+)', caseSensitive: false);
  static final RegExp _firmwareRegex = RegExp(r'firmware\s+([^,\r\n]+)', caseSensitive: false);
  static final RegExp _hzRegex = RegExp(r'(\d+(?:\.\d+)?)\s*Hz', caseSensitive: false);

  static const Map<String, List<String>> defaultEventSchemas = {
    'LAP': [
      'type',
      't_ms',
      'utc_ms',
      'lap',
      'lap_s',
      'valid',
      'best',
      's1_s',
      's2_s',
      's3_s',
      's4_s',
      's5_s',
      's6_s',
      'vmax_kmh',
      'full_throttle_pct',
      'braking_pct',
      'coasting_pct',
      'overlap_pct',
      'max_lat_g',
      'max_acc_g',
      'max_dec_g',
      'dist_m',
    ],
    'SECTOR': ['type', 't_ms', 'utc_ms', 'lap', 'sector', 'time_s'],
    'ACCEL': ['type', 't_ms', 'utc_ms', 'run', 't0_40_s', 't0_60_s', 't0_100_s', 't0_75m_s', 'v_75m_kmh'],
    'BRAKE': [
      'type',
      't_ms',
      'utc_ms',
      'stop',
      'v_start_kmh',
      'v_end_kmh',
      'dist_m',
      'time_s',
      'peak_decel_g',
      'mean_decel_g',
      'peak_front_kpa',
      'peak_rear_kpa',
      'dist_100_0_m',
      'dist_60_0_m',
      'to_stop',
    ],
    'NOTE': ['type', 't_ms', 'utc_ms', 'text'],
  };

  /// Extracts car date (`YYYY-MM-DD`) and metadata from `#` comment lines.
  static SessionLogHeader parseHeaderMetadata(List<String> commentLines) {
    int? sessionNumber;
    String? startIso;
    String? carDate;
    String? firmware;
    double? sampleRateHz;

    for (final raw in commentLines) {
      final line = raw.startsWith('#') ? raw.substring(1).trim() : raw.trim();
      final tsMatch = _isoTimestampRegex.firstMatch(line);
      if (tsMatch != null && carDate == null) {
        startIso = tsMatch.group(0);
        carDate = tsMatch.group(1);
      }
      final sMatch = _sessionRegex.firstMatch(line);
      if (sMatch != null && sessionNumber == null) {
        sessionNumber = int.tryParse(sMatch.group(1)!);
      }
      final fwMatch = _firmwareRegex.firstMatch(line);
      if (fwMatch != null && firmware == null) {
        firmware = fwMatch.group(1)?.trim();
      }
      final hzMatch = _hzRegex.firstMatch(line);
      if (hzMatch != null && sampleRateHz == null) {
        sampleRateHz = double.tryParse(hzMatch.group(1)!);
      }
    }

    return SessionLogHeader(
      rawCommentLines: List<String>.unmodifiable(commentLines),
      sessionNumber: sessionNumber,
      startTimestampIso: startIso,
      carDate: carDate,
      firmware: firmware,
      sampleRateHz: sampleRateHz,
    );
  }

  /// Quickly inspects the leading `#` lines of a CSV file on disk to extract `carDate`.
  static Future<String?> extractCarDateFromFile(String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) return null;
    try {
      final lines = <String>[];
      final stream = file.openRead();
      final buffer = StringBuffer();
      await for (final chunk in stream) {
        buffer.write(String.fromCharCodes(chunk));
        if (buffer.length > 4096) break;
      }
      for (final rawLine in buffer.toString().split(RegExp(r'\r\n|\n|\r'))) {
        final trimmed = rawLine.trim();
        if (trimmed.isEmpty) continue;
        if (trimmed.startsWith('#')) {
          lines.add(trimmed);
        } else {
          break;
        }
      }
      return parseHeaderMetadata(lines).carDate;
    } catch (_) {
      return null;
    }
  }

  static Future<ParsedSessionLog> parseSessionLogFile(String filePath) async {
    final content = await File(filePath).readAsString();
    return Isolate.run(() => parseSessionLogString(content));
  }

  static Future<ParsedSessionEvents> parseSessionEventsFile(String filePath) async {
    final content = await File(filePath).readAsString();
    return Isolate.run(() => parseSessionEventsString(content));
  }

  /// Parses an `S####.CSV` string.
  ///
  /// - Reads leading `#` comment lines for metadata.
  /// - Looks up columns by header name rather than fixed index.
  /// - Preserves empty cells as `null` (never treats missing values as `0`).
  /// - Ignores an incomplete last line if its field count != header column count.
  static ParsedSessionLog parseSessionLogString(String content) {
    final allLines = _splitLines(content);
    final commentLines = <String>[];
    final nonCommentLines = <String>[];

    bool seenHeader = false;
    for (final line in allLines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      if (!seenHeader && trimmed.startsWith('#')) {
        commentLines.add(trimmed);
        continue;
      }
      if (trimmed.startsWith('#')) {
        // Ignore mid-file comments if any appear.
        continue;
      }
      seenHeader = true;
      nonCommentLines.add(line);
    }

    final headerMeta = parseHeaderMetadata(commentLines);
    if (nonCommentLines.isEmpty) {
      return ParsedSessionLog(header: headerMeta, columns: const [], rows: const []);
    }

    final columns = _splitCsvLine(nonCommentLines.first).map((c) => c.trim()).toList();
    if (columns.isEmpty || (columns.length == 1 && columns.first.isEmpty)) {
      return ParsedSessionLog(header: headerMeta, columns: const [], rows: const []);
    }

    final rows = <SessionDataRow>[];
    bool ignoredTruncatedLastLine = false;

    for (int i = 1; i < nonCommentLines.length; i++) {
      final rawLine = nonCommentLines[i];
      final fields = _splitCsvLine(rawLine);
      if (fields.length != columns.length) {
        if (i == nonCommentLines.length - 1) {
          ignoredTruncatedLastLine = true;
        }
        continue;
      }

      final values = <String, double?>{};
      for (int c = 0; c < columns.length; c++) {
        final colName = columns[c];
        final cell = fields[c].trim();
        values[colName] = cell.isEmpty ? null : double.tryParse(cell);
      }
      rows.add(SessionDataRow(values));
    }

    return ParsedSessionLog(
      header: headerMeta,
      columns: List<String>.unmodifiable(columns),
      rows: rows,
      ignoredTruncatedLastLine: ignoredTruncatedLastLine,
    );
  }

  /// Parses an `S####E.CSV` string.
  ///
  /// Uses `#` lines defining per-type schemas as the source of truth when present,
  /// falling back to [defaultEventSchemas]. Empty fields remain `null`.
  static ParsedSessionEvents parseSessionEventsString(String content) {
    final allLines = _splitLines(content);
    final schemas = <String, List<String>>{
      for (final e in defaultEventSchemas.entries) e.key: List<String>.from(e.value),
    };

    final dataLines = <String>[];
    List<String> fileHeader = const [];
    bool seenHeader = false;

    for (final rawLine in allLines) {
      final trimmed = rawLine.trim();
      if (trimmed.isEmpty) continue;
      if (trimmed.startsWith('#')) {
        final parsedSchema = _tryParseEventSchemaLine(trimmed);
        if (parsedSchema != null) {
          schemas[parsedSchema.key] = parsedSchema.value;
        }
        continue;
      }
      if (!seenHeader) {
        seenHeader = true;
        fileHeader = _splitCsvLine(rawLine).map((c) => c.trim()).toList();
        continue;
      }
      dataLines.add(rawLine);
    }

    // Normalize any `#` schema that omitted `type` or `t_ms,utc_ms` relative to the file header.
    final headerHasType = fileHeader.isNotEmpty && fileHeader[0].toLowerCase() == 'type';
    final headerHasTMs = fileHeader.length > 1 && fileHeader[1].toLowerCase() == 't_ms';
    final headerHasUtcMs = fileHeader.length > 2 && fileHeader[2].toLowerCase() == 'utc_ms';

    for (final key in schemas.keys.toList()) {
      var cols = List<String>.from(schemas[key]!);
      if (cols.isNotEmpty && cols.first.toUpperCase() == key) {
        cols[0] = 'type';
      } else if (headerHasType && (cols.isEmpty || cols.first.toLowerCase() != 'type')) {
        if (headerHasTMs && !cols.contains('t_ms')) {
          final prefix = <String>['type', 't_ms', if (headerHasUtcMs && !cols.contains('utc_ms')) 'utc_ms'];
          cols = [...prefix, ...cols];
        } else {
          cols = ['type', ...cols];
        }
      }
      schemas[key] = cols;
    }

    final laps = <LapEvent>[];
    final sectors = <SectorEvent>[];
    final accelRuns = <AccelEvent>[];
    final brakeStops = <BrakeEvent>[];
    final notes = <NoteEvent>[];
    bool ignoredTruncatedLastLine = false;

    for (int i = 0; i < dataLines.length; i++) {
      final fields = _splitCsvLine(dataLines[i]);
      if (fields.isEmpty) continue;

      final type = fields[0].trim().toUpperCase();
      if (type.isEmpty) continue;

      final schema = schemas[type];
      if (schema == null) {
        // Unknown event type — check if truncated last line.
        if (i == dataLines.length - 1 && fileHeader.isNotEmpty && fields.length < fileHeader.length) {
          ignoredTruncatedLastLine = true;
        }
        continue;
      }

      // If NOTE has unquoted commas in the trailing `text` field, merge trailing fields.
      List<String> effectiveFields = fields;
      if (type == 'NOTE' && schema.length >= 4 && fields.length > schema.length) {
        final mergedText = fields.sublist(schema.length - 1).join(',');
        effectiveFields = [...fields.sublist(0, schema.length - 1), mergedText];
      }

      if (effectiveFields.length < 2 ||
          (i == dataLines.length - 1 &&
              effectiveFields.length != schema.length &&
              // Tolerate missing trailing optional fields unless clearly shorter than core columns,
              // OR if strictly mismatched against the defined schema on the last line.
              effectiveFields.length < schema.length)) {
        if (i == dataLines.length - 1) {
          ignoredTruncatedLastLine = true;
          continue;
        }
      }

      final map = <String, String?>{};
      for (int c = 0; c < schema.length && c < effectiveFields.length; c++) {
        final raw = effectiveFields[c].trim();
        map[schema[c]] = raw.isEmpty ? null : raw;
      }

      double? numField(String k) {
        final v = map[k];
        return v == null ? null : double.tryParse(v);
      }

      int? intField(String k) {
        final v = map[k];
        if (v == null) return null;
        return int.tryParse(v) ?? double.tryParse(v)?.round();
      }

      bool boolField(String k) {
        final v = map[k]?.toLowerCase();
        if (v == null) return false;
        return v == '1' || v == 'true' || v == 'yes';
      }

      bool? nullableBoolField(String k) {
        final v = map[k]?.toLowerCase();
        if (v == null) return null;
        return v == '1' || v == 'true' || v == 'yes';
      }

      switch (type) {
        case 'LAP':
          final sectorValues = <double?>[];
          for (int s = 1; s <= 12; s++) {
            final key = 's${s}_s';
            if (map.containsKey(key) || s <= 6) {
              sectorValues.add(numField(key));
            }
          }
          // Trim trailing nulls beyond s6 unless present in schema.
          while (sectorValues.length > 6 && sectorValues.last == null) {
            sectorValues.removeLast();
          }
          laps.add(LapEvent(
            tMs: numField('t_ms'),
            utcMs: numField('utc_ms'),
            lap: intField('lap'),
            lapS: numField('lap_s'),
            valid: boolField('valid'),
            best: boolField('best'),
            sectors: sectorValues,
            vmaxKmh: numField('vmax_kmh'),
            fullThrottlePct: numField('full_throttle_pct'),
            brakingPct: numField('braking_pct'),
            coastingPct: numField('coasting_pct'),
            overlapPct: numField('overlap_pct'),
            maxLatG: numField('max_lat_g'),
            maxAccG: numField('max_acc_g'),
            maxDecG: numField('max_dec_g'),
            distM: numField('dist_m'),
            rawFields: map,
          ));
          break;
        case 'SECTOR':
          sectors.add(SectorEvent(
            tMs: numField('t_ms'),
            utcMs: numField('utc_ms'),
            lap: intField('lap'),
            sector: intField('sector'),
            timeS: numField('time_s'),
            rawFields: map,
          ));
          break;
        case 'ACCEL':
          accelRuns.add(AccelEvent(
            tMs: numField('t_ms'),
            utcMs: numField('utc_ms'),
            run: intField('run'),
            t040S: numField('t0_40_s'),
            t060S: numField('t0_60_s'),
            t0100S: numField('t0_100_s'),
            t075mS: numField('t0_75m_s'),
            v75mKmh: numField('v_75m_kmh'),
            rawFields: map,
          ));
          break;
        case 'BRAKE':
          brakeStops.add(BrakeEvent(
            tMs: numField('t_ms'),
            utcMs: numField('utc_ms'),
            stop: intField('stop'),
            vStartKmh: numField('v_start_kmh'),
            vEndKmh: numField('v_end_kmh'),
            distM: numField('dist_m'),
            timeS: numField('time_s'),
            peakDecelG: numField('peak_decel_g'),
            meanDecelG: numField('mean_decel_g'),
            peakFrontKpa: numField('peak_front_kpa'),
            peakRearKpa: numField('peak_rear_kpa'),
            dist100To0M: numField('dist_100_0_m'),
            dist60To0M: numField('dist_60_0_m'),
            toStop: nullableBoolField('to_stop'),
            rawFields: map,
          ));
          break;
        case 'NOTE':
          notes.add(NoteEvent(
            tMs: numField('t_ms'),
            utcMs: numField('utc_ms'),
            text: map['text'] ?? '',
            rawFields: map,
          ));
          break;
      }
    }

    return ParsedSessionEvents(
      schemasByType: schemas,
      laps: laps,
      sectors: sectors,
      accelRuns: accelRuns,
      brakeStops: brakeStops,
      notes: notes,
      ignoredTruncatedLastLine: ignoredTruncatedLastLine,
    );
  }

  /// Parses `#` schema lines such as:
  /// `# LAP,t_ms,utc_ms,lap,lap_s,...`
  /// `# LAP: t_ms,utc_ms,lap,lap_s,...`
  /// `# LAP = t_ms,utc_ms,lap,lap_s,...`
  static MapEntry<String, List<String>>? _tryParseEventSchemaLine(String commentLine) {
    final body = commentLine.startsWith('#') ? commentLine.substring(1).trim() : commentLine.trim();
    if (body.isEmpty) return null;

    // Pattern 1: TYPE: col1,col2,... or TYPE = col1,col2,...
    final colonMatch = RegExp(r'^([A-Z][A-Z0-9_]{1,15})\s*[:=]\s*(.+)$').firstMatch(body);
    if (colonMatch != null) {
      final type = colonMatch.group(1)!.trim();
      final cols = colonMatch
          .group(2)!
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty && RegExp(r'^[A-Za-z0-9_]+$').hasMatch(e))
          .toList();
      if (cols.length >= 2) {
        return MapEntry(type, cols);
      }
    }

    // Pattern 2: TYPE,t_ms,utc_ms,col1,...
    if (body.contains(',')) {
      final parts = body.split(',').map((e) => e.trim()).toList();
      if (parts.length >= 3 &&
          RegExp(r'^[A-Z][A-Z0-9_]{1,15}$').hasMatch(parts.first) &&
          parts.skip(1).every((p) => RegExp(r'^[A-Za-z0-9_]+$').hasMatch(p))) {
        return MapEntry(parts.first, parts);
      }
    }

    return null;
  }

  static List<String> _splitLines(String content) {
    final normalized = content.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = normalized.split('\n');
    while (lines.isNotEmpty && lines.last.isEmpty) {
      lines.removeLast();
    }
    return lines;
  }

  static List<String> _splitCsvLine(String line) {
    if (!line.contains('"')) {
      return line.split(',');
    }
    final fields = <String>[];
    final current = StringBuffer();
    bool inQuotes = false;
    for (int i = 0; i < line.length; i++) {
      final ch = line[i];
      if (ch == '"') {
        if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
          current.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (ch == ',' && !inQuotes) {
        fields.add(current.toString());
        current.clear();
      } else {
        current.write(ch);
      }
    }
    fields.add(current.toString());
    return fields;
  }
}
