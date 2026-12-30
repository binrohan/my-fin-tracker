import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../app/providers.dart';
import '../app/theme.dart';
import '../core/money.dart';
import '../core/period.dart';
import '../data/database.dart';
import '../features/investments/investments_screen.dart';
import '../features/save/fund_screen.dart';
import '../features/setup/accounts_screen.dart';
import '../ledger/enums.dart';
import '../ledger/ledger.dart';
import '../ui/charts.dart';
import '../ui/forms.dart';
import '../ui/widgets.dart';
import 'desktop_widgets.dart';

/// Savings on a computer: key figures, how savings grew over the year and
/// what was added each month, then every pot and goal in a
/// table that sorts by any column.
class DesktopSave extends ConsumerWidget {
  const DesktopSave({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final status = StatusColors.of(context);
    final period = Period.of(today);
    return LedgerBuilder(
      builder: (context, ledger) {
        final savings = ledger.fundsOfKind(FundKind.savings).toList();
        final goals = [
          for (final f in ledger.fundsOfKind(FundKind.goal)) ledger.goalStatus(f, today),
        ];
        final active = goals.where((g) => g.fund.achievedAt == null).toList();
        final achieved = goals.where((g) => g.fund.achievedAt != null).toList();
        final potFunds = [...savings, ...active.map((g) => g.fund)];
        Poisha balance(int id, {DateTime? before}) =>
            ledger.fundBalance(id, before: before, liquidOnly: false);
        final total = potFunds.fold<Poisha>(0, (t, f) => t + balance(f.id));
        final added = potFunds.fold<Poisha>(0, (t, f) => t + ledger.movedInto(f.id, period));
        final owed = potFunds.fold<Poisha>(0, (t, f) => t + ledger.owedToFund(f.id));
        final floating = ledger.unplannedFund;
        final investments = ledger
            .accountsOfType((t) => t == AccountType.investment)
            .where((a) => ledger.accountBalance(a.id) != 0)
            .toList();

        // The last 12 months that have any entries.
        final months = [
          for (
            var p = Period.of(DateTime(period.year, period.month - 11));
            p.compareTo(period) <= 0;
            p = p.next
          )
            if (ledger.entries.any((e) => !e.date.isAfter(p.end))) p,
        ];
        final growth = [
          for (final p in months)
            potFunds.fold<Poisha>(
              0,
              (t, f) => t + balance(f.id, before: p == period ? null : p.end),
            ),
        ];
        final perMonth = <MonthBar>[
          for (final p in months)
            (
              label: DateFormat.MMM().format(p.start),
              actual: math.max(
                0,
                potFunds.fold<Poisha>(0, (t, f) => t + ledger.movedInto(f.id, p)),
              ),
              budget: ledger.planFor(p).total,
              current: p == period,
            ),
        ];

        final charts = [
          if (months.length > 1)
            SectionCard(
              children: [
                const Label('Saved in all pots, month by month'),
                TrendLine(
                  labels: [for (final p in months) DateFormat.MMM().format(p.start)],
                  values: growth,
                  height: 170,
                ),
              ],
            ),
          if (months.isNotEmpty)
            SectionCard(
              children: [
                const Label('Added each month'),
                MonthBars(bars: perMonth, height: 170),
                Text(
                  'Bars: put into pots · line: what the monthly plan sets aside',
                  style: TextStyle(color: status.muted, fontSize: 12),
                ),
              ],
            ),
        ];

        return DeskPage(
          header: DeskHeader(
            title: 'Savings',
            subtitle: '${formatTaka(total)} across ${potFunds.length} pots and goals',
            actions: [
              OutlinedButton.icon(
                onPressed: () => openScreen(context, const AccountsScreen()),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Pot or goal'),
              ),
            ],
          ),
          children: [
            DeskStats(
              children: [
                DeskStat(
                  hero: true,
                  label: 'In pots and goals',
                  value: formatTaka(total),
                  detail: '${potFunds.length} pots and goals',
                ),
                DeskStat(
                  label: 'Added in ${period.label.split(' ').first}',
                  value: formatTaka(added, showPlus: added > 0),
                  detail: ledger.planFor(period).total > 0
                      ? 'plan: ${formatTaka(ledger.planFor(period).total)} a month'
                      : null,
                  detailColor: added > 0 ? status.good : null,
                ),
                DeskStat(
                  label: 'Floating',
                  value: formatTaka(ledger.unplannedMoney),
                  detail: 'not tied to a month · click to move to a pot',
                  onTap: floating == null
                      ? null
                      : () => openScreen(context, FundScreen(fundId: floating.id)),
                ),
                DeskStat(
                  label: 'Owed back to savings',
                  value: formatTaka(owed),
                  detail: owed == 0 ? 'nothing borrowed from your pots' : 'borrowed from your pots',
                  detailColor: owed > 0 ? status.warn : null,
                ),
              ],
            ),
            if (charts.isNotEmpty)
              LayoutBuilder(
                builder: (context, c) => c.maxWidth < 1000 || charts.length == 1
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 18,
                        children: charts,
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 20,
                        children: [for (final w in charts) Expanded(child: w)],
                      ),
              ),
            if (potFunds.isNotEmpty)
              _PotTable(
                rows: [
                  for (final f in savings) _PotRow.of(ledger, f, period),
                  for (final g in active) _PotRow.of(ledger, g.fund, period, goal: g),
                ],
                month: DateFormat.MMMM().format(period.start),
              ),
            if (achieved.isNotEmpty || investments.isNotEmpty)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 20,
                children: [
                  if (achieved.isNotEmpty)
                    Expanded(
                      child: SectionCard(
                        children: [
                          const Label('Achieved'),
                          for (final g in achieved)
                            InkWell(
                              onTap: () => openScreen(context, FundScreen(fundId: g.fund.id)),
                              child: AmountRow(
                                g.fund.name,
                                g.target,
                                detail: DateFormat.yMMM().format(g.fund.achievedAt!),
                              ),
                            ),
                        ],
                      ),
                    ),
                  if (investments.isNotEmpty)
                    Expanded(
                      child: SectionCard(
                        onTap: () => openScreen(context, const InvestmentsScreen()),
                        children: [
                          const Label('Investments'),
                          for (final a in investments)
                            AmountRow(a.name, ledger.accountBalance(a.id)),
                          AmountRow('Total', ledger.investmentTotal(), total: true),
                        ],
                      ),
                    ),
                ],
              ),
          ],
        );
      },
    );
  }
}

/// One pot or goal in the table, with the figures its columns show.
class _PotRow {
  const _PotRow({
    required this.fund,
    required this.saved,
    required this.added,
    required this.owed,
    required this.lent,
    this.goal,
  });

  factory _PotRow.of(Ledger ledger, Fund fund, Period period, {GoalStatus? goal}) {
    final saved = ledger.fundBalance(fund.id, liquidOnly: false);
    return _PotRow(
      fund: fund,
      saved: saved,
      added: ledger.movedInto(fund.id, period),
      owed: ledger.owedToFund(fund.id),
      lent: saved - ledger.fundBalance(fund.id),
      goal: goal != null && goal.target > 0 ? goal : null,
    );
  }

  final Fund fund;

  /// All of the pot's money, lent out included.
  final Poisha saved;
  final Poisha added;
  final Poisha owed;
  final Poisha lent;

  /// Only for goals with a target.
  final GoalStatus? goal;

  /// Behind first: it is the one that needs you.
  int? get rank => switch (goal) {
    null => null,
    final g when g.reached => 2,
    final g when g.onTrack => 1,
    _ => 0,
  };
}

/// A column: its title, width share and what it sorts by (null: blank, and
/// always last).
class _Column {
  const _Column(this.title, this.flex, this.sortBy, {this.text = false, this.lowFirst = false});

  final String title;
  final int flex;
  final Comparable<Object>? Function(_PotRow) sortBy;

  /// Text sits on the left, amounts on the right.
  final bool text;

  /// The first click sorts from the smallest (names, dates), not the biggest.
  final bool lowFirst;
}

/// Every pot and goal as a table. A click on a column title sorts by it, a
/// second one turns it round, a third goes back to your own order.
class _PotTable extends StatefulWidget {
  const _PotTable({required this.rows, required this.month});

  final List<_PotRow> rows;
  final String month;

  @override
  State<_PotTable> createState() => _PotTableState();
}

class _PotTableState extends State<_PotTable> {
  int? _column;
  bool _ascending = true;

  late final List<_Column> _columns = [
    _Column('Pot or goal', 5, (r) => r.fund.name.toLowerCase(), text: true, lowFirst: true),
    _Column('Saved', 3, (r) => r.saved),
    _Column('Added in ${widget.month}', 4, (r) => r.added),
    _Column('Target', 3, (r) => r.goal?.target),
    _Column('Progress', 4, (r) => r.goal?.progress, text: true),
    _Column('Needs a month', 4, (r) => r.goal?.neededPerMonth),
    _Column('By', 3, (r) => r.goal?.fund.targetDate, lowFirst: true),
    _Column('Owed back', 3, (r) => r.owed == 0 ? null : r.owed),
    _Column('Lent out', 3, (r) => r.lent == 0 ? null : r.lent),
    _Column('Status', 3, (r) => r.rank, text: true, lowFirst: true),
  ];

  void _sort(int i) => setState(() {
    final first = _columns[i].lowFirst;
    if (_column != i) {
      _column = i;
      _ascending = first;
    } else if (_ascending == first) {
      _ascending = !first;
    } else {
      _column = null;
    }
  });

  List<_PotRow> get _sorted {
    final at = _column;
    if (at == null) return widget.rows;
    final by = _columns[at].sortBy;
    final order = {for (final (i, r) in widget.rows.indexed) r: i};
    return [...widget.rows]..sort((a, b) {
      final x = by(a);
      final y = by(b);
      if (x == null || y == null) {
        if (x == null && y == null) return order[a]!.compareTo(order[b]!);
        return x == null ? 1 : -1;
      }
      final c = _ascending ? x.compareTo(y) : y.compareTo(x);
      return c != 0 ? c : order[a]!.compareTo(order[b]!);
    });
  }

  @override
  Widget build(BuildContext context) {
    final status = StatusColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    const bold = TextStyle(fontWeight: FontWeight.w700);

    /// One cell per column, the same widths in the titles, rows and total.
    Widget line(List<Widget?> cells, {double vertical = 10}) => Padding(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: vertical),
      child: Row(
        spacing: 14,
        children: [
          for (final (i, c) in cells.indexed)
            Expanded(
              flex: _columns[i].flex,
              child: Align(
                alignment: _columns[i].text ? Alignment.centerLeft : Alignment.centerRight,
                child: c ?? const SizedBox(),
              ),
            ),
        ],
      ),
    );

    Text amount(Poisha value, {TextStyle? style}) =>
        Text(formatTaka(value, symbol: false), textAlign: TextAlign.end, style: style);

    Widget title(int i) {
      final c = _columns[i];
      final on = _column == i;
      final name = Flexible(
        child: Text(
          c.title,
          textAlign: c.text ? TextAlign.start : TextAlign.end,
          style: TextStyle(
            color: on ? scheme.primary : status.muted,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
      return Semantics(
        button: true,
        child: InkWell(
          onTap: () => _sort(i),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 2,
              children: [
                name,
                if (on)
                  Icon(
                    _ascending ? Icons.arrow_upward : Icons.arrow_downward,
                    size: 14,
                    color: scheme.primary,
                    semanticLabel: _ascending ? 'smallest first' : 'biggest first',
                  ),
              ],
            ),
          ),
        ),
      );
    }

    Widget row(_PotRow r) {
      final g = r.goal;
      return InkWell(
        onTap: () => openScreen(context, FundScreen(fundId: r.fund.id)),
        child: line([
          Text(r.fund.name, style: const TextStyle(fontWeight: FontWeight.w600)),
          amount(r.saved, style: bold),
          Text(
            r.added == 0 ? '0' : formatTaka(r.added, symbol: false, showPlus: true),
            style: TextStyle(color: r.added > 0 ? status.good : status.muted),
          ),
          g == null ? null : amount(g.target),
          g == null
              ? null
              : Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: Bar(
                        math.min(g.progress, 1),
                        color: g.onTrack || g.reached ? null : status.warn,
                      ),
                    ),
                    Text('${(g.progress * 100).round()}%', style: const TextStyle(fontSize: 13)),
                  ],
                ),
          g?.neededPerMonth == null ? null : amount(g!.neededPerMonth!),
          g?.fund.targetDate == null
              ? null
              : Text(DateFormat.yMMM().format(g!.fund.targetDate!), textAlign: TextAlign.end),
          r.owed == 0 ? null : amount(r.owed, style: TextStyle(color: status.warn)),
          r.lent == 0 ? null : amount(r.lent),
          switch (r.rank) {
            null => null,
            0 => const StatusChip('Behind', tone: ChipTone.warn),
            1 => const StatusChip('On track', tone: ChipTone.good),
            _ => const StatusChip('Reached', tone: ChipTone.good),
          },
        ]),
      );
    }

    Poisha sum(Poisha Function(_PotRow) of) => widget.rows.fold(0, (t, r) => t + of(r));
    final owed = sum((r) => r.owed);
    final lent = sum((r) => r.lent);

    return DeskCard(
      padding: EdgeInsets.zero,
      // Too narrow for ten columns: the table scrolls sideways.
      child: LayoutBuilder(
        builder: (context, c) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: math.max(c.maxWidth, 1080),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 14, 16, 10),
                  child: Text(
                    'Pots and goals · click a column to sort, a row to open it',
                    style: bold,
                  ),
                ),
                ColoredBox(
                  color: status.sunk,
                  child: line([for (var i = 0; i < _columns.length; i++) title(i)], vertical: 0),
                ),
                for (final r in _sorted) ...[row(r), Divider(height: 1, color: status.line)],
                line([
                  const Text('Total', style: bold),
                  amount(sum((r) => r.saved), style: bold),
                  amount(sum((r) => r.added), style: bold),
                  null,
                  null,
                  null,
                  null,
                  owed == 0 ? null : amount(owed, style: bold),
                  lent == 0 ? null : amount(lent, style: bold),
                  null,
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
