import 'package:flutter/material.dart';

import '../models/pit_sync_models.dart';
import '../services/pit_sync_client.dart';
import '../services/pit_sync_platform_service.dart';
import '../services/pit_sync_storage_service.dart';

class PitSyncProvider extends ChangeNotifier {
  static const String notConnectedMessage =
      'Not connected to the car. On the display press PIT SYNC, then join Wi-Fi ARION_DAQ.';

  final PitSyncStorageService storage;
  final PitSyncPlatformService platform;
  late final PitSyncClient client;

  PitSyncConnectionState _connectionState = PitSyncConnectionState.disconnected;
  String? _statusMessage;
  String? _errorMessage;
  bool _isFetchingList = false;
  bool _isSyncing = false;
  bool _isConnectingWifi = false;

  List<RemoteFileEntry> _remoteFiles = [];
  List<PitSyncSessionGroup> _sessionGroups = [];
  final Set<String> _selectedFileNames = {};
  Map<String, LocalFileIndexEntry> _downloadedMatches = {};
  Map<String, int> _partialSizes = {};

  List<LocalSessionBundle> _localSessions = [];
  List<LocalFileIndexEntry> _otherLocalFiles = [];

  PitSyncTransferProgress? _transferProgress;
  final List<PitSyncDebugLogEntry> _debugLogs = [];

  PitSyncCancelToken? _cancelToken;
  List<RemoteFileEntry> _lastFailedQueue = [];

  PitSyncProvider({
    PitSyncStorageService? storage,
    PitSyncPlatformService? platform,
    String baseUrl = PitSyncClient.defaultBaseUrl,
  })  : storage = storage ?? PitSyncStorageService(),
        platform = platform ?? PitSyncPlatformService() {
    client = PitSyncClient(
      baseUrl: baseUrl,
      storage: this.storage,
      onLog: _appendLog,
    );
    this.platform.setWifiLostCallback(_handleWifiLostFromNative);
    loadLocalSessions();
  }

  PitSyncConnectionState get connectionState => _connectionState;
  String? get statusMessage => _statusMessage;
  String? get errorMessage => _errorMessage;
  bool get isFetchingList => _isFetchingList;
  bool get isSyncing => _isSyncing;
  List<RemoteFileEntry> get remoteFiles => List.unmodifiable(_remoteFiles);
  List<PitSyncSessionGroup> get sessionGroups => List.unmodifiable(_sessionGroups);
  Set<String> get selectedFileNames => Set.unmodifiable(_selectedFileNames);
  Map<String, LocalFileIndexEntry> get downloadedMatches => Map.unmodifiable(_downloadedMatches);
  Map<String, int> get partialSizes => Map.unmodifiable(_partialSizes);
  List<LocalSessionBundle> get localSessions => List.unmodifiable(_localSessions);
  List<LocalFileIndexEntry> get otherLocalFiles => List.unmodifiable(_otherLocalFiles);
  PitSyncTransferProgress? get transferProgress => _transferProgress;
  List<PitSyncDebugLogEntry> get debugLogs => List.unmodifiable(_debugLogs);
  bool get hasRetryableQueue => _lastFailedQueue.isNotEmpty;

  int get newFileCount =>
      _remoteFiles.where((f) => !_downloadedMatches.containsKey(f.name)).length;

  int get newBytesCount => _remoteFiles
      .where((f) => !_downloadedMatches.containsKey(f.name))
      .fold<int>(0, (sum, f) => sum + f.size);

  void _appendLog(PitSyncDebugLogEntry entry) {
    _debugLogs.add(entry);
    if (_debugLogs.length > 500) {
      _debugLogs.removeRange(0, _debugLogs.length - 500);
    }
    notifyListeners();
  }

  void clearDebugLogs() {
    _debugLogs.clear();
    notifyListeners();
  }

  Future<void> loadLocalSessions() async {
    try {
      _localSessions = await storage.listLocalSessions();
      _otherLocalFiles = await storage.listOtherLocalFiles();
      await _refreshMatchState();
      notifyListeners();
    } catch (e) {
      _appendLog(PitSyncDebugLogEntry(
        timestamp: DateTime.now(),
        method: 'LOCAL',
        url: 'sessions/index.json',
        message: 'Failed to load local sessions: $e',
        isError: true,
      ));
    }
  }

  Future<void> _refreshMatchState() async {
    final matches = <String, LocalFileIndexEntry>{};
    final partials = <String, int>{};
    for (final remote in _remoteFiles) {
      final m = await storage.findMatchingEntry(remote);
      if (m != null) {
        matches[remote.name] = m;
      } else {
        final partSize = await storage.getPartFileSize(remote.name);
        if (partSize > 0 && partSize < remote.size) {
          partials[remote.name] = partSize;
        }
      }
    }
    _downloadedMatches = matches;
    _partialSizes = partials;
  }

  static List<PitSyncSessionGroup> groupRemoteFiles(List<RemoteFileEntry> files) {
    final Map<int, List<RemoteFileEntry>> bySession = {};
    final List<RemoteFileEntry> others = [];

    for (final f in files) {
      final num = f.sessionNumber;
      if (num != null) {
        bySession.putIfAbsent(num, () => []).add(f);
      } else {
        others.add(f);
      }
    }

    final sessionNumbers = bySession.keys.toList()..sort((a, b) => b.compareTo(a));
    final groups = <PitSyncSessionGroup>[];

    for (final num in sessionNumbers) {
      final sessionFiles = bySession[num]!;
      RemoteFileEntry? dataFile;
      RemoteFileEntry? eventsFile;
      final extra = <RemoteFileEntry>[];
      for (final f in sessionFiles) {
        if (f.isSessionDataFile) {
          dataFile = f;
        } else if (f.isSessionEventsFile) {
          eventsFile = f;
        } else {
          extra.add(f);
        }
      }
      groups.add(PitSyncSessionGroup(
        groupId: 'S${num.toString().padLeft(4, '0')}',
        sessionNumber: num,
        dataFile: dataFile,
        eventsFile: eventsFile,
        otherFiles: extra,
      ));
    }

    if (others.isNotEmpty) {
      others.sort((a, b) => a.name.compareTo(b.name));
      groups.add(PitSyncSessionGroup(
        groupId: 'CARD FILES',
        otherFiles: others,
      ));
    }

    return groups;
  }

  /// Connects to `ARION_DAQ` (native on Android, manual reachability check on Windows)
  /// and fetches `GET /api/files` with a 10 s timeout.
  Future<void> connectAndFetchFiles() async {
    if (_isSyncing || _isFetchingList) return;

    _connectionState = PitSyncConnectionState.connecting;
    _errorMessage = null;
    _statusMessage = platform.isAndroid
        ? 'Joining Wi-Fi ARION_DAQ...'
        : 'Checking car connection at 192.168.4.1...';
    notifyListeners();

    if (platform.isAndroid) {
      _isConnectingWifi = true;
      WifiConnectResult wifiRes;
      try {
        wifiRes = await platform.connectToCarWifi();
      } finally {
        _isConnectingWifi = false;
      }

      if (!wifiRes.connected) {
        _connectionState = PitSyncConnectionState.error;
        _statusMessage = null;
        _errorMessage = wifiRes.message ?? notConnectedMessage;
        _appendLog(PitSyncDebugLogEntry(
          timestamp: DateTime.now(),
          method: 'WIFI',
          url: PitSyncPlatformService.defaultSsid,
          message: _errorMessage!,
          isError: true,
        ));
        notifyListeners();
        return;
      }
      _appendLog(PitSyncDebugLogEntry(
        timestamp: DateTime.now(),
        method: 'WIFI',
        url: PitSyncPlatformService.defaultSsid,
        message: 'Connected & bound process to car Wi-Fi',
      ));
    }

    await refreshFileList();
  }

  Future<void> refreshFileList() async {
    if (_isSyncing || _isFetchingList) return;
    _isFetchingList = true;
    _errorMessage = null;
    _statusMessage = 'Checking car logger (/api/files)...';
    notifyListeners();

    try {
      final files = await client.fetchFiles();
      _remoteFiles = files;
      _sessionGroups = groupRemoteFiles(files);
      await _refreshMatchState();

      // Pre-select files not yet downloaded with the same name & size.
      _selectedFileNames
        ..clear()
        ..addAll(
          _remoteFiles
              .where((f) => !_downloadedMatches.containsKey(f.name))
              .map((f) => f.name),
        );

      _connectionState = PitSyncConnectionState.connected;
      _statusMessage = files.isEmpty
          ? 'Connected to ARION_DAQ (SD card is empty)'
          : 'Connected to ARION_DAQ (${files.length} file(s))';
      _errorMessage = null;
    } catch (e) {
      _connectionState = PitSyncConnectionState.error;
      _statusMessage = null;
      _errorMessage = _buildReachabilityErrorMessage(e);
    } finally {
      _isFetchingList = false;
      notifyListeners();
    }
  }

  String _buildReachabilityErrorMessage(Object error) {
    if (error is PitSyncHttpException) {
      return 'Car logger returned HTTP ${error.statusCode}: ${error.message}';
    }
    if (platform.isWindows) {
      return 'Connect to ARION_DAQ Wi-Fi. $notConnectedMessage';
    }
    return notConnectedMessage;
  }

  void toggleFileSelection(String fileName, bool selected) {
    if (selected) {
      _selectedFileNames.add(fileName);
    } else {
      _selectedFileNames.remove(fileName);
    }
    notifyListeners();
  }

  void toggleSessionSelection(PitSyncSessionGroup group, bool selected) {
    for (final f in group.allFiles) {
      if (selected) {
        _selectedFileNames.add(f.name);
      } else {
        _selectedFileNames.remove(f.name);
      }
    }
    notifyListeners();
  }

  void selectNewFilesOnly() {
    _selectedFileNames
      ..clear()
      ..addAll(
        _remoteFiles
            .where((f) => !_downloadedMatches.containsKey(f.name))
            .map((f) => f.name),
      );
    notifyListeners();
  }

  void clearSelection() {
    _selectedFileNames.clear();
    notifyListeners();
  }

  /// Syncs every remote file not already stored locally with the same name and size,
  /// one at a time, newest session first.
  Future<void> syncNew() async {
    final queue = _orderedFilesFromGroups()
        .where((f) => !_downloadedMatches.containsKey(f.name))
        .toList();
    if (queue.isEmpty) {
      _statusMessage = 'All files on the car are already downloaded.';
      _errorMessage = null;
      notifyListeners();
      return;
    }
    await _runDownloadQueue(queue);
  }

  Future<void> downloadSelected() async {
    final queue = _orderedFilesFromGroups()
        .where((f) => _selectedFileNames.contains(f.name))
        .toList();
    if (queue.isEmpty) {
      _errorMessage = 'Select at least one file to download.';
      notifyListeners();
      return;
    }
    await _runDownloadQueue(queue);
  }

  Future<void> retryLastAction() async {
    if (_lastFailedQueue.isNotEmpty) {
      final queue = List<RemoteFileEntry>.from(_lastFailedQueue);
      await _runDownloadQueue(queue);
    } else {
      await connectAndFetchFiles();
    }
  }

  List<RemoteFileEntry> _orderedFilesFromGroups() {
    final ordered = <RemoteFileEntry>[];
    for (final group in _sessionGroups) {
      ordered.addAll(group.allFiles);
    }
    return ordered;
  }

  Future<void> _runDownloadQueue(List<RemoteFileEntry> queue) async {
    if (_isSyncing) return;

    _isSyncing = true;
    _errorMessage = null;
    _lastFailedQueue = [];
    final cancelToken = PitSyncCancelToken();
    _cancelToken = cancelToken;

    final totalFiles = queue.length;
    final totalBytesAll = queue.fold<int>(0, (sum, f) => sum + f.size);
    int completedFiles = 0;
    int completedBytesBeforeCurrent = 0;

    await platform.setKeepScreenOn(true);
    notifyListeners();

    try {
      for (int i = 0; i < queue.length; i++) {
        if (cancelToken.isCancelled) {
          throw const PitSyncCancelledException();
        }
        final file = queue[i];
        _statusMessage = 'Downloading ${file.name} (${i + 1}/$totalFiles)...';
        _transferProgress = PitSyncTransferProgress(
          currentFileName: file.name,
          fileBytesReceived: _partialSizes[file.name] ?? 0,
          fileTotalBytes: file.size,
          speedBytesPerSec: 0,
          completedFiles: completedFiles,
          totalFiles: totalFiles,
          overallBytesReceived: completedBytesBeforeCurrent + (_partialSizes[file.name] ?? 0),
          overallTotalBytes: totalBytesAll,
          isResuming: (_partialSizes[file.name] ?? 0) > 0,
          resumeOffsetBytes: _partialSizes[file.name] ?? 0,
        );
        notifyListeners();

        try {
          await client.downloadFile(
            fileName: file.name,
            expectedListSize: file.size,
            cancelToken: cancelToken,
            onProgress: ({
              required int bytesReceived,
              required int totalBytes,
              required double speedBytesPerSec,
              required bool isResuming,
              required int resumeOffsetBytes,
              required int attempt,
              required int maxAttempts,
            }) {
              _transferProgress = PitSyncTransferProgress(
                currentFileName: file.name,
                fileBytesReceived: bytesReceived,
                fileTotalBytes: totalBytes > 0 ? totalBytes : file.size,
                speedBytesPerSec: speedBytesPerSec,
                completedFiles: completedFiles,
                totalFiles: totalFiles,
                overallBytesReceived: completedBytesBeforeCurrent + bytesReceived,
                overallTotalBytes: totalBytesAll,
                isResuming: isResuming,
                resumeOffsetBytes: resumeOffsetBytes,
                attempt: attempt,
                maxAttempts: maxAttempts,
              );
              notifyListeners();
            },
          );
        } catch (e) {
          _lastFailedQueue = queue.sublist(i);
          rethrow;
        }

        completedFiles++;
        completedBytesBeforeCurrent += file.size;
        _selectedFileNames.remove(file.name);
        await loadLocalSessions();
      }

      _lastFailedQueue = [];
      _transferProgress = null;
      _statusMessage = 'Synced $completedFiles file(s) successfully.';
      _errorMessage = null;
    } on PitSyncCancelledException {
      _transferProgress = null;
      _statusMessage = 'Download cancelled. Partial .part data kept for resume.';
    } catch (e) {
      _transferProgress = null;
      _statusMessage = null;
      if (e is PitSyncHttpException && e.statusCode == 404) {
        _errorMessage = 'File is missing on the car card (404 open failed). Refresh the file list and retry.';
      } else if (e is PitSyncHttpException && e.statusCode == 504) {
        _errorMessage = 'Car data logger did not respond (504 mediator timeout). Tap Retry to resume.';
      } else if (e is PitSyncDownloadVerificationException) {
        _errorMessage =
            'Transfer interrupted for ${e.fileName} (${e.bytesReceived}/${e.expectedBytes ?? '?'} B). Tap Retry to resume.';
      } else {
        _errorMessage = 'Sync error: $e';
      }
    } finally {
      _isSyncing = false;
      _cancelToken = null;
      await platform.setKeepScreenOn(false);
      await _refreshMatchState();
      notifyListeners();
    }
  }

  void cancelSync() {
    _cancelToken?.cancel();
  }

  Future<void> disconnect() async {
    _cancelToken?.cancel();
    await platform.setKeepScreenOn(false);
    await platform.disconnectCarWifi();
    _connectionState = PitSyncConnectionState.disconnected;
    _statusMessage = 'Disconnected from car Wi-Fi.';
    _errorMessage = null;
    _transferProgress = null;
    notifyListeners();
  }

  void _handleWifiLostFromNative() {
    if (_isSyncing) {
      _cancelToken?.cancel();
    }
    _connectionState = PitSyncConnectionState.error;
    _statusMessage = null;
    _errorMessage = 'ARION_DAQ Wi-Fi disappeared (PIT SYNC ended on display or out of range).';
    _appendLog(PitSyncDebugLogEntry(
      timestamp: DateTime.now(),
      method: 'WIFI',
      url: PitSyncPlatformService.defaultSsid,
      message: _errorMessage!,
      isError: true,
    ));
    notifyListeners();
  }

  /// Stops active transfers cleanly when the app goes to background (keeping `.part` for resume).
  void handleAppLifecycleState(AppLifecycleState state) {
    if (_isConnectingWifi) return;
    if ((state == AppLifecycleState.paused || state == AppLifecycleState.detached) && _isSyncing) {
      _appendLog(PitSyncDebugLogEntry(
        timestamp: DateTime.now(),
        method: 'APP',
        url: 'lifecycle',
        message: 'App backgrounded during download — stopping cleanly (preserving .part for resume)',
      ));
      cancelSync();
      platform.setKeepScreenOn(false);
    } else if (state == AppLifecycleState.resumed) {
      loadLocalSessions();
    }
  }

  @override
  void dispose() {
    _cancelToken?.cancel();
    platform.setKeepScreenOn(false);
    platform.disconnectCarWifi();
    super.dispose();
  }
}
