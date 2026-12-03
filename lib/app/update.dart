import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../core/device.dart';
import '../data/auto_backup.dart';
import '../data/cloud_sync.dart';
import '../data/updater.dart';
import 'appearance.dart';
import 'cloud.dart';
import 'providers.dart';

enum UpdateState { idle, checking, downloading, installing, launched, error }

class UpdateStatus {
  const UpdateStatus({
    this.state = UpdateState.idle,
    this.current = '',
    this.latest,
    this.checkedAt,
    this.received = 0,
    this.error,
    this.cannotInstall,
  });

  final UpdateState state;
  final String current;

  /// The newest release newer than this one, with a file for this platform.
  final ReleaseInfo? latest;
  final DateTime? checkedAt;
  final int received;
  final String? error;

  /// Why this copy can't update itself (a test build, a folder it can't
  /// write to); null when it can.
  final String? cannotInstall;

  bool get available => latest != null;
  bool get busy =>
      state == UpdateState.checking ||
      state == UpdateState.downloading ||
      state == UpdateState.installing;

  UpdateStatus copyWith({
    UpdateState? state,
    String? current,
    ReleaseInfo? latest,
    bool clearLatest = false,
    DateTime? checkedAt,
    int? received,
    String? error,
    bool clearError = false,
    String? cannotInstall,
  }) => UpdateStatus(
    state: state ?? this.state,
    current: current ?? this.current,
    latest: clearLatest ? null : latest ?? this.latest,
    checkedAt: checkedAt ?? this.checkedAt,
    received: received ?? this.received,
    error: clearError ? null : error ?? this.error,
    cannotInstall: cannotInstall ?? this.cannotInstall,
  );
}

/// In-app update, as in the Ledger app: the GitHub release workflow puts the
/// builds in Supabase Storage and a row in `myfin.releases`; the app reads
/// that through its cloud connection at start and every hour while open.
/// "Update now" backs up, syncs, downloads, checks the SHA-256, and installs:
/// Android opens the phone's installer; Windows and Linux swap the program
/// folder and restart (your data is not in that folder).
class UpdateController extends Notifier<UpdateStatus> {
  static const every = Duration(hours: 1);
  static const _channel = MethodChannel('myfin/update');
  Timer? _tick;

  @override
  UpdateStatus build() {
    ref.onDispose(() => _tick?.cancel());
    return const UpdateStatus();
  }

  Future<String> _platform() async {
    final info = await ref.read(packageInfoProvider.future);
    return updatePlatform(
          android: isAndroid,
          windows: !kIsWeb && Platform.isWindows,
          linux: !kIsWeb && Platform.isLinux,
          packageName: info.packageName,
        ) ??
        '';
  }

  /// Checks now, then every hour.
  Future<void> start() async {
    _tick?.cancel();
    _tick = Timer.periodic(every, (_) => check());
    await check();
  }

  Future<void> check() async {
    if (state.busy) return;
    final cloud = ref.read(cloudSyncProvider);
    final info = await ref.read(packageInfoProvider.future);
    if (!cloud.on || cloud.config == null) {
      state = state.copyWith(current: info.version, error: 'Connect the cloud to get updates.');
      return;
    }
    state = state.copyWith(state: UpdateState.checking, current: info.version, clearError: true);
    try {
      final db = await ref.read(cloudConnectorProvider).database(cloud.config!);
      final List<ReleaseInfo> releases;
      try {
        releases = await db.releases();
      } finally {
        await db.close();
      }
      final platform = await _platform();
      final newer = newestAfter(
        releases.where((r) => r.fileFor(platform) != null).toList(),
        info.version,
      );
      state = state.copyWith(
        state: UpdateState.idle,
        latest: newer,
        clearLatest: newer == null,
        checkedAt: DateTime.now(),
        cannotInstall: await _cannotInstall(),
      );
    } on CloudException catch (e) {
      state = state.copyWith(state: UpdateState.error, error: 'Could not check: ${e.message}');
    } catch (e) {
      state = state.copyWith(state: UpdateState.error, error: 'Could not check: $e');
    }
  }

  /// Null when this copy can install an update itself.
  Future<String?> _cannotInstall() async {
    if (kDebugMode) return 'A test build: run the new version from the project instead.';
    if (isDesktopPlatform) {
      final folder = File(Platform.resolvedExecutable).parent;
      if (!await canReplace(folder)) {
        return 'This copy is in a folder it can\'t change. Download the new version from '
            'GitHub and unpack it over this one.';
      }
    }
    return null;
  }

  /// Backs up, syncs, downloads, checks and installs [state.latest].
  Future<void> install() async {
    final release = state.latest;
    if (release == null || state.busy) return;
    if (state.cannotInstall case final why?) {
      state = state.copyWith(error: why);
      return;
    }
    final file = release.fileFor(await _platform())!;
    state = state.copyWith(state: UpdateState.downloading, received: 0, clearError: true);
    try {
      // Like Ledger: send what isn't sent yet and keep a backup first.
      try {
        await AutoBackup(
          ref.read(databaseProvider),
          receipts: await ref.read(receiptStoreProvider.future),
        ).run(folder: await AutoBackup.defaultFolder());
        await ref.read(cloudSyncProvider.notifier).syncNow();
      } catch (_) {
        // A failed backup or sync must not block the update; the data is
        // still on this device.
      }
      final folder = Directory(
        '${(await getTemporaryDirectory()).path}${Platform.pathSeparator}updates',
      );
      if (await folder.exists()) await folder.delete(recursive: true);
      final download = await downloadRelease(
        file,
        folder,
        progress: (got, _) => state = state.copyWith(received: got),
      );
      state = state.copyWith(state: UpdateState.installing);
      await _install(download);
      state = state.copyWith(state: UpdateState.launched);
    } on UpdateException catch (e) {
      state = state.copyWith(state: UpdateState.error, error: e.message);
    } catch (e) {
      state = state.copyWith(
        state: UpdateState.error,
        error: 'Update failed: $e. The app keeps running as before; try again later.',
      );
    }
  }

  Future<void> _install(File download) async {
    if (isAndroid) {
      final r = await _channel.invokeMethod<String>('install', {'path': download.path});
      if (r == 'allow') {
        throw const UpdateException(
          'Allow installs from My Fin Tracker in the screen that opened, then tap Update now again.',
        );
      }
      return;
    }
    final exe = File(Platform.resolvedExecutable);
    final current = exe.parent;
    final fresh = await unpackRelease(download, Directory('${current.path}.new'));
    final name = exe.uri.pathSegments.last;
    if (!await File('${fresh.path}${Platform.pathSeparator}$name').exists()) {
      throw UpdateException('The update has no $name.');
    }
    if (Platform.isWindows) {
      // Windows keeps the running program's files locked: a small script
      // waits for the app to close, swaps the folders and starts it again.
      final script = File('${download.parent.path}\\myfin-update.cmd');
      await script.writeAsString(
        windowsSwapScript(pid: pid, current: current.path, fresh: fresh.path, exe: name),
      );
      await Process.start('cmd', ['/c', script.path], mode: ProcessStartMode.detached);
      exit(0);
    }
    await swapFolders(current: current, fresh: fresh);
    await Process.start(
      exe.path,
      const [],
      workingDirectory: current.path,
      mode: ProcessStartMode.detached,
    );
    exit(0);
  }
}

final updateProvider = NotifierProvider<UpdateController, UpdateStatus>(UpdateController.new);
