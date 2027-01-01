import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_fin_tracker/core/money.dart';
import 'package:my_fin_tracker/core/period.dart';
import 'package:my_fin_tracker/data/database.dart';
import 'package:my_fin_tracker/data/ledger_repository.dart';
import 'package:my_fin_tracker/data/sample_data.dart';
import 'package:my_fin_tracker/ledger/enums.dart';
import 'package:my_fin_tracker/ledger/free_to_spend.dart';
import 'package:my_fin_tracker/ledger/ledger.dart';

/// A finished month stays the running one until it is closed: the new
/// month's money and budgets wait for that.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late LedgerRepository repo;
  late Ledger ledger;
  const oct = Period(2026, 10);
  const nov = Period(2026, 11);
  final firstNov = DateTime(2026, 11, 1);

  Future<void> reload() async => ledger = await Ledger.load(db);
  int account(String n) => ledger.accounts.values.firstWhere((a) => a.name == n).id;

  setUp(() async {
    db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
    repo = LedgerRepository(db);
    await loadSampleData(db);
    await reload();
    await repo.incomeForNextMonth(
      DateTime(2026, 10, 26),
      taka(60000),
      categoryId: ledger.categories.values.firstWhere((c) => c.name == 'Salary').id,
      account: account('Bank'),
      setAsideOnRelease: false,
    );
    await reload();
  });
  tearDown(() => db.close());

  test('October runs until it is closed, then November begins', () async {
    expect(ledger.openMonth(DateTime(2026, 10, 31)), oct);
    expect(ledger.bookDay(DateTime(2026, 10, 30)), DateTime(2026, 10, 30));
    expect(ledger.openMonth(firstNov), oct);
    expect(ledger.bookDay(firstNov), DateTime(2026, 10, 31));
    expect(ledger.releaseDue(ledger.bookDay(firstNov)), isEmpty, reason: 'held until closed');

    await repo.closeMonth(oct);
    await reload();
    expect(ledger.openMonth(firstNov), nov);
    // Closed a few days late: still dated the 1st.
    final result = await repo.releaseHeldIncome(ledger.bookDay(DateTime(2026, 11, 4)));
    expect(result.released, taka(60000));
    await reload();
    expect(ledger.entries.firstWhere((e) => e.type == EntryType.release).date, firstNov);
    expect(ledger.summary(nov).leftToSpend, taka(24420 + 60000));
  });

  test('left to spend stays October\'s, with no days left', () {
    final f = FreeToSpend.of(ledger, firstNov);
    expect(f.summary.period, oct);
    expect(f.leftToSpend, taka(24420));
    expect(f.daysLeft, 0);
    expect(f.perDay, isNull);
  });

  test('two months not closed: one at a time, oldest first', () async {
    final day = DateTime(2026, 12, 2);
    expect(ledger.openMonth(day), oct);
    await repo.closeMonth(oct);
    await reload();
    expect(ledger.openMonth(day), nov);
    await repo.releaseHeldIncome(ledger.bookDay(day));
    await reload();
    expect(ledger.summary(nov).released, taka(60000), reason: 'goes into November');
  });

  test('income an older version already released shows as held until closed', () async {
    await repo.releaseHeldIncome(firstNov);
    await reload();
    expect(ledger.heldForNextMonth, 0);

    final shown = ledger.untilClosed(firstNov);
    expect(shown.heldForNextMonth, taka(60000));
    expect(shown.fundBalance(shown.spendingFund.id), taka(24420));
    expect(shown.isBalanced, isTrue);

    await repo.closeMonth(oct);
    await reload();
    expect(identical(ledger.untilClosed(firstNov), ledger), isTrue);
    expect(ledger.releaseDue(firstNov), isEmpty, reason: 'never released twice');
    expect(ledger.summary(nov).leftToSpend, taka(24420 + 60000));
  });
}
