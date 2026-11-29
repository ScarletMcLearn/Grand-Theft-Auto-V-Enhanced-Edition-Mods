Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$script:FixtureRoot = Join-Path (Split-Path -Parent $PSScriptRoot) 'Engine Tests'

function Assert-FixturePath([string]$Path) {
    $base = [IO.Path]::GetFullPath($script:FixtureRoot).TrimEnd('\') + '\'
    $full = [IO.Path]::GetFullPath($Path)
    if (-not $full.StartsWith($base,[StringComparison]::OrdinalIgnoreCase)) { throw "Security gate: only isolated Engine Tests paths are allowed: $full" }
    Assert-NoLinks $full
}

function Assert-NoLinks([string]$Path) {
    $p = [IO.Path]::GetFullPath($Path)
    while ($p) {
        $i = Get-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue
        if ($i -and ($i.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw "Reparse point refused: $p" }
        $parent = Split-Path -Parent $p
        if (!$parent -or $parent -eq $p) { break }; $p = $parent
    }
}
function Resolve-ManagedPath([string]$Root,[string]$Relative) {
    if ([string]::IsNullOrWhiteSpace($Relative) -or [IO.Path]::IsPathRooted($Relative) -or $Relative -match '(^|[\\/])\.\.([\\/]|$)|:') { throw "Unsafe relative path: $Relative" }
    $base = [IO.Path]::GetFullPath($Root).TrimEnd('\') + '\'
    $p = [IO.Path]::GetFullPath((Join-Path $Root $Relative))
    if (!$p.StartsWith($base,[StringComparison]::OrdinalIgnoreCase)) { throw "Path escapes root: $Relative" }
    Assert-NoLinks $p
    return $p
}
function Get-Hash([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash }
function Test-Mutable($File) { return $File.mutable }
function Get-ManifestIdentity($Manifest) {
    $items=@($Manifest.files | Sort-Object destination | ForEach-Object { [ordered]@{destination=$_.destination;hash=$_.hash;mutable=$_.mutable} })
    $text=ConvertTo-Json -InputObject $items -Depth 5 -Compress
    $sha=[Security.Cryptography.SHA256]::Create()
    try { return [Convert]::ToHexString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($text))) } finally { $sha.Dispose() }
}
function Test-CompleteBackup([string]$Snapshot,$Manifest,[string]$Target) {
    Assert-NoLinks $Snapshot
    $index=Join-Path $Snapshot 'backup-complete.json'; Assert-NoLinks $index
    if (-not (Test-Path -LiteralPath $index -PathType Leaf)) { return $false }
    $record=Get-Content -LiteralPath $index -Raw | ConvertFrom-Json
    if ($record.schema -ne 1 -or $record.target -ne [IO.Path]::GetFullPath($Target) -or $record.manifest -ne (Get-ManifestIdentity $Manifest)) { throw "Backup identity mismatch: $Snapshot" }
    $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach($item in $record.files) {
        if (-not $seen.Add([string]$item.path) -or $item.hash -notmatch '^[a-fA-F0-9]{64}$') { throw "Invalid backup manifest: $Snapshot" }
        $file=Resolve-ManagedPath $Snapshot $item.path
        if (-not (Test-Path -LiteralPath $file -PathType Leaf) -or (Get-Hash $file) -ne $item.hash) { throw "Corrupted backup: $file" }
    }
    foreach($f in $Manifest.files) { if (-not $seen.Contains([string]$f.destination)) { throw "Incomplete backup manifest: $Snapshot" } }
    return $true
}
function Convert-InventoryProfile($Inventory,$Profile) {
    if ($Inventory.schema -ne 1 -or $Profile.schema -ne 1 -or !$Profile.name -or $null -eq $Profile.components) { throw 'Invalid inventory or profile schema.' }
    $selected = @($Profile.components)
    $allNames = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($component in $Inventory.components) { if (!$allNames.Add([string]$component.name)) { throw 'Duplicate component name.' } }
    $chosen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($name in $selected) { if (!$chosen.Add([string]$name)) { throw 'Duplicate profile component.' }; if (!$allNames.Contains([string]$name)) { throw "Unknown component: $name" } }
    $files = foreach ($component in $Inventory.components) {
        if (!$chosen.Contains([string]$component.name)) { continue }
        foreach ($dependency in $component.dependencies) { if (!$chosen.Contains([string]$dependency)) { throw "Missing dependency: $dependency" } }
        foreach ($f in $component.files) { [pscustomobject]@{source=$f.source;destination=$f.destination;hash=$f.sha256;mutable=$f.mutable} }
    }
    return [pscustomobject]@{schema=1;name=$Profile.name;files=@($files)}
}
function Test-ComponentManifest($Manifest,[string]$SourceRoot) {
    Assert-FixturePath $SourceRoot
    if ($Manifest.schema -ne 1 -or $null -eq $Manifest.files -or !$Manifest.name) { throw 'Invalid manifest schema.' }
    $sources = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $destinations = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($f in $Manifest.files) {
        if (!$f.source -or !$f.destination -or $f.hash -notmatch '^[a-fA-F0-9]{64}$' -or $f.mutable -isnot [bool]) { throw 'Invalid manifest file entry.' }
        if (!$sources.Add([string]$f.source) -or !$destinations.Add([string]$f.destination)) { throw 'Duplicate manifest entry.' }
        $p = Resolve-ManagedPath $SourceRoot $f.source
        if (!(Test-Path -LiteralPath $p -PathType Leaf)) { throw "Missing component file: $p" }
        if ((Get-Hash $p) -ne $f.hash) { throw "Component hash mismatch: $p" }
    }
    return $true
}
function Invoke-WithLock([string]$StateRoot,[scriptblock]$Operation,[string]$Target) {
    Assert-FixturePath $StateRoot
    if (-not $Target) { $Target=$StateRoot }; Assert-FixturePath $Target
    $canonical=[IO.Path]::GetFullPath($Target).TrimEnd('\').ToUpperInvariant()
    $hasher=[Security.Cryptography.SHA256]::Create()
    try { $key=[Convert]::ToHexString($hasher.ComputeHash([Text.Encoding]::UTF8.GetBytes($canonical))) } finally { $hasher.Dispose() }
    $lockDir=Join-Path $script:FixtureRoot '.locks'; Assert-NoLinks $lockDir
    New-Item -ItemType Directory -Path $lockDir -Force | Out-Null
    $lockPath = Join-Path $lockDir ($key+'.lock'); Assert-NoLinks $lockPath
    try { $lock = [IO.File]::Open($lockPath,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None) } catch { throw 'Another operation holds the management lock.' }
    try { & $Operation } finally { $lock.Dispose() }
}
function Get-State([string]$StateRoot) {
    $path=Join-Path $StateRoot 'deployment.json'; Assert-NoLinks $path
    if (Test-Path -LiteralPath $path) { return Get-Content -LiteralPath $path -Raw | ConvertFrom-Json }
    return $null
}
function Test-Deployment($Manifest,[string]$Target,[string]$StateRoot) {
    Assert-FixturePath $Target; Assert-FixturePath $StateRoot
    if (Test-Path -LiteralPath (Join-Path $StateRoot 'journal.json')) { throw 'Interrupted transaction requires manual recovery.' }
    $state=Get-State $StateRoot
    if (!$state) { foreach($f in $Manifest.files) { $p=Resolve-ManagedPath $Target $f.destination; if (Test-Path -LiteralPath $p) { throw "Disabled state has leftover or conflicting file: $p" } }; return 'disabled' }
    if (-not $state.PSObject.Properties['schema'] -or -not $state.PSObject.Properties['files'] -or $state.schema -ne 1 -or @($state.files).Count -ne @($Manifest.files).Count) { throw 'Deployment ledger incomplete or invalid.' }
    foreach ($f in $Manifest.files) {
        $matches=@($state.files | Where-Object { $_.destination -eq $f.destination })
        if ($matches.Count -ne 1) { throw 'Deployment ledger incomplete or duplicate.' }
        $p=Resolve-ManagedPath $Target $f.destination
        if (!(Test-Path -LiteralPath $p -PathType Leaf)) { throw "Managed file missing: $p" }
        if ($matches[0].hash -ne $f.hash -or (!(Test-Mutable $f) -and (Get-Hash $p) -ne $f.hash)) { throw "Managed file changed or ledger tampered: $p" }
    }
    return 'enabled'
}
function Install-Managed($Manifest,[string]$SourceRoot,[string]$Target,[string]$StateRoot,[switch]$WhatIf) {
    Assert-FixturePath $SourceRoot; Assert-FixturePath $Target; Assert-FixturePath $StateRoot
    $paths=@($SourceRoot,$Target,$StateRoot) | ForEach-Object { [IO.Path]::GetFullPath($_).TrimEnd('\') }
    for($i=0;$i -lt $paths.Count;$i++){for($j=$i+1;$j -lt $paths.Count;$j++){if($paths[$i] -eq $paths[$j] -or $paths[$i].StartsWith($paths[$j]+'\',[StringComparison]::OrdinalIgnoreCase) -or $paths[$j].StartsWith($paths[$i]+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Source, target, and state paths must not overlap.'}}}
    Assert-NoLinks $SourceRoot; Assert-NoLinks $Target; Assert-NoLinks $StateRoot
    $null=Test-ComponentManifest $Manifest $SourceRoot
    if (Test-Path -LiteralPath (Join-Path $StateRoot 'journal.json')) { throw 'Interrupted transaction requires manual recovery.' }
    if (Get-State $StateRoot) { return Test-Deployment $Manifest $Target $StateRoot }
    foreach ($f in $Manifest.files) { $dst=Resolve-ManagedPath $Target $f.destination; if (Test-Path -LiteralPath $dst) { throw "Destination collision: $dst" } }
    if ($WhatIf) { return 'Would install managed files.' }
    Invoke-WithLock $StateRoot {
        if (Test-Path -LiteralPath (Join-Path $StateRoot 'journal.json')) { throw 'Interrupted transaction requires manual recovery.' }
        $null=Test-ComponentManifest $Manifest $SourceRoot
        if (Get-State $StateRoot) { throw 'Deployment changed during preparation.' }
        foreach ($f in $Manifest.files) { if (Test-Path -LiteralPath (Resolve-ManagedPath $Target $f.destination)) { throw 'Destination collision during preparation.' } }
        $journal=Join-Path $StateRoot 'journal.json'
        @{operation='install';files=@($Manifest.files | ForEach-Object { @{destination=$_.destination;hash=$_.hash} })} | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $journal -Encoding UTF8
        $created=[Collections.Generic.List[string]]::new()
        $committed=$false
        try {
            foreach ($f in $Manifest.files) {
                $src=Resolve-ManagedPath $SourceRoot $f.source; $dst=Resolve-ManagedPath $Target $f.destination
                if (Test-Mutable $f) {
                    if ([IO.Path]::GetExtension($f.destination) -notin @('.json','.xml','.ini','.txt')) { throw "Unsafe mutable file type: $($f.destination)" }
                    $backupRoot=Join-Path $StateRoot 'Backups'; Assert-NoLinks $backupRoot
                    $candidates=@(Get-ChildItem -LiteralPath $backupRoot -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending)
                    $latest=$null
                    foreach($candidate in $candidates) { if (Test-CompleteBackup $candidate.FullName $Manifest $Target) { $latest=$candidate; break }; throw "Incomplete newer backup requires manual review: $($candidate.FullName)" }
                    if (-not $latest -and $candidates.Count) { throw 'No complete backup available; manual review required.' }
                    if ($latest) { $saved=Resolve-ManagedPath $latest.FullName $f.destination; if (Test-Path -LiteralPath $saved -PathType Leaf) { $src=$saved } }
                }
                New-Item -ItemType Directory -Path (Split-Path -Parent $dst) -Force | Out-Null
                $out = [IO.File]::Open($dst,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
                $created.Add($dst)
                try { $inputStream = [IO.File]::OpenRead($src); try { $inputStream.CopyTo($out); $out.Flush($true) } finally { $inputStream.Dispose() } } finally { $out.Dispose() }
                if ((Get-Hash $dst) -ne (Get-Hash $src)) { throw "Copy verification failed: $dst" }
            }
            $ledger=Join-Path $StateRoot 'deployment.json'
            $temporary=Join-Path $StateRoot 'deployment.pending.json'
            @{schema=1;files=@($Manifest.files | ForEach-Object { @{destination=$_.destination;hash=$_.hash} })} | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $temporary -Encoding UTF8
            Move-Item -LiteralPath $temporary -Destination $ledger
            $committed=$true
            Remove-Item -LiteralPath $journal
        } catch {
            if (-not $committed) {
                foreach ($p in $created) { if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force } }
                $pending=Join-Path $StateRoot 'deployment.pending.json'
                if (Test-Path -LiteralPath $pending) { Remove-Item -LiteralPath $pending -Force }
                if (Test-Path -LiteralPath $journal) { Remove-Item -LiteralPath $journal -Force }
            }
            throw
        }
        'enabled'
    } -Target $Target
}
function Remove-Managed($Manifest,[string]$SourceRoot,[string]$Target,[string]$StateRoot,[switch]$WhatIf) {
    Assert-FixturePath $SourceRoot; Assert-FixturePath $Target; Assert-FixturePath $StateRoot
    $paths=@($SourceRoot,$Target,$StateRoot) | ForEach-Object { [IO.Path]::GetFullPath($_).TrimEnd('\') }
    for($i=0;$i -lt $paths.Count;$i++){for($j=$i+1;$j -lt $paths.Count;$j++){if($paths[$i] -eq $paths[$j] -or $paths[$i].StartsWith($paths[$j]+'\',[StringComparison]::OrdinalIgnoreCase) -or $paths[$j].StartsWith($paths[$i]+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Source, target, and state paths must not overlap.'}}}
    $null=Test-ComponentManifest $Manifest $SourceRoot
    if (Test-Path -LiteralPath (Join-Path $StateRoot 'journal.json')) { throw 'Interrupted transaction requires manual recovery.' }
    if (-not (Get-State $StateRoot)) { return Test-Deployment $Manifest $Target $StateRoot }
    $null=Test-Deployment $Manifest $Target $StateRoot
    if ($WhatIf) { return 'Would remove managed files.' }
    Invoke-WithLock $StateRoot {
        if (Test-Path -LiteralPath (Join-Path $StateRoot 'journal.json')) { throw 'Interrupted transaction requires manual recovery.' }
        $null=Test-ComponentManifest $Manifest $SourceRoot
        if (-not (Get-State $StateRoot)) { return Test-Deployment $Manifest $Target $StateRoot }
        $null=Test-Deployment $Manifest $Target $StateRoot
        $dataDirs=@('RampageFiles\Saved Vehicles','RampageFiles\Saved Outfits','RampageFiles\Saved Loadouts','RampageFiles\Saved Teleports','RampageFiles\Spooner\INI','RampageFiles\Spooner\JSON','RampageFiles\Spooner\XML')
        $copies=[Collections.Generic.List[object]]::new()
        foreach ($f in $Manifest.files) {
            $mutable=Test-Mutable $f
            if ($mutable -and [IO.Path]::GetExtension($f.destination) -notin @('.json','.xml','.ini','.txt')) { throw "Unsafe mutable file type: $($f.destination)" }
            $copies.Add([pscustomobject]@{relative=$f.destination;path=(Resolve-ManagedPath $Target $f.destination);mutable=$mutable})
        }
        foreach ($dir in $dataDirs) {
            $path=Resolve-ManagedPath $Target $dir
            if (-not (Test-Path -LiteralPath $path -PathType Container)) { continue }
            foreach ($file in Get-ChildItem -LiteralPath $path -File -Recurse -Force) {
                Assert-NoLinks $file.FullName
                if ($file.Extension -notin @('.json','.xml','.ini','.txt')) { throw "Unsafe generated data file: $($file.FullName)" }
                $rel=[IO.Path]::GetRelativePath($Target,$file.FullName)
                $copies.Add([pscustomobject]@{relative=$rel;path=$file.FullName;mutable=$false})
            }
        }
        $snapshot=Join-Path (Join-Path $StateRoot 'Backups') ((Get-Date -Format 'yyyyMMdd-HHmmss-fff')+'-'+[guid]::NewGuid().ToString('N'))
        Assert-NoLinks $snapshot
        foreach ($item in $copies) {
            $out=Resolve-ManagedPath $snapshot $item.relative
            New-Item -ItemType Directory -Path (Split-Path -Parent $out) -Force | Out-Null
            Copy-Item -LiteralPath $item.path -Destination $out
            if ((Get-Hash $out) -ne (Get-Hash $item.path)) { throw "Preservation failed: $($item.path)" }
        }
        $backupFiles=@(foreach($item in $copies) { $out=Resolve-ManagedPath $snapshot $item.relative; [ordered]@{path=$item.relative;hash=(Get-Hash $out)} })
        foreach($f in $Manifest.files) { if (-not (Test-Mutable $f) -and (Get-Hash (Resolve-ManagedPath $snapshot $f.destination)) -ne $f.hash) { throw "Immutable backup hash mismatch: $($f.destination)" } }
        $backupRecord=[ordered]@{schema=1;target=[IO.Path]::GetFullPath($Target);manifest=(Get-ManifestIdentity $Manifest);files=$backupFiles}
        $pending=Join-Path $snapshot 'backup-pending.json'; $complete=Join-Path $snapshot 'backup-complete.json'
        $backupRecord | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $pending -Encoding UTF8
        Move-Item -LiteralPath $pending -Destination $complete
        if (-not (Test-CompleteBackup $snapshot $Manifest $Target)) { throw 'Backup did not complete.' }
        $removed=[Collections.Generic.List[string]]::new()
        try {
            foreach ($f in $Manifest.files) {
                $p=Resolve-ManagedPath $Target $f.destination
                $backup=Resolve-ManagedPath $snapshot $f.destination
                if ((Get-Hash $p) -ne (Get-Hash $backup)) { throw "Managed file changed during removal: $p" }
                Remove-Item -LiteralPath $p -Force; $removed.Add($f.destination)
            }
            Remove-Item -LiteralPath (Join-Path $StateRoot 'deployment.json') -Force
        } catch {
            foreach ($relative in $removed) {
                $p=Resolve-ManagedPath $Target $relative
                if (Test-Path -LiteralPath $p) { throw "Rollback refused to overwrite: $p" }
                Copy-Item -LiteralPath (Resolve-ManagedPath $snapshot $relative) -Destination $p
            }
            throw
        }
        'disabled'
    } -Target $Target
}
Export-ModuleMember -Function Assert-NoLinks,Resolve-ManagedPath,Convert-InventoryProfile,Test-ComponentManifest,Test-Deployment,Install-Managed,Remove-Managed,Invoke-WithLock
