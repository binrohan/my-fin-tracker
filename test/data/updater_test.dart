import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_fin_tracker/data/updater.dart';

ReleaseInfo release(String v, List<String> platforms) => ReleaseInfo(
  version: v,
  notes: '',
  publishedAt: DateTime.utc(2026, 12, 3),
  files: [
    for (final p in platforms)
      ReleaseFile(platform: p, name: '$p-$v', url: 'https://x/$p', sha256: 'aa', size: 1),
  ],
);

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('myfin-update'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('versions compare as numbers', () {
    expect(isNewer('1.14.0', '1.13.0'), isTrue);
    expect(isNewer('1.10.0', '1.9.1'), isTrue, reason: 'not text order');
    expect(isNewer('1.13.0', '1.13.0'), isFalse);
    expect(isNewer('1.12.9', '1.13.0'), isFalse);
    expect(isNewer('2.0.0', '1.99.99+120'), isTrue);
  });

  test('the newest newer release for this platform', () {
    final all = [
      release('1.13.0', ['windows']),
      release('1.15.0', ['linux']),
      release('1.14.0', ['windows']),
    ];
    expect(
      newestAfter(all.where((r) => r.fileFor('windows') != null).toList(), '1.13.0')!.version,
      '1.14.0',
    );
    expect(newestAfter(all, '1.15.0'), isNull);
  });

  test('each app gets its own build', () {
    String? p(bool a, bool w, bool l, String pkg) =>
        updatePlatform(android: a, windows: w, linux: l, packageName: pkg);
    expect(p(true, false, false, 'com.myfin.my_fin_tracker'), 'android');
    expect(p(true, false, false, 'com.myfin.my_fin_tracker.dev'), 'android-dev');
    expect(p(false, true, false, 'my_fin_tracker'), 'windows');
    expect(p(false, false, true, 'my_fin_tracker'), 'linux');
  });

  test('a release row as the workflow writes it', () {
    final r = ReleaseInfo.fromRow(
      '1.14.0',
      'What is new',
      DateTime.utc(2026, 12, 3),
      jsonEncode([
        {'platform': 'android', 'name': 'a.apk', 'url': 'https://x/a', 'sha256': 'AB', 'size': 10},
      ]),
    );
    expect(r.fileFor('android')!.sha256, 'ab');
    expect(r.fileFor('windows'), isNull);
  });

  group('download', () {
    late HttpServer server;
    final body = Uint8List.fromList(List.generate(70000, (i) => i % 256));
    setUp(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((r) {
        r.response.add(body);
        r.response.close();
      });
    });
    tearDown(() => server.close(force: true));

    ReleaseFile file({String? sha, int? size}) => ReleaseFile(
      platform: 'linux',
      name: 'app.tar.gz',
      url: 'http://127.0.0.1:${server.port}/app',
      sha256: sha ?? sha256.convert(body).toString(),
      size: size ?? body.length,
    );

    test('a good download is kept', () async {
      var last = 0;
      final f = await downloadRelease(file(), dir, progress: (got, _) => last = got);
      expect(f.readAsBytesSync(), body);
      expect(last, body.length);
    });

    test('a damaged one is refused and deleted', () async {
      await expectLater(downloadRelease(file(sha: 'beef'), dir), throwsA(isA<UpdateException>()));
      expect(File('${dir.path}/app.tar.gz').existsSync(), isFalse);
      await expectLater(downloadRelease(file(size: 5), dir), throwsA(isA<UpdateException>()));
    });
  });

  test('unpacks a Linux .tar.gz and a Windows .zip into a new folder', () async {
    final a = Archive()
      ..addFile(ArchiveFile.bytes('./my_fin_tracker', utf8.encode('#!/bin/sh'))..mode = 0x1ed)
      ..addFile(ArchiveFile.string('./data/app_icon.png', 'png'));
    final tgz = File('${dir.path}/x.tar.gz')
      ..writeAsBytesSync(GZipEncoder().encodeBytes(TarEncoder().encodeBytes(a)));
    final out = await unpackRelease(tgz, Directory('${dir.path}/linux.new'));
    expect(File('${out.path}/my_fin_tracker').existsSync(), isTrue);
    expect(File('${out.path}/data/app_icon.png').readAsStringSync(), 'png');

    final z = Archive()..addFile(ArchiveFile.string('my_fin_tracker.exe', 'MZ'));
    final zip = File('${dir.path}/x.zip')..writeAsBytesSync(ZipEncoder().encodeBytes(z));
    final win = await unpackRelease(zip, Directory('${dir.path}/win.new'));
    expect(File('${win.path}/my_fin_tracker.exe').readAsStringSync(), 'MZ');

    final bad = Archive()..addFile(ArchiveFile.string('../evil', 'x'));
    final badZip = File('${dir.path}/bad.zip')..writeAsBytesSync(ZipEncoder().encodeBytes(bad));
    await expectLater(
      unpackRelease(badZip, Directory('${dir.path}/bad.new')),
      throwsA(isA<UpdateException>()),
    );
    expect(File('${dir.path}/evil').existsSync(), isFalse);
  });

  test('swapping folders keeps the old one beside it', () async {
    final current = Directory('${dir.path}/MyFin')..createSync();
    File('${current.path}/v').writeAsStringSync('1.13');
    final fresh = Directory('${dir.path}/MyFin.new')..createSync();
    File('${fresh.path}/v').writeAsStringSync('1.14');
    await swapFolders(current: current, fresh: fresh);
    expect(File('${dir.path}/MyFin/v').readAsStringSync(), '1.14');
    expect(File('${dir.path}/MyFin.old/v').readAsStringSync(), '1.13');
    expect(await canReplace(Directory('${dir.path}/MyFin')), isTrue);
  });

  test('the Windows script waits, swaps, restarts, and rolls back on failure', () {
    final s = windowsSwapScript(
      pid: 4242,
      current: r'C:\Apps\MyFin',
      fresh: r'C:\Apps\MyFin.new',
      exe: 'my_fin_tracker.exe',
    );
    expect(s, contains('PID eq 4242'));
    expect(s, contains(r'move "C:\Apps\MyFin" "C:\Apps\MyFin.old"'));
    expect(s, contains(r'move "C:\Apps\MyFin.new" "C:\Apps\MyFin"'));
    expect(s, contains(r'start "" "C:\Apps\MyFin\my_fin_tracker.exe"'));
    expect(s, contains(r'move "C:\Apps\MyFin.old" "C:\Apps\MyFin"'));
  });
}
