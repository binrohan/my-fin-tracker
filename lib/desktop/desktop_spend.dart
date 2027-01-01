import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../app/providers.dart';
import '../app/theme.dart';
import '../core/money.dart';
import '../core/period.dart';
import '../features/entries/entries_screen.dart';
import '../features/plan/monthly_plan_screen.dart';
import '../features/quick_add/quick_add_sheet.dart';
import '../features/spend/pay_into_pot_sheet.dart';
import '../features/spend/save_budget_sheet.dart';
import '../features/spend/slots.dart';
import '../features/spend/spend_screen.dart';
import '../ledger/enums.dart';
import '../ledger/insights.dart';
import '../ledger/ledger.dart';
import '../ui/charts.dart';
import '../ui/forms.dart';
import '../ui/widgets.dart';
import 'desktop_widgets.dart';

/// Expenses on a computer: the month's budgets as one table (budget, spent,
/// left, used, against last month), with the month's trend, bills and recent
/// expenses beside and below it.
class DesktopSpend extends ConsumerWidget {
  const DesktopSpend({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The last day of a finished month until it is closed.
    final today = ref.watch(bookDayProvider);
    final ended = today != ref.watch(todayProvider);
    final status = StatusColors.of(context);
    final period = Period.of(today);
    return LedgerBuilder(
      builder: (context, ledger) {
        final s = ledger.summary(period);
        final lines = ledger.categoryLines(period, CategoryKind.expense);
        final compared = ledger.settings[insightsOffSetting] == 'true'
            ? null
            : compareMonths(ledger, period, today: today);
        final bills = ledger.unpaidFixedBills(period);
        final billsTotal = bills.fold<Poisha>(0, (t, b) => t + b.remaining);
        final over = lines.where((l) => l.isOver).toList();
        final share = s.budget == 0 ? 0.0 : s.expenses / s.budget;
        final history = <MonthBar>[
          for (
            var p = Period.of(DateTime(period.year, period.month - 11));
            p.compareTo(period) <= 0;
            p = p.next
          )
            if (ledger.entries.any((e) => p.contains(e.date) && e.type != EntryType.opening))
              () {
                final ps = ledger.summary(p);
                return (
                  label: DateFormat.MMM().format(p.start),
                  actual: ps.expenses,
                  budget: ps.budget,
                  current: p == period,
                );
              }(),
        ];

        final table = _BudgetTable(
          ledger: ledger,
          period: period,
          today: today,
          lines: lines,
          compared: compared,
        );
        final side = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 18,
          children: [
            if (history.length > 1)
              SectionCard(
                children: [
                  Label('Last ${history.length} months'),
                  MonthBars(bars: history, height: 170),
                  Text(
                    'Bars: spent · line: budget · red: over budget',
                    style: TextStyle(color: status.muted, fontSize: 12),
                  ),
                ],
              ),
            if (compared != null) ComparisonCard(compared: compared),
            SlotsCard(ledger: ledger, period: period),
          ],
        );

        return DeskPage(
          header: DeskHeader(
            title: 'Expenses',
            subtitle: ended
                ? '${period.label} · over, not closed yet'
                : '${period.label} · day ${today.day} of ${period.daysInMonth}',
            actions: [
              OutlinedButton.icon(
                onPressed: () => showMoveBudgetSheet(context, period),
                icon: const Icon(Icons.swap_horiz, size: 18),
                label: const Text('Move budget'),
              ),
              OutlinedButton.icon(
                onPressed: () => openScreen(context, const MonthlyPlanScreen(initialTab: 2)),
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('Budgets'),
              ),
            ],
          ),
          children: [
            DeskStats(
              children: [
                DeskStat(
                  hero: true,
                  label: 'Spent of budget',
                  value: formatTaka(s.expenses),
                  detail: '${(share * 100).round()}% of ${formatTaka(s.budget)}',
                  footer: Bar(math.min(share, 1), color: Theme.of(context).colorScheme.onPrimary),
                ),
                DeskStat(
                  label: 'Left in budgets',
                  value: formatTaka(s.budgetLeft),
                  detail: ended || s.perDay(today) == null
                      ? null
                      : 'Left to spend ≈ ${formatTaka(s.perDay(today)!)} a day',
                ),
                DeskStat(
                  label: 'Bills to pay',
                  value: bills.isEmpty ? 'All paid' : formatTaka(billsTotal),
                  detail: bills.isEmpty
                      ? 'every fixed bill this month'
                      : '${bills.length} ${bills.length == 1 ? 'bill' : 'bills'} · click to pay',
                  detailColor: bills.isEmpty ? status.good : status.warn,
                  onTap: bills.isEmpty ? null : () => showPayBills(context, ref, ledger, bills),
                ),
                DeskStat(
                  label: compared == null ? 'Over budget' : 'Against last month',
                  value: compared == null
                      ? '${over.length}'
                      : '${compared.diff >= 0 ? '+' : '−'}${formatTaka(compared.diff.abs())}',
                  detail: compared == null
                      ? (over.isEmpty
                            ? 'no category over'
                            : over.map((l) => l.category.name).join(', '))
                      : 'by day ${compared.throughDay ?? period.daysInMonth}, '
                            '${compared.diff > 0 ? 'more' : 'less'} than ${period.previous.label.split(' ').first}',
                  detailColor: compared != null && compared.diff > 0 ? status.warn : null,
                ),
              ],
            ),
            LayoutBuilder(
              builder: (context, c) => c.maxWidth < 1100
                  ? Column(spacing: 18, children: [table, side])
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 20,
                      children: [
                        Expanded(flex: 3, child: table),
                        Expanded(flex: 2, child: side),
                      ],
                    ),
            ),
            _RecentExpenses(ledger: ledger, period: period),
          ],
        );
      },
    );
  }
}

/// Every budget category as a row: sub-categories under their parent,
/// over-budget rows in red, actions in a menu.
class _BudgetTable extends StatelessWidget {
  const _BudgetTable({
    required this.ledger,
    required this.period,
    required this.today,
    required this.lines,
    required this.compared,
  });

  final Ledger ledger;
  final Period period;
  final DateTime today;
  final List<CategoryLine> lines;
  final MonthComparison? compared;

  @override
  Widget build(BuildContext context) {
    final status = StatusColors.of(context);
    TextStyle head = TextStyle(color: status.muted, fontSize: 12, fontWeight: FontWeight.w600);

    Widget cells(CategoryLine l, {required bool child}) {
      final change = compared?.changes[l.category.id];
      return InkWell(
        onTap: () => _actions(context, l),
        child: Container(
          color: l.isOver ? status.badSoft : null,
          padding: EdgeInsets.fromLTRB(child ? 36 : 16, 9, 8, 9),
          child: Row(
            children: [
              Expanded(
                flex: 4,
                child: Row(
                  spacing: 8,
                  children: [
                    Flexible(
                      child: Text(
                        l.category.name,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontWeight: child ? FontWeight.w400 : FontWeight.w600),
                      ),
                    ),
                    if (l.category.isFixed)
                      StatusChip(
                        l.remaining <= 0 ? 'paid' : 'bill',
                        tone: l.remaining <= 0 ? ChipTone.good : ChipTone.warn,
                      ),
                  ],
                ),
              ),
              Expanded(
                flex: 2,
                child: Text(formatTaka(l.budget, symbol: false), textAlign: TextAlign.end),
              ),
              Expanded(
                flex: 2,
                child: Text(formatTaka(l.actual, symbol: false), textAlign: TextAlign.end),
              ),
              Expanded(
                flex: 2,
                child: Text(
                  l.budget == 0 ? '' : formatTaka(l.remaining, symbol: false),
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    color: l.isOver ? status.bad : null,
                    fontWeight: l.isOver ? FontWeight.w700 : null,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                flex: 3,
                child: l.budget == 0
                    ? const SizedBox()
                    : Bar(math.min(l.usage, 1), color: l.isOver ? status.bad : null),
              ),
              Expanded(
                flex: 2,
                child: Text(
                  change == null || change.before == 0
                      ? ''
                      : '${change.diff >= 0 ? '+' : '−'}${formatTaka(change.diff.abs(), symbol: false)}',
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    fontSize: 13,
                    color: change == null || change.diff <= 0 ? status.muted : status.warn,
                  ),
                ),
              ),
              Icon(Icons.more_vert, size: 18, color: status.muted),
            ],
          ),
        ),
      );
    }

    final total = lines.fold<Poisha>(0, (t, l) => t + l.actual);
    final budget = lines.fold<Poisha>(0, (t, l) => t + l.budget);
    return DeskCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Text(
              'Budget by category · click a row for its actions',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          Container(
            color: status.sunk,
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
            child: Row(
              children: [
                Expanded(flex: 4, child: Text('Category', style: head)),
                Expanded(
                  flex: 2,
                  child: Text('Budget', style: head, textAlign: TextAlign.end),
                ),
                Expanded(
                  flex: 2,
                  child: Text('Spent', style: head, textAlign: TextAlign.end),
                ),
                Expanded(
                  flex: 2,
                  child: Text('Left', style: head, textAlign: TextAlign.end),
                ),
                const SizedBox(width: 16),
                Expanded(flex: 3, child: Text('Used', style: head)),
                Expanded(
                  flex: 2,
                  child: Text('vs last month', style: head, textAlign: TextAlign.end),
                ),
                const SizedBox(width: 18),
              ],
            ),
          ),
          for (final l in lines) ...[
            Divider(height: 1, color: status.line),
            cells(l, child: false),
            for (final c in l.children) cells(c, child: true),
          ],
          Divider(height: 1, color: status.line),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 12),
            child: Row(
              children: [
                const Expanded(
                  flex: 4,
                  child: Text('Total', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    formatTaka(budget, symbol: false),
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    formatTaka(total, symbol: false),
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    formatTaka(budget - total, symbol: false),
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 16),
                const Expanded(flex: 3, child: SizedBox()),
                const Expanded(flex: 2, child: SizedBox()),
                const SizedBox(width: 18),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _actions(BuildContext context, CategoryLine l) async {
    final c = l.category;
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(c.name),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'spend'),
            child: Text(
              l.children.isEmpty && c.isFixed && l.remaining > 0
                  ? 'Pay ${formatTaka(l.remaining)} from This month'
                  : 'Add an expense from This month',
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'entries'),
            child: const Text('See this month\'s entries'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'move'),
            child: Text(l.isOver ? 'Move budget to cover it' : 'Move budget here'),
          ),
          if (l.remaining > 0)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'save'),
              child: const Text('Save what is left to a pot'),
            ),
          if (c.isFixed && l.remaining > 0)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'pot'),
              child: const Text('Pay into a pot'),
            ),
        ],
      ),
    );
    if (!context.mounted || choice == null) return;
    switch (choice) {
      case 'spend':
        await _spend(context, l);
      case 'entries':
        await openScreen(context, EntriesScreen(initial: period));
      case 'move':
        await showMoveBudgetSheet(
          context,
          period,
          to: c.id,
          amount: l.isOver ? -l.remaining : null,
        );
      case 'save':
        await showSaveBudgetSheet(context, period, categoryId: c.id);
      case 'pot':
        await showPayIntoPotSheet(context, period, categoryId: c.id);
    }
  }

  /// Quick add on this category, dated today (or the last
  /// day of a month not closed yet) and paid from This month's
  /// money. Expenses go on sub-categories, so a section with some asks which;
  /// a bill starts on the amount still to pay.
  Future<void> _spend(BuildContext context, CategoryLine line) async {
    var l = line;
    while (l.children.isNotEmpty) {
      final parent = l;
      final picked = await showDialog<CategoryLine>(
        context: context,
        builder: (context) => SimpleDialog(
          title: Text('${parent.category.name}: spent on what?'),
          children: [
            for (final child in parent.children)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, child),
                child: Text(child.category.name),
              ),
          ],
        ),
      );
      if (picked == null || !context.mounted) return;
      l = picked;
    }
    await showQuickAdd(
      context,
      prefill: QuickAddPrefill(
        mode: QuickAddMode.expense,
        amount: l.category.isFixed && l.remaining > 0 ? l.remaining : 0,
        date: today,
        categoryId: l.category.id,
      ),
    );
  }
}

class _RecentExpenses extends StatelessWidget {
  const _RecentExpenses({required this.ledger, required this.period});

  final Ledger ledger;
  final Period period;

  @override
  Widget build(BuildContext context) {
    final status = StatusColors.of(context);
    final recent =
        ledger.entries.where((e) => e.type == EntryType.expense && period.contains(e.date)).toList()
          ..sort((a, b) {
            final d = b.date.compareTo(a.date);
            return d != 0 ? d : b.id.compareTo(a.id);
          });
    TextStyle head = TextStyle(color: status.muted, fontSize: 12, fontWeight: FontWeight.w600);
    String from(int entryId) => {
      for (final l in ledger.postingsOf(entryId))
        if (ledger.accounts[l.accountId] case final a? when a.type.isLiquid) a.name,
    }.join(', ');
    return DeskCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Expenses in ${period.label} · ${recent.length}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                TextButton(
                  onPressed: () => openScreen(context, EntriesScreen(initial: period)),
                  child: const Text('All entries'),
                ),
              ],
            ),
          ),
          Container(
            color: status.sunk,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                SizedBox(width: 80, child: Text('Date', style: head)),
                Expanded(flex: 3, child: Text('Category', style: head)),
                Expanded(flex: 4, child: Text('Note', style: head)),
                Expanded(flex: 2, child: Text('From', style: head)),
                Expanded(
                  flex: 2,
                  child: Text('Amount', style: head, textAlign: TextAlign.end),
                ),
              ],
            ),
          ),
          if (recent.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text('No expenses yet this month.', style: TextStyle(color: status.muted)),
            ),
          for (final e in recent.take(25))
            InkWell(
              onTap: () => showEntryDetails(context, e),
              child: Container(
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: status.line)),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                child: Row(
                  children: [
                    SizedBox(
                      width: 80,
                      child: Text(
                        DateFormat('d MMM').format(e.date),
                        style: TextStyle(color: status.muted),
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: Text(entryTitle(ledger, e), overflow: TextOverflow.ellipsis),
                    ),
                    Expanded(
                      flex: 4,
                      child: Text(
                        e.note,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: status.muted),
                      ),
                    ),
                    Expanded(flex: 2, child: Text(from(e.id), overflow: TextOverflow.ellipsis)),
                    Expanded(
                      flex: 2,
                      child: Text(
                        formatTaka(e.amount),
                        textAlign: TextAlign.end,
                        style: TextStyle(color: e.amount < 0 ? status.good : null),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
