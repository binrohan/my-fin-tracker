import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../core/money.dart';
import '../../core/period.dart';
import '../../ui/forms.dart';
import '../../ui/widgets.dart';

/// "Fill your pots as planned": the month's salary is here but its pots
/// were never filled (split switched off, or skipped). Moves the plan's
/// amounts from This month into each pot in one go, or stops asking.
Future<void> showFillPots(BuildContext context) => showModalBottomSheet(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => const _FillPotsSheet(),
);

class _FillPotsSheet extends ConsumerWidget {
  const _FillPotsSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ledger = ref.watch(ledgerProvider).value;
    final today = ref.watch(todayProvider);
    if (ledger == null) return const SizedBox(height: 200);
    final fill = ledger.potsToFill(today);
    if (fill == null) {
      return const SheetBody(title: 'Pots filled', children: [Text('Nothing left to fill.')]);
    }
    final status = StatusColors.of(context);
    final month = Period.of(today);
    final from = fill.from;
    final available = ledger.cell(from.account, from.fund);
    final total = fill.plan.total;
    final income = ledger.categories[fill.income.categoryId]?.name ?? 'Salary';
    final where = ledger.accounts[from.account]?.name ?? 'the bank';

    return SheetBody(
      title: 'Fill pots for ${month.label}',
      children: [
        Text(
          'Your $income is here but its pots were not filled. This moves the '
          "${month.label.split(' ').first} plan's amounts out of This month ($where).",
          style: TextStyle(color: status.muted),
        ),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: status.sunk, borderRadius: BorderRadius.circular(12)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 4,
            children: [
              for (final i in fill.plan.items)
                AmountRow(
                  ledger.funds[i.fundId]?.name ?? 'Pot',
                  i.amount,
                  detail: i.accountId == null || i.accountId == from.account
                      ? null
                      : 'to ${ledger.accounts[i.accountId]?.name}',
                ),
              AmountRow('To pots', total, total: true),
              AmountRow('Left in This month ($where)', available - total),
            ],
          ),
        ),
        if (available < total)
          Text(
            'Only ${formatTaka(available)} is in This month at $where: it would go below zero.',
            style: TextStyle(color: status.warn),
          ),
        FilledButton(
          onPressed: () async {
            await ref.read(repositoryProvider).fillPots(month, fill.plan, today, from);
            if (!context.mounted) return;
            Navigator.pop(context);
            showSnack(context, '${formatTaka(total)} moved to your pots');
          },
          child: Text('Fill pots ${formatTaka(total)}'),
        ),
        TextButton(
          onPressed: () async {
            await ref.read(repositoryProvider).skipFillPots(month);
            if (!context.mounted) return;
            Navigator.pop(context);
          },
          child: Text('Not this month'),
        ),
      ],
    );
  }
}
