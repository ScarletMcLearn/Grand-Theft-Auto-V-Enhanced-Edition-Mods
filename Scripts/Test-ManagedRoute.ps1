$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$modulePath=Join-Path $PSScriptRoot 'ModManager.psm1'
$module=@(Import-Module $modulePath -Force -DisableNameChecking -PassThru | Where-Object { $_.Path -eq $modulePath })
if ($module.Count -ne 1) { throw "Expected exactly one module instance from $modulePath; found $($module.Count)." }
$module=$module[0]
$dir=Join-Path (Join-Path $root 'Engine Tests') ('managed-route-'+[guid]::NewGuid().ToString('N'))
$source=Join-Path $dir 'Components'; $target=Join-Path $dir 'Game'; $state=Join-Path $dir 'State'
New-Item -ItemType Directory -Path $source,$target,$state -Force | Out-Null
Set-Content -LiteralPath (Join-Path $source 'loader.txt') -Value 'harmless loader'
Set-Content -LiteralPath (Join-Path $source 'settings.json') -Value 'default'
Set-Content -LiteralPath (Join-Path $target 'unrelated.txt') -Value 'preserve'
$m=[pscustomobject]@{schema=1;name='Rampage';directories=@('RampageFiles\Saved Vehicles','RampageFiles\Map Mods\AutoLoad');files=@(
    [pscustomobject]@{source='loader.txt';destination='loader.txt';hash=(Get-FileHash -LiteralPath (Join-Path $source 'loader.txt')).Hash;mutable=$false},
    [pscustomobject]@{source='settings.json';destination='RampageFiles\Settings.json';hash=(Get-FileHash -LiteralPath (Join-Path $source 'settings.json')).Hash;mutable=$true}
)}
$count=0
function Check([string]$name,[scriptblock]$test) { & $test; $script:count++; "PASS route $name" }
function Expect([string]$message,[scriptblock]$test) { try { & $test | Out-Null } catch { if ($_.Exception.Message -like "*$message*") { return }; throw }; throw "Expected failure: $message" }
Check 'direct route cannot select actual target' { Expect 'Security gate' { Invoke-ManagedRoute $m $source 'G:\Games\Grand Theft Auto V Enhanced' $state Enable -WhatIf } }
Check 'dry run lists destinations and creates no directories or ledger' {
    $preview=@(Invoke-ManagedRoute $m $source $target $state Enable -WhatIf) -join "`n"
    foreach ($path in @($m.files.destination)+@($m.directories)+@('RampageFiles','RampageFiles\Map Mods')) {
        if (!$preview.Contains($path)) { throw "Dry run omitted $path" }
    }
    if ($preview -notmatch [regex]::Escape($m.files[0].hash)) { throw 'Dry run omitted planned hash.' }
    if ((Test-Path -LiteralPath (Join-Path $target 'RampageFiles')) -or (Test-Path -LiteralPath (Join-Path $state 'deployment.json'))) { throw 'dry run mutated target' }
}
Check 'required directory collision preserved' { Set-Content -LiteralPath (Join-Path $target 'RampageFiles') -Value 'unrelated'; try { Expect 'Required directory collision' { Invoke-ManagedRoute $m $source $target $state Enable } } finally { if ((Get-Content -LiteralPath (Join-Path $target 'RampageFiles')) -ne 'unrelated') { throw 'collision modified' }; Remove-Item -LiteralPath (Join-Path $target 'RampageFiles') } }
Check 'enable and directory creation' { if ((Invoke-ManagedRoute $m $source $target $state Enable) -ne 'enabled') { throw 'not enabled' }; foreach($d in $m.directories){if (!(Test-Path -LiteralPath (Join-Path $target $d) -PathType Container)) { throw "missing directory: $d" }} }
Check 'repeat enable and verify' { if ((Invoke-ManagedRoute $m $source $target $state Enable) -ne 'enabled' -or (Invoke-ManagedRoute $m $source $target $state Verify) -notmatch 'enabled') { throw 'verify failed' } }
Check 'backup and restore through common route' { $settings=Join-Path $target 'RampageFiles\Settings.json'; Set-Content -LiteralPath $settings -Value 'custom'; $backup=Invoke-ManagedRoute $m $source $target $state Backup; Set-Content -LiteralPath $settings -Value 'newer'; Expect 'Restore collision' { Invoke-ManagedRoute $m $source $target $state Restore -BackupPath $backup }; Invoke-ManagedRoute $m $source $target $state Restore -BackupPath $backup -Replace | Out-Null; if ((Get-Content -LiteralPath $settings) -ne 'custom') { throw 'restore failed' } }
Check 'disable preserves generated data and unrelated files' { $data=Join-Path $target 'RampageFiles\Map Mods\AutoLoad\mine.xml'; Set-Content -LiteralPath $data -Value '<fixture/>'; if ((Invoke-ManagedRoute $m $source $target $state Disable) -ne 'disabled') { throw 'disable failed' }; foreach($file in $m.files){if (Test-Path -LiteralPath (Join-Path $target $file.destination)) { throw 'managed file remains' }}; if ((Get-Content -LiteralPath $data) -ne '<fixture/>' -or (Get-Content -LiteralPath (Join-Path $target 'unrelated.txt')) -ne 'preserve') { throw 'data lost' } }
Check 'repeat disable and re-enable restores settings' { if ((Invoke-ManagedRoute $m $source $target $state Disable) -ne 'disabled') { throw 'repeat disable failed' }; Invoke-ManagedRoute $m $source $target $state Enable | Out-Null; if ((Get-Content -LiteralPath (Join-Path $target 'RampageFiles\Settings.json')) -ne 'custom') { throw 'settings lost' } }
Check 'recover and uninstall through common route' { if ((Invoke-ManagedRoute $m $source $target $state Recover) -ne 'no transaction') { throw 'unexpected journal' }; if ((Invoke-ManagedRoute $m $source $target $state Uninstall) -ne 'disabled') { throw 'uninstall failed' } }

# Pure production guard tests, with synthetic metadata only.
$pending=Get-Content -LiteralPath (Join-Path $root 'Manifests\DeploymentApproval.json') -Raw | ConvertFrom-Json
$pending.approved=$false
Check 'authorization cannot override pending review' { Expect 'review is incomplete' { & $module { param($p) Assert-ReviewedDeploymentPolicy $p Enable $true } $pending } }
$synthetic=[pscustomobject]@{schema=1;approved=$true;gameVersion='1.0.1013.20';executableSha256=('a'*64);inventorySha256=('b'*64);profileSha256=('c'*64);signerThumbprint=('d'*40);securityEvidence='synthetic';compatibilityEvidence='synthetic';componentEvidence='synthetic'}
Check 'review metadata alone is not mutation authorization' { Expect 'explicit deployment authorization' { & $module { param($p) Assert-ReviewedDeploymentPolicy $p Enable $false } $synthetic } }
Check 'unsupported build rejected' { $synthetic.gameVersion='0.0'; try { Expect 'review is incomplete' { & $module { param($p) Assert-ReviewedDeploymentPolicy $p Enable $true } $synthetic } } finally { $synthetic.gameVersion='1.0.1013.20' } }
Check 'running game is rejected by process guard' { Expect 'close game and launcher' { & $module { Assert-NoGameProcessNames @('notepad','GTA5_Enhanced') } } }
Check 'unrelated processes accepted by process guard' { & $module { Assert-NoGameProcessNames @('notepad','pwsh') } }
Check 'archive directory classification' { $inv=Get-Content -LiteralPath (Join-Path $root 'Manifests\Components.json') -Raw | ConvertFrom-Json; $profile=Get-Content -LiteralPath (Join-Path $root 'Profiles\Rampage.json') -Raw | ConvertFrom-Json; $m2=Convert-InventoryProfile $inv $profile; if (@($m2.directories).Count -ne 10 -or @($m2.files).Count -ne 21) { throw 'inventory classification mismatch' } }

"TOTAL ROUTE PASS $count"
