import 'package:drift/drift.dart' hide isNull;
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
import 'package:my_fin_tracker/features/home/money_details_screen.dart';
import 'package:my_fin_tracker/ledger/ledger.dart';
import 'package:my_fin_tracker/ui/collapsible.dart';

/// Home and its details screen, at Galaxy S24 size.
void main() {
  late AppDatabase db;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
    await loadSampleData(db);
  });
  tearDown(() => db.close());

  Future<void> pump(
    WidgetTester tester, {
    Widget home = const Scaffold(body: HomeScreen()),
    Map<String, String> settings = const {},
    Brightness brightness = Brightness.light,
  }) async {
    final ledger = await tester.runAsync(() async {
      final repo = LedgerRepository(db);
      for (final MapEntry(:key, :value) in settings.entries) {
        await repo.setSetting(key, value);
      }
      return Ledger.load(db);
    });
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 1080 / 384;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ledgerProvider.overrideWith((ref) => Stream.value(ledger!)),
          repositoryProvider.overrideWithValue(LedgerRepository(db)),
          todayProvider.overrideWithValue(DateTime(2026, 10, 8)),
        ],
        child: MaterialApp(theme: buildTheme(brightness), home: home),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final brightness in Brightness.values) {
    testWidgets('history, the main card and its breakdown (${brightness.name})', (tester) async {
      await pump(tester, brightness: brightness);
      // Left to spend ৳24,420 − bills ৳4,000.
      expect(find.text('LEFT TO SPEND AFTER BILLS'), findsOneWidget);
      expect(find.text('৳20,420'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Budget by category'), 300);
      expect(find.text('Left to spend'), findsOneWidget);
      expect(find.textContaining('Bank ৳'), findsWidgets, reason: 'where the spending money is');
      expect(find.text('Bills to pay'), findsOneWidget);

      await tester.ensureVisible(find.text('Budget by category'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Budget by category'));
      await tester.pumpAndSettle();
      final open = await tester.runAsync(
        () async => (await Ledger.load(db)).settings[homeCollapsedSetting],
      );
      expect(open, contains('breakdown+'));
      await tester.scrollUntilVisible(find.text('RECENT'), 300);
      expect(find.text('See all'), findsOneWidget);
    });
  }

  testWidgets('the breakdown lists each budget and offers Cover when over', (tester) async {
    await tester.runAsync(() async {
      final l = await Ledger.load(db);
      final ration = l.categories.values.firstWhere((c) => c.name == 'Ration').id;
      final bank = l.accounts.values.firstWhere((a) => a.name == 'Bank').id;
      await LedgerRepository(db).expense(
        DateTime(2026, 10, 7),
        taka(20000),
        categoryId: ration,
        from: (account: bank, fund: l.spendingFund.id),
      );
    });
    await pump(tester, settings: {homeCollapsedSetting: 'breakdown+'});
    await tester.scrollUntilVisible(find.text('Hide budget by category'), 300);
    expect(find.text('Ration'), findsWidgets);
    expect(find.text('Cover'), findsWidgets);
  });

  testWidgets('tapping a bill opens Quick add filled in', (tester) async {
    final bill = await tester.runAsync(
      () async => (await Ledger.load(db)).unpaidFixedBills(const Period(2026, 10)).first,
    );
    await pump(tester);
    await tester.scrollUntilVisible(find.text('BILLS TO PAY'), 300);
    final row = find.descendant(
      of: find.ancestor(of: find.text('BILLS TO PAY'), matching: find.byType(CollapsibleCard)),
      matching: find.text(bill!.category.name),
    );
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    // Pay, or pay into a pot.
    expect(find.textContaining('Pay into '), findsOneWidget);
    await tester.tap(find.text('Pay ${formatTaka(bill.remaining)}'));
    await tester.pumpAndSettle();
    final chip = tester.widget<ChoiceChip>(
      find.ancestor(of: find.text(bill.category.name).last, matching: find.byType(ChoiceChip)),
    );
    expect(chip.selected, isTrue);
    expect(
      find.textContaining(formatTaka(bill.remaining, symbol: false), findRichText: true),
      findsWidgets,
    );
  });

  testWidgets('a bill paid into a pot as cash is no longer due', (tester) async {
    final bill = await tester.runAsync(
      () async => (await Ledger.load(db)).unpaidFixedBills(const Period(2026, 10)).first,
    );
    await pump(tester);
    await tester.scrollUntilVisible(find.text('BILLS TO PAY'), 300);
    final row = find.descendant(
      of: find.ancestor(of: find.text('BILLS TO PAY'), matching: find.byType(CollapsibleCard)),
      matching: find.text(bill!.category.name),
    );
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Pay into '));
    await tester.pumpAndSettle();
    expect(find.text('Pay ${bill.category.name} into a pot'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Cash'));
    await tester.pumpAndSettle();
    final pay = find.textContaining('Pay ${formatTaka(bill.remaining)} into ');
    await tester.ensureVisible(pay);
    await tester.pumpAndSettle();
    await tester.tap(pay);
    await tester.pumpAndSettle();
    final after = await tester.runAsync(() => Ledger.load(db));
    expect(
      after!.unpaidFixedBills(const Period(2026, 10)).map((b) => b.category.id),
      isNot(contains(bill.category.id)),
    );
    final cash = after.accounts.values.firstWhere((a) => a.name == 'Cash').id;
    expect(after.paidToPots(const Period(2026, 10)), {bill.category.id: bill.remaining});
    expect(
      after.funds.keys
          .where((f) => f != after.spendingFund.id)
          .fold<Poisha>(0, (t, f) => t + after.cell(cash, f)),
      greaterThanOrEqualTo(bill.remaining),
    );
  });

  testWidgets('folded sections stay folded', (tester) async {
    await pump(tester, settings: {homeCollapsedSetting: 'attention,history'});
    expect(find.text('NEEDS ATTENTION'), findsOneWidget);
    expect(find.text('No backup yet'), findsNothing);
    expect(find.text('See all'), findsNothing);
    await tester.scrollUntilVisible(find.text('RECENT'), 300);
    await tester.tap(find.text('RECENT'));
    await tester.pumpAndSettle();
    final saved = await tester.runAsync(
      () async => (await Ledger.load(db)).settings[homeCollapsedSetting],
    );
    expect(saved, 'attention', reason: 'Recent opened again');
  });

  testWidgets("What it's for opens the details", (tester) async {
    await pump(tester);
    await tester.scrollUntilVisible(find.text('WHAT YOUR MONEY IS FOR'), 300);
    await tester.scrollUntilVisible(find.textContaining('Floating', findRichText: true), 300);
    // An outline, one line per kind of money; no table on Home.
    expect(find.text('Sector'), findsNothing);
    expect(find.text('Monthly Savings'), findsOneWidget);
    expect(find.text('৳68,000'), findsOneWidget);
    expect(find.textContaining('Saved for things', findRichText: true), findsOneWidget);
    expect(find.text('৳40,500'), findsOneWidget);
    await tester.ensureVisible(find.text('WHAT YOUR MONEY IS FOR'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('WHAT YOUR MONEY IS FOR'));
    await tester.pumpAndSettle();
    expect(find.text('EVERY POT'), findsOneWidget);
    // The bank/cash table lives here.
    await tester.scrollUntilVisible(find.text('Sector'), 300);
    expect(find.text('1,32,920'), findsOneWidget, reason: 'bank + cash + wallets');
    await tester.scrollUntilVisible(find.text('৳4,28,770'), 300);
    expect(find.textContaining('Net worth', findRichText: true), findsOneWidget);
  });

  testWidgets('income straight into savings is shown apart, not in the sum', (tester) async {
    await tester.runAsync(() async {
      final l = await Ledger.load(db);
      final other = l.categories.values.firstWhere((c) => c.name == 'Other income').id;
      final bank = l.accounts.values.firstWhere((a) => a.name == 'Bank').id;
      final savings = l.funds.values.firstWhere((f) => f.name == 'Monthly Savings').id;
      await LedgerRepository(db).income(
        DateTime(2026, 10, 7),
        taka(5000),
        categoryId: other,
        to: (account: bank, fund: savings),
      );
    });
    await pump(tester, home: const MoneyDetailsScreen());
    await tester.scrollUntilVisible(
      find.text('Also received: Other income ৳5,000 → Monthly Savings'),
      300,
    );
    expect(find.text('Other income'), findsNothing, reason: 'not a row of the sum');
  });

  testWidgets('Spent in October: total and where it came from', (tester) async {
    await pump(tester);
    final ledger = await tester.runAsync(() => Ledger.load(db));
    final byFund = ledger!.spentByFund(const Period(2026, 10));
    final total = byFund.values.fold<int>(0, (t, v) => t + v);
    final title = find.text('SPENT IN OCTOBER');
    await tester.scrollUntilVisible(title, 300);
    expect(title, findsOneWidget);
    await tester.scrollUntilVisible(find.text('Total spent'), 200);
    expect(find.textContaining('From This month', findRichText: true), findsOneWidget);
    expect(find.text(formatTaka(total)), findsWidgets);
  });

  testWidgets('money no budget needs: Not in any budget → To Floating', (tester) async {
    // Last month's carry, or a refund of an unbudgeted spend: more in This
    // month than the budgets need.
    final before = await tester.runAsync(() => Ledger.load(db));
    final extra = before!.summary(const Period(2026, 10)).unplanned;
    expect(extra, greaterThan(0), reason: 'the sample carries money into October');
    await pump(tester, settings: {homeCollapsedSetting: 'breakdown+'});
    final row = find.text('To Floating');
    await tester.scrollUntilVisible(row, 200);
    expect(find.text('Not in any budget'), findsOneWidget);
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(row);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    final after = await tester.runAsync(() => Ledger.load(db));
    expect(after!.summary(const Period(2026, 10)).unplanned, 0);
    expect(after.unplannedMoney, extra);
  });
}
