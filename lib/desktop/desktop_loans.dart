import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../app/theme.dart';
import '../core/money.dart';
import '../features/loans/loan_sheets.dart';
import '../features/loans/loans_screen.dart';
import '../ledger/enums.dart';
import '../ledger/ledger.dart';
import '../ui/forms.dart';
import '../ui/widgets.dart';
import 'desktop_widgets.dart';

/// Loans on a computer, apart from savings: what is owed each way, then the
/// open loans in three columns (from your savings, lent to people, borrowed
/// from people) and the closed ones below.
class DesktopLoans extends ConsumerWidget {
  const DesktopLoans({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = StatusColors.of(context);
    return LedgerBuilder(
      builder: (context, ledger) {
        final open = ledger.openLoans();
        List<LoanStatus> of(LoanKind k) => open.where((l) => l.loan.kind == k).toList();
        Poisha left(LoanKind k) => of(k).fold(0, (t, l) => t + l.remaining);
        final closed = ledger.allLoans().where((l) => l.loan.closedAt != null).toList()
          ..sort((a, b) => b.loan.closedAt!.compareTo(a.loan.closedAt!));

        Widget column(String title, LoanKind kind, String empty) => DeskColumn(
          title: title,
          trailing: of(kind).isEmpty ? null : formatTaka(left(kind)),
          children: [
            if (of(kind).isEmpty)
              DeskCard(
                padding: const EdgeInsets.all(14),
                child: Text(empty, style: TextStyle(color: status.muted)),
              ),
            for (final l in of(kind))
              LoanCard(
                ledger: ledger,
                status: l,
                onTap: () => openScreen(context, LoanScreen(loanId: l.loan.id)),
              ),
            TextButton.icon(
              onPressed: () => showNewLoan(context, kind: kind),
              icon: const Icon(Icons.add),
              label: Text(switch (kind) {
                LoanKind.ownSavings => 'Borrow from savings',
                LoanKind.lent => 'Lend to someone',
                LoanKind.borrowed => 'Borrow from someone',
              }),
            ),
          ],
        );

        return DeskPage(
          header: DeskHeader(
            title: 'Loans',
            subtitle: open.isEmpty ? 'No open loans' : '${open.length} open',
            actions: [
              FilledButton.icon(
                onPressed: () => showNewLoan(context),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('New loan'),
              ),
            ],
          ),
          children: [
            DeskStats(
              children: [
                DeskStat(
                  label: 'People owe you',
                  value: formatTaka(left(LoanKind.lent)),
                  detail: '${of(LoanKind.lent).length} open',
                  detailColor: status.good,
                ),
                DeskStat(
                  label: 'You owe people',
                  value: formatTaka(left(LoanKind.borrowed)),
                  detail: '${of(LoanKind.borrowed).length} open',
                  detailColor: left(LoanKind.borrowed) > 0 ? status.warn : null,
                ),
                DeskStat(
                  label: 'Owed back to your savings',
                  value: formatTaka(left(LoanKind.ownSavings)),
                  detail: '${of(LoanKind.ownSavings).length} open',
                  detailColor: left(LoanKind.ownSavings) > 0 ? status.warn : null,
                ),
              ],
            ),
            LayoutBuilder(
              builder: (context, c) {
                final cols = [
                  column(
                    'From your savings',
                    LoanKind.ownSavings,
                    'Nothing borrowed from your pots.',
                  ),
                  column('Lent to people', LoanKind.lent, 'Nobody owes you.'),
                  column('Borrowed from people', LoanKind.borrowed, 'You owe nobody.'),
                ];
                return c.maxWidth < 900
                    ? Column(spacing: 16, children: cols)
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 16,
                        children: [for (final w in cols) Expanded(child: w)],
                      );
              },
            ),
            if (closed.isNotEmpty)
              SectionCard(
                children: [
                  Label('Closed · ${closed.length}'),
                  for (final l in closed.take(20))
                    InkWell(
                      onTap: () => openScreen(context, LoanScreen(loanId: l.loan.id)),
                      child: AmountRow(
                        switch (l.loan.kind) {
                          LoanKind.ownSavings =>
                            'From ${ledger.funds[l.loan.fundId]?.name ?? 'savings'}',
                          _ => ledger.accounts[l.loan.personAccountId]?.name ?? 'Loan',
                        },
                        l.due,
                        detail: 'closed ${DateFormat.yMMMd().format(l.loan.closedAt!)}',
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
