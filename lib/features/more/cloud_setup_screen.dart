import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/cloud.dart';
import '../../app/theme.dart';
import '../../data/cloud_config.dart';
import '../../data/cloud_sync.dart';
import '../../data/s3_storage.dart';
import '../../ui/forms.dart';
import '../../ui/widgets.dart';

/// Connect the app to a Supabase project: the database (Session pooler
/// URI) and, optionally, Storage through its S3 endpoint.
class CloudSetupScreen extends ConsumerStatefulWidget {
  const CloudSetupScreen({super.key});

  @override
  ConsumerState<CloudSetupScreen> createState() => _CloudSetupScreenState();
}

class _CloudSetupScreenState extends ConsumerState<CloudSetupScreen> {
  final _database = TextEditingController();
  final _endpoint = TextEditingController();
  final _region = TextEditingController();
  final _keyId = TextEditingController();
  final _secret = TextEditingController();
  final _bucket = TextEditingController(text: CloudConfig.defaultBucket);
  bool _showDb = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final c = ref.read(cloudSyncProvider).config;
    if (c != null) {
      _database.text = c.database;
      _endpoint.text = c.storageEndpoint;
      _region.text = c.storageRegion;
      _keyId.text = c.accessKeyId;
      _secret.text = c.secretAccessKey;
      _bucket.text = c.bucket;
    }
  }

  @override
  void dispose() {
    for (final c in [_database, _endpoint, _region, _keyId, _secret, _bucket]) {
      c.dispose();
    }
    super.dispose();
  }

  String? get _dbProblem {
    if (_database.text.trim().isEmpty) return null;
    try {
      DbConnection.parse(_database.text);
      return null;
    } on FormatException catch (e) {
      return e.message;
    }
  }

  /// Fills the storage endpoint and region from the database URI when empty.
  void _guess() {
    final (endpoint, region) = CloudConfig.guessStorage(_database.text);
    if (_endpoint.text.isEmpty && endpoint.isNotEmpty) _endpoint.text = endpoint;
    if (_region.text.isEmpty && region.isNotEmpty) _region.text = region;
  }

  Future<void> _connect() async {
    final someStorage = [_keyId, _secret].any((c) => c.text.trim().isNotEmpty);
    final config = CloudConfig(
      database: _database.text.trim(),
      storageEndpoint: someStorage ? _endpoint.text.trim() : '',
      storageRegion: someStorage ? _region.text.trim() : '',
      accessKeyId: _keyId.text.trim(),
      secretAccessKey: _secret.text.trim(),
      bucket: _bucket.text.trim().isEmpty ? CloudConfig.defaultBucket : _bucket.text.trim(),
    );
    if (someStorage && !config.hasStorage) {
      setState(() => _error = 'Fill in all four storage fields, or leave the keys empty.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(cloudSyncProvider.notifier).connect(config);
      if (!mounted) return;
      showSnack(context, 'Connected to Supabase');
      Navigator.pop(context);
    } on CloudException catch (e) {
      setState(() => _error = e.message);
    } on StorageException catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = StatusColors.of(context);
    final muted = TextStyle(color: status.muted, fontSize: 13);
    final problem = _dbProblem;
    InputDecoration field(String label, {String? helper}) =>
        InputDecoration(labelText: label, helperText: helper, border: const OutlineInputBorder());
    return Scaffold(
      appBar: AppBar(title: const Text('Cloud (Supabase)')),
      body: PageList(
        children: [
          SectionCard(
            children: [
              const Label('Database'),
              Text(
                'In your Supabase project: Connect → Session pooler → copy the URI and put '
                'your database password in place of [YOUR-PASSWORD]. Use a project of its own '
                'for this app: the password opens the whole project.',
                style: muted,
              ),
              TextField(
                controller: _database,
                obscureText: !_showDb,
                autocorrect: false,
                enableSuggestions: false,
                onChanged: (_) => setState(_guess),
                decoration: field('Session pooler URI').copyWith(
                  errorText: problem,
                  errorMaxLines: 3,
                  suffixIcon: IconButton(
                    tooltip: _showDb ? 'Hide' : 'Show',
                    icon: Icon(_showDb ? Icons.visibility_off : Icons.visibility),
                    onPressed: () => setState(() => _showDb = !_showDb),
                  ),
                ),
              ),
            ],
          ),
          SectionCard(
            children: [
              const Label('Storage (receipt photos, weekly backups)'),
              Text(
                'Optional. Storage → S3 → New access key; copy the access key ID and the '
                'secret (shown once). Endpoint and region are filled in from the database URI.',
                style: muted,
              ),
              TextField(controller: _endpoint, autocorrect: false, decoration: field('Endpoint')),
              TextField(
                controller: _region,
                autocorrect: false,
                decoration: field('Region', helper: 'e.g. ap-south-1'),
              ),
              TextField(controller: _keyId, autocorrect: false, decoration: field('Access key ID')),
              TextField(
                controller: _secret,
                autocorrect: false,
                obscureText: true,
                enableSuggestions: false,
                decoration: field('Secret access key'),
              ),
              TextField(
                controller: _bucket,
                autocorrect: false,
                decoration: field('Bucket', helper: 'Private; made if it does not exist'),
              ),
            ],
          ),
          Text(
            'The password and keys are kept only in this app on this phone, not in backups.',
            style: muted,
          ),
          if (_error != null) Text(_error!, style: TextStyle(color: status.bad)),
          FilledButton.icon(
            onPressed: _busy || _database.text.trim().isEmpty || problem != null ? null : _connect,
            icon: const Icon(Icons.cloud_done_outlined),
            label: const Text('Connect and sync'),
          ),
          if (_busy) const LinearProgressIndicator(),
        ],
      ),
    );
  }
}
