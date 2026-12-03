import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_fin_tracker/core/money.dart';
import 'package:my_fin_tracker/data/database.dart';
import 'package:my_fin_tracker/data/ledger_repository.dart';
import 'package:my_fin_tracker/data/sample_data.dart';
import 'package:my_fin_tracker/ledger/enums.dart';
import 'package:my_fin_tracker/ledger/income.dart';
import 'package:my_fin_tracker/ledger/ledger.dart';
import 'package:my_fin_tracker/ledger/tax.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late LedgerRepository repo;
  late Ledger ledger;
  final today = DateTime(2026, 10, 8);

  Future<void> reload() async => ledger = await Ledger.load(db);
  int account(String name) => ledger.accounts.values.firstWhere((a) => a.name == name).id;
  int category(String name) => ledger.categories.values.firstWhere((c) => c.name == name).id;

  setUp(() async {
    db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
    repo = LedgerRepository(db);
    await loadSampleData(db);
    await reload();
    final bank = (account: account('Bank'), fund: ledger.spendingFund.id);
    // Last income year (July 2025 – June 2026), and one entry before it.
    await repo.income(DateTime(2025, 9, 20), taka(80000), categoryId: category('Salary'), to: bank);
    await repo.income(DateTime(2025, 10, 5), taka(10000), categoryId: category('Bonus'), to: bank);
    await repo.income(DateTime(2025, 11, 1), taka(80000), categoryId: category('Salary'), to: bank);
    await repo.income(DateTime(2025, 6, 30), taka(5000), categoryId: category('Bonus'), to: bank);
    await reload();
  });
  tearDown(() => db.close());

  Poisha incomeBetween(DateTime from, DateTime to) => ledger.entries
      .where((e) => e.type == EntryType.income && !e.date.isBefore(from) && !e.date.isAfter(to))
      .fold(0, (t, e) => t + e.amount);

  test('this income year so far, against last year at the same day', () {
    final r = IncomeReport.of(ledger, IncomeYear.of(today), today);
    expect(r.year.label, '2026-27');
    expect(r.monthsSoFar, 4, reason: 'July to October');
    expect(r.total, incomeBetween(DateTime(2026, 7), today));
    expect(r.total, greaterThan(0));
    expect(r.months.fold<Poisha>(0, (t, m) => t + m), r.total);
    expect(r.lastYearSoFar, taka(90000), reason: 'to 8 October 2025');
    expect(r.lastYearTotal, taka(170000), reason: 'June 2025 belongs to the year before');
    expect(r.lastYearMonths[2], taka(80000), reason: 'September');
    expect(r.lastYearMonths[4], taka(80000), reason: 'November');
    final salary = r.byType.firstWhere((l) => l.name == 'Salary');
    expect(salary.lastYearSoFar, taka(80000));
    expect(salary.lastYear, taka(160000));
    expect(r.changeShare, closeTo((r.total - taka(90000)) / taka(90000), 1e-9));
    expect(r.entries.first.date.isAfter(r.entries.last.date) || r.entries.length == 1, isTrue);
    expect(r.entries.every((e) => e.type == EntryType.income), isTrue);
  });

  test('a past year counts to its last day', () {
    final r = IncomeReport.of(ledger, IncomeYear(2025), today);
    expect(r.asOf, DateTime(2026, 6, 30));
    expect(r.monthsSoFar, 12);
    expect(r.total, taka(170000));
    expect(r.lastYearTotal, taka(5000));
  });

  test('refunds are money in, kept apart from income', () async {
    final expense = ledger.entries.firstWhere((e) => e.type == EntryType.expense && e.amount > 0);
    await repo.refund(expense, taka(500), DateTime(2026, 10, 7), (
      account: account('Bank'),
      fund: ledger.spendingFund.id,
    ));
    await reload();
    final r = IncomeReport.of(ledger, IncomeYear.of(today), today);
    expect(r.other.single.name, 'Refunds');
    expect(r.otherTotal, taka(500));
    expect(r.total, incomeBetween(DateTime(2026, 7), today), reason: 'not counted as income');
  });
}
