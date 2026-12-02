import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_fin_tracker/data/backup.dart';
import 'package:my_fin_tracker/data/cloud_config.dart';
import 'package:my_fin_tracker/data/cloud_sync.dart';
import 'package:my_fin_tracker/data/database.dart';
import 'package:my_fin_tracker/data/receipts.dart';
import 'package:my_fin_tracker/data/sample_data.dart';

import 'cloud_fakes.dart';

const book = 'com.myfin.my_fin_tracker';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late Directory dir;
  late FakeCloudDatabase cloud;
  late FakeStore store;
  late ReceiptStore receipts;

  AppDatabase memoryDb() =>
      AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));

  CloudSync phone(AppDatabase d, String device, {String folder = 'a', ReceiptStore? photos}) =>
      CloudSync(
        db: d,
        cloud: cloud,
        files: CloudFiles(Directory('${dir.path}/$folder')),
        book: book,
        deviceId: device,
        storage: store,
        receipts: photos ?? receipts,
        keepBackups: 3,
      );

  setUp(() async {
    db = memoryDb();
    await loadSampleData(db);
    dir = await Directory.systemTemp.createTemp('myfin-cloud');
    cloud = FakeCloudDatabase();
    store = FakeStore();
    receipts = ReceiptStore(Directory('${dir.path}/receipts'));
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  test('first sync sends every row; then only what changed', () async {
    final s = phone(db, 'p1');
    final first = await s.sync(now: DateTime.utc(2026, 12, 2, 9));
    expect(first.outcome, SyncOutcome.synced);
    final all = (await Backup.rows(db)).values.fold<int>(0, (n, l) => n + l.length);
    expect(first.sent, all);
    expect(cloud.books_[book]!.counts['entries'], greaterThan(0));
    expect((await s.files.readState()).rows, all);

    final again = await s.sync(now: DateTime.utc(2026, 12, 2, 10));
    expect(again.outcome, SyncOutcome.upToDate);
    expect(cloud.applies, 1, reason: 'nothing written when nothing changed');

    final entry = await (db.select(db.entries)..limit(1)).getSingle();
    await (db.update(
      db.entries,
    )..where((e) => e.id.equals(entry.id))).write(const EntriesCompanion(note: Value('edited')));
    await db.delete(db.settings).go();
    final settingsRemoved = cloud.rows_[book]!.keys.where((k) => k.startsWith('settings/')).length;
    final edit = await s.sync(now: DateTime.utc(2026, 12, 2, 11));
    expect(edit.outcome, SyncOutcome.synced);
    expect(edit.sent, 1);
    expect(edit.removed, settingsRemoved);
    expect(cloud.rows_[book]!['entries/${entry.id}']!.$2['note'], 'edited');
    expect(cloud.rows_[book]!.keys.where((k) => k.startsWith('settings/')), isEmpty);
  });

  test('the cloud copy restores into an empty phone exactly', () async {
    await phone(db, 'p1').sync();
    final fresh = memoryDb();
    addTearDown(fresh.close);
    final s = phone(fresh, 'p2', folder: 'b');
    final points = await s.restorePoints();
    expect(points.first.isLive, isTrue);
    final contents = await s.open(points.first);
    await Backup.restore(fresh, contents);
    expect(await Backup.rows(fresh), await Backup.rows(db));
  });

  test('a new phone does not overwrite the cloud until you choose', () async {
    await phone(db, 'p1').sync(now: DateTime.utc(2026, 12, 1));
    // A reinstall: empty app, new device id, no sync state.
    final fresh = memoryDb();
    addTearDown(fresh.close);
    final s = phone(fresh, 'p2', folder: 'b');
    final r = await s.sync();
    expect(r.outcome, SyncOutcome.blockedOtherPhone);
    expect(cloud.applies, 1);

    // Restoring the cloud copy, then adopting it: syncs without asking.
    await Backup.restore(fresh, await s.open((await s.restorePoints()).first));
    await s.adoptCloudCopy();
    expect((await s.sync()).outcome, SyncOutcome.synced);
    expect(cloud.books_[book]!.device, 'p2');

    // The first phone has been replaced now: it is asked too.
    expect((await phone(db, 'p1').sync()).outcome, SyncOutcome.blockedOtherPhone);
  });

  test('"Use this phone\'s data" forces it through', () async {
    await phone(db, 'p1').sync();
    final r = await phone(db, 'p2', folder: 'b').sync(force: true);
    expect(r.outcome, SyncOutcome.synced);
    expect(cloud.books_[book]!.device, 'p2');
  });

  test('an emptied phone does not wipe the cloud copy', () async {
    final s = phone(db, 'p1');
    await s.sync();
    await db.deleteEverything();
    expect((await s.sync()).outcome, SyncOutcome.blockedEmpty);
    expect(cloud.books_[book]!.counts['entries'], greaterThan(0));
  });

  test('a cloud copy from a newer app is never overwritten', () async {
    await phone(db, 'p1').sync();
    final b = cloud.books_[book]!;
    cloud.books_[book] = CloudBook(
      book: book,
      schemaVersion: db.schemaVersion + 1,
      device: b.device,
      syncedAt: b.syncedAt,
      counts: b.counts,
    );
    expect((await phone(db, 'p1').sync(force: true)).outcome, SyncOutcome.blockedNewerApp);
  });

  test('receipt photos go to storage once and come back on restore', () async {
    final photo = File('${dir.path}/shot.jpg')..writeAsBytesSync(List.filled(300, 7));
    final name = await receipts.add(photo, now: DateTime(2026, 12, 1));
    final entry = await (db.select(db.entries)..limit(1)).getSingle();
    await (db.update(
      db.entries,
    )..where((e) => e.id.equals(entry.id))).write(EntriesCompanion(receipt: Value(name)));
    final s = phone(db, 'p1');
    expect((await s.sync()).photos, 1);
    expect(store.files.containsKey('$book/receipts/$name'), isTrue);
    expect((await s.sync()).photos, 0);

    final fresh = memoryDb();
    addTearDown(fresh.close);
    final other = phone(fresh, 'p2', folder: 'b');
    final contents = await other.open((await other.restorePoints()).first);
    expect(contents.receipts[name], Uint8List.fromList(List.filled(300, 7)));
  });

  test('weekly backup files in storage, newest kept, restorable', () async {
    final s = phone(db, 'p1');
    for (var d = 1; d <= 30; d++) {
      await s.backupIfDue(now: DateTime(2026, 11, d, 9));
    }
    final files = (await store.list(CloudSync.backupPrefix(book))).map((o) => o.key).toList()
      ..sort();
    // 1, 8, 15, 22, 29 November were due; the newest 3 are kept.
    expect(files, [
      '$book/backups/myfin-2026-11-15-0900.mft',
      '$book/backups/myfin-2026-11-22-0900.mft',
      '$book/backups/myfin-2026-11-29-0900.mft',
    ]);
    expect(await s.backupIfDue(now: DateTime(2026, 12, 1)), isFalse);

    final points = (await s.restorePoints()).where((p) => !p.isLive).toList();
    expect(points.first.key, files.last);
    final contents = await s.open(points.first);
    expect(contents.count('entries'), (await db.select(db.entries).get()).length);
  });

  test('the dev app has its own book, and either can be restored', () async {
    await phone(db, 'p1').sync();
    final dev = CloudSync(
      db: db,
      cloud: cloud,
      files: CloudFiles(Directory('${dir.path}/dev')),
      book: '$book.dev',
      deviceId: 'p1',
      storage: store,
    );
    await dev.sync();
    final live = (await dev.restorePoints()).where((p) => p.isLive).map((p) => p.cloudBook!.label);
    expect(live.toSet(), {'My Fin Tracker', 'My Fin (dev)'});
  });

  test('offline: the error says so and nothing changes on the phone', () async {
    cloud.offline = true;
    await expectLater(phone(db, 'p1').sync(), throwsA(isA<CloudException>()));
  });
}
