param([switch]$Worker)
$ErrorActionPreference = 'Stop'
if (-not $Worker) {
    $run = Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'Test Runs') ([guid]::NewGuid().ToString())
    $scripts = Join-Path $run 'Scripts'
    New-Item -ItemType Directory -Path $scripts -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Manage-Mods.ps1'),(Join-Path $PSScriptRoot 'Test-Mods.ps1') -Destination $scripts
    & (Join-Path $scripts 'Test-Mods.ps1') -Worker
    return
}
$root = Split-Path -Parent $PSScriptRoot
$sim = Join-Path $root 'Simulation'
if (Test-Path -LiteralPath $sim) { throw "Test refuses to overwrite existing simulation: $sim" }
$game = Join-Path $sim 'Game With Spaces'
$components = Join-Path $sim 'Placeholder Components'
$manager = Join-Path $PSScriptRoot 'Manage-Mods.ps1'
$names = @('dinput8.dll','xinput1_4.dll','ScriptHookV.dll','Rampage.asi','DirectStorageFix.asi','RampageFiles\Settings.json')
$passed = 0
function Check([string]$label,[scriptblock]$test) { try { & $test; $script:passed++; Write-Output "PASS $label" } catch { Write-Output "FAIL $label : $_"; throw } }
function Expect-Failure([string]$message,[scriptblock]$test) { $failed=$false; try { & $test | Out-Null } catch { if ($_.Exception.Message -notlike "*$message*") { throw "Wrong failure: $($_.Exception.Message)" }; $failed=$true }; if (-not $failed) { throw "Expected failure missing: $message" } }
New-Item -ItemType Directory -Path $game,$components -Force | Out-Null
Set-Content -LiteralPath (Join-Path $game 'game-version.txt') -Value '1.0.1013.20'
$files = foreach ($name in $names) {
    $p=Join-Path $components $name; New-Item -ItemType Directory -Path (Split-Path -Parent $p) -Force | Out-Null
    Set-Content -LiteralPath $p -Value "harmless placeholder $name"
    [pscustomobject]@{name=$name;hash=(Get-FileHash -LiteralPath $p).Hash}
}
@{files=@($files)} | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $sim 'placeholder-manifest.json')
Check 'real deployment gate' { Expect-Failure 'actual game deployment is disabled' { & $manager -Action Enable } }
Check 'test WhatIf creates no test run' { $before=@(Get-ChildItem -LiteralPath (Join-Path $root 'Test Runs') -ErrorAction SilentlyContinue).Count; & $manager -Action Test -WhatIf; $after=@(Get-ChildItem -LiteralPath (Join-Path $root 'Test Runs') -ErrorAction SilentlyContinue).Count; if ($before -ne $after) { throw 'Test WhatIf wrote files' } }
Check 'dry run' { & $manager -Action Install -Simulation -WhatIf; if (Test-Path -LiteralPath (Join-Path $game 'Rampage.asi')) { throw 'dry run wrote file' } }
Check 'fresh install' { & $manager -Action Install -Simulation; if (-not (Test-Path -LiteralPath (Join-Path $game 'Rampage.asi'))) { throw 'missing' } }
Check 'repeat install' { & $manager -Action Install -Simulation }
Check 'verify' { & $manager -Action Verify -Simulation }
Check 'configuration backup' { & $manager -Action Backup -Simulation }
Check 'configuration persists across profiles' { $p=Join-Path $game 'RampageFiles\Settings.json'; Set-Content -LiteralPath $p -Value 'user setting'; & $manager -Action Disable -Simulation; & $manager -Action Enable -Simulation; if ((Get-Content -LiteralPath $p) -ne 'user setting') { throw 'configuration lost' } }
Check 'unexpected change refused' { $p=Join-Path $game 'Rampage.asi'; Add-Content -LiteralPath $p -Value 'changed'; Expect-Failure 'Changed managed file' { & $manager -Action Disable -Simulation }; Copy-Item -LiteralPath (Join-Path $components 'Rampage.asi') -Destination $p -Force }
Check 'disable' { & $manager -Action Disable -Simulation; if (Test-Path -LiteralPath (Join-Path $game 'Rampage.asi')) { throw 'still present' } }
Check 'repeat disable' { & $manager -Action Disable -Simulation }
Check 'restore and overwrite protection' { $backup=Get-ChildItem -LiteralPath (Join-Path $sim 'Backups') -Directory | Select-Object -First 1; Expect-Failure 'configuration exists' { & $manager -Action Restore -Simulation -BackupPath $backup.FullName }; if (Test-Path -LiteralPath (Join-Path $game 'RampageFiles\Settings.json')) { throw 'Restore created unmanaged collision' } }
Check 'backup path boundary' { Expect-Failure 'Backup must be inside' { & $manager -Action Restore -Simulation -BackupPath $game } }
Check 'collision protection' { $p=Join-Path $game 'dinput8.dll'; Set-Content -LiteralPath $p -Value 'original'; Expect-Failure 'Unmanaged collision' { & $manager -Action Enable -Simulation }; if ((Get-Content -LiteralPath $p) -ne 'original') { throw 'original changed' }; Remove-Item -LiteralPath $p }
Check 'invalid hash' { $p=Join-Path $components 'dinput8.dll'; Add-Content -LiteralPath $p -Value 'changed'; Expect-Failure 'Missing or modified dependency' { & $manager -Action Enable -Simulation }; Set-Content -LiteralPath $p -Value 'harmless placeholder dinput8.dll' }
Check 'missing dependency' { $p=Join-Path $components 'dinput8.dll'; Rename-Item -LiteralPath $p -NewName 'temporary'; try { Expect-Failure 'Missing or modified dependency' { & $manager -Action Enable -Simulation } } finally { Rename-Item -LiteralPath (Join-Path $components 'temporary') -NewName 'dinput8.dll' } }
Check 'unsupported version' { $p=Join-Path $game 'game-version.txt'; Set-Content -LiteralPath $p -Value '0'; try { Expect-Failure 'Unsupported or missing simulated game version' { & $manager -Action Enable -Simulation } } finally { Set-Content -LiteralPath $p -Value '1.0.1013.20' } }
Check 'enable and uninstall' { & $manager -Action Enable -Simulation; & $manager -Action Uninstall -Simulation }
Write-Output "TOTAL PASS $passed"
