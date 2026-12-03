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
import 'package:my_fin_tracker/data/database.dart';
import 'package:my_fin_tracker/data/sample_data.dart';
import 'package:my_fin_tracker/desktop/desktop_home.dart';
import 'package:my_fin_tracker/desktop/desktop_loans.dart';
import 'package:my_fin_tracker/desktop/desktop_more.dart';
import 'package:my_fin_tracker/desktop/desktop_save.dart';
import 'package:my_fin_tracker/desktop/desktop_spend.dart';
import 'package:my_fin_tracker/features/income/income_screen.dart';
import 'package:my_fin_tracker/features/quick_add/quick_add_sheet.dart';
import 'package:my_fin_tracker/desktop/desktop_settings.dart';
import 'package:my_fin_tracker/desktop/desktop_widgets.dart';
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
