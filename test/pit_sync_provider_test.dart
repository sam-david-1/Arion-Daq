import 'dart:convert';
import 'dart:io';

import 'package:arion_daq/models/pit_sync_models.dart';
import 'package:arion_daq/services/pit_sync_platform_service.dart';
import 'package:arion_daq/services/pit_sync_storage_service.dart';
import 'package:arion_daq/state/pit_sync_provider.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeManualPlatform extends PitSyncPlatformService {
  bool keepScreenOn = false;

  @override
  bool get isAndroid => false;

  @override
  bool get isWindows => true;

  @override
  Future<WifiConnectResult> connectToCarWifi({
    String ssid = PitSyncPlatformService.defaultSsid,
    String password = PitSyncPlatformService.defaultPassphrase,
    int timeoutMs = 25000,
  }) async {
    return const WifiConnectResult(connected: true, isManualPlatform: true);
  }

  @override
  Future<void> setKeepScreenOn(bool enabled) async {
    keepScreenOn = enabled;
  }
}

void main() {
  late Directory tempRoot;
  late PitSyncStorageService storage;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('pit_sync_provider_test_');
    storage = PitSyncStorageService(
      rootDirProvider: () async => tempRoot,
      nowProvider: () => DateTime.utc(2026, 12, 16, 15, 0, 0),
    );
  });

  tearDown(() async {
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  test('groups sessions and syncNew downloads missing files newest session first', () async {
    final downloadedOrder = <String>[];
    final filesPayload = <String, List<int>>{
      'S0009.CSV': utf8.encode('# session 9, start 2026-12-16T08:00:00Z\r\nt_ms\r\n0\r\n'),
      'S0009E.CSV': utf8.encode('type,t_ms,utc_ms,text\r\nNOTE,0,,OLD\r\n'),
      'S0012.CSV': utf8.encode('# session 12, start 2026-12-16T09:41:07Z\r\nt_ms\r\n0\r\n'),
      'S0012E.CSV': utf8.encode('type,t_ms,utc_ms,text\r\nNOTE,0,,NEW\r\n'),
      'CONFIG.TXT': utf8.encode('rate=50\r\n'),
    };

    // Pre-seed S0009.CSV with exact matching size so syncNew skips it.
    final prePart = await storage.getPartFile('S0009.CSV');
    await prePart.writeAsBytes(filesPayload['S0009.CSV']!, flush: true);
    await storage.promotePartFile(
      fileName: 'S0009.CSV',
      expectedSize: filesPayload['S0009.CSV']!.length,
    );

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      if (req.uri.path == '/api/files') {
        final list = filesPayload.entries
            .map((e) => {'name': e.key, 'size': e.value.length})
            .toList();
        req.response.statusCode = 200;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode(list));
      } else if (req.uri.path == '/api/download') {
        final name = req.uri.queryParameters['file']!;
        downloadedOrder.add(name);
        final bytes = filesPayload[name]!;
        req.response.statusCode = 200;
        req.response.headers.set('Accept-Ranges', 'bytes');
        req.response.headers.contentLength = bytes.length;
        req.response.add(bytes);
      }
      await req.response.close();
    });

    final platform = _FakeManualPlatform();
    final provider = PitSyncProvider(
      storage: storage,
      platform: platform,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    await provider.connectAndFetchFiles();
    expect(provider.connectionState, PitSyncConnectionState.connected);
    expect(provider.sessionGroups.length, 3);
    expect(provider.sessionGroups[0].groupId, 'S0012');
    expect(provider.sessionGroups[1].groupId, 'S0009');
    expect(provider.sessionGroups[2].groupId, 'CARD FILES');
    expect(provider.downloadedMatches.containsKey('S0009.CSV'), isTrue);
    expect(provider.newFileCount, 4);

    await provider.syncNew();
    expect(provider.errorMessage, isNull);
    expect(provider.newFileCount, 0);
    expect(platform.keepScreenOn, isFalse);

    // Newest session S0012 must be downloaded before older S0009E.CSV and CONFIG.TXT.
    expect(downloadedOrder, ['S0012E.CSV', 'S0012.CSV', 'S0009E.CSV', 'CONFIG.TXT']);

    provider.dispose();
    await server.close(force: true);
  });

  test('shows clear Connect to ARION_DAQ Wi-Fi error on Windows when car is unreachable', () async {
    // Bind and immediately close an ephemeral port so connect fails fast without hitting 192.168.4.1.
    final closedServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final unusedPort = closedServer.port;
    await closedServer.close(force: true);

    final provider = PitSyncProvider(
      storage: storage,
      platform: _FakeManualPlatform(),
      baseUrl: 'http://127.0.0.1:$unusedPort',
    );

    await provider.connectAndFetchFiles();
    expect(provider.connectionState, PitSyncConnectionState.error);
    expect(provider.errorMessage, contains('Connect to ARION_DAQ Wi-Fi'));
    expect(provider.errorMessage, contains('PIT SYNC'));
    expect(provider.debugLogs, isNotEmpty);

    provider.dispose();
  });
}
