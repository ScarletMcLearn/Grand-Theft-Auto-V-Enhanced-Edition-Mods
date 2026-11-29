$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$run=Join-Path (Join-Path $root 'Engine Tests') ('launcher test '+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path (Join-Path $run 'Scripts') -Force | Out-Null
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Manage-Mods.ps1'),(Join-Path $PSScriptRoot 'ModManager.psm1') -Destination (Join-Path $run 'Scripts')
Copy-Item -LiteralPath (Join-Path $root 'Enable Mods.cmd'),(Join-Path $root 'Backup Game Saves.cmd') -Destination $run
$count=0
foreach($case in @(@{file='Enable Mods.cmd';expected='BLOCKED'},@{file='Backup Game Saves.cmd';expected='save location has not been verified'})) {
    $start=[Diagnostics.ProcessStartInfo]::new(); $start.FileName='cmd.exe'; $start.UseShellExecute=$false; $start.CreateNoWindow=$true
    $start.RedirectStandardOutput=$true; $start.RedirectStandardError=$true
    $start.Arguments='/d /c call "'+(Join-Path $run $case.file)+'" < NUL'
    $process=[Diagnostics.Process]::Start($start); $out=$process.StandardOutput.ReadToEnd(); $err=$process.StandardError.ReadToEnd(); $process.WaitForExit()
    if ($process.ExitCode -eq 0 -or ($out+$err) -notlike "*$($case.expected)*") { throw "Launcher failed gate/report check: $($case.file), exit $($process.ExitCode): $out $err" }
    $count++; "PASS launcher $($case.file): blocked, nonzero exit, space-containing path"
}
Set-Content -LiteralPath (Join-Path $run 'Scripts\Test-SharedEngine.ps1') -Value "throw 'intentional suite failure'"
$start=[Diagnostics.ProcessStartInfo]::new(); $start.FileName='pwsh.exe'; $start.UseShellExecute=$false; $start.CreateNoWindow=$true; $start.RedirectStandardOutput=$true; $start.RedirectStandardError=$true
$start.ArgumentList.Add('-NoProfile'); $start.ArgumentList.Add('-File'); $start.ArgumentList.Add((Join-Path $run 'Scripts\Manage-Mods.ps1')); $start.ArgumentList.Add('-Action'); $start.ArgumentList.Add('Test')
$process=[Diagnostics.Process]::Start($start); $out=$process.StandardOutput.ReadToEnd(); $err=$process.StandardError.ReadToEnd(); $process.WaitForExit()
if ($process.ExitCode -eq 0 -or ($out+$err) -notlike '*intentional suite failure*') { throw 'Unified test runner did not propagate the injected suite failure.' }
$count++; 'PASS unified runner propagates failed suite'
"TOTAL LAUNCHER PASS $count"
