$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $PSScriptRoot 'ModManager.psm1') -Force -DisableNameChecking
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
Check 'dry run creates no directories or ledger' { Invoke-ManagedRoute $m $source $target $state Enable -WhatIf | Out-Null; if ((Test-Path -LiteralPath (Join-Path $target 'RampageFiles')) -or (Test-Path -LiteralPath (Join-Path $state 'deployment.json'))) { throw 'dry run mutated target' } }
Check 'required directory collision preserved' { Set-Content -LiteralPath (Join-Path $target 'RampageFiles') -Value 'unrelated'; try { Expect 'Required directory collision' { Invoke-ManagedRoute $m $source $target $state Enable } } finally { if ((Get-Content -LiteralPath (Join-Path $target 'RampageFiles')) -ne 'unrelated') { throw 'collision modified' }; Remove-Item -LiteralPath (Join-Path $target 'RampageFiles') } }
Check 'enable and directory creation' { if ((Invoke-ManagedRoute $m $source $target $state Enable) -ne 'enabled') { throw 'not enabled' }; foreach($d in $m.directories){if (!(Test-Path -LiteralPath (Join-Path $target $d) -PathType Container)) { throw "missing directory: $d" }} }
Check 'repeat enable and verify' { if ((Invoke-ManagedRoute $m $source $target $state Enable) -ne 'enabled' -or (Invoke-ManagedRoute $m $source $target $state Verify) -notmatch 'enabled') { throw 'verify failed' } }
Check 'backup and restore through common route' { $settings=Join-Path $target 'RampageFiles\Settings.json'; Set-Content -LiteralPath $settings -Value 'custom'; $backup=Invoke-ManagedRoute $m $source $target $state Backup; Set-Content -LiteralPath $settings -Value 'newer'; Expect 'Restore collision' { Invoke-ManagedRoute $m $source $target $state Restore -BackupPath $backup }; Invoke-ManagedRoute $m $source $target $state Restore -BackupPath $backup -Replace | Out-Null; if ((Get-Content -LiteralPath $settings) -ne 'custom') { throw 'restore failed' } }
Check 'disable preserves generated data and unrelated files' { $data=Join-Path $target 'RampageFiles\Map Mods\AutoLoad\mine.xml'; Set-Content -LiteralPath $data -Value '<fixture/>'; if ((Invoke-ManagedRoute $m $source $target $state Disable) -ne 'disabled') { throw 'disable failed' }; foreach($file in $m.files){if (Test-Path -LiteralPath (Join-Path $target $file.destination)) { throw 'managed file remains' }}; if ((Get-Content -LiteralPath $data) -ne '<fixture/>' -or (Get-Content -LiteralPath (Join-Path $target 'unrelated.txt')) -ne 'preserve') { throw 'data lost' } }
Check 'repeat disable and re-enable restores settings' { if ((Invoke-ManagedRoute $m $source $target $state Disable) -ne 'disabled') { throw 'repeat disable failed' }; Invoke-ManagedRoute $m $source $target $state Enable | Out-Null; if ((Get-Content -LiteralPath (Join-Path $target 'RampageFiles\Settings.json')) -ne 'custom') { throw 'settings lost' } }
Check 'recover and uninstall through common route' { if ((Invoke-ManagedRoute $m $source $target $state Recover) -ne 'no transaction') { throw 'unexpected journal' }; if ((Invoke-ManagedRoute $m $source $target $state Uninstall) -ne 'disabled') { throw 'uninstall failed' } }
"TOTAL ROUTE PASS $count"
