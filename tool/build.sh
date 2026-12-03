#!/bin/bash
# Builds My Fin Tracker on this (Linux) machine into release/, with the same file names as the
# GitHub release:
#   release/my-fin-tracker-<v>-arm64.apk        phone app (release key from android/key.properties)
#   release/my-fin-dev-<v>-arm64.apk            dev app (profile build, this machine's debug key)
#   release/MyFinTracker-<v>-linux-x64.tar.gz   Linux app (unpack anywhere, run ./my_fin_tracker)
#
# Usage:  tool/build.sh [android|linux|all] [--no-tests]      (default: all)
# Windows can't be built on Linux: on a Windows PC run tool/build_windows.ps1.
# Checks analyze + tests first unless --no-tests. Builds only: it never installs or publishes.
set -euo pipefail
cd "$(dirname "$0")/.."

flutter="${FLUTTER:-$HOME/dev/flutter/bin/flutter}"
what="all"; tests=1
for arg in "$@"; do
  case "$arg" in
    android|linux|all) what="$arg" ;;
    --no-tests) tests=0 ;;
    -h|--help) sed -n '2,9p' "$0"; exit 0 ;;
    *) echo "Unknown option: $arg (use android, linux, all, --no-tests)" >&2; exit 2 ;;
  esac
done

[ -x "$flutter" ] || { echo "Flutter not found at $flutter (set FLUTTER=/path/to/flutter)" >&2; exit 1; }
version=$(grep '^version:' pubspec.yaml | sed 's/version: //; s/+.*//')
mkdir -p release
built=()

echo "== My Fin Tracker $version =="
"$flutter" pub get --enforce-lockfile >/dev/null

if [ "$tests" = 1 ]; then
  echo "== Checking (analyze + tests; skip with --no-tests) =="
  "$flutter" analyze
  "$flutter" test
fi

if [ "$what" = android ] || [ "$what" = all ]; then
  echo "== Android =="
  if [ ! -f android/key.properties ]; then
    echo "!! android/key.properties is missing: the phone app would be signed with the DEBUG key" >&2
    echo "   and could not update the installed app. Not building it." >&2
  else
    "$flutter" build apk --release --split-per-abi
    cp build/app/outputs/flutter-apk/app-arm64-v8a-release.apk "release/my-fin-tracker-$version-arm64.apk"
    built+=("release/my-fin-tracker-$version-arm64.apk")
  fi
  # Profile: compiled like the real app (~40 MB), still debuggable (row counts) and
  # debug-signed, arm64 only so its version code stays the plain one.
  "$flutter" build apk --profile --target-platform android-arm64
  cp build/app/outputs/flutter-apk/app-profile.apk "release/my-fin-dev-$version-arm64.apk"
  built+=("release/my-fin-dev-$version-arm64.apk")
fi

if [ "$what" = linux ] || [ "$what" = all ]; then
  echo "== Linux =="
  missing=()
  for tool in clang cmake ninja pkg-config; do command -v "$tool" >/dev/null || missing+=("$tool"); done
  if command -v pkg-config >/dev/null && ! pkg-config --exists gtk+-3.0; then missing+=("gtk3"); fi
  if [ ${#missing[@]} -gt 0 ]; then
    echo "!! Can't build for Linux yet: missing ${missing[*]}." >&2
    echo "   Install them once with:" >&2
    echo "   sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev libstdc++-12-dev" >&2
    [ "$what" = linux ] && exit 1
  else
    "$flutter" build linux --release
    tar -C build/linux/x64/release/bundle -czf "release/MyFinTracker-$version-linux-x64.tar.gz" .
    built+=("release/MyFinTracker-$version-linux-x64.tar.gz")
  fi
fi

echo
echo "== Built =="
for f in "${built[@]}"; do
  printf '%s  %s\n' "$(du -h "$f" | cut -f1)" "$f"
done
echo
echo "Phone: adb install -r <apk> (after tool/dev_db_count.sh before). Never uninstall."
if [ -f "release/MyFinTracker-$version-linux-x64.tar.gz" ]; then
  echo "Linux: mkdir -p ~/Apps/MyFinTracker && tar -xzf release/MyFinTracker-$version-linux-x64.tar.gz -C ~/Apps/MyFinTracker"
  echo "       then run ~/Apps/MyFinTracker/my_fin_tracker (it can update itself there)."
fi
