import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_fin_tracker/app/providers.dart';
import 'package:my_fin_tracker/app/theme.dart';
import 'package:my_fin_tracker/core/money.dart';
import 'package:my_fin_tracker/data/database.dart';
import 'package:my_fin_tracker/data/ledger_repository.dart';
import 'package:my_fin_tracker/data/sample_data.dart';
import 'package:my_fin_tracker/data/setup_repository.dart';
import 'package:my_fin_tracker/features/save/fund_screen.dart';
import 'package:my_fin_tracker/ledger/allocation.dart';
import 'package:my_fin_tracker/ledger/enums.dart';
import 'package:my_fin_tracker/ledger/ledger.dart';

/// Editing a pot or goal from its own page: target, archive, delete.
void main() {
  late AppDatabase db;
  late SetupRepository setup;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
    setup = SetupRepository(db);
    await loadSampleData(db);
  });
  tearDown(() => db.close());

  Future<Ledger> load() => Ledger.load(db);

  Future<void> open(WidgetTester tester, int fundId) async {
    final ledger = (await tester.runAsync(load))!;
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 1080 / 384;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          ledgerProvider.overrideWith((ref) => Stream.value(ledger)),
          todayProvider.overrideWithValue(DateTime(2026, 10, 8)),
        ],
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(builder: (_) => FundScreen(fundId: fundId)),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
  }

  Future<void> tapAndWait(WidgetTester tester, Finder f) async {
    await tester.runAsync(() async {
      await tester.tap(f);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();
  }

  testWidgets('a goal\'s target is raised from its page; history keeps it', (tester) async {
    final id = (await tester.runAsync(load))!.funds.values
        .firstWhere((f) => f.name == 'New Laptop')
        .id;
    await open(tester, id);
    expect(find.textContaining('It has history'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged, isNull);
    await tester.enterText(find.widgetWithText(TextField, 'Target amount'), '100000');
    await tapAndWait(tester, find.text('Save'));
    final after = (await tester.runAsync(load))!;
    expect(after.funds[id]!.targetAmount, taka(100000));
    expect(await tester.runAsync(() => setup.deleteFund(id)), isFalse);
  });

  testWidgets('a pot never used is deleted after a confirmation', (tester) async {
    final id = (await tester.runAsync(() => setup.addFund('Spare', FundKind.savings)))!;
    await open(tester, id);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete Spare?'), findsOneWidget);
    await tapAndWait(tester, find.widgetWithText(FilledButton, 'Delete'));
    expect((await tester.runAsync(load))!.funds[id], isNull);
    expect(find.text('open'), findsOneWidget, reason: 'back from the deleted pot');
  });

  test('what keeps a pot: a section, the plan, its history', () async {
    final id = await setup.addFund('Spare', FundKind.goal);
    expect((await load()).fundUse(id), isNull);

    final misc = (await load()).categories.values.firstWhere((c) => c.parentId == null).id;
    await setup.updateCategory(misc, savingsFundId: Value(id));
    expect((await load()).fundUse(id), FundUse.section);
    expect(await setup.deleteFund(id), isFalse);
    await setup.updateCategory(misc, savingsFundId: const Value(null));

    final repo = LedgerRepository(db);
    await repo.setSetting(
      AllocationPlan.settingKey,
      AllocationPlan(
        items: [AllocationItem(fundId: id, amount: taka(100))],
      ).encode(),
    );
    expect((await load()).fundUse(id), FundUse.plan);
    expect(await setup.deleteFund(id), isFalse);
    await repo.deleteSetting(AllocationPlan.settingKey);

    expect(await setup.deleteFund((await load()).spendingFund.id), isFalse);
    expect(await setup.deleteFund(id), isTrue);
  });
}
