[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='Medium')]
param(
    [string]$RepoRoot=(Split-Path -Parent $PSScriptRoot),
    [string]$OperationalRoot=(Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'GTA V Enhanced Mods'),
    [string]$LauncherRoot=(Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
)
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'ModManager.psm1') -Force -DisableNameChecking
$repo=[IO.Path]::GetFullPath($RepoRoot).TrimEnd('\'); $operational=[IO.Path]::GetFullPath($OperationalRoot).TrimEnd('\'); $launchers=[IO.Path]::GetFullPath($LauncherRoot).TrimEnd('\')
$game='G:\Games\Grand Theft Auto V Enhanced'
foreach($p in @($repo,$operational,$launchers)) { Assert-NoLinks $p; if ($p -eq $game -or $p.StartsWith($game+'\',[StringComparison]::OrdinalIgnoreCase)) { throw "Actual game path forbidden: $p" } }
if ($repo -eq $operational -or $repo.StartsWith($operational+'\',[StringComparison]::OrdinalIgnoreCase) -or $operational.StartsWith($repo+'\',[StringComparison]::OrdinalIgnoreCase)) { throw 'Repository and operational roots must be separate.' }
$mapping=[Collections.Generic.List[object]]::new()
$sources=@('Scripts\Manage-Mods.ps1','Scripts\ModManager.psm1','Scripts\Create-Inventory.ps1','Scripts\Stage-Mod-Archives.ps1','Scripts\Test-SharedEngine.ps1','Scripts\Test-Mods.ps1','Scripts\Test-Launchers.ps1','Scripts\Test-Interruption.ps1','Scripts\Test-Interruption-Worker.ps1','Scripts\Sync-Operational.ps1','Scripts\Test-Sync.ps1','Scripts\Test-Preflight.ps1','Scripts\Test-ManagedRoute.ps1','Manifests\Components.json','Manifests\DeploymentApproval.json','Profiles\Vanilla.json','Profiles\Rampage.json','Documentation\README-PROTOTYPE.md','Documentation\RAMPAGE_CONTROLS.md','Documentation\RELEASE_READINESS.md','README.md')
foreach($rel in $sources) { $mapping.Add([pscustomobject]@{source=(Join-Path $repo $rel);destination=(Join-Path $operational $rel);launcher=$false;relative=$rel}) }
$names=@('Mod Status','Enable Mods','Disable Mods','Verify Mods','Backup Mods','Restore Mods','Backup Game Saves','Recover Mods','Uninstall Mods','Run Tests')
foreach($name in $names) { $mapping.Add([pscustomobject]@{source=(Join-Path $repo ($name+'.cmd'));destination=(Join-Path $launchers ('GTA V - '+$name+'.cmd'));launcher=$true;relative=('Launchers\GTA V - '+$name+'.cmd')}) }
$ownership=Join-Path $operational 'Scripts\sync-owned.json'; Assert-NoLinks $ownership
$owned=@{}; if(Test-Path -LiteralPath $ownership -PathType Leaf){$index=Get-Content -LiteralPath $ownership -Raw | ConvertFrom-Json; if($index.schema -ne 1){throw 'Invalid sync ownership record.'}; foreach($entry in $index.launchers){if($owned.ContainsKey([string]$entry.name)){throw 'Duplicate launcher ownership entry.'}; $owned[[string]$entry.name]=[string]$entry.hash}}
$changes=[Collections.Generic.List[object]]::new(); $newOwnership=[Collections.Generic.List[object]]::new()
foreach($item in $mapping) {
    Assert-NoLinks $item.source; Assert-NoLinks $item.destination
    if(!(Test-Path -LiteralPath $item.source -PathType Leaf)){throw "Missing approved source: $($item.source)"}
    $newHash=(Get-FileHash -LiteralPath $item.source).Hash
    $oldHash=if(Test-Path -LiteralPath $item.destination -PathType Leaf){(Get-FileHash -LiteralPath $item.destination).Hash}else{$null}
    if((Test-Path -LiteralPath $item.destination) -and !$oldHash){throw "Destination is not a regular file: $($item.destination)"}
    if($item.launcher){
        $key=Split-Path -Leaf $item.destination
        if($oldHash -and $oldHash -ne $newHash){
            $trusted=$owned.ContainsKey($key) -and $owned[$key] -eq $oldHash
            if(-not $trusted -and -not $owned.ContainsKey($key) -and (Test-Path -LiteralPath (Join-Path $repo '.git'))) {
                $sourceName=Split-Path -Leaf $item.source
                $blob=& git -C $repo hash-object -- $item.destination
                if($LASTEXITCODE -ne 0){throw 'Could not verify existing launcher ownership.'}
                $history=@(& git -C $repo log --format=%H -n 20 -- $sourceName)
                if($LASTEXITCODE -ne 0){throw 'Could not inspect launcher history.'}
                foreach($commit in $history){ $revision=('{0}:{1}' -f $commit,$sourceName); $prior=& git -C $repo rev-parse $revision; if($LASTEXITCODE -ne 0){throw 'Could not inspect prior launcher.'}; if($prior -eq $blob){$trusted=$true;break} }
            }
            if(-not $trusted){throw "Unmanaged or modified launcher: $($item.destination)"}
        }
        $newOwnership.Add(@{name=$key;hash=$newHash})
    }
    if($newHash -ne $oldHash){$changes.Add([pscustomobject]@{source=$item.source;destination=$item.destination;relative=$item.relative;hash=$newHash;oldHash=$oldHash})}
}
if(-not $PSCmdlet.ShouldProcess($operational,"Synchronize $($changes.Count) approved files and launcher ownership")){foreach($item in $changes){"Would update: $($item.destination)"};return}
$backup=Join-Path (Join-Path $operational 'Backups\SourceSync') ((Get-Date -Format 'yyyyMMdd-HHmmss-fff')+'-'+[guid]::NewGuid().ToString('N'))
foreach($item in $changes){if($item.oldHash){$saved=Join-Path $backup $item.relative; Assert-NoLinks $saved; New-Item -ItemType Directory -Path (Split-Path -Parent $saved) -Force | Out-Null; Copy-Item -LiteralPath $item.destination -Destination $saved; if((Get-FileHash -LiteralPath $saved).Hash -ne $item.oldHash){throw "Backup hash mismatch: $saved"}}}
foreach($item in $changes){
    Assert-NoLinks $item.destination; $current=if(Test-Path -LiteralPath $item.destination -PathType Leaf){(Get-FileHash -LiteralPath $item.destination).Hash}else{$null}; if($current -ne $item.oldHash){throw "Destination changed during sync: $($item.destination)"}
    New-Item -ItemType Directory -Path (Split-Path -Parent $item.destination) -Force | Out-Null
    $temp=Join-Path (Split-Path -Parent $item.destination) ('.sync-'+[guid]::NewGuid().ToString('N')+'.tmp')
    try { Copy-Item -LiteralPath $item.source -Destination $temp; if((Get-FileHash -LiteralPath $temp).Hash -ne $item.hash){throw "Source changed during sync: $($item.source)"}; $now=if(Test-Path -LiteralPath $item.destination -PathType Leaf){(Get-FileHash -LiteralPath $item.destination).Hash}else{$null}; if($now -ne $item.oldHash){throw "Destination changed during sync: $($item.destination)"}; [IO.File]::Move($temp,$item.destination,[bool]$item.oldHash) } finally { if(Test-Path -LiteralPath $temp -PathType Leaf){Remove-Item -LiteralPath $temp -Force} }
    if((Get-FileHash -LiteralPath $item.destination).Hash -ne $item.hash){throw "Sync verification failed: $($item.destination)"}; "Updated: $($item.destination)"
}
New-Item -ItemType Directory -Path (Split-Path -Parent $ownership) -Force | Out-Null
$temporary=Join-Path (Split-Path -Parent $ownership) ('.sync-owned-'+[guid]::NewGuid().ToString('N')+'.tmp')
try { @{schema=1;launchers=@($newOwnership)} | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $temporary -Encoding utf8; [IO.File]::Move($temporary,$ownership,$true) } finally { if(Test-Path -LiteralPath $temporary -PathType Leaf){Remove-Item -LiteralPath $temporary -Force} }
"Updated files: $($changes.Count). Backup location (when files replaced): $backup"
