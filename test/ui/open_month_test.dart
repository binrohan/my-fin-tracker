import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_fin_tracker/app/providers.dart';
import 'package:my_fin_tracker/app/theme.dart';
import 'package:my_fin_tracker/core/period.dart';
import 'package:my_fin_tracker/data/database.dart';
import 'package:my_fin_tracker/data/ledger_repository.dart';
import 'package:my_fin_tracker/data/sample_data.dart';
import 'package:my_fin_tracker/desktop/desktop_home.dart';
import 'package:my_fin_tracker/desktop/desktop_spend.dart';
import 'package:my_fin_tracker/features/home/home_screen.dart';
import 'package:my_fin_tracker/features/spend/spend_screen.dart';
import 'package:my_fin_tracker/ledger/ledger.dart';

/// On 1 November with October not closed, the screens stay on October.
void main() {
  late AppDatabase db;
  late Ledger open;
  late Ledger closed;

  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
    await loadSampleData(db);
    open = await Ledger.load(db);
    await LedgerRepository(db).closeMonth(const Period(2026, 10));
    closed = await Ledger.load(db);
  });
  tearDownAll(() => db.close());

  Future<void> pump(
    WidgetTester tester,
    Widget screen,
    Ledger ledger,
    Size size,
    double dpr,
  ) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = dpr;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          ledgerProvider.overrideWith((ref) => Stream.value(ledger)),
          repositoryProvider.overrideWithValue(LedgerRepository(db)),
          todayProvider.overrideWithValue(DateTime(2026, 11, 1)),
        ],
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(body: screen),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('phone: Home and Spend stay on October until it is closed', (tester) async {
    const size = Size(1080, 2340);
    const dpr = 1080 / 384;
    await pump(tester, const HomeScreen(), open, size, dpr);
    expect(find.text('October 2026'), findsOneWidget);
    expect(find.text('Over, not closed yet'), findsOneWidget);
    expect(find.text('Close October 2026'), findsOneWidget);
    expect(find.textContaining("November's money and budgets start once"), findsOneWidget);
    expect(find.text('৳20,420'), findsOneWidget, reason: "October's figure");
    expect(find.text('October is over'), findsOneWidget);
    await pump(tester, const SpendScreen(), open, size, dpr);
    expect(find.text('October 2026 · over, not closed yet'), findsOneWidget);

    await pump(tester, const HomeScreen(), closed, size, dpr);
    expect(find.text('November 2026'), findsOneWidget);
    expect(find.text('Day 1 of 30'), findsOneWidget);
    expect(find.text('Close October 2026'), findsNothing);
  });

  testWidgets('PC: Home and Spend stay on October until it is closed', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    await pump(tester, const DesktopHome(), open, const Size(1440, 900), 1);
    expect(find.text('October 2026'), findsOneWidget);
    expect(find.text('Over, not closed yet'), findsOneWidget);
    expect(find.text('Close October 2026'), findsOneWidget);
    await pump(tester, const DesktopSpend(), open, const Size(1440, 900), 1);
    expect(find.text('October 2026 · over, not closed yet'), findsOneWidget);
    await pump(tester, const DesktopHome(), closed, const Size(1440, 900), 1);
    expect(find.text('November 2026'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });
}
