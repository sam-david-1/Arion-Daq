import 'dart:math' as math;

/// Represents a file reported by `GET /api/files` on the car logger.
class RemoteFileEntry {
  final String name;
  final int size;

  const RemoteFileEntry({
    required this.name,
    required this.size,
  });

  factory RemoteFileEntry.fromJson(Map<String, dynamic> json) {
    final rawName = json['name']?.toString() ?? '';
    final rawSize = json['size'];
    final sizeInt = rawSize is num ? rawSize.toInt() : int.tryParse(rawSize?.toString() ?? '') ?? 0;
    return RemoteFileEntry(name: rawName, size: sizeInt);
  }

  Map<String, dynamic> toJson() => {'name': name, 'size': size};

  static final RegExp _sessionDataRegex = RegExp(r'^S(\d{4})\.CSV$', caseSensitive: false);
  static final RegExp _sessionEventsRegex = RegExp(r'^S(\d{4})E\.CSV$', caseSensitive: false);

  bool get isSessionDataFile => _sessionDataRegex.hasMatch(name);
  bool get isSessionEventsFile => _sessionEventsRegex.hasMatch(name);

  int? get sessionNumber {
    final mData = _sessionDataRegex.firstMatch(name);
    if (mData != null) return int.tryParse(mData.group(1)!);
    final mEvents = _sessionEventsRegex.firstMatch(name);
    if (mEvents != null) return int.tryParse(mEvents.group(1)!);
    return null;
  }

  String? get sessionId {
    final num = sessionNumber;
    if (num == null) return null;
    return 'S${num.toString().padLeft(4, '0')}';
  }
}

/// Persisted record in `sessions/index.json`.
class LocalFileIndexEntry {
  final String name;
  final int size;
  final String sha256;
  final DateTime downloadedAt;
  final String carDate;
  final String relativePath;

  const LocalFileIndexEntry({
    required this.name,
    required this.size,
    required this.sha256,
    required this.downloadedAt,
    required this.carDate,
    required this.relativePath,
  });

  factory LocalFileIndexEntry.fromJson(Map<String, dynamic> json) {
    return LocalFileIndexEntry(
      name: json['name']?.toString() ?? '',
      size: (json['size'] as num?)?.toInt() ?? 0,
      sha256: json['sha256']?.toString() ?? '',
      downloadedAt: DateTime.tryParse(json['downloadedAt']?.toString() ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      carDate: json['carDate']?.toString() ?? '',
      relativePath: json['relativePath']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'size': size,
        'sha256': sha256,
        'downloadedAt': downloadedAt.toUtc().toIso8601String(),
        'carDate': carDate,
        'relativePath': relativePath,
      };
}

/// Groups `S####.CSV` and `S####E.CSV` together for the PIT SYNC file list.
class PitSyncSessionGroup {
  final String groupId;
  final int? sessionNumber;
  final RemoteFileEntry? dataFile;
  final RemoteFileEntry? eventsFile;
  final List<RemoteFileEntry> otherFiles;

  const PitSyncSessionGroup({
    required this.groupId,
    this.sessionNumber,
    this.dataFile,
    this.eventsFile,
    this.otherFiles = const [],
  });

  bool get isSession => sessionNumber != null;

  List<RemoteFileEntry> get allFiles => [
        ?eventsFile,
        ?dataFile,
        ...otherFiles,
      ];

  int get totalBytes => allFiles.fold<int>(0, (sum, f) => sum + f.size);
}

/// Local session bundle stored on disk under `sessions/<car-date>/`.
class LocalSessionBundle {
  final String sessionId;
  final String carDate;
  final LocalFileIndexEntry? dataEntry;
  final LocalFileIndexEntry? eventsEntry;
  final String? dataPath;
  final String? eventsPath;

  const LocalSessionBundle({
    required this.sessionId,
    required this.carDate,
    this.dataEntry,
    this.eventsEntry,
    this.dataPath,
    this.eventsPath,
  });

  int get sessionNumber {
    final m = RegExp(r'^S(\d{4})$', caseSensitive: false).firstMatch(sessionId);
    return m != null ? (int.tryParse(m.group(1)!) ?? 0) : 0;
  }

  DateTime get latestDownloadedAt {
    final d1 = dataEntry?.downloadedAt;
    final d2 = eventsEntry?.downloadedAt;
    if (d1 == null) return d2 ?? DateTime.fromMillisecondsSinceEpoch(0);
    if (d2 == null) return d1;
    return d1.isAfter(d2) ? d1 : d2;
  }
}

enum PitSyncConnectionState {
  disconnected,
  connecting,
  connected,
  error,
}

class PitSyncTransferProgress {
  final String currentFileName;
  final int fileBytesReceived;
  final int fileTotalBytes;
  final double speedBytesPerSec;
  final int completedFiles;
  final int totalFiles;
  final int overallBytesReceived;
  final int overallTotalBytes;
  final bool isResuming;
  final int resumeOffsetBytes;
  final int attempt;
  final int maxAttempts;

  const PitSyncTransferProgress({
    required this.currentFileName,
    required this.fileBytesReceived,
    required this.fileTotalBytes,
    required this.speedBytesPerSec,
    required this.completedFiles,
    required this.totalFiles,
    required this.overallBytesReceived,
    required this.overallTotalBytes,
    this.isResuming = false,
    this.resumeOffsetBytes = 0,
    this.attempt = 1,
    this.maxAttempts = 3,
  });

  double get fileFraction => fileTotalBytes > 0 ? (fileBytesReceived / fileTotalBytes).clamp(0.0, 1.0) : 0.0;
  double get overallFraction => overallTotalBytes > 0 ? (overallBytesReceived / overallTotalBytes).clamp(0.0, 1.0) : 0.0;
  double get speedKbPerSec => speedBytesPerSec / 1024.0;

  Duration? get fileEta {
    if (speedBytesPerSec <= 0 || fileTotalBytes <= 0) return null;
    final remaining = math.max(0, fileTotalBytes - fileBytesReceived);
    return Duration(seconds: (remaining / speedBytesPerSec).ceil());
  }

  Duration? get overallEta {
    if (speedBytesPerSec <= 0 || overallTotalBytes <= 0) return null;
    final remaining = math.max(0, overallTotalBytes - overallBytesReceived);
    return Duration(seconds: (remaining / speedBytesPerSec).ceil());
  }
}

class PitSyncDebugLogEntry {
  final DateTime timestamp;
  final String method;
  final String url;
  final int? statusCode;
  final int? bytesReceived;
  final int? expectedBytes;
  final String message;
  final bool isError;

  const PitSyncDebugLogEntry({
    required this.timestamp,
    required this.method,
    required this.url,
    this.statusCode,
    this.bytesReceived,
    this.expectedBytes,
    required this.message,
    this.isError = false,
  });

  String formatLine() {
    final ts = timestamp.toIso8601String().split('.').first;
    final statusPart = statusCode != null ? ' HTTP $statusCode' : '';
    final bytesPart = (bytesReceived != null || expectedBytes != null)
        ? ' [${bytesReceived ?? '?'}/${expectedBytes ?? '?'} B]'
        : '';
    return '[$ts] $method $url$statusPart$bytesPart — $message';
  }
}

/// Metadata parsed from `#` header lines of `S####.CSV`.
class SessionLogHeader {
  final List<String> rawCommentLines;
  final int? sessionNumber;
  final String? startTimestampIso;
  final String? carDate;
  final String? firmware;
  final double? sampleRateHz;

  const SessionLogHeader({
    this.rawCommentLines = const [],
    this.sessionNumber,
    this.startTimestampIso,
    this.carDate,
    this.firmware,
    this.sampleRateHz,
  });
}

/// One row from `S####.CSV`, looked up by column name.
/// Empty cells are stored as `null` (never coerced to `0`).
class SessionDataRow {
  final Map<String, double?> values;

  const SessionDataRow(this.values);

  double? operator [](String columnName) => values[columnName];

  double? get tMs => values['t_ms'];
  double? get utcMs => values['utc_ms'];
  int? get lap => values['lap']?.round();
  double? get lapMs => values['lap_ms'];
  double? get lapDistM => values['lap_dist_m'];
  double? get latDeg => values['lat_deg'];
  double? get lonDeg => values['lon_deg'];
  double? get xM => values['x_m'];
  double? get yM => values['y_m'];
  double? get headingDeg => values['heading_deg'];
  double? get speedKmh => values['speed_kmh'];
  double? get gpsSpeedKmh => values['gps_speed_kmh'];
  double? get wheelFlKmh => values['wheel_fl_kmh'];
  double? get wheelFrKmh => values['wheel_fr_kmh'];
  double? get rpm => values['rpm'];
  int? get gear => values['gear']?.round();
  double? get tpsPct => values['tps_pct'];
  double? get bpsFrontKpa => values['bps_front_kpa'];
  double? get bpsRearKpa => values['bps_rear_kpa'];
  double? get axG => values['ax_g'];
  double? get ayG => values['ay_g'];
  double? get azG => values['az_g'];
  double? get yawDps => values['yaw_dps'];
  double? get ectC => values['ect_c'];
  double? get batteryV => values['battery_v'];
  double? get deltaS => values['delta_s'];
  int? get flags => values['flags']?.round();

  bool get hasDaqOk => ((flags ?? 0) & 1) != 0;
  bool get hasGpsFix => ((flags ?? 0) & 2) != 0;
  bool get hasPositionValid => ((flags ?? 0) & 4) != 0;
  bool get isLapTimingActive => ((flags ?? 0) & 8) != 0;
  bool get isLapValid => ((flags ?? 0) & 16) != 0;
  bool get isAlertActive => ((flags ?? 0) & 32) != 0;
}

class ParsedSessionLog {
  final SessionLogHeader header;
  final List<String> columns;
  final List<SessionDataRow> rows;
  final bool ignoredTruncatedLastLine;

  const ParsedSessionLog({
    required this.header,
    required this.columns,
    required this.rows,
    this.ignoredTruncatedLastLine = false,
  });

  List<int> get availableLaps {
    final set = <int>{};
    for (final r in rows) {
      final l = r.lap;
      if (l != null && l > 0) set.add(l);
    }
    final list = set.toList()..sort();
    return list;
  }

  List<SessionDataRow> rowsForLap(int lapNumber) {
    return rows.where((r) => r.lap == lapNumber).toList();
  }

  /// Decimates rows (e.g. 50 Hz -> 10 Hz) for plotting while preserving lap transitions.
  List<SessionDataRow> decimate({double targetHz = 10.0, List<SessionDataRow>? subset}) {
    final source = subset ?? rows;
    if (source.length <= 2 || targetHz <= 0) return List<SessionDataRow>.from(source);

    final minStepMs = 1000.0 / targetHz;
    final result = <SessionDataRow>[source.first];
    double? lastTMs = source.first.tMs;
    int? lastLap = source.first.lap;

    for (int i = 1; i < source.length - 1; i++) {
      final row = source[i];
      final tMs = row.tMs;
      final lap = row.lap;
      if (tMs == null || lastTMs == null) {
        result.add(row);
        lastTMs = tMs;
        lastLap = lap;
        continue;
      }
      if (lap != lastLap || (tMs - lastTMs) >= minStepMs) {
        result.add(row);
        lastTMs = tMs;
        lastLap = lap;
      }
    }
    result.add(source.last);
    return result;
  }
}

class LapEvent {
  final double? tMs;
  final double? utcMs;
  final int? lap;
  final double? lapS;
  final bool valid;
  final bool best;
  final List<double?> sectors;
  final double? vmaxKmh;
  final double? fullThrottlePct;
  final double? brakingPct;
  final double? coastingPct;
  final double? overlapPct;
  final double? maxLatG;
  final double? maxAccG;
  final double? maxDecG;
  final double? distM;
  final Map<String, String?> rawFields;

  const LapEvent({
    this.tMs,
    this.utcMs,
    this.lap,
    this.lapS,
    required this.valid,
    required this.best,
    this.sectors = const [],
    this.vmaxKmh,
    this.fullThrottlePct,
    this.brakingPct,
    this.coastingPct,
    this.overlapPct,
    this.maxLatG,
    this.maxAccG,
    this.maxDecG,
    this.distM,
    this.rawFields = const {},
  });
}

class SectorEvent {
  final double? tMs;
  final double? utcMs;
  final int? lap;
  final int? sector;
  final double? timeS;
  final Map<String, String?> rawFields;

  const SectorEvent({
    this.tMs,
    this.utcMs,
    this.lap,
    this.sector,
    this.timeS,
    this.rawFields = const {},
  });
}

class AccelEvent {
  final double? tMs;
  final double? utcMs;
  final int? run;
  final double? t040S;
  final double? t060S;
  final double? t0100S;
  final double? t075mS;
  final double? v75mKmh;
  final Map<String, String?> rawFields;

  const AccelEvent({
    this.tMs,
    this.utcMs,
    this.run,
    this.t040S,
    this.t060S,
    this.t0100S,
    this.t075mS,
    this.v75mKmh,
    this.rawFields = const {},
  });
}

class BrakeEvent {
  final double? tMs;
  final double? utcMs;
  final int? stop;
  final double? vStartKmh;
  final double? vEndKmh;
  final double? distM;
  final double? timeS;
  final double? peakDecelG;
  final double? meanDecelG;
  final double? peakFrontKpa;
  final double? peakRearKpa;
  final double? dist100To0M;
  final double? dist60To0M;
  final bool? toStop;
  final Map<String, String?> rawFields;

  const BrakeEvent({
    this.tMs,
    this.utcMs,
    this.stop,
    this.vStartKmh,
    this.vEndKmh,
    this.distM,
    this.timeS,
    this.peakDecelG,
    this.meanDecelG,
    this.peakFrontKpa,
    this.peakRearKpa,
    this.dist100To0M,
    this.dist60To0M,
    this.toStop,
    this.rawFields = const {},
  });
}

class NoteEvent {
  final double? tMs;
  final double? utcMs;
  final String text;
  final Map<String, String?> rawFields;

  const NoteEvent({
    this.tMs,
    this.utcMs,
    required this.text,
    this.rawFields = const {},
  });
}

class ParsedSessionEvents {
  final Map<String, List<String>> schemasByType;
  final List<LapEvent> laps;
  final List<SectorEvent> sectors;
  final List<AccelEvent> accelRuns;
  final List<BrakeEvent> brakeStops;
  final List<NoteEvent> notes;
  final bool ignoredTruncatedLastLine;

  const ParsedSessionEvents({
    this.schemasByType = const {},
    this.laps = const [],
    this.sectors = const [],
    this.accelRuns = const [],
    this.brakeStops = const [],
    this.notes = const [],
    this.ignoredTruncatedLastLine = false,
  });

  LapEvent? get bestLap {
    for (final lap in laps) {
      if (lap.best) return lap;
    }
    final validLaps = laps.where((l) => l.valid && l.lapS != null).toList();
    if (validLaps.isEmpty) return null;
    validLaps.sort((a, b) => a.lapS!.compareTo(b.lapS!));
    return validLaps.first;
  }
}
