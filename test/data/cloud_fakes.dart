import 'dart:convert';
import 'dart:typed_data';

import 'package:my_fin_tracker/data/cloud_sync.dart';
import 'package:my_fin_tracker/data/s3_storage.dart';
import 'package:my_fin_tracker/data/updater.dart';

/// Supabase Postgres in memory. Rows go through JSON, as jsonb does.
class FakeCloudDatabase implements CloudDatabase {
  final books_ = <String, CloudBook>{};
  final rows_ = <String, Map<String, (String, Map<String, dynamic>)>>{};
  var applies = 0;
  var closed = 0;
  bool offline = false;

  void _check() {
    if (offline) throw const CloudException('Cannot reach the cloud database (offline?).');
  }

  @override
  Future<void> ensureSchema() async => _check();

  @override
  Future<List<CloudBook>> books() async {
    _check();
    return books_.values.toList();
  }

  @override
  Future<Map<String, String>> hashes(String book) async => {
    for (final e in (rows_[book] ?? {}).entries) e.key: e.value.$1,
  };

  @override
  Future<void> apply(
    String book, {
    required List<CloudRow> upserts,
    required List<String> deletes,
    required CloudBook info,
  }) async {
    _check();
    applies++;
    final m = rows_.putIfAbsent(book, () => {});
    for (final r in upserts) {
      m[r.key] = (r.hash, jsonDecode(jsonEncode(r.data)) as Map<String, dynamic>);
    }
    deletes.forEach(m.remove);
    books_[book] = info;
  }

  @override
  Future<Map<String, List<Map<String, dynamic>>>> rows(String book) async {
    final out = <String, List<Map<String, dynamic>>>{};
    for (final MapEntry(:key, :value) in (rows_[book] ?? {}).entries) {
      out.putIfAbsent(key.split('/').first, () => []).add(value.$2);
    }
    return out;
  }

  final releases_ = <ReleaseInfo>[];

  @override
  Future<List<ReleaseInfo>> releases() async {
    _check();
    return releases_;
  }

  @override
  Future<void> close() async => closed++;
}

/// Supabase Storage in memory.
class FakeStore implements ObjectStore {
  final files = <String, Uint8List>{};
  final times = <String, DateTime>{};

  @override
  Future<void> ensureBucket() async {}

  @override
  Future<void> put(String key, Uint8List data, {String contentType = ''}) async {
    files[key] = data;
    times[key] = DateTime.now();
  }

  @override
  Future<Uint8List?> get(String key) async => files[key];

  @override
  Future<List<StoredObject>> list(String prefix) async => [
    for (final e in files.entries)
      if (e.key.startsWith(prefix)) StoredObject(e.key, e.value.length, times[e.key]),
  ];

  @override
  Future<void> delete(String key) async {
    files.remove(key);
    times.remove(key);
  }
}
