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
"TOTAL PASS $passed"
