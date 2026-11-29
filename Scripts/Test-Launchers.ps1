$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$launcherRoot=if (Test-Path -LiteralPath (Join-Path $root 'Enable Mods.cmd')) { $root } else { Join-Path (Split-Path -Parent $root) 'Grand-Theft-Auto-V-Enhanced-Edition-Mods' }
$run=Join-Path (Join-Path $root 'Engine Tests') ('launcher test '+[guid]::NewGuid().ToString('N'))
$operational=Join-Path $run 'GTA V Enhanced Mods\Scripts'
New-Item -ItemType Directory -Path $operational -Force | Out-Null
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Manage-Mods.ps1'),(Join-Path $PSScriptRoot 'ModManager.psm1') -Destination $operational
Copy-Item -LiteralPath (Join-Path $launcherRoot 'Enable Mods.cmd'),(Join-Path $launcherRoot 'Backup Game Saves.cmd') -Destination $run
$count=0
$probe=Join-Path $run 'layout with spaces'
$probeScripts=Join-Path $probe 'GTA V Enhanced Mods\Scripts'
New-Item -ItemType Directory -Path $probeScripts -Force | Out-Null
Set-Content -LiteralPath (Join-Path $probeScripts 'Manage-Mods.ps1') -Value 'param([string]$Action,[switch]$Interactive) Write-Output "ACTION=$Action INTERACTIVE=$([bool]$Interactive)"; exit 0'
$launchers=@(
    @{file='Mod Status.cmd';action='Status'},@{file='Enable Mods.cmd';action='Enable'},@{file='Disable Mods.cmd';action='Disable'},
    @{file='Verify Mods.cmd';action='Verify'},@{file='Backup Mods.cmd';action='Backup'},@{file='Restore Mods.cmd';action='Restore'},
    @{file='Backup Game Saves.cmd';action='BackupGameSaves'},@{file='Recover Mods.cmd';action='Recover'},@{file='Uninstall Mods.cmd';action='Uninstall'},@{file='Run Tests.cmd';action='Test'}
)
foreach($case in $launchers) {
    $path=Join-Path $probe ('GTA V - '+$case.file)
    Copy-Item -LiteralPath (Join-Path $launcherRoot $case.file) -Destination $path
    $start=[Diagnostics.ProcessStartInfo]::new(); $start.FileName='cmd.exe'; $start.UseShellExecute=$false; $start.CreateNoWindow=$true; $start.RedirectStandardOutput=$true; $start.RedirectStandardError=$true
    $start.Arguments='/d /c call "'+$path+'" < NUL'
    $process=[Diagnostics.Process]::Start($start); $out=$process.StandardOutput.ReadToEnd(); $err=$process.StandardError.ReadToEnd(); $process.WaitForExit()
    $interactive=$case.action -in 'Enable','Disable','Backup','Restore','Recover','Uninstall'
    if ($process.ExitCode -ne 0 -or ($out+$err) -notlike "*ACTION=$($case.action) INTERACTIVE=$interactive*") { throw "Launcher action mismatch: $($case.file): $out $err" }
    $count++; "PASS launcher layout and action: $($case.file)"
}
foreach($case in @(@{file='Enable Mods.cmd';expected='BLOCKED'},@{file='Backup Game Saves.cmd';expected='save location has not been verified'})) {
    $start=[Diagnostics.ProcessStartInfo]::new(); $start.FileName='cmd.exe'; $start.UseShellExecute=$false; $start.CreateNoWindow=$true
    $start.RedirectStandardOutput=$true; $start.RedirectStandardError=$true
    $start.Arguments='/d /c call "'+(Join-Path $run $case.file)+'" < NUL'
    $process=[Diagnostics.Process]::Start($start); $out=$process.StandardOutput.ReadToEnd(); $err=$process.StandardError.ReadToEnd(); $process.WaitForExit()
    if ($process.ExitCode -eq 0 -or ($out+$err) -notlike "*$($case.expected)*") { throw "Launcher failed gate/report check: $($case.file), exit $($process.ExitCode): $out $err" }
    $count++; "PASS launcher $($case.file): blocked, nonzero exit, space-containing path"
}
$manager=Join-Path $operational 'Manage-Mods.ps1'; $managerRoot=Split-Path -Parent $operational
$fixture=Join-Path (Join-Path $managerRoot 'Engine Tests') ('selection-'+[guid]::NewGuid().ToString('N'))
$src=Join-Path $fixture 'Source'; $game=Join-Path $fixture 'Game'; $state=Join-Path $fixture 'State'
New-Item -ItemType Directory -Path $src,$game,$state,(Join-Path $src 'RampageFiles') -Force | Out-Null
Set-Content -LiteralPath (Join-Path $game 'game-version.txt') -Value '1.0.1013.20'
Copy-Item -LiteralPath (Join-Path $root 'Profiles\Rampage.json'),(Join-Path $root 'Profiles\Vanilla.json') -Destination $fixture
$defs=@(@{name='Script Hook V';dependencies=@();file='loader.txt'},@{name='Rampage';dependencies=@('Script Hook V');file='RampageFiles\Settings.json'},@{name='DirectStorageFix';dependencies=@('Script Hook V');file='fix.txt'})
$components=@(foreach($d in $defs){$p=Join-Path $src $d.file; Set-Content -LiteralPath $p -Value ('original '+$d.file); @{name=$d.name;version='fixture';dependencies=$d.dependencies;files=@(@{source=$d.file;destination=$d.file;sha256=(Get-FileHash -LiteralPath $p).Hash;mutable=($d.name -eq 'Rampage')})}})
@{schema=1;components=$components} | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $fixture 'Components.json')
& $manager -Action Enable -FixtureRoot $fixture | Out-Null
$backup=& $manager -Action Backup -FixtureRoot $fixture
$settings=Join-Path $game 'RampageFiles\Settings.json'; Set-Content -LiteralPath $settings -Value 'newer fixture setting'
New-Item -ItemType Directory -Path (Join-Path (Join-Path $state 'Backups') 'incomplete-fixture') | Out-Null
$restoreLauncher=Join-Path $run 'GTA V - Restore Mods.cmd'; Copy-Item -LiteralPath (Join-Path $launcherRoot 'Restore Mods.cmd') -Destination $restoreLauncher
$start=[Diagnostics.ProcessStartInfo]::new(); $start.FileName='cmd.exe'; $start.UseShellExecute=$false; $start.CreateNoWindow=$true; $start.RedirectStandardOutput=$true; $start.RedirectStandardError=$true; $start.RedirectStandardInput=$true
$start.Arguments='/d /c call "'+$restoreLauncher+'" -FixtureRoot "'+$fixture+'"'
$process=[Diagnostics.Process]::Start($start); $process.StandardInput.WriteLine('1'); $process.StandardInput.WriteLine('NO'); $process.StandardInput.Close(); $out=$process.StandardOutput.ReadToEnd(); $err=$process.StandardError.ReadToEnd(); $process.WaitForExit()
if ($process.ExitCode -eq 0 -or ($out+$err) -notlike '*Restore cancelled*' -or (Get-Content -LiteralPath $settings) -ne 'newer fixture setting') { throw "Restore launcher failed to preserve settings after cancellation: $out $err" }
$count++; 'PASS launcher declines replacement and preserves settings'
$process=[Diagnostics.Process]::Start($start); $process.StandardInput.WriteLine('1'); $process.StandardInput.WriteLine('REPLACE'); $process.StandardInput.Close(); $out=$process.StandardOutput.ReadToEnd(); $err=$process.StandardError.ReadToEnd(); $process.WaitForExit()
if ($process.ExitCode -ne 0 -or ($out+$err) -notlike "*$backup*" -or ($out+$err) -like '*incomplete-fixture*' -or (Get-Content -LiteralPath $settings) -ne 'original RampageFiles\Settings.json') { throw "Restore launcher selection failed: $out $err" }
$preserved=@(Get-ChildItem -LiteralPath (Join-Path $state 'Backups') -Directory | Where-Object { $p=Join-Path $_.FullName 'RampageFiles\Settings.json'; (Test-Path -LiteralPath $p) -and (Get-Content -LiteralPath $p) -eq 'newer fixture setting' })
if (-not $preserved.Count) { throw 'Restore launcher did not preserve current settings.' }
$count++; 'PASS launcher selects verified backup and preserves replaced fixture settings'
Set-Content -LiteralPath (Join-Path $operational 'Test-SharedEngine.ps1') -Value "throw 'intentional suite failure'"
$start=[Diagnostics.ProcessStartInfo]::new(); $start.FileName='pwsh.exe'; $start.UseShellExecute=$false; $start.CreateNoWindow=$true; $start.RedirectStandardOutput=$true; $start.RedirectStandardError=$true
$start.ArgumentList.Add('-NoProfile'); $start.ArgumentList.Add('-File'); $start.ArgumentList.Add((Join-Path $operational 'Manage-Mods.ps1')); $start.ArgumentList.Add('-Action'); $start.ArgumentList.Add('Test')
$process=[Diagnostics.Process]::Start($start); $out=$process.StandardOutput.ReadToEnd(); $err=$process.StandardError.ReadToEnd(); $process.WaitForExit()
if ($process.ExitCode -eq 0 -or ($out+$err) -notlike '*intentional suite failure*') { throw 'Unified test runner did not propagate the injected suite failure.' }
$count++; 'PASS unified runner propagates failed suite'
$start=[Diagnostics.ProcessStartInfo]::new(); $start.FileName='pwsh.exe'; $start.UseShellExecute=$false; $start.CreateNoWindow=$true; $start.RedirectStandardOutput=$true; $start.RedirectStandardError=$true
$start.ArgumentList.Add('-NoProfile'); $start.ArgumentList.Add('-File'); $start.ArgumentList.Add((Join-Path $operational 'Manage-Mods.ps1')); $start.ArgumentList.Add('-Action'); $start.ArgumentList.Add('Status')
$process=[Diagnostics.Process]::Start($start); $out=$process.StandardOutput.ReadToEnd(); $err=$process.StandardError.ReadToEnd(); $process.WaitForExit()
if ($process.ExitCode -eq 0 -or ($out+$err) -notlike '*Staged component integrity: FAILED*') { throw 'Status concealed an integrity verification failure.' }
$count++; 'PASS status returns nonzero on integrity failure'
"TOTAL LAUNCHER PASS $count"
