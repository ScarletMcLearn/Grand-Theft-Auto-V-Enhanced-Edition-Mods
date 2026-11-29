$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$fixture=Join-Path (Join-Path $root 'Engine Tests') ('cli-'+[guid]::NewGuid().ToString('N'))
$source=Join-Path $fixture 'Source'; $game=Join-Path $fixture 'Game'; $state=Join-Path $fixture 'State'
$cli=Join-Path $PSScriptRoot 'Manage-Mods.ps1'
New-Item -ItemType Directory -Path $source,$game,$state -Force | Out-Null
Set-Content -LiteralPath (Join-Path $game 'game-version.txt') -Value '1.0.1013.20'
Set-Content -LiteralPath (Join-Path $game 'unrelated.txt') -Value 'keep'
Copy-Item -LiteralPath (Join-Path $root 'Profiles\Rampage.json'),(Join-Path $root 'Profiles\Vanilla.json') -Destination $fixture
$definitions=@(
    @{name='Script Hook V';version='fixture';dependencies=@();paths=@('loader.txt')},
    @{name='Rampage';version='fixture';dependencies=@('Script Hook V');paths=@('RampageFiles\Settings.json','RampageFiles\Favourite Vehicles\VehicleData.json')},
    @{name='DirectStorageFix';version='fixture';dependencies=@('Script Hook V');paths=@('fix.txt')}
)
$components=@(foreach($d in $definitions) {
    $files=@(foreach($relative in $d.paths) {
        $p=Join-Path $source $relative; New-Item -ItemType Directory -Path (Split-Path -Parent $p) -Force | Out-Null
        Set-Content -LiteralPath $p -Value "placeholder $relative"
        @{source=$relative;destination=$relative;sha256=(Get-FileHash -LiteralPath $p).Hash;mutable=($relative -like 'RampageFiles\*')}
    })
    @{name=$d.name;version=$d.version;dependencies=$d.dependencies;files=$files}
})
@{schema=1;components=$components} | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $fixture 'Components.json')
$passed=0
function Check([string]$label,[scriptblock]$test) { try { & $test; $script:passed++; "PASS $label" } catch { "FAIL $label : $_"; throw } }
function Expect([string]$text,[scriptblock]$test) { try { & $test | Out-Null } catch { if ($_.Exception.Message -like "*$text*") { return }; throw }; throw "Expected error: $text" }
Check 'security gate' { Expect 'BLOCKED' { & $cli -Action Enable } }
Check 'real save location unavailable' { Expect 'save location has not been verified' { & $cli -Action BackupGameSaves } }
Check 'fixture saves backed up read-only' { $save=Join-Path $fixture 'Save Fixtures'; New-Item -ItemType Directory -Path $save | Out-Null; Set-Content -LiteralPath (Join-Path $save 'SGTA50000') -Value 'fixture save'; Set-Content -LiteralPath (Join-Path $save 'private.txt') -Value 'not a save'; $hash=(Get-FileHash -LiteralPath (Join-Path $save 'SGTA50000')).Hash; $dest=& $cli -Action BackupGameSaves -FixtureRoot $fixture; if ((Get-FileHash -LiteralPath (Join-Path $dest 'SGTA50000')).Hash -ne $hash -or (Get-FileHash -LiteralPath (Join-Path $save 'SGTA50000')).Hash -ne $hash -or (Test-Path -LiteralPath (Join-Path $dest 'private.txt'))) { throw 'save backup mismatch or unexpected file' } }
Check 'clean verify' { if ((& $cli -Action Verify -FixtureRoot $fixture) -notmatch 'disabled') { throw 'expected disabled' } }
Check 'dry run enable' { & $cli -Action Enable -FixtureRoot $fixture -WhatIf; if (Test-Path -LiteralPath (Join-Path $game 'loader.txt')) { throw 'dry run wrote file' } }
Check 'enable' { if ((& $cli -Action Enable -FixtureRoot $fixture) -ne 'enabled') { throw 'enable failed' } }
Check 'repeat enable' { if ((& $cli -Action Enable -FixtureRoot $fixture) -ne 'enabled') { throw 'repeat failed' } }
Check 'enabled verify' { if ((& $cli -Action Verify -FixtureRoot $fixture) -notmatch 'enabled') { throw 'expected enabled' } }
Check 'dry run Vanilla' { & $cli -Action Enable -Profile Vanilla -FixtureRoot $fixture -WhatIf; if (!(Test-Path -LiteralPath (Join-Path $game 'loader.txt'))) { throw 'dry run removed file' } }
Check 'legacy ledger refused and preserved' { $p=Join-Path $state 'deployment.json'; $original=Get-Content -LiteralPath $p -Raw; $old=$original | ConvertFrom-Json; $old.schema=1; $old | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $p; try { Expect 'ledger incomplete or invalid' { & $cli -Action Status -FixtureRoot $fixture }; if (!(Test-Path -LiteralPath $p)) { throw 'legacy ledger removed' } } finally { Set-Content -LiteralPath $p -Value $original } }
Set-Content -LiteralPath (Join-Path $game 'RampageFiles\Settings.json') -Value 'custom settings'
Set-Content -LiteralPath (Join-Path $game 'RampageFiles\Favourite Vehicles\VehicleData.json') -Value 'custom favorites'
Check 'backup dry run' { & $cli -Action Backup -FixtureRoot $fixture -WhatIf; if (Test-Path -LiteralPath (Join-Path $state 'Backups')) { throw 'dry run created backup' } }
Check 'standalone backups' { $one=& $cli -Action Backup -FixtureRoot $fixture; $two=& $cli -Action Backup -FixtureRoot $fixture; if ($one -eq $two -or !(Test-Path -LiteralPath (Join-Path $one 'backup-complete.json')) -or !(Test-Path -LiteralPath (Join-Path $two 'backup-complete.json'))) { throw 'backup missing or overwritten' } }
Check 'verified backup status' { $status=@(& $cli -Action Status -FixtureRoot $fixture) -join "`n"; if ($status -notmatch 'Verified backups: 2; incomplete or invalid: 0') { throw 'verified backup status incorrect' } }
Check 'incomplete backup flagged' { $p=Join-Path (Join-Path $state 'Backups') 'incomplete-fixture'; New-Item -ItemType Directory -Path $p | Out-Null; try { Expect 'Incomplete or invalid backups' { & $cli -Action Verify -FixtureRoot $fixture } } finally { Remove-Item -LiteralPath $p } }
Check 'corrupt backup rejected' { $backup=Get-ChildItem -LiteralPath (Join-Path $state 'Backups') -Directory | Sort-Object Name | Select-Object -First 1; $p=Join-Path $backup.FullName 'loader.txt'; $copy=Join-Path $fixture 'backup-test-copy'; Copy-Item -LiteralPath $p -Destination $copy; Add-Content -LiteralPath $p -Value 'corrupt'; try { Expect 'Corrupted backup' { & $cli -Action Restore -FixtureRoot $fixture -BackupPath $backup.FullName -Replace } } finally { Copy-Item -LiteralPath $copy -Destination $p -Force; Remove-Item -LiteralPath $copy } }
Check 'restore preserves current data' {
    $snapshot=(Get-ChildItem -LiteralPath (Join-Path $state 'Backups') -Directory | Sort-Object Name | Select-Object -First 1).FullName
    $settings=Join-Path $game 'RampageFiles\Settings.json'; Set-Content -LiteralPath $settings -Value 'newer settings'
    Expect 'Restore collision' { & $cli -Action Restore -FixtureRoot $fixture -BackupPath $snapshot }
    & $cli -Action Restore -FixtureRoot $fixture -BackupPath $snapshot -Replace -WhatIf
    if ((Get-Content -LiteralPath $settings) -ne 'newer settings') { throw 'dry run changed data' }
    & $cli -Action Restore -FixtureRoot $fixture -BackupPath $snapshot -Replace | Out-Null
    if ((Get-Content -LiteralPath $settings) -ne 'custom settings') { throw 'restore failed' }
    $found=@(Get-ChildItem -LiteralPath (Join-Path $state 'Backups') -Directory | Where-Object { $p=Join-Path $_.FullName 'RampageFiles\Settings.json'; (Test-Path -LiteralPath $p) -and (Get-Content -LiteralPath $p) -eq 'newer settings' })
    if (!$found.Count) { throw 'current settings were not backed up' }
}
Check 'verified backup selection' { $settings=Join-Path $game 'RampageFiles\Settings.json'; Set-Content -LiteralPath $settings -Value 'selection test'; & $cli -Action Restore -FixtureRoot $fixture -BackupChoice 2 -Replace | Out-Null; if ((Get-Content -LiteralPath $settings) -ne 'custom settings') { throw 'selected backup not restored' }; Expect 'Invalid backup selection' { & $cli -Action Restore -FixtureRoot $fixture -BackupChoice 999 } }
Check 'verified temporary copy protects existing file' {
    Import-Module (Join-Path $PSScriptRoot 'ModManager.psm1') -Force -DisableNameChecking
    $destination=Join-Path $fixture 'copy-test.txt'; Set-Content -LiteralPath $destination -Value 'original'
    $sourceFile=Join-Path $source 'loader.txt'
    Expect 'Temporary copy hash mismatch' { & (Get-Module ModManager) { param($s,$d) Copy-VerifiedReplacement $s $d ('0'*64) $true } $sourceFile $destination }
    if ((Get-Content -LiteralPath $destination) -ne 'original') { throw 'existing destination was modified' }
    if (@(Get-ChildItem -LiteralPath $fixture -Filter '.modmanager-*.tmp' -File -Force).Count) { throw 'temporary file remains after handled failure' }
}
Check 'switch Vanilla' { if ((& $cli -Action Enable -Profile Vanilla -FixtureRoot $fixture) -ne 'disabled') { throw 'disable failed' }; if (Test-Path -LiteralPath (Join-Path $game 'loader.txt')) { throw 'managed file remains' } }
Check 'repeat disable' { if ((& $cli -Action Disable -FixtureRoot $fixture) -ne 'disabled') { throw 'repeat disable failed' } }
Check 'restore configurations' { & $cli -Action Enable -FixtureRoot $fixture | Out-Null; if ((Get-Content -LiteralPath (Join-Path $game 'RampageFiles\Settings.json')) -ne 'custom settings' -or (Get-Content -LiteralPath (Join-Path $game 'RampageFiles\Favourite Vehicles\VehicleData.json')) -ne 'custom favorites') { throw 'configuration lost' } }
Check 'unresolved artifact blocks status' { $p=Join-Path $state 'journal.next.json'; Set-Content -LiteralPath $p -Value 'evidence'; try { Expect 'Interrupted transaction' { & $cli -Action Status -FixtureRoot $fixture } } finally { Remove-Item -LiteralPath $p } }
Check 'recover committed transaction' {
    Import-Module (Join-Path $PSScriptRoot 'ModManager.psm1') -Force -DisableNameChecking
    $inventory=Get-Content -LiteralPath (Join-Path $fixture 'Components.json') -Raw | ConvertFrom-Json
    $profile=Get-Content -LiteralPath (Join-Path $fixture 'Rampage.json') -Raw | ConvertFrom-Json
    $m=Convert-InventoryProfile $inventory $profile
    $identity=& (Get-Module ModManager) { param($value) Get-ManifestIdentity $value } $m
    $entries=@(foreach($f in $m.files) { @{destination=$f.destination;hash=(Get-FileHash -LiteralPath (Join-Path $game $f.destination)).Hash} })
    @{schema=1;id=[guid]::NewGuid().ToString('N');operation='install';target=[IO.Path]::GetFullPath($game);manifest=$identity;completed=@($m.files.destination);files=$entries} | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $state 'journal.json')
    if ((& $cli -Action Recover -FixtureRoot $fixture) -ne 'recovered') { throw 'wrong recovery status' }
    if (Test-Path -LiteralPath (Join-Path $state 'journal.json')) { throw 'journal remains' }
}
Check 'recovery no transaction' { if ((& $cli -Action Recover -FixtureRoot $fixture) -ne 'no transaction') { throw 'wrong recovery status' } }
Check 'uninstall preserves unrelated' { & $cli -Action Uninstall -FixtureRoot $fixture | Out-Null; foreach($c in $components) { foreach($f in $c.files) { if (Test-Path -LiteralPath (Join-Path $game $f.destination)) { throw "managed file remains: $($f.destination)" } } }; if ((Get-Content -LiteralPath (Join-Path $game 'unrelated.txt')) -ne 'keep') { throw 'unrelated changed' }; if (@(Get-ChildItem -LiteralPath (Join-Path $state 'Backups') -Directory).Count -lt 2) { throw 'backups missing' } }
Check 'disabled backup refused' { Expect 'Backup requires an enabled' { & $cli -Action Backup -FixtureRoot $fixture } }
Check 'destination collision' { $p=Join-Path $game 'loader.txt'; Set-Content -LiteralPath $p -Value 'unmanaged'; try { Expect 'Destination collision' { & $cli -Action Enable -FixtureRoot $fixture } } finally { Remove-Item -LiteralPath $p } }
Check 'invalid hash' { $p=Join-Path $source 'loader.txt'; Add-Content -LiteralPath $p -Value 'tamper'; Expect 'hash mismatch' { & $cli -Action Enable -FixtureRoot $fixture } }
Check 'invalid profile parameter' { Expect 'ValidateSet' { & $cli -Action Enable -Profile 'unknown' -FixtureRoot $fixture } }
Check 'invalid profile contents' { $p=Join-Path $fixture 'Rampage.json'; $original=Get-Content -LiteralPath $p -Raw; $changed=$original | ConvertFrom-Json; $changed.components=@('unknown'); $changed | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $p; try { Expect 'Unknown component' { & $cli -Action Verify -FixtureRoot $fixture } } finally { Set-Content -LiteralPath $p -Value $original } }
Check 'unsupported game version' { Set-Content -LiteralPath (Join-Path $game 'game-version.txt') -Value '0'; Expect 'Unsupported' { & $cli -Action Verify -FixtureRoot $fixture } }
"TOTAL CLI PASS $passed"
