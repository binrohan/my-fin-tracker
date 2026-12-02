import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../app/appearance.dart';
import '../app/cloud.dart';
import '../app/integrations.dart';
import '../app/providers.dart';
import '../app/theme.dart';
import '../core/device.dart';
import '../data/ledger_repository.dart';
import '../features/more/backup_screen.dart';
import '../features/plan/monthly_plan_screen.dart';
import '../features/setup/accounts_screen.dart';
import '../ui/forms.dart';
import '../ui/widgets.dart';
import 'desktop_widgets.dart';

/// Dark mode and the rest of the look, this computer's lock, sync, and links
/// to the money settings. Look and lock are this computer's own: they don't
/// change your phone.
class DesktopSettingsScreen extends ConsumerWidget {
  const DesktopSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = StatusColors.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: LedgerBuilder(
        builder: (context, ledger) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(32, 8, 32, 40),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 20,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Money settings sync to all your devices · Appearance and lock are for '
                      'this computer only',
                      style: TextStyle(color: status.muted),
                    ),
                  ),
                  const SyncButton(),
                ],
              ),
              LayoutBuilder(
                builder: (context, c) {
                  final left = [
                    const _AppearanceCard(),
                    _ComputerCard(lockOn: ledger.settings[appLockSetting] == 'true'),
                  ];
                  const right = [_SyncCard(), _MoneySettingsCard()];
                  if (c.maxWidth < 900) {
                    return Column(spacing: 20, children: [...left, ...right]);
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 20,
                    children: [
                      Expanded(child: Column(spacing: 20, children: left)),
                      Expanded(child: Column(spacing: 20, children: right)),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Turns dark mode on or off for this computer (also Ctrl+Shift+D).
Future<void> toggleDarkMode(BuildContext context, WidgetRef ref) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return ref
      .read(repositoryProvider)
      .setSetting(Appearance.modeKey, (dark ? ThemeMode.light : ThemeMode.dark).name);
}

class _AppearanceCard extends ConsumerWidget {
  const _AppearanceCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = ref.watch(appearanceProvider);
    final status = StatusColors.of(context);
    LedgerRepository repo() => ref.read(repositoryProvider);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return SectionCard(
      children: [
        const Label('Appearance'),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Dark mode', style: TextStyle(fontWeight: FontWeight.w600)),
          subtitle: const Text('Easier on the eyes at night · Ctrl+Shift+D'),
          value: dark,
          onChanged: (v) =>
              repo().setSetting(Appearance.modeKey, (v ? ThemeMode.dark : ThemeMode.light).name),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Follow the computer', style: TextStyle(fontWeight: FontWeight.w600)),
          subtitle: const Text('Switch with Windows or Linux light and dark'),
          value: look.mode == ThemeMode.system,
          onChanged: (v) => repo().setSetting(
            Appearance.modeKey,
            (v
                    ? ThemeMode.system
                    : dark
                    ? ThemeMode.dark
                    : ThemeMode.light)
                .name,
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Pure black', style: TextStyle(fontWeight: FontWeight.w600)),
          subtitle: const Text('Black background in dark mode'),
          value: look.pureBlack,
          onChanged: (v) => repo().setSetting(Appearance.pureBlackKey, '$v'),
        ),
        Row(
          children: [
            const Expanded(
              child: Text('Colour', style: TextStyle(fontWeight: FontWeight.w600)),
            ),
            for (final p in AppPalette.values)
              Padding(
                padding: const EdgeInsets.only(left: 10),
                child: Tooltip(
                  message: p.label,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => repo().setSetting(Appearance.paletteKey, p.name),
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: buildTheme(
                          Theme.of(context).brightness,
                          palette: p,
                        ).colorScheme.primary,
                        border: Border.all(
                          color: look.palette == p
                              ? Theme.of(context).colorScheme.onSurface
                              : status.line,
                          width: look.palette == p ? 2 : 1,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _ComputerCard extends ConsumerWidget {
  const _ComputerCard({required this.lockOn});

  final bool lockOn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = StatusColors.of(context);
    final version = ref.watch(packageInfoProvider).value?.version;
    return SectionCard(
      children: [
        const Label('This computer'),
        if (canLock)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('App lock', style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text('Windows Hello when the app opens'),
            value: lockOn,
            onChanged: (v) => ref.read(repositoryProvider).setSetting(appLockSetting, '$v'),
          )
        else
          Text('App lock is not available on Linux.', style: TextStyle(color: status.muted)),
        Text(
          version == null ? 'My Fin Tracker' : 'My Fin Tracker $version',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        Text(ref.watch(deviceNameProvider), style: TextStyle(color: status.muted)),
      ],
    );
  }
}

class _SyncCard extends ConsumerWidget {
  const _SyncCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = StatusColors.of(context);
    final cloud = ref.watch(cloudSyncProvider);
    final last = cloud.state.lastSyncAt?.toLocal();
    return SectionCard(
      children: [
        Row(
          children: [
            const Expanded(child: Label('Sync & backup')),
            StatusChip(cloud.on ? 'On' : 'Off', tone: cloud.on ? ChipTone.good : ChipTone.warn),
          ],
        ),
        Text(
          !cloud.on
              ? 'Cloud sync is off'
              : last == null
              ? 'Not synced yet'
              : 'Last synced ${syncedWhen(last, DateTime.now())}',
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
        if (cloud.on)
          Text(
            '${cloud.config?.describe ?? ''} · ${cloud.state.rows} records',
            style: TextStyle(color: status.muted),
          ),
        if (cloud.error != null) Text(cloud.error!, style: TextStyle(color: status.warn)),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (cloud.on)
              FilledButton(
                onPressed: cloud.busy ? null : () => ref.read(cloudSyncProvider.notifier).syncNow(),
                child: const Text('Sync now'),
              ),
            OutlinedButton(
              onPressed: () => openScreen(context, const BackupScreen()),
              child: const Text('Backup & restore'),
            ),
          ],
        ),
      ],
    );
  }
}

class _MoneySettingsCard extends StatelessWidget {
  const _MoneySettingsCard();

  @override
  Widget build(BuildContext context) {
    final status = StatusColors.of(context);
    Widget link(String title, Widget screen) => ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      trailing: Icon(Icons.chevron_right, color: status.muted),
      onTap: () => openScreen(context, screen),
    );
    return SectionCard(
      children: [
        const Label('Money settings'),
        link('Accounts', const AccountsScreen()),
        link('Monthly plan', const MonthlyPlanScreen()),
        Text(
          'Categories, pots, loans and the other rules are under More.',
          style: TextStyle(color: status.muted, fontSize: 13),
        ),
      ],
    );
  }
}

/// "today, 14:32", "yesterday, 09:10", "3 Dec, 18:00".
String syncedWhen(DateTime at, DateTime now) {
  final day = DateTime(at.year, at.month, at.day);
  final today = DateTime(now.year, now.month, now.day);
  final time = DateFormat.Hm().format(at);
  if (day == today) return 'today, $time';
  if (day == today.subtract(const Duration(days: 1))) return 'yesterday, $time';
  return '${DateFormat('d MMM').format(at)}, $time';
}
