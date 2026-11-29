$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$fixture=Join-Path (Join-Path $root 'Engine Tests') ('sync-'+[guid]::NewGuid().ToString('N'))
$operational=Join-Path $fixture 'Operational directory'; $launchers=Join-Path $fixture 'Launcher directory'
$source=Join-Path $fixture 'Source directory'
$sourceRepo=if(Test-Path -LiteralPath (Join-Path $root 'Enable Mods.cmd')){$root}else{Join-Path (Split-Path -Parent $root) 'Grand-Theft-Auto-V-Enhanced-Edition-Mods'}
$sync=Join-Path $PSScriptRoot 'Sync-Operational.ps1'
New-Item -ItemType Directory -Path $fixture | Out-Null
$approved=@('Scripts\Manage-Mods.ps1','Scripts\ModManager.psm1','Scripts\Create-Inventory.ps1','Scripts\Stage-Mod-Archives.ps1','Scripts\Test-SharedEngine.ps1','Scripts\Test-Mods.ps1','Scripts\Test-Launchers.ps1','Scripts\Test-Interruption.ps1','Scripts\Test-Interruption-Worker.ps1','Scripts\Sync-Operational.ps1','Scripts\Test-Sync.ps1','Manifests\Components.json','Profiles\Vanilla.json','Profiles\Rampage.json','Documentation\README-PROTOTYPE.md','README.md')
foreach($name in @('Mod Status','Enable Mods','Disable Mods','Verify Mods','Backup Mods','Restore Mods','Backup Game Saves','Recover Mods','Uninstall Mods','Run Tests')) { $approved+=($name+'.cmd') }
foreach($rel in $approved) { $to=Join-Path $source $rel; New-Item -ItemType Directory -Path (Split-Path -Parent $to) -Force | Out-Null; Copy-Item -LiteralPath (Join-Path $sourceRepo $rel) -Destination $to }
$count=0
function Check([string]$name,[scriptblock]$test) { & $test; $script:count++; "PASS sync $name" }
function Expect([string]$message,[scriptblock]$test) { try { & $test | Out-Null } catch { if ($_.Exception.Message -like "*$message*") { return }; throw }; throw "Expected error: $message" }
Check 'WhatIf creates nothing' { & $sync -RepoRoot $source -OperationalRoot $operational -LauncherRoot $launchers -WhatIf | Out-Null; if((Test-Path -LiteralPath $operational) -or (Test-Path -LiteralPath $launchers)){throw 'WhatIf wrote data'} }
Check 'fresh sync' { & $sync -RepoRoot $source -OperationalRoot $operational -LauncherRoot $launchers | Out-Null; if(!(Test-Path -LiteralPath (Join-Path $operational 'Scripts\ModManager.psm1')) -or !(Test-Path -LiteralPath (Join-Path $launchers 'GTA V - Enable Mods.cmd'))){throw 'missing output'} }
Check 'source hashes and idempotence' { $src=Join-Path $source 'Scripts\ModManager.psm1'; $dst=Join-Path $operational 'Scripts\ModManager.psm1'; if((Get-FileHash -LiteralPath $src).Hash -ne (Get-FileHash -LiteralPath $dst).Hash){throw 'hash mismatch'}; $out=@(& $sync -RepoRoot $source -OperationalRoot $operational -LauncherRoot $launchers); if(($out -join ' ') -notmatch 'Updated files: 0'){throw 'repeat sync changed files'} }
Check 'existing source preserved in backup' { $dst=Join-Path $operational 'Scripts\Manage-Mods.ps1'; Set-Content -LiteralPath $dst -Value 'fixture local edit'; & $sync -RepoRoot $source -OperationalRoot $operational -LauncherRoot $launchers | Out-Null; $saved=@(Get-ChildItem -LiteralPath (Join-Path $operational 'Backups\SourceSync') -Directory | ForEach-Object { Join-Path $_.FullName 'Scripts\Manage-Mods.ps1' } | Where-Object { Test-Path -LiteralPath $_ }); if(-not $saved.Count -or (Get-Content -LiteralPath $saved[0]) -ne 'fixture local edit'){throw 'missing previous source backup'} }
Check 'modified launcher preserved' { $p=Join-Path $launchers 'GTA V - Enable Mods.cmd'; Set-Content -LiteralPath $p -Value 'unrelated launcher'; Expect 'Unmanaged or modified launcher' { & $sync -RepoRoot $source -OperationalRoot $operational -LauncherRoot $launchers }; if((Get-Content -LiteralPath $p) -ne 'unrelated launcher'){throw 'launcher overwritten'} }
"TOTAL SYNC PASS $count"
