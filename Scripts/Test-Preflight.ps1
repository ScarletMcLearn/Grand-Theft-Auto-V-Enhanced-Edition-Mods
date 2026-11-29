$ErrorActionPreference='Stop'
$repo=Split-Path -Parent $PSScriptRoot
$fixture=Join-Path (Join-Path $repo 'Engine Tests') ('preflight-'+[guid]::NewGuid().ToString('N'))
$game=Join-Path $fixture 'Game'; $root=Join-Path $fixture 'Manager'
New-Item -ItemType Directory -Path $game,(Join-Path $root 'Manifests'),(Join-Path $root 'Profiles') -Force | Out-Null
Copy-Item -LiteralPath (Join-Path $repo 'Manifests\Components.json') -Destination (Join-Path $root 'Manifests')
Copy-Item -LiteralPath (Join-Path $repo 'Profiles\Rampage.json') -Destination (Join-Path $root 'Profiles')
$exe=Join-Path $game 'GTA5_Enhanced.exe'; Set-Content -LiteralPath $exe -Value 'harmless fixture'
Import-Module (Join-Path $PSScriptRoot 'ModManager.psm1') -Force -DisableNameChecking
$tokens=$null; $errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'Manage-Mods.ps1'),[ref]$tokens,[ref]$errors)
if ($errors.Count) { throw 'CLI syntax error.' }
$node=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Get-GamePreflight'},$true)
if (-not $node) { throw 'Preflight function missing.' }; Invoke-Expression $node.Extent.Text
$script:fakeVersion='1.0.1013.20'; $script:fakeSignature='Valid'; $script:fakeProcesses=@()
function Get-Item { param([string]$LiteralPath) if($LiteralPath -eq $exe){[pscustomobject]@{VersionInfo=[pscustomobject]@{FileVersion=$script:fakeVersion};Attributes=[IO.FileAttributes]::Normal}}else{Microsoft.PowerShell.Management\Get-Item -LiteralPath $LiteralPath} }
function Get-AuthenticodeSignature { param([string]$LiteralPath) [pscustomobject]@{Status=$script:fakeSignature} }
function Get-Process { param($ErrorAction) foreach($name in $script:fakeProcesses){[pscustomobject]@{ProcessName=$name}} }
$count=0
function Check([string]$name,[scriptblock]$test) { & $test; $script:count++; "PASS preflight $name" }
function Expect([string]$message,[scriptblock]$test) { try { & $test | Out-Null } catch { if ($_.Exception.Message -like "*$message*"){return}; throw }; throw "Expected failure: $message" }
Check 'clean target and blocked authorization' { $text=@(Get-GamePreflight $game) -join ' '; if($text -notmatch 'Destination conflicts: 0' -or $text -notmatch 'authorization: BLOCKED'){throw 'incorrect clean report'} }
Check 'running process reported' { $script:fakeProcesses=@('GTA5_Enhanced'); try { $text=@(Get-GamePreflight $game) -join ' '; if($text -notmatch 'GTA5_Enhanced'){throw 'process missing'} } finally { $script:fakeProcesses=@() } }
Check 'existing proxy candidate reported' { $p=Join-Path $game 'version.dll'; Set-Content -LiteralPath $p -Value 'unidentified fixture'; try { $text=@(Get-GamePreflight $game) -join ' '; if($text -notmatch 'version.dll' -or (Get-Content -LiteralPath $p) -ne 'unidentified fixture'){throw 'proxy candidate missing or changed'} } finally { Remove-Item -LiteralPath $p } }
Check 'unsupported version rejected' { $script:fakeVersion='0.0'; try { Expect 'Game preflight found' { Get-GamePreflight $game } } finally { $script:fakeVersion='1.0.1013.20' } }
Check 'invalid signature rejected' { $script:fakeSignature='HashMismatch'; try { Expect 'Game preflight found' { Get-GamePreflight $game } } finally { $script:fakeSignature='Valid' } }
Check 'destination collision preserved' { $p=Join-Path $game 'dinput8.dll'; Set-Content -LiteralPath $p -Value 'unrelated'; try { Expect 'Game preflight found' { Get-GamePreflight $game }; if((Get-Content -LiteralPath $p) -ne 'unrelated'){throw 'collision changed'} } finally { Remove-Item -LiteralPath $p } }
"TOTAL PREFLIGHT PASS $count"
