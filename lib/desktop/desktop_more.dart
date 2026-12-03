import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/providers.dart';
import '../app/theme.dart';
import '../core/money.dart';
import '../data/default_data.dart';
import '../features/buying/buying_screen.dart';
import '../features/cash/cash_screen.dart';
import '../features/entries/entries_screen.dart';
import '../features/home/month_tasks.dart';
import '../features/income/income_screen.dart';
import '../features/investments/investments_screen.dart';
import '../features/more/backup_screen.dart';
import '../features/more/more_screen.dart';
import '../features/plan/monthly_plan_screen.dart';
import '../features/reports/reports_screen.dart';
import '../features/setup/accounts_screen.dart';
import '../features/setup/starting_balances_screen.dart';
import '../features/tools/afford_screen.dart';
import '../features/tools/tax_screen.dart';
import '../features/tools/zakat_screen.dart';
import '../features/trackers/trackers_screen.dart';
import '../ledger/insights.dart';
import '../ui/forms.dart';
import '../ui/widgets.dart';
import 'desktop_settings.dart';
import 'desktop_widgets.dart';

/// More on a computer: everything else as tiles in groups, instead of one
/// long list. Example data and Delete all stay on the phone: with sync on,
/// they would replace your real data everywhere.
class DesktopMore extends ConsumerWidget {
  const DesktopMore({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = StatusColors.of(context);
    return LedgerBuilder(
      builder: (context, ledger) {
        final chargeBp =
            int.tryParse(ledger.setting(borrowChargeSetting, '$defaultBorrowChargeBp')) ??
            defaultBorrowChargeBp;
        final leftover = ledger.setting(leftoverSetting, leftoverCarry) == leftoverToSavings
            ? 'Move to savings'
            : 'Carry forward to next month';

        Widget tile(IconData icon, String title, String subtitle, Widget screen) => InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => openScreen(context, screen),
          child: DeskCard(
            child: Row(
              spacing: 14,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: Theme.of(context).colorScheme.onPrimaryContainer),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: status.muted, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: status.muted),
              ],
            ),
          ),
        );

        Widget group(String title, List<Widget> tiles) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Label(title),
            LayoutBuilder(
              builder: (context, c) {
                final cols = c.maxWidth >= 1100 ? 3 : (c.maxWidth >= 700 ? 2 : 1);
                final w = (c.maxWidth - 14 * (cols - 1)) / cols;
                return Wrap(
                  spacing: 14,
                  runSpacing: 14,
                  children: [for (final t in tiles) SizedBox(width: w, child: t)],
                );
              },
            ),
          ],
        );

        return DeskPage(
          header: const DeskHeader(title: 'More', subtitle: 'Set-up, reports, tools and rules'),
          children: [
            group('Reports & tools', [
              tile(
                Icons.trending_up,
                'Income',
                'All money in, July–June, against last year',
                const IncomeScreen(),
              ),
              tile(
                Icons.picture_as_pdf_outlined,
                'Reports & export',
                'Monthly and annual PDF, CSV for Excel',
                const ReportsScreen(),
              ),
              tile(
                Icons.list_alt,
                'All entries',
                'See, edit or delete anything you entered',
                const EntriesScreen(),
              ),
              tile(
                Icons.shopping_cart_checkout,
                'Can I afford it?',
                'A price against this month and your savings',
                const AffordScreen(),
              ),
              tile(
                Icons.volunteer_activism_outlined,
                'Zakat',
                'On savings, investments, gold and silver',
                const ZakatScreen(),
              ),
              tile(
                Icons.account_balance_outlined,
                'Income tax',
                'Estimate for the July–June income year',
                const TaxScreen(),
              ),
            ]),
            group('Set up', [
              tile(
                Icons.pie_chart_outline,
                'Monthly plan',
                'Income types, how it is split, budgets',
                const MonthlyPlanScreen(),
              ),
              tile(
                Icons.account_balance_wallet_outlined,
                'Accounts & pots',
                'Bank, cash, wallets, savings, goals',
                const AccountsScreen(),
              ),
              tile(
                Icons.flag_circle_outlined,
                'Starting balances',
                'What you had on the day you began',
                const StartingBalancesScreen(),
              ),
              tile(
                Icons.savings_outlined,
                'Investments',
                'DPS, FDR, savings certificates, shares',
                const InvestmentsScreen(),
              ),
              tile(
                Icons.shopping_bag_outlined,
                'Buying',
                'Major purchases and warranties',
                const BuyingScreen(),
              ),
              tile(
                Icons.flag_outlined,
                'Trackers',
                'Projects and countdown budgets',
                const TrackersScreen(),
              ),
              tile(
                Icons.payments_outlined,
                'Cash drawer',
                'Cash by sector, count notes',
                const CashScreen(),
              ),
            ]),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 20,
              children: [
                Expanded(
                  child: SectionCard(
                    children: [
                      const Label('Rules'),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.percent),
                        title: const Text('Charge when borrowing from savings'),
                        subtitle: Text('${formatPercentBp(chargeBp)} of the amount'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => MoreScreen.editCharge(context, ref, chargeBp),
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.event_repeat),
                        title: const Text('Leftover at month end'),
                        subtitle: Text(leftover),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => MoreScreen.editLeftover(context, ref, ledger),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        secondary: const Icon(Icons.insights_outlined),
                        title: const Text('Compare with last month'),
                        subtitle: const Text('On Expenses and in the monthly report'),
                        value: ledger.settings[insightsOffSetting] != 'true',
                        onChanged: (on) =>
                            ref.read(repositoryProvider).setSetting(insightsOffSetting, '${!on}'),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: SectionCard(
                    children: [
                      const Label('This computer'),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.backup_outlined),
                        title: const Text('Backup & restore, cloud sync'),
                        subtitle: const Text('Backups, Supabase, restore'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => openScreen(context, const BackupScreen()),
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.settings_outlined),
                        title: const Text('Settings'),
                        subtitle: const Text('Dark mode, colour, lock, updates'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => openScreen(context, const DesktopSettingsScreen()),
                      ),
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
