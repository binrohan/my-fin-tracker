import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_fin_tracker/app/appearance.dart';
import 'package:my_fin_tracker/app/providers.dart';
import 'package:my_fin_tracker/app/theme.dart';
import 'package:my_fin_tracker/core/money.dart';
import 'package:my_fin_tracker/core/period.dart';
import 'package:my_fin_tracker/data/database.dart';
import 'package:my_fin_tracker/data/sample_data.dart';
import 'package:my_fin_tracker/desktop/desktop_home.dart';
import 'package:my_fin_tracker/desktop/desktop_loans.dart';
import 'package:my_fin_tracker/desktop/desktop_more.dart';
import 'package:my_fin_tracker/desktop/desktop_save.dart';
import 'package:my_fin_tracker/desktop/desktop_spend.dart';
import 'package:my_fin_tracker/features/cash/cash_screen.dart';
import 'package:my_fin_tracker/features/income/income_screen.dart';
import 'package:my_fin_tracker/features/quick_add/quick_add_sheet.dart';
import 'package:my_fin_tracker/features/save/fund_screen.dart';
import 'package:my_fin_tracker/desktop/desktop_settings.dart';
import 'package:my_fin_tracker/desktop/desktop_widgets.dart';
import 'package:my_fin_tracker/ledger/enums.dart';
import 'package:my_fin_tracker/ledger/ledger.dart';

import 'quick_add_test.dart' show RecordingRepository;

/// The desktop Home and Settings at 1440 × 900, as on a PC.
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

  Future<RecordingRepository> pump(WidgetTester tester, Widget home, {Ledger? ledger}) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final repo = RecordingRepository(db);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ledgerProvider.overrideWith((ref) => Stream.value(ledger ?? sample)),
          repositoryProvider.overrideWithValue(repo),
          todayProvider.overrideWithValue(DateTime(2026, 10, 8)),
        ],
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(body: home),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return repo;
  }

  testWidgets('Home shows the month in one screen, Quick add open', (tester) async {
    await pump(tester, const DesktopHome());
    for (final text in [
      'October 2026',
      'Day 8 of 31',
      'Balanced',
      'LEFT TO SPEND AFTER BILLS',
      'LEFT TO SPEND',
      'SPENT OF BUDGET',
      'WHAT YOUR MONEY IS FOR',
      'DAY BY DAY · NOT COUNTING FIXED BILLS',
      'This month',
      'Floating',
      'Next month',
      'Bills & loans',
      'QUICK ADD',
      'RECENT',
    ]) {
      expect(find.text(text, skipOffstage: false), findsWidgets, reason: text);
    }
    expect(find.byType(SyncButton), findsOneWidget);
    expect(find.text('Cloud off'), findsOneWidget, reason: 'not connected in the test');
    // The day bars' two lines: budget a day, and what was spent a day in
    // the 8 days so far (fixed bills left out).
    final spent = sample.entries
        .where(
          (e) =>
              e.type == EntryType.expense &&
              const Period(2026, 10).contains(e.date) &&
              !(sample.categories[e.categoryId]?.isFixed ?? false),
        )
        .fold<int>(0, (t, e) => t + e.amount);
    final average = formatTaka((spent / 8 / 100).round() * 100);
    expect(find.text('You spend: $average a day on average'), findsOneWidget);
    expect(find.textContaining('Budget: ৳'), findsOneWidget);
    // The sample's October: ৳24,420 left to spend, ৳4,000 of bills still to pay.
    expect(find.text('bills still to pay: ${formatTaka(taka(4000))}'), findsOneWidget);
    expect(tester.takeException(), isNull);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Quick add on Home: type the amount, pick, Enter, ready again', (tester) async {
    final repo = await pump(tester, const DesktopHome());
    expect(find.byIcon(Icons.backspace_outlined), findsNothing, reason: 'no number pad on a PC');
    for (final key in [
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit5,
      LogicalKeyboardKey.digit0,
    ]) {
      await tester.sendKeyEvent(key);
    }
    await tester.pump();
    final chip = find.descendant(of: find.byType(QuickAddSheet), matching: find.text('Ration'));
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(find.text('Save ৳350 to Ration'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(repo.expenses, hasLength(1));
    expect(repo.expenses.single.amount, taka(350));
    expect(find.text('Choose a category'), findsOneWidget, reason: 'cleared for the next one');
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Settings: dark mode is a switch, and only this computer\'s', (tester) async {
    final repo = await pump(tester, const DesktopSettingsScreen());
    expect(find.text('Dark mode'), findsOneWidget);
    expect(find.text('Follow the computer'), findsOneWidget);
    expect(find.textContaining('Appearance and lock are for this computer only'), findsOneWidget);
    await tester.tap(find.widgetWithText(SwitchListTile, 'Dark mode'));
    await tester.pumpAndSettle();
    expect(repo.settingsWritten[Appearance.modeKey], 'dark');
    // The lock follows the real system: Windows Hello on Windows, none on Linux
    // (where these tests run).
    expect(
      find.text(
        Platform.isWindows
            ? 'Windows Hello when the app opens'
            : 'App lock is not available on Linux.',
      ),
      findsOneWidget,
    );
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Home: the money bar shows the month\'s income split, and all money now', (
    tester,
  ) async {
    await pump(tester, const DesktopHome());
    expect(find.textContaining('income'), findsWidgets);
    expect(find.textContaining('Monthly budget'), findsOneWidget);
    expect(find.text('ALL YOUR MONEY NOW'), findsOneWidget);
    // The bar's pieces have height (they were 0 high before 1.15.0).
    final pieces = find.descendant(of: find.byType(ClipRRect), matching: find.byType(ColoredBox));
    expect(pieces, findsWidgets);
    expect(tester.getSize(pieces.first).height, greaterThan(10));
    debugDefaultTargetPlatformOverride = null;
  });

  for (final (name, page, texts) in <(String, Widget, List<String>)>[
    (
      'Spend',
      const DesktopSpend(),
      ['Expenses', 'SPENT OF BUDGET', 'Budget by category · click a row for its actions', 'Ration'],
    ),
    (
      'Save',
      const DesktopSave(),
      ['Savings', 'IN POTS AND GOALS', 'FLOATING', 'OWED BACK TO SAVINGS'],
    ),
    (
      'Loans',
      const DesktopLoans(),
      ['Loans', 'PEOPLE OWE YOU', 'From your savings', 'Lent to people', 'Borrowed from people'],
    ),
    (
      'More',
      const DesktopMore(),
      ['More', 'Income', 'Monthly plan', 'RULES', 'Charge when borrowing from savings'],
    ),
    (
      'Income',
      const IncomeScreen(embedded: true),
      ['Income', 'BY TYPE', 'MONTH BY MONTH · 2026-27', 'INCOME THIS YEAR SO FAR'],
    ),
  ]) {
    testWidgets('$name fills a wide window without errors', (tester) async {
      await pump(tester, page);
      for (final t in texts) {
        expect(find.text(t, skipOffstage: false), findsWidgets, reason: t);
      }
      expect(tester.takeException(), isNull);
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets('Home: the cash drawer and where your money is, under Floating', (tester) async {
    await pump(tester, const DesktopHome());
    final cash = sample.accounts.values.firstWhere((a) => a.type == AccountType.cash);
    expect(find.text('Cash drawer', skipOffstage: false), findsOneWidget);
    expect(find.text('not counted yet', skipOffstage: false), findsOneWidget);
    expect(
      find.text(formatTaka(sample.accountBalance(cash.id)), skipOffstage: false),
      findsWidgets,
    );
    expect(find.text('Where your money is', skipOffstage: false), findsOneWidget);
    expect(find.text(formatTaka(sample.liquidTotal()), skipOffstage: false), findsWidgets);
    double top(String text) => tester.getTopLeft(find.text(text, skipOffstage: false).first).dy;
    expect(top('Cash drawer'), lessThan(top('Where your money is')));
    expect(top('Where your money is'), lessThan(top('Next month')));

    final open = find.text('Open or count cash');
    await tester.ensureVisible(open);
    await tester.pumpAndSettle();
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(find.byType(CashScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Spend: a row\'s menu adds an expense to it from This month', (tester) async {
    final repo = await pump(tester, const DesktopSpend());
    await tester.tap(find.text('Ration').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add an expense from This month'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.digit5);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
    await tester.pump();
    expect(find.text('Save ৳50 to Ration'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    final ration = sample.categories.values.firstWhere((c) => c.name == 'Ration');
    expect(repo.expenses.single.categoryId, ration.id);
    expect(repo.expenses.single.amount, taka(50));
    expect(repo.expenses.single.date, DateTime(2026, 10, 8));
    expect(repo.expenses.single.from.fund, sample.spendingFund.id);
    expect(find.byType(QuickAddSheet), findsNothing, reason: 'closed after saving');
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Spend: a section asks which sub-category, a bill starts on what is left', (
    tester,
  ) async {
    final repo = await pump(tester, const DesktopSpend());
    final lines = sample.categoryLines(Period(2026, 10), CategoryKind.expense);
    final section = lines.firstWhere(
      (l) => l.children.any((c) => c.category.isFixed && c.remaining > 0),
    );
    final bill = section.children.firstWhere((c) => c.category.isFixed && c.remaining > 0);
    await tester.tap(find.text(section.category.name).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add an expense from This month'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SimpleDialogOption, bill.category.name));
    await tester.pumpAndSettle();
    final save = find.text('Save ${formatTaka(bill.remaining)} to ${bill.category.name}');
    expect(save, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(repo.expenses.single.categoryId, bill.category.id);
    expect(repo.expenses.single.amount, bill.remaining);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Save: pots and goals in a table, sorted by a click on a column', (tester) async {
    await pump(tester, const DesktopSave());
    final today = DateTime(2026, 10, 8);
    final goals = sample.fundsOfKind(FundKind.goal).where((f) => f.achievedAt == null).toList();
    final pots = [...sample.fundsOfKind(FundKind.savings), ...goals];
    Poisha saved(Fund f) => sample.fundBalance(f.id, liquidOnly: false);
    List<String> shown() {
      double y(Fund f) => tester.getTopLeft(find.text(f.name).last).dy;
      return ([...pots]..sort((a, b) => y(a).compareTo(y(b)))).map((f) => f.name).toList();
    }

    Future<void> click(String title) async {
      await tester.ensureVisible(find.text(title).last);
      await tester.tap(find.text(title).last);
      await tester.pumpAndSettle();
    }

    final own = pots.map((f) => f.name).toList();
    final biggest = ([...pots]..sort((a, b) => saved(b).compareTo(saved(a)))).map((f) => f.name);
    expect(pots.length, greaterThan(2));
    expect(shown(), own);
    await click('Saved');
    expect(shown(), biggest.toList(), reason: 'biggest first');
    await click('Saved');
    expect(shown(), biggest.toList().reversed.toList(), reason: 'turned round');
    await click('Saved');
    expect(shown(), own, reason: 'back to your own order');
    await click('Pot or goal');
    expect(shown(), [...own]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())));

    // Pots without a target stay last both ways.
    final noTarget = pots.where((f) => (f.targetAmount ?? 0) == 0).map((f) => f.name).toSet();
    expect(noTarget, isNotEmpty);
    for (var i = 0; i < 2; i++) {
      await click('Target');
      expect(shown().reversed.take(noTarget.length).toSet(), noTarget);
    }

    // The total is the figure at the top of the page.
    final total = pots.fold<Poisha>(0, (t, f) => t + saved(f));
    expect(find.text(formatTaka(total)), findsOneWidget);
    expect(find.text(formatTaka(total, symbol: false)), findsOneWidget);
    expect(sample.goalStatus(goals.first, today).target, greaterThan(0));

    await tester.tap(find.text(own.last).last);
    await tester.pumpAndSettle();
    expect(find.byType(FundScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('More on a computer has no example data or delete all', (tester) async {
    await pump(tester, const DesktopMore());
    expect(find.text('Load example', skipOffstage: false), findsNothing);
    expect(find.text('Delete all data', skipOffstage: false), findsNothing);
    debugDefaultTargetPlatformOverride = null;
  });

  test('synced time in plain words', () {
    final now = DateTime(2026, 12, 14, 15);
    expect(syncedWhen(DateTime(2026, 12, 14, 14, 32), now), 'today, 14:32');
    expect(syncedWhen(DateTime(2026, 12, 13, 9, 5), now), 'yesterday, 09:05');
    expect(syncedWhen(DateTime(2026, 12, 3, 18), now), '3 Dec, 18:00');
  });
}
