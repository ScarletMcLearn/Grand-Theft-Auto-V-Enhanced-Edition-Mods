$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'ModManager.psm1') -Force
$root=Join-Path (Split-Path -Parent $PSScriptRoot) ('Engine Tests\'+[guid]::NewGuid().ToString())
$src=Join-Path $root 'Source'; $dest=Join-Path $root 'Game With Spaces'; $state=Join-Path $root 'State'
New-Item -ItemType Directory -Path $src,$dest,$state -Force | Out-Null
Set-Content -LiteralPath (Join-Path $src 'test.txt') -Value 'harmless test data'
$hash=(Get-FileHash -LiteralPath (Join-Path $src 'test.txt')).Hash
$manifest=@{schema=1;name='fixture';files=@(@{source='test.txt';destination='test.txt';hash=$hash;mutable=$false})}
$inventory=@{schema=1;components=@(@{name='base';dependencies=@();files=@(@{source='test.txt';destination='test.txt';sha256=$hash;mutable=$false})},@{name='addon';dependencies=@('base');files=@()})}
function Expect([string]$message,[scriptblock]$command) { try { & $command | Out-Null } catch { if ($_.Exception.Message -like "*$message*") { return }; throw }; throw "Expected failure: $message" }
$passed=0
function Check([string]$name,[scriptblock]$command) { & $command; $script:passed++; "PASS $name" }
Check 'fixture integrity' { if (!(Test-ComponentManifest $manifest $src)) { throw 'Failed' } }
Check 'empty Vanilla manifest' { $empty=@{schema=1;name='Vanilla';files=@()}; if (!(Test-ComponentManifest $empty $src)) { throw 'Empty manifest rejected' } }
Check 'overlapping paths refused' { Expect 'must not overlap' { Install-Managed $manifest $src $src $state } }
Check 'disabled leftover detection' { $p=Join-Path $dest 'test.txt'; Set-Content -LiteralPath $p -Value 'unmanaged'; try { Expect 'Disabled state has leftover' { Test-Deployment $manifest $dest $state } } finally { Remove-Item -LiteralPath $p } }
Check 'inventory schema integration' { $profile=@{schema=1;name='fixture';components=@('base')}; $converted=Convert-InventoryProfile $inventory $profile; if (!(Test-ComponentManifest $converted $src)) { throw 'Inventory conversion failed' } }
Check 'real inventory schema' { $inventoryFile=Join-Path (Split-Path -Parent $PSScriptRoot) 'Manifests\Components.json'; $profileFile=Join-Path (Split-Path -Parent $PSScriptRoot) 'Profiles\Rampage.json'; if (!(Test-Path -LiteralPath $inventoryFile) -or !(Test-Path -LiteralPath $profileFile)) { throw 'Real inventory or profile missing' }; $real=Get-Content -LiteralPath $inventoryFile -Raw | ConvertFrom-Json; $profile=Get-Content -LiteralPath $profileFile -Raw | ConvertFrom-Json; $converted=Convert-InventoryProfile $real $profile; if (@($converted.files).Count -ne 21 -or @($converted.files | Where-Object { $_.destination -like '*NativeTrainer*' }).Count) { throw 'Unexpected inventory contents' } }
Check 'missing component dependency' { $profile=@{schema=1;name='bad';components=@('addon')}; Expect 'Missing dependency' { Convert-InventoryProfile $inventory $profile } }
Check 'direct module production gate' { Expect 'Security gate' { Install-Managed $manifest $src 'G:\Games\Grand Theft Auto V Enhanced' $state } }
Check 'unsafe path' { Expect 'Unsafe relative path' { Resolve-ManagedPath $dest '..\outside' } }
Check 'duplicate destination' { $bad=@{schema=1;name='bad';files=@($manifest.files[0],$manifest.files[0])}; Expect 'Duplicate manifest' { Test-ComponentManifest $bad $src } }
Check 'dry run' { Install-Managed $manifest $src $dest $state -WhatIf; if (Test-Path -LiteralPath (Join-Path $dest 'test.txt')) { throw 'dry run wrote file' } }
Check 'install and repeat' { Install-Managed $manifest $src $dest $state; Install-Managed $manifest $src $dest $state }
Check 'ledger tampering' { $ledger=Join-Path $state 'deployment.json'; $original=Get-Content -LiteralPath $ledger -Raw; $changed=$original.Replace($hash,('0'*64)); Set-Content -LiteralPath $ledger -Value $changed; try { Expect 'ledger tampered' { Test-Deployment $manifest $dest $state } } finally { Set-Content -LiteralPath $ledger -Value $original } }
Check 'changed file detection' { Add-Content -LiteralPath (Join-Path $dest 'test.txt') -Value 'changed'; Expect 'Managed file changed' { Test-Deployment $manifest $dest $state } }
Check 'exclusive lock' { Invoke-WithLock $state { Expect 'Another operation holds' { Invoke-WithLock $state { } } } }
Check 'target lock independent of state' { Invoke-WithLock $state { Expect 'Another operation holds' { Invoke-WithLock (Join-Path $root 'Other State') { } -Target $dest } } -Target $dest }
New-Item -ItemType Directory -Path (Join-Path $src 'RampageFiles') -Force | Out-Null
Set-Content -LiteralPath (Join-Path $src 'RampageFiles\Settings.json') -Value 'default settings'
$settingsHash=(Get-FileHash -LiteralPath (Join-Path $src 'RampageFiles\Settings.json')).Hash
$favoritesDir=Join-Path $src 'RampageFiles\Favourite Vehicles'; New-Item -ItemType Directory -Path $favoritesDir -Force | Out-Null
Set-Content -LiteralPath (Join-Path $favoritesDir 'VehicleData.json') -Value 'default favorites'
$favoritesHash=(Get-FileHash -LiteralPath (Join-Path $favoritesDir 'VehicleData.json')).Hash
$lifecycle=@{schema=1;name='lifecycle';files=@(@{source='test.txt';destination='test.txt';hash=$hash;mutable=$false},@{source='RampageFiles\Settings.json';destination='RampageFiles\Settings.json';hash=$settingsHash;mutable=$true},@{source='RampageFiles\Favourite Vehicles\VehicleData.json';destination='RampageFiles\Favourite Vehicles\VehicleData.json';hash=$favoritesHash;mutable=$true})}
$target2=Join-Path $root 'Lifecycle Game'; $state2=Join-Path $root 'Lifecycle State'; New-Item -ItemType Directory -Path $target2,$state2 -Force | Out-Null
Set-Content -LiteralPath (Join-Path $target2 'unrelated.txt') -Value 'keep me'
Check 'remove production gate' { Expect 'Security gate' { Remove-Managed $lifecycle $src 'G:\Games\Grand Theft Auto V Enhanced' $state2 } }
Check 'lifecycle install' { if ((Install-Managed $lifecycle $src $target2 $state2) -ne 'enabled') { throw 'install did not enable' } }
Set-Content -LiteralPath (Join-Path $target2 'RampageFiles\Settings.json') -Value 'custom settings'
Set-Content -LiteralPath (Join-Path $target2 'RampageFiles\Favourite Vehicles\VehicleData.json') -Value 'custom favorites'
$data=Join-Path $target2 'RampageFiles\Saved Vehicles'; New-Item -ItemType Directory -Path $data -Force | Out-Null
Set-Content -LiteralPath (Join-Path $data 'my-car.json') -Value '{"name":"car"}'
Check 'removal dry run' { if ((Remove-Managed $lifecycle $src $target2 $state2 -WhatIf) -ne 'Would remove managed files.') { throw 'wrong dry-run result' }; if (!(Test-Path -LiteralPath (Join-Path $target2 'test.txt'))) { throw 'dry run removed file' }; if (Test-Path -LiteralPath (Join-Path $state2 'Backups')) { throw 'dry run created backup' } }
Check 'invalid ledger prevents removal' { $p=Join-Path $state2 'deployment.json'; $saved=Get-Content -LiteralPath $p -Raw; Set-Content -LiteralPath $p -Value '{"files":[]}'; try { Expect 'ledger incomplete' { Remove-Managed $lifecycle $src $target2 $state2 } } finally { Set-Content -LiteralPath $p -Value $saved }; if (!(Test-Path -LiteralPath (Join-Path $target2 'test.txt'))) { throw 'removed on invalid ledger' } }
Check 'modified immutable prevents removal' { $p=Join-Path $target2 'test.txt'; Add-Content -LiteralPath $p -Value 'changed'; try { Expect 'Managed file changed' { Remove-Managed $lifecycle $src $target2 $state2 } } finally { Copy-Item -LiteralPath (Join-Path $src 'test.txt') -Destination $p -Force } }
Check 'untrusted executable is rejected' { $p=Join-Path $data 'unexpected.dll'; Set-Content -LiteralPath $p -Value 'not a real dll'; try { Expect 'Unsafe generated data file' { Remove-Managed $lifecycle $src $target2 $state2 } } finally { if (!(Test-Path -LiteralPath $p)) { throw 'unexpected file removed' }; Remove-Item -LiteralPath $p } }
Check 'removal rejects concurrent operation' { Invoke-WithLock $state2 { Expect 'Another operation holds' { Remove-Managed $lifecycle $src $target2 $state2 } } -Target $target2 }
Check 'remove preserves data and unrelated files' { if ((Remove-Managed $lifecycle $src $target2 $state2) -ne 'disabled') { throw 'wrong removal result' }; foreach($f in $lifecycle.files) { if (Test-Path -LiteralPath (Join-Path $target2 $f.destination)) { throw 'managed file remains' } }; if ((Get-Content -LiteralPath (Join-Path $target2 'unrelated.txt')) -ne 'keep me') { throw 'unrelated file changed' }; $backup=Get-ChildItem -LiteralPath (Join-Path $state2 'Backups') -Directory | Select-Object -First 1; if (!(Test-Path -LiteralPath (Join-Path $backup.FullName 'RampageFiles\Saved Vehicles\my-car.json'))) { throw 'generated data not backed up' } }
Check 'repeat removal' { if ((Remove-Managed $lifecycle $src $target2 $state2) -ne 'disabled') { throw 'not idempotent' } }
Check 'settings restored on reinstall' { if ((Install-Managed $lifecycle $src $target2 $state2) -ne 'enabled') { throw 'reinstall failed' }; if ((Get-Content -LiteralPath (Join-Path $target2 'RampageFiles\Settings.json')) -ne 'custom settings') { throw 'settings lost' }; if ((Get-Content -LiteralPath (Join-Path $target2 'RampageFiles\Favourite Vehicles\VehicleData.json')) -ne 'custom favorites') { throw 'favorites lost' }; if (!(Test-Path -LiteralPath (Join-Path $data 'my-car.json'))) { throw 'generated data lost' } }
Check 'unfinished journal prevents verification' { $p=Join-Path $state2 'journal.json'; Set-Content -LiteralPath $p -Value '{}'; try { Expect 'Interrupted transaction' { Test-Deployment $lifecycle $target2 $state2 } } finally { Remove-Item -LiteralPath $p } }
Check 'complete backup manifest written' { $backups=@(Get-ChildItem -LiteralPath (Join-Path $state2 'Backups') -Directory); if ($backups.Count -ne 1 -or !(Test-Path -LiteralPath (Join-Path $backups[0].FullName 'backup-complete.json'))) { throw 'Backup completeness record missing' } }
Check 'newer incomplete backup refused' { Remove-Managed $lifecycle $src $target2 $state2 | Out-Null; $p=Join-Path (Join-Path $state2 'Backups') '99999999-incomplete'; New-Item -ItemType Directory -Path $p | Out-Null; try { Expect 'Incomplete newer backup' { Install-Managed $lifecycle $src $target2 $state2 } } finally { Remove-Item -LiteralPath $p }; if (Test-Path -LiteralPath (Join-Path $target2 'test.txt')) { throw 'failed install left file' } }
Check 'corrupted complete backup refused' { $backup=Get-ChildItem -LiteralPath (Join-Path $state2 'Backups') -Directory | Sort-Object Name -Descending | Select-Object -First 1; $p=Join-Path $backup.FullName 'RampageFiles\Settings.json'; Add-Content -LiteralPath $p -Value 'tampered'; Expect 'Corrupted backup' { Install-Managed $lifecycle $src $target2 $state2 }; if (Test-Path -LiteralPath (Join-Path $target2 'test.txt')) { throw 'failed install left file' } }
"TOTAL PASS $passed"
