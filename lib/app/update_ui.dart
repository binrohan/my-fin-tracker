import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../core/device.dart';
import 'theme.dart';
import 'update.dart';

/// What's new in the waiting update, and Update now.
Future<void> showUpdateDialog(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const _UpdateDialog());

class _UpdateDialog extends ConsumerWidget {
  const _UpdateDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final u = ref.watch(updateProvider);
    final status = StatusColors.of(context);
    final r = u.latest;
    if (r == null) {
      return AlertDialog(
        title: const Text('My Fin Tracker is up to date'),
        content: Text('Version ${u.current}'),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
      );
    }
    final total = r.files.isEmpty ? 0 : r.files.map((f) => f.size).reduce((a, b) => a > b ? a : b);
    final working = u.state == UpdateState.downloading || u.state == UpdateState.installing;
    return AlertDialog(
      title: Text('Update to ${r.version}'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            Text(
              'You have ${u.current} · released ${DateFormat.yMMMd().format(r.publishedAt.toLocal())}',
              style: TextStyle(color: status.muted),
            ),
            if (r.notes.trim().isNotEmpty)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 220),
                child: SingleChildScrollView(child: Text(r.notes.trim())),
              ),
            Text(
              isAndroid
                  ? 'A backup is made and your data synced first. Then the phone asks to install; '
                        'your data stays.'
                  : 'A backup is made and your data synced first. Then the app closes, updates '
                        'itself and opens again; your data stays.',
              style: TextStyle(color: status.muted, fontSize: 13),
            ),
            if (u.state == UpdateState.downloading && total > 0)
              LinearProgressIndicator(value: u.received / total)
            else if (working)
              const LinearProgressIndicator(),
            if (u.state == UpdateState.launched && isAndroid)
              Text(
                'The installer is open. If you closed it without installing, tap Update now again.',
                style: TextStyle(color: status.muted, fontSize: 13),
              ),
            if (u.error != null) Text(u.error!, style: TextStyle(color: status.warn)),
            if (u.cannotInstall != null)
              Text(u.cannotInstall!, style: TextStyle(color: status.warn, fontSize: 13)),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Later')),
        FilledButton(
          onPressed: working || u.cannotInstall != null
              ? null
              : () => ref.read(updateProvider.notifier).install(),
          child: Text(working ? 'Updating…' : 'Update now'),
        ),
      ],
    );
  }
}

/// Desktop: "Update to x.y" at the top of the side rail, as in Ledger.
class UpdateRailItem extends ConsumerWidget {
  const UpdateRailItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final u = ref.watch(updateProvider);
    if (!u.available) return const SizedBox.shrink();
    final status = StatusColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Tooltip(
        message: 'Update to ${u.latest!.version}',
        child: Material(
          color: status.warnSoft,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => showUpdateDialog(context),
            child: SizedBox(
              width: 76,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  spacing: 2,
                  children: [
                    Icon(Icons.system_update_alt, color: status.warn),
                    Text(
                      'Update',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: status.warn,
                      ),
                    ),
                    Text(u.latest!.version, style: TextStyle(fontSize: 11, color: status.warn)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A line for Settings / About: the version, whether an update waits, and
/// Check now.
class UpdateRow extends ConsumerWidget {
  const UpdateRow({super.key, this.showVersion = true});

  /// Off where the version is already shown (the phone's About card).
  final bool showVersion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final u = ref.watch(updateProvider);
    final status = StatusColors.of(context);
    final checked = u.checkedAt == null ? null : DateFormat.Hm().format(u.checkedAt!);
    final line = u.available
        ? 'Version ${u.latest!.version} is ready'
        : u.state == UpdateState.checking
        ? 'Checking for updates…'
        : u.error != null
        ? u.error!
        : checked == null
        ? 'Updates are checked when the app opens'
        : 'Up to date · checked today, $checked';
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (showVersion)
                Text(
                  'Version ${u.current.isEmpty ? '…' : u.current}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              Text(
                line,
                style: TextStyle(color: u.available ? status.warn : status.muted, fontSize: 13),
              ),
            ],
          ),
        ),
        if (u.available)
          FilledButton(onPressed: () => showUpdateDialog(context), child: const Text('Update'))
        else
          TextButton(
            onPressed: u.busy ? null : () => ref.read(updateProvider.notifier).check(),
            child: const Text('Check now'),
          ),
      ],
    );
  }
}
