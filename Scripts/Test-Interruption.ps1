$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$fixture=Join-Path (Join-Path $root 'Engine Tests') ('interrupt-'+[guid]::NewGuid().ToString('N'))
$source=Join-Path $fixture 'Source'; $target=Join-Path $fixture 'Game'; $state=Join-Path $fixture 'State'
New-Item -ItemType Directory -Path $source,$target,$state -Force | Out-Null
$original=Join-Path $source 'component.txt'; Set-Content -LiteralPath $original -Value 'harmless fixture component'
Set-Content -LiteralPath (Join-Path $target 'unrelated.txt') -Value 'keep this'
$manifest=@{schema=1;name='interruption fixture';files=@(@{source='component.txt';destination='component.txt';hash=(Get-FileHash -LiteralPath $original).Hash;mutable=$false})}
$manifest | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $fixture 'manifest.json')
$signal=Join-Path $fixture 'checkpoint.signal'
$start=[Diagnostics.ProcessStartInfo]::new(); $start.FileName='pwsh.exe'; $start.UseShellExecute=$false; $start.CreateNoWindow=$true
$start.ArgumentList.Add('-NoProfile'); $start.ArgumentList.Add('-File'); $start.ArgumentList.Add((Join-Path $PSScriptRoot 'Test-Interruption-Worker.ps1')); $start.ArgumentList.Add('-Fixture'); $start.ArgumentList.Add($fixture)
$start.Environment['MOD_MANAGER_TEST_CHECKPOINT']='copy-open'; $start.Environment['MOD_MANAGER_TEST_SIGNAL']=$signal
$worker=[Diagnostics.Process]::Start($start)
try {
    $deadline=[DateTime]::UtcNow.AddSeconds(25)
    while (-not (Test-Path -LiteralPath $signal) -and -not $worker.HasExited -and [DateTime]::UtcNow -lt $deadline) { Start-Sleep -Milliseconds 100; $worker.Refresh() }
    if (-not (Test-Path -LiteralPath $signal)) { throw 'Worker did not reach the isolated copy checkpoint.' }
    $worker.Kill(); if (-not $worker.WaitForExit(10000)) { throw 'Fixture worker did not terminate.' }
} finally { $worker.Refresh(); if (-not $worker.HasExited) { $worker.Kill(); $null=$worker.WaitForExit(10000) }; $worker.Dispose() }
Import-Module (Join-Path $PSScriptRoot 'ModManager.psm1') -Force -DisableNameChecking
$journal=Join-Path $state 'journal.json'; $artifacts=@(Get-ChildItem -LiteralPath $target -Filter '.modmanager-*.tmp' -File -Force)
if (!(Test-Path -LiteralPath $journal) -or $artifacts.Count -ne 1 -or (Test-Path -LiteralPath (Join-Path $target 'component.txt')) -or (Test-Path -LiteralPath (Join-Path $state 'deployment.json'))) { throw 'Interrupted fixture filesystem state was not preserved as expected.' }
for($i=0;$i -lt 2;$i++) { $failed=$false; try { Recover-Managed $manifest $source $target $state | Out-Null } catch { if ($_.Exception.Message -notlike '*Transaction-owned temporary file*') { throw }; $failed=$true }; if (-not $failed) { throw 'Recovery unexpectedly accepted ambiguous temporary data.' } }
if (!(Test-Path -LiteralPath $journal) -or !(Test-Path -LiteralPath $artifacts[0].FullName) -or (Get-Content -LiteralPath (Join-Path $target 'unrelated.txt')) -ne 'keep this') { throw 'Recovery changed evidence or unrelated data.' }
'PASS genuine worker termination during installation copy; repeated recovery preserves evidence'
function New-InterruptionFixture {
    $dir=Join-Path (Join-Path $root 'Engine Tests') ('interrupt-'+[guid]::NewGuid().ToString('N'))
    $s=Join-Path $dir 'Source'; $t=Join-Path $dir 'Game'; $st=Join-Path $dir 'State'
    New-Item -ItemType Directory -Path $s,$t,$st,(Join-Path $s 'RampageFiles') -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $s 'component.txt') -Value 'component fixture'
    Set-Content -LiteralPath (Join-Path $s 'RampageFiles\Settings.json') -Value 'default settings'
    Set-Content -LiteralPath (Join-Path $t 'unrelated.txt') -Value 'keep this'
    $m=@{schema=1;name='interruption fixture';files=@(@{source='component.txt';destination='component.txt';hash=(Get-FileHash -LiteralPath (Join-Path $s 'component.txt')).Hash;mutable=$false},@{source='RampageFiles\Settings.json';destination='RampageFiles\Settings.json';hash=(Get-FileHash -LiteralPath (Join-Path $s 'RampageFiles\Settings.json')).Hash;mutable=$true})}
    $m | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $dir 'manifest.json')
    [pscustomobject]@{Dir=$dir;Source=$s;Target=$t;State=$st;Manifest=$m}
}
function Stop-FixtureWorker($f,[string]$operation,[string]$checkpoint,[string]$backup='') {
    $marker=Join-Path $f.Dir ('signal-'+[guid]::NewGuid().ToString('N'))
    $info=[Diagnostics.ProcessStartInfo]::new(); $info.FileName='pwsh.exe'; $info.UseShellExecute=$false; $info.CreateNoWindow=$true
    foreach($argument in @('-NoProfile','-File',(Join-Path $PSScriptRoot 'Test-Interruption-Worker.ps1'),'-Fixture',$f.Dir,'-Operation',$operation)) { $info.ArgumentList.Add($argument) }
    if ($backup) { $info.ArgumentList.Add('-BackupPath'); $info.ArgumentList.Add($backup) }
    $info.Environment['MOD_MANAGER_TEST_CHECKPOINT']=$checkpoint; $info.Environment['MOD_MANAGER_TEST_SIGNAL']=$marker
    $child=[Diagnostics.Process]::Start($info)
    try {
        $deadline=[DateTime]::UtcNow.AddSeconds(25)
        while (-not (Test-Path -LiteralPath $marker) -and -not $child.HasExited -and [DateTime]::UtcNow -lt $deadline) { Start-Sleep -Milliseconds 100; $child.Refresh() }
        if (-not (Test-Path -LiteralPath $marker)) { throw "Worker did not reach $operation / $checkpoint." }
        $child.Kill(); if (-not $child.WaitForExit(10000)) { throw 'Fixture worker did not terminate.' }
    } finally { $child.Refresh(); if (-not $child.HasExited) { $child.Kill(); $null=$child.WaitForExit(10000) }; $child.Dispose() }
}
function Expect-RecoveryError($f,[string]$text) {
    $failed=$false
    try { Recover-Managed $f.Manifest $f.Source $f.Target $f.State | Out-Null } catch { if ($_.Exception.Message -notlike "*$text*") { throw }; $failed=$true }
    if (-not $failed) { throw "Expected recovery error: $text" }
    if ((Get-Content -LiteralPath (Join-Path $f.Target 'unrelated.txt')) -ne 'keep this') { throw 'Unrelated fixture changed.' }
}
$f=New-InterruptionFixture
Stop-FixtureWorker $f 'Install' 'install-before-ledger'
if ((Recover-Managed $f.Manifest $f.Source $f.Target $f.State) -ne 'recovered' -or (Test-Path -LiteralPath (Join-Path $f.Target 'component.txt')) -or (Recover-Managed $f.Manifest $f.Source $f.Target $f.State) -ne 'no transaction') { throw 'Pre-ledger install recovery failed.' }
'PASS genuine interruption before installation ledger commit'
$f=New-InterruptionFixture; Install-Managed $f.Manifest $f.Source $f.Target $f.State | Out-Null
Set-Content -LiteralPath (Join-Path $f.Target 'RampageFiles\Settings.json') -Value 'custom settings'
Stop-FixtureWorker $f 'Remove' 'remove-after-delete'
if ((Recover-Managed $f.Manifest $f.Source $f.Target $f.State) -ne 'recovered' -or (Test-Deployment $f.Manifest $f.Target $f.State) -ne 'enabled' -or (Get-Content -LiteralPath (Join-Path $f.Target 'RampageFiles\Settings.json')) -ne 'custom settings') { throw 'Interrupted removal recovery failed.' }
'PASS genuine interruption after managed file removal'
$f=New-InterruptionFixture; Install-Managed $f.Manifest $f.Source $f.Target $f.State | Out-Null
$backup=Backup-Managed $f.Manifest $f.Source $f.Target $f.State
Set-Content -LiteralPath (Join-Path $f.Target 'RampageFiles\Settings.json') -Value 'newer settings'
Stop-FixtureWorker $f 'Restore' 'copy-open' $backup
Expect-RecoveryError $f 'Interrupted restore requires manual inspection'
if ((Get-Content -LiteralPath (Join-Path $f.Target 'RampageFiles\Settings.json')) -ne 'newer settings' -or !(Test-Path -LiteralPath (Join-Path $f.State 'journal.json'))) { throw 'Interrupted restore lost existing data or evidence.' }
'PASS genuine interruption during configuration replacement; manual recovery required'
$f=New-InterruptionFixture; Install-Managed $f.Manifest $f.Source $f.Target $f.State | Out-Null
Stop-FixtureWorker $f 'Remove' 'remove-after-delete'
Stop-FixtureWorker $f 'Recover' 'copy-open'
Expect-RecoveryError $f 'Transaction-owned temporary file'; Expect-RecoveryError $f 'Transaction-owned temporary file'
if (!(Test-Path -LiteralPath (Join-Path $f.State 'journal.json'))) { throw 'Interrupted recovery lost journal.' }
'PASS genuine interruption during recovery copy; repeated recovery preserves evidence'
$f=New-InterruptionFixture; Install-Managed $f.Manifest $f.Source $f.Target $f.State | Out-Null
$completeBackup=Backup-Managed $f.Manifest $f.Source $f.Target $f.State
Stop-FixtureWorker $f 'Backup' 'backup-copy'
Expect-RecoveryError $f 'Incomplete backup requires manual inspection'
if (!(Test-Path -LiteralPath (Join-Path $completeBackup 'backup-complete.json'))) { throw 'Completed backup was lost.' }
'PASS genuine interruption during backup creation; completed backup preserved'
'TOTAL INTERRUPTION PASS 6'
