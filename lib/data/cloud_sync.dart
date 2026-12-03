import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:intl/intl.dart';
import 'package:postgres/postgres.dart';

import 'backup.dart';
import 'cloud_config.dart';
import 'database.dart';
import 'receipts.dart';
import 'updater.dart';
import 's3_storage.dart';

/// One app's data in the cloud ("book"): the production and dev apps each
/// have their own, named after the app id.
class CloudBook {
  const CloudBook({
    required this.book,
    required this.schemaVersion,
    required this.device,
    required this.syncedAt,
    required this.counts,
    this.deviceName = '',
  });

  final String book;
  final int schemaVersion;
  final String device;

  /// "Phone", "Windows PC (OFFICE)": who wrote it, for messages.
  final String deviceName;

  /// UTC, to the millisecond.
  final DateTime syncedAt;
  final Map<String, int> counts;

  String get label => bookLabel(book);
}

/// "This app", "My Fin (dev)" and so on, for an app id.
String bookLabel(String book) => switch (book) {
  'com.myfin.my_fin_tracker' => 'My Fin Tracker',
  'com.myfin.my_fin_tracker.dev' => 'My Fin (dev)',
  _ => book,
};

class CloudRow {
  const CloudRow(this.table, this.pk, this.hash, this.data);

  final String table;
  final String pk;
  final String hash;
  final Map<String, dynamic> data;

  String get key => '$table/$pk';
}

class CloudException implements Exception {
  const CloudException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The cloud database: rows of every table, per book. [PgCloudDatabase]
/// is Supabase Postgres; tests use one in memory.
abstract class CloudDatabase {
  Future<void> ensureSchema();
  Future<List<CloudBook>> books();

  /// "table/pk" → hash of every row of [book].
  Future<Map<String, String>> hashes(String book);

  /// Writes [upserts], removes [deletes] (keys) and records [info], all or nothing.
  Future<void> apply(
    String book, {
    required List<CloudRow> upserts,
    required List<String> deletes,
    required CloudBook info,
  });

  /// Every row of [book], by table name.
  Future<Map<String, List<Map<String, dynamic>>>> rows(String book);

  /// Released versions (newest first), written by the GitHub release
  /// workflow; empty until the first release.
  Future<List<ReleaseInfo>> releases();
  Future<void> close();
}

/// Rows in their own schema `myfin` with row-level security on and no
/// policies, so Supabase's public REST API cannot read them: only the
/// database password can (the Ledger app does the same).
class PgCloudDatabase implements CloudDatabase {
  PgCloudDatabase._(this._conn);

  final Connection _conn;
  static const schema = 'myfin';

  static Future<PgCloudDatabase> connect(String uri) async {
    final d = DbConnection.parse(uri);
    final local = d.host == 'localhost' || d.host == '127.0.0.1';
    try {
      final conn = await Connection.open(
        Endpoint(
          host: d.host,
          port: d.port,
          database: d.database,
          username: d.user,
          password: d.password,
        ),
        settings: ConnectionSettings(
          sslMode: local ? SslMode.disable : SslMode.require,
          connectTimeout: const Duration(seconds: 20),
          queryTimeout: const Duration(seconds: 90),
          applicationName: 'My Fin Tracker',
        ),
      );
      return PgCloudDatabase._(conn);
    } catch (e) {
      throw CloudException(friendly(e));
    }
  }

  /// Plain words for what went wrong connecting or syncing.
  static String friendly(Object e) {
    final msg = '$e';
    if (e is ServerException && e.code == '28P01') return 'Wrong database password.';
    if (e is ServerException && msg.contains('Tenant or user not found')) {
      return 'Supabase does not know this user: copy the Session pooler URI again.';
    }
    if (e is SocketException ||
        msg.contains('Failed host lookup') ||
        msg.contains('SocketException')) {
      return 'Cannot reach the cloud database (offline?). Your data is safe on the phone and '
          'syncs when the internet is back.';
    }
    if (msg.contains('TimeoutException') || msg.contains('timed out')) {
      return 'The cloud database did not answer in time (offline, or the free project is '
          'paused: open the Supabase dashboard and restore it).';
    }
    return msg;
  }

  Future<T> _guard<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on CloudException {
      rethrow;
    } catch (e) {
      throw CloudException(friendly(e));
    }
  }

  @override
  Future<void> ensureSchema() => _guard(() async {
    for (final sql in [
      'create schema if not exists $schema',
      'create table if not exists $schema.books ('
          'book text primary key, schema_version int not null, device text not null, '
          'synced_at timestamptz not null, counts jsonb not null default \'{}\')',
      'create table if not exists $schema.rows ('
          'book text not null, tbl text not null, pk text not null, hash text not null, '
          'data jsonb not null, updated_at timestamptz not null default now(), '
          'primary key (book, tbl, pk))',
      'alter table $schema.books add column if not exists device_name text not null default \'\'',
      'alter table $schema.books enable row level security',
      'alter table $schema.rows enable row level security',
    ]) {
      await _conn.execute(sql);
    }
  });

  @override
  Future<List<CloudBook>> books() => _guard(() async {
    final result = await _conn.execute(
      'select book, schema_version, device, synced_at, counts, device_name from $schema.books '
      'order by book',
    );
    return [
      for (final r in result)
        CloudBook(
          book: r[0] as String,
          schemaVersion: r[1] as int,
          device: r[2] as String,
          syncedAt: (r[3] as DateTime).toUtc(),
          counts: _counts(r[4]),
          deviceName: r[5] as String? ?? '',
        ),
    ];
  });

  static Map<String, int> _counts(Object? v) {
    final m = v is String ? jsonDecode(v) : v;
    return m is Map ? {for (final e in m.entries) '${e.key}': (e.value as num).toInt()} : {};
  }

  @override
  Future<Map<String, String>> hashes(String book) => _guard(() async {
    final result = await _conn.execute(
      Sql.named('select tbl, pk, hash from $schema.rows where book = @b'),
      parameters: {'b': book},
    );
    return {for (final r in result) '${r[0]}/${r[1]}': r[2] as String};
  });

  @override
  Future<void> apply(
    String book, {
    required List<CloudRow> upserts,
    required List<String> deletes,
    required CloudBook info,
  }) => _guard(
    () => _conn.runTx((tx) async {
      // A few hundred rows per statement: a round trip each would take minutes.
      for (var i = 0; i < upserts.length; i += 400) {
        final chunk = upserts.skip(i).take(400);
        await tx.execute(
          Sql.named(
            'insert into $schema.rows (book, tbl, pk, hash, data) '
            "select @b, x->>'t', x->>'p', x->>'h', x->'d' from jsonb_array_elements(@rows) x "
            'on conflict (book, tbl, pk) do update set hash = excluded.hash, '
            'data = excluded.data, updated_at = now()',
          ),
          parameters: {
            'b': book,
            'rows': TypedValue(Type.jsonb, [
              for (final r in chunk) {'t': r.table, 'p': r.pk, 'h': r.hash, 'd': r.data},
            ]),
          },
        );
      }
      for (var i = 0; i < deletes.length; i += 1000) {
        await tx.execute(
          Sql.named(
            "delete from $schema.rows r using jsonb_array_elements_text(@keys) k "
            "where r.book = @b and r.tbl || '/' || r.pk = k",
          ),
          parameters: {
            'b': book,
            'keys': TypedValue(Type.jsonb, deletes.skip(i).take(1000).toList()),
          },
        );
      }
      await tx.execute(
        Sql.named(
          'insert into $schema.books (book, schema_version, device, synced_at, counts, device_name) '
          'values (@b, @v, @d, @t, @c, @n) on conflict (book) do update set '
          'schema_version = excluded.schema_version, device = excluded.device, '
          'synced_at = excluded.synced_at, counts = excluded.counts, '
          'device_name = excluded.device_name',
        ),
        parameters: {
          'b': book,
          'v': info.schemaVersion,
          'd': info.device,
          't': TypedValue(Type.timestampTz, info.syncedAt),
          'c': TypedValue(Type.jsonb, info.counts),
          'n': info.deviceName,
        },
      );
    }),
  );

  @override
  Future<Map<String, List<Map<String, dynamic>>>> rows(String book) => _guard(() async {
    final result = await _conn.execute(
      Sql.named('select tbl, data from $schema.rows where book = @b order by tbl, pk'),
      parameters: {'b': book},
    );
    final out = <String, List<Map<String, dynamic>>>{};
    for (final r in result) {
      final data = r[1] is String ? jsonDecode(r[1] as String) : r[1];
      out.putIfAbsent(r[0] as String, () => []).add((data as Map).cast<String, dynamic>());
    }
    return out;
  });

  @override
  Future<List<ReleaseInfo>> releases() => _guard(() async {
    try {
      final result = await _conn.execute(
        'select version, notes, published_at, files from $schema.releases '
        'order by published_at desc limit 20',
      );
      return [
        for (final r in result)
          ReleaseInfo.fromRow(
            r[0] as String,
            r[1] as String? ?? '',
            (r[2] as DateTime).toUtc(),
            r[3],
          ),
      ];
    } on ServerException catch (e) {
      if (e.code == '42P01') return const []; // no release yet: the table is made by the first
      rethrow;
    }
  });

  @override
  Future<void> close() => _conn.close();
}

enum SyncOutcome {
  /// Changes sent.
  synced,

  /// The cloud already had everything.
  upToDate,

  /// Another device changed the data and this one had no changes of its
  /// own: the newer cloud copy was loaded here (hand-off).
  pulled,

  /// This phone has no entries but the cloud does (a new phone or a
  /// reinstall): restore first, or the cloud copy would be wiped.
  blockedEmpty,

  /// Another device wrote this book since this one last synced, and this
  /// one has changes of its own (or never synced): choose which to keep.
  blockedOtherPhone,

  /// The cloud copy was made by a newer app version.
  blockedNewerApp,
}

class SyncResult {
  const SyncResult(this.outcome, {this.sent = 0, this.removed = 0, this.photos = 0, this.remote});

  final SyncOutcome outcome;
  final int sent;
  final int removed;

  /// Receipt photos uploaded.
  final int photos;
  final CloudBook? remote;

  bool get blocked =>
      outcome == SyncOutcome.blockedEmpty ||
      outcome == SyncOutcome.blockedOtherPhone ||
      outcome == SyncOutcome.blockedNewerApp;
}

/// Something that can be restored from the cloud: a book's synced copy, or
/// one of its weekly backup files.
class CloudRestorePoint {
  const CloudRestorePoint.live(CloudBook this.cloudBook)
    : book = '',
      key = null,
      at = null,
      size = 0;

  const CloudRestorePoint.backup(this.book, String this.key, this.at, this.size) : cloudBook = null;

  final CloudBook? cloudBook;
  final String book;
  final String? key;
  final DateTime? at;
  final int size;

  bool get isLive => cloudBook != null;
  String get bookId => cloudBook?.book ?? book;
}

/// Keeps a copy of this phone's data in the cloud. The phone is the
/// source of truth: each sync makes the cloud rows match the phone's
/// (changed rows sent, removed rows removed), uploads new receipt photos,
/// and once a week puts a backup file in storage.
///
/// Runs only while the app is open (see `CloudSyncController`).
class CloudSync {
  CloudSync({
    required this.db,
    required this.cloud,
    required this.files,
    required this.book,
    required this.deviceId,
    this.deviceName = '',
    this.storage,
    this.receipts,
    this.keepBackups = 8,
    this.beforeReplace,
  });

  final AppDatabase db;
  final CloudDatabase cloud;
  final CloudFiles files;
  final String book;
  final String deviceId;

  /// Shown on other devices: "Phone", "Windows PC (OFFICE)".
  final String deviceName;
  final ObjectStore? storage;
  final ReceiptStore? receipts;
  final int keepBackups;

  /// Runs before a newer cloud copy replaces this device's data (a safety
  /// backup on the device).
  final Future<void> Function()? beforeReplace;

  static const backupEvery = Duration(days: 7);

  /// Settings that belong to one device (look, lock, SMS, backup times).
  /// They never go to the cloud and a hand-off keeps this device's own.
  static const deviceSettings = {
    'theme_mode',
    'theme_palette',
    'theme_pure_black',
    'app_lock',
    'sms_on',
    'sms_since',
    'sms_handled',
    'sms_senders',
    'home_collapsed',
    'last_backup_at',
    'last_auto_backup_at',
    'auto_backup_off',
  };

  String get _receiptPrefix => '$book/receipts/';
  static String backupPrefix(String book) => '$book/backups/';

  static String pkOf(String table, Map<String, dynamic> row) => switch (table) {
    'month_closes' => '${row['year']}-${row['month']}',
    'investment_details' => '${row['accountId']}',
    'settings' => '${row['key']}',
    _ => '${row['id']}',
  };

  static String hashOf(Map<String, dynamic> row) =>
      sha1.convert(utf8.encode(jsonEncode(row))).toString();

  static DateTime _ms(DateTime t) =>
      DateTime.fromMillisecondsSinceEpoch(t.millisecondsSinceEpoch, isUtc: true);

  /// This device's rows that are shared through the cloud.
  Future<Map<String, List<Map<String, dynamic>>>> _sharedRows() async {
    final rows = await Backup.rows(db);
    rows['settings'] = [
      for (final r in rows['settings'] ?? const <Map<String, dynamic>>[])
        if (!deviceSettings.contains(r['key'])) r,
    ];
    return rows;
  }

  static List<CloudRow> _cloudRows(Map<String, List<Map<String, dynamic>>> data) => [
    for (final MapEntry(key: table, value: list) in data.entries)
      for (final r in list) CloudRow(table, pkOf(table, r), hashOf(r), r),
  ];

  static bool _same(Map<String, String> a, Map<String, String> b) =>
      a.length == b.length && a.entries.every((e) => b[e.key] == e.value);

  /// Hand-off sync. The cloud holds one copy of the books:
  /// - nobody else wrote since this device's last sync: this device's
  ///   changes are sent;
  /// - another device wrote, and this one has no changes since its last
  ///   sync (or has no entries at all and never synced): the newer copy is
  ///   loaded here ([SyncOutcome.pulled]);
  /// - both changed: nothing happens until you choose
  ///   ([SyncOutcome.blockedOtherPhone]).
  ///
  /// With [force] (you chose "Use this device's data") the checks are skipped
  /// and this device's data is sent.
  Future<SyncResult> sync({bool force = false, DateTime? now}) async {
    final at = _ms(now ?? DateTime.now());
    await cloud.ensureSchema();
    final remote = (await cloud.books()).where((b) => b.book == book).firstOrNull;
    if (remote != null && remote.schemaVersion > db.schemaVersion) {
      return SyncResult(SyncOutcome.blockedNewerApp, remote: remote);
    }
    final state = await files.readState();
    final local = await _sharedRows();
    final rows = _cloudRows(local);
    final localHashes = {for (final r in rows) r.key: r.hash};
    final entries = (local['entries'] ?? const []).length;

    if (!force && remote != null) {
      final nobodyElse =
          (state.lastSyncAt != null && remote.syncedAt.isAtSameMomentAs(state.lastSyncAt!)) ||
          (remote.device == deviceId && state.lastSyncAt == null);
      if (!nobodyElse) {
        final synced = await files.readSynced();
        final unchanged = synced != null && _same(localHashes, synced);
        final fresh = state.lastSyncAt == null && entries == 0;
        if (unchanged || fresh) {
          await _pull(remote);
          return SyncResult(SyncOutcome.pulled, remote: remote);
        }
        return SyncResult(SyncOutcome.blockedOtherPhone, remote: remote);
      }
      if (entries == 0 && (remote.counts['entries'] ?? 0) > 0) {
        return SyncResult(SyncOutcome.blockedEmpty, remote: remote);
      }
    }

    final have = await cloud.hashes(book);
    final upserts = [
      for (final r in rows)
        if (have[r.key] != r.hash) r,
    ];
    final deletes = [
      for (final k in have.keys)
        if (!localHashes.containsKey(k)) k,
    ];

    var outcome = SyncOutcome.upToDate;
    var newState = state.copyWith(rows: rows.length);
    if (upserts.isNotEmpty ||
        deletes.isNotEmpty ||
        remote == null ||
        remote.schemaVersion != db.schemaVersion) {
      await cloud.apply(
        book,
        upserts: upserts,
        deletes: deletes,
        info: CloudBook(
          book: book,
          schemaVersion: db.schemaVersion,
          device: deviceId,
          deviceName: deviceName,
          syncedAt: at,
          counts: {for (final e in local.entries) e.key: e.value.length},
        ),
      );
      outcome = SyncOutcome.synced;
      newState = newState.copyWith(lastSyncAt: at);
    } else {
      newState = newState.copyWith(lastSyncAt: remote.syncedAt);
    }
    await files.writeState(newState);
    await files.writeSynced(localHashes);

    final photos = await _uploadReceipts(local);
    if (photos > 0) {
      await files.writeState((await files.readState()).copyWith(photos: newState.photos + photos));
    }
    return SyncResult(
      outcome,
      sent: upserts.length,
      removed: deletes.length,
      photos: photos,
      remote: remote,
    );
  }

  /// Loads [remote] (this app's book) over this device's data, keeping this
  /// device's own settings, after [beforeReplace].
  Future<void> _pull(CloudBook remote) async {
    final contents = await open(CloudRestorePoint.live(remote));
    await beforeReplace?.call();
    final own = [
      for (final s in await db.select(db.settings).get())
        if (deviceSettings.contains(s.key)) s,
    ];
    final data = {
      ...contents.data,
      'settings': [
        for (final r in contents.data['settings'] ?? const <Map<String, dynamic>>[])
          if (!deviceSettings.contains(r['key'])) r,
        for (final s in own) s.toJson(),
      ],
    };
    await Backup.restore(
      db,
      BackupContents(contents.manifest, data, receipts: contents.receipts),
      receipts: receipts,
    );
    final state = await files.readState();
    final after = _cloudRows(await _sharedRows());
    await files.writeState(state.copyWith(lastSyncAt: remote.syncedAt, rows: after.length));
    await files.writeSynced({for (final r in after) r.key: r.hash});
  }

  /// "Use the cloud copy": loads this app's book from the cloud now.
  Future<CloudBook?> pullNow() async {
    await cloud.ensureSchema();
    final remote = (await cloud.books()).where((b) => b.book == book).firstOrNull;
    if (remote == null) return null;
    if (remote.schemaVersion > db.schemaVersion) {
      throw const CloudException(
        'The cloud copy was made by a newer version of the app. Update the app first.',
      );
    }
    await _pull(remote);
    return remote;
  }

  /// Receipt photos the entries use that are not in storage yet. Photos
  /// are never removed from storage (an older backup may still need them).
  Future<int> _uploadReceipts(Map<String, List<Map<String, dynamic>>> local) async {
    final store = storage;
    final photos = receipts;
    if (store == null || photos == null) return 0;
    final names = Backup.receiptNames(local).where(ReceiptStore.isValidName).toSet();
    if (names.isEmpty) return 0;
    final there = {
      for (final o in await store.list(_receiptPrefix)) o.key.substring(_receiptPrefix.length),
    };
    var sent = 0;
    for (final name in names.difference(there)) {
      final bytes = (await photos.read([name]))[name];
      if (bytes == null) continue;
      await store.put('$_receiptPrefix$name', bytes, contentType: _type(name));
      sent++;
    }
    return sent;
  }

  static String _type(String name) => switch (name.split('.').last) {
    'png' => 'image/png',
    'pdf' => 'application/pdf',
    'webp' => 'image/webp',
    _ => 'image/jpeg',
  };

  static String backupName(DateTime at) =>
      'myfin-${DateFormat('yyyy-MM-dd-HHmm').format(at)}.${Backup.fileExtension}';

  /// A backup file in storage once a week (photos are in storage already,
  /// so the file holds the data only). Keeps the newest [keepBackups].
  /// Returns whether one was made.
  Future<bool> backupIfDue({DateTime? now}) async {
    final at = now ?? DateTime.now();
    final state = await files.readState();
    final last = state.lastCloudBackupAt;
    if (last != null && at.difference(last) < backupEvery) return false;
    await backupNow(now: at);
    return true;
  }

  Future<void> backupNow({DateTime? now}) async {
    final store = storage;
    if (store == null) throw const CloudException('Connect cloud storage first.');
    final at = now ?? DateTime.now();
    final bytes = await Backup.export(db, now: at);
    final prefix = backupPrefix(book);
    await store.put('$prefix${backupName(at)}', bytes);
    final ours = (await store.list(prefix)).toList()..sort((a, b) => b.key.compareTo(a.key));
    for (final old in ours.skip(keepBackups)) {
      await store.delete(old.key);
    }
    await files.writeState((await files.readState()).copyWith(lastCloudBackupAt: at));
  }

  /// What can be restored: every book's synced copy (newest first), then
  /// the backup files of each book (newest first).
  Future<List<CloudRestorePoint>> restorePoints() async {
    await cloud.ensureSchema();
    final books = await cloud.books()
      ..sort((a, b) => b.syncedAt.compareTo(a.syncedAt));
    final points = [for (final b in books) CloudRestorePoint.live(b)];
    final store = storage;
    if (store != null) {
      final ids = {book, ...books.map((b) => b.book)};
      for (final id in ids) {
        final prefix = backupPrefix(id);
        final files = (await store.list(prefix)).where((o) => o.key.endsWith('.mft')).toList()
          ..sort((a, b) => b.key.compareTo(a.key));
        for (final f in files) {
          points.add(CloudRestorePoint.backup(id, f.key, f.modified?.toLocal(), f.size));
        }
      }
    }
    return points;
  }

  /// Reads [point] with its receipt photos, checked, without changing anything.
  Future<BackupContents> open(CloudRestorePoint point) async {
    final BackupContents contents;
    if (point.cloudBook case final b?) {
      final data = await cloud.rows(b.book);
      final counts = {for (final e in data.entries) e.key: e.value.length};
      for (final MapEntry(:key, :value) in b.counts.entries) {
        if ((counts[key] ?? 0) != value) {
          throw const CloudException(
            'The cloud copy is incomplete (record counts do not match). Try again, or restore '
            'a backup file.',
          );
        }
      }
      contents = BackupContents(
        BackupManifest(
          formatVersion: Backup.formatVersion,
          schemaVersion: b.schemaVersion,
          createdAt: b.syncedAt.toLocal(),
          counts: counts,
          sha256: '',
        ),
        data,
      );
    } else {
      final store = storage;
      final bytes = store == null ? null : await store.get(point.key!);
      if (bytes == null) throw const CloudException('That backup is no longer in the cloud.');
      contents = Backup.read(bytes);
    }
    final names = Backup.receiptNames(contents.data);
    return BackupContents(
      contents.manifest,
      contents.data,
      // Photos already on this device stay (storage may not have them yet,
      // or may not be connected): a restore must never drop them.
      receipts: {
        ...?await receipts?.read(names),
        ...await _downloadReceipts(point.bookId, names),
        ...contents.receipts,
      },
    );
  }

  Future<Map<String, Uint8List>> _downloadReceipts(String fromBook, List<String> names) async {
    final store = storage;
    if (store == null) return const {};
    final out = <String, Uint8List>{};
    for (final name in names.where(ReceiptStore.isValidName).toSet()) {
      final bytes = await store.get('$fromBook/receipts/$name');
      if (bytes != null) out[name] = bytes;
    }
    return out;
  }

  /// After a restore, this phone's data is the one to keep: the next sync
  /// writes it to this app's book without asking.
  Future<void> adoptCloudCopy() async {
    final remote = (await cloud.books()).where((b) => b.book == book).firstOrNull;
    final state = await files.readState();
    await files.writeState(
      CloudState(
        lastSyncAt: remote?.syncedAt,
        lastCloudBackupAt: state.lastCloudBackupAt,
        rows: state.rows,
        photos: state.photos,
      ),
    );
  }
}
