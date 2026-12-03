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
/// what was added each month, then every pot and goal as a card.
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
            LayoutBuilder(
              builder: (context, c) {
                final cols = c.maxWidth >= 1200 ? 3 : (c.maxWidth >= 760 ? 2 : 1);
                final cards = [
                  for (final f in savings) _PotCard(ledger: ledger, fund: f, period: period),
                  for (final g in active)
                    _PotCard(ledger: ledger, fund: g.fund, period: period, goal: g),
                ];
                return Wrap(
                  spacing: 16,
                  runSpacing: 16,
                  children: [
                    for (final card in cards)
                      SizedBox(width: (c.maxWidth - 16 * (cols - 1)) / cols, child: card),
                  ],
                );
              },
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

class _PotCard extends StatelessWidget {
  const _PotCard({required this.ledger, required this.fund, required this.period, this.goal});

  final Ledger ledger;
  final Fund fund;
  final Period period;
  final GoalStatus? goal;

  @override
  Widget build(BuildContext context) {
    final status = StatusColors.of(context);
    final g = goal;
    final added = ledger.movedInto(fund.id, period);
    final owed = ledger.owedToFund(fund.id);
    final lent = ledger.fundBalance(fund.id, liquidOnly: false) - ledger.fundBalance(fund.id);
    final amount = g?.saved ?? ledger.fundBalance(fund.id);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => openScreen(context, FundScreen(fundId: fund.id)),
      child: DeskCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    fund.name,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
                if (g != null && g.target > 0)
                  StatusChip(
                    g.reached
                        ? 'Reached'
                        : g.onTrack
                        ? 'On track'
                        : 'Behind',
                    tone: g.reached || g.onTrack ? ChipTone.good : ChipTone.warn,
                  ),
              ],
            ),
            Money(amount, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
            if (g != null && g.target > 0) ...[
              Bar(math.min(g.progress, 1), color: g.onTrack || g.reached ? null : status.warn),
              Text(
                '${(g.progress * 100).round()}% of ${formatTaka(g.target)}'
                '${g.neededPerMonth == null ? '' : ' · needs ${formatTaka(g.neededPerMonth!)} a month'}',
                style: TextStyle(color: status.muted, fontSize: 13),
              ),
            ],
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  added == 0
                      ? 'Nothing added this month'
                      : '${formatTaka(added, showPlus: true)} this month',
                  style: TextStyle(color: added > 0 ? status.good : status.muted, fontSize: 13),
                ),
                if (owed > 0) StatusChip('${formatTaka(owed)} owed back', tone: ChipTone.warn),
                if (lent > 0) StatusChip('${formatTaka(lent)} lent out', tone: ChipTone.accent),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
