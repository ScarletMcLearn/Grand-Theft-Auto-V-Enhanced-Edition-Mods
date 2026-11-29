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
'TOTAL INTERRUPTION PASS 1'
