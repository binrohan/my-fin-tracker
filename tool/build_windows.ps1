# Builds the Windows app on a Windows PC into release\MyFinTracker-<version>-windows-x64.zip
# (same name as the GitHub release). Unzip it into a folder of your own, e.g.
# %LOCALAPPDATA%\MyFinTracker, and run my_fin_tracker.exe: it can update itself there.
#
# Needs once: Flutter 3.47.6 (on PATH, or set $env:FLUTTER) and Visual Studio 2022 with
# "Desktop development with C++". Check with: flutter doctor
#
# Usage (PowerShell, in the project folder):  .\tool\build_windows.ps1 [-NoTests]
param([switch]$NoTests)
$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')

$flutter = if ($env:FLUTTER) { $env:FLUTTER } else { 'flutter' }
$version = (Select-String -Path pubspec.yaml -Pattern '^version:\s*([0-9.]+)').Matches[0].Groups[1].Value
Write-Host "== My Fin Tracker $version for Windows =="

& $flutter pub get --enforce-lockfile
if (-not $NoTests) {
  Write-Host '== Checking (analyze + tests; skip with -NoTests) =='
  & $flutter analyze; if ($LASTEXITCODE) { exit $LASTEXITCODE }
  & $flutter test; if ($LASTEXITCODE) { exit $LASTEXITCODE }
}

& $flutter build windows --release; if ($LASTEXITCODE) { exit $LASTEXITCODE }

New-Item -ItemType Directory -Force release | Out-Null
$zip = "release\MyFinTracker-$version-windows-x64.zip"
if (Test-Path $zip) { Remove-Item $zip }
Compress-Archive -Path build\windows\x64\runner\Release\* -DestinationPath $zip
Write-Host "== Built $zip =="
