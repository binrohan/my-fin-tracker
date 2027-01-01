import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../app/providers.dart';
import '../app/theme.dart';
import '../core/money.dart';
import '../core/period.dart';
import '../data/database.dart';
import '../features/cash/cash_screen.dart';
import '../features/entries/entries_screen.dart';
import '../features/home/month_tasks.dart';
import '../features/loans/loans_screen.dart';
import '../features/plan/record_income_sheet.dart';
import '../features/quick_add/quick_add_sheet.dart';
import '../features/reports/reports_screen.dart';
import '../features/save/fund_screen.dart';
import '../features/spend/save_budget_sheet.dart';
import '../features/spend/slots.dart';
import '../features/spend/spend_screen.dart';
import '../ledger/enums.dart';
import '../ledger/free_to_spend.dart';
import '../ledger/ledger.dart';
import '../ui/forms.dart';
import '../ui/widgets.dart';
import 'desktop_widgets.dart';

/// Home on a computer: the month at a glance, with Quick add always open.
///
/// Key figures, what the money is for, day by day, then This month,
/// Floating (with the cash drawer, where the money is and next month), and
/// Bills & loans; Quick add and Recent on the
/// right. The same numbers as the phone's Home (same engine).
class DesktopHome extends ConsumerWidget {
  const DesktopHome({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final status = StatusColors.of(context);
    return LedgerBuilder(
      builder: (context, ledger) {
        // A finished month stays here until it is closed.
        final period = ledger.openMonth(today);
        final day = ledger.bookDay(today);
        final toClose = ledger.monthToClose(today);
        final header = Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    period.label,
                    style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700),
                  ),
                  Text(
                    period.contains(today)
                        ? 'Day ${today.day} of ${period.daysInMonth}'
                        : 'Over, not closed yet',
                    style: TextStyle(color: status.muted),
                  ),
                ],
              ),
            ),
            Wrap(
              spacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const SyncButton(),
                if (ledger.isBalanced)
                  const StatusChip('Balanced', tone: ChipTone.good, icon: Icons.check)
                else
                  const StatusChip('Not balanced', tone: ChipTone.bad),
                OutlinedButton(
                  onPressed: () => openScreen(context, const ReportsScreen()),
                  child: Text('‹ ${period.previous.label.split(' ').first}'),
                ),
              ],
            ),
          ],
        );

        if (ledger.isEmpty) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(32, 24, 32, 40),
            children: [
              header,
              const SizedBox(height: 24),
              const DeskCard(
                child: Text(
                  'No entries yet. Connect the cloud in Settings to load your data from the '
                  'phone, or start with your starting balances under More.',
                ),
              ),
            ],
          );
        }

        final main = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 18,
          children: [
            if (toClose != null) _CloseMonth(ledger: ledger, period: toClose),
            _KeyFigures(ledger: ledger, today: today),
            _MoneyFor(ledger: ledger, today: day),
            _DayByDay(ledger: ledger, today: day, ended: toClose != null),
            LayoutBuilder(
              builder: (context, c) {
                final cols = [
                  _ThisMonth(ledger: ledger, period: period),
                  _FloatingAndNext(ledger: ledger, today: day),
                  _BillsAndLoans(ledger: ledger, today: day),
                ];
                if (c.maxWidth < 760) return Column(spacing: 16, children: cols);
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 16,
                  children: [for (final w in cols) Expanded(child: w)],
                );
              },
            ),
          ],
        );
        final side = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 18,
          children: [
            const _QuickAddPanel(),
            _Recent(ledger: ledger),
          ],
        );

        return LayoutBuilder(
          builder: (context, c) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(32, 24, 32, 40),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 20,
              children: [
                header,
                if (c.maxWidth < 1100) ...[
                  main,
                  side,
                ] else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 24,
                    children: [
                      Expanded(child: main),
                      SizedBox(width: 380, child: side),
                    ],
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

TextStyle _label(StatusColors status, {Color? color}) => TextStyle(
  fontSize: 11,
  fontWeight: FontWeight.w600,
  letterSpacing: 0.9,
  color: color ?? status.muted,
);

class _CloseMonth extends StatelessWidget {
  const _CloseMonth({required this.ledger, required this.period});

  final Ledger ledger;
  final Period period;

  @override
  Widget build(BuildContext context) {
    final status = StatusColors.of(context);
    return DeskCard(
      color: status.warnSoft,
      border: status.warnSoft,
      child: Row(
        children: [
          Expanded(
            child: Text(
              '${period.label} is over. ${closeMonthHint(ledger, period)}',
              style: TextStyle(color: status.warn, fontWeight: FontWeight.w600),
            ),
          ),
          FilledButton.tonal(
            onPressed: () => showCloseMonth(context, period),
            child: Text('Close ${period.label}'),
          ),
        ],
      ),
    );
  }
}

class _KeyFigures extends StatelessWidget {
  const _KeyFigures({required this.ledger, required this.today});

  final Ledger ledger;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final status = StatusColors.of(context);
    final f = FreeToSpend.of(ledger, today);
    final s = ledger.summary(f.summary.period);
    final lines = ledger.categoryLines(s.period, CategoryKind.expense);
    final spent = lines.fold<Poisha>(0, (t, l) => t + l.actual);
    final share = s.budget == 0 ? 0.0 : spent / s.budget;
    final toPay = f.bills + f.slots;
    final on = scheme.onPrimary;

    Widget tile({required Widget child, bool hero = false}) => Expanded(
      child: DeskCard(
        color: hero ? scheme.primary : null,
        border: hero ? scheme.primary : null,
        child: child,
      ),
    );

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          tile(
            hero: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Text(
                  f.free >= 0 ? 'LEFT TO SPEND AFTER BILLS' : 'SHORT AFTER BILLS',
                  style: _label(status, color: on.withValues(alpha: .85)),
                ),
                Money(
                  f.free.abs(),
                  color: on,
                  style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, height: 1),
                ),
                Text(
                  [
                    if (f.perDay case final perDay?) '≈ ${formatTaka(perDay)} a day',
                    if (f.daysLeft == 0)
                      '${s.period.label.split(' ').first} is over'
                    else
                      '${f.daysLeft} ${f.daysLeft == 1 ? 'day' : 'days'} left',
                  ].join(' · '),
                  style: TextStyle(color: on.withValues(alpha: .9), fontSize: 13),
                ),
              ],
            ),
          ),
          tile(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Text('LEFT TO SPEND', style: _label(status)),
                Money(
                  s.leftToSpend,
                  style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700),
                ),
                Text(
                  toPay > 0 ? 'bills still to pay: ${formatTaka(toPay)}' : 'every bill is paid',
                  style: TextStyle(color: status.muted, fontSize: 13),
                ),
              ],
            ),
          ),
          tile(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Row(
                  children: [
                    Expanded(child: Text('SPENT OF BUDGET', style: _label(status))),
                    Text('${(share * 100).round()}%', style: _label(status)),
                  ],
                ),
                Money(spent, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
                Bar(math.min(share, 1), color: share > 1 ? status.bad : null),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// What your money is for: this month's income as planned (monthly budget,
/// each pot it sets aside, the rest to Floating), and below it all your
/// money now by what it is for.
class _MoneyFor extends StatelessWidget {
  const _MoneyFor({required this.ledger, required this.today});

  final Ledger ledger;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final status = StatusColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final period = Period.of(today);
    final s = ledger.summary(period);
    final plan = ledger.planFor(period);
    final income = plan.plannedIncome > 0 ? plan.plannedIncome : s.monthIncome;
    final setAside = <(String, Poisha)>[
      for (final i in plan.items)
        if (i.amount > 0) (ledger.funds[i.fundId]?.name ?? 'Savings', i.amount),
    ];
    final asideTotal = setAside.fold<Poisha>(0, (t, p) => t + p.$2);
    final rest = income - asideTotal - s.budget;

    Color shade(int i, int n) =>
        Color.lerp(scheme.primary, scheme.primaryContainer, n <= 1 ? 0 : i / (n - 1) * .8)!;

    final incomeParts = <_Part>[
      _Part('Monthly budget', s.budget, scheme.onPrimaryContainer),
      for (final (i, p) in setAside.indexed) _Part(p.$1, p.$2, shade(i, setAside.length)),
      if (rest > 0) _Part('To Floating', rest, status.warn),
    ];

    final nowParts = <_Part>[
      _Part('This month', ledger.fundBalance(ledger.spendingFund.id), scheme.onPrimaryContainer),
      for (final (i, pot) in savingPots(ledger).indexed)
        _Part(pot.name, ledger.fundBalance(pot.id), shade(i, savingPots(ledger).length)),
      if (ledger.heldForNextMonth != 0)
        _Part('Held for next month', ledger.heldForNextMonth, status.muted),
      _Part('Floating', ledger.unplannedMoney, status.warn),
    ];

    return DeskCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            children: [
              Expanded(child: Text('WHAT YOUR MONEY IS FOR', style: _label(status))),
              Text(
                '${period.label.split(' ').first} income${plan.plannedIncome > 0 ? ' as planned' : ''}: ${formatTaka(income)}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ],
          ),
          _StackBar(parts: incomeParts, height: 22),
          _Legend(parts: incomeParts),
          if (rest < 0)
            Text(
              'Budget and pots are ${formatTaka(-rest)} more than the income.',
              style: TextStyle(color: status.warn, fontSize: 13),
            ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(child: Text('ALL YOUR MONEY NOW', style: _label(status))),
              Text(
                '${formatTaka(ledger.liquidTotal())} in ${ledger.accountsOfType((t) => t.isLiquid).map((a) => a.name).join(', ')}',
                style: TextStyle(color: status.muted, fontSize: 13),
              ),
            ],
          ),
          _StackBar(parts: nowParts, height: 12),
          _Legend(parts: nowParts, small: true),
        ],
      ),
    );
  }
}

class _Part {
  const _Part(this.name, this.amount, this.color);

  final String name;
  final Poisha amount;
  final Color color;
}

/// One bar split into parts by amount (a tooltip names each).
class _StackBar extends StatelessWidget {
  const _StackBar({required this.parts, required this.height});

  final List<_Part> parts;
  final double height;

  @override
  Widget build(BuildContext context) {
    final shown = parts.where((p) => p.amount > 0).toList();
    final total = shown.fold<Poisha>(0, (t, p) => t + p.amount);
    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: SizedBox(
        height: height,
        child: total == 0
            ? ColoredBox(color: StatusColors.of(context).sunk)
            : Row(
                // Stretch: an empty coloured box has no height of its own.
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 2,
                children: [
                  for (final p in shown)
                    Expanded(
                      flex: math.max(1, (p.amount * 1000 / total).round()),
                      child: Tooltip(
                        message: '${p.name}: ${formatTaka(p.amount)}',
                        child: ColoredBox(color: p.color),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.parts, this.small = false});

  final List<_Part> parts;
  final bool small;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 18,
    runSpacing: 6,
    children: [
      for (final p in parts.where((p) => p.amount > 0))
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: p.color, borderRadius: BorderRadius.circular(3)),
            ),
            Text(
              '${p.name} ${formatTaka(p.amount, symbol: false)}',
              style: TextStyle(fontSize: small ? 12 : 13),
            ),
          ],
        ),
    ],
  );
}

/// Spending per day this month (fixed bills left out), with two lines: the
/// pace that keeps you on budget, and what you spend a day on average so far.
class _DayByDay extends StatelessWidget {
  const _DayByDay({required this.ledger, required this.today, required this.ended});

  final Ledger ledger;

  /// Today, or the last day when the month is over ([ended]) but not closed.
  final DateTime today;
  final bool ended;

  @override
  Widget build(BuildContext context) {
    final status = StatusColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final period = Period.of(today);
    final days = List<Poisha>.filled(period.daysInMonth, 0);
    for (final e in ledger.entries) {
      if (e.type != EntryType.expense || !period.contains(e.date) || e.amount <= 0) continue;
      if (ledger.categories[e.categoryId]?.isFixed ?? false) continue;
      days[e.date.day - 1] += e.amount;
    }
    final variableBudget = ledger
        .categoryLines(period, CategoryKind.expense)
        .where((l) => !l.category.isFixed)
        .fold<Poisha>(0, (t, l) => t + l.budget);
    final pace = variableBudget ~/ period.daysInMonth;
    // Days so far only: the ones to come would pull the average down.
    final average = days.take(today.day).fold<Poisha>(0, (t, d) => t + d) ~/ today.day;
    final averageColor = pace > 0 && average > pace ? status.bad : scheme.onSurface;
    final top = math.max(days.fold<Poisha>(0, math.max), pace * 2);
    const height = 130.0;

    return DeskCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            children: [
              Expanded(child: Text('DAY BY DAY · NOT COUNTING FIXED BILLS', style: _label(status))),
            ],
          ),
          if (pace > 0 || average > 0)
            Wrap(
              spacing: 20,
              runSpacing: 4,
              children: [
                if (pace > 0) _LineKey('Budget: ${_perDay(pace)} a day', status.warn, dashed: true),
                if (average > 0)
                  _LineKey('You spend: ${_perDay(average)} a day on average', averageColor),
              ],
            ),
          SizedBox(
            height: height,
            child: CustomPaint(
              foregroundPainter: top == 0
                  ? null
                  : _DayLines([
                      if (pace > 0)
                        (y: height - height * pace / top, color: status.warn, dashed: true),
                      if (average > 0)
                        (y: height - height * average / top, color: averageColor, dashed: false),
                    ]),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                spacing: 4,
                children: [
                  for (var d = 0; d < days.length; d++)
                    Expanded(
                      child: Tooltip(
                        message:
                            '${d + 1} ${DateFormat.MMM().format(today)}: ${formatTaka(days[d])}',
                        child: Container(
                          height: top == 0 ? 2 : math.max(2, height * days[d] / top),
                          decoration: BoxDecoration(
                            color: d + 1 > today.day
                                ? status.sunk
                                : days[d] == 0
                                ? status.line
                                : d + 1 == today.day
                                ? scheme.onPrimaryContainer
                                : scheme.primary,
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          DefaultTextStyle.merge(
            style: TextStyle(color: status.muted, fontSize: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('1 ${DateFormat.MMM().format(today)}'),
                Text(
                  '${ended ? '' : 'Today, '}${today.day} ${DateFormat.MMM().format(today)}: ${formatTaka(days[today.day - 1])}',
                ),
                Text('${period.daysInMonth} ${DateFormat.MMM().format(today)}'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Whole taka: an average with paisa reads as more exact than it is.
String _perDay(Poisha v) => formatTaka((v / poishaPerTaka).round() * poishaPerTaka);

typedef _DayLine = ({double y, Color color, bool dashed});

/// Level lines across the day bars, dashed or solid.
class _DayLines extends CustomPainter {
  _DayLines(this.lines);

  final List<_DayLine> lines;

  @override
  void paint(Canvas canvas, Size size) {
    for (final l in lines) {
      final paint = Paint()
        ..color = l.color
        ..strokeWidth = l.dashed ? 1.5 : 2;
      if (!l.dashed) {
        canvas.drawLine(Offset(0, l.y), Offset(size.width, l.y), paint);
        continue;
      }
      for (double x = 0; x < size.width; x += 9) {
        canvas.drawLine(Offset(x, l.y), Offset(math.min(x + 5, size.width), l.y), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DayLines old) => !listEquals(old.lines, lines);
}

/// What a line on the day bars means: a short sample of it and its words.
class _LineKey extends StatelessWidget {
  const _LineKey(this.text, this.color, {this.dashed = false});

  final String text;
  final Color color;
  final bool dashed;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 6,
    children: [
      CustomPaint(
        size: const Size(23, 10),
        painter: _DayLines([(y: 5, color: color, dashed: dashed)]),
      ),
      Text(text, style: TextStyle(color: StatusColors.of(context).muted, fontSize: 13)),
    ],
  );
}

/// This month's budgets with what is left; over-budget ones stand out with
/// a way to cover them.
class _ThisMonth extends StatelessWidget {
  const _ThisMonth({required this.ledger, required this.period});

  final Ledger ledger;
  final Period period;

  @override
  Widget build(BuildContext context) {
    final status = StatusColors.of(context);
    final lines = ledger
        .categoryLines(period, CategoryKind.expense)
        .where((l) => l.budget > 0)
        .toList();
    final open = lines.where((l) => !(l.category.isFixed && l.remaining <= 0)).toList()
      ..sort((a, b) => (b.isOver ? 1 : 0).compareTo(a.isOver ? 1 : 0));
    final paid = lines
        .where((l) => l.category.isFixed && l.remaining <= 0)
        .map((l) => l.category.name);
    return DeskColumn(
      title: 'This month',
      trailing: '${formatTaka(ledger.summary(period).leftToSpend, symbol: false)} left',
      children: [
        for (final l in open)
          DeskCard(
            padding: const EdgeInsets.all(12),
            border: l.isOver ? status.bad : Colors.transparent,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        l.category.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (l.isOver)
                      StatusChip('${formatTaka(-l.remaining)} over', tone: ChipTone.bad)
                    else
                      Text('${formatTaka(l.remaining, symbol: false)} left'),
                  ],
                ),
                Bar(math.min(l.usage, 1), color: l.isOver ? status.bad : null),
                if (l.isOver)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => showMoveBudgetSheet(
                        context,
                        period,
                        to: l.category.id,
                        amount: -l.remaining,
                      ),
                      child: const Text('Move budget to cover it'),
                    ),
                  ),
              ],
            ),
          ),
        if (paid.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              '${paid.join(', ')} ${paid.length == 1 ? 'is' : 'are'} paid in full',
              style: TextStyle(color: status.muted, fontSize: 12),
            ),
          ),
      ],
    );
  }
}

/// Floating money, the cash drawer, where the money is, and next month: has
/// the salary arrived?
class _FloatingAndNext extends StatelessWidget {
  const _FloatingAndNext({required this.ledger, required this.today});

  final Ledger ledger;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final status = StatusColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final next = Period.of(today).next;
    final floating = ledger.unplannedFund;
    final due = ledger.incomesDue(today);
    final expected = ledger.latestPlan.incomes.where((i) => i.day != null).toList();
    return DeskColumn(
      title: 'Floating',
      trailing: 'not tied to a month',
      children: [
        DeskCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Money(
                ledger.unplannedMoney,
                style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700),
              ),
              Text(
                'Money no budget or pot is waiting for',
                style: TextStyle(color: status.muted, fontSize: 13),
              ),
              if (floating != null)
                FilledButton(
                  onPressed: () => openScreen(context, FundScreen(fundId: floating.id)),
                  child: const Text('Move to a pot'),
                ),
            ],
          ),
        ),
        ..._cashDrawer(context),
        ..._whereItIs(context),
        _SubHead('Next month', trailing: next.label),
        DeskCard(
          padding: const EdgeInsets.all(14),
          border: due.isNotEmpty ? scheme.primary : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              if (due.isNotEmpty) ...[
                Text(
                  'Has your ${ledger.categories[due.first.categoryId]?.name.toLowerCase() ?? 'income'} arrived?',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
                Text(
                  'Expected around the ${due.first.day} · ${formatTaka(due.first.amount)}. '
                  'Record it when it is in the bank, and it is split as your plan says.',
                  style: TextStyle(color: status.muted, fontSize: 13),
                ),
                FilledButton(
                  onPressed: () => showRecordIncome(context, due.first),
                  child: const Text('Yes, record it'),
                ),
              ] else if (expected.isNotEmpty)
                Text(
                  'Expected: ${expected.map((i) => '${ledger.categories[i.categoryId]?.name ?? 'Income'} around the ${i.day}').join(', ')}. '
                  'You are asked here when the day comes.',
                  style: TextStyle(color: status.muted, fontSize: 13),
                )
              else
                Text(
                  'Add your salary day in the Monthly plan, and you are asked here when it is due.',
                  style: TextStyle(color: status.muted, fontSize: 13),
                ),
              Divider(height: 1, color: status.line),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Held for ${next.label.split(' ').first}',
                      style: TextStyle(color: status.muted, fontSize: 13),
                    ),
                  ),
                  Money(ledger.heldForNextMonth),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Cash in hand and what it is for; counting and moving are in the drawer.
  List<Widget> _cashDrawer(BuildContext context) {
    final status = StatusColors.of(context);
    final drawers = ledger
        .accountsOfType((t) => t == AccountType.cash)
        .where((a) => !a.archived)
        .toList();
    if (drawers.isEmpty) return const [];
    final sectors = <int, Poisha>{};
    for (final a in drawers) {
      for (final s in ledger.sectorsOf(a.id)) {
        sectors.update(s.fund.id, (v) => v + s.amount, ifAbsent: () => s.amount);
      }
    }
    final count = drawers.length == 1 ? lastCount(ledger, drawers.single.id) : null;
    return [
      _SubHead(
        'Cash drawer',
        trailing: drawers.length > 1
            ? null
            : count == null
            ? 'not counted yet'
            : 'counted ${DateFormat('d MMM').format(count.date)}',
      ),
      DeskCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Money(
              drawers.fold<Poisha>(0, (t, a) => t + ledger.accountBalance(a.id)),
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            ),
            for (final MapEntry(key: fund, value: amount) in sectors.entries)
              if (amount != 0)
                Row(
                  children: [
                    Expanded(child: Text(ledger.funds[fund]?.name ?? '')),
                    Money(amount, color: amount < 0 ? status.bad : null),
                  ],
                ),
            OutlinedButton(
              onPressed: () => openScreen(context, const CashScreen()),
              child: const Text('Open or count cash'),
            ),
          ],
        ),
      ),
    ];
  }

  /// Each bank, cash and wallet balance, adding up to all the money.
  List<Widget> _whereItIs(BuildContext context) {
    final accounts = ledger
        .accountsOfType((t) => t.isLiquid)
        .where((a) => !a.archived || ledger.accountBalance(a.id) != 0);
    return [
      const _SubHead('Where your money is'),
      DeskCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            for (final a in accounts) AmountRow(a.name, ledger.accountBalance(a.id)),
            AmountRow('Total', ledger.liquidTotal(), total: true),
            OutlinedButton(
              onPressed: () => showMatchBalance(context),
              child: const Text('Match balance'),
            ),
          ],
        ),
      ),
    ];
  }
}

/// A second title inside a column ("Cash drawer", "Next month"…).
class _SubHead extends StatelessWidget {
  const _SubHead(this.title, {this.trailing});

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
    child: Row(
      children: [
        Expanded(
          child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
        if (trailing != null)
          Text(trailing!, style: TextStyle(color: StatusColors.of(context).muted, fontSize: 13)),
      ],
    ),
  );
}

class _BillsAndLoans extends ConsumerWidget {
  const _BillsAndLoans({required this.ledger, required this.today});

  final Ledger ledger;
  final DateTime today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = StatusColors.of(context);
    final period = Period.of(today);
    final bills = ledger.unpaidFixedBills(period);
    final loans = ledger.openLoans();

    String dueChip(int due) {
      final date = DateTime(period.year, period.month, due.clamp(1, period.daysInMonth));
      final days = date.difference(DateTime(today.year, today.month, today.day)).inDays;
      return days < 0
          ? 'overdue'
          : days == 0
          ? 'today'
          : 'due ${date.day} ${DateFormat.MMM().format(date)}';
    }

    String loanTitle(Loan loan) => switch (loan.kind) {
      LoanKind.ownSavings => 'From ${ledger.funds[loan.fundId]?.name ?? 'savings'}',
      _ => ledger.accounts[loan.personAccountId]?.name ?? 'Loan',
    };

    return DeskColumn(
      title: 'Bills & loans',
      children: [
        if (bills.isEmpty)
          DeskCard(
            padding: const EdgeInsets.all(12),
            child: Text(
              'Every fixed bill is paid this month.',
              style: TextStyle(color: status.good),
            ),
          ),
        for (final b in bills)
          DeskCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        b.category.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (b.category.dueDay case final due?)
                      StatusChip(
                        dueChip(due),
                        tone: dueChip(due) == 'overdue' || dueChip(due) == 'today'
                            ? ChipTone.bad
                            : ChipTone.warn,
                      ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: Money(
                        b.remaining,
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                      ),
                    ),
                    FilledButton(
                      onPressed: () => showPayBills(context, ref, ledger, [b]),
                      child: const Text('Pay'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        for (final l in loans)
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => openScreen(context, LoanScreen(loanId: l.loan.id)),
            child: DeskCard(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 4,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          loanTitle(l.loan),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      StatusChip(switch (l.loan.kind) {
                        LoanKind.lent => 'Lent',
                        LoanKind.borrowed => 'Borrowed',
                        LoanKind.ownSavings => 'Open',
                      }, tone: l.loan.kind == LoanKind.lent ? ChipTone.good : ChipTone.warn),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(switch (l.loan.kind) {
                          LoanKind.lent => 'owes you',
                          LoanKind.borrowed => 'you owe',
                          LoanKind.ownSavings => 'owed back to your savings',
                        }, style: TextStyle(color: status.muted, fontSize: 13)),
                      ),
                      Money(
                        l.remaining,
                        color: l.loan.kind == LoanKind.lent ? status.good : null,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// The phone's Quick add, always open: type the amount, pick a category,
/// Enter saves, and it is ready for the next one.
class _QuickAddPanel extends StatelessWidget {
  const _QuickAddPanel();

  @override
  Widget build(BuildContext context) {
    final status = StatusColors.of(context);
    return DeskCard(
      padding: const EdgeInsets.fromLTRB(2, 16, 2, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Text('QUICK ADD', style: _label(status)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Type the amount · Enter saves',
                    textAlign: TextAlign.end,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: status.muted, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          const QuickAddSheet(embedded: true),
        ],
      ),
    );
  }
}

class _Recent extends StatelessWidget {
  const _Recent({required this.ledger});

  final Ledger ledger;

  @override
  Widget build(BuildContext context) {
    final status = StatusColors.of(context);
    final recent = [...ledger.entries]
      ..sort((a, b) {
        final byDate = b.date.compareTo(a.date);
        return byDate != 0 ? byDate : b.id.compareTo(a.id);
      });
    return DeskCard(
      padding: const EdgeInsets.fromLTRB(10, 14, 10, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                Expanded(child: Text('RECENT', style: _label(status))),
                TextButton(
                  onPressed: () => openScreen(context, const EntriesScreen()),
                  child: const Text('All entries'),
                ),
              ],
            ),
          ),
          for (final e in recent.take(6)) EntryTile(ledger: ledger, entry: e),
        ],
      ),
    );
  }
}
