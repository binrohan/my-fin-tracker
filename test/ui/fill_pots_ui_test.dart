import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_fin_tracker/app/providers.dart';
import 'package:my_fin_tracker/app/theme.dart';
import 'package:my_fin_tracker/core/money.dart';
import 'package:my_fin_tracker/core/period.dart';
import 'package:my_fin_tracker/data/database.dart';
import 'package:my_fin_tracker/data/ledger_repository.dart';
import 'package:my_fin_tracker/data/sample_data.dart';
import 'package:my_fin_tracker/features/home/home_screen.dart';
import 'package:my_fin_tracker/features/plan/record_income_sheet.dart';
import 'package:my_fin_tracker/ledger/allocation.dart';
import 'package:my_fin_tracker/ledger/enums.dart';
import 'package:my_fin_tracker/ledger/ledger.dart';

/// Parking a salary without the split offers to fill the pots on the 1st;
/// a salary never split shows "Fill your pots as planned" on Home.
void main() {
  late AppDatabase db;
  late IncomeSource source;
  late AllocationPlan plan;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
    await loadSampleData(db);
    final l = await Ledger.load(db);
    int fund(String n) => l.funds.values.firstWhere((f) => f.name == n).id;
    final salary = l.categories.values.firstWhere((c) => c.name == 'Salary').id;
    final bank = l.accounts.values.firstWhere((a) => a.name == 'Bank').id;
    source = IncomeSource(
      categoryId: salary,
      amount: taka(90000),
      day: 26,
      accountId: bank,
      forNextMonth: true,
    );
    plan = AllocationPlan(
      categoryId: salary,
      incomes: [source],
      items: [
        AllocationItem(fundId: fund('Monthly Savings'), amount: taka(20000)),
        AllocationItem(fundId: fund('New Laptop'), amount: taka(8000)),
      ],
      expenseTarget: taka(62000),
    );
    await LedgerRepository(db).setSetting(AllocationPlan.settingKey, plan.encode());
  });
  tearDown(() => db.close());

  Future<void> pump(WidgetTester tester, Widget home, DateTime today) async {
    final ledger = await tester.runAsync(() => Ledger.load(db));
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 1080 / 384;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ledgerProvider.overrideWith((ref) => Stream.value(ledger!)),
          repositoryProvider.overrideWithValue(LedgerRepository(db)),
          todayProvider.overrideWithValue(today),
        ],
        child: MaterialApp(theme: buildTheme(Brightness.light), home: home),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapAndWait(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(f);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
  }

  testWidgets('split off: "Fill pots on 1 November" is offered, on, and saved', (tester) async {
    await pump(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showRecordIncome(context, source),
            child: const Text('record'),
          ),
        ),
      ),
      DateTime(2026, 10, 27),
    );
    await tester.tap(find.text('record'));
    await tester.pumpAndSettle();
    expect(find.text('Fill pots on 1 November'), findsNothing, reason: 'split now is on');
    await tester.tap(find.text('Split as planned, now'));
    await tester.pumpAndSettle();
    expect(find.text('Fill pots on 1 November'), findsOneWidget);
    expect(find.textContaining('৳28,000 goes to your pots'), findsOneWidget);
    await tapAndWait(tester, find.text('Record ৳90,000'));
    final after = await tester.runAsync(() => Ledger.load(db));
    expect(after!.splitOnRelease(const Period(2026, 11)), splitOnFirst);
    expect(after.heldForNextMonth, taka(90000));
  });

  testWidgets('Home asks to fill the pots of a salary never split; one tap fills', (tester) async {
    // What 1.9.1 left: parked whole, split marked done, pots empty.
    await tester.runAsync(() async {
      final repo = LedgerRepository(db);
      await repo.receiveIncome(
        DateTime(2026, 10, 27),
        taka(90000),
        categoryId: source.categoryId,
        account: source.accountId!,
        to: IncomeTo.nextMonth,
      );
      await repo.deleteSetting(potsFilledKey(const Period(2026, 11)));
      await repo.closeMonth(const Period(2026, 10));
      await repo.releaseHeldIncome(DateTime(2026, 11, 1));
    });
    final before = await tester.runAsync(() => Ledger.load(db));
    final savings = before!.funds.values.firstWhere((f) => f.name == 'Monthly Savings').id;
    await pump(tester, const Scaffold(body: HomeScreen()), DateTime(2026, 11, 1));
    final row = find.text('Fill your pots as planned');
    await tester.scrollUntilVisible(row, 300);
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('Fill pots for November 2026'), findsOneWidget);
    await tapAndWait(tester, find.text('Fill pots ৳28,000'));
    final after = await tester.runAsync(() => Ledger.load(db));
    expect(after!.fundBalance(savings), before.fundBalance(savings) + taka(20000));
    expect(after.potsToFill(DateTime(2026, 11, 1)), isNull);
  });
}
