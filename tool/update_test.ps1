# Updates a real app on this PC, with a local server in place of GitHub.
# Run tool/release.ps1 -Trial first: its app is the "new" version. Uses its own data folder.
$ErrorActionPreference = 'Stop'
$source = Split-Path $PSScriptRoot -Parent
$work = Join-Path $env:TEMP 'talfooz_release'
$test = Join-Path $env:TEMP 'talfooz_update_test'
$root = Join-Path $env:LOCALAPPDATA 'TalfoozApp'
$server = 'http://127.0.0.1:8898'
if (-not (Test-Path "$work\app.cab")) { throw 'Run tool/release.ps1 -Trial first' }
if (Test-Path $root) { throw "$root exists. This test would replace the Talfooz in it." }
if (Test-Path $test) { Remove-Item $test -Recurse -Force }
New-Item -ItemType Directory $test, "$test\data" | Out-Null

Write-Host '[1/3] Making an old app that asks the local server, and a newer Talfooz.exe'
& "$PSScriptRoot\build.ps1" -Output "$root\app" -UpdateTestServer $server | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'The build failed' }
Set-Content "$root\app\release.txt" '0.1.0 old' -Encoding ASCII
Copy-Item "$work\app.cab", "$work\app_icon.ico", "$PSScriptRoot\launcher\*" $test
Set-Content "$test\version.h" -Encoding ASCII '#define VERSION "99.0.0"', '#define VERSION_NUMBERS 99,0,0,0', '#define BUILD_ID "test"'
(Get-Content "$work\make.cmd" -Raw).Replace($work, $test) | Set-Content "$test\make.cmd" -Encoding ASCII
$ErrorActionPreference = 'Continue'
cmd /c "$test\make.cmd" | Out-Null
$ErrorActionPreference = 'Stop'
if (-not (Test-Path "$test\Talfooz.exe")) { throw 'Making the exe failed' }

$web = Start-Job -ArgumentList $server, "$test\Talfooz.exe" { param($server, $exe)
  $bytes = [IO.File]::ReadAllBytes($exe)
  $hash = (Get-FileHash $exe).Hash.ToLower()
  $json = "{`"tag_name`":`"v99.0.0`",`"assets`":[{`"name`":`"Talfooz.exe`",`"size`":$($bytes.Length),`"digest`":`"sha256:$hash`"}]}"
  $listener = New-Object Net.HttpListener
  $listener.Prefixes.Add("$server/")
  $listener.Start()
  while ($true) {
    $next = $listener.GetContextAsync()
    while (-not $next.Wait(200)) { }
    $call = $next.Result
    $path = $call.Request.Url.AbsolutePath
    $answer = if ($path -eq '/repos/test/talfooz/releases/latest') { [Text.Encoding]::UTF8.GetBytes($json) }
      elseif ($path -eq '/test/talfooz/releases/download/v99.0.0/Talfooz.exe') { $bytes }
      else { $call.Response.StatusCode = 404; [byte[]]@() }
    $call.Response.ContentLength64 = $answer.Length
    $call.Response.OutputStream.Write($answer, 0, $answer.Length)
    $call.Response.Close()
  }
}

Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
function Press([int]$Id, [string]$Text) {
  # Presses the button through Windows' accessibility support, without moving the mouse.
  $window = New-Object Windows.Automation.PropertyCondition([Windows.Automation.AutomationElement]::ProcessIdProperty, $Id)
  for ($i = 0; $i -lt 40; $i++) {
    foreach ($top in [Windows.Automation.AutomationElement]::RootElement.FindAll('Children', $window)) {
      foreach ($item in $top.FindAll('Descendants', [Windows.Automation.Condition]::TrueCondition)) {
        if ($item.Current.Name -like "*$Text*") {
          $pattern = $null
          if ($item.TryGetCurrentPattern([Windows.Automation.InvokePattern]::Pattern, [ref]$pattern)) { $pattern.Invoke(); return }
        }
      }
    }
    Start-Sleep -Milliseconds 500
  }
  throw "The button '$Text' did not appear"
}
function Running { @(Get-Process talfooz -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq "$root\app\talfooz.exe" }) }

$env:TALFOOZ_DATA_DIR = "$test\data"
$ok = $false
try {
  Write-Host '[2/3] Updating it'
  # Like the real launcher, start the app in its own folder.
  $old = Start-Process "$root\app\talfooz.exe" -WorkingDirectory "$root\app" -PassThru
  $null = $old.Handle
  Press $old.Id 'Update to 99.0.0'
  Press $old.Id 'Restart to finish updating'
  $clock = [Diagnostics.Stopwatch]::StartNew()
  $closed = $old.WaitForExit(20000)
  Write-Host "The old app closed: $closed, after $([math]::Round($clock.Elapsed.TotalSeconds, 1)) s"
  for ($i = 0; $i -lt 30 -and -not $ok; $i++) {
    Start-Sleep -Milliseconds 500
    $new = Running
    $ok = $old.HasExited -and $new.Count -eq 1 -and $new[0].MainWindowTitle -eq 'Talfooz' -and
      (Get-Content "$root\app\release.txt") -eq '99.0.0 test'
  }
} finally {
  Write-Host '[3/3] Cleaning up'
  Get-Content "$test\data\logs\*.jsonl" -ErrorAction SilentlyContinue | Out-Host
  Running | ForEach-Object { Stop-Process -Id $_.Id }
  Get-Process talfooz -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$test\*" } | ForEach-Object { Stop-Process -Id $_.Id }
  Remove-Item Env:TALFOOZ_DATA_DIR
  Stop-Job $web; Remove-Job $web -Force
  Start-Sleep 1
  Remove-Item $root, $test -Recurse -Force
}
if (-not $ok) { throw 'The app did not update itself' }
Write-Host 'Passed: the old app closed, was replaced and started again.'
exit 0
