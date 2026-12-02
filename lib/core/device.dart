import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// A Windows or Linux build. For file locations and plugins; screens use
/// [isDesktopLayout], which tests can switch.
bool get isDesktopPlatform =>
    !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

/// Phone-only features (SMS, home-screen widgets, the app-icon shortcut).
bool get isAndroid => !kIsWeb && Platform.isAndroid;

/// Whether the app lock can work here: fingerprint on Android, Windows Hello
/// on Windows. Linux has none, so the lock is never applied there.
bool get canLock => !kIsWeb && (Platform.isAndroid || Platform.isWindows);

/// The desktop screens (side rail, wide Home) instead of the phone's.
bool get isDesktopLayout => switch (defaultTargetPlatform) {
  TargetPlatform.windows || TargetPlatform.linux || TargetPlatform.macOS => true,
  _ => false,
};

/// Where a desktop build keeps its data: the app's private folder
/// (`%APPDATA%\My Fin Tracker\My Fin Tracker`, `~/.local/share/com.myfin.my_fin_tracker`),
/// and debug builds in `dev` inside it, so testing never touches real data.
Future<Directory> desktopDataDir() async {
  final base = await getApplicationSupportDirectory();
  final dir = Directory(kReleaseMode ? base.path : '${base.path}${Platform.pathSeparator}dev');
  await dir.create(recursive: true);
  return dir;
}

/// The cloud book of this app: the app id on Android; on a computer the
/// release build uses the production book and a debug build the dev one,
/// like the phone's two apps.
String desktopBook() => kReleaseMode ? 'com.myfin.my_fin_tracker' : 'com.myfin.my_fin_tracker.dev';
