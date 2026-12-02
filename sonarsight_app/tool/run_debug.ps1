# Run the debug app with Supabase / Groq keys from dart_defines.json.
# Usage: .\tool\run_debug.ps1
# Optional: .\tool\run_debug.ps1 -Device 10.10.10.37:34933

param(
  [string]$Device = ""
)

Set-Location $PSScriptRoot\..

& "$PSScriptRoot\pack_env_for_apk.ps1"
if ($null -ne $LASTEXITCODE -and $LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

$defines = "dart_defines.json"

if ([string]::IsNullOrWhiteSpace($Device)) {
  flutter run --dart-define-from-file=$defines
} else {
  flutter run -d $Device --dart-define-from-file=$defines
}
