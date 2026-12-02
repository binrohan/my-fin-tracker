import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../core/device.dart';
import '../data/auto_backup.dart';
import '../data/backup.dart';
import '../data/cloud_config.dart';
import '../data/cloud_sync.dart';
import '../data/s3_storage.dart';
import 'providers.dart';

/// Where the cloud settings and sync state are kept (the app's private folder).
final cloudFilesProvider = FutureProvider<CloudFiles>((ref) => CloudFiles.onDevice());

/// This app's id, which names its book in the cloud.
final appIdProvider = FutureProvider<String>(
  (ref) async => isDesktopPlatform ? desktopBook() : (await PackageInfo.fromPlatform()).packageName,
);

/// Opens the cloud database and storage; replaced with fakes in tests.
class CloudConnector {
  const CloudConnector();

  Future<CloudDatabase> database(CloudConfig c) => PgCloudDatabase.connect(c.database);

  ObjectStore? storage(CloudConfig c) => c.hasStorage
      ? S3Storage(
          endpoint: c.storageEndpoint,
          bucket: c.bucket,
          signer: SigV4(
            accessKeyId: c.accessKeyId,
            secretAccessKey: c.secretAccessKey,
            region: c.storageRegion,
          ),
        )
      : null;
}

final cloudConnectorProvider = Provider<CloudConnector>((ref) => const CloudConnector());

/// How this device is named to the others: "Phone", "Windows PC (OFFICE)".
final deviceNameProvider = Provider<String>((ref) {
  String host() {
    try {
      return Platform.localHostname;
    } catch (_) {
      return '';
    }
  }

  if (Platform.isAndroid) return 'Phone';
  final kind = Platform.isWindows
      ? 'Windows PC'
      : Platform.isLinux
      ? 'Linux PC'
      : 'Computer';
  final h = host();
  return h.isEmpty ? kind : '$kind ($h)';
});

class CloudStatus {
  const CloudStatus({
    this.loaded = false,
    this.config,
    this.state = const CloudState(),
    this.busy = false,
    this.outcome,
    this.remote,
    this.error,
    this.pulls = 0,
  });

  final bool loaded;
  final CloudConfig? config;
  final CloudState state;
  final bool busy;
  final SyncOutcome? outcome;
  final CloudBook? remote;
  final String? error;

  /// How many times another device's newer data was loaded here (each one
  /// shows a message once).
  final int pulls;

  bool get on => config != null;
  bool get blocked =>
      outcome == SyncOutcome.blockedEmpty ||
      outcome == SyncOutcome.blockedOtherPhone ||
      outcome == SyncOutcome.blockedNewerApp;

  CloudStatus copyWith({
    bool? loaded,
    CloudConfig? config,
    CloudState? state,
    bool? busy,
    SyncOutcome? outcome,
    CloudBook? remote,
    String? error,
    bool clearError = false,
    int? pulls,
  }) => CloudStatus(
    loaded: loaded ?? this.loaded,
    config: config ?? this.config,
    state: state ?? this.state,
    busy: busy ?? this.busy,
    outcome: outcome ?? this.outcome,
    remote: remote ?? this.remote,
    error: clearError ? null : error ?? this.error,
    pulls: pulls ?? this.pulls,
  );
}

/// Syncs only while the app is open: when it starts, a few seconds after
/// each change, and when it comes back to the front. Nothing runs in the
/// background.
class CloudSyncController extends Notifier<CloudStatus> {
  static const debounce = Duration(seconds: 4);

  /// While the app is open, a look every so often for another device's
  /// changes (hand-off). Cheap when nothing changed.
  static const every = Duration(minutes: 2);

  Timer? _timer;
  Timer? _tick;
  bool _running = false;
  bool _again = false;
  bool _paused = false;

  @override
  CloudStatus build() {
    ref.onDispose(() {
      _timer?.cancel();
      _tick?.cancel();
    });
    return const CloudStatus();
  }

  Future<CloudFiles> get _files => ref.read(cloudFilesProvider.future);

  Future<void> load() async {
    final files = await _files;
    state = CloudStatus(
      loaded: true,
      config: await files.readConfig(),
      state: await files.readState(),
    );
    _startTicking();
  }

  void _startTicking() {
    _tick?.cancel();
    if (!state.on || _paused) return;
    _tick = Timer.periodic(every, (_) => syncNow());
  }

  Future<CloudSync> _sync(CloudConfig c, CloudDatabase db) async {
    final files = await _files;
    final connector = ref.read(cloudConnectorProvider);
    return CloudSync(
      db: ref.read(databaseProvider),
      cloud: db,
      files: files,
      book: await ref.read(appIdProvider.future),
      deviceId: await files.deviceId(),
      deviceName: ref.read(deviceNameProvider),
      storage: connector.storage(c),
      receipts: await ref.read(receiptStoreProvider.future),
      // A copy of this device's data is kept before another's replaces it.
      beforeReplace: () async => AutoBackup(
        ref.read(databaseProvider),
        receipts: await ref.read(receiptStoreProvider.future),
      ).run(folder: await AutoBackup.defaultFolder()),
    );
  }

  /// Opens a connection, runs [task], closes it.
  Future<T> _with<T>(Future<T> Function(CloudSync s) task) async {
    final c = state.config;
    if (c == null) throw const CloudException('The cloud is not connected.');
    final db = await ref.read(cloudConnectorProvider).database(c);
    try {
      return await task(await _sync(c, db));
    } finally {
      await db.close();
    }
  }

  /// The data changed: sync in a few seconds (many quick changes, one sync).
  void changed() {
    if (!state.on || _paused) return;
    _timer?.cancel();
    _timer = Timer(debounce, syncNow);
  }

  void paused() {
    _paused = true;
    _timer?.cancel();
    _tick?.cancel();
  }

  void resumed() {
    _paused = false;
    _startTicking();
    if (state.on) unawaited(syncNow());
  }

  /// One sync at a time; a request during one runs once more after it.
  Future<void> syncNow({bool force = false}) async {
    if (!state.on) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    state = state.copyWith(busy: true);
    try {
      final result = await _with((s) async {
        final r = await s.sync(force: force);
        if (!r.blocked && s.storage != null) await s.backupIfDue();
        return r;
      });
      state = state.copyWith(
        busy: false,
        outcome: result.outcome,
        remote: result.remote,
        state: await (await _files).readState(),
        clearError: true,
        pulls: result.outcome == SyncOutcome.pulled ? state.pulls + 1 : null,
      );
    } on CloudException catch (e) {
      state = state.copyWith(busy: false, error: e.message);
    } on StorageException catch (e) {
      state = state.copyWith(busy: false, error: e.message);
    } catch (e) {
      state = state.copyWith(busy: false, error: '$e');
    } finally {
      _running = false;
    }
    if (_again) {
      _again = false;
      unawaited(syncNow());
    }
  }

  /// Checks the database (and storage, if given) work, saves the settings
  /// and syncs. Throws with a plain message if something is wrong.
  Future<void> connect(CloudConfig c) async {
    final connector = ref.read(cloudConnectorProvider);
    final db = await connector.database(c);
    try {
      await db.ensureSchema();
      await db.books();
    } finally {
      await db.close();
    }
    final store = connector.storage(c);
    if (store != null) {
      await store.ensureBucket();
      const probe = '_check/connect.txt';
      await store.put(probe, Uint8List.fromList('ok'.codeUnits), contentType: 'text/plain');
      if (await store.get(probe) == null) {
        throw const StorageException('Storage accepted a file but did not give it back.');
      }
      await store.delete(probe);
    }
    final files = await _files;
    await files.writeConfig(c);
    state = state.copyWith(config: c, clearError: true);
    _startTicking();
    await syncNow();
  }

  /// "Use the cloud copy" after both devices changed: loads the cloud's data
  /// here (a backup of this device's data is made first).
  Future<void> useCloudCopy() async {
    await _with((s) => s.pullNow());
    await syncNow();
  }

  Future<void> turnOff() async {
    _timer?.cancel();
    _tick?.cancel();
    await (await _files).clear();
    state = const CloudStatus(loaded: true);
  }

  Future<List<CloudRestorePoint>> restorePoints() => _with((s) => s.restorePoints());

  Future<BackupContents> open(CloudRestorePoint point) => _with((s) => s.open(point));

  /// After any restore: keep this phone's (restored) data and send it.
  Future<void> restored() async {
    if (!state.on) return;
    try {
      await _with((s) => s.adoptCloudCopy());
    } catch (_) {
      // Offline: the next sync asks which copy to keep.
    }
    await syncNow();
  }

  Future<void> backupNow() async {
    await _with((s) => s.backupNow());
    state = state.copyWith(state: await (await _files).readState());
  }
}

final cloudSyncProvider = NotifierProvider<CloudSyncController, CloudStatus>(
  CloudSyncController.new,
);
