import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../app/theme.dart';
import '../core/device.dart';
import '../desktop/desktop_home.dart';
import '../desktop/desktop_loans.dart';
import '../desktop/desktop_more.dart';
import '../desktop/desktop_save.dart';
import '../desktop/desktop_spend.dart';
import '../features/income/income_screen.dart';
import '../features/loans/loans_screen.dart';
import '../desktop/desktop_shell.dart';
import '../features/home/home_screen.dart';
import '../features/quick_add/quick_add_sheet.dart';
import '../features/more/more_screen.dart';
import '../features/save/save_screen.dart';
import '../features/spend/spend_screen.dart';

/// Lets code outside any screen (widget and shortcut taps) open sheets.
final rootNavigatorKey = GlobalKey<NavigatorState>();

final router = GoRouter(
  navigatorKey: rootNavigatorKey,
  initialLocation: '/',
  routes: [
    StatefulShellRoute.indexedStack(
      // A computer gets its own frame and Home; the other tabs are the
      // phone's screens at a readable width.
      builder: (context, state, shell) =>
          isDesktopLayout ? DesktopShell(shell: shell) : AppShell(shell: shell),
      branches: [
        // The phone uses the first four; a computer also has Loans and
        // Income as tabs of their own, and its own page for each.
        for (final (path, phone, desktop) in <(String, Widget, Widget)>[
          ('/', const HomeScreen(), const DesktopHome()),
          ('/spend', const SpendScreen(), const DesktopSpend()),
          ('/save', const SaveScreen(), const DesktopSave()),
          ('/more', const MoreScreen(), const DesktopMore()),
          ('/loans', const LoansScreen(), const DesktopLoans()),
          ('/income', const IncomeScreen(embedded: true), const IncomeScreen(embedded: true)),
        ])
          StatefulShellBranch(
            routes: [GoRoute(path: path, builder: (_, _) => isDesktopLayout ? desktop : phone)],
          ),
      ],
    ),
  ],
);

/// Four tabs with the + button in the middle of the bar.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  static const _tabs = [
    (Icons.home_outlined, Icons.home, 'Home'),
    (Icons.receipt_long_outlined, Icons.receipt_long, 'Spend'),
    (Icons.savings_outlined, Icons.savings, 'Save'),
    (Icons.more_horiz, Icons.more_horiz, 'More'),
  ];

  @override
  Widget build(BuildContext context) {
    Widget tab(int i) {
      final (icon, selectedIcon, label) = _tabs[i];
      final selected = shell.currentIndex == i;
      final color = selected
          ? Theme.of(context).colorScheme.primary
          : StatusColors.of(context).muted;
      return Expanded(
        child: InkWell(
          onTap: () => shell.goBranch(i, initialLocation: selected),
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(selected ? selectedIcon : icon, color: color),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    color: color,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      body: shell,
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      floatingActionButton: FloatingActionButton(
        tooltip: 'Add expense',
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        onPressed: () => showQuickAdd(context),
        child: const Icon(Icons.add, size: 30),
      ),
      bottomNavigationBar: BottomAppBar(
        height: 68,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(children: [tab(0), tab(1), const SizedBox(width: 72), tab(2), tab(3)]),
      ),
    );
  }
}
