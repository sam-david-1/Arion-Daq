import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/pit_sync_models.dart';
import 'pit_sync_storage_service.dart';

class PitSyncValidationException implements Exception {
  final String message;
  const PitSyncValidationException(this.message);
  @override
  String toString() => message;
}

class PitSyncConnectionException implements Exception {
  final String message;
  const PitSyncConnectionException(this.message);
  @override
  String toString() => message;
}

class PitSyncHttpException implements Exception {
  final int statusCode;
  final String message;
  const PitSyncHttpException(this.statusCode, this.message);
  @override
  String toString() => 'HTTP $statusCode: $message';
}

class PitSyncDownloadVerificationException implements Exception {
  final String fileName;
  final int bytesReceived;
  final int? expectedBytes;
  final String message;

  const PitSyncDownloadVerificationException({
    required this.fileName,
    required this.bytesReceived,
    required this.expectedBytes,
    required this.message,
  });

  @override
  String toString() => message;
}

class PitSyncCancelledException implements Exception {
  final String message;
  const PitSyncCancelledException([this.message = 'Transfer cancelled']);
  @override
  String toString() => message;
}

class PitSyncCancelToken {
  bool _isCancelled = false;
  final List<void Function()> _listeners = [];

  bool get isCancelled => _isCancelled;

  void addListener(void Function() listener) {
    if (_isCancelled) {
      listener();
    } else {
      _listeners.add(listener);
    }
  }

  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }

  void cancel() {
    if (_isCancelled) return;
    _isCancelled = true;
    for (final l in List<void Function()>.from(_listeners)) {
      l();
    }
    _listeners.clear();
  }
}

typedef DebugLogCallback = void Function(PitSyncDebugLogEntry entry);
typedef TransferProgressCallback = void Function({
  required int bytesReceived,
  required int totalBytes,
  required double speedBytesPerSec,
  required bool isResuming,
  required int resumeOffsetBytes,
  required int attempt,
  required int maxAttempts,
});

/// Serial HTTP client for the ARION DAQ car display logger (`http://192.168.4.1`).
///
/// Guarantees:
/// - Only the two documented endpoints (`/api/files` and `/api/download?file=...`).
/// - Strictly ONE HTTP request in flight at a time (single serial request queue).
/// - Streams downloads straight to `.part` files on disk (never holds full file in RAM).
/// - Enforces 10 s connect timeout and 20 s read-idle timeout (no total transfer timeout).
/// - Supports HTTP Range (`Range: bytes=N-` / `206 Partial Content`) resume on dropped transfers.
/// - Verifies bytes received against both `Content-Length` and list `size`.
class PitSyncClient {
  static const String defaultBaseUrl = 'http://192.168.4.1';
  static final RegExp validFileNameRegex = RegExp(r'^[A-Za-z0-9._-]{1,15}$');

  final Uri baseUri;
  final PitSyncStorageService storage;
  final Duration connectTimeout;
  final Duration filesRequestTimeout;
  final Duration readIdleTimeout;
  final Duration retryDelay504;
  final int maxFiles504Retries;
  final int maxDownloadAttempts;
  final DebugLogCallback? onLog;

  Future<void> _serialQueue = Future<void>.value();

  PitSyncClient({
    String baseUrl = defaultBaseUrl,
    required this.storage,
    this.connectTimeout = const Duration(seconds: 10),
    this.filesRequestTimeout = const Duration(seconds: 10),
    this.readIdleTimeout = const Duration(seconds: 20),
    this.retryDelay504 = const Duration(seconds: 1),
    this.maxFiles504Retries = 3,
    this.maxDownloadAttempts = 3,
    this.onLog,
  }) : baseUri = Uri.parse(baseUrl);

  /// Validates filename before calling the API:
  /// 1-15 characters of `[A-Za-z0-9._-]`, and never containing `..`.
  static void validateFileName(String name) {
    if (!validFileNameRegex.hasMatch(name) || name.contains('..')) {
      throw PitSyncValidationException(
        'Invalid filename "$name": must be 1-15 characters of A-Z, a-z, 0-9, ., _, - and must not contain "..".',
      );
    }
  }

  /// Ensures strictly one request runs at a time against the ESP32 server.
  Future<T> _enqueue<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _serialQueue = _serialQueue.then((_) async {
      try {
        final value = await action();
        completer.complete(value);
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  void _emitLog({
    required String method,
    required String url,
    int? statusCode,
    int? bytesReceived,
    int? expectedBytes,
    required String message,
    bool isError = false,
  }) {
    onLog?.call(PitSyncDebugLogEntry(
      timestamp: DateTime.now(),
      method: method,
      url: url,
      statusCode: statusCode,
      bytesReceived: bytesReceived,
      expectedBytes: expectedBytes,
      message: message,
      isError: isError,
    ));
  }

  /// Calls `GET /api/files` with a 10 s timeout.
  /// Retries up to 3 times (1 s apart) if the car responds with 504 mediator timeout.
  Future<List<RemoteFileEntry>> fetchFiles({PitSyncCancelToken? cancelToken}) {
    return _enqueue(() => _fetchFilesInternal(cancelToken: cancelToken));
  }

  Future<List<RemoteFileEntry>> _fetchFilesInternal({PitSyncCancelToken? cancelToken}) async {
    final uri = baseUri.resolve('/api/files');
    final totalAttempts = 1 + maxFiles504Retries;

    for (int attempt = 1; attempt <= totalAttempts; attempt++) {
      if (cancelToken?.isCancelled == true) {
        throw const PitSyncCancelledException();
      }

      final client = HttpClient()..connectionTimeout = connectTimeout;
      void abortListener() => client.close(force: true);
      cancelToken?.addListener(abortListener);

      try {
        final request = await client.getUrl(uri).timeout(filesRequestTimeout);
        request.persistentConnection = false;
        request.headers.set(HttpHeaders.connectionHeader, 'close');

        final response = await request.close().timeout(filesRequestTimeout);
        final bodyBytes = await response.fold<List<int>>(<int>[], (acc, chunk) {
          acc.addAll(chunk);
          return acc;
        }).timeout(filesRequestTimeout);

        final bodyText = utf8.decode(bodyBytes, allowMalformed: true);

        if (response.statusCode == 200) {
          final decoded = jsonDecode(bodyText);
          if (decoded is! List) {
            throw const PitSyncHttpException(200, 'Expected JSON array from /api/files');
          }
          final files = decoded
              .whereType<Map>()
              .map((m) => RemoteFileEntry.fromJson(Map<String, dynamic>.from(m)))
              .toList();
          _emitLog(
            method: 'GET',
            url: uri.toString(),
            statusCode: 200,
            bytesReceived: bodyBytes.length,
            message: 'Listed ${files.length} files',
          );
          return files;
        }

        if (response.statusCode == 504) {
          _emitLog(
            method: 'GET',
            url: uri.toString(),
            statusCode: 504,
            bytesReceived: bodyBytes.length,
            message: 'Mediator timeout (attempt $attempt/$totalAttempts): $bodyText',
            isError: true,
          );
          if (attempt < totalAttempts) {
            await Future.delayed(retryDelay504);
            continue;
          }
          throw const PitSyncHttpException(504, 'Logger did not answer (mediator timeout)');
        }

        _emitLog(
          method: 'GET',
          url: uri.toString(),
          statusCode: response.statusCode,
          bytesReceived: bodyBytes.length,
          message: 'Unexpected response: $bodyText',
          isError: true,
        );
        throw PitSyncHttpException(response.statusCode, bodyText);
      } on PitSyncCancelledException {
        rethrow;
      } on PitSyncHttpException {
        rethrow;
      } on TimeoutException catch (e) {
        if (cancelToken?.isCancelled == true) {
          throw const PitSyncCancelledException();
        }
        _emitLog(
          method: 'GET',
          url: uri.toString(),
          message: 'Request timed out after ${filesRequestTimeout.inSeconds}s: $e',
          isError: true,
        );
        throw PitSyncConnectionException('Timed out reaching $uri');
      } on SocketException catch (e) {
        if (cancelToken?.isCancelled == true) {
          throw const PitSyncCancelledException();
        }
        _emitLog(
          method: 'GET',
          url: uri.toString(),
          message: 'Socket error: ${e.message}',
          isError: true,
        );
        throw PitSyncConnectionException('Socket error reaching $uri: ${e.message}');
      } on HttpException catch (e) {
        if (cancelToken?.isCancelled == true) {
          throw const PitSyncCancelledException();
        }
        _emitLog(
          method: 'GET',
          url: uri.toString(),
          message: 'HTTP error: ${e.message}',
          isError: true,
        );
        throw PitSyncConnectionException('HTTP error reaching $uri: ${e.message}');
      } finally {
        cancelToken?.removeListener(abortListener);
        client.close(force: true);
      }
    }

    throw const PitSyncConnectionException('Failed to fetch /api/files');
  }

  /// Downloads one file via `GET /api/download?file=<name>` in the serial queue.
  ///
  /// - Validates [fileName] locally before sending any request.
  /// - Streams straight to `<sessions>/.staging/<name>.part` on disk.
  /// - Supports HTTP Range resume (`Range: bytes=N-` + `206 Partial Content`) when
  ///   a `.part` file exists and the server advertises `Accept-Ranges: bytes` or responds `206`.
  /// - Verifies final disk byte count against both `Content-Length` / `Content-Range`
  ///   and [expectedListSize].
  Future<LocalFileIndexEntry> downloadFile({
    required String fileName,
    int? expectedListSize,
    PitSyncCancelToken? cancelToken,
    TransferProgressCallback? onProgress,
  }) async {
    validateFileName(fileName);
    return _enqueue(() => _downloadFileInternal(
          fileName: fileName,
          expectedListSize: expectedListSize,
          cancelToken: cancelToken,
          onProgress: onProgress,
        ));
  }

  Future<LocalFileIndexEntry> _downloadFileInternal({
    required String fileName,
    int? expectedListSize,
    PitSyncCancelToken? cancelToken,
    TransferProgressCallback? onProgress,
  }) async {
    final uri = baseUri.replace(
      path: '/api/download',
      queryParameters: {'file': fileName},
    );

    Object? lastError;

    for (int attempt = 1; attempt <= maxDownloadAttempts; attempt++) {
      if (cancelToken?.isCancelled == true) {
        throw const PitSyncCancelledException();
      }

      int partOffset = await storage.preparePartFileForDownload(
        fileName,
        expectedSize: expectedListSize,
      );

      final client = HttpClient()
        ..connectionTimeout = connectTimeout
        ..idleTimeout = readIdleTimeout;

      void abortListener() => client.close(force: true);
      cancelToken?.addListener(abortListener);

      IOSink? sink;
      bool supportsRangeResume = false;
      int? responseStatusCode;
      int bytesReceivedThisAttempt = 0;
      int? expectedTotalBytes = expectedListSize;
      int? expectedSliceBytes;

      try {
        final request = await client.getUrl(uri).timeout(connectTimeout);
        request.persistentConnection = false;
        request.headers.set(HttpHeaders.connectionHeader, 'close');
        if (partOffset > 0) {
          request.headers.set(HttpHeaders.rangeHeader, 'bytes=$partOffset-');
        }

        // Wait for headers (bound by readIdleTimeout; no total download timeout).
        final response = await request.close().timeout(readIdleTimeout);
        responseStatusCode = response.statusCode;

        final acceptRanges = response.headers.value('accept-ranges')?.toLowerCase() ?? '';
        if (acceptRanges.contains('bytes')) {
          supportsRangeResume = true;
        }

        if (response.statusCode == 400) {
          final body = await _drainText(response);
          _emitLog(
            method: 'GET',
            url: uri.toString(),
            statusCode: 400,
            message: 'Bad file rejected by server: $body',
            isError: true,
          );
          throw PitSyncHttpException(400, body.isEmpty ? 'bad file' : body);
        }

        if (response.statusCode == 404) {
          final body = await _drainText(response);
          await storage.deletePartFile(fileName);
          _emitLog(
            method: 'GET',
            url: uri.toString(),
            statusCode: 404,
            message: 'File missing on car (404): $body',
            isError: true,
          );
          throw PitSyncHttpException(404, body.isEmpty ? 'open failed' : body);
        }

        if (response.statusCode == 416) {
          await _drainQuietly(response);
          await storage.deletePartFile(fileName);
          _emitLog(
            method: 'GET',
            url: uri.toString(),
            statusCode: 416,
            message: 'Range not satisfiable for offset $partOffset; resetting .part to 0',
            isError: true,
          );
          lastError = const PitSyncHttpException(416, 'Range not satisfiable');
          continue;
        }

        if (response.statusCode == 504) {
          final body = await _drainText(response);
          _emitLog(
            method: 'GET',
            url: uri.toString(),
            statusCode: 504,
            message: 'Mediator timeout (attempt $attempt/$maxDownloadAttempts): $body',
            isError: true,
          );
          lastError = PitSyncHttpException(504, body.isEmpty ? 'mediator timeout' : body);
          if (attempt < maxDownloadAttempts) {
            await Future.delayed(retryDelay504);
            continue;
          }
          throw lastError;
        }

        final partFile = await storage.getPartFile(fileName);
        final headerContentLength = response.contentLength >= 0 ? response.contentLength : null;

        if (response.statusCode == 206) {
          supportsRangeResume = true;
          final contentRangeHeader = response.headers.value(HttpHeaders.contentRangeHeader);
          final parsedRange = _parseContentRange(contentRangeHeader);

          if (partOffset <= 0 ||
              (parsedRange != null && parsedRange.start != partOffset)) {
            await _drainQuietly(response);
            await storage.deletePartFile(fileName);
            _emitLog(
              method: 'GET',
              url: uri.toString(),
              statusCode: 206,
              message: 'Content-Range "$contentRangeHeader" did not match offset $partOffset; resetting',
              isError: true,
            );
            lastError = const PitSyncHttpException(206, 'Mismatched Content-Range start');
            continue;
          }

          if (parsedRange?.total != null) {
            expectedTotalBytes = parsedRange!.total;
          } else if (headerContentLength != null) {
            expectedTotalBytes = partOffset + headerContentLength;
          }

          if (expectedListSize != null &&
              expectedTotalBytes != null &&
              expectedTotalBytes != expectedListSize) {
            await _drainQuietly(response);
            await storage.deletePartFile(fileName);
            throw PitSyncDownloadVerificationException(
              fileName: fileName,
              bytesReceived: partOffset,
              expectedBytes: expectedListSize,
              message: 'Content-Range total ($expectedTotalBytes) != list size ($expectedListSize)',
            );
          }

          expectedSliceBytes = headerContentLength ??
              (expectedTotalBytes != null ? expectedTotalBytes - partOffset : null);

          _emitLog(
            method: 'GET',
            url: uri.toString(),
            statusCode: 206,
            expectedBytes: expectedTotalBytes,
            message: 'Resuming from $partOffset B ($contentRangeHeader)',
          );

          sink = partFile.openWrite(mode: FileMode.append);
        } else if (response.statusCode == 200) {
          if (partOffset > 0) {
            // Server ignored Range header and restarted from byte 0.
            partOffset = 0;
          }
          if (headerContentLength != null) {
            if (expectedListSize != null && headerContentLength != expectedListSize) {
              await _drainQuietly(response);
              await storage.deletePartFile(fileName);
              throw PitSyncDownloadVerificationException(
                fileName: fileName,
                bytesReceived: 0,
                expectedBytes: expectedListSize,
                message: 'Content-Length ($headerContentLength) != list size ($expectedListSize)',
              );
            }
            expectedTotalBytes = headerContentLength;
            expectedSliceBytes = headerContentLength;
          }

          _emitLog(
            method: 'GET',
            url: uri.toString(),
            statusCode: 200,
            expectedBytes: expectedTotalBytes,
            message: 'Starting download (Accept-Ranges: ${supportsRangeResume ? 'bytes' : 'none'}, attempt $attempt/$maxDownloadAttempts)',
          );

          sink = partFile.openWrite(mode: FileMode.write);
        } else {
          final body = await _drainText(response);
          _emitLog(
            method: 'GET',
            url: uri.toString(),
            statusCode: response.statusCode,
            message: 'Unexpected HTTP status: $body',
            isError: true,
          );
          lastError = PitSyncHttpException(response.statusCode, body);
          if (attempt < maxDownloadAttempts) continue;
          throw lastError;
        }

        // Stream response directly to disk with a 20 s read-idle timeout and zero total timeout.
        final transferStart = DateTime.now();
        DateTime lastProgressEmit = DateTime.fromMillisecondsSinceEpoch(0);
        int windowStartBytes = 0;
        DateTime windowStartTime = transferStart;
        double currentSpeedBps = 0;

        await _streamWithReadIdleTimeout(
          response: response,
          sink: sink,
          readIdleTimeout: readIdleTimeout,
          cancelToken: cancelToken,
          onChunk: (chunkSize) {
            bytesReceivedThisAttempt += chunkSize;
            final now = DateTime.now();
            final elapsedWindowMs = now.difference(windowStartTime).inMilliseconds;
            if (elapsedWindowMs >= 400) {
              final deltaBytes = bytesReceivedThisAttempt - windowStartBytes;
              currentSpeedBps = (deltaBytes * 1000.0) / elapsedWindowMs;
              windowStartBytes = bytesReceivedThisAttempt;
              windowStartTime = now;
            } else {
              final totalMs = now.difference(transferStart).inMilliseconds;
              if (totalMs > 0) {
                currentSpeedBps = (bytesReceivedThisAttempt * 1000.0) / totalMs;
              }
            }
            if (now.difference(lastProgressEmit).inMilliseconds >= 100 ||
                (expectedTotalBytes != null && partOffset + bytesReceivedThisAttempt >= expectedTotalBytes)) {
              lastProgressEmit = now;
              onProgress?.call(
                bytesReceived: partOffset + bytesReceivedThisAttempt,
                totalBytes: expectedTotalBytes ?? (partOffset + bytesReceivedThisAttempt),
                speedBytesPerSec: currentSpeedBps,
                isResuming: partOffset > 0,
                resumeOffsetBytes: partOffset,
                attempt: attempt,
                maxAttempts: maxDownloadAttempts,
              );
            }
          },
        );

        await sink.flush();
        await sink.close();
        sink = null;

        final diskSize = await partFile.length();

        // Check slice length AND total length against Content-Length and list size.
        final sliceMismatch = expectedSliceBytes != null && bytesReceivedThisAttempt != expectedSliceBytes;
        final totalMismatch = expectedTotalBytes != null && diskSize != expectedTotalBytes;
        final listMismatch = expectedListSize != null && diskSize != expectedListSize;

        if (sliceMismatch || totalMismatch || listMismatch) {
          final targetExpected = expectedTotalBytes ?? expectedListSize;
          final msg = 'Incomplete transfer for $fileName: received $diskSize B (this request $bytesReceivedThisAttempt B), expected ${targetExpected ?? '?'} B';
          _emitLog(
            method: 'GET',
            url: uri.toString(),
            statusCode: responseStatusCode,
            bytesReceived: diskSize,
            expectedBytes: targetExpected,
            message: msg,
            isError: true,
          );
          if (!supportsRangeResume || diskSize <= 0 || (targetExpected != null && diskSize >= targetExpected)) {
            await storage.deletePartFile(fileName);
          }
          lastError = PitSyncDownloadVerificationException(
            fileName: fileName,
            bytesReceived: diskSize,
            expectedBytes: targetExpected,
            message: msg,
          );
          if (attempt < maxDownloadAttempts) {
            continue;
          }
          throw lastError;
        }

        // Verified complete! Emit 100% progress and promote to sessions/<car-date>/<name>.
        final elapsedMs = DateTime.now().difference(transferStart).inMilliseconds;
        final avgSpeed = elapsedMs > 0 ? (bytesReceivedThisAttempt * 1000.0) / elapsedMs : 0.0;
        onProgress?.call(
          bytesReceived: diskSize,
          totalBytes: diskSize,
          speedBytesPerSec: avgSpeed,
          isResuming: partOffset > 0,
          resumeOffsetBytes: partOffset,
          attempt: attempt,
          maxAttempts: maxDownloadAttempts,
        );

        final entry = await storage.promotePartFile(
          fileName: fileName,
          expectedSize: diskSize,
        );

        _emitLog(
          method: 'GET',
          url: uri.toString(),
          statusCode: responseStatusCode,
          bytesReceived: diskSize,
          expectedBytes: expectedTotalBytes ?? diskSize,
          message: 'Saved ${entry.relativePath} (sha256: ${entry.sha256.substring(0, 12)}...)',
        );
        return entry;
      } on PitSyncCancelledException {
        try {
          await sink?.flush();
          await sink?.close();
        } catch (_) {}
        sink = null;
        final partialSize = await storage.getPartFileSize(fileName);
        _emitLog(
          method: 'GET',
          url: uri.toString(),
          statusCode: responseStatusCode,
          bytesReceived: partialSize,
          expectedBytes: expectedTotalBytes,
          message: 'Transfer cancelled ($partialSize B kept in .part for resume)',
          isError: true,
        );
        rethrow;
      } on PitSyncValidationException {
        rethrow;
      } on PitSyncHttpException catch (e) {
        if (e.statusCode == 400 || e.statusCode == 404) rethrow;
        lastError = e;
        if (attempt >= maxDownloadAttempts) rethrow;
      } on PitSyncDownloadVerificationException catch (e) {
        lastError = e;
        if (attempt >= maxDownloadAttempts) rethrow;
      } on PitSyncStorageException {
        rethrow;
      } catch (e) {
        try {
          await sink?.flush();
          await sink?.close();
        } catch (_) {}
        sink = null;

        if (cancelToken?.isCancelled == true) {
          throw const PitSyncCancelledException();
        }

        final diskSize = await storage.getPartFileSize(fileName);
        final msg = 'Transfer dropped for $fileName at $diskSize B: $e';
        _emitLog(
          method: 'GET',
          url: uri.toString(),
          statusCode: responseStatusCode,
          bytesReceived: diskSize,
          expectedBytes: expectedTotalBytes,
          message: msg,
          isError: true,
        );

        if (!supportsRangeResume || diskSize <= 0 || (expectedTotalBytes != null && diskSize >= expectedTotalBytes)) {
          await storage.deletePartFile(fileName);
        }

        lastError = PitSyncDownloadVerificationException(
          fileName: fileName,
          bytesReceived: diskSize,
          expectedBytes: expectedTotalBytes,
          message: msg,
        );
        if (attempt >= maxDownloadAttempts) {
          throw lastError;
        }
      } finally {
        try {
          await sink?.close();
        } catch (_) {}
        cancelToken?.removeListener(abortListener);
        client.close(force: true);
      }
    }

    throw lastError ??
        PitSyncDownloadVerificationException(
          fileName: fileName,
          bytesReceived: 0,
          expectedBytes: expectedListSize,
          message: 'Failed to download $fileName after $maxDownloadAttempts attempts',
        );
  }

  Future<void> _streamWithReadIdleTimeout({
    required HttpClientResponse response,
    required IOSink sink,
    required Duration readIdleTimeout,
    required PitSyncCancelToken? cancelToken,
    required void Function(int chunkSize) onChunk,
  }) {
    final completer = Completer<void>();
    Timer? idleTimer;
    StreamSubscription<List<int>>? sub;

    void resetIdleTimer() {
      idleTimer?.cancel();
      idleTimer = Timer(readIdleTimeout, () {
        if (!completer.isCompleted) {
          sub?.cancel();
          completer.completeError(
            TimeoutException('No bytes received for ${readIdleTimeout.inSeconds}s'),
          );
        }
      });
    }

    void cancelHandler() {
      idleTimer?.cancel();
      if (!completer.isCompleted) {
        sub?.cancel();
        completer.completeError(const PitSyncCancelledException());
      }
    }

    cancelToken?.addListener(cancelHandler);
    resetIdleTimer();

    sub = response.listen(
      (chunk) {
        resetIdleTimer();
        sink.add(chunk);
        onChunk(chunk.length);
      },
      onError: (Object err, StackTrace st) {
        idleTimer?.cancel();
        if (!completer.isCompleted) {
          completer.completeError(err, st);
        }
      },
      onDone: () {
        idleTimer?.cancel();
        if (!completer.isCompleted) {
          completer.complete();
        }
      },
      cancelOnError: true,
    );

    return completer.future.whenComplete(() {
      idleTimer?.cancel();
      cancelToken?.removeListener(cancelHandler);
    });
  }

  Future<String> _drainText(HttpClientResponse response) async {
    try {
      final bytes = await response.fold<List<int>>(<int>[], (a, b) => a..addAll(b)).timeout(const Duration(seconds: 5));
      return utf8.decode(bytes, allowMalformed: true).trim();
    } catch (_) {
      return '';
    }
  }

  Future<void> _drainQuietly(HttpClientResponse response) async {
    try {
      await response.drain<void>().timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  static _ContentRangeInfo? _parseContentRange(String? headerValue) {
    if (headerValue == null) return null;
    final match = RegExp(r'^bytes\s+(\d+)-(\d+)/(\d+|\*)$', caseSensitive: false).firstMatch(headerValue.trim());
    if (match == null) return null;
    final start = int.tryParse(match.group(1)!);
    final end = int.tryParse(match.group(2)!);
    final totalStr = match.group(3)!;
    final total = totalStr == '*' ? null : int.tryParse(totalStr);
    if (start == null || end == null) return null;
    return _ContentRangeInfo(start: start, end: end, total: total);
  }
}

class _ContentRangeInfo {
  final int start;
  final int end;
  final int? total;
  const _ContentRangeInfo({required this.start, required this.end, this.total});
}
