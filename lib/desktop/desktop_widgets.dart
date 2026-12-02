import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/cloud.dart';
import '../app/theme.dart';
import '../features/more/backup_screen.dart';
import '../ui/forms.dart';
import 'desktop_settings.dart';

/// The sync state at the top right of a desktop page: "Synced today, 14:32".
/// Click to sync now, or to see why it needs you.
class SyncButton extends ConsumerWidget {
  const SyncButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = StatusColors.of(context);
    final cloud = ref.watch(cloudSyncProvider);
    final last = cloud.state.lastSyncAt?.toLocal();
    final (text, fg, bg, icon) = !cloud.loaded || !cloud.on
        ? ('Cloud off', status.muted, status.sunk, Icons.cloud_off_outlined)
        : cloud.busy
        ? ('Syncing…', status.good, status.goodSoft, Icons.sync)
        : cloud.blocked
        ? ('Needs you', status.bad, status.badSoft, Icons.sync_problem)
        : cloud.error != null
        ? ('Not synced', status.warn, status.warnSoft, Icons.sync_problem)
        : last == null
        ? ('Not synced yet', status.warn, status.warnSoft, Icons.sync)
        : ('Synced ${syncedWhen(last, DateTime.now())}', status.good, status.goodSoft, Icons.sync);
    final openBackup = !cloud.on || cloud.blocked;
    return Tooltip(
      message: openBackup ? 'Open Backup & restore' : (cloud.error ?? 'Click to sync now'),
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: cloud.busy
              ? null
              : openBackup
              ? () => openScreen(context, const BackupScreen())
              : () => ref.read(cloudSyncProvider.notifier).syncNow(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                Icon(icon, size: 18, color: fg),
                Text(
                  text,
                  style: TextStyle(color: fg, fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A white card on the desktop pages (rounded, thin border).
class DeskCard extends StatelessWidget {
  const DeskCard({super.key, required this.child, this.color, this.padding, this.border});

  final Widget child;
  final Color? color;
  final EdgeInsetsGeometry? padding;
  final Color? border;

  @override
  Widget build(BuildContext context) => Material(
    // Material, not a coloured box, so list rows inside show their ripple.
    color: color ?? Theme.of(context).colorScheme.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: BorderSide(
        color: border ?? StatusColors.of(context).line,
        width: border == null ? 1 : 2,
      ),
    ),
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: padding ?? const EdgeInsets.fromLTRB(18, 16, 18, 16), child: child),
  );
}

/// A column of cards on a sunk background ("This month", "Floating"…).
class DeskColumn extends StatelessWidget {
  const DeskColumn({super.key, required this.title, this.trailing, required this.children});

  final String title;
  final String? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final status = StatusColors.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: status.sunk, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                if (trailing != null)
                  Text(trailing!, style: TextStyle(color: status.muted, fontSize: 13)),
              ],
            ),
          ),
          ...children,
        ],
      ),
    );
  }
}
