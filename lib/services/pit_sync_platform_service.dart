import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

class WifiConnectResult {
  final bool connected;
  final bool isManualPlatform;
  final String? message;

  const WifiConnectResult({
    required this.connected,
    this.isManualPlatform = false,
    this.message,
  });
}

/// Abstracts Android native Wi-Fi binding / wakelock / FileProvider sharing
/// and Windows manual-connect / directory-save fallbacks.
class PitSyncPlatformService {
  static const String defaultSsid = 'ARION_DAQ';
  static const String defaultPassphrase = 'arion390';
  static const MethodChannel _channel = MethodChannel('com.arion.daq/pit_sync');

  bool get isAndroid => !kIsWeb && Platform.isAndroid;
  bool get isWindows => !kIsWeb && Platform.isWindows;

  void setWifiLostCallback(VoidCallback? onWifiLost) {
    if (!isAndroid) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onWifiLost') {
        onWifiLost?.call();
      }
    });
  }

  /// On Android: joins `ARION_DAQ` via `WifiNetworkSpecifier` / `ConnectivityManager.requestNetwork`
  /// and binds the process network so requests bypass mobile data.
  /// On Windows: returns manual-fallback so the app directly probes `http://192.168.4.1/api/files`.
  Future<WifiConnectResult> connectToCarWifi({
    String ssid = defaultSsid,
    String password = defaultPassphrase,
    int timeoutMs = 25000,
  }) async {
    if (!isAndroid) {
      return const WifiConnectResult(
        connected: true,
        isManualPlatform: true,
        message: 'Connect your PC to ARION_DAQ Wi-Fi, then check connection.',
      );
    }

    try {
      final raw = await _channel.invokeMethod<dynamic>('connectToCarWifi', {
        'ssid': ssid,
        'password': password,
        'timeoutMs': timeoutMs,
      });
      if (raw is Map) {
        final connected = raw['connected'] == true;
        final message = raw['message']?.toString();
        return WifiConnectResult(connected: connected, message: message);
      }
      return const WifiConnectResult(connected: false, message: 'Unexpected Wi-Fi response.');
    } on PlatformException catch (e) {
      return WifiConnectResult(
        connected: false,
        message: e.message ?? 'Failed to connect to $ssid Wi-Fi.',
      );
    }
  }

  Future<void> disconnectCarWifi() async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod('disconnectCarWifi');
    } catch (_) {}
  }

  Future<bool> isBoundToCarWifi() async {
    if (!isAndroid) return false;
    try {
      final res = await _channel.invokeMethod<bool>('isBoundToCarWifi');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> setKeepScreenOn(bool enabled) async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod('setKeepScreenOn', {'enabled': enabled});
    } catch (_) {}
  }

  /// Exports or shares raw CSV files.
  ///
  /// - Android: opens the native system share sheet via `FileProvider`.
  /// - Windows: prompts for a destination folder and writes exact raw copies.
  Future<String?> exportOrShareRawFiles({
    required List<String> filePaths,
    String subject = 'ARION DAQ Raw Telemetry',
  }) async {
    final existingPaths = filePaths.where((path) => File(path).existsSync()).toList();
    if (existingPaths.isEmpty) {
      throw Exception('No local files found to export.');
    }

    if (isAndroid) {
      await _channel.invokeMethod('shareFiles', {
        'paths': existingPaths,
        'subject': subject,
      });
      return 'Opened share sheet for ${existingPaths.length} file(s)';
    }

    final outputDir = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Select export folder for raw CSV files',
    );
    if (outputDir == null) return null;

    for (final srcPath in existingPaths) {
      final fileName = p.basename(srcPath);
      final destPath = p.join(outputDir, fileName);
      await File(srcPath).copy(destPath);
    }
    return 'Exported ${existingPaths.length} file(s) to $outputDir';
  }
}
