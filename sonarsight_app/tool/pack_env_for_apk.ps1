# Copy local .env keys into dart_defines.json so a release APK can use them.
# Prints key names only — never prints secret values.
# Usage: .\tool\pack_env_for_apk.ps1

param()

Set-Location $PSScriptRoot\..

function Parse-EnvFile([string]$path) {
  $map = @{}
  if (-not (Test-Path $path)) { return $map }
  Get-Content -Path $path | ForEach-Object {
    $line = $_.Trim()
    if ($line -eq '' -or $line.StartsWith('#')) { return }
    if ($line.StartsWith('export ')) { $line = $line.Substring(7).Trim() }
    $eq = $line.IndexOf('=')
    if ($eq -le 0) { return }
    $key = $line.Substring(0, $eq).Trim()
    $value = $line.Substring($eq + 1).Trim()
    if (
      ($value.StartsWith('"') -and $value.EndsWith('"')) -or
      ($value.StartsWith("'") -and $value.EndsWith("'"))
    ) {
      $value = $value.Substring(1, $value.Length - 2)
    }
    if ($key -ne '' -and $value -ne '') {
      $map[$key] = $value
    }
  }
  return $map
}

$wanted = @(
  'VITE_SUPABASE_URL',
  'VITE_SUPABASE_PUBLISHABLE_DEFAULT_KEY',
  'VITE_SUPABASE_PUBLISHABLE_KEY',
  'SONARSIGHT_SUPABASE_URL',
  'SONARSIGHT_SUPABASE_ANON_KEY',
  'GROQ_API_KEY',
  'REPORT_URL',
  'SONARSIGHT_REPORT_URL'
)

$merged = @{}
$sources = @(
  '.\.env',
  '.\dart_defines.json',
  '..\sonarsight_web\.env',
  '..\.env'
)

foreach ($source in $sources) {
  if (-not (Test-Path $source)) { continue }
  if ($source.EndsWith('.json')) {
    try {
      $json = Get-Content $source -Raw | ConvertFrom-Json
      foreach ($key in $wanted) {
        $value = [string]$json.$key
        if (-not [string]::IsNullOrWhiteSpace($value) -and $value -notmatch 'YOUR_') {
          if (-not $merged.ContainsKey($key)) { $merged[$key] = $value.Trim() }
        }
      }
    } catch {
      Write-Warning "Could not read $source"
    }
    continue
  }
  $parsed = Parse-EnvFile $source
  foreach ($key in $wanted) {
    if ($parsed.ContainsKey($key) -and -not $merged.ContainsKey($key)) {
      $merged[$key] = $parsed[$key]
    }
  }
}

if ($merged.ContainsKey('VITE_SUPABASE_URL') -and -not $merged.ContainsKey('SONARSIGHT_SUPABASE_URL')) {
  $merged['SONARSIGHT_SUPABASE_URL'] = $merged['VITE_SUPABASE_URL']
}
$anon = $null
foreach ($key in @('VITE_SUPABASE_PUBLISHABLE_DEFAULT_KEY', 'VITE_SUPABASE_PUBLISHABLE_KEY', 'SONARSIGHT_SUPABASE_ANON_KEY')) {
  if ($merged.ContainsKey($key)) { $anon = $merged[$key]; break }
}
if ($anon) {
  if (-not $merged.ContainsKey('VITE_SUPABASE_PUBLISHABLE_DEFAULT_KEY')) {
    $merged['VITE_SUPABASE_PUBLISHABLE_DEFAULT_KEY'] = $anon
  }
  if (-not $merged.ContainsKey('SONARSIGHT_SUPABASE_ANON_KEY')) {
    $merged['SONARSIGHT_SUPABASE_ANON_KEY'] = $anon
  }
}

if (-not $merged.ContainsKey('VITE_SUPABASE_URL') -and -not $merged.ContainsKey('SONARSIGHT_SUPABASE_URL')) {
  Write-Error "No Supabase URL found in .env or dart_defines.json."
  exit 1
}
if (-not $anon) {
  Write-Error "No Supabase anon/publishable key found in .env or dart_defines.json."
  exit 1
}

$out = [ordered]@{}
foreach ($key in $wanted) {
  if ($merged.ContainsKey($key)) { $out[$key] = $merged[$key] }
}
$jsonText = $out | ConvertTo-Json
$outPath = Join-Path (Get-Location) 'dart_defines.json'
[System.IO.File]::WriteAllText($outPath, $jsonText, (New-Object System.Text.UTF8Encoding $false))

$present = ($out.Keys | ForEach-Object { $_ }) -join ', '
Write-Host "Wrote dart_defines.json with: $present"
Write-Host "Values are not printed. File is gitignored."
exit 0
