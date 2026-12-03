# Workflow

## Release
1. Bump `version:` in pubspec.yaml (x.y.z+build; build always +1).
2. `tool/build_release.sh` → `release/my-fin-tracker-<v>-arm64.apk` and `release/my-fin-dev-<v>-arm64.apk`
   (release/ is git-ignored). Signing: `android/key.properties` (git-ignored) → `myfin-release.jks`.
3. Commit (no AI attribution), `git tag v<version>`.

## Releases and in-app update (1.14.0)
- **A pushed `v*` tag is a release to the owner's devices** (owner's choice, 2026-12-02): the
  Release workflow builds Android, Windows, Linux and publishes them; every app offers it.
  So tag only a version that is committed, tested and documented (as always).
- Flutter in CI is pinned (`FLUTTER_VERSION` in release.yml) to the local 3.47.6: keep in step.
- GitHub secrets (Settings → Secrets and variables → Actions), set by the owner:
  `ANDROID_KEYSTORE_BASE64` (`base64 -w0 myfin-release.jks`), `ANDROID_KEY_ALIAS`,
  `ANDROID_KEY_PASS` (store and key password are the same; `ANDROID_KEY_PASSWORD` or
  `ANDROID_STORE_PASSWORD` are accepted too, the names first given to the owner). The dev app is NOT released
  (owner, 2026-12-03): it is installed from this computer only (`adb install -r`).
  Also `SUPABASE_URL`, `SUPABASE_SERVICE_KEY`, `MYFIN_CLOUD_DB`.
- The dev app is built locally as a **profile** build (android/app/build.gradle.kts `profile`: .dev id,
  debug key, debuggable), arm64 only: ~40 MB (Supabase free plan: 50 MB a file; debug ≈ 180 MB),
  version code not raised by `--split-per-abi`, so a later `flutter run` debug install still
  updates it. Never install a split-per-abi build of the dev app (version code +2000 = no way back
  without uninstalling).
- Windows CI needs `_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS` (windows/CMakeLists.txt)
  for local_auth_windows 2.0.2 on new MSVC; check again when that plugin updates.
- This machine can't see the repo's Actions (`gh` has no access): ask the owner for the run
  result, or the error text when red.
- Local builds: `tool/build.sh [android|linux|all] [--no-tests]` → release/ with the release's
  file names (Linux needs `sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev
  liblzma-dev libstdc++-12-dev` once; it says so). Windows: `tool/build_windows.ps1` on a
  Windows PC. APKs are still for `adb install -r` with row counts.

## Pushing to GitHub
- Remote `origin` = github.com/binrohan/my-fin-tracker (public; GitHub Pages serves `/docs`:
  binrohan.github.io/my-fin-tracker — home, privacy, terms, user manual).
- The `gh` accounts on this machine can't push to it; the personal SSH key can:
  `GIT_SSH_COMMAND="ssh -i ~/.ssh/id_ed25519_personal -o IdentitiesOnly=yes" git push git@github.com:binrohan/my-fin-tracker.git main --tags`
- Push after every commit, tags included. Never force-push.

## Installing on the phone (adb)
```bash
adb devices                                  # phone must show "device"
tool/dev_db_count.sh before                  # MUST print table counts first
adb install -r release/my-fin-dev-<v>-arm64.apk
adb install -r release/my-fin-tracker-<v>-arm64.apk
adb shell monkey -p com.myfin.my_fin_tracker.dev -c android.intent.category.LAUNCHER 1
tool/dev_db_count.sh after && diff /tmp/myfin-db/before.txt /tmp/myfin-db/after.txt
```
- Only the dev app's DB can be read (debuggable, `run-as`). The release app can't be read.
- The phone drops off USB / locks often: check `adb devices` and
  `adb shell dumpsys window | grep isKeyguardShowing` before UI steps; don't loop forever.
- Screen off → screenshots are black; render instead (below).

## Seeing a screen without the phone
Render with real fonts in a throwaway test (keep it out of `test/` afterwards): load IBMPlexSans,
HindSiliguri and MaterialIcons (`~/dev/flutter/bin/cache/artifacts/material_fonts/`) with
`FontLoader`, pump the screen at 1080×2340, capture a `RepaintBoundary` with `toImage`, write PNG.

## Data safety checklist
- Never `rm` app data, never write the phone DB directly (a safety check blocks it anyway).
- Moving dev data to production = in-app Backup (dev) → Backup (prod, safety copy) → Restore (prod).
