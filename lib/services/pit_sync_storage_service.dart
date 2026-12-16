import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/pit_sync_models.dart';
import 'pit_sync_csv_parser.dart';

class PitSyncStorageException implements Exception {
  final String message;
  const PitSyncStorageException(this.message);
  @override
  String toString() => 'PitSyncStorageException: $message';
}

/// Manages local storage under `<appDataDir>/sessions/<car-date>/<file>`
/// and the `sessions/index.json` metadata index.
class PitSyncStorageService {
  final Future<Directory> Function()? _rootDirProvider;
  final DateTime Function() _nowProvider;

  PitSyncStorageService({
    Future<Directory> Function()? rootDirProvider,
    DateTime Function()? nowProvider,
  })  : _rootDirProvider = rootDirProvider,
        _nowProvider = nowProvider ?? DateTime.now;

  Future<Directory> getRootDir() async {
    if (_rootDirProvider != null) {
      return _rootDirProvider();
    }
    return getApplicationSupportDirectory();
  }

  Future<Directory> getSessionsDir() async {
    final root = await getRootDir();
    final dir = Directory(p.join(root.path, 'sessions'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<Directory> getStagingDir() async {
    final sessionsDir = await getSessionsDir();
    final dir = Directory(p.join(sessionsDir.path, '.staging'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> getIndexFile() async {
    final sessionsDir = await getSessionsDir();
    return File(p.join(sessionsDir.path, 'index.json'));
  }

  Future<File> getPartFile(String fileName) async {
    final staging = await getStagingDir();
    return File(p.join(staging.path, '$fileName.part'));
  }

  Future<File> getPartMetaFile(String fileName) async {
    final staging = await getStagingDir();
    return File(p.join(staging.path, '$fileName.part.meta'));
  }

  /// Prepares or inspects an existing `.part` file for HTTP Range resume.
  ///
  /// If a `.part` file exists and matches [expectedSize] (and is strictly smaller
  /// than [expectedSize]), returns its current byte offset so the caller can
  /// resume with `Range: bytes=<offset>-`. Otherwise deletes stale `.part` data
  /// and returns `0`.
  Future<int> preparePartFileForDownload(String fileName, {int? expectedSize}) async {
    final partFile = await getPartFile(fileName);
    final metaFile = await getPartMetaFile(fileName);

    if (!await partFile.exists()) {
      await _writePartMeta(metaFile, fileName, expectedSize);
      return 0;
    }

    final currentLen = await partFile.length();
    if (currentLen <= 0) {
      await _writePartMeta(metaFile, fileName, expectedSize);
      return 0;
    }

    int? recordedExpectedSize;
    if (await metaFile.exists()) {
      try {
        final decoded = jsonDecode(await metaFile.readAsString()) as Map<String, dynamic>;
        recordedExpectedSize = (decoded['expectedSize'] as num?)?.toInt();
      } catch (_) {
        recordedExpectedSize = null;
      }
    }

    final sizeMismatch = expectedSize != null &&
        recordedExpectedSize != null &&
        recordedExpectedSize != expectedSize;
    final oversize = expectedSize != null && currentLen >= expectedSize;

    if (sizeMismatch || oversize) {
      await deletePartFile(fileName);
      await _writePartMeta(metaFile, fileName, expectedSize);
      return 0;
    }

    if (!await metaFile.exists() || (expectedSize != null && recordedExpectedSize == null)) {
      await _writePartMeta(metaFile, fileName, expectedSize);
    }

    return currentLen;
  }

  Future<void> _writePartMeta(File metaFile, String fileName, int? expectedSize) async {
    await metaFile.writeAsString(
      jsonEncode({
        'name': fileName,
        'expectedSize': expectedSize,
        'updatedAt': _nowProvider().toUtc().toIso8601String(),
      }),
      flush: true,
    );
  }

  Future<void> deletePartFile(String fileName) async {
    final partFile = await getPartFile(fileName);
    final metaFile = await getPartMetaFile(fileName);
    if (await partFile.exists()) {
      await partFile.delete();
    }
    if (await metaFile.exists()) {
      await metaFile.delete();
    }
  }

  Future<int> getPartFileSize(String fileName) async {
    final partFile = await getPartFile(fileName);
    if (!await partFile.exists()) return 0;
    return partFile.length();
  }

  Future<List<LocalFileIndexEntry>> loadIndex() async {
    final indexFile = await getIndexFile();
    if (!await indexFile.exists()) return [];
    try {
      final raw = await indexFile.readAsString();
      if (raw.trim().isEmpty) return [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map>()
          .map((e) => LocalFileIndexEntry.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveIndex(List<LocalFileIndexEntry> entries) async {
    final indexFile = await getIndexFile();
    final tmpFile = File('${indexFile.path}.tmp');
    await tmpFile.writeAsString(
      const JsonEncoder.withIndent('  ').convert(entries.map((e) => e.toJson()).toList()),
      flush: true,
    );
    await tmpFile.rename(indexFile.path);
  }

  /// Checks whether [remote] is already stored locally with matching name AND size,
  /// and that the underlying file on disk exists with the exact byte length.
  Future<bool> isAlreadyDownloaded(RemoteFileEntry remote) async {
    final match = await findMatchingEntry(remote);
    return match != null;
  }

  Future<LocalFileIndexEntry?> findMatchingEntry(RemoteFileEntry remote) async {
    final root = await getRootDir();
    final entries = await loadIndex();
    for (final entry in entries) {
      if (entry.name == remote.name && entry.size == remote.size) {
        final localFile = File(p.join(root.path, entry.relativePath));
        if (await localFile.exists()) {
          final actualSize = await localFile.length();
          if (actualSize == remote.size) {
            return entry;
          }
        }
      }
    }
    return null;
  }

  Future<String> resolveAbsolutePath(LocalFileIndexEntry entry) async {
    final root = await getRootDir();
    return p.join(root.path, entry.relativePath);
  }

  /// Promotes a verified `.part` file into `sessions/<car-date>/<name>` and updates `index.json`.
  ///
  /// Enforces the rule: never overwrite an existing verified local file with a shorter one.
  Future<LocalFileIndexEntry> promotePartFile({
    required String fileName,
    required int expectedSize,
    String? carDateOverride,
  }) async {
    final partFile = await getPartFile(fileName);
    if (!await partFile.exists()) {
      throw PitSyncStorageException('Staging file missing for $fileName');
    }

    final actualSize = await partFile.length();
    if (actualSize != expectedSize) {
      throw PitSyncStorageException(
        'Refusing to promote $fileName: expected $expectedSize B, found $actualSize B',
      );
    }

    final carDate = carDateOverride ?? await _determineCarDate(fileName, partFile.path);
    final root = await getRootDir();
    final targetDir = Directory(p.join(root.path, 'sessions', carDate));
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }

    final targetFile = File(p.join(targetDir.path, fileName));
    final entries = await loadIndex();

    // Never overwrite a good local file with a shorter one.
    if (await targetFile.exists()) {
      final existingLen = await targetFile.length();
      if (actualSize < existingLen) {
        throw PitSyncStorageException(
          'Refusing to overwrite $fileName ($existingLen B) with shorter file ($actualSize B)',
        );
      }
    }
    for (final existing in entries) {
      if (existing.name == fileName && existing.carDate == carDate) {
        final existingFile = File(p.join(root.path, existing.relativePath));
        if (await existingFile.exists()) {
          final diskLen = await existingFile.length();
          if (actualSize < diskLen || actualSize < existing.size) {
            throw PitSyncStorageException(
              'Refusing to overwrite indexed $fileName ($diskLen B) with shorter file ($actualSize B)',
            );
          }
        }
      }
    }

    final hash = await computeSha256(partFile);
    if (await targetFile.exists()) {
      await targetFile.delete();
    }
    await partFile.rename(targetFile.path);

    final metaFile = await getPartMetaFile(fileName);
    if (await metaFile.exists()) {
      await metaFile.delete();
    }

    final relativePath = p.join('sessions', carDate, fileName);
    final newEntry = LocalFileIndexEntry(
      name: fileName,
      size: actualSize,
      sha256: hash,
      downloadedAt: _nowProvider().toUtc(),
      carDate: carDate,
      relativePath: relativePath,
    );

    entries.removeWhere((e) => e.relativePath == relativePath || (e.name == fileName && e.carDate == carDate));
    entries.add(newEntry);
    await saveIndex(entries);

    return newEntry;
  }

  Future<String> _determineCarDate(String fileName, String stagedPath) async {
    // 1. Check `#` header lines in the downloaded file itself.
    final fromHeader = await PitSyncCsvParser.extractCarDateFromFile(stagedPath);
    if (fromHeader != null && fromHeader.isNotEmpty) {
      return fromHeader;
    }

    // 2. If this is S####E.CSV, check if matching S####.CSV already has a carDate in index.
    final remote = RemoteFileEntry(name: fileName, size: 0);
    if (remote.isSessionEventsFile && remote.sessionId != null) {
      final dataFileName = '${remote.sessionId}.CSV';
      final entries = await loadIndex();
      for (final e in entries.reversed) {
        if (e.name.toUpperCase() == dataFileName.toUpperCase() && e.carDate.isNotEmpty) {
          return e.carDate;
        }
      }
    }

    // 3. Fallback to download date (YYYY-MM-DD).
    final now = _nowProvider();
    return '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  /// Streaming SHA-256 computation (never loads large files wholly into memory).
  static Future<String> computeSha256(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }

  /// Groups locally stored `S####.CSV` / `S####E.CSV` files into session bundles, newest first.
  Future<List<LocalSessionBundle>> listLocalSessions() async {
    final root = await getRootDir();
    final entries = await loadIndex();

    final validEntries = <LocalFileIndexEntry>[];
    for (final e in entries) {
      final f = File(p.join(root.path, e.relativePath));
      if (await f.exists()) {
        validEntries.add(e);
      }
    }

    final Map<String, List<LocalFileIndexEntry>> byKey = {};
    for (final e in validEntries) {
      final remote = RemoteFileEntry(name: e.name, size: e.size);
      final sessionId = remote.sessionId;
      if (sessionId == null) continue;
      final key = '${e.carDate}::$sessionId';
      byKey.putIfAbsent(key, () => []).add(e);
    }

    final bundles = <LocalSessionBundle>[];
    byKey.forEach((key, groupEntries) {
      final parts = key.split('::');
      final carDate = parts[0];
      final sessionId = parts[1];
      LocalFileIndexEntry? dataEntry;
      LocalFileIndexEntry? eventsEntry;
      for (final e in groupEntries) {
        final remote = RemoteFileEntry(name: e.name, size: e.size);
        if (remote.isSessionDataFile) dataEntry = e;
        if (remote.isSessionEventsFile) eventsEntry = e;
      }
      bundles.add(LocalSessionBundle(
        sessionId: sessionId,
        carDate: carDate,
        dataEntry: dataEntry,
        eventsEntry: eventsEntry,
        dataPath: dataEntry != null ? p.join(root.path, dataEntry.relativePath) : null,
        eventsPath: eventsEntry != null ? p.join(root.path, eventsEntry.relativePath) : null,
      ));
    });

    bundles.sort((a, b) {
      final dateCmp = b.carDate.compareTo(a.carDate);
      if (dateCmp != 0) return dateCmp;
      return b.sessionNumber.compareTo(a.sessionNumber);
    });

    return bundles;
  }

  /// Lists all valid local utility/non-session files (`TRACKS.CSV`, `CONFIG.TXT`, etc.).
  Future<List<LocalFileIndexEntry>> listOtherLocalFiles() async {
    final root = await getRootDir();
    final entries = await loadIndex();
    final result = <LocalFileIndexEntry>[];
    for (final e in entries) {
      final remote = RemoteFileEntry(name: e.name, size: e.size);
      if (remote.sessionId != null) continue;
      final f = File(p.join(root.path, e.relativePath));
      if (await f.exists()) {
        result.add(e);
      }
    }
    result.sort((a, b) => b.downloadedAt.compareTo(a.downloadedAt));
    return result;
  }
}
