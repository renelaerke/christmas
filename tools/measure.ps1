# Measures what the Windows version costs: starts the built JuleHygge.exe on a test settings file (the real
# settings are never touched), lets it warm up, and prints the app's and dwm's CPU and GPU load over a number of
# seconds, followed by the time a frame takes on each screen, phase by phase (from the app's debug log).
#
#   powershell -ExecutionPolicy Bypass -File tools\measure.ps1                       # snow over the whole screen
#   powershell -ExecutionPolicy Bypass -File tools\measure.ps1 -Set PowerSave=1      # the power-save band
#   powershell -ExecutionPolicy Bypass -File tools\measure.ps1 -Set Theme=1 -Check   # autumn, with the self-check
#
# -Set       settings as Key=Value (see src\Settings.cs); the rest are fixed below so two runs can be compared
# -Env       environment variables as NAME=value (e.g. JULE_FPS=30)
# -AppArgs   arguments for the app (e.g. --julemand, --sneplov=6)
# -Check     runs the drawing's self-check (JULE_CHECK=1) and lists the frames that differ instead of the timings
# -Exe       another build to measure (keep its file name JuleHygge.exe, in a folder of its own)
# -Keep      leaves the app running afterwards
#
# CPU is in percent of one core; GPU is the sum of the process's engines. dwm's numbers swing by several points
# with whatever else is on the screen: to compare two builds, run them in turn a few times.
# Close the installed app first (never two at once: double snow, and the numbers would be the sum).
param([int]$Seconds = 20, [int]$Warm = 8, [string[]]$Set = @(), [string[]]$Env = @(), [string[]]$AppArgs = @(),
      [string]$Exe = '', [switch]$Check, [switch]$Keep)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
if (-not $Exe) { $Exe = Join-Path (Split-Path -Parent $PSScriptRoot) 'JuleHygge.exe' }
if (-not (Test-Path $Exe)) { throw "Build first: $Exe is missing" }

Get-Process JuleHygge -ErrorAction SilentlyContinue | Stop-Process -Force
for ($i = 0; $i -lt 40 -and (Get-Process JuleHygge -ErrorAction SilentlyContinue); $i++) { Start-Sleep -Milliseconds 100 }
Start-Sleep -Milliseconds 400

# a steady scene: normal snow, no Santa and no plow by themselves, nothing that comes and goes
$dir = Join-Path $env:TEMP 'julehygge-measure'
New-Item -ItemType Directory -Force $dir | Out-Null
$settings = [ordered]@{ Snow = 1; SnowGround = 1; Santa = 0; Nisser = 1; Lights = 1; PauseFullscreen = 1; Snowman = 1; AllScreens = 1
  Plow = 0; WindowSnow = 1; Sound = 0; PlowSound = 0; SnowLevel = 1; NisseCount = 3; PowerSave = 0; FrameRate = 20; Theme = 0
  AutoUpdate = 0; FirstRun = '2026-11-01'; CalendarYear = 2026 }
foreach ($s in $Set) { $k, $v = $s.Split('=', 2); $settings[$k] = $v }
$ini = Join-Path $dir 'settings.ini'
[IO.File]::WriteAllLines($ini, @($settings.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }))

$log = Join-Path $env:TEMP 'julehygge-debug.log'
Remove-Item $log -ErrorAction SilentlyContinue
$vars = [ordered]@{ JULE_SETTINGS = $ini; JULE_DEBUG = '1'; JULE_NO_SUPERVISOR = '1'; JULE_STEADY = '1'; JULE_DEEPSNOW = '1' }
if ($Check) { $vars['JULE_CHECK'] = '1' }
foreach ($e in $Env) { $k, $v = $e.Split('=', 2); $vars[$k] = $v }
foreach ($k in $vars.Keys) { Set-Item "env:$k" $vars[$k] }
try {
  if ($AppArgs.Count -gt 0) { Start-Process -FilePath $Exe -ArgumentList $AppArgs | Out-Null } else { Start-Process -FilePath $Exe | Out-Null }
  Start-Sleep -Seconds $Warm
  $app = @(Get-Process JuleHygge -ErrorAction SilentlyContinue)
  if ($app.Count -eq 0) { throw 'JuleHygge did not start (see %TEMP%\julehygge-error.log)' }
  $dwm = @(Get-Process dwm)
  function CpuSeconds($ps, [switch]$Kernel) {
    $t = 0.0
    foreach ($p in $ps) { $p.Refresh(); if ($Kernel) { $t += $p.PrivilegedProcessorTime.TotalSeconds } else { $t += $p.TotalProcessorTime.TotalSeconds } }
    $t
  }
  $a0 = CpuSeconds $app; $k0 = CpuSeconds $app -Kernel; $d0 = CpuSeconds $dwm
  $watch = [Diagnostics.Stopwatch]::StartNew()
  $gpuApp = 0.0; $gpuDwm = 0.0; $n = 0
  try {
    foreach ($sample in (Get-Counter '\GPU Engine(*)\Utilization Percentage' -SampleInterval 1 -MaxSamples $Seconds -ErrorAction SilentlyContinue)) {
      $n++
      foreach ($c in $sample.CounterSamples) {
        if ($c.CookedValue -le 0) { continue }
        foreach ($p in $app) { if ($c.InstanceName -like "pid_$($p.Id)_*") { $gpuApp += $c.CookedValue } }
        foreach ($p in $dwm) { if ($c.InstanceName -like "pid_$($p.Id)_*") { $gpuDwm += $c.CookedValue } }
      }
    }
  } catch { }
  # (no GPU counters here, e.g. in a virtual machine: just wait)
  if ($n -eq 0) { $n = 1; $left = $Seconds - $watch.Elapsed.TotalSeconds; if ($left -gt 0) { Start-Sleep -Milliseconds ([int]($left * 1000)) } }
  $elapsed = $watch.Elapsed.TotalSeconds
  $a1 = CpuSeconds $app; $k1 = CpuSeconds $app -Kernel; $d1 = CpuSeconds $dwm
  $inv = [Globalization.CultureInfo]::InvariantCulture
  [string]::Format($inv, 'app CPU {0:F1} % (kernel {1:F1} %)   dwm CPU {2:F1} %   app GPU {3:F1} %   dwm GPU {4:F1} %',
    ($a1 - $a0) / $elapsed * 100, ($k1 - $k0) / $elapsed * 100, ($d1 - $d0) / $elapsed * 100, $gpuApp / $n, $gpuDwm / $n)
  $lines = @(Get-Content $log -ErrorAction SilentlyContinue)
  if ($Check) {
    $bad = @($lines | Where-Object { $_ -match 'CHECK .* differ' })
    "self-check: $($bad.Count) frames differ"
    $bad | Select-Object -First 8 | ForEach-Object { '  ' + ($_ -replace '^\S+ CHECK ', '') }
  } else {
    $lines | Where-Object { $_ -match ' fps ' } | Select-Object -Last 1 | ForEach-Object { $_ -replace '^\S+ ', '' }
    $screens = @($lines | Where-Object { $_ -match '^\S+\s+\d+x\d+: update' })
    $count = @([System.Windows.Forms.Screen]::AllScreens).Count
    $screens | Select-Object -Last $count | ForEach-Object { '  ' + ($_ -replace '^\S+\s+', '') }
  }
} finally {
  foreach ($k in $vars.Keys) { Remove-Item "env:$k" -ErrorAction SilentlyContinue }
  if (-not $Keep) { Get-Process JuleHygge -ErrorAction SilentlyContinue | Stop-Process -Force }
}
