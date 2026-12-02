import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../app/cloud.dart';
import '../../data/auto_backup.dart';
import '../../data/cloud_sync.dart';
import 'cloud_setup_screen.dart';
import '../../data/backup.dart';
import '../../ledger/ledger.dart';
import '../../ledger/reminders.dart';
import '../../ui/forms.dart';
import '../../ui/widgets.dart';

const lastBackupSetting = 'last_backup_at';

class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (!ref.read(cloudSyncProvider).loaded) {
      Future.microtask(() => ref.read(cloudSyncProvider.notifier).load()).catchError((_) {});
    }
  }

  Future<void> _run(Future<void> Function() task) async {
    setState(() => _busy = true);
    try {
      await task();
    } on BackupException catch (e) {
      if (mounted) showSnack(context, e.message);
    } catch (e) {
      if (mounted) showSnack(context, 'Something went wrong: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<(String, Uint8List)> _export() async {
    final now = DateTime.now();
    final bytes = await Backup.export(
      ref.read(databaseProvider),
      now: now,
      receipts: await ref.read(receiptStoreProvider.future),
    );
    return (Backup.fileName(now), bytes);
  }

  Future<void> _markBackedUp() =>
      ref.read(repositoryProvider).setSetting(lastBackupSetting, DateTime.now().toIso8601String());

  Future<void> _saveToPhone() => _run(() async {
    final (name, bytes) = await _export();
    final uri = await FilePicker.saveFile(fileName: name, bytes: bytes);
    if (uri == null) return;
    await _markBackedUp();
    if (mounted) showSnack(context, 'Backup saved: $name');
  });

  Future<void> _share() => _run(() async {
    final (name, bytes) = await _export();
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(bytes, name: name, mimeType: 'application/octet-stream')],
        fileNameOverrides: [name],
        subject: 'My Fin Tracker backup',
      ),
    );
    if (result.status == ShareResultStatus.success) await _markBackedUp();
  });

  Future<void> _restore() => _run(() async {
    final files = await FilePicker.pickFiles(dialogTitle: 'Choose a backup (.mft)');
    if (files.isEmpty) return;
    await _restoreContents(Backup.read(await files.single.readAsBytes()));
  });

  /// Asks, then replaces everything with [contents].
  Future<void> _restoreContents(BackupContents contents) async {
    if (!mounted) return;
    final m = contents.manifest;
    final ok = await confirm(
      context,
      title: 'Replace all data with this backup?',
      body:
          'Backup from ${DateFormat.yMMMd().add_jm().format(m.createdAt)}\n'
          '${contents.count('entries')} entries · ${contents.count('accounts')} accounts · '
          '${contents.count('loans')} loans'
          '${contents.receipts.isEmpty ? '' : ' · ${contents.receipts.length} receipt photos'}\n\n'
          'Everything now in the app will be replaced. Back up first if you are unsure.',
      action: 'Restore',
      destructive: true,
    );
    if (!ok) return;
    await Backup.restore(
      ref.read(databaseProvider),
      contents,
      receipts: await ref.read(receiptStoreProvider.future),
    );
    if (mounted) showSnack(context, 'Backup restored');
    // The restored data is the one to keep in the cloud too.
    await ref.read(cloudSyncProvider.notifier).restored();
  }

  // ------------------------------------------------------- Cloud (Supabase)

  Future<void> _restoreFromCloud() => _run(() async {
    final cloud = ref.read(cloudSyncProvider.notifier);
    final points = await cloud.restorePoints();
    if (!mounted) return;
    if (points.isEmpty) {
      showSnack(context, 'Nothing in the cloud yet');
      return;
    }
    final point = await showDialog<CloudRestorePoint>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Restore from the cloud'),
        children: [
          for (final p in points)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, p),
              child: Text(_pointLabel(p)),
            ),
        ],
      ),
    );
    if (point == null || !mounted) return;
    await _restoreContents(await cloud.open(point));
  });

  static String _pointLabel(CloudRestorePoint p) {
    final when = DateFormat.yMMMd().add_jm();
    if (p.cloudBook case final b?) {
      return 'Synced copy · ${b.label}\n${when.format(b.syncedAt.toLocal())} · '
          '${b.counts['entries'] ?? 0} entries';
    }
    return 'Weekly backup · ${bookLabel(p.book)}\n'
        '${p.at == null ? p.key!.split('/').last : when.format(p.at!)} · '
        '${(p.size / 1024).toStringAsFixed(0)} KB';
  }

  Future<void> _keepPhoneData() async {
    final ok = await confirm(
      context,
      title: 'Replace the cloud copy with this device\'s data?',
      body:
          'The synced copy in the cloud becomes what is on this device now; your other '
          'devices load it the next time they open. Weekly backups already in the cloud stay, '
          'and can still be restored.',
      action: 'Use this device\'s data',
      destructive: true,
    );
    if (!ok) return;
    await ref.read(cloudSyncProvider.notifier).syncNow(force: true);
  }

  Future<void> _useCloudCopy() async {
    final ok = await confirm(
      context,
      title: 'Load the cloud copy on this device?',
      body:
          'This device\'s data is replaced by the copy in the cloud. A backup of this device\'s '
          'data is saved first (Automatic backup), so nothing is lost.',
      action: 'Use the cloud copy',
      destructive: true,
    );
    if (!ok) return;
    await _run(() async {
      await ref.read(cloudSyncProvider.notifier).useCloudCopy();
      if (mounted) showSnack(context, 'Cloud copy loaded');
    });
  }

  Future<void> _cloudOff() async {
    final ok = await confirm(
      context,
      title: 'Stop syncing to the cloud?',
      body:
          'This phone forgets the database password and storage keys. Your data in the cloud '
          'stays there and can be restored after connecting again.',
      action: 'Stop',
    );
    if (!ok) return;
    await ref.read(cloudSyncProvider.notifier).turnOff();
  }

  Widget _cloudCard(CloudStatus cloud, StatusColors status) {
    final when = DateFormat.yMMMd().add_jm();
    final s = cloud.state;
    final remote = cloud.remote;
    final (chip, tone) = !cloud.on
        ? ('Off', ChipTone.warn)
        : cloud.busy
        ? ('Syncing', ChipTone.good)
        : cloud.blocked
        ? ('Needs you', ChipTone.bad)
        : cloud.error != null
        ? ('Not synced', ChipTone.warn)
        : ('On', ChipTone.good);
    final blockedText = switch (cloud.outcome) {
      SyncOutcome.blockedEmpty =>
        'This phone has no entries, but the cloud copy has '
            '${remote?.counts['entries'] ?? 0}. Restore it, or nothing is sent.',
      SyncOutcome.blockedOtherPhone =>
        '${s.lastSyncAt == null ? 'The cloud already has data' : 'Both this device and the cloud changed since the last sync'}'
            '${remote == null ? '' : ' (${remote.deviceName.isEmpty ? 'another device' : remote.deviceName}, '
                      '${when.format(remote.syncedAt.toLocal())}, ${remote.counts['entries'] ?? 0} entries)'}. '
            'Choose which data to keep. Nothing is sent until you do.',
      SyncOutcome.blockedNewerApp =>
        'The cloud copy was made by a newer version of the app. Update the app to keep syncing.',
      _ => null,
    };
    return SectionCard(
      children: [
        Row(
          children: [
            const Expanded(child: Label('Cloud (Supabase)')),
            if (cloud.loaded) StatusChip(chip, tone: tone),
          ],
        ),
        Text(
          !cloud.on
              ? 'Keep a copy of your data in your own Supabase project: synced while the app is '
                    'open, receipt photos and a weekly backup in Supabase Storage. Restore it on '
                    'a new phone.'
              : [
                  s.lastSyncAt == null
                      ? 'Not synced yet'
                      : 'Synced ${when.format(s.lastSyncAt!.toLocal())} · ${s.rows} records',
                  if (cloud.config!.hasStorage)
                    s.lastCloudBackupAt == null
                        ? 'Weekly backup: not made yet'
                        : 'Weekly backup: ${when.format(s.lastCloudBackupAt!)} · keeps the newest 8'
                  else
                    'No storage: photos and weekly backups are not in the cloud',
                  'Syncs only while the app is open',
                ].join('\n'),
          style: TextStyle(color: status.muted, fontSize: 13),
        ),
        if (blockedText != null) Text(blockedText, style: TextStyle(color: status.bad)),
        if (cloud.error != null) Text(cloud.error!, style: TextStyle(color: status.warn)),
        if (!cloud.on)
          FilledButton.icon(
            onPressed: _busy || !cloud.loaded ? null : _openSetup,
            icon: const Icon(Icons.cloud_outlined),
            label: const Text('Connect Supabase'),
          )
        else if (cloud.outcome == SyncOutcome.blockedEmpty ||
            cloud.outcome == SyncOutcome.blockedOtherPhone) ...[
          FilledButton.icon(
            onPressed: _busy || cloud.busy ? null : _useCloudCopy,
            icon: const Icon(Icons.cloud_download_outlined),
            label: const Text('Use the cloud copy'),
          ),
          OutlinedButton.icon(
            onPressed: _busy || cloud.busy ? null : _keepPhoneData,
            icon: const Icon(Icons.devices),
            label: const Text('Use this device\'s data'),
          ),
        ] else
          FilledButton.icon(
            onPressed: _busy || cloud.busy
                ? null
                : () => ref.read(cloudSyncProvider.notifier).syncNow(),
            icon: const Icon(Icons.sync),
            label: const Text('Sync now'),
          ),
        if (cloud.on)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!cloud.blocked)
                OutlinedButton.icon(
                  onPressed: _busy || cloud.busy ? null : _restoreFromCloud,
                  icon: const Icon(Icons.cloud_download_outlined),
                  label: const Text('Restore from cloud'),
                ),
              if (cloud.config!.hasStorage && !cloud.blocked)
                OutlinedButton.icon(
                  onPressed: _busy || cloud.busy
                      ? null
                      : () => _run(() async {
                          await ref.read(cloudSyncProvider.notifier).backupNow();
                          if (mounted) showSnack(context, 'Backup saved to the cloud');
                        }),
                  icon: const Icon(Icons.cloud_upload_outlined),
                  label: const Text('Back up to cloud now'),
                ),
              TextButton(onPressed: _busy ? null : _openSetup, child: const Text('Settings')),
              TextButton(onPressed: _busy ? null : _cloudOff, child: const Text('Turn off')),
            ],
          ),
      ],
    );
  }

  Future<void> _openSetup() =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CloudSetupScreen()));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Backup & restore')),
      body: LedgerBuilder(
        builder: (context, ledger) {
          final status = StatusColors.of(context);
          final last = DateTime.tryParse(ledger.settings[lastBackupSetting] ?? '');
          final days = last == null ? null : DateTime.now().difference(last).inDays;

          return PageList(
            children: [
              SectionCard(
                children: [
                  Row(
                    children: [
                      const Expanded(child: Label('Last backup')),
                      if (days == null)
                        const StatusChip('Never', tone: ChipTone.bad)
                      else
                        StatusChip(
                          days == 0 ? 'Today' : '$days days ago',
                          tone: days <= 7 ? ChipTone.good : ChipTone.warn,
                        ),
                    ],
                  ),
                  Text(
                    last == null
                        ? 'Your data is only on this phone. Make a backup and keep it somewhere else.'
                        : DateFormat.yMMMEd().add_jm().format(last),
                  ),
                ],
              ),
              SectionCard(
                children: [
                  const Label('Make a backup'),
                  Text(
                    'One .mft file with all your data. Save it to the phone, or share it to '
                    'Telegram, email or a computer. Keep a copy off the phone.',
                    style: TextStyle(color: status.muted),
                  ),
                  FilledButton.icon(
                    onPressed: _busy ? null : _saveToPhone,
                    icon: const Icon(Icons.save_alt),
                    label: const Text('Save backup to phone'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _share,
                    icon: const Icon(Icons.share_outlined),
                    label: const Text('Share backup'),
                  ),
                ],
              ),
              _AutoBackupCard(ledger: ledger),
              _cloudCard(ref.watch(cloudSyncProvider), status),
              SectionCard(
                children: [
                  const Label('Restore or move to a new phone'),
                  Text(
                    'Install the app on the new phone, then pick the .mft file here. '
                    'The file is checked before anything is replaced.',
                    style: TextStyle(color: status.muted),
                  ),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _restore,
                    icon: const Icon(Icons.restore),
                    label: const Text('Restore from file'),
                  ),
                ],
              ),
              if (_busy) const LinearProgressIndicator(),
            ],
          );
        },
      ),
    );
  }
}

/// The weekly automatic backup: on or off, where, and sharing the newest.
class _AutoBackupCard extends ConsumerWidget {
  const _AutoBackupCard({required this.ledger});

  final Ledger ledger;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = StatusColors.of(context);
    final on = ledger.settings[autoBackupOffSetting] != 'true';
    final last = DateTime.tryParse(ledger.settings[autoBackupSetting] ?? '');
    return SectionCard(
      children: [
        const Label('Automatic backup'),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Every week'),
          subtitle: Text(
            last == null
                ? 'Made when you open the app; keeps the newest 8'
                : 'Last: ${DateFormat.yMMMd().add_jm().format(last)} · keeps the newest 8',
          ),
          value: on,
          onChanged: (v) =>
              ref.read(repositoryProvider).setSetting(autoBackupOffSetting, v ? 'false' : 'true'),
        ),
        Text(
          'Saved inside the app\'s own folder on this phone (Android/data). They survive '
          'updates but not uninstalling, so share one off the phone now and then.',
          style: TextStyle(color: status.muted, fontSize: 13),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.backup_outlined),
              label: const Text('Back up now'),
              onPressed: () async {
                final file = await AutoBackup(
                  ref.read(databaseProvider),
                  receipts: await ref.read(receiptStoreProvider.future),
                ).run(folder: await AutoBackup.defaultFolder());
                if (context.mounted) showSnack(context, 'Saved ${file.uri.pathSegments.last}');
              },
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.share_outlined),
              label: const Text('Share newest'),
              onPressed: () async {
                final files = await AutoBackup.list(await AutoBackup.defaultFolder());
                if (files.isEmpty) {
                  if (context.mounted) showSnack(context, 'No automatic backup yet');
                  return;
                }
                final file = files.first;
                await SharePlus.instance.share(
                  ShareParams(
                    files: [XFile(file.path, mimeType: 'application/octet-stream')],
                    subject: 'My Fin Tracker backup',
                  ),
                );
              },
            ),
          ],
        ),
      ],
    );
  }
}
