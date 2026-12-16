import 'dart:io';

import 'package:arion_daq/models/pit_sync_models.dart';
import 'package:arion_daq/services/pit_sync_storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempRoot;
  late PitSyncStorageService storage;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('pit_sync_storage_test_');
    storage = PitSyncStorageService(
      rootDirProvider: () async => tempRoot,
      nowProvider: () => DateTime.utc(2026, 12, 17, 12, 0, 0),
    );
  });

  tearDown(() async {
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  test('stores files under sessions/<car-date>/<name> and matches already downloaded by name AND size', () async {
    const content = '# ARION DAQ session 12, start 2026-12-16T09:41:07Z, 50 Hz\r\n'
        't_ms,speed_kmh\r\n'
        '0,10.5\r\n';
    final partFile = await storage.getPartFile('S0012.CSV');
    await partFile.writeAsString(content, flush: true);
    final exactSize = await partFile.length();

    final entry = await storage.promotePartFile(
      fileName: 'S0012.CSV',
      expectedSize: exactSize,
    );

    expect(entry.carDate, '2026-12-16');
    expect(entry.relativePath, p.join('sessions', '2026-12-16', 'S0012.CSV'));
    expect(File(p.join(tempRoot.path, entry.relativePath)).existsSync(), isTrue);

    // Same name and size -> already downloaded
    expect(
      await storage.isAlreadyDownloaded(RemoteFileEntry(name: 'S0012.CSV', size: exactSize)),
      isTrue,
    );

    // Same name, different size -> NOT already downloaded
    expect(
      await storage.isAlreadyDownloaded(RemoteFileEntry(name: 'S0012.CSV', size: exactSize + 100)),
      isFalse,
    );

    // Different name, same size -> NOT already downloaded
    expect(
      await storage.isAlreadyDownloaded(RemoteFileEntry(name: 'S0013.CSV', size: exactSize)),
      isFalse,
    );

    // Paired S0012E.CSV without date in # header inherits S0012.CSV car-date folder
    final eventsPart = await storage.getPartFile('S0012E.CSV');
    await eventsPart.writeAsString('type,t_ms,utc_ms,text\r\nNOTE,10,,OK\r\n', flush: true);
    final eventsSize = await eventsPart.length();
    final eventsEntry = await storage.promotePartFile(
      fileName: 'S0012E.CSV',
      expectedSize: eventsSize,
    );
    expect(eventsEntry.carDate, '2026-12-16');

    final bundles = await storage.listLocalSessions();
    expect(bundles.length, 1);
    expect(bundles.first.sessionId, 'S0012');
    expect(bundles.first.dataEntry?.name, 'S0012.CSV');
    expect(bundles.first.eventsEntry?.name, 'S0012E.CSV');

    // If local file is manually deleted from disk, isAlreadyDownloaded must return false
    await File(p.join(tempRoot.path, entry.relativePath)).delete();
    expect(
      await storage.isAlreadyDownloaded(RemoteFileEntry(name: 'S0012.CSV', size: exactSize)),
      isFalse,
    );
  });

  test('never overwrites a good local file with a shorter one', () async {
    const goodContent = '# ARION DAQ session 12, start 2026-12-16T09:41:07Z\r\n'
        't_ms,speed_kmh\r\n'
        '0,10.5\r\n'
        '20,11.5\r\n'
        '40,12.5\r\n';
    final part1 = await storage.getPartFile('S0012.CSV');
    await part1.writeAsString(goodContent, flush: true);
    final goodSize = await part1.length();
    final goodEntry = await storage.promotePartFile(
      fileName: 'S0012.CSV',
      expectedSize: goodSize,
    );

    // Attempt to save a shorter file with the same name & date
    const shorterContent = '# ARION DAQ session 12, start 2026-12-16T09:41:07Z\r\nt_ms\r\n0\r\n';
    final part2 = await storage.getPartFile('S0012.CSV');
    await part2.writeAsString(shorterContent, flush: true);
    final shorterSize = await part2.length();
    expect(shorterSize, lessThan(goodSize));

    await expectLater(
      storage.promotePartFile(fileName: 'S0012.CSV', expectedSize: shorterSize),
      throwsA(isA<PitSyncStorageException>()),
    );

    final preservedFile = File(p.join(tempRoot.path, goodEntry.relativePath));
    expect(await preservedFile.length(), goodSize);
    expect(
      await storage.isAlreadyDownloaded(RemoteFileEntry(name: 'S0012.CSV', size: goodSize)),
      isTrue,
    );
  });
}
