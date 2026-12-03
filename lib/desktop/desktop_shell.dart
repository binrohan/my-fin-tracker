import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/theme.dart';
import '../app/update_ui.dart';
import '../features/quick_add/quick_add_sheet.dart';
import '../ui/forms.dart';
import 'desktop_settings.dart';

/// The desktop frame: a slim rail on the left (the phone's four tabs and the
/// green + on top, Settings at the bottom) and the page beside it.
/// Ctrl+N opens Quick add anywhere.
class DesktopShell extends ConsumerWidget {
  const DesktopShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  /// Icon, selected icon, label and the router branch it opens.
  static const _tabs = [
    (Icons.home_outlined, Icons.home, 'Home', 0),
    (Icons.receipt_long_outlined, Icons.receipt_long, 'Spend', 1),
    (Icons.trending_up_outlined, Icons.trending_up, 'Income', 5),
    (Icons.savings_outlined, Icons.savings, 'Save', 2),
    (Icons.handshake_outlined, Icons.handshake, 'Loans', 4),
    (Icons.more_horiz, Icons.more_horiz, 'More', 3),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final status = StatusColors.of(context);

    Widget item(
      IconData icon,
      IconData selectedIcon,
      String label,
      bool selected,
      VoidCallback tap,
    ) => Tooltip(
      message: label,
      waitDuration: const Duration(milliseconds: 600),
      child: InkWell(
        onTap: tap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 76,
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: selected ? scheme.primaryContainer : null,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            spacing: 2,
            children: [
              Icon(
                selected ? selectedIcon : icon,
                color: selected ? scheme.onPrimaryContainer : status.muted,
              ),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  color: selected ? scheme.onPrimaryContainer : status.muted,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final rail = Container(
      width: 96,
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(right: BorderSide(color: status.line)),
      ),
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Column(
        spacing: 6,
        children: [
          const UpdateRailItem(),
          Tooltip(
            message: 'Add · Ctrl+N',
            child: SizedBox(
              width: 56,
              height: 56,
              child: FilledButton(
                onPressed: () => showQuickAdd(context),
                style: FilledButton.styleFrom(
                  padding: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                child: const Icon(Icons.add, size: 30),
              ),
            ),
          ),
          const SizedBox(height: 12),
          for (final (icon, selectedIcon, label, branch) in _tabs)
            item(
              icon,
              selectedIcon,
              label,
              shell.currentIndex == branch,
              () => shell.goBranch(branch, initialLocation: shell.currentIndex == branch),
            ),
          const Spacer(),
          item(
            Icons.settings_outlined,
            Icons.settings,
            'Settings',
            false,
            () => openScreen(context, const DesktopSettingsScreen()),
          ),
        ],
      ),
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () => showQuickAdd(context),
        const SingleActivator(LogicalKeyboardKey.keyD, control: true, shift: true): () =>
            toggleDarkMode(context, ref),
      },
      child: Scaffold(
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            rail,
            Expanded(child: shell),
          ],
        ),
      ),
    );
  }
}

/// A phone screen on a wide window: kept at a comfortable reading width in
/// the middle instead of stretched across the screen.
class DesktopPage extends StatelessWidget {
  const DesktopPage({super.key, required this.child, this.maxWidth = 880});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Theme.of(context).scaffoldBackgroundColor,
    child: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    ),
  );
}
