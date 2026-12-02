import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_fin_tracker/app/cloud.dart';
import 'package:my_fin_tracker/app/providers.dart';
import 'package:my_fin_tracker/app/theme.dart';
import 'package:my_fin_tracker/data/cloud_config.dart';
import 'package:my_fin_tracker/data/cloud_sync.dart';
import 'package:my_fin_tracker/data/database.dart';
import 'package:my_fin_tracker/data/ledger_repository.dart';
import 'package:my_fin_tracker/data/receipts.dart';
import 'package:my_fin_tracker/data/s3_storage.dart';
import 'package:my_fin_tracker/data/sample_data.dart';
import 'package:my_fin_tracker/features/more/backup_screen.dart';
import 'package:my_fin_tracker/features/more/cloud_setup_screen.dart';
import 'package:my_fin_tracker/ledger/ledger.dart';

import '../data/cloud_fakes.dart';

class FakeConnector implements CloudConnector {
  FakeConnector(this.cloud, this.store);

  final FakeCloudDatabase cloud;
  final FakeStore store;

  @override
  Future<CloudDatabase> database(CloudConfig c) async => cloud;

  @override
  ObjectStore? storage(CloudConfig c) => c.hasStorage ? store : null;
}

const config = CloudConfig(
  database: 'postgresql://postgres.abc:pw@aws-0-ap-south-1.pooler.supabase.com:5432/postgres',
  storageEndpoint: 'https://abc.storage.supabase.co/storage/v1/s3',
  storageRegion: 'ap-south-1',
  accessKeyId: 'id',
  secretAccessKey: 'secret',
);

/// The Cloud (Supabase) card on Backup & restore.
void main() {
  late AppDatabase db;
  late Directory dir;
  late FakeCloudDatabase cloud;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
    await loadSampleData(db);
    dir = Directory.systemTemp.createTempSync('myfin-ui-cloud');
    cloud = FakeCloudDatabase();
  });
  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  /// Runs [task] in the test's zone, letting real file and database work
  /// finish between frames.
  Future<void> run(WidgetTester tester, Future<void> Function() task) async {
    var done = false;
    task().whenComplete(() => done = true);
    for (var i = 0; i < 100 && !done; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(done, isTrue, reason: 'finished');
  }

  CloudSyncController controller(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(BackupScreen)))
          .read(cloudSyncProvider.notifier);

  Future<void> pump(WidgetTester tester, {CloudConfig? connected}) async {
    final ledger = await tester.runAsync(() async {
      if (connected != null) await CloudFiles(dir).writeConfig(connected);
      return Ledger.load(db);
    });
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 1080 / 384;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ledgerProvider.overrideWith((ref) => Stream.value(ledger!)),
          databaseProvider.overrideWithValue(db),
          repositoryProvider.overrideWithValue(LedgerRepository(db)),
          todayProvider.overrideWithValue(DateTime(2026, 12, 2)),
          cloudFilesProvider.overrideWith((ref) => CloudFiles(dir)),
          appIdProvider.overrideWith((ref) => 'com.myfin.my_fin_tracker'),
          receiptStoreProvider.overrideWith((ref) => ReceiptStore(Directory('${dir.path}/r'))),
          cloudConnectorProvider.overrideWithValue(FakeConnector(cloud, FakeStore())),
        ],
        child: MaterialApp(theme: buildTheme(Brightness.light), home: const BackupScreen()),
      ),
    );
    await run(tester, () => controller(tester).load());
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('CLOUD (SUPABASE)'), 300);
    await tester.pumpAndSettle();
  }

  testWidgets('off: no Google Drive, offers to connect Supabase', (tester) async {
    await pump(tester);
    expect(find.textContaining('Google'), findsNothing);
    expect(find.text('Off'), findsOneWidget);
    expect(find.text('Connect Supabase'), findsOneWidget);
    await tester.ensureVisible(find.text('Connect Supabase'));
    await tester.tap(find.text('Connect Supabase'));
    await tester.pumpAndSettle();
    expect(find.text('Session pooler URI'), findsOneWidget);
    final uri = find.widgetWithText(TextField, 'Session pooler URI');
    await tester.enterText(
      uri,
      'postgresql://postgres.abc:[YOUR-PASSWORD]@aws-0-ap-south-1.pooler.supabase.com:5432/postgres',
    );
    await tester.pump();
    expect(find.textContaining('in place of [YOUR-PASSWORD]'), findsWidgets);
    await tester.enterText(uri, config.database);
    await tester.pump();
    expect(find.textContaining('[YOUR-PASSWORD]'), findsOneWidget, reason: 'only the help text');
    await tester.scrollUntilVisible(
      find.text('Connect and sync'),
      300,
      scrollable: find
          .descendant(of: find.byType(CloudSetupScreen), matching: find.byType(Scrollable))
          .first,
    );
    await tester.pumpAndSettle();
    final go = tester.widget<ButtonStyleButton>(
      find.ancestor(
        of: find.text('Connect and sync'),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      ),
    );
    expect(go.onPressed, isNotNull);
    expect(
      find.text('https://abc.storage.supabase.co/storage/v1/s3', skipOffstage: false),
      findsOneWidget,
      reason: 'endpoint guessed from the URI',
    );
    expect(find.text('ap-south-1', skipOffstage: false), findsOneWidget);
  });

  testWidgets('connected: sync now, restore, back up, turn off', (tester) async {
    await pump(tester, connected: config);
    await run(tester, () => controller(tester).syncNow());
    await tester.pumpAndSettle();
    expect(find.text('On'), findsOneWidget);
    expect(find.textContaining('Synced '), findsOneWidget);
    expect(find.text('Sync now'), findsOneWidget);
    expect(find.text('Restore from cloud'), findsOneWidget);
    expect(find.text('Back up to cloud now'), findsOneWidget);
    expect(find.text('Turn off'), findsOneWidget);
    expect(cloud.books_.keys, ['com.myfin.my_fin_tracker']);
  });

  testWidgets('a cloud copy from another phone: asks which to keep', (tester) async {
    await tester.runAsync(
      () => cloud.apply(
        'com.myfin.my_fin_tracker',
        upserts: const [],
        deletes: const [],
        info: CloudBook(
          book: 'com.myfin.my_fin_tracker',
          schemaVersion: db.schemaVersion,
          device: 'other-phone',
          syncedAt: DateTime.utc(2026, 11, 30, 8),
          counts: const {'entries': 120},
        ),
      ),
    );
    await pump(tester, connected: config);
    await run(tester, () => controller(tester).syncNow());
    await tester.pumpAndSettle();
    expect(find.text('Needs you'), findsOneWidget);
    expect(find.textContaining('The cloud already has data (another device'), findsOneWidget);
    expect(find.text('Use the cloud copy'), findsOneWidget);
    expect(find.text('Use this device\'s data'), findsOneWidget);
    expect(find.text('Sync now'), findsNothing);
    expect(cloud.books_['com.myfin.my_fin_tracker']!.device, 'other-phone');
  });
}
