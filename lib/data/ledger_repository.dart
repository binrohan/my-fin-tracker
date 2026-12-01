import 'package:drift/drift.dart';

import '../core/money.dart';
import '../core/period.dart';
import '../ledger/allocation.dart';
import '../ledger/enums.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger.dart' as ledger_split show splitDone, splitOnFirst, splitOnReleaseKey;
import 'database.dart';

/// One side of a posting: an (account, fund) pair.
typedef Pot = ({int account, int fund});

/// Writes user actions as an entry plus balanced postings. Every write runs
/// in a transaction, so an entry never exists without its postings.
class LedgerRepository {
  LedgerRepository(this.db);

  final AppDatabase db;

  Future<int> _write({
    required DateTime date,
    required EntryType type,
    required Poisha amount,
    required List<(Pot, Poisha)> postings,
    int? categoryId,
    int? loanId,
    int? trackerId,
    String note = '',
    bool? budgetSave,
    bool? paidToPot,
  }) {
    assert(
      amount >= 0 || type == EntryType.expense,
      'Entry amounts are positive (a refund is the one negative expense)',
    );
    return db.transaction(() async {
      final entryId = await db
          .into(db.entries)
          .insert(
            EntriesCompanion.insert(
              date: dateOnly(date),
              type: type,
              amount: amount,
              categoryId: Value(categoryId),
              loanId: Value(loanId),
              trackerId: Value(trackerId),
              note: Value(note),
              budgetSave: Value(budgetSave),
              paidToPot: Value(paidToPot),
            ),
          );
      for (final (pot, value) in postings) {
        await db
            .into(db.postings)
            .insert(
              PostingsCompanion.insert(
                entryId: entryId,
                accountId: pot.account,
                fundId: pot.fund,
                amount: value,
              ),
            );
      }
      return entryId;
    });
  }

  /// A starting balance when you begin using the app. Negative amounts are
  /// allowed (an overdrawn account).
  Future<int> openingBalance(
    DateTime date,
    Pot pot,
    Poisha amount, {
    String note = 'Opening balance',
  }) => _write(
    date: date,
    type: EntryType.opening,
    amount: amount.abs(),
    postings: [(pot, amount)],
    note: note,
  );

  Future<int> income(
    DateTime date,
    Poisha amount, {
    required int categoryId,
    required Pot to,
    String note = '',
    int? trackerId,
  }) => _write(
    date: date,
    type: EntryType.income,
    amount: amount,
    categoryId: categoryId,
    trackerId: trackerId,
    postings: [(to, amount)],
    note: note,
  );

  Future<int> expense(
    DateTime date,
    Poisha amount, {
    required int categoryId,
    required Pot from,
    String note = '',
    int? trackerId,
  }) => _write(
    date: date,
    type: EntryType.expense,
    amount: amount,
    categoryId: categoryId,
    trackerId: trackerId,
    postings: [(from, -amount)],
    note: note,
  );

  /// Set aside to savings, withdraw cash, pay a DPS instalment: anything that
  /// changes where money is or what it is for without leaving your hands.
  Future<int> move(
    DateTime date,
    Poisha amount, {
    required Pot from,
    required Pot to,
    String note = '',
  }) => _write(
    date: date,
    type: EntryType.move,
    amount: amount,
    postings: [(from, -amount), (to, amount)],
    note: note,
  );

  /// A correction: matching your bank app's balance, or updating an
  /// investment's current value.
  Future<int> adjust(DateTime date, Pot pot, Poisha delta, {String note = ''}) => _write(
    date: date,
    type: EntryType.adjust,
    amount: delta.abs(),
    postings: [(pot, delta)],
    note: note,
  );

  // ---------------------------------------------------------------- loans

  static Poisha chargeFor(Poisha principal, int rateBp) => (principal * rateBp / 10000).round();

  Future<int> _insertLoan({
    required LoanKind kind,
    required int fundId,
    required Poisha principal,
    required int chargeRateBp,
    required DateTime date,
    int? personAccountId,
    DateTime? dueDate,
    Poisha openingRepaid = 0,
    String note = '',
  }) => db
      .into(db.loans)
      .insert(
        LoansCompanion.insert(
          kind: kind,
          personAccountId: Value(personAccountId),
          fundId: fundId,
          principal: principal,
          chargeRateBp: Value(chargeRateBp),
          charge: Value(chargeFor(principal, chargeRateBp)),
          openingRepaid: Value(openingRepaid),
          date: dateOnly(date),
          dueDate: Value(dueDate == null ? null : dateOnly(dueDate)),
          note: Value(note),
        ),
      );

  /// Borrow from Monthly Savings or a goal. The money moves to [intoFund] in
  /// the same account; the charge is added to what you owe the source fund.
  Future<int> borrowFromFund(
    DateTime date,
    Poisha amount, {
    required int sourceFund,
    required int intoFund,
    required int account,
    int chargeRateBp = 500,
    String note = '',
  }) => db.transaction(() async {
    final loanId = await _insertLoan(
      kind: LoanKind.ownSavings,
      fundId: sourceFund,
      principal: amount,
      chargeRateBp: chargeRateBp,
      date: date,
      note: note,
    );
    await _write(
      date: date,
      type: EntryType.borrow,
      amount: amount,
      loanId: loanId,
      postings: [
        ((account: account, fund: sourceFund), -amount),
        ((account: account, fund: intoFund), amount),
      ],
      note: note,
    );
    return loanId;
  });

  /// Pay back an own-savings loan. The money returns to the fund it was
  /// borrowed from.
  Future<int> repayOwnLoan(
    int loanId,
    DateTime date,
    Poisha amount, {
    required Pot from,
    int? toAccount,
    int? budgetCategoryId,
    String note = '',
  }) async {
    final loan = await _loan(loanId);
    assert(loan.kind == LoanKind.ownSavings);
    return _write(
      date: date,
      type: EntryType.repay,
      amount: amount,
      loanId: loanId,
      categoryId: budgetCategoryId,
      postings: [
        (from, -amount),
        ((account: toAccount ?? from.account, fund: loan.fundId), amount),
      ],
      note: note,
    );
  }

  /// Lend to a person. The money keeps its fund while the person holds it,
  /// so it goes back to the same fund when they pay you.
  Future<int> lendToPerson(
    DateTime date,
    Poisha amount, {
    required int person,
    required Pot from,
    int chargeRateBp = 0,
    DateTime? dueDate,
    String note = '',
  }) => db.transaction(() async {
    final loanId = await _insertLoan(
      kind: LoanKind.lent,
      personAccountId: person,
      fundId: from.fund,
      principal: amount,
      chargeRateBp: chargeRateBp,
      date: date,
      dueDate: dueDate,
      note: note,
    );
    await _write(
      date: date,
      type: EntryType.lend,
      amount: amount,
      loanId: loanId,
      postings: [(from, -amount), ((account: person, fund: from.fund), amount)],
      note: note,
    );
    await _personCharge(loanId, date, person, from.fund, chargeFor(amount, chargeRateBp));
    return loanId;
  });

  Future<int> collectFromPerson(
    int loanId,
    DateTime date,
    Poisha amount, {
    required int toAccount,
    String note = '',
  }) async {
    final loan = await _loan(loanId);
    assert(loan.kind == LoanKind.lent);
    return _write(
      date: date,
      type: EntryType.collect,
      amount: amount,
      loanId: loanId,
      postings: [
        ((account: loan.personAccountId!, fund: loan.fundId), -amount),
        ((account: toAccount, fund: loan.fundId), amount),
      ],
      note: note,
    );
  }

  Future<int> borrowFromPerson(
    DateTime date,
    Poisha amount, {
    required int person,
    required Pot to,
    int chargeRateBp = 0,
    DateTime? dueDate,
    String note = '',
  }) => db.transaction(() async {
    final loanId = await _insertLoan(
      kind: LoanKind.borrowed,
      personAccountId: person,
      fundId: to.fund,
      principal: amount,
      chargeRateBp: chargeRateBp,
      date: date,
      dueDate: dueDate,
      note: note,
    );
    await _write(
      date: date,
      type: EntryType.borrow,
      amount: amount,
      loanId: loanId,
      postings: [(to, amount), ((account: person, fund: to.fund), -amount)],
      note: note,
    );
    await _personCharge(loanId, date, person, to.fund, -chargeFor(amount, chargeRateBp));
    return loanId;
  });

  Future<int> repayPerson(
    int loanId,
    DateTime date,
    Poisha amount, {
    required int fromAccount,
    int? budgetCategoryId,
    String note = '',
  }) async {
    final loan = await _loan(loanId);
    assert(loan.kind == LoanKind.borrowed);
    return _write(
      date: date,
      type: EntryType.repay,
      amount: amount,
      loanId: loanId,
      categoryId: budgetCategoryId,
      postings: [
        ((account: fromAccount, fund: loan.fundId), -amount),
        ((account: loan.personAccountId!, fund: loan.fundId), amount),
      ],
      note: note,
    );
  }

  /// The charge on a loan with a person changes what they owe you (or what
  /// you owe them), so it is posted on the person's account.
  Future<void> _personCharge(int loanId, DateTime date, int person, int fund, Poisha signed) async {
    if (signed == 0) return;
    await _write(
      date: date,
      type: EntryType.charge,
      amount: signed.abs(),
      loanId: loanId,
      postings: [((account: person, fund: fund), signed)],
      note: 'Loan charge',
    );
  }

  /// A loan that already exists when you start using the app. Only the
  /// amount still open is posted.
  Future<int> openExistingLoan({
    required LoanKind kind,
    required int fundId,
    required Poisha principal,
    required DateTime date,
    required DateTime openingDate,
    int? person,
    Poisha alreadyRepaid = 0,
    int chargeRateBp = 0,
    DateTime? dueDate,
    String note = '',
  }) => db.transaction(() async {
    assert(kind == LoanKind.ownSavings || person != null);
    final loanId = await _insertLoan(
      kind: kind,
      personAccountId: person,
      fundId: fundId,
      principal: principal,
      chargeRateBp: chargeRateBp,
      date: date,
      dueDate: dueDate,
      openingRepaid: alreadyRepaid,
      note: note,
    );
    final open = principal + chargeFor(principal, chargeRateBp) - alreadyRepaid;
    if (kind != LoanKind.ownSavings && open != 0) {
      await _write(
        date: openingDate,
        type: EntryType.opening,
        amount: open,
        loanId: loanId,
        postings: [((account: person!, fund: fundId), kind == LoanKind.lent ? open : -open)],
        note: 'Open loan when starting',
      );
    }
    return loanId;
  });

  Future<Loan> _loan(int id) => (db.select(db.loans)..where((l) => l.id.equals(id))).getSingle();

  // -------------------------------------------------------------- budgets

  Future<void> setBudget(Period period, int categoryId, Poisha amount) => db
      .into(db.budgets)
      .insert(
        BudgetsCompanion.insert(
          year: period.year,
          month: period.month,
          categoryId: categoryId,
          amount: amount,
        ),
        onConflict: DoUpdate(
          (_) => BudgetsCompanion(amount: Value(amount)),
          target: [db.budgets.year, db.budgets.month, db.budgets.categoryId],
        ),
      );

  Future<void> deleteEntry(int entryId) =>
      (db.delete(db.entries)..where((e) => e.id.equals(entryId))).go();

  /// Edits an entry by replacing it in one transaction: the old version is
  /// removed only if the new one is written. A receipt photo stays with it.
  Future<int> replaceEntry(int oldEntryId, Future<int> Function() writeNew) =>
      db.transaction(() async {
        final old = await (db.select(
          db.entries,
        )..where((e) => e.id.equals(oldEntryId))).getSingleOrNull();
        await deleteEntry(oldEntryId);
        final id = await writeNew();
        if (old?.receipt != null) await setReceipt(id, old!.receipt);
        return id;
      });

  /// Attaches a receipt photo (a file name from ReceiptStore), or removes
  /// it with null.
  Future<void> setReceipt(int entryId, String? name) => (db.update(
    db.entries,
  )..where((e) => e.id.equals(entryId))).write(EntriesCompanion(receipt: Value(name)));

  // ------------------------------------------------------- monthly tasks

  /// Sets money aside as the plan says, taking it from where the salary
  /// arrived.
  Future<void> applyAllocation(AllocationPlan plan, DateTime date, Pot from) =>
      db.transaction(() async {
        for (final item in plan.items) {
          await move(
            date,
            item.amount,
            from: from,
            to: (account: item.accountId ?? from.account, fund: item.fundId),
            note: salaryPlanNote,
          );
        }
      });

  /// Pays several fixed bills at once.
  Future<void> payBills(List<({int categoryId, Poisha amount})> bills, DateTime date, Pot from) =>
      db.transaction(() async {
        for (final bill in bills) {
          await expense(date, bill.amount, categoryId: bill.categoryId, from: from);
        }
      });

  /// Records the difference between the app's balance and the real one
  /// (your bank app, or the counted cash) as an adjustment.
  Future<int?> matchBalance({
    required DateTime date,
    required Pot pot,
    required Poisha appBalance,
    required Poisha realBalance,
    String? note,
  }) async {
    final delta = realBalance - appBalance;
    if (delta == 0) return null;
    // More than the app knew of, in This month: no budget or pot is
    // waiting for it, so it floats. Less comes out of This month.
    final spending = await (db.select(
      db.funds,
    )..where((f) => f.kind.equalsValue(FundKind.spending))).getSingleOrNull();
    final to = delta > 0 && pot.fund == spending?.id
        ? (account: pot.account, fund: await unplannedFund())
        : pot;
    return adjust(
      date,
      to,
      delta,
      note: note ?? 'Matched to real balance (${formatTaka(delta, showPlus: true)})',
    );
  }

  /// Closes a month. The leftover in Spending can be split: each of
  /// [leftoverTo] moves that much to a pot or goal (with [sweepTo], all of
  /// it goes to one fund); the rest is carried forward. Money is taken
  /// from [leftovers], the Spending money per account in the order given,
  /// and stays in its account; only its purpose changes.
  Future<void> closeMonth(
    Period period, {
    int? spendingFund,
    int? sweepTo,
    List<({int fund, Poisha amount})> leftoverTo = const [],
    List<({int account, Poisha amount})> leftovers = const [],
    Poisha? confirmedBank,
  }) => db.transaction(() async {
    final lastDay = period.end.subtract(const Duration(days: 1));
    final available = [
      for (final l in leftovers)
        if (l.amount > 0) l,
    ];
    final total = available.fold<Poisha>(0, (t, l) => t + l.amount);
    final targets = [
      ...leftoverTo.where((t) => t.amount > 0),
      if (sweepTo != null) (fund: sweepTo, amount: total),
    ];
    if (spendingFund != null && targets.isNotEmpty) {
      final left = {for (final l in available) l.account: l.amount};
      for (final target in targets) {
        var need = target.amount;
        for (final l in available) {
          if (need <= 0) break;
          final take = need < left[l.account]! ? need : left[l.account]!;
          if (take <= 0) continue;
          await move(
            lastDay,
            take,
            from: (account: l.account, fund: spendingFund),
            to: (account: l.account, fund: target.fund),
            note: 'Leftover from ${period.label}',
          );
          left[l.account] = left[l.account]! - take;
          need -= take;
        }
      }
    }
    await db
        .into(db.monthCloses)
        .insertOnConflictUpdate(
          MonthClosesCompanion.insert(
            year: period.year,
            month: period.month,
            closedAt: DateTime.now(),
            confirmedBank: Value(confirmedBank),
          ),
        );
  });

  /// Saves the unused budget of linked categories to their pots, dated the
  /// month's last day. Each move is marked with its category, so the same
  /// budget is never saved twice.
  Future<void> moveUnusedBudgets(Period period, int spendingFund, List<UnusedBudgetMove> moves) =>
      db.transaction(() async {
        final lastDay = period.end.subtract(const Duration(days: 1));
        for (final m in moves) {
          for (final part in m.parts) {
            await _write(
              date: lastDay,
              type: EntryType.move,
              amount: part.amount,
              categoryId: m.category.id,
              postings: [
                ((account: part.account, fund: spendingFund), -part.amount),
                ((account: part.account, fund: m.fund.id), part.amount),
              ],
              note: 'Unused ${m.category.name} budget, ${period.label}',
            );
          }
        }
      });

  /// Spends pot money directly: it comes off the pot and the account, and no
  /// monthly section or budget is touched.
  Future<int> usePot(DateTime date, Poisha amount, Pot from, String note) => _write(
    date: date,
    type: EntryType.expense,
    amount: amount,
    postings: [(from, -amount)],
    note: note,
  );

  /// Moves pot money into a section for month of [date]: the section's budget
  /// grows by the amount, and the money joins this month's.
  Future<int> moveToSection(
    DateTime date,
    Poisha amount, {
    required Pot from,
    required int categoryId,
    required int spendingFund,
  }) => _write(
    date: date,
    type: EntryType.move,
    amount: amount,
    categoryId: categoryId,
    budgetSave: true,
    postings: [(from, -amount), ((account: from.account, fund: spendingFund), amount)],
    note: 'From pot to budget',
  );

  /// Money back for an expense (a cancelled ticket): a negative expense in
  /// the same category and tracker, dated when the money came back, into
  /// [to]. It lowers what the category and tracker spent in that month.
  Future<int> refund(Entry expense, Poisha amount, DateTime date, Pot to) => _write(
    date: date,
    type: EntryType.expense,
    amount: -amount,
    categoryId: expense.categoryId,
    trackerId: expense.trackerId,
    postings: [(to, amount)],
    note:
        'Refund: ${expense.note.isEmpty ? 'expense of ${dateOnly(expense.date).day}/${expense.date.month}' : expense.note}',
  );

  /// Saves [amount] of a category's budget to a pot now, during the month:
  /// this month's budget for it drops by that much and the money moves from
  /// Spending to [fundId], staying in [account]. Delete the entry to undo.
  Future<int> saveBudgetToPot({
    required int categoryId,
    required String categoryName,
    required int account,
    required int spendingFund,
    required int fundId,
    required Poisha amount,
    required DateTime date,
  }) => _write(
    date: date,
    type: EntryType.move,
    amount: amount,
    categoryId: categoryId,
    budgetSave: true,
    postings: [
      ((account: account, fund: spendingFund), -amount),
      ((account: account, fund: fundId), amount),
    ],
    note: 'Saved from $categoryName budget',
  );

  /// Pays [amount] of a bill into a pot: the money leaves this month's
  /// money in [fromAccount] and lands in [fundId] in [toAccount] (the bank's
  /// money put aside as cash, say). It counts as spent in [categoryId], so
  /// the bill is paid; spend it later from the pot with no budget effect.
  /// Delete the entry to undo.
  Future<int> payIntoPot({
    required int categoryId,
    required String categoryName,
    required int fromAccount,
    required int spendingFund,
    required int toAccount,
    required int fundId,
    required Poisha amount,
    required DateTime date,
  }) => _write(
    date: date,
    type: EntryType.move,
    amount: amount,
    categoryId: categoryId,
    paidToPot: true,
    postings: [
      ((account: fromAccount, fund: spendingFund), -amount),
      ((account: toAccount, fund: fundId), amount),
    ],
    note: '$categoryName paid into the pot',
  );

  // -------------------------------------------------- income for next month

  /// The pot that holds income received for next month, created on first
  /// use.
  Future<int> nextMonthFund() async {
    final existing = await (db.select(
      db.funds,
    )..where((f) => f.kind.equalsValue(FundKind.nextMonth))).getSingleOrNull();
    if (existing != null) return existing.id;
    return db
        .into(db.funds)
        .insert(
          FundsCompanion.insert(
            name: 'For next month',
            kind: FundKind.nextMonth,
            sortOrder: const Value(-1),
          ),
        );
  }

  static String splitOnReleaseKey(Period month) => ledger_split.splitOnReleaseKey(month);

  /// The "Floating" pot: money nothing is planned for yet, not tied to a
  /// month. Created on first use.
  Future<int> unplannedFund() async {
    final existing = await (db.select(
      db.funds,
    )..where((f) => f.kind.equalsValue(FundKind.unplanned))).getSingleOrNull();
    if (existing != null) return existing.id;
    return db
        .into(db.funds)
        .insert(FundsCompanion.insert(name: 'Floating', kind: FundKind.unplanned));
  }

  /// Records an income and puts it where it belongs, all at once:
  /// - with [split] (the Monthly plan, for the main income), the plan's pots
  ///   are filled first; then the plan's spending part goes to [to]; what
  ///   is left goes to Unplanned;
  /// - without, the whole amount goes to [to].
  /// [to] is Spending (spend now), the next-month pot (parked for next
  /// month), Unplanned, or a savings pot or goal ([potFund]).
  /// A main income parked without [split] fills the pots on the 1st when
  /// [fillOnFirst]; otherwise its pots are left alone.
  Future<int> receiveIncome(
    DateTime date,
    Poisha amount, {
    required int categoryId,
    required int account,
    required IncomeTo to,
    int? potFund,
    AllocationPlan? split,
    bool fillOnFirst = false,
    String note = '',
  }) => db.transaction(() async {
    final ledger = await Ledger.load(db);
    final main = categoryId == ledger.latestPlan.categoryId && !ledger.latestPlan.isEmpty;
    final target = switch (to) {
      IncomeTo.spending => ledger.spendingFund.id,
      IncomeTo.nextMonth => await nextMonthFund(),
      IncomeTo.unplanned => await unplannedFund(),
      IncomeTo.pot => potFund!,
    };
    final id = await income(
      date,
      amount,
      categoryId: categoryId,
      to: (account: account, fund: target),
      note: note,
    );
    if (split != null && !split.isEmpty) {
      await _splitAsPlanned(date, amount, split, (account: account, fund: target));
    }
    // The main income parked: split now, on the 1st, or not at all. Other
    // incomes leave the main income's choice alone.
    if (to == IncomeTo.nextMonth && main) {
      final next = Period.of(date).next;
      final later = split == null && fillOnFirst;
      await setSetting(splitOnReleaseKey(next), later ? ledger_split.splitOnFirst : splitDone);
      if (split == null && !fillOnFirst) await setSetting(potsFilledKey(next), 'skipped');
    }
    return id;
  });

  /// From [amount] sitting in [from]: fills the plan's pots, keeps the
  /// plan's spending part where it is, and moves the rest to Unplanned.
  /// Returns what went to pots and to Unplanned.
  Future<({Poisha setAside, Poisha unplanned})> _splitAsPlanned(
    DateTime date,
    Poisha amount,
    AllocationPlan plan,
    Pot from,
  ) async {
    var left = amount;
    var setAside = 0;
    for (final item in plan.items) {
      final part = item.amount < left ? item.amount : left;
      if (part <= 0) break;
      await move(
        date,
        part,
        from: from,
        to: (account: item.accountId ?? from.account, fund: item.fundId),
        note: salaryPlanNote,
      );
      left -= part;
      setAside += part;
    }
    final target = plan.expenseTarget;
    final extra = target == null ? 0 : left - target;
    if (extra > 0) {
      await move(
        date,
        extra,
        from: from,
        to: (account: from.account, fund: await unplannedFund()),
        note: 'Left after the plan',
      );
    }
    return (setAside: setAside, unplanned: extra > 0 ? extra : 0);
  }

  /// Marks that a month's parked income needs no split on release.
  static const splitDone = ledger_split.splitDone;

  /// Catch-up for a salary recorded under the old rules (held whole for
  /// next month, its split left for the 1st, or switched off by recording
  /// another income after it): splits it now as the plan says, keeping only
  /// its spending part parked. Looks at this month and, if not released
  /// yet, last month. Runs once per month; returns what went to pots and
  /// to Unplanned, or null when there was nothing to do.
  Future<({Poisha setAside, Poisha unplanned})?> splitHeldSalary(DateTime today) => db.transaction(
    () async {
      final ledger = await Ledger.load(db);
      final fund = ledger.nextMonthFund;
      if (fund == null) return null;
      final now = Period.of(today);
      for (final month in [now, now.previous]) {
        if (!splitDue(ledger, month, today)) continue;
        final key = splitOnReleaseKey(month.next);
        final onFirst = ledger.splitOnRelease(month.next) == ledger_split.splitOnFirst;
        // Filled on the 1st: with that month's plan, dated the 1st.
        final plan = onFirst ? ledger.planFor(month.next) : ledger.latestPlan;
        if (plan.isEmpty) continue;
        final held = ledger
            .heldIncomes(month)
            .where((e) => e.categoryId == plan.categoryId)
            .firstOrNull;
        if (held == null) continue;
        final account = ledger.postingsOf(held.id).firstWhere((l) => l.fundId == fund.id).accountId;
        // Already released (and split then): nothing parked any more.
        final parked = ledger.cell(account, fund.id);
        if (parked <= 0) {
          await setSetting(key, splitDone);
          continue;
        }
        final result = await _splitAsPlanned(
          onFirst ? month.next.start : today,
          held.amount < parked ? held.amount : parked,
          plan,
          (account: account, fund: fund.id),
        );
        await setSetting(key, splitDone);
        return result;
      }
      return null;
    },
  );

  /// Whether the salary parked in [month] for the month after still waits
  /// for its split: held by an old version (split now), or set to fill the
  /// pots on the 1st and the 1st has come.
  static bool splitDue(Ledger ledger, Period month, DateTime today) {
    final value = ledger.splitOnRelease(month.next);
    if (value == splitDone) return false;
    if (value == ledger_split.splitOnFirst && Period.of(today).compareTo(month.next) < 0) {
      return false;
    }
    final plan = value == ledger_split.splitOnFirst
        ? ledger.planFor(month.next)
        : ledger.latestPlan;
    return ledger.heldIncomes(month).any((e) => e.categoryId == plan.categoryId);
  }

  /// Fills the plan's pots for a month by hand (Home → Fill pots as
  /// planned), from [from], dated [date].
  Future<void> fillPots(Period month, AllocationPlan plan, DateTime date, Pot from) =>
      db.transaction(() async {
        await applyAllocation(plan, date, from);
        await setSetting(potsFilledKey(month), 'done');
      });

  /// Not filling the plan's pots this month: stop asking.
  Future<void> skipFillPots(Period month) => setSetting(potsFilledKey(month), 'skipped');

  /// Income received now to spend next month: held in "For next month" in
  /// [account] until the 1st. [setAsideOnRelease] decides whether the
  /// plan's split runs when it is released.
  Future<int> incomeForNextMonth(
    DateTime date,
    Poisha amount, {
    required int categoryId,
    required int account,
    bool setAsideOnRelease = true,
    String note = '',
  }) => db.transaction(() async {
    final fund = await nextMonthFund();
    final id = await income(
      date,
      amount,
      categoryId: categoryId,
      to: (account: account, fund: fund),
      note: note,
    );
    await setSetting(splitOnReleaseKey(Period.of(date).next), '$setAsideOnRelease');
    return id;
  });

  /// On or after the 1st: moves income held for this month into Spending,
  /// dated the 1st, then sets money aside as the plan says if the plan's
  /// main income was among it. Returns what was released and set aside.
  ///
  /// It reads the data afresh inside its transaction, so running it twice
  /// (two quick app starts) never releases the same money twice.
  Future<({Poisha released, Poisha setAside})> releaseHeldIncome(DateTime today) =>
      db.transaction(() async {
        final ledger = await Ledger.load(db);
        final due = ledger.releaseDue(today);
        final fund = ledger.nextMonthFund;
        if (due.isEmpty || fund == null) return (released: 0, setAside: 0);
        final month = Period.of(today);
        final spending = ledger.spendingFund.id;
        var released = 0;
        for (final part in due) {
          await _write(
            date: month.start,
            type: EntryType.release,
            amount: part.amount,
            postings: [
              ((account: part.account, fund: fund.id), -part.amount),
              ((account: part.account, fund: spending), part.amount),
            ],
            note: 'Income for ${month.label}',
          );
          released += part.amount;
        }

        final plan = ledger.planFor(month);
        final trigger = ledger
            .heldIncomes(month.previous)
            .where((e) => e.categoryId == plan.categoryId);
        // Only salaries held by old versions with the split still pending;
        // the catch-up normally handles those before release.
        final wanted = ledger.settings[splitOnReleaseKey(month)] == 'true';
        if (plan.isEmpty || trigger.isEmpty || !wanted) return (released: released, setAside: 0);
        final account = ledger.postingsOf(trigger.first.id).first.accountId;
        await applyAllocation(plan, month.start, (account: account, fund: spending));
        return (released: released, setAside: plan.total);
      });

  // ---------------------------------------------- slots and budget moves

  /// Moves [amount] of budget from one category to another for month
  /// [period] only.
  Future<int> moveBudget(
    Period period, {
    required int from,
    required int to,
    required Poisha amount,
    required DateTime date,
    String note = '',
  }) => db
      .into(db.budgetMoves)
      .insert(
        BudgetMovesCompanion.insert(
          year: period.year,
          month: period.month,
          fromCategoryId: from,
          toCategoryId: to,
          amount: amount,
          date: dateOnly(date),
          note: Value(note),
        ),
      );

  /// A slot for a coming expense this month, funded from other categories'
  /// budgets. It is a category of month [period] only.
  Future<int> createSlot(
    Period period, {
    required String name,
    required List<({int category, Poisha amount})> from,
    required DateTime date,
    int? spendDay,
  }) => db.transaction(() async {
    final id = await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            name: name.trim(),
            kind: CategoryKind.expense,
            slotYear: Value(period.year),
            slotMonth: Value(period.month),
            dueDay: Value(spendDay),
            sortOrder: const Value(1000),
          ),
        );
    await fundSlot(period, slot: id, from: from, date: date);
    return id;
  });

  /// The day of its month a slot's money is likely to be spent (kept in
  /// dueDay, as for fixed bills); null clears it.
  Future<void> setSlotDay(int slotId, int? day) => (db.update(
    db.categories,
  )..where((c) => c.id.equals(slotId))).write(CategoriesCompanion(dueDay: Value(day)));

  Future<void> fundSlot(
    Period period, {
    required int slot,
    required List<({int category, Poisha amount})> from,
    required DateTime date,
  }) => db.transaction(() async {
    for (final f in from.where((f) => f.amount > 0)) {
      await moveBudget(period, from: f.category, to: slot, amount: f.amount, date: date);
    }
  });

  /// Gives a slot's unused budget back to categories.
  Future<void> giveBack(
    Period period, {
    required int slot,
    required List<({int category, Poisha amount})> to,
    required DateTime date,
    String note = '',
  }) => db.transaction(() async {
    for (final t in to.where((t) => t.amount > 0)) {
      await moveBudget(
        period,
        from: slot,
        to: t.category,
        amount: t.amount,
        date: date,
        note: note,
      );
    }
  });

  /// At month end, what is left in each slot goes back where it came from,
  /// in the same proportions.
  Future<void> returnSlotLeftovers(Period period, Ledger ledger) => db.transaction(() async {
    final lastDay = period.end.subtract(const Duration(days: 1));
    for (final slot in ledger.slotsIn(period)) {
      if (slot.left <= 0) continue;
      await giveBack(
        period,
        slot: slot.category.id,
        to: ledger.giveBackShares(slot, slot.left),
        date: lastDay,
        note: 'Left in slot at month end',
      );
    }
  });

  Future<void> deleteBudgetMove(int id) =>
      (db.delete(db.budgetMoves)..where((m) => m.id.equals(id))).go();

  Future<void> reopenMonth(Period period) => (db.delete(
    db.monthCloses,
  )..where((c) => c.year.equals(period.year) & c.month.equals(period.month))).go();

  /// Starting balances for the day you begin. They are dated the day
  /// before, so they show as the opening position of [startDate].
  Future<void> setStartingBalances(DateTime startDate, List<(Pot, Poisha)> balances) =>
      db.transaction(() async {
        final date = dateOnly(startDate).subtract(const Duration(days: 1));
        for (final (pot, amount) in balances) {
          if (amount != 0) await openingBalance(date, pot, amount);
        }
      });

  /// Deletes a loan together with its borrowing, repayments and charges.
  Future<void> deleteLoan(int loanId) => db.transaction(() async {
    await (db.delete(db.entries)..where((e) => e.loanId.equals(loanId))).go();
    await (db.delete(db.loans)..where((l) => l.id.equals(loanId))).go();
  });

  // --------------------------------------------------------------- goals

  Future<void> setGoalAchieved(int fundId, DateTime? date) =>
      (db.update(db.funds)..where((f) => f.id.equals(fundId))).write(
        FundsCompanion(achievedAt: Value(date == null ? null : dateOnly(date))),
      );

  /// Buys the thing a goal was for. The goal's money is gathered into the
  /// paying account first (e.g. its cash part is counted as deposited);
  /// anything above the goal's balance comes from Spending. The goal is
  /// then marked achieved.
  Future<int> buyGoal({
    required int goalId,
    required int spendingFund,
    required int payFromAccount,
    required List<({int account, Poisha amount})> goalMoney,
    required DateTime date,
    required Poisha price,
    required int categoryId,
    String note = '',
  }) => db.transaction(() async {
    final available = goalMoney.fold<Poisha>(0, (t, g) => t + g.amount);
    final fromGoal = price < available ? price : available;
    var stillNeeded =
        fromGoal -
        goalMoney.where((g) => g.account == payFromAccount).fold<Poisha>(0, (t, g) => t + g.amount);
    for (final g in goalMoney) {
      if (stillNeeded <= 0) break;
      if (g.account == payFromAccount || g.amount <= 0) continue;
      final take = g.amount < stillNeeded ? g.amount : stillNeeded;
      await move(
        date,
        take,
        from: (account: g.account, fund: goalId),
        to: (account: payFromAccount, fund: goalId),
        note: 'Gathered for purchase',
      );
      stillNeeded -= take;
    }
    final extra = price - fromGoal;
    final entryId = await _write(
      date: date,
      type: EntryType.expense,
      amount: price,
      categoryId: categoryId,
      postings: [
        if (fromGoal > 0) ((account: payFromAccount, fund: goalId), -fromGoal),
        if (extra > 0) ((account: payFromAccount, fund: spendingFund), -extra),
      ],
      note: note,
    );
    await setGoalAchieved(goalId, date);
    await addPurchase(
      item: note.isEmpty ? 'Purchase' : note,
      date: date,
      amount: price,
      entryId: entryId,
    );
    return entryId;
  });

  // --------------------------------------------------------- investments

  /// Adds an investment account with its details. [currentValue] is what
  /// it is worth on [asOf] (already paid in before using the app).
  Future<int> addInvestment({
    required String name,
    required InvestmentKind kind,
    DateTime? startDate,
    DateTime? maturityDate,
    int? rateBp,
    Poisha? instalment,
    int? totalInstalments,
    int openingInstalments = 0,
    Poisha currentValue = 0,
    required DateTime asOf,
    required int investmentFund,
    String note = '',
  }) => db.transaction(() async {
    final accountId = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: name.trim(),
            type: AccountType.investment,
            sortOrder: const Value(50),
          ),
        );
    await db
        .into(db.investmentDetails)
        .insert(
          InvestmentDetailsCompanion.insert(
            accountId: Value(accountId),
            kind: kind,
            startDate: Value(startDate),
            maturityDate: Value(maturityDate),
            rateBp: Value(rateBp),
            instalment: Value(instalment),
            totalInstalments: Value(totalInstalments),
            openingInstalments: Value(openingInstalments),
            note: Value(note),
          ),
        );
    if (currentValue != 0) {
      await openingBalance(
        asOf,
        (account: accountId, fund: investmentFund),
        currentValue,
        note: 'Value when added',
      );
    }
    return accountId;
  });

  Future<void> saveInvestmentDetails(InvestmentDetailsCompanion details) =>
      db.into(db.investmentDetails).insertOnConflictUpdate(details);

  /// Records a new current value (profit added, or a market price change).
  Future<int?> updateInvestmentValue({
    required int accountId,
    required int investmentFund,
    required Poisha currentValue,
    required Poisha newValue,
    required DateTime date,
  }) async {
    final delta = newValue - currentValue;
    if (delta == 0) return null;
    return adjust(
      date,
      (account: accountId, fund: investmentFund),
      delta,
      note: 'Value update (${formatTaka(delta, showPlus: true)})',
    );
  }

  // ------------------------------------------------------------ purchases

  Future<int> addPurchase({
    required String item,
    required DateTime date,
    required Poisha amount,
    int? entryId,
    String shop = '',
    DateTime? warrantyUntil,
    String note = '',
  }) => db
      .into(db.purchases)
      .insert(
        PurchasesCompanion.insert(
          item: item.trim(),
          date: dateOnly(date),
          amount: amount,
          entryId: Value(entryId),
          shop: Value(shop.trim()),
          warrantyUntil: Value(warrantyUntil),
          note: Value(note),
        ),
      );

  Future<void> updatePurchase(int id, PurchasesCompanion changes) =>
      (db.update(db.purchases)..where((p) => p.id.equals(id))).write(changes);

  Future<void> deletePurchase(int id) =>
      (db.delete(db.purchases)..where((p) => p.id.equals(id))).go();

  // ------------------------------------------------------------- trackers

  Future<int> addTracker({
    required String name,
    required TrackerKind kind,
    required DateTime startDate,
    DateTime? endDate,
    Poisha? budget,
    Poisha openingSpent = 0,
  }) => db
      .into(db.trackers)
      .insert(
        TrackersCompanion.insert(
          name: name.trim(),
          kind: kind,
          startDate: dateOnly(startDate),
          endDate: Value(endDate == null ? null : dateOnly(endDate)),
          budget: Value(budget),
          openingSpent: Value(openingSpent),
        ),
      );

  Future<void> updateTracker(int id, TrackersCompanion changes) =>
      (db.update(db.trackers)..where((t) => t.id.equals(id))).write(changes);

  /// Tags (or untags, with null) an entry for a project or countdown.
  /// Money for a tracker that didn't come from your accounts; it touches
  /// no balance, budget or report.
  Future<int> addTrackerAmount(int trackerId, DateTime date, Poisha amount, {String note = ''}) =>
      db
          .into(db.trackerAmounts)
          .insert(
            TrackerAmountsCompanion.insert(
              trackerId: trackerId,
              date: dateOnly(date),
              amount: amount,
              note: Value(note.trim()),
            ),
          );

  Future<void> updateTrackerAmount(int id, DateTime date, Poisha amount, {String note = ''}) =>
      (db.update(db.trackerAmounts)..where((a) => a.id.equals(id))).write(
        TrackerAmountsCompanion(
          date: Value(dateOnly(date)),
          amount: Value(amount),
          note: Value(note.trim()),
        ),
      );

  Future<void> deleteTrackerAmount(int id) =>
      (db.delete(db.trackerAmounts)..where((a) => a.id.equals(id))).go();

  Future<void> setEntryTracker(int entryId, int? trackerId) => (db.update(
    db.entries,
  )..where((e) => e.id.equals(entryId))).write(EntriesCompanion(trackerId: Value(trackerId)));

  // ------------------------------------------------------------ settings

  Future<void> deleteSetting(String key) =>
      (db.delete(db.settings)..where((s) => s.key.equals(key))).go();

  /// Removes the budgets set to start in month [p], so earlier ones apply.
  Future<void> deleteBudgetsOf(Period p) =>
      (db.delete(db.budgets)..where((b) => b.year.equals(p.year) & b.month.equals(p.month))).go();

  /// Takes month [p]'s snapshot (plan, budgets, categories) if it has none
  /// yet, so later changes leave the month as it began. Run on app start and
  /// before any change to the plan or a category.
  Future<void> ensureMonthSnapshot(Period p) async {
    final key = Ledger.snapshotKey(p);
    final have = await (db.select(db.settings)..where((s) => s.key.equals(key))).getSingleOrNull();
    if (have != null) return;
    final ledger = await Ledger.load(db);
    await db
        .into(db.settings)
        .insert(
          SettingsCompanion.insert(key: key, value: ledger.snapshotOf(p)),
          mode: InsertMode.insertOrIgnore,
        );
  }

  Future<void> setSetting(String key, String value) =>
      db.into(db.settings).insertOnConflictUpdate(SettingsCompanion.insert(key: key, value: value));
}
