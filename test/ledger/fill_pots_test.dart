import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_fin_tracker/core/money.dart';
import 'package:my_fin_tracker/core/period.dart';
import 'package:my_fin_tracker/data/database.dart';
import 'package:my_fin_tracker/data/ledger_repository.dart';
import 'package:my_fin_tracker/data/sample_data.dart';
import 'package:my_fin_tracker/ledger/allocation.dart';
import 'package:my_fin_tracker/ledger/enums.dart';
import 'package:my_fin_tracker/ledger/ledger.dart';
import 'package:my_fin_tracker/ledger/reminders.dart';

/// A salary parked for next month with "Split as planned, now" off: the
/// pots fill on the 1st (by itself), or Home asks to fill them; and
/// what was spent in a month, by pot.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late LedgerRepository repo;
  late Ledger ledger;
  const nov = Period(2026, 11);
  final arrived = DateTime(2026, 10, 27);
  final first = DateTime(2026, 11, 1);

  Future<void> reload() async => ledger = await Ledger.load(db);
  int category(String n) => ledger.categories.values.firstWhere((c) => c.name == n).id;
  int fund(String n) => ledger.funds.values.firstWhere((f) => f.name == n).id;
  int account(String n) => ledger.accounts.values.firstWhere((a) => a.name == n).id;
  late AllocationPlan plan;

  Future<void> salary({AllocationPlan? split, bool fillOnFirst = false}) => repo.receiveIncome(
    arrived,
    taka(90000),
    categoryId: category('Salary'),
    account: account('Bank'),
    to: IncomeTo.nextMonth,
    split: split,
    fillOnFirst: fillOnFirst,
  );

  Future<void> bonus() => repo.receiveIncome(
    arrived,
    taka(8000),
    categoryId: category('Bonus'),
    account: account('Bank'),
    to: IncomeTo.nextMonth,
  );

  setUp(() async {
    db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
    repo = LedgerRepository(db);
    await loadSampleData(db);
    await reload();
    plan = AllocationPlan(
      categoryId: category('Salary'),
      incomes: [
        IncomeSource(
          categoryId: category('Salary'),
          amount: taka(90000),
          day: 26,
          accountId: account('Bank'),
          forNextMonth: true,
        ),
      ],
      items: [
        AllocationItem(fundId: fund('Monthly Savings'), amount: taka(20000)),
        AllocationItem(fundId: fund('New Laptop'), amount: taka(8000)),
      ],
      expenseTarget: taka(62000),
    );
    await repo.setSetting(AllocationPlan.settingKey, plan.encode());
    await reload();
  });
  tearDown(() => db.close());

  test('fill on the 1st: nothing before, pots filled on the 1st, rest released', () async {
    final savings = ledger.fundBalance(fund('Monthly Savings'));
    final spending = ledger.fundBalance(ledger.spendingFund.id);
    await salary(fillOnFirst: true);
    // A bonus parked after it does not cancel the salary's choice.
    await bonus();
    await reload();
    expect(ledger.splitOnRelease(nov), splitOnFirst);
    expect(ledger.heldForNextMonth, taka(98000));

    // Still October: not yet, and Home does not ask.
    expect(LedgerRepository.splitDue(ledger, nov.previous, DateTime(2026, 10, 31)), isFalse);
    expect(await repo.splitHeldSalary(DateTime(2026, 10, 31)), isNull);
    await reload();
    expect(ledger.fundBalance(fund('Monthly Savings')), savings);

    // The 1st: what the app does on start.
    expect(LedgerRepository.splitDue(ledger, nov.previous, first), isTrue);
    final split = await repo.splitHeldSalary(first);
    await repo.releaseHeldIncome(first);
    await reload();
    expect(split, (setAside: taka(28000), unplanned: 0));
    expect(ledger.fundBalance(fund('Monthly Savings')), savings + taka(20000));
    expect(ledger.heldForNextMonth, 0);
    expect(ledger.fundBalance(ledger.spendingFund.id), spending + taka(70000));
    final moves = ledger.entries.where((e) => e.note == salaryPlanNote);
    expect(moves.map((e) => e.date).toSet(), {first});
    expect(ledger.potsToFill(DateTime(2026, 11, 2)), isNull);
    // Only once.
    expect(await repo.splitHeldSalary(DateTime(2026, 11, 3)), isNull);
  });

  test('split switched off and not on the 1st: pots left alone, Home does not ask', () async {
    await salary();
    await reload();
    expect(ledger.splitOnRelease(nov), splitDone);
    expect(await repo.splitHeldSalary(first), isNull);
    await repo.releaseHeldIncome(first);
    await reload();
    expect(ledger.potsToFill(DateTime(2026, 11, 2)), isNull);
  });

  test('split now: Home does not ask', () async {
    await salary(split: plan);
    await repo.releaseHeldIncome(first);
    await reload();
    expect(ledger.potsToFill(DateTime(2026, 11, 2)), isNull);
  });

  test('a parked salary never split (old data): Home asks, fills from This month', () async {
    // What 1.9.1 saved with the switch off: split marked done, nothing filled.
    await salary();
    await repo.deleteSetting(potsFilledKey(nov));
    await repo.releaseHeldIncome(first);
    await reload();
    final today = DateTime(2026, 11, 1, 9);
    final fill = ledger.potsToFill(today)!;
    expect(fill.plan.total, taka(28000));
    expect(fill.from, (account: account('Bank'), fund: ledger.spendingFund.id));
    Iterable<Reminder> asks() =>
        remindersFor(ledger, today).where((r) => r.kind == ReminderKind.fillPots);
    expect(asks(), isEmpty, reason: 'October is not closed yet');
    await repo.closeMonth(const Period(2026, 10));
    await reload();
    expect(asks(), hasLength(1));

    final savings = ledger.fundBalance(fund('Monthly Savings'));
    final spending = ledger.fundBalance(ledger.spendingFund.id);
    await repo.fillPots(nov, fill.plan, today, fill.from);
    await reload();
    expect(ledger.fundBalance(fund('Monthly Savings')), savings + taka(20000));
    expect(ledger.fundBalance(ledger.spendingFund.id), spending - taka(28000));
    expect(ledger.potsToFill(today), isNull);
  });

  test('Not this month stops asking', () async {
    await salary();
    await repo.deleteSetting(potsFilledKey(nov));
    await reload();
    expect(ledger.potsToFill(first), isNotNull);
    await repo.skipFillPots(nov);
    await reload();
    expect(ledger.potsToFill(first), isNull);
  });

  test('spent by pot: This month and pots used directly, refunds counted', () async {
    const oct = Period(2026, 10);
    final before = ledger.spentByFund(oct);
    final cycle = fund('New Laptop');
    final bank = account('Bank');
    await repo.usePot(DateTime(2026, 10, 7), taka(500), (account: bank, fund: cycle), 'Cable');
    final id = await repo.expense(
      DateTime(2026, 10, 7),
      taka(1200),
      categoryId: category('Ration'),
      from: (account: bank, fund: ledger.spendingFund.id),
    );
    await reload();
    final e = ledger.entries.firstWhere((e) => e.id == id);
    await repo.refund(e, taka(200), DateTime(2026, 10, 8), (
      account: bank,
      fund: ledger.spendingFund.id,
    ));
    await reload();
    final after = ledger.spentByFund(oct);
    expect(after[cycle], (before[cycle] ?? 0) + taka(500));
    expect(after[ledger.spendingFund.id], (before[ledger.spendingFund.id] ?? 0) + taka(1000));
    // October's spending total matches the expense entries.
    expect(after.values.fold<int>(0, (t, v) => t + v), ledger.summary(oct).expenses);
  });
}
