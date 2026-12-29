# Makes the single Talfooz.exe for a GitHub release, in dist/release/.
# The version comes from pubspec.yaml. Nothing is uploaded.
# -Trial skips the release rules, for trying the exe on your own PCs.
param([switch]$Trial)
$ErrorActionPreference = 'Stop'
$source = Split-Path $PSScriptRoot -Parent
$work = Join-Path $env:TEMP 'talfooz_release'
$version = [regex]::Match((Get-Content "$source\pubspec.yaml" -Raw), '(?m)^version: (\d+\.\d+\.\d+)').Groups[1].Value
$repo = [regex]::Match((Get-Content "$source\lib\core\updates.dart" -Raw), "releaseRepo = '([^']*)'").Groups[1].Value
if (-not $version) { throw 'pubspec.yaml has no version like 1.2.3' }

function Invoke-Checked([string]$What, [scriptblock]$Command) {
  # Tools write harmless warnings to the error stream, so only the exit code counts.
  $ErrorActionPreference = 'Continue'
  & $Command | Out-Host
  if ($LASTEXITCODE -ne 0) { throw "$What failed" }
}

Push-Location $source
try {
  if (-not $Trial) {
    if (-not $repo) { throw 'Set releaseRepo in lib/core/updates.dart first, or friends never hear about updates.' }
    if (-not (Test-Path '.git')) { throw 'This folder has no Git history, so the release could not be traced to its code.' }
    if (git status --porcelain) { throw 'Commit your changes first, so the release matches the code.' }
    if (git tag --list "v$version") { throw "v$version already exists. Raise the version in pubspec.yaml." }
  }

  Write-Host "== Talfooz ${version}: checking and building"
  # The build works on its own copy of the code, so the checks run beside it.
  $jobs = foreach ($task in 'analyze', 'test') {
    Start-Job -Name $task -ArgumentList $source, $task { param($dir, $task)
      Set-Location $dir; flutter $task; if ($LASTEXITCODE -ne 0) { throw "flutter $task failed" } }
  }

  if (Test-Path $work) { Remove-Item $work -Recurse -Force }
  New-Item -ItemType Directory "$work\app" | Out-Null
  & "$PSScriptRoot\build.ps1" -Output "$work\app"
  if ($LASTEXITCODE -ne 0) { throw 'The build failed' }

  $jobs | Wait-Job | Out-Null
  foreach ($job in $jobs) {
    Receive-Job $job -ErrorAction Continue | Select-Object -Last 3 | Out-Host
    if ($job.State -ne 'Completed') { throw "flutter $($job.Name) failed" }
  }
  $jobs | Remove-Job
  # Friends' PCs may not have Microsoft's C++ files, so the app brings them.
  $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
  $vs = & $vswhere -latest -products * -property installationPath
  $crt = Get-ChildItem "$vs\VC\Redist\MSVC\*\x64\Microsoft.VC*.CRT" -Directory | Sort-Object FullName | Select-Object -Last 1
  if (-not $crt) { throw 'The Microsoft C++ files were not found' }
  foreach ($dll in 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') { Copy-Item "$($crt.FullName)\$dll" "$work\app" }

  # Friends get these files, so they must not show whose PC made them.
  $latin = [Text.Encoding]::GetEncoding(28591)
  foreach ($file in Get-ChildItem "$work\app" -Recurse -File) {
    $text = $latin.GetString([IO.File]::ReadAllBytes($file.FullName))
    foreach ($path in $env:USERPROFILE, ($env:USERPROFILE -replace '\\', '/')) {
      foreach ($form in $path, $latin.GetString([Text.Encoding]::Unicode.GetBytes($path))) {
        if ($text.IndexOf($form, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
          throw "$($file.Name) contains the path of your user folder"
        }
      }
    }
  }

  Write-Host '== Packing (takes a minute)'
  $list = @('.Set CabinetNameTemplate=app.cab', ".Set DiskDirectoryTemplate=$work", '.Set MaxDiskSize=0',
    '.Set Cabinet=on', '.Set Compress=on', '.Set CompressionType=LZX', '.Set CompressionMemory=21',
    ".Set RptFileName=$work\cab.rpt", ".Set InfFileName=$work\cab.inf")
  foreach ($file in Get-ChildItem "$work\app" -Recurse -File) {
    $list += "`"$($file.FullName)`" `"$($file.FullName.Substring("$work\app\".Length))`""
  }
  Set-Content "$work\app.ddf" $list -Encoding ASCII
  Invoke-Checked 'Packing' { makecab /V1 /F "$work\app.ddf" | Select-Object -Last 3 }

  Write-Host '== Making the single exe'
  $id = (Get-FileHash "$work\app.cab").Hash.Substring(0, 12)
  Copy-Item "$source\windows\runner\resources\app_icon.ico", "$PSScriptRoot\launcher\*" $work
  Set-Content "$work\version.h" -Encoding ASCII @("#define VERSION `"$version`"",
    "#define VERSION_NUMBERS $($version -replace '\.', ','),0", "#define BUILD_ID `"$id`"")
  Set-Content "$work\make.cmd" -Encoding ASCII @('@echo off', "call `"$vs\VC\Auxiliary\Build\vcvars64.bat`" >nul || exit /b 1",
    "cd /d `"$work`" || exit /b 1", 'rc /nologo launcher.rc || exit /b 1',
    ('cl /nologo /std:c++17 /EHsc /O2 /MT /W4 /DUNICODE /D_UNICODE /FI version.h launcher.cpp launcher.res /Fe:Talfooz.exe' +
    ' /link /SUBSYSTEM:WINDOWS user32.lib gdi32.lib shell32.lib ole32.lib setupapi.lib || exit /b 1'))
  Invoke-Checked 'Making the exe' { cmd /c "$work\make.cmd" }

  $release = "$source\dist\release\v$version$(if ($Trial) { '-trial' })"
  New-Item -ItemType Directory -Force $release | Out-Null
  Copy-Item "$work\Talfooz.exe" $release -Force
  $hash = (Get-FileHash "$release\Talfooz.exe").Hash.ToLower()
  Set-Content "$release\Talfooz.exe.sha256" "$hash  Talfooz.exe" -Encoding ASCII
  Write-Host "Done: $release\Talfooz.exe ($([math]::Round((Get-Item "$release\Talfooz.exe").Length / 1MB)) MB)"
  if (-not $Trial) {
    Write-Host "Push your commits, then open https://github.com/$repo/releases/new?tag=v$version"
    Write-Host 'and drag in both files from that folder. Keep the name Talfooz.exe, or updating stops working. Publish it as a normal release, not a pre-release.'
  }
} finally { Pop-Location }
exit 0
