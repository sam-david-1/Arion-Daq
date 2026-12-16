import 'dart:async';
import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'dart:math' as math;
import '../services/file_service.dart';
import '../services/settings_service.dart';
import '../services/ai_service.dart';
import '../services/math_channel_service.dart';
import '../services/parameter_registry.dart';
import '../theme/arion_themes.dart';
import '../theme/racing_theme.dart';

class ChatMessage {
  final String role;
  final String content;
  final String model;
  final DateTime timestamp;
  ChatMessage({required this.role, required this.content, required this.model, required this.timestamp});
}

class DaqProvider extends ChangeNotifier {
  bool _isPlaying = false;
  double _playbackSpeed = 1.0;
  int _currentTimestampMs = 0;
  int _totalDurationMs = 0;

  double? _crosshairTime;
  final ValueNotifier<double?> crosshairTimeNotifier = ValueNotifier<double?>(null);
  final ValueNotifier<int> playbackTimeNotifier = ValueNotifier<int>(0);

  String _selectedThemeId = SettingsService().selectedThemeId;
  String _lastDarkThemeId = ArionThemes.defaultThemeId;
  String get selectedThemeId => _selectedThemeId;
  ArionThemePreset get currentTheme => ArionThemes.byId(_selectedThemeId);
  bool get isLightMode => currentTheme.isLight;

  // Serial Logs
  final List<String> _rawSerialLogs = [];
  bool _pauseAutoScroll = false;
  
  Map<String, double?> _currentSensorValues = {};
  String _currentVehicleState = 'STATIONARY';
  String get currentVehicleState => _currentVehicleState;
  
  List<Map<String, dynamic>> _loadedLogData = [];
  String _loadedFileName = 'None';
  Timer? _playbackTimer;

  // Serial Port State
  List<String> _availablePorts = [];
  String? _selectedPort;

  List<String> get availablePorts => _availablePorts;
  String? get selectedPort => _selectedPort;

  void setAvailablePorts(List<String> ports) {
    _availablePorts = ports;
    if (_availablePorts.isNotEmpty && _selectedPort == null) {
      _selectedPort = _availablePorts.first;
    }
    notifyListeners();
  }

  void setSelectedPort(String? port) {
    _selectedPort = port;
    notifyListeners();
  }

  // Available Channels
  List<String> _availableChannels = [];
  List<String> _selectedOverlayChannels = [];

  // Analysis Stats
  double? _maxTps;
  double? _minTps;
  double? _avgTps;
  double _wotTime = 0.0;
  
  double? _maxBrake;
  double? _minBrake;
  double? _avgBrake;
  int _brakeSpikeCount = 0;
  
  double? _maxAngle;
  double? _minAngle;
  double? _avgAngle;
  double? _rangeAngle;
  double? _maxSpeed;
  
  int _sampleCount = 0;
  double _sampleRate = 0.0;
  int _chartSettingsVersion = 0;
  int get chartSettingsVersion => _chartSettingsVersion;
  double? get maxSpeed => _maxSpeed;

  // Histograms (Maps of Bin -> Time in seconds)
  final Map<String, double> _tpsHistogram = {};
  final Map<String, double> _brakeHistogram = {};
  final Map<String, double> _steeringHistogram = {};

  // Alerts
  bool _alertsEnabled = true;
  final List<Map<String, dynamic>> _alerts = [];
  
  // G-G Trail Buffer (last 100 points)
  final List<Offset> _ggTrail = [];

  // ── Performance: Cached chart data ──
  // Full-resolution FlSpot lists per channel (built once on data load)
  final Map<String, List<FlSpot>> _cachedSpots = {};
  // Downsampled FlSpot lists (~2000 points) for chart rendering
  final Map<String, List<FlSpot>> _downsampledSpots = {};
  Map<String, List<FlSpot>> get cachedSpots => _cachedSpots;
  Map<String, List<FlSpot>> get downsampledSpots => _downsampledSpots;

  // Cached G-G diagram metrics (computed once on data load)
  double _cachedMaxG = 2.0;
  double get cachedMaxG => _cachedMaxG;
  double _cachedFrictionRadius = 2.0;
  double get cachedFrictionRadius => _cachedFrictionRadius;

  // AI Chat and Context
  final List<ChatMessage> _chatHistory = [];
  bool _isAiSidebarMode = SettingsService().isAiSidebarMode;
  double _sidebarWidth = 350.0;
  String _activeTabName = 'OVERVIEW';
  bool _isAiLoading = false;
  final List<Map> _aiAlerts = [];
  bool _disposed = false;
  
  List<CustomChannel> _customChannels = [];
  List<CustomChannel> get customChannels => _customChannels;

  DaqProvider() {
    _initProvider();
  }
  
  void forceRefresh() {
    notifyListeners();
  }

  void _loadCustomChannels() {
    try {
      final jsonList = SettingsService().customChannelsJson;
      _customChannels = jsonList.map((e) => CustomChannel.fromJson(e)).toList();
      MathChannelService().compileChannels(_customChannels);
    } catch (e) {
      debugPrint('Failed to load custom channels: $e');
    }
  }

  void refreshCustomChannels() {
    _loadCustomChannels();
    if (_loadedLogData.isNotEmpty) {
      // Re-evaluate the entire log dataset with the new custom channels
      MathChannelService().resetDerivatives();
      for (var item in _loadedLogData) {
        final Map<String, double> rawValues = {};
        item.forEach((key, val) {
          if (val is num) rawValues[key] = val.toDouble();
        });
        
        final derived = MathChannelService().evaluateAll(_customChannels, rawValues);
        item.addAll(derived);
      }
      
      // Update available channels list
      _availableChannels = _loadedLogData.first.keys.where((k) => k != 'Time_ms').toList();
      _availableChannels.sort();
      
      _calculateStats();
      _generateAlerts();
      _generateHistograms();
      _buildCachedSpots();
      _buildCachedGGMetrics();
      _buildChannelAnalysisCache();
    }
    notifyListeners();
  }

  Future<void> _autoLoadLastSession() async {
    try {
      final history = SettingsService().getSessionHistory();
      if (history.isNotEmpty) {
        final session = history.first;
        final filename = session['filename'];
        final filepath = session['filepath'] ?? filename;
        final fileService = FileService();
        final data = await fileService.parseCsvLog(filepath);
        if (data.isNotEmpty) {
          int duration = data.last['Time_ms']?.toInt() ?? 0;
          loadLogData(data, duration, filename: filename, filepath: filepath);
        }
      }
    } catch (e) {
      debugPrint('Auto-load failed: $e');
    }
  }

  // Getters
  bool get isPlaying => _isPlaying;

  double get playbackSpeed => _playbackSpeed;
  int get currentTimestampMs => _currentTimestampMs;
  int get totalDurationMs => _totalDurationMs;
  Map<String, double?> get currentSensorValues => _currentSensorValues;
  List<Map<String, dynamic>> get loadedLogData => _loadedLogData;
  String get loadedFileName => _loadedFileName;
  List<String> get availableChannels => _availableChannels;
  List<String> get selectedOverlayChannels => _selectedOverlayChannels;
  
  List<String> get rawSerialLogs => _rawSerialLogs;
  bool get pauseAutoScroll => _pauseAutoScroll;

  // Stats Getters
  double? get maxTps => _maxTps;
  double? get minTps => _minTps;
  double? get avgTps => _avgTps;
  double get wotTime => _wotTime;
  
  double? get maxBrake => _maxBrake;
  double? get minBrake => _minBrake;
  double? get avgBrake => _avgBrake;
  int get brakeSpikeCount => _brakeSpikeCount;
  
  double? get maxAngle => _maxAngle;
  double? get minAngle => _minAngle;
  double? get avgAngle => _avgAngle;
  double? get rangeAngle => _rangeAngle;
  
  int get sampleCount => _sampleCount;
  double get sampleRate => _sampleRate;

  Map<String, double> get tpsHistogram => _tpsHistogram;
  Map<String, double> get brakeHistogram => _brakeHistogram;
  Map<String, double> get steeringHistogram => _steeringHistogram;

  List<Map<String, dynamic>> get alerts => _alertsEnabled ? _alerts : [];
  bool get alertsEnabled => _alertsEnabled;

  List<Offset> get ggTrail => List.unmodifiable(_ggTrail);
  double? get crosshairTime => _crosshairTime;

  List<ChatMessage> get chatHistory => _chatHistory;
  bool get isAiSidebarMode => _isAiSidebarMode;
  double get sidebarWidth => _sidebarWidth;
  String get activeTabName => _activeTabName;
  bool get isAiLoading => _isAiLoading;
  List<Map> get aiAlerts => _aiAlerts;

  // Generic channel statistics
  final Map<String, Map<String, double>> _channelStats = {};
  Map<String, Map<String, double>> get channelStats => _channelStats;

  // Cached per-channel distribution/analysis (computed once on data load)
  final Map<String, Map<String, dynamic>> _channelAnalysisCache = {};
  Map<String, dynamic> getChannelAnalysis(String channel) => _channelAnalysisCache[channel] ?? const {};

  Future<void> reloadSettings() async {
    await SettingsService().init();
    if (_disposed) return;
    _selectedThemeId = SettingsService().selectedThemeId;
    if (!currentTheme.isLight) _lastDarkThemeId = _selectedThemeId;
    RacingTheme.applyPreset(currentTheme);

    _loadCustomChannels();
    _chartSettingsVersion++;
    if (_loadedLogData.isNotEmpty) {
      _calculateStats();
      _generateAlerts();
      _generateHistograms();
      _buildCachedSpots();
      _buildChannelAnalysisCache();
    }
    notifyListeners();
  }
  
  Future<void> _initProvider() async {
    await SettingsService().init();
    if (_disposed) return;
    _selectedThemeId = SettingsService().selectedThemeId;
    if (!currentTheme.isLight) _lastDarkThemeId = _selectedThemeId;
    RacingTheme.applyPreset(currentTheme);

    _loadCustomChannels();

    if (SettingsService().autoLoadLastSession) {
      await _autoLoadLastSession();
    }
    if (!_disposed) {
      notifyListeners();
    }
  }



  void setCrosshairTime(double? time) {
    if (_crosshairTime != time) {
      _crosshairTime = time;
      crosshairTimeNotifier.value = time;
    }
  }

  bool _hasShownSmartDetection = false;
  bool get hasShownSmartDetection => _hasShownSmartDetection;
  void markSmartDetectionShown() {
    _hasShownSmartDetection = true;
    notifyListeners();
  }

  // File contextrol methods


  void togglePlayback() {
    if (_loadedLogData.isEmpty) return;
    if (_currentTimestampMs >= _totalDurationMs) {
      _currentTimestampMs = 0;
    }
    _isPlaying = !_isPlaying;
    if (_isPlaying) {
      _startTimer();
    } else {
      _playbackTimer?.cancel();
    }
    notifyListeners();
  }

  void stopPlayback() {
    _playbackTimer?.cancel();
    _isPlaying = false;
    seekTo(0);
  }

  void restartPlayback() {
    _playbackTimer?.cancel();
    _currentTimestampMs = 0;
    _isPlaying = true;
    _startTimer();
    notifyListeners();
  }

  // ── Performance: Binary search for O(log N) index lookup ──
  int _binarySearchIndex(int targetMs) {
    int lo = 0, hi = _loadedLogData.length - 1;
    while (lo < hi) {
      int mid = (lo + hi) >> 1;
      if ((_loadedLogData[mid]['Time_ms'] as num).toDouble() < targetMs) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  void _startTimer() {
    _playbackTimer?.cancel();
    // 30fps update rate (~33ms per tick) — smooth without waste
    _playbackTimer = Timer.periodic(const Duration(milliseconds: 33), (timer) {
      _currentTimestampMs += (33 * _playbackSpeed).round();
      if (_currentTimestampMs > _totalDurationMs) {
        _currentTimestampMs = _totalDurationMs;
        _isPlaying = false;
        timer.cancel();
      }
      
      _loadedLogData.isNotEmpty ? _updateLiveSensorValuesInternal(_loadedLogData[_binarySearchIndex(_currentTimestampMs)]) : null;
      playbackTimeNotifier.value = _currentTimestampMs;
      _crosshairTime = _currentTimestampMs.toDouble();
      crosshairTimeNotifier.value = _crosshairTime;
      notifyListeners();
    });
  }

  void setPlaybackSpeed(double speed) {
    if (const [0.25, 0.5, 1.0, 2.0, 5.0].contains(speed)) {
      _playbackSpeed = speed;
      notifyListeners();
    }
  }

  void seekTo(int timestampMs) {
    final maxDur = _totalDurationMs > 0 ? _totalDurationMs : 0;
    _currentTimestampMs = timestampMs.clamp(0, maxDur);
    if (_loadedLogData.isNotEmpty) {
        final idx = _binarySearchIndex(_currentTimestampMs);
        _updateLiveSensorValuesInternal(_loadedLogData[idx]);
    }
    playbackTimeNotifier.value = _currentTimestampMs;
    _crosshairTime = _currentTimestampMs.toDouble();
    crosshairTimeNotifier.value = _crosshairTime;
    notifyListeners();
  }
  
  void _updateLiveSensorValuesInternal(Map<String, dynamic> newValues) {
    Map<String, double> rawValues = {};
    Map<String, double?> newDoubles = {};

    newValues.forEach((key, val) {
      if (val is num) {
        rawValues[key] = val.toDouble();
        newDoubles[key] = val.toDouble();
      } else if (key == 'Vehicle_State' && val is String) {
        _currentVehicleState = val;
      }
    });

    final derived = MathChannelService().evaluateAll(_customChannels, rawValues);
    
    _currentSensorValues = {..._currentSensorValues, ...newDoubles, ...derived};
    
    // Build ggTrail from any available lateral/longitudinal G source
    double? latG = _currentSensorValues['Lateral G'] 
        ?? _currentSensorValues['LatAccel_G'] 
        ?? _currentSensorValues['ay_g']
        ?? _currentSensorValues['Ay'];
    double? longG = _currentSensorValues['Longitudinal G'] 
        ?? _currentSensorValues['LongAccel_G'] 
        ?? _currentSensorValues['ax_g']
        ?? _currentSensorValues['Ax'];
    // Fallback to raw gyro (divided by sensitivity)
    if (latG == null) {
      double? gx = _currentSensorValues['Gyro_X'];
      if (gx != null) latG = gx / 131.0;
    }
    if (longG == null) {
      double? gy = _currentSensorValues['Gyro_Y'];
      if (gy != null) longG = gy / 131.0;
    }
    if (latG != null && longG != null) {
      _ggTrail.add(Offset(latG, longG));
      if (_ggTrail.length > 100) {
        _ggTrail.removeAt(0);
      }
    }
  }

  void updateLiveSensorValues(Map<String, dynamic> newValues) {
    _updateLiveSensorValuesInternal(newValues);
    notifyListeners();
  }

  void toggleOverlayChannel(String channel) {
    if (_selectedOverlayChannels.contains(channel)) {
      _selectedOverlayChannels.remove(channel);
    } else {
      if (_selectedOverlayChannels.length < 18) {
        _selectedOverlayChannels.add(channel);
      }
    }
    notifyListeners();
  }

  void clearOverlayChannels() {
    _selectedOverlayChannels.clear();
    notifyListeners();
  }

  void toggleAiSidebarMode() {
    _isAiSidebarMode = !_isAiSidebarMode;
    SettingsService().setIsAiSidebarMode(_isAiSidebarMode);
    notifyListeners();
  }
  
  void setAiSidebarMode(bool isAi) {
    if (_isAiSidebarMode != isAi) {
      _isAiSidebarMode = isAi;
      SettingsService().setIsAiSidebarMode(_isAiSidebarMode);
      notifyListeners();
    }
  }

  void setSidebarWidth(double width) {
    if (_sidebarWidth != width) {
      if (width < 200.0) width = 200.0;
      if (width > 600.0) width = 600.0;
      _sidebarWidth = width;
      notifyListeners();
    }
  }

  void setActiveTabName(String name) {
    _activeTabName = name;
    // Don't notify listeners just for this to avoid rebuild loops, it's just state for context.
  }

  void addChatMessage(ChatMessage msg) {
    _chatHistory.add(msg);
    notifyListeners();
  }

  String buildAiContext() {
    return """
ARION DAQ SESSION CONTEXT
Car: AR25 | Driver: ${SettingsService().driverName} #${SettingsService().driverNumber}
File: ${SettingsService().getSessionHistory().isNotEmpty ? SettingsService().getSessionHistory().first['filename'] : 'Current Session'} | Duration: ${_totalDurationMs / 1000}s
Sample Rate: ${_sampleRate.toStringAsFixed(1)}Hz | Samples: $_sampleCount

CHANNEL STATISTICS:
${_channelStats.entries.map((e) {
  final def = ParameterRegistry().getParameter(e.key);
  final label = def.displayName == e.key ? e.key : '${def.displayName} (${e.key})';
  final unitSuffix = def.unit.isNotEmpty ? ' ${def.unit}' : '';
  return '$label: min=${e.value['min']?.toStringAsFixed(2) ?? 'N/A'}$unitSuffix max=${e.value['max']?.toStringAsFixed(2) ?? 'N/A'}$unitSuffix avg=${e.value['avg']?.toStringAsFixed(2) ?? 'N/A'}$unitSuffix';
}).join('\n')}

DETECTED ALERT EVENTS:
${_alerts.map((a) => '${a['time'] / 1000}s: ${a['event']}').join('\n')}

CURRENT TAB: $_activeTabName
CURRENT REPLAY TIME: ${(_currentTimestampMs / 1000).toStringAsFixed(2)}s

You are an expert Formula Student data engineer for Team Arion AR25.
Analyze telemetry data and answer questions about driver performance,
car setup, and sensor anomalies. Be concise and precise.
Reference specific timestamps and values from the data.
Use engineering terminology appropriate for FSAE competition.
  """;
  }

  void loadLogData(List<Map<String, dynamic>> data, int durationMs, {String filename = 'LOG_1.CSV', String? filepath}) {
    _hasShownSmartDetection = false;
    _loadedLogData = data;
    _loadedFileName = filename;
    _totalDurationMs = durationMs;
    
    if (data.isNotEmpty) {
      MathChannelService().resetDerivatives();
      
      // Register unknown channels
      for (String key in data.first.keys) {
        if (key != 'Time_ms') {
          ParameterRegistry().getParameter(key);
        }
      }

      // Compute derived channels
      _computeDerivedChannelsForDataset();

      for (var item in _loadedLogData) {
        final Map<String, double> rawValues = {};
        item.forEach((key, val) {
          if (val is num) rawValues[key] = val.toDouble();
        });
        
        final derived = MathChannelService().evaluateAll(_customChannels, rawValues);
        item.addAll(derived);
      }

      _availableChannels = _loadedLogData.first.keys.where((k) => k != 'Time_ms' && _loadedLogData.first[k] is! String).toList();
      _availableChannels.sort();
    } else {
      _availableChannels = [];
    }
    
    _calculateStats();
    _generateAlerts();
    _generateHistograms();
    _buildCachedSpots();   // ← Performance: build once
    _buildCachedGGMetrics(); // ← Performance: compute max G once
    _buildChannelAnalysisCache(); // ← Performance: compute histograms & stats once
    _chatHistory.clear(); // Clear chat on new CSV
    
    // Save to history
    SettingsService().addSessionToHistory({
      'filename': filename,
      'filepath': filepath ?? filename,
      'date': DateTime.now().toIso8601String(),
      'duration': _totalDurationMs,
      'peak_tps': _maxTps ?? 0.0,
      'peak_brake': _maxBrake ?? 0.0,
      'samples': _sampleCount,
    });
    
    seekTo(0);
  }

  void clearSession() {
    _playbackTimer?.cancel();
    _isPlaying = false;
    _loadedLogData = [];
    _loadedFileName = 'None';
    _totalDurationMs = 0;
    _currentTimestampMs = 0;
    _availableChannels = [];
    _selectedOverlayChannels = [];
    _currentSensorValues = {};
    _cachedSpots.clear();
    _downsampledSpots.clear();
    _channelStats.clear();
    _channelAnalysisCache.clear();
    _alerts.clear();
    _ggTrail.clear();
    playbackTimeNotifier.value = 0;
    crosshairTimeNotifier.value = null;
    notifyListeners();
  }

  // ── Performance: Build FlSpot caches once on data load ──
  void _buildCachedSpots() {
    _cachedSpots.clear();
    _downsampledSpots.clear();
    if (_loadedLogData.isEmpty) return;

    final bool smooth = SettingsService().enableTelemetrySmoothing;

    // Build full-resolution (optionally smoothed) spots for each numeric channel
    for (String channel in _availableChannels) {
      final rawSpots = <FlSpot>[];
      for (var item in _loadedLogData) {
        final double t = (item['Time_ms'] as num).toDouble();
        final val = item[channel];
        if (val != null && val is num) {
          rawSpots.add(FlSpot(t, val.toDouble()));
        }
      }

      final spots = smooth && rawSpots.length >= 5 ? _applyMovingAverage(rawSpots, 5) : rawSpots;
      _cachedSpots[channel] = spots;

      // Downsample overview cache to ~700 crisp points
      if (spots.length > 700) {
        _downsampledSpots[channel] = _downsample(spots, 700);
      } else {
        _downsampledSpots[channel] = spots;
      }
    }
  }

  /// Centered moving average filter preserving endpoints cleanly.
  static List<FlSpot> _applyMovingAverage(List<FlSpot> data, int window) {
    final half = window ~/ 2;
    final result = List<FlSpot>.generate(data.length, (i) {
      final start = (i - half).clamp(0, data.length - 1);
      final end = (i + half).clamp(0, data.length - 1);
      double sum = 0;
      int count = 0;
      for (int k = start; k <= end; k++) {
        sum += data[k].y;
        count++;
      }
      return FlSpot(data[i].x, sum / count);
    });
    return result;
  }

  /// Slices full-resolution spots to [minX, maxX] with 1-sample boundary padding
  /// and downsamples only if the visible slice exceeds [maxPoints].
  List<FlSpot> getWindowSpots(String channel, double minX, double maxX, {int maxPoints = 650}) {
    final all = _cachedSpots[channel];
    if (all == null || all.isEmpty) return const [];
    if (minX <= all.first.x && maxX >= all.last.x) {
      return all.length > maxPoints ? (_downsampledSpots[channel] ?? _downsample(all, maxPoints)) : all;
    }

    // Binary search for start index
    int lo = 0, hi = all.length - 1;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (all[mid].x < minX) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    final int startIdx = (lo - 1).clamp(0, all.length - 1);

    // Binary search for end index
    lo = startIdx;
    hi = all.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (all[mid].x > maxX) {
        hi = mid - 1;
      } else {
        lo = mid;
      }
    }
    final int endIdx = (lo + 1).clamp(0, all.length - 1);
    if (endIdx < startIdx) return const [];

    final slice = all.sublist(startIdx, endIdx + 1);
    if (slice.length > maxPoints) {
      return _downsample(slice, maxPoints);
    }
    return slice;
  }

  /// Largest-Triangle-Three-Buckets downsampling
  static List<FlSpot> _downsample(List<FlSpot> data, int targetCount) {
    if (data.length <= targetCount) return data;
    
    List<FlSpot> result = [data.first];
    double bucketSize = (data.length - 2) / (targetCount - 2);
    
    int a = 0; // index of previously selected point
    
    for (int i = 1; i < targetCount - 1; i++) {
      int bucketStart = ((i - 1) * bucketSize).floor() + 1;
      int bucketEnd = (i * bucketSize).floor() + 1;
      if (bucketEnd > data.length - 1) bucketEnd = data.length - 1;
      
      // Average of next bucket for target
      int nextStart = bucketEnd;
      int nextEnd = ((i + 1) * bucketSize).floor() + 1;
      if (nextEnd > data.length - 1) nextEnd = data.length - 1;
      
      double avgX = 0, avgY = 0;
      int count = nextEnd - nextStart;
      if (count <= 0) count = 1;
      for (int j = nextStart; j < nextEnd && j < data.length; j++) {
        avgX += data[j].x;
        avgY += data[j].y;
      }
      avgX /= count;
      avgY /= count;
      
      // Find point in current bucket with max triangle area
      double maxArea = -1;
      int maxIdx = bucketStart;
      for (int j = bucketStart; j < bucketEnd && j < data.length; j++) {
        double area = ((data[a].x - avgX) * (data[j].y - data[a].y) -
                       (data[a].x - data[j].x) * (avgY - data[a].y)).abs() * 0.5;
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

  // ── Performance: Pre-compute G-G diagram metrics ──
  void _buildCachedGGMetrics() {
    _cachedMaxG = 0;
    if (_loadedLogData.isEmpty) {
      _cachedFrictionRadius = 2.0;
      return;
    }
    // Find lat/long channels
    String? latCh = _findGChannel(['lataccel_g', 'lat_g', 'lateral g', 'accel_y', 'lat']);
    String? longCh = _findGChannel(['longaccel_g', 'long_g', 'longitudinal g', 'accel_x', 'long']);
    if (latCh == null || longCh == null) {
      _cachedFrictionRadius = 2.0;
      return;
    }
    for (var row in _loadedLogData) {
      double lat = (row[latCh] as num?)?.toDouble() ?? 0;
      double lng = (row[longCh] as num?)?.toDouble() ?? 0;
      double g = math.sqrt(lat * lat + lng * lng);
      if (g > _cachedMaxG) _cachedMaxG = g;
    }
    _cachedFrictionRadius = math.max(2.0, _cachedMaxG * 1.1);
  }

  String? _findGChannel(List<String> keywords) {
    for (var kw in keywords) {
      for (var c in _availableChannels) {
        if (c.toLowerCase() == kw) return c;
      }
    }
    for (var kw in keywords) {
      for (var c in _availableChannels) {
        if (c.toLowerCase().contains(kw)) return c;
      }
    }
    return null;
  }
  
  void _calculateStats() {
    if (_loadedLogData.isEmpty) return;
    
    _sampleCount = _loadedLogData.length;
    final durationSec = _totalDurationMs / 1000.0;
    _sampleRate = (durationSec > 0 && _sampleCount > 1) ? _sampleCount / durationSec : 0.0;
    final sampleDt = _sampleRate > 0 ? (1.0 / _sampleRate) : 0.0;
    
    double sumTps = 0;
    double sumBrake = 0;
    double sumAngle = 0;
    
    int tpsCount = 0;
    int brakeCount = 0;
    int angleCount = 0;
    
    _maxTps = null; _minTps = null; _avgTps = null; _wotTime = 0;
    _maxBrake = null; _minBrake = null; _avgBrake = null; _brakeSpikeCount = 0;
    _maxAngle = null; _minAngle = null; _avgAngle = null; _rangeAngle = null;
    _maxSpeed = null;
    
    double wotThreshold = SettingsService().tpsWotThreshold;
    double brakeWarn = SettingsService().brakeWarningThreshold;

    _channelStats.clear();
    Map<String, double> sumMap = {};
    Map<String, int> countMap = {};

    for (var item in _loadedLogData) {
      for (var entry in item.entries) {
        if (entry.key == 'Time_ms' || entry.value == null) continue;
        if (entry.value is num) {
          double val = (entry.value as num).toDouble();
          if (!_channelStats.containsKey(entry.key)) {
            _channelStats[entry.key] = {'min': val, 'max': val};
            sumMap[entry.key] = 0;
            countMap[entry.key] = 0;
          }
          var stats = _channelStats[entry.key]!;
          if (val < stats['min']!) stats['min'] = val;
          if (val > stats['max']!) stats['max'] = val;
          sumMap[entry.key] = sumMap[entry.key]! + val;
          countMap[entry.key] = countMap[entry.key]! + 1;
        }
      }

      double? numAlias(List<String> keys) {
        for (final k in keys) {
          final v = item[k];
          if (v is num) return v.toDouble();
        }
        return null;
      }

      double? tps = numAlias(['TPS_Deg', 'tps_pct', 'Throttle_percent', 'Throttle_pc']);
      double? brake = numAlias(['Brake_Bar', 'FrontBrake_bar', 'FrontBrake']) ??
          (item['bps_front_kpa'] is num ? (item['bps_front_kpa'] as num).toDouble() / 100.0 : null);
      double? angle = numAlias(['Angle', 'Steering_Deg', 'steer_deg']);
      double? speed = numAlias(['speed_kmh', 'Wheel_Speed', 'Vehicle Speed', 'GPS_Speed', 'gps_speed_kmh']);
      if (speed != null && (_maxSpeed == null || speed > _maxSpeed!)) {
        _maxSpeed = speed;
      }
      
      if (tps != null) {
        if (_maxTps == null || tps > _maxTps!) _maxTps = tps;
        if (_minTps == null || tps < _minTps!) _minTps = tps;
        sumTps += tps;
        tpsCount++;
        if (tps >= wotThreshold) _wotTime += sampleDt;
      }
      
      if (brake != null) {
        if (_maxBrake == null || brake > _maxBrake!) _maxBrake = brake;
        if (_minBrake == null || brake < _minBrake!) _minBrake = brake;
        sumBrake += brake;
        brakeCount++;
        if (brake > brakeWarn) _brakeSpikeCount++;
      }
      
      if (angle != null) {
        if (_maxAngle == null || angle > _maxAngle!) _maxAngle = angle;
        if (_minAngle == null || angle < _minAngle!) _minAngle = angle;
        sumAngle += angle;
        angleCount++;
      }
    }

    sumMap.forEach((key, sum) {
      if (countMap[key]! > 0) {
        _channelStats[key]!['avg'] = sum / countMap[key]!;
      }
    });

    if (tpsCount > 0) _avgTps = sumTps / tpsCount;
    if (brakeCount > 0) _avgBrake = sumBrake / brakeCount;
    if (angleCount > 0) {
      _avgAngle = sumAngle / angleCount;
      _rangeAngle = (_maxAngle ?? 0) - (_minAngle ?? 0);
    }
  }

  void _buildChannelAnalysisCache() {
    _channelAnalysisCache.clear();
    if (_loadedLogData.isEmpty) return;

    final double dt = _sampleRate > 0 ? 1.0 / _sampleRate : 0.02;

    for (final channel in _availableChannels) {
      double minVal = double.infinity;
      double maxVal = double.negativeInfinity;
      double sum = 0;
      int count = 0;
      double prevV = 0.0;
      double totalDerivative = 0.0;

      for (final item in _loadedLogData) {
        final raw = item[channel];
        if (raw is num) {
          final v = raw.toDouble();
          if (v < minVal) minVal = v;
          if (v > maxVal) maxVal = v;
          sum += v;
          if (count > 0) {
            totalDerivative += (v - prevV).abs();
          }
          prevV = v;
          count++;
        }
      }
      if (count == 0) continue;

      final avg = sum / count;
      final hist = <String, double>{};
      if (maxVal > minVal && _sampleRate > 0) {
        final range = maxVal - minVal;
        final binSize = range / 10.0;
        if (binSize > 0) {
          for (final item in _loadedLogData) {
            final raw = item[channel];
            if (raw is num) {
              final v = raw.toDouble();
              int binIndex = ((v - minVal) / binSize).floor();
              if (binIndex >= 10) binIndex = 9;
              if (binIndex < 0) binIndex = 0;
              final binStart = minVal + (binIndex * binSize);
              final key = '${binStart.toStringAsFixed(1)}-${(binStart + binSize).toStringAsFixed(1)}';
              hist[key] = (hist[key] ?? 0.0) + dt;
            }
          }
        }
      }

      double varianceSum = 0;
      double timeInZone = 0;
      final threshold = maxVal * 0.8;
      for (final item in _loadedLogData) {
        final raw = item[channel];
        if (raw is num) {
          final v = raw.toDouble();
          varianceSum += (v - avg) * (v - avg);
          if (v >= threshold) timeInZone += dt;
        }
      }

      _channelAnalysisCache[channel] = {
        'min': minVal,
        'max': maxVal,
        'avg': avg,
        'range': maxVal - minVal,
        'histogram': hist,
        'stdDev': math.sqrt(varianceSum / count),
        'timeInZone': timeInZone,
        'aggression': totalDerivative / count,
      };
    }
  }

  void _computeDerivedChannelsForDataset() {
    if (_loadedLogData.isEmpty) return;
    
    final double durationSec = _totalDurationMs / 1000.0;
    final double sampleRate = (durationSec > 0 && _loadedLogData.length > 1)
        ? _loadedLogData.length / durationSec
        : 50.0;
    final double dt = sampleRate > 0 ? (1.0 / sampleRate) : 0.02;

    bool calcThrottleRate = SettingsService().getDerivedChannelToggle('Throttle Rate');
    bool calcBrakeRate = SettingsService().getDerivedChannelToggle('Brake Rate');
    bool calcTotalBrake = SettingsService().getDerivedChannelToggle('Total Brake Effort');
    bool calcBrakeBias = SettingsService().getDerivedChannelToggle('Brake Bias (Front %)');
    bool calcLongG = SettingsService().getDerivedChannelToggle('Longitudinal G');
    bool calcLatG = SettingsService().getDerivedChannelToggle('Lateral G');
    bool calcTotalG = SettingsService().getDerivedChannelToggle('Total G');
    bool calcJerk = SettingsService().getDerivedChannelToggle('Longitudinal Jerk');
    bool calcSpeed = SettingsService().getDerivedChannelToggle('Vehicle Speed');
    bool calcSpeedDiff = SettingsService().getDerivedChannelToggle('Wheel Speed Diff');
    bool calcPitch = SettingsService().getDerivedChannelToggle('Pitch Estimate');
    bool calcSuspComp = SettingsService().getDerivedChannelToggle('FL Compression');
    bool calcTireDiff = SettingsService().getDerivedChannelToggle('Tire Temp Diff (L-R)');
    bool calcTireRate = SettingsService().getDerivedChannelToggle('L Tire Heating Rate');
    bool calcBatDrop = SettingsService().getDerivedChannelToggle('Voltage Drop');
    bool calcState = SettingsService().getDerivedChannelToggle('Vehicle_State');

    final firstKeys = _loadedLogData.first.keys.toSet();
    final bool hasRawLongG = firstKeys.any(
      (k) => const {'Accel_X', 'Ax', 'LongAccel_G', 'LongAccel_', 'ax_g', 'Longitudinal G'}.contains(k),
    );
    final bool hasRawLatG = firstKeys.any(
      (k) => const {'Accel_Y', 'Ay', 'LatAccel_G', 'LatAccel_', 'ay_g', 'Lateral G'}.contains(k),
    );
    final bool hasRawSpeed = firstKeys.any(
      (k) => const {'Wheel_Speed', 'Vehicle_Speed', 'speed_kmh', 'GPS_Speed', 'gps_speed_kmh', 'Vehicle Speed'}.contains(k),
    );

    double maxBattery = 0.0;
    if (calcBatDrop) {
      for (var row in _loadedLogData) {
        final rawBat = row['Battery_V'] ?? row['battery_v'];
        if (rawBat is num && rawBat.toDouble() > maxBattery) {
          maxBattery = rawBat.toDouble();
        }
      }
    }
    
    Map<String, double> rhMeans = {};
    if (calcSuspComp) {
      for (String rh in ['RideHeight_FL', 'RideHeight_FR', 'RideHeight_RL', 'RideHeight_RR']) {
        double sum = 0;
        int count = 0;
        for (var row in _loadedLogData) {
          if (row[rh] != null) {
            sum += (row[rh] as num).toDouble();
            count++;
          }
        }
        rhMeans[rh] = count > 0 ? sum / count : 0.0;
      }
    }

    double? prevTps;
    double? prevBrake;
    double prevSpeed = 0;
    double? prevLongG;
    double? prevTireL;
    double? prevTireR;

    for (int i = 0; i < _loadedLogData.length; i++) {
      var row = _loadedLogData[i];
      
      double? getD(String k) => row[k] != null ? (row[k] as num).toDouble() : null;

      double? tps = getD('TPS_Deg') ?? getD('Throttle_percent') ?? getD('Throttle_pc') ?? getD('tps_pct');
      double? brakeF = getD('Brake_Bar') ??
          getD('FrontBrake_bar') ??
          getD('FrontBrake') ??
          (getD('bps_front_kpa') != null ? getD('bps_front_kpa')! / 100.0 : null);
      double? brakeR = getD('Brake_Rear') ??
          getD('RearBrake_bar') ??
          getD('RearBrake') ??
          (getD('bps_rear_kpa') != null ? getD('bps_rear_kpa')! / 100.0 : null);
      double? gyroY = getD('Gyro_Y') ?? getD('Gy');
      double? gyroZ = getD('Gyro_Z') ?? getD('Gz') ?? getD('YawRate_c') ?? getD('yaw_dps');
      double? accelX = getD('Accel_X') ?? getD('Ax') ?? getD('LongAccel_G') ?? getD('LongAccel_') ?? getD('ax_g');
      double? accelY = getD('Accel_Y') ?? getD('Ay') ?? getD('LatAccel_G') ?? getD('LatAccel_') ?? getD('ay_g');
      double? speedBase = getD('Wheel_Speed') ?? getD('Vehicle_Speed') ?? getD('speed_kmh');
      double? speedL = getD('Wheel_Speed_L') ?? getD('WheelLeft_kph') ?? getD('WheelLeft_') ?? getD('WheelLeft_Hz') ?? getD('wheel_fl_kmh');
      double? speedR = getD('Wheel_Speed_R') ?? getD('WheelRight_kph') ?? getD('WheelRight_') ?? getD('WheelRight_Hz') ?? getD('wheel_fr_kmh');

      if (calcThrottleRate && tps != null) {
        row['Throttle Rate'] = prevTps != null ? (tps - prevTps) / dt : 0.0;
        prevTps = tps;
      }
      if (calcBrakeRate && brakeF != null) {
        row['Brake Rate'] = prevBrake != null ? (brakeF - prevBrake) / dt : 0.0;
        prevBrake = brakeF;
      }
      if (calcTotalBrake && brakeF != null) {
        row['Total Brake Effort'] = brakeR != null ? (brakeF + brakeR) : brakeF;
      }
      if (calcBrakeBias && brakeF != null && brakeR != null) {
        final denom = brakeF + brakeR;
        row['Brake Bias (Front %)'] = denom > 0.001 ? (brakeF / denom) * 100.0 : 50.0;
      }
      
      double? speedToUse = speedBase;
      if (speedToUse == null && speedL != null && speedR != null) {
        speedToUse = (speedL + speedR) / 2.0;
      }
      if (calcSpeed && !hasRawSpeed && speedToUse != null) {
        row['Vehicle Speed'] = speedToUse;
      }
      if (calcSpeedDiff && speedL != null && speedR != null) {
        row['Wheel Speed Diff'] = (speedL - speedR).abs();
      }

      double? currentLongG = accelX;
      if (currentLongG == null && calcLongG) {
        if (gyroY != null) currentLongG = gyroY / 131.0;
        if (currentLongG == null && speedToUse != null) {
          double v1 = prevSpeed / 3.6;
          double v2 = speedToUse / 3.6;
          currentLongG = ((v2 - v1) / dt) / 9.81;
        }
        if (currentLongG != null && !hasRawLongG) {
          row['Longitudinal G'] = currentLongG;
        }
      }
      if (speedToUse != null) prevSpeed = speedToUse;
      
      double? currentLatG = accelY;
      if (calcLatG && currentLatG != null && !hasRawLatG) {
        row['Lateral G'] = currentLatG;
      }

      if (calcTotalG && currentLongG != null && currentLatG != null) {
        row['Total G'] = math.sqrt(currentLongG * currentLongG + currentLatG * currentLatG);
      }
      
      if (calcJerk && currentLongG != null) {
        row['Longitudinal Jerk'] = prevLongG != null ? (currentLongG - prevLongG) / dt : 0.0;
        prevLongG = currentLongG;
      }

      if (calcPitch) {
        double? fl = getD('RideHeight_FL');
        double? fr = getD('RideHeight_FR');
        if (fl != null && fr != null) {
           row['Pitch Estimate'] = math.atan2(fl - fr, 1200.0) * 180.0 / math.pi;
        }
      }

      if (calcSuspComp) {
        for (String rh in ['FL', 'FR', 'RL', 'RR']) {
          double? v = getD('RideHeight_$rh');
          if (v != null) row['$rh Compression'] = v - (rhMeans['RideHeight_$rh'] ?? 0);
        }
      }

      double? tL = getD('TireTemp_L_Obj') ?? getD('TireTempL_');
      double? tR = getD('TireTemp_R_Obj') ?? getD('TireTempRight_C');
      if (calcTireDiff && tL != null && tR != null) {
        row['Tire Temp Diff (L-R)'] = tL - tR;
      }
      if (calcTireRate) {
        if (tL != null) {
          row['L Tire Heating Rate'] = prevTireL != null ? (tL - prevTireL) / dt : 0.0;
          prevTireL = tL;
        }
        if (tR != null) {
          row['R Tire Heating Rate'] = prevTireR != null ? (tR - prevTireR) / dt : 0.0;
          prevTireR = tR;
        }
      }

      if (calcBatDrop) {
        double? bat = getD('Battery_V') ?? getD('battery_v');
        if (bat != null) {
          row['Voltage Drop'] = maxBattery - bat;
        }
      }
      
      if (calcState) {
        String state = 'STATIONARY';
        double s = speedToUse ?? 0;
        double t = tps ?? 0;
        double b = brakeF ?? 0;
        double z = gyroZ ?? 0;
        
        if (s < 2) {
          state = 'STATIONARY';
        } else if (b > 10 && z.abs() > 30) {
          state = 'COMBINED_BRAKE_CORNER';
        } else if (t > 60 && z.abs() > 30) {
          state = 'COMBINED_ACCEL_CORNER';
        } else if (b > 10 && t < 10) {
          state = 'BRAKING';
        } else if (t > 60 && b < 2) {
          state = 'ACCELERATING';
        } else if (z > 30) {
          state = 'CORNERING_L';
        } else if (z < -30) {
          state = 'CORNERING_R';
        } else if (t < 10 && b < 2 && s > 5) {
          state = 'COASTING';
        }
        row['Vehicle_State'] = state;
      }
    }
  }

  void reScanAlerts() {
    _generateAlerts();
    notifyListeners();
  }

  void _generateAlerts() {
    _alerts.clear();
    if (!_alertsEnabled) return;
    if (_loadedLogData.isEmpty) return;
    if (!SettingsService().enableAlertDetection) return;

    double warnBrake = SettingsService().brakeWarningThreshold;
    double dangerBrake = SettingsService().brakeDangerThreshold;
    double extremeSteer = SettingsService().steeringExtremeThreshold;
    double wotThreshold = SettingsService().tpsWotThreshold;
    
    double prevTps = 0.0;
    double prevTime = 0.0;
    double prevAngle = 0.0;
    bool wasWot = false;
    bool wasBraking = false;

    for (var item in _loadedLogData) {
      double t = item['Time_ms'] as double;
      double? brake = item['Brake_Bar'] as double?;
      double? angle = item['Angle'] as double?;
      double? tps = item['TPS_Deg'] as double?;
      double? gyroZ = item['Gyro_Z'] as double?;
      double? diff = item['Wheel Speed Diff'] as double?;

      if (brake != null) {
        if (brake > 5.0 && !wasBraking) {
          _alerts.add({'time': t, 'channel': 'Brake_Bar', 'event': 'BRAKE_APPLIED', 'value': brake, 'severity': 'info'});
          wasBraking = true;
        } else if (brake < 5.0 && wasBraking) {
          _alerts.add({'time': t, 'channel': 'Brake_Bar', 'event': 'BRAKE_RELEASED', 'value': brake, 'severity': 'info'});
          wasBraking = false;
        }

        if (brake > dangerBrake) {
          _alerts.add({'time': t, 'channel': 'Brake_Bar', 'event': 'DANGER SPIKE', 'value': brake, 'severity': 'danger'});
        } else if (brake > warnBrake) {
          _alerts.add({'time': t, 'channel': 'Brake_Bar', 'event': 'HEAVY_BRAKING', 'value': brake, 'severity': 'warning'});
        }
      }

      if (angle != null) {
        if (angle.abs() > extremeSteer) {
          _alerts.add({'time': t, 'channel': 'Angle', 'event': 'HARD CORNERING', 'value': angle, 'severity': 'warning'});
        }
        if ((angle - prevAngle).abs() / ((t - prevTime) / 1000.0) > 100.0 && t - prevTime > 0) {
          _alerts.add({'time': t, 'channel': 'Angle', 'event': 'RAPID_STEERING', 'value': angle, 'severity': 'warning'});
        }
        prevAngle = angle;
      }

      if (gyroZ != null && gyroZ.abs() > 50.0) {
         _alerts.add({'time': t, 'channel': 'Gyro_Z', 'event': 'HARD_CORNER', 'value': gyroZ, 'severity': 'warning'});
      }

      if (diff != null && diff > 5.0) {
         _alerts.add({'time': t, 'channel': 'Wheel Speed Diff', 'event': 'WHEEL_MISMATCH', 'value': diff, 'severity': 'warning'});
      }

      if (tps != null) {
        if (tps >= wotThreshold && !wasWot) {
          _alerts.add({'time': t, 'channel': 'TPS_Deg', 'event': 'FULL_THROTTLE', 'value': tps, 'severity': 'info'});
          wasWot = true;
        } else if (tps < wotThreshold) {
          wasWot = false;
        }

        if (prevTps > 60.0 && tps < 20.0 && (t - prevTime) < 500.0) {
          _alerts.add({'time': t, 'channel': 'TPS_Deg', 'event': 'LIFT_OFF', 'value': tps, 'severity': 'warning'});
        }
        
        // update prev for tps and time here for accurate rate calculation
        if (tps != prevTps) { // to not divide by small dt if identical sample
          prevTps = tps;
          prevTime = t;
        }
      }
    }
  }

  void _generateHistograms() {
    _tpsHistogram.clear();
    _brakeHistogram.clear();
    _steeringHistogram.clear();
    if (_loadedLogData.isEmpty || _sampleRate == 0) return;

    double timePerSample = 1.0 / _sampleRate;

    for (var item in _loadedLogData) {
      double? tps = (item['TPS_Deg'] as num?)?.toDouble() ?? (item['tps_pct'] as num?)?.toDouble();
      if (tps != null) {
        int bin = (tps / 10).floor() * 10;
        String key = '$bin-${bin + 10}°';
        _tpsHistogram[key] = (_tpsHistogram[key] ?? 0.0) + timePerSample;
      }

      double? brake = (item['Brake_Bar'] as num?)?.toDouble() ??
          (item['bps_front_kpa'] != null ? (item['bps_front_kpa'] as num).toDouble() / 100.0 : null);
      if (brake != null) {
        int bin = (brake / 5).floor() * 5;
        String key = '$bin-${bin + 5}bar';
        _brakeHistogram[key] = (_brakeHistogram[key] ?? 0.0) + timePerSample;
      }

      double? angle = (item['Angle'] as num?)?.toDouble();
      if (angle != null) {
        int bin = (angle / 20).floor() * 20;
        String key = '$bin-${bin + 20}°';
        _steeringHistogram[key] = (_steeringHistogram[key] ?? 0.0) + timePerSample;
      }
    }
  }

  void addRawSerialLog(String log) {
    _rawSerialLogs.add(log);
    if (_rawSerialLogs.length > 2000) {
      _rawSerialLogs.removeAt(0);
    }
    notifyListeners();
  }
  
  Future<void> setTheme(String themeId) async {
    final preset = ArionThemes.byId(themeId);
    _selectedThemeId = preset.id;
    if (!preset.isLight) {
      _lastDarkThemeId = preset.id;
    }
    RacingTheme.applyPreset(preset);
    await SettingsService().setSelectedThemeId(preset.id);
    notifyListeners();
  }

  Future<void> toggleLightMode() async {
    if (isLightMode) {
      await setTheme(_lastDarkThemeId);
    } else {
      await setTheme(ArionThemes.lightThemeId);
    }
  }

  void clearAlerts() {
    _alerts.clear();
    notifyListeners();
  }

  void toggleAlerts() {
    _alertsEnabled = !_alertsEnabled;
    if (_alertsEnabled) {
      _generateAlerts();
    } else {
      _alerts.clear();
    }
    notifyListeners();
  }
  
  void clearSerialLogs() {
    _rawSerialLogs.clear();
    notifyListeners();
  }
  
  void setPauseAutoScroll(bool pause) {
    _pauseAutoScroll = pause;
    notifyListeners();
  }
  
  Future<void> askAi(String text) async {
    final provider = SettingsService().aiProvider;
    
    String contextStr = buildAiContext();
    List<Map<String, String>> messages = _chatHistory
        .where((m) => m.role != 'error')
        .map((m) => {
          'role': (m.role == 'ai' || m.role == 'assistant') ? 'assistant' : 'user',
          'content': m.content,
        }).toList();

    addChatMessage(ChatMessage(role: 'user', content: text, model: provider, timestamp: DateTime.now()));
    
    _isAiLoading = true;
    notifyListeners();

    String response = await AiService.ask('', contextStr, messages, text);
    
    if (response.startsWith("Error")) {
      addChatMessage(ChatMessage(role: 'error', content: response, model: provider, timestamp: DateTime.now()));
    } else {
      addChatMessage(ChatMessage(role: 'assistant', content: response, model: provider, timestamp: DateTime.now()));
    }
    
    _isAiLoading = false;
    notifyListeners();
  }

  @override
  void notifyListeners() {
    if (!_disposed) {
      super.notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _playbackTimer?.cancel();
    crosshairTimeNotifier.dispose();
    playbackTimeNotifier.dispose();
    super.dispose();
  }
}
