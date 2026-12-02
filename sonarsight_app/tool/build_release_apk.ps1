# Release APK with keys copied from local .env into dart_defines.json.
# Usage: .\tool\build_release_apk.ps1

param()

Set-Location $PSScriptRoot\..

& "$PSScriptRoot\pack_env_for_apk.ps1"
if ($null -ne $LASTEXITCODE -and $LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

$defines = "dart_defines.json"
if (-not (Test-Path $defines)) {
  Write-Error "Missing $defines after packing .env."
  exit 1
}

Write-Host "Building release APK with --dart-define-from-file=$defines"
flutter build apk --release --dart-define-from-file=$defines
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "APK: build\app\outputs\flutter-apk\app-release.apk"
