import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// A file in cloud storage.
class StoredObject {
  const StoredObject(this.key, this.size, this.modified);

  final String key;
  final int size;
  final DateTime? modified;
}

class StorageException implements Exception {
  const StorageException(this.message, [this.status = 0]);

  final String message;
  final int status;

  @override
  String toString() => message;
}

/// The few file operations the cloud copy needs. [S3Storage] talks to
/// Supabase Storage; tests use one in memory.
abstract class ObjectStore {
  Future<void> ensureBucket();
  Future<void> put(String key, Uint8List data, {String contentType});

  /// Null if there is no such file.
  Future<Uint8List?> get(String key);
  Future<List<StoredObject>> list(String prefix);
  Future<void> delete(String key);
}

/// Signs requests with AWS Signature Version 4, as S3 (and Supabase
/// Storage's S3 endpoint) expects.
class SigV4 {
  const SigV4({required this.accessKeyId, required this.secretAccessKey, required this.region});

  final String accessKeyId;
  final String secretAccessKey;
  final String region;
  static const service = 's3';

  static String hashHex(List<int> data) => sha256.convert(data).toString();

  /// RFC 3986 encoding: only A-Z a-z 0-9 - . _ ~ stay as they are.
  static String encode(String s, {bool keepSlash = false}) {
    final out = StringBuffer();
    for (final b in utf8.encode(s)) {
      final c = String.fromCharCode(b);
      if (RegExp(r'[A-Za-z0-9\-._~]').hasMatch(c) || (keepSlash && c == '/')) {
        out.write(c);
      } else {
        out.write('%${b.toRadixString(16).toUpperCase().padLeft(2, '0')}');
      }
    }
    return out.toString();
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String amzDate(DateTime t) {
    final u = t.toUtc();
    return '${u.year}${_two(u.month)}${_two(u.day)}T${_two(u.hour)}${_two(u.minute)}${_two(u.second)}Z';
  }

  /// The headers to send: [headers] plus x-amz-date, x-amz-content-sha256
  /// and Authorization. [uri]'s path must already be encoded.
  Map<String, String> sign({
    required String method,
    required Uri uri,
    required String payloadHash,
    required DateTime now,
    Map<String, String> headers = const {},
  }) {
    final date = amzDate(now);
    final day = date.substring(0, 8);
    final host = uri.hasPort && uri.port != 443 && uri.port != 80
        ? '${uri.host}:${uri.port}'
        : uri.host;
    final all = <String, String>{
      for (final e in headers.entries) e.key.toLowerCase(): e.value.trim(),
      'host': host,
      'x-amz-content-sha256': payloadHash,
      'x-amz-date': date,
    };
    final names = all.keys.toList()..sort();
    final query =
        uri.queryParametersAll.entries
            .expand((e) => e.value.map((v) => '${encode(e.key)}=${encode(v)}'))
            .toList()
          ..sort();
    final canonical = [
      method,
      uri.path.isEmpty ? '/' : uri.path,
      query.join('&'),
      for (final n in names) '$n:${all[n]}',
      '',
      names.join(';'),
      payloadHash,
    ].join('\n');
    final scope = '$day/$region/$service/aws4_request';
    final toSign = ['AWS4-HMAC-SHA256', date, scope, hashHex(utf8.encode(canonical))].join('\n');
    List<int> hmac(List<int> key, String msg) => Hmac(sha256, key).convert(utf8.encode(msg)).bytes;
    var key = hmac(utf8.encode('AWS4$secretAccessKey'), day);
    key = hmac(key, region);
    key = hmac(key, service);
    key = hmac(key, 'aws4_request');
    final signature = Hmac(sha256, key).convert(utf8.encode(toSign)).toString();
    return {
      ...all..remove('host'),
      'authorization':
          'AWS4-HMAC-SHA256 Credential=$accessKeyId/$scope, '
          'SignedHeaders=${names.join(';')}, Signature=$signature',
    };
  }
}

/// A small S3 client (path-style URLs) for one private bucket in Supabase
/// Storage. Same approach as the Ledger app's photo storage.
class S3Storage implements ObjectStore {
  S3Storage({
    required this.endpoint,
    required this.bucket,
    required this.signer,
    HttpClient? client,
  }) : _http = client ?? (HttpClient()..connectionTimeout = const Duration(seconds: 20));

  final String endpoint;
  final String bucket;
  final SigV4 signer;
  final HttpClient _http;

  Uri _url([String? key, Map<String, String>? query]) {
    final base = endpoint.endsWith('/') ? endpoint.substring(0, endpoint.length - 1) : endpoint;
    final path =
        '$base/${SigV4.encode(bucket)}${key == null ? '' : '/${SigV4.encode(key, keepSlash: true)}'}';
    final q = query == null || query.isEmpty
        ? ''
        : '?${query.entries.map((e) => '${SigV4.encode(e.key)}=${SigV4.encode(e.value)}').join('&')}';
    return Uri.parse('$path$q');
  }

  Future<(int, Uint8List)> _send(
    String method,
    Uri uri, {
    Uint8List? body,
    String? contentType,
  }) async {
    final payload = body ?? Uint8List(0);
    final headers = signer.sign(
      method: method,
      uri: uri,
      payloadHash: SigV4.hashHex(payload),
      now: DateTime.now(),
      headers: {'content-type': ?contentType},
    );
    try {
      final request = await _http.openUrl(method, uri);
      // Keep the path exactly as signed.
      headers.forEach((k, v) => request.headers.set(k, v, preserveHeaderCase: true));
      request.contentLength = payload.length;
      if (payload.isNotEmpty) request.add(payload);
      final response = await request.close().timeout(const Duration(minutes: 2));
      final builder = BytesBuilder(copy: false);
      await response.forEach(builder.add).timeout(const Duration(minutes: 5));
      return (response.statusCode, builder.takeBytes());
    } on SocketException {
      throw const StorageException('Cannot reach cloud storage (offline?).');
    } on HandshakeException {
      throw const StorageException('Cannot open a secure connection to cloud storage.');
    } on HttpException catch (e) {
      throw StorageException('Cloud storage: ${e.message}');
    }
  }

  static StorageException _error(String what, int status, Uint8List body) {
    final text = utf8.decode(body, allowMalformed: true);
    final code = RegExp(r'<Code>([^<]+)</Code>').firstMatch(text)?.group(1);
    final message = RegExp(r'<Message>([^<]+)</Message>').firstMatch(text)?.group(1);
    if (status == 403 || code == 'SignatureDoesNotMatch' || code == 'InvalidAccessKeyId') {
      return StorageException('$what: the storage access key, secret or region is wrong.', status);
    }
    return StorageException(
      '$what (${code ?? status}${message == null ? '' : ': $message'}).',
      status,
    );
  }

  @override
  Future<void> ensureBucket() async {
    final (status, _) = await _send('HEAD', _url());
    if (status < 300) return;
    if (status != 404 && status != 400) {
      throw StorageException('Cannot open the storage bucket ($status).', status);
    }
    final body = signer.region == 'us-east-1' || signer.region.isEmpty
        ? Uint8List(0)
        : Uint8List.fromList(
            utf8.encode(
              '<CreateBucketConfiguration xmlns="http://s3.amazonaws.com/doc/2006-03-01/">'
              '<LocationConstraint>${signer.region}</LocationConstraint></CreateBucketConfiguration>',
            ),
          );
    final (s, b) = await _send(
      'PUT',
      _url(),
      body: body,
      contentType: body.isEmpty ? null : 'application/xml',
    );
    if (s >= 300 && s != 409) throw _error('Cannot create the storage bucket "$bucket"', s, b);
  }

  @override
  Future<void> put(
    String key,
    Uint8List data, {
    String contentType = 'application/octet-stream',
  }) async {
    final (s, b) = await _send('PUT', _url(key), body: data, contentType: contentType);
    if (s >= 300) throw _error('Upload failed', s, b);
  }

  @override
  Future<Uint8List?> get(String key) async {
    final (s, b) = await _send('GET', _url(key));
    if (s == 404) return null;
    if (s >= 300) {
      final e = _error('Download failed', s, b);
      if (e.message.contains('NoSuchKey')) return null;
      throw e;
    }
    return b;
  }

  @override
  Future<List<StoredObject>> list(String prefix) async {
    final out = <StoredObject>[];
    String? token;
    do {
      final (s, b) = await _send(
        'GET',
        _url(null, {'list-type': '2', 'prefix': prefix, 'continuation-token': ?token}),
      );
      if (s >= 300) throw _error('Cannot list cloud files', s, b);
      final xml = utf8.decode(b, allowMalformed: true);
      for (final m in RegExp(r'<Contents>(.*?)</Contents>', dotAll: true).allMatches(xml)) {
        final c = m.group(1)!;
        String? tag(String t) => RegExp('<$t>([^<]*)</$t>').firstMatch(c)?.group(1);
        final key = tag('Key');
        if (key == null) continue;
        out.add(
          StoredObject(
            _unescape(key),
            int.tryParse(tag('Size') ?? '') ?? 0,
            DateTime.tryParse(tag('LastModified') ?? ''),
          ),
        );
      }
      final truncated = RegExp(r'<IsTruncated>true</IsTruncated>').hasMatch(xml);
      token = truncated
          ? RegExp(r'<NextContinuationToken>([^<]+)</NextContinuationToken>')
                .firstMatch(xml)
                ?.group(1)
          : null;
    } while (token != null);
    return out;
  }

  static String _unescape(String s) => s
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&');

  @override
  Future<void> delete(String key) async {
    final (s, b) = await _send('DELETE', _url(key));
    if (s >= 300 && s != 404) throw _error('Delete failed', s, b);
  }
}
