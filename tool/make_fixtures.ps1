# Creates made-up posters and a test movie for the fake IPTV server.
# Uses only features built into Windows. Output goes to .dev/ (not in Git).
param([int]$Minutes = 6)
$ErrorActionPreference = 'Stop'
$out = Join-Path (Split-Path $PSScriptRoot -Parent) '.dev'
New-Item -ItemType Directory -Force $out | Out-Null
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Runtime.WindowsRuntime

function New-Card([string]$Path, [int]$W, [int]$H, [string]$Text, [int]$Seed, [int]$FontSize) {
  $bmp = New-Object Drawing.Bitmap $W, $H
  $g = [Drawing.Graphics]::FromImage($bmp)
  $g.TextRenderingHint = 'AntiAlias'
  $r = New-Object Random $Seed
  $a = [Drawing.Color]::FromArgb($r.Next(30, 170), $r.Next(30, 150), $r.Next(50, 180))
  $b = [Drawing.Color]::FromArgb($r.Next(5, 50), $r.Next(5, 50), $r.Next(10, 60))
  $rect = New-Object Drawing.Rectangle 0, 0, $W, $H
  $brush = New-Object Drawing.Drawing2D.LinearGradientBrush $rect, $a, $b, 60
  $g.FillRectangle($brush, $rect)
  $font = New-Object Drawing.Font 'Segoe UI', $FontSize, ([Drawing.FontStyle]::Bold), ([Drawing.GraphicsUnit]::Pixel)
  $fmt = New-Object Drawing.StringFormat
  $fmt.Alignment = 'Center'; $fmt.LineAlignment = 'Center'
  $g.DrawString($Text, $font, [Drawing.Brushes]::White, (New-Object Drawing.RectangleF 0, 0, $W, $H), $fmt)
  $g.Dispose()
  $bmp.Save($Path, [Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose()
}

1..12 | ForEach-Object { New-Card (Join-Path $out "poster$_.png") 300 450 "Sample`n$_" $_ 48 }
1..4 | ForEach-Object { New-Card (Join-Path $out "backdrop$_.png") 960 540 '' ($_ + 50) 40 }

# Two tones, so there is an audio track to check.
$rate = 22050; $seconds = $Minutes * 60; $samples = $rate * $seconds
$wav = Join-Path $out 'tone.wav'
$bw = New-Object IO.BinaryWriter ([IO.File]::Create($wav))
$ascii = [Text.Encoding]::ASCII
$bw.Write($ascii.GetBytes('RIFF')); $bw.Write([int](36 + $samples * 2)); $bw.Write($ascii.GetBytes('WAVEfmt '))
$bw.Write([int]16); $bw.Write([int16]1); $bw.Write([int16]1); $bw.Write([int]$rate); $bw.Write([int]($rate * 2))
$bw.Write([int16]2); $bw.Write([int16]16); $bw.Write($ascii.GetBytes('data')); $bw.Write([int]($samples * 2))
$one = New-Object byte[] ($rate * 2)
for ($i = 0; $i -lt $rate; $i++) {
  $v = [int16](900 * [Math]::Sin(2 * [Math]::PI * 220 * $i / $rate))
  [BitConverter]::GetBytes($v).CopyTo($one, $i * 2)
}
for ($s = 0; $s -lt $seconds; $s++) { $bw.Write($one) }
$bw.Close()

# WinRT calls are asynchronous; these helpers wait for them.
$methods = [WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 }
$asOp = $methods | Where-Object { $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' } | Select-Object -First 1
$asProg = $methods | Where-Object { $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperationWithProgress`2' } | Select-Object -First 1
function Wait-Op($op, [Type]$type) { $t = $asOp.MakeGenericMethod($type).Invoke($null, @($op)); $t.Wait(); $t.Result }

[void][Windows.Media.Editing.MediaComposition, Windows.Media, ContentType = WindowsRuntime]
[void][Windows.Media.Editing.MediaClip, Windows.Media, ContentType = WindowsRuntime]
[void][Windows.Media.Editing.BackgroundAudioTrack, Windows.Media, ContentType = WindowsRuntime]
[void][Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
[void][Windows.Storage.StorageFolder, Windows.Storage, ContentType = WindowsRuntime]
[void][Windows.Media.MediaProperties.MediaEncodingProfile, Windows.Media, ContentType = WindowsRuntime]

$comp = New-Object Windows.Media.Editing.MediaComposition
for ($s = 0; $s -lt $seconds; $s += 5) {
  $png = Join-Path $out ("frame{0:d4}.png" -f $s)
  New-Card $png 1280 720 ([TimeSpan]::FromSeconds($s).ToString('mm\:ss')) $s 200
  $file = Wait-Op ([Windows.Storage.StorageFile]::GetFileFromPathAsync($png)) ([Windows.Storage.StorageFile])
  $clip = Wait-Op ([Windows.Media.Editing.MediaClip]::CreateFromImageFileAsync($file, [TimeSpan]::FromSeconds(5))) ([Windows.Media.Editing.MediaClip])
  [Collections.Generic.ICollection[Windows.Media.Editing.MediaClip]].GetMethod('Add').Invoke($comp.Clips, @($clip))
}
$wavFile = Wait-Op ([Windows.Storage.StorageFile]::GetFileFromPathAsync($wav)) ([Windows.Storage.StorageFile])
$track = Wait-Op ([Windows.Media.Editing.BackgroundAudioTrack]::CreateFromFileAsync($wavFile)) ([Windows.Media.Editing.BackgroundAudioTrack])
[Collections.Generic.ICollection[Windows.Media.Editing.BackgroundAudioTrack]].GetMethod('Add').Invoke($comp.BackgroundAudioTracks, @($track))

$folder = Wait-Op ([Windows.Storage.StorageFolder]::GetFolderFromPathAsync($out)) ([Windows.Storage.StorageFolder])
$target = Wait-Op ($folder.CreateFileAsync('movie.mp4', [Windows.Storage.CreationCollisionOption]::ReplaceExisting)) ([Windows.Storage.StorageFile])
$encoding = [Windows.Media.MediaProperties.MediaEncodingProfile]::CreateMp4([Windows.Media.MediaProperties.VideoEncodingQuality]::HD720p)
$render = $comp.RenderToFileAsync($target, [Windows.Media.Editing.MediaTrimmingPreference]::Fast, $encoding)
$task = $asProg.MakeGenericMethod([Windows.Media.Transcoding.TranscodeFailureReason], [double]).Invoke($null, @($render))
$task.Wait()
"Render result: $($task.Result)"
Get-ChildItem $out -Filter 'frame*.png' | Remove-Item
Remove-Item $wav
Get-Item (Join-Path $out 'movie.mp4') | Select-Object Name, Length
