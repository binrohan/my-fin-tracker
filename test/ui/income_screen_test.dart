import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_fin_tracker/app/providers.dart';
import 'package:my_fin_tracker/app/theme.dart';
import 'package:my_fin_tracker/data/database.dart';
import 'package:my_fin_tracker/data/ledger_repository.dart';
import 'package:my_fin_tracker/data/sample_data.dart';
import 'package:my_fin_tracker/features/income/income_screen.dart';
import 'package:my_fin_tracker/features/more/more_screen.dart';
import 'package:my_fin_tracker/ledger/ledger.dart';

/// Income on the phone (S24 size), and its place under More.
void main() {
  late AppDatabase db;
  late Ledger sample;

  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
    await loadSampleData(db);
    sample = await Ledger.load(db);
  });
  tearDownAll(() => db.close());

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 1080 / 384;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ledgerProvider.overrideWith((ref) => Stream.value(sample)),
          repositoryProvider.overrideWithValue(LedgerRepository(db)),
          todayProvider.overrideWithValue(DateTime(2026, 10, 8)),
        ],
        child: MaterialApp(theme: buildTheme(Brightness.light), home: home),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the income year so far, by month and by type', (tester) async {
    await pump(tester, const IncomeScreen());
    expect(find.text('INCOME THIS YEAR SO FAR'), findsOneWidget);
    expect(find.text('2026-27'), findsWidgets);
    expect(find.text('MONTH BY MONTH · 2026-27'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Salary').first, 300);
    expect(find.text('Salary'), findsWidgets);
    expect(tester.takeException(), isNull);

    // The year before has nothing in the example data.
    await tester.tap(find.byTooltip('Year before'));
    await tester.pumpAndSettle();
    expect(find.text('2025-26'), findsWidgets);
    expect(find.text('INCOME IN 2025-26'), findsOneWidget);
  });

  testWidgets('More has Income', (tester) async {
    await pump(tester, const MoreScreen());
    expect(find.text('Income'), findsOneWidget);
    expect(find.text('July–June, vs last year'), findsOneWidget);
  });
}
