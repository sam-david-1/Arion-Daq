import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:arion_daq/services/pit_sync_client.dart';
import 'package:arion_daq/services/pit_sync_storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempRoot;
  late PitSyncStorageService storage;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('pit_sync_dl_test_');
    storage = PitSyncStorageService(
      rootDirProvider: () async => tempRoot,
      nowProvider: () => DateTime.utc(2026, 12, 16, 10, 0, 0),
    );
  });

  tearDown(() async {
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  test('validates filenames locally before calling the API', () async {
    int requestCount = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) {
      requestCount++;
      req.response.close();
    });

    final client = PitSyncClient(
      baseUrl: 'http://127.0.0.1:${server.port}',
      storage: storage,
    );

    for (final bad in ['', 'too_long_filename.csv', '../S0001.CSV', 'S00..CSV', 'bad/name.csv', 'bad name.csv']) {
      await expectLater(
        client.downloadFile(fileName: bad),
        throwsA(isA<PitSyncValidationException>()),
      );
    }
    expect(requestCount, 0);

    await server.close(force: true);
  });

  test('fails download verification when byte count is shorter than Content-Length', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      if (req.uri.path == '/api/download') {
        // Claim 1000 bytes, send only 400 bytes, then abruptly destroy socket (no Accept-Ranges).
        final socket = await req.response.detachSocket(writeHeaders: false);
        socket.add(ascii.encode(
          'HTTP/1.1 200 OK\r\n'
          'Content-Type: text/csv\r\n'
          'Content-Length: 1000\r\n'
          'Connection: close\r\n\r\n',
        ));
        socket.add(List<int>.filled(400, 65)); // 400 'A' bytes
        await socket.flush();
        socket.destroy();
      } else {
        req.response.statusCode = 404;
        await req.response.close();
      }
    });

    final client = PitSyncClient(
      baseUrl: 'http://127.0.0.1:${server.port}',
      storage: storage,
      maxDownloadAttempts: 2,
      retryDelay504: const Duration(milliseconds: 10),
    );

    await expectLater(
      client.downloadFile(fileName: 'S0012.CSV', expectedListSize: 1000),
      throwsA(isA<PitSyncDownloadVerificationException>()),
    );

    // Partial file without Accept-Ranges must be deleted, and final file must not exist.
    expect(await storage.getPartFileSize('S0012.CSV'), 0);
    expect((await storage.loadIndex()).isEmpty, isTrue);

    await server.close(force: true);
  });

  test('resumes dropped transfer from .part size using Range: bytes=N- and 206 Partial Content', () async {
    final payloadText = '# ARION DAQ session 12, start 2026-12-16T09:41:07Z, 50 Hz\r\n'
        't_ms,speed_kmh\r\n'
        '${List.generate(60, (i) => '${i * 20},${30.0 + i * 0.5}\r\n').join()}';
    final fullPayload = utf8.encode(payloadText);
    final totalLen = fullPayload.length;
    final splitPoint = (totalLen * 0.45).round();
    final receivedRanges = <String?>[];
    int attempt = 0;

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      if (req.uri.path != '/api/download') {
        req.response.statusCode = 404;
        await req.response.close();
        return;
      }
      attempt++;
      final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
      receivedRanges.add(rangeHeader);

      if (attempt == 1 && rangeHeader == null) {
        // First attempt: advertise Accept-Ranges: bytes, write splitPoint bytes, drop connection.
        final socket = await req.response.detachSocket(writeHeaders: false);
        socket.add(ascii.encode(
          'HTTP/1.1 200 OK\r\n'
          'Content-Type: text/csv\r\n'
          'Accept-Ranges: bytes\r\n'
          'Content-Length: $totalLen\r\n'
          'Connection: close\r\n\r\n',
        ));
        socket.add(Uint8List.sublistView(Uint8List.fromList(fullPayload), 0, splitPoint));
        await socket.flush();
        socket.destroy();
      } else {
        // Second attempt: verify Range header starts at splitPoint and send 206 remainder.
        final start = int.parse(RegExp(r'bytes=(\d+)-').firstMatch(rangeHeader!)!.group(1)!);
        final remaining = fullPayload.sublist(start);
        req.response.statusCode = 206;
        req.response.headers.set('Accept-Ranges', 'bytes');
        req.response.headers.set('Content-Range', 'bytes $start-${totalLen - 1}/$totalLen');
        req.response.headers.contentLength = remaining.length;
        req.response.add(remaining);
        await req.response.close();
      }
    });

    final client = PitSyncClient(
      baseUrl: 'http://127.0.0.1:${server.port}',
      storage: storage,
      maxDownloadAttempts: 3,
    );

    final entry = await client.downloadFile(
      fileName: 'S0012.CSV',
      expectedListSize: totalLen,
    );

    expect(attempt, 2);
    expect(receivedRanges, [null, 'bytes=$splitPoint-']);
    expect(entry.size, totalLen);
    expect(entry.carDate, '2026-12-16');

    final savedBytes = await File(p.join(tempRoot.path, entry.relativePath)).readAsBytes();
    expect(savedBytes, equals(fullPayload));
    expect(await storage.getPartFileSize('S0012.CSV'), 0);

    await server.close(force: true);
  });

  test('retries GET /api/files on 504 mediator timeout and serializes concurrent requests', () async {
    int filesAttempts = 0;
    int activeRequests = 0;
    int maxConcurrentRequests = 0;

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      activeRequests++;
      if (activeRequests > maxConcurrentRequests) {
        maxConcurrentRequests = activeRequests;
      }
      await Future.delayed(const Duration(milliseconds: 30));

      if (req.uri.path == '/api/files') {
        filesAttempts++;
        if (filesAttempts <= 2) {
          req.response.statusCode = 504;
          req.response.write('{"error":"mediator timeout"}');
        } else {
          req.response.statusCode = 200;
          req.response.headers.contentType = ContentType.json;
          req.response.write('[{"name":"S0001.CSV","size":16},{"name":"CONFIG.TXT","size":10}]');
        }
      } else if (req.uri.path == '/api/download') {
        final name = req.uri.queryParameters['file'];
        final body = name == 'S0001.CSV' ? '0123456789ABCDEF' : 'key=value\n';
        req.response.statusCode = 200;
        req.response.headers.contentLength = body.length;
        req.response.write(body);
      }
      activeRequests--;
      await req.response.close();
    });

    final client = PitSyncClient(
      baseUrl: 'http://127.0.0.1:${server.port}',
      storage: storage,
      retryDelay504: const Duration(milliseconds: 10),
    );

    final files = await client.fetchFiles();
    expect(filesAttempts, 3);
    expect(files.length, 2);

    // Trigger two downloads concurrently; PitSyncClient must serialize them strictly (maxConcurrent == 1).
    await Future.wait([
      client.downloadFile(fileName: 'S0001.CSV', expectedListSize: 16),
      client.downloadFile(fileName: 'CONFIG.TXT', expectedListSize: 10),
    ]);

    expect(maxConcurrentRequests, 1);

    await server.close(force: true);
  });

  test('resumes across separate downloadFile calls from leftover .part file', () async {
    final payloadText = '# ARION DAQ session 15, start 2026-12-16T11:00:00Z, 50 Hz\r\n'
        't_ms,speed_kmh\r\n'
        '${List.generate(50, (i) => '${i * 20},${20.0 + i}\r\n').join()}';
    final fullPayload = utf8.encode(payloadText);
    final totalLen = fullPayload.length;
    final split = 200;

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final range = req.headers.value(HttpHeaders.rangeHeader);
      if (range == null) {
        final socket = await req.response.detachSocket(writeHeaders: false);
        socket.add(ascii.encode(
          'HTTP/1.1 200 OK\r\n'
          'Content-Type: text/csv\r\n'
          'Accept-Ranges: bytes\r\n'
          'Content-Length: $totalLen\r\n'
          'Connection: close\r\n\r\n',
        ));
        socket.add(Uint8List.sublistView(Uint8List.fromList(fullPayload), 0, split));
        await socket.flush();
        socket.destroy();
      } else {
        final start = int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)!.group(1)!);
        final remaining = fullPayload.sublist(start);
        req.response.statusCode = 206;
        req.response.headers.set('Accept-Ranges', 'bytes');
        req.response.headers.set('Content-Range', 'bytes $start-${totalLen - 1}/$totalLen');
        req.response.headers.contentLength = remaining.length;
        req.response.add(remaining);
        await req.response.close();
      }
    });

    final client = PitSyncClient(
      baseUrl: 'http://127.0.0.1:${server.port}',
      storage: storage,
      maxDownloadAttempts: 1, // First call fails on drop, leaving .part at 200 B
    );

    await expectLater(
      client.downloadFile(fileName: 'S0015.CSV', expectedListSize: totalLen),
      throwsA(isA<PitSyncDownloadVerificationException>()),
    );
    expect(await storage.getPartFileSize('S0015.CSV'), split);

    // Second manual Retry call resumes from 200 B and completes
    final entry = await client.downloadFile(fileName: 'S0015.CSV', expectedListSize: totalLen);
    expect(entry.size, totalLen);
    expect(await File(p.join(tempRoot.path, entry.relativePath)).readAsBytes(), equals(fullPayload));

    await server.close(force: true);
  });

  test('fails on read-idle timeout when server stalls mid-transfer', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final openSockets = <Socket>[];
    server.listen((req) async {
      final socket = await req.response.detachSocket(writeHeaders: false);
      openSockets.add(socket);
      socket.add(ascii.encode(
        'HTTP/1.1 200 OK\r\n'
        'Content-Type: text/csv\r\n'
        'Content-Length: 500\r\n'
        'Connection: close\r\n\r\n',
      ));
      socket.add(List<int>.filled(50, 65));
      await socket.flush();
      // Intentionally stall without sending remaining 450 bytes
    });

    final client = PitSyncClient(
      baseUrl: 'http://127.0.0.1:${server.port}',
      storage: storage,
      readIdleTimeout: const Duration(milliseconds: 120),
      maxDownloadAttempts: 1,
    );

    await expectLater(
      client.downloadFile(fileName: 'S0016.CSV', expectedListSize: 500),
      throwsA(isA<PitSyncDownloadVerificationException>()),
    );

    for (final s in openSockets) {
      s.destroy();
    }
    await server.close(force: true);
  });
}
