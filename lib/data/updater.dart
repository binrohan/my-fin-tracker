import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';

/// One downloadable build of a release, written by the GitHub release
/// workflow (`.github/release-upload.sh`), as in the Ledger app.
class ReleaseFile {
  const ReleaseFile({
    required this.platform,
    required this.name,
    required this.url,
    required this.sha256,
    required this.size,
  });

  factory ReleaseFile.fromJson(Map<String, dynamic> j) => ReleaseFile(
    platform: j['platform'] as String,
    name: j['name'] as String,
    url: j['url'] as String,
    sha256: (j['sha256'] as String).toLowerCase(),
    size: (j['size'] as num).toInt(),
  );

  /// windows | linux | android | android-dev
  final String platform;
  final String name;

  /// A signed link: devices need no storage keys to download it.
  final String url;
  final String sha256;
  final int size;
}

class ReleaseInfo {
  const ReleaseInfo({
    required this.version,
    required this.notes,
    required this.publishedAt,
    required this.files,
  });

  factory ReleaseInfo.fromRow(String version, String notes, DateTime at, Object? files) {
    final list = files is String ? jsonDecode(files) : files;
    return ReleaseInfo(
      version: version,
      notes: notes,
      publishedAt: at,
      files: [
        for (final f in (list as List? ?? const []).cast<Map>())
          ReleaseFile.fromJson(f.cast<String, dynamic>()),
      ],
    );
  }

  final String version;
  final String notes;
  final DateTime publishedAt;
  final List<ReleaseFile> files;

  ReleaseFile? fileFor(String platform) => files.where((f) => f.platform == platform).firstOrNull;
}

class UpdateException implements Exception {
  const UpdateException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Which build this app installs: the production and dev Android apps are
/// signed with different keys, so each has its own file.
String? updatePlatform({
  required bool android,
  required bool windows,
  required bool linux,
  required String packageName,
}) {
  if (android) return packageName.endsWith('.dev') ? 'android-dev' : 'android';
  if (windows) return 'windows';
  if (linux) return 'linux';
  return null;
}

/// True when [latest] (x.y.z) is a higher version than [current].
bool isNewer(String latest, String current) {
  List<int> parts(String v) => [
    for (final p in v.split('+').first.split('.')) int.tryParse(p.trim()) ?? 0,
  ];
  final a = parts(latest), b = parts(current);
  for (var i = 0; i < 3; i++) {
    final x = i < a.length ? a[i] : 0, y = i < b.length ? b[i] : 0;
    if (x != y) return x > y;
  }
  return false;
}

/// The newest release that is newer than [current], or null.
ReleaseInfo? newestAfter(List<ReleaseInfo> releases, String current) {
  ReleaseInfo? best;
  for (final r in releases) {
    if (!isNewer(r.version, current)) continue;
    if (best == null || isNewer(r.version, best.version)) best = r;
  }
  return best;
}

/// Downloads [file] into [folder], checking its size and SHA-256: a damaged
/// or changed download is deleted and never installed.
Future<File> downloadRelease(
  ReleaseFile file,
  Directory folder, {
  void Function(int received, int total)? progress,
  HttpClient? client,
}) async {
  await folder.create(recursive: true);
  final target = File('${folder.path}${Platform.pathSeparator}${file.name}');
  final http = client ?? (HttpClient()..connectionTimeout = const Duration(seconds: 30));
  final sink = target.openWrite();
  var received = 0;
  try {
    final request = await http.getUrl(Uri.parse(file.url));
    final response = await request.close();
    if (response.statusCode != 200) {
      throw UpdateException(
        response.statusCode == 400 || response.statusCode == 403
            ? 'The download link has expired. It is renewed with the next release.'
            : 'The download failed (${response.statusCode}).',
      );
    }
    await for (final chunk in response) {
      sink.add(chunk);
      received += chunk.length;
      progress?.call(received, file.size);
    }
    await sink.close();
  } on SocketException {
    await sink.close();
    await _delete(target);
    throw const UpdateException('Cannot download the update (offline?).');
  } catch (_) {
    await sink.close();
    await _delete(target);
    rethrow;
  }
  final digest = (await sha256.bind(target.openRead()).first).toString();
  if (received != file.size || digest != file.sha256) {
    await _delete(target);
    throw const UpdateException('The download is damaged (checksum does not match). Try again.');
  }
  return target;
}

Future<void> _delete(File f) async {
  if (await f.exists()) await f.delete();
}

/// Unpacks a release archive (.zip for Windows, .tar.gz for Linux) into a
/// new folder [into]; nothing outside it is written.
Future<Directory> unpackRelease(File archive, Directory into) async {
  if (await into.exists()) await into.delete(recursive: true);
  await into.create(recursive: true);
  final bytes = await archive.readAsBytes();
  final Archive files = archive.path.endsWith('.zip')
      ? ZipDecoder().decodeBytes(bytes)
      : TarDecoder().decodeBytes(GZipDecoder().decodeBytes(bytes));
  final root = into.absolute.path;
  for (final f in files) {
    final name = f.name.replaceAll('\\', '/');
    if (name.startsWith('/') || name.split('/').contains('..')) {
      throw const UpdateException('The update contains a file outside its folder.');
    }
    final path = '$root${Platform.pathSeparator}${name.replaceAll('/', Platform.pathSeparator)}';
    if (f.isFile) {
      final out = File(path);
      await out.parent.create(recursive: true);
      await out.writeAsBytes(f.content, flush: true);
      // Keep the program runnable on Linux.
      if (!Platform.isWindows && (f.mode & 0x49) != 0) {
        await Process.run('chmod', ['+x', out.path]);
      }
    } else {
      await Directory(path).create(recursive: true);
    }
  }
  return into;
}

/// Swaps the program folder: [current] becomes `<current>.old` (the one
/// before is removed) and [fresh] takes its place. Linux allows this while
/// the program runs; Windows does it from [windowsSwapScript] after closing.
Future<void> swapFolders({required Directory current, required Directory fresh}) async {
  final old = Directory('${current.path}.old');
  if (await old.exists()) await old.delete(recursive: true);
  await current.rename(old.path);
  try {
    await fresh.rename(current.path);
  } catch (_) {
    await old.rename(current.path); // put it back
    rethrow;
  }
}

/// A Windows batch file that waits for the app (process [pid]) to close,
/// swaps the folders as [swapFolders] does, and starts the new version.
String windowsSwapScript({
  required int pid,
  required String current,
  required String fresh,
  required String exe,
}) {
  return [
    '@echo off',
    ':wait',
    'tasklist /FI "PID eq $pid" 2>NUL | find "$pid" >NUL && (timeout /t 1 /nobreak >NUL & goto wait)',
    'if exist "$current.old" rmdir /s /q "$current.old"',
    'move "$current" "$current.old" >NUL || goto failed',
    'move "$fresh" "$current" >NUL || (move "$current.old" "$current" >NUL & goto failed)',
    'start "" "$current\\$exe"',
    'exit /b 0',
    ':failed',
    'start "" "$current\\$exe"',
    'exit /b 1',
  ].join('\r\n');
}

/// Whether the program's folder can be replaced (a folder you unpacked it
/// into yourself, not Program Files).
Future<bool> canReplace(Directory programFolder) async {
  try {
    final probe = File('${programFolder.parent.path}${Platform.pathSeparator}.myfin-update-check');
    await probe.writeAsString('ok', flush: true);
    await probe.delete();
    return true;
  } catch (_) {
    return false;
  }
}
