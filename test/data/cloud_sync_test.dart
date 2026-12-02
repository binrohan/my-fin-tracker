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

  CloudSync phone(
    AppDatabase d,
    String device, {
    String folder = 'a',
    ReceiptStore? photos,
    bool withStorage = true,
    Future<void> Function()? before,
  }) => CloudSync(
    db: d,
    cloud: cloud,
    files: CloudFiles(Directory('${dir.path}/$folder')),
    book: book,
    deviceId: device,
    deviceName: device == 'pc' ? 'Windows PC (OFFICE)' : 'Phone',
    storage: withStorage ? store : null,
    receipts: photos ?? receipts,
    keepBackups: 3,
    beforeReplace: before,
  );

  Future<void> note(AppDatabase d, String text) async {
    final entry = await (d.select(d.entries)..limit(1)).getSingle();
    await (d.update(
      d.entries,
    )..where((e) => e.id.equals(entry.id))).write(EntriesCompanion(note: Value(text)));
  }

  Future<String> firstNote(AppDatabase d) async =>
      (await (d.select(d.entries)..limit(1)).getSingle()).note;

  Future<void> setting(AppDatabase d, String key, String value) =>
      d.into(d.settings).insertOnConflictUpdate(Setting(key: key, value: value));

  Future<String?> settingOf(AppDatabase d, String key) async =>
      (await (d.select(d.settings)..where((s) => s.key.equals(key))).getSingleOrNull())?.value;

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
    final rows = await Backup.rows(db);
    final all =
        rows.values.fold<int>(0, (n, l) => n + l.length) -
        rows['settings']!.where((r) => CloudSync.deviceSettings.contains(r['key'])).length;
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

  test('a new, empty device loads the cloud copy by itself', () async {
    await phone(db, 'p1').sync(now: DateTime.utc(2026, 12, 1));
    final pc = memoryDb();
    addTearDown(pc.close);
    final r = await phone(pc, 'pc', folder: 'pc').sync();
    expect(r.outcome, SyncOutcome.pulled);
    expect(r.remote!.deviceName, 'Phone');
    expect((await pc.select(pc.entries).get()).length, (await db.select(db.entries).get()).length);
    expect(cloud.applies, 1, reason: 'loading does not write to the cloud');
  });

  test('hand-off: the other device loads changes when it has none of its own', () async {
    final phoneSync = phone(db, 'p1');
    await phoneSync.sync(now: DateTime.utc(2026, 12, 1, 9));
    final pc = memoryDb();
    addTearDown(pc.close);
    final pcSync = phone(pc, 'pc', folder: 'pc');
    expect((await pcSync.sync(now: DateTime.utc(2026, 12, 1, 10))).outcome, SyncOutcome.pulled);

    // Work on the PC, then open the phone.
    await note(pc, 'typed on the PC');
    expect((await pcSync.sync(now: DateTime.utc(2026, 12, 1, 11))).outcome, SyncOutcome.synced);
    expect(cloud.books_[book]!.deviceName, 'Windows PC (OFFICE)');
    final r = await phoneSync.sync(now: DateTime.utc(2026, 12, 1, 12));
    expect(r.outcome, SyncOutcome.pulled);
    expect(await firstNote(db), 'typed on the PC');

    // And back: the phone's next change reaches the PC.
    await note(db, 'typed on the phone');
    expect((await phoneSync.sync(now: DateTime.utc(2026, 12, 1, 13))).outcome, SyncOutcome.synced);
    expect((await pcSync.sync(now: DateTime.utc(2026, 12, 1, 14))).outcome, SyncOutcome.pulled);
    expect(await firstNote(pc), 'typed on the phone');

    // Nothing changed anywhere: no more writes, no more loads.
    final applies = cloud.applies;
    expect((await pcSync.sync()).outcome, SyncOutcome.upToDate);
    expect((await phoneSync.sync()).outcome, SyncOutcome.upToDate);
    expect(cloud.applies, applies);
  });

  test('both devices changed: asks, and either choice works', () async {
    final phoneSync = phone(db, 'p1');
    await phoneSync.sync(now: DateTime.utc(2026, 12, 1, 9));
    final pc = memoryDb();
    addTearDown(pc.close);
    final pcSync = phone(pc, 'pc', folder: 'pc');
    await pcSync.sync(now: DateTime.utc(2026, 12, 1, 10));
    await note(pc, 'PC version');
    await pcSync.sync(now: DateTime.utc(2026, 12, 1, 11));
    await note(db, 'phone version');

    final r = await phoneSync.sync(now: DateTime.utc(2026, 12, 1, 12));
    expect(r.outcome, SyncOutcome.blockedOtherPhone);
    expect(await firstNote(db), 'phone version', reason: 'nothing replaced while asking');

    // "Use the cloud copy".
    await phoneSync.pullNow();
    expect(await firstNote(db), 'PC version');
    expect((await phoneSync.sync()).outcome, SyncOutcome.upToDate);

    // Or "Use this device's data".
    await note(db, 'phone wins');
    await note(pc, 'PC again');
    await pcSync.sync(now: DateTime.utc(2026, 12, 1, 13));
    expect((await phoneSync.sync()).outcome, SyncOutcome.blockedOtherPhone);
    expect((await phoneSync.sync(force: true)).outcome, SyncOutcome.synced);
    // The PC has nothing new of its own since, so it simply loads it.
    expect((await pcSync.sync()).outcome, SyncOutcome.pulled);
    expect(await firstNote(pc), 'phone wins');
  });

  test('look, lock and SMS settings stay on each device', () async {
    await setting(db, 'theme_mode', 'dark');
    await setting(db, 'app_lock', 'true');
    await setting(db, 'month_leftover', 'carry');
    final phoneSync = phone(db, 'p1');
    await phoneSync.sync();
    expect(cloud.rows_[book]!.keys, isNot(contains('settings/theme_mode')));
    expect(cloud.rows_[book]!.keys, contains('settings/month_leftover'));

    final pc = memoryDb();
    addTearDown(pc.close);
    final pcSync = phone(pc, 'pc', folder: 'pc');
    await pcSync.sync();
    expect(await settingOf(pc, 'theme_mode'), isNull);
    expect(await settingOf(pc, 'app_lock'), isNull);
    expect(await settingOf(pc, 'month_leftover'), 'carry', reason: 'money settings travel');

    await setting(pc, 'theme_mode', 'light');
    await note(pc, 'from PC');
    expect((await pcSync.sync()).outcome, SyncOutcome.synced);
    expect((await phoneSync.sync()).outcome, SyncOutcome.pulled);
    expect(await settingOf(db, 'theme_mode'), 'dark', reason: 'the phone keeps its own look');
    expect(await settingOf(db, 'app_lock'), 'true');
  });

  test('a safety backup is made before another device\'s data replaces this one', () async {
    await phone(db, 'p1').sync();
    final pc = memoryDb();
    addTearDown(pc.close);
    var backups = 0;
    await phone(pc, 'pc', folder: 'pc', before: () async => backups++).sync();
    expect(backups, 1);
  });

  test('loading without storage keeps the photos already on the device', () async {
    final photo = File('${dir.path}/shot.jpg')..writeAsBytesSync(List.filled(50, 3));
    final name = await receipts.add(photo, now: DateTime(2026, 12, 1));
    final entry = await (db.select(db.entries)..limit(1)).getSingle();
    await (db.update(
      db.entries,
    )..where((e) => e.id.equals(entry.id))).write(EntriesCompanion(receipt: Value(name)));
    final s = phone(db, 'p1', withStorage: false);
    await s.sync();
    await note(db, 'changed elsewhere');
    // Pretend the PC wrote it: the phone has no changes of its own since.
    await s.sync();
    final other = phone(db, 'pc', folder: 'pc', withStorage: false);
    await other.sync(force: true);
    await s.pullNow();
    expect(receipts.file(name).existsSync(), isTrue);
  });

  test('restoring a cloud copy, then adopting it, sends it without asking', () async {
    await phone(db, 'p1').sync(now: DateTime.utc(2026, 12, 1));
    final fresh = memoryDb();
    addTearDown(fresh.close);
    await loadSampleData(fresh);
    final s = phone(fresh, 'p2', folder: 'b');
    expect((await s.sync()).outcome, SyncOutcome.blockedOtherPhone, reason: 'it has its own data');
    await Backup.restore(fresh, await s.open((await s.restorePoints()).first));
    await s.adoptCloudCopy();
    await note(fresh, 'after restore');
    expect((await s.sync()).outcome, SyncOutcome.synced);
    expect(cloud.books_[book]!.device, 'p2');
  });

  test('"Use this phone\'s data" forces it through', () async {
    await phone(db, 'p1').sync();
    await note(db, 'changed');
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
