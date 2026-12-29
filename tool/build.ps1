# Builds the Windows app and puts it in dist/.
# - Builds in a short folder, because Microsoft's compiler fails on long paths.
# - Links plugins with directory junctions, so Developer Mode isn't needed.
param([string]$BuildDir = (Join-Path $env:TEMP 'iptv_build'), [switch]$PrepareOnly)
$ErrorActionPreference = 'Stop'
$source = Split-Path $PSScriptRoot -Parent

robocopy $source $BuildDir /MIR /XD build dist .dev .git .dart_tool ephemeral /XF .flutter-plugins-dependencies /NFL /NDL /NJH /NJS /NP | Out-Null
if ($LASTEXITCODE -ge 8) { throw 'Could not copy the source' }

Push-Location $BuildDir
try {
  Write-Host '[1/3] Getting packages'
  # Flutter reports a missing Developer Mode here; the junctions below solve it.
  $ErrorActionPreference = 'Continue'
  flutter pub get --enforce-lockfile | Out-Host
  $ErrorActionPreference = 'Stop'
  $plugins = (Get-Content '.flutter-plugins-dependencies' -Raw | ConvertFrom-Json).plugins.windows
  $links = Join-Path $BuildDir 'windows\flutter\ephemeral\.plugin_symlinks'
  New-Item -ItemType Directory -Force $links | Out-Null
  foreach ($p in $plugins) {
    $link = Join-Path $links $p.name
    if (Test-Path $link) { (Get-Item $link).Delete() }
    New-Item -ItemType Junction -Path $link -Target $p.path.TrimEnd('\') | Out-Null
  }

  if ($PrepareOnly) { return }

  Write-Host '[2/3] Building (the first build also downloads the video player)'
  flutter build windows --release --no-pub | Out-Host
  if ($LASTEXITCODE -ne 0) { throw 'The build failed' }

  Write-Host '[3/3] Copying the app to dist'
  # Windows locks the files of a running app. Wait for it; never close it.
  $exe = "$source\dist\IPTV Player\iptv_player.exe"
  while (Get-Process iptv_player -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe }) {
    if (-not $told) { Write-Host 'Close IPTV Player to finish the update...'; $told = $true }
    Start-Sleep 2
  }
  robocopy "$BuildDir\build\windows\x64\runner\Release" "$source\dist\IPTV Player" /MIR /R:3 /W:2 /NFL /NDL /NJH /NJS /NP | Out-Null
  if ($LASTEXITCODE -ge 8) { throw 'Could not copy the app' }
  Write-Host "Done: $source\dist\IPTV Player\iptv_player.exe"
} finally { Pop-Location }
exit 0
