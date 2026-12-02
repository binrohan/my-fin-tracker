import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path_provider/path_provider.dart';

import '../core/device.dart';

/// Where the cloud copy lives: a Supabase Postgres database (rows) and
/// Supabase Storage through its S3 endpoint (receipt photos, backups).
///
/// Kept in the app's private folder, never in the database, so the
/// password and keys are not inside a backup or the cloud copy itself.
class CloudConfig {
  const CloudConfig({
    required this.database,
    this.storageEndpoint = '',
    this.storageRegion = '',
    this.accessKeyId = '',
    this.secretAccessKey = '',
    this.bucket = defaultBucket,
  });

  factory CloudConfig.fromJson(Map<String, dynamic> j) => CloudConfig(
    database: j['database'] as String? ?? '',
    storageEndpoint: j['storage_endpoint'] as String? ?? '',
    storageRegion: j['storage_region'] as String? ?? '',
    accessKeyId: j['access_key_id'] as String? ?? '',
    secretAccessKey: j['secret_access_key'] as String? ?? '',
    bucket: j['bucket'] as String? ?? defaultBucket,
  );

  static const defaultBucket = 'myfin-files';

  /// The Session pooler URI Supabase shows under Connect.
  final String database;

  /// e.g. `https://<project-ref>.storage.supabase.co/storage/v1/s3`
  final String storageEndpoint;
  final String storageRegion;
  final String accessKeyId;
  final String secretAccessKey;
  final String bucket;

  bool get hasStorage =>
      storageEndpoint.isNotEmpty &&
      storageRegion.isNotEmpty &&
      accessKeyId.isNotEmpty &&
      secretAccessKey.isNotEmpty;

  Map<String, dynamic> toJson() => {
    'database': database,
    'storage_endpoint': storageEndpoint,
    'storage_region': storageRegion,
    'access_key_id': accessKeyId,
    'secret_access_key': secretAccessKey,
    'bucket': bucket,
  };

  /// "postgres.abcd @ aws-0-ap-south-1.pooler.supabase.com", or "" if unreadable.
  String get describe {
    try {
      final d = DbConnection.parse(database);
      return '${d.user} @ ${d.host}';
    } on FormatException {
      return '';
    }
  }

  /// The storage endpoint and region guessed from a Supabase pooler URI
  /// (user `postgres.<ref>`, host `aws-0-<region>.pooler.supabase.com`).
  static (String endpoint, String region) guessStorage(String database) {
    try {
      final d = DbConnection.parse(database);
      final ref = d.user.startsWith('postgres.') ? d.user.substring('postgres.'.length) : '';
      final m = RegExp(r'^aws-\d+-([a-z0-9-]+)\.pooler\.supabase\.com$').firstMatch(d.host);
      return (
        ref.isEmpty ? '' : 'https://$ref.storage.supabase.co/storage/v1/s3',
        m?.group(1) ?? '',
      );
    } on FormatException {
      return ('', '');
    }
  }
}

/// The parts of postgresql://user:password@host:port/database.
class DbConnection {
  const DbConnection({
    required this.host,
    required this.port,
    required this.database,
    required this.user,
    required this.password,
  });

  final String host;
  final int port;
  final String database;
  final String user;
  final String password;

  /// Read by hand, because passwords often hold @ # / ? : % that a strict
  /// URI parser refuses: the host is after the LAST '@'.
  static DbConnection parse(String text) {
    final s = text.trim();
    final scheme = s.indexOf('://');
    if (scheme < 0 || !s.toLowerCase().startsWith('postgres')) {
      throw const FormatException(
        'Paste the URI that starts with postgresql:// (Supabase → Connect → Session pooler).',
      );
    }
    final rest = s.substring(scheme + 3);
    final at = rest.lastIndexOf('@');
    if (at < 0) {
      throw const FormatException('The connection has no user and password.');
    }
    final userInfo = rest.substring(0, at);
    var hostPart = rest.substring(at + 1);
    final q = hostPart.indexOf('?');
    if (q >= 0) hostPart = hostPart.substring(0, q);
    final slash = hostPart.indexOf('/');
    final db = slash >= 0 ? hostPart.substring(slash + 1) : '';
    final hostPort = slash >= 0 ? hostPart.substring(0, slash) : hostPart;
    final colon = hostPort.lastIndexOf(':');
    var host = hostPort;
    var port = 5432;
    if (colon > 0) {
      port =
          int.tryParse(hostPort.substring(colon + 1)) ??
          (throw const FormatException('The port in the connection is not a number.'));
      host = hostPort.substring(0, colon);
    }
    if (host.isEmpty) throw const FormatException('The connection has no host.');
    if (host.startsWith('db.') && host.endsWith('.supabase.co')) {
      throw const FormatException(
        'This is Supabase\'s "Direct connection", which needs IPv6. In Supabase click '
        'Connect, choose "Session pooler" and copy that URI instead.',
      );
    }
    final sep = userInfo.indexOf(':');
    final user = sep >= 0 ? userInfo.substring(0, sep) : userInfo;
    var password = sep >= 0 ? userInfo.substring(sep + 1) : '';
    if (password.isEmpty) throw const FormatException('The connection has no password.');
    if (password.toUpperCase().contains('YOUR-PASSWORD')) {
      throw const FormatException('Put your database password in place of [YOUR-PASSWORD].');
    }
    if (password.startsWith('[') && password.endsWith(']')) {
      password = password.substring(1, password.length - 1);
    }
    String decode(String v) {
      try {
        return Uri.decodeComponent(v);
      } on ArgumentError {
        return v;
      }
    }

    return DbConnection(
      host: host,
      port: port,
      database: db.isEmpty ? 'postgres' : decode(db),
      user: decode(user),
      password: decode(password),
    );
  }
}

/// What the last sync did, shown on Backup & restore. In a private file
/// like [CloudConfig]: writing it to the database would itself be a change
/// to sync.
class CloudState {
  const CloudState({this.lastSyncAt, this.lastCloudBackupAt, this.rows = 0, this.photos = 0});

  factory CloudState.fromJson(Map<String, dynamic> j) => CloudState(
    lastSyncAt: DateTime.tryParse(j['last_sync_at'] as String? ?? ''),
    lastCloudBackupAt: DateTime.tryParse(j['last_cloud_backup_at'] as String? ?? ''),
    rows: j['rows'] as int? ?? 0,
    photos: j['photos'] as int? ?? 0,
  );

  /// The cloud's `synced_at` written by this phone's last sync (UTC).
  final DateTime? lastSyncAt;
  final DateTime? lastCloudBackupAt;
  final int rows;
  final int photos;

  CloudState copyWith({
    DateTime? lastSyncAt,
    DateTime? lastCloudBackupAt,
    int? rows,
    int? photos,
  }) => CloudState(
    lastSyncAt: lastSyncAt ?? this.lastSyncAt,
    lastCloudBackupAt: lastCloudBackupAt ?? this.lastCloudBackupAt,
    rows: rows ?? this.rows,
    photos: photos ?? this.photos,
  );

  Map<String, dynamic> toJson() => {
    'last_sync_at': lastSyncAt?.toIso8601String(),
    'last_cloud_backup_at': lastCloudBackupAt?.toIso8601String(),
    'rows': rows,
    'photos': photos,
  };
}

/// [CloudConfig], [CloudState] and this phone's id, as files in a folder
/// (the app's private support folder on the phone).
class CloudFiles {
  CloudFiles(this.folder);

  final Directory folder;

  static Future<CloudFiles> onDevice() async => CloudFiles(
    isDesktopPlatform ? await desktopDataDir() : await getApplicationSupportDirectory(),
  );

  File get _config => File('${folder.path}/cloud.json');
  File get _state => File('${folder.path}/cloud_state.json');
  File get _device => File('${folder.path}/device_id');
  File get _synced => File('${folder.path}/cloud_synced.json');

  Future<Map<String, dynamic>?> _read(File f) async {
    try {
      if (!await f.exists()) return null;
      return jsonDecode(await f.readAsString()) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<CloudConfig?> readConfig() async {
    final j = await _read(_config);
    return j == null ? null : CloudConfig.fromJson(j);
  }

  Future<void> writeConfig(CloudConfig c) async {
    await folder.create(recursive: true);
    await _config.writeAsString(jsonEncode(c.toJson()), flush: true);
  }

  Future<CloudState> readState() async {
    final j = await _read(_state);
    return j == null ? const CloudState() : CloudState.fromJson(j);
  }

  Future<void> writeState(CloudState s) async {
    await folder.create(recursive: true);
    await _state.writeAsString(jsonEncode(s.toJson()), flush: true);
  }

  /// "table/pk" → hash of every shared row as it was at this device's last
  /// sync; null if unknown. Tells this device's own changes apart.
  Future<Map<String, String>?> readSynced() async =>
      (await _read(_synced))?.map((k, v) => MapEntry(k, '$v'));

  Future<void> writeSynced(Map<String, String> hashes) async {
    await folder.create(recursive: true);
    await _synced.writeAsString(jsonEncode(hashes), flush: true);
  }

  /// Turning the cloud off forgets the password, keys and sync state.
  Future<void> clear() async {
    for (final f in [_config, _state, _synced]) {
      if (await f.exists()) await f.delete();
    }
  }

  /// A random id for this install, made once. A new phone (or a reinstall)
  /// gets a new one, so the app can tell the cloud was written elsewhere.
  Future<String> deviceId() async {
    if (await _device.exists()) {
      final id = (await _device.readAsString()).trim();
      if (id.isNotEmpty) return id;
    }
    final r = Random.secure();
    final id = [for (var i = 0; i < 8; i++) r.nextInt(256).toRadixString(16).padLeft(2, '0')]
        .join();
    await folder.create(recursive: true);
    await _device.writeAsString(id, flush: true);
    return id;
  }
}
