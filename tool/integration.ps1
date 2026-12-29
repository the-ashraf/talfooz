# Runs the real app against the fake server. Needs tool/make_fixtures.ps1 once.
param([string]$Name = '', [string]$BuildDir = (Join-Path $env:TEMP 'talfooz_build'))
$source = Split-Path $PSScriptRoot -Parent
$shots = Join-Path $source '.dev\shots'
New-Item -ItemType Directory -Force $shots | Out-Null
& (Join-Path $PSScriptRoot 'build.ps1') -BuildDir $BuildDir -PrepareOnly
$server = Start-Process dart -ArgumentList 'run', 'tool/fake_server.dart' -WorkingDirectory $source -WindowStyle Hidden -PassThru
try {
  Push-Location $BuildDir
  $filter = if ($Name) { @('--plain-name', $Name) } else { @() }
  flutter test integration_test/app_test.dart -d windows --no-pub "--dart-define=SHOTS=$($shots -replace '\\','/')" @filter
  $code = $LASTEXITCODE
} finally {
  Pop-Location
  taskkill /PID $server.Id /T /F | Out-Null
}
exit $code
