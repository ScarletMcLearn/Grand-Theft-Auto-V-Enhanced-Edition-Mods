Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$script:FixtureRoot = Join-Path (Split-Path -Parent $PSScriptRoot) 'Engine Tests'
$script:ActualContext=$null
$script:ActualRoot='G:\Games\GTA V Enhanced Mods'
$script:ActualTarget='G:\Games\Grand Theft Auto V Enhanced'

function Assert-ManagedRole([string]$Path,[string]$Role) {
    if ($null -eq $script:ActualContext) { Assert-FixturePath $Path; return }
    $expected=$script:ActualContext[$Role]
    if (!$expected -or [IO.Path]::GetFullPath($Path).TrimEnd('\') -ine $expected) { throw "Security gate: unauthorized $Role path: $Path" }
    Assert-NoLinks $Path
}
function Get-ManagedBackupRoot([string]$StateRoot) {
    Assert-ManagedRole $StateRoot 'State'
    if ($null -ne $script:ActualContext) { return $script:ActualContext.Backups }
    return (Join-Path $StateRoot 'Backups')
}
function Get-ManifestDirectories($Manifest) {
    if ($Manifest -is [Collections.IDictionary]) {
        if ($Manifest.Contains('directories')) { return @($Manifest.directories) }
    } elseif ($Manifest.PSObject.Properties['directories']) { return @($Manifest.directories) }
}
function Assert-DirectoryInventory($Manifest,[string]$Target) {
    $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach($relative in @(Get-ManifestDirectories $Manifest)) {
        if (!$seen.Add([string]$relative)) { throw "Duplicate manifest directory: $relative" }
        $p=Resolve-ManagedPath $Target $relative
        $base=[IO.Path]::GetFullPath($Target).TrimEnd('\')
        while ($p -ine $base) {
            if ((Test-Path -LiteralPath $p) -and !(Test-Path -LiteralPath $p -PathType Container)) { throw "Required directory collision: $p" }
            $p=Split-Path -Parent $p
        }
    }
}
function New-ManagedDirectories($Manifest,[string]$Target) {
    Assert-DirectoryInventory $Manifest $Target
    foreach($relative in @(Get-ManifestDirectories $Manifest)) {
        New-Item -ItemType Directory -Path (Resolve-ManagedPath $Target $relative) -Force | Out-Null
    }
    # Leave directories in place, even if empty. Never delete untracked user data.
}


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
function Invoke-FixtureCheckpoint([string]$Name,[string]$Path) {
    if ($env:MOD_MANAGER_TEST_CHECKPOINT -ne $Name) { return }
    Assert-FixturePath $Path
    $signal=[string]$env:MOD_MANAGER_TEST_SIGNAL
    if (-not $signal) { throw 'Fixture checkpoint signal path is missing.' }
    Assert-FixturePath $signal
    [IO.File]::WriteAllText($signal,$Name)
    for ($i=0; $i -lt 300; $i++) { Start-Sleep -Milliseconds 100 }
    throw 'Fixture checkpoint timed out.'
}
function Copy-VerifiedReplacement([string]$Source,[string]$Destination,[string]$ExpectedHash,[bool]$Replace,[string]$TransactionId='') {
    Assert-NoLinks $Source; Assert-NoLinks $Destination
    $existed=Test-Path -LiteralPath $Destination -PathType Leaf
    if ((Test-Path -LiteralPath $Destination) -and -not $existed) { throw "Destination is not a file: $Destination" }
    if ($existed -and -not $Replace) { throw "Restore collision: $Destination" }
    $oldHash=if ($existed) { Get-Hash $Destination } else { $null }
    if (!$TransactionId) { $TransactionId=[guid]::NewGuid().ToString('N') }
    if ($TransactionId -notmatch '^[a-f0-9]{32}$') { throw 'Invalid transaction identifier.' }
    $temp=Join-Path (Split-Path -Parent $Destination) ('.modmanager-'+$TransactionId+'-'+[guid]::NewGuid().ToString('N')+'.tmp')
    Assert-NoLinks $temp
    $owned=$false
    try {
        $out=[IO.File]::Open($temp,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        $owned=$true
        try { Invoke-FixtureCheckpoint 'copy-open' $Destination } catch { $out.Dispose(); throw }
        try { $inputStream=[IO.File]::OpenRead($Source); try { $inputStream.CopyTo($out); $out.Flush($true) } finally { $inputStream.Dispose() } } finally { $out.Dispose() }
        if ((Get-Hash $temp) -ne $ExpectedHash) { throw "Temporary copy hash mismatch: $Destination" }
        Assert-NoLinks $Destination
        if ($existed) { if (-not (Test-Path -LiteralPath $Destination -PathType Leaf) -or (Get-Hash $Destination) -ne $oldHash) { throw "Destination changed during copy: $Destination" } }
        elseif (Test-Path -LiteralPath $Destination) { throw "Destination appeared during copy: $Destination" }
        [IO.File]::Move($temp,$Destination,$existed)
        if ((Get-Hash $Destination) -ne $ExpectedHash) { throw "Restored file hash mismatch: $Destination" }
    } finally { if ($owned -and (Test-Path -LiteralPath $temp -PathType Leaf)) { Remove-Item -LiteralPath $temp -Force } }
}
function Test-Mutable($File) { return $File.mutable }
function Get-ManifestIdentity($Manifest) {
    $items=@($Manifest.files | Sort-Object destination | ForEach-Object { [ordered]@{destination=$_.destination;hash=$_.hash;mutable=$_.mutable} })
    $dirs=@(Get-ManifestDirectories $Manifest | Sort-Object)
    $text=if ($dirs.Count) { ConvertTo-Json -InputObject ([ordered]@{files=$items;directories=$dirs}) -Depth 5 -Compress } else { ConvertTo-Json -InputObject $items -Depth 5 -Compress }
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
    foreach($f in $Manifest.files) {
        if (-not $seen.Contains([string]$f.destination)) { throw "Incomplete backup manifest: $Snapshot" }
        if (-not (Test-Mutable $f) -and (Get-Hash (Resolve-ManagedPath $Snapshot $f.destination)) -ne $f.hash) { throw "Immutable backup differs from component manifest: $($f.destination)" }
    }
    foreach($file in Get-ChildItem -LiteralPath $Snapshot -Recurse -File -Force) {
        Assert-NoLinks $file.FullName
        $relative=[IO.Path]::GetRelativePath($Snapshot,$file.FullName)
        if ($relative -ne 'backup-complete.json' -and -not $seen.Contains($relative)) { throw "Unexpected backup file: $relative" }
    }
    return $true
}
function Write-NewJournal([string]$StateRoot,$Record) {
    $path=Join-Path $StateRoot 'journal.json'; $temp=Join-Path $StateRoot 'journal.pending.json'
    Assert-NoLinks $path; Assert-NoLinks $temp
    if ((Test-Path -LiteralPath $path) -or (Test-Path -LiteralPath $temp)) { throw 'Existing transaction journal requires manual review.' }
    $json=ConvertTo-Json -InputObject $Record -Depth 10
    $file=[IO.File]::Open($temp,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try { $bytes=[Text.Encoding]::UTF8.GetBytes($json); $file.Write($bytes,0,$bytes.Length); $file.Flush($true) } finally { $file.Dispose() }
    Move-Item -LiteralPath $temp -Destination $path
}
function Update-Journal([string]$StateRoot,$Record) {
    $path=Join-Path $StateRoot 'journal.json'; $temp=Join-Path $StateRoot 'journal.next.json'
    Assert-NoLinks $path; Assert-NoLinks $temp
    $json=ConvertTo-Json -InputObject $Record -Depth 10
    $file=[IO.File]::Open($temp,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try { $bytes=[Text.Encoding]::UTF8.GetBytes($json); $file.Write($bytes,0,$bytes.Length); $file.Flush($true) } finally { $file.Dispose() }
    [IO.File]::Move($temp,$path,$true)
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
    $directories=@(foreach($component in $Inventory.components) {
        if (!$chosen.Contains([string]$component.name)) { continue }
        if ($component -is [Collections.IDictionary]) { if ($component.Contains('directories')) { $component.directories } }
        elseif ($component.PSObject.Properties['directories']) { $component.directories }
    })
    return [pscustomobject]@{schema=1;name=$Profile.name;files=@($files);directories=$directories}
}
function Test-ComponentManifest($Manifest,[string]$SourceRoot) {
    Assert-ManagedRole $SourceRoot 'Source'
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
    Assert-ManagedRole $StateRoot 'State'
    if (-not $Target) { $Target=$StateRoot }; Assert-ManagedRole $Target 'Target'
    $canonical=[IO.Path]::GetFullPath($Target).TrimEnd('\').ToUpperInvariant()
    $hasher=[Security.Cryptography.SHA256]::Create()
    try { $key=[Convert]::ToHexString($hasher.ComputeHash([Text.Encoding]::UTF8.GetBytes($canonical))) } finally { $hasher.Dispose() }
    $lockDir=if ($null -ne $script:ActualContext) { Join-Path $StateRoot '.locks' } else { Join-Path $script:FixtureRoot '.locks' }; Assert-NoLinks $lockDir
    New-Item -ItemType Directory -Path $lockDir -Force | Out-Null
    $lockPath = Join-Path $lockDir ($key+'.lock'); Assert-NoLinks $lockPath
    try { $lock = [IO.File]::Open($lockPath,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None) } catch { throw 'Another operation holds the management lock.' }
    try {
        if ($null -ne $script:ActualContext) { Assert-ActualSafety $script:ActualContext }
        & $Operation
    } finally { $lock.Dispose() }
}
function Get-State([string]$StateRoot) {
    $path=Join-Path $StateRoot 'deployment.json'; Assert-NoLinks $path
    if (Test-Path -LiteralPath $path) { return Get-Content -LiteralPath $path -Raw | ConvertFrom-Json }
    return $null
}
function Assert-NoTransactionArtifacts([string]$StateRoot) {
    foreach ($name in @('journal.json','journal.pending.json','journal.next.json','deployment.pending.json')) {
        $path=Join-Path $StateRoot $name; Assert-NoLinks $path
        if (Get-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue) { throw "Interrupted transaction: unresolved artifact requires recovery: $path" }
    }
}
function Test-Deployment($Manifest,[string]$Target,[string]$StateRoot) {
    Assert-ManagedRole $Target 'Target'; Assert-ManagedRole $StateRoot 'State'
    Assert-NoTransactionArtifacts $StateRoot
    Assert-DirectoryInventory $Manifest $Target
    $state=Get-State $StateRoot
    if (!$state) { foreach($f in $Manifest.files) { $p=Resolve-ManagedPath $Target $f.destination; if (Test-Path -LiteralPath $p) { throw "Disabled state has leftover or conflicting file: $p" } }; return 'disabled' }
    if (-not $state.PSObject.Properties['schema'] -or -not $state.PSObject.Properties['files'] -or -not $state.PSObject.Properties['target'] -or -not $state.PSObject.Properties['manifest'] -or $state.schema -ne 2 -or $state.target -ne [IO.Path]::GetFullPath($Target) -or $state.manifest -ne (Get-ManifestIdentity $Manifest) -or @($state.files).Count -ne @($Manifest.files).Count) { throw 'Deployment ledger incomplete or invalid.' }
    foreach ($f in $Manifest.files) {
        $matches=@($state.files | Where-Object { $_.destination -eq $f.destination })
        if ($matches.Count -ne 1) { throw 'Deployment ledger incomplete or duplicate.' }
        $p=Resolve-ManagedPath $Target $f.destination
        if (!(Test-Path -LiteralPath $p -PathType Leaf)) { throw "Managed file missing: $p" }
        if ($matches[0].hash -ne $f.hash -or (!(Test-Mutable $f) -and (Get-Hash $p) -ne $f.hash)) { throw "Managed file changed or ledger tampered: $p" }
    }
    foreach($relative in @(Get-ManifestDirectories $Manifest)) {
        if (!(Test-Path -LiteralPath (Resolve-ManagedPath $Target $relative) -PathType Container)) { throw "Required directory missing: $relative" }
    }
    return 'enabled'
}
function Install-Managed($Manifest,[string]$SourceRoot,[string]$Target,[string]$StateRoot,[switch]$WhatIf) {
    Assert-ManagedRole $SourceRoot 'Source'; Assert-ManagedRole $Target 'Target'; Assert-ManagedRole $StateRoot 'State'
    $paths=@($SourceRoot,$Target,$StateRoot) | ForEach-Object { [IO.Path]::GetFullPath($_).TrimEnd('\') }
    for($i=0;$i -lt $paths.Count;$i++){for($j=$i+1;$j -lt $paths.Count;$j++){if($paths[$i] -eq $paths[$j] -or $paths[$i].StartsWith($paths[$j]+'\',[StringComparison]::OrdinalIgnoreCase) -or $paths[$j].StartsWith($paths[$i]+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Source, target, and state paths must not overlap.'}}}
    Assert-NoLinks $SourceRoot; Assert-NoLinks $Target; Assert-NoLinks $StateRoot
    $null=Test-ComponentManifest $Manifest $SourceRoot
    Assert-NoTransactionArtifacts $StateRoot
    if (Get-State $StateRoot) { return Test-Deployment $Manifest $Target $StateRoot }
    foreach ($f in $Manifest.files) { $dst=Resolve-ManagedPath $Target $f.destination; if (Test-Path -LiteralPath $dst) { throw "Destination collision: $dst" } }
    Assert-DirectoryInventory $Manifest $Target
    $buildPlan={
        foreach ($f in $Manifest.files) {
            $src=Resolve-ManagedPath $SourceRoot $f.source; $expectedHash=$f.hash
            if (Test-Mutable $f) {
                if ([IO.Path]::GetExtension($f.destination) -notin @('.json','.xml','.ini','.txt')) { throw "Unsafe mutable file type: $($f.destination)" }
                $backupRoot=Get-ManagedBackupRoot $StateRoot; Assert-NoLinks $backupRoot
                $candidates=@(Get-ChildItem -LiteralPath $backupRoot -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending)
                $latest=$null
                foreach($candidate in $candidates) { if (Test-CompleteBackup $candidate.FullName $Manifest $Target) { $latest=$candidate; break }; throw "Incomplete newer backup requires manual review: $($candidate.FullName)" }
                if ($latest) { $saved=Resolve-ManagedPath $latest.FullName $f.destination; if (Test-Path -LiteralPath $saved -PathType Leaf) { $backupIndex=Get-Content -LiteralPath (Join-Path $latest.FullName 'backup-complete.json') -Raw | ConvertFrom-Json; $matches=@($backupIndex.files | Where-Object { $_.path -eq $f.destination }); if ($matches.Count -ne 1) { throw "Invalid backup entry: $($f.destination)" }; $src=$saved; $expectedHash=$matches[0].hash } }
            }
            $actualHash=Get-Hash $src
            if ($actualHash -ne $expectedHash) { throw "Source changed after verification: $src" }
            [pscustomobject]@{destination=$f.destination;source=$src;hash=$actualHash}
        }
    }
    if ($WhatIf) {
        $plan=@(& $buildPlan)
        "Would install managed files."
        foreach ($file in $plan) { "Would create file: $($file.destination) [SHA-256 $($file.hash)]" }
        $directories=@(Get-ManifestDirectories $Manifest)
        $directories+=@($plan | ForEach-Object { Split-Path -Parent $_.destination } | Where-Object { $_ })
        $missing=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($directory in $directories) {
            for ($parent=$directory; $parent; $parent=Split-Path -Parent $parent) {
                if (!(Test-Path -LiteralPath (Resolve-ManagedPath $Target $parent))) { $null=$missing.Add($parent) }
            }
        }
        foreach ($directory in ($missing | Sort-Object)) { "Would create directory: $directory" }
        return
    }
    Invoke-WithLock $StateRoot {
        Assert-NoTransactionArtifacts $StateRoot
        $null=Test-ComponentManifest $Manifest $SourceRoot
        if (Get-State $StateRoot) { throw 'Deployment changed during preparation.' }
        foreach ($f in $Manifest.files) { if (Test-Path -LiteralPath (Resolve-ManagedPath $Target $f.destination)) { throw 'Destination collision during preparation.' } }
        $plan=@(& $buildPlan)
        $journal=Join-Path $StateRoot 'journal.json'
        $record=@{schema=1;id=[guid]::NewGuid().ToString('N');operation='install';target=[IO.Path]::GetFullPath($Target);manifest=(Get-ManifestIdentity $Manifest);completed=@();files=@($plan | ForEach-Object { @{destination=$_.destination;hash=$_.hash} })}
        Write-NewJournal $StateRoot $record
        $created=[Collections.Generic.List[string]]::new()
        $committed=$false
        try {
            New-ManagedDirectories $Manifest $Target
            foreach ($f in $plan) {
                $src=$f.source; Assert-NoLinks $src; $dst=Resolve-ManagedPath $Target $f.destination
                New-Item -ItemType Directory -Path (Split-Path -Parent $dst) -Force | Out-Null
                Copy-VerifiedReplacement $src $dst $f.hash $false $record.id
                $created.Add($dst)
                $record.completed+= $f.destination
                Update-Journal $StateRoot $record
            }
            $ledger=Join-Path $StateRoot 'deployment.json'
            $temporary=Join-Path $StateRoot 'deployment.pending.json'
            Invoke-FixtureCheckpoint 'install-before-ledger' $Target
            @{schema=2;target=[IO.Path]::GetFullPath($Target);manifest=(Get-ManifestIdentity $Manifest);files=@($Manifest.files | ForEach-Object { @{destination=$_.destination;hash=$_.hash} })} | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $temporary -Encoding UTF8
            Move-Item -LiteralPath $temporary -Destination $ledger
            $committed=$true
            Remove-Item -LiteralPath $journal
        } catch {
            if (-not $committed) {
                foreach ($p in $created) {
                    Assert-NoLinks $p
                    if (Test-Path -LiteralPath $p) {
                        $relative=[IO.Path]::GetRelativePath($Target,$p)
                        $entry=@($plan | Where-Object { $_.destination -eq $relative })
                        if ($entry.Count -ne 1 -or -not (Test-Path -LiteralPath $p -PathType Leaf) -or (Get-Hash $p) -ne $entry[0].hash) { throw "Rollback conflict; preserve journal and inspect: $p" }
                    }
                }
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
function New-VerifiedSnapshot($Manifest,[string]$Target,[string]$StateRoot) {
    $dataDirs=@('RampageFiles\Saved Vehicles','RampageFiles\Saved Outfits','RampageFiles\Saved Loadouts','RampageFiles\Saved Teleports','RampageFiles\Spooner\INI','RampageFiles\Spooner\JSON','RampageFiles\Spooner\XML','RampageFiles\Map Mods','RampageFiles\IPLS','RampageFiles\Language')
    $copies=[Collections.Generic.List[object]]::new()
    foreach ($f in $Manifest.files) {
        $mutable=Test-Mutable $f
        if ($mutable -and [IO.Path]::GetExtension($f.destination) -notin @('.json','.xml','.ini','.txt')) { throw "Unsafe mutable file type: $($f.destination)" }
        $copies.Add([pscustomobject]@{relative=$f.destination;path=(Resolve-ManagedPath $Target $f.destination);mutable=$mutable})
    }
    $ledger=Join-Path $StateRoot 'deployment.json'; Assert-NoLinks $ledger
    if (-not (Test-Path -LiteralPath $ledger -PathType Leaf)) { throw 'Deployment state missing for backup.' }
    if (@($Manifest.files | Where-Object { $_.destination -ieq '.manager\deployment.json' }).Count) { throw 'Manifest conflicts with backup metadata.' }
    $copies.Add([pscustomobject]@{relative='.manager\deployment.json';path=$ledger;mutable=$false})
    foreach ($dir in $dataDirs) {
        $path=Resolve-ManagedPath $Target $dir
        if (-not (Test-Path -LiteralPath $path -PathType Container)) { continue }
        foreach ($file in Get-ChildItem -LiteralPath $path -File -Recurse -Force) {
            Assert-NoLinks $file.FullName
            if ($file.Extension -notin @('.json','.xml','.ini','.txt')) { throw "Unsafe generated data file: $($file.FullName)" }
            $relative=[IO.Path]::GetRelativePath($Target,$file.FullName)
            if (@($Manifest.files | Where-Object { $_.destination -eq $relative }).Count) { continue }
            $copies.Add([pscustomobject]@{relative=$relative;path=$file.FullName;mutable=$false})
        }
    }
    $snapshot=Join-Path (Get-ManagedBackupRoot $StateRoot) ((Get-Date -Format 'yyyyMMdd-HHmmss-fff')+'-'+[guid]::NewGuid().ToString('N'))
    Assert-NoLinks $snapshot
    foreach ($item in $copies) {
        $out=Resolve-ManagedPath $snapshot $item.relative
        New-Item -ItemType Directory -Path (Split-Path -Parent $out) -Force | Out-Null
        Copy-Item -LiteralPath $item.path -Destination $out
        if ((Get-Hash $out) -ne (Get-Hash $item.path)) { throw "Preservation failed: $($item.path)" }
        Invoke-FixtureCheckpoint 'backup-copy' $Target
    }
    $backupFiles=@(foreach($item in $copies) { $out=Resolve-ManagedPath $snapshot $item.relative; [ordered]@{path=$item.relative;hash=(Get-Hash $out)} })
    foreach($f in $Manifest.files) { if (-not (Test-Mutable $f) -and (Get-Hash (Resolve-ManagedPath $snapshot $f.destination)) -ne $f.hash) { throw "Immutable backup hash mismatch: $($f.destination)" } }
    $backupRecord=[ordered]@{schema=1;target=[IO.Path]::GetFullPath($Target);manifest=(Get-ManifestIdentity $Manifest);files=$backupFiles}
    $pending=Join-Path $snapshot 'backup-pending.json'; $complete=Join-Path $snapshot 'backup-complete.json'
    $backupRecord | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $pending -Encoding UTF8
    Move-Item -LiteralPath $pending -Destination $complete
    if (-not (Test-CompleteBackup $snapshot $Manifest $Target)) { throw 'Backup did not complete.' }
    return $snapshot
}
function Backup-Managed($Manifest,[string]$SourceRoot,[string]$Target,[string]$StateRoot,[switch]$WhatIf) {
    Assert-ManagedRole $SourceRoot 'Source'; Assert-ManagedRole $Target 'Target'; Assert-ManagedRole $StateRoot 'State'
    $paths=@($SourceRoot,$Target,$StateRoot) | ForEach-Object { [IO.Path]::GetFullPath($_).TrimEnd('\') }
    for($i=0;$i -lt $paths.Count;$i++){for($j=$i+1;$j -lt $paths.Count;$j++){if($paths[$i] -eq $paths[$j] -or $paths[$i].StartsWith($paths[$j]+'\',[StringComparison]::OrdinalIgnoreCase) -or $paths[$j].StartsWith($paths[$i]+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Source, target, and state paths must not overlap.'}}}
    $null=Test-ComponentManifest $Manifest $SourceRoot
    if ((Test-Deployment $Manifest $Target $StateRoot) -ne 'enabled') { throw 'Backup requires an enabled isolated profile.' }
    if ($WhatIf) { return 'Would back up managed files.' }
    Invoke-WithLock $StateRoot {
        $null=Test-ComponentManifest $Manifest $SourceRoot
        if ((Test-Deployment $Manifest $Target $StateRoot) -ne 'enabled') { throw 'Backup requires an enabled isolated profile.' }
        New-VerifiedSnapshot $Manifest $Target $StateRoot
    } -Target $Target
}
function Get-ManagedBackupStatus($Manifest,[string]$Target,[string]$StateRoot) {
    Assert-ManagedRole $Target 'Target'; Assert-ManagedRole $StateRoot 'State'
    $base=Get-ManagedBackupRoot $StateRoot; Assert-NoLinks $base
    $valid=[Collections.Generic.List[string]]::new(); $invalid=[Collections.Generic.List[string]]::new()
    foreach($dir in @(Get-ChildItem -LiteralPath $base -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending)) {
        try { if (Test-CompleteBackup $dir.FullName $Manifest $Target) { $valid.Add($dir.FullName) } else { $invalid.Add($dir.FullName) } } catch { $invalid.Add($dir.FullName) }
    }
    [pscustomobject]@{ValidCount=$valid.Count;InvalidCount=$invalid.Count;Latest=if($valid.Count){$valid[0]}else{$null};ValidPaths=@($valid)}
}
function Restore-Managed($Manifest,[string]$SourceRoot,[string]$Target,[string]$StateRoot,[string]$BackupPath,[switch]$Replace,[switch]$WhatIf,[switch]$Interactive) {
    Assert-ManagedRole $SourceRoot 'Source'; Assert-ManagedRole $Target 'Target'; Assert-ManagedRole $StateRoot 'State'
    $paths=@($SourceRoot,$Target,$StateRoot) | ForEach-Object { [IO.Path]::GetFullPath($_).TrimEnd('\') }
    for($i=0;$i -lt $paths.Count;$i++){for($j=$i+1;$j -lt $paths.Count;$j++){if($paths[$i] -eq $paths[$j] -or $paths[$i].StartsWith($paths[$j]+'\',[StringComparison]::OrdinalIgnoreCase) -or $paths[$j].StartsWith($paths[$i]+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Source, target, and state paths must not overlap.'}}}
    if (-not $BackupPath) { throw 'Select a backup directory.' }
    $base=[IO.Path]::GetFullPath((Get-ManagedBackupRoot $StateRoot)).TrimEnd('\')+'\'
    $snapshot=[IO.Path]::GetFullPath($BackupPath)
    if (-not $snapshot.StartsWith($base,[StringComparison]::OrdinalIgnoreCase) -or (Split-Path -Parent $snapshot).TrimEnd('\') -ne $base.TrimEnd('\')) { throw 'Backup must be an immediate directory inside the fixture backup root.' }
    Assert-NoLinks $snapshot
    $null=Test-ComponentManifest $Manifest $SourceRoot
    if ((Test-Deployment $Manifest $Target $StateRoot) -ne 'enabled') { throw 'Restore requires an enabled isolated profile.' }
    if (-not (Test-CompleteBackup $snapshot $Manifest $Target)) { throw 'Backup is incomplete.' }
    $record=Get-Content -LiteralPath (Join-Path $snapshot 'backup-complete.json') -Raw | ConvertFrom-Json
    $files=@(foreach($entry in $record.files) {
        $relative=[string]$entry.path
        $isMutable=@($Manifest.files | Where-Object { $_.destination -eq $relative -and (Test-Mutable $_) }).Count -eq 1
        if ($isMutable -and [IO.Path]::GetExtension($relative) -notin @('.json','.xml','.ini','.txt')) { throw "Unsafe mutable file type: $relative" }
        $isData=$relative -match '^RampageFiles\\(Saved Vehicles|Saved Outfits|Saved Loadouts|Saved Teleports|Map Mods|IPLS|Language|Spooner\\(INI|JSON|XML))\\' -and [IO.Path]::GetExtension($relative) -in @('.json','.xml','.ini','.txt')
        if ($isMutable -or $isData) {
            $src=Resolve-ManagedPath $snapshot $relative
            $dst=Resolve-ManagedPath $Target $relative
            $existing=if (Test-Path -LiteralPath $dst) { Get-Hash $dst }
            [pscustomobject]@{source=$src;destination=$dst;hash=$entry.hash;existing=$existing}
        }
    })
    $collisions=@($files | Where-Object { $_.existing -and $_.existing -ne $_.hash })
    if ($collisions.Count -and !$Replace) {
        if (!$Interactive -or $WhatIf) { throw "Restore collision; replacement requires explicit authorization: $($collisions[0].destination)" }
        foreach ($file in $collisions) { Write-Host "Would replace: $($file.destination)" }
        if ((Read-Host 'Current data will be backed up first. Type REPLACE to continue') -cne 'REPLACE') { throw 'Restore cancelled. Existing settings were preserved.' }
        $Replace=$true
    }
    if ($WhatIf) { return "Would restore $($files.Count) data files." }
    Invoke-WithLock $StateRoot {
        if ((Test-Deployment $Manifest $Target $StateRoot) -ne 'enabled' -or -not (Test-CompleteBackup $snapshot $Manifest $Target)) { throw 'Restore verification failed.' }
        foreach($file in $files) {
            $existing=if (Test-Path -LiteralPath $file.destination) { Get-Hash $file.destination }
            if ($Interactive -and $existing -ne $file.existing) { throw "Restore cancelled; destination changed after preview: $($file.destination)" }
            if ($existing -and $existing -ne $file.hash -and !$Replace) { throw "Restore collision; replacement requires explicit authorization: $($file.destination)" }
        }
        if ($Replace) { $null=New-VerifiedSnapshot $Manifest $Target $StateRoot }
        $journal=Join-Path $StateRoot 'journal.json'
        $record=@{schema=1;id=[guid]::NewGuid().ToString('N');operation='restore';target=[IO.Path]::GetFullPath($Target);manifest=(Get-ManifestIdentity $Manifest);backup=(Split-Path -Leaf $snapshot);files=@($Manifest.files | ForEach-Object { @{destination=$_.destination;hash=$_.hash} })}
        Write-NewJournal $StateRoot $record
        foreach($file in $files) {
            if ((Test-Path -LiteralPath $file.destination) -and (Get-Hash $file.destination) -eq $file.hash) { continue }
            New-Item -ItemType Directory -Path (Split-Path -Parent $file.destination) -Force | Out-Null
            Copy-VerifiedReplacement $file.source $file.destination $file.hash ([bool]$Replace) $record.id
        }
        Remove-Item -LiteralPath $journal -Force
        "Restored $($files.Count) data files."
    } -Target $Target
}
function Backup-FixtureSaves([string]$SaveRoot,[string]$StateRoot,[switch]$WhatIf) {
    Assert-FixturePath $SaveRoot; Assert-FixturePath $StateRoot
    $save=[IO.Path]::GetFullPath($SaveRoot).TrimEnd('\'); $state=[IO.Path]::GetFullPath($StateRoot).TrimEnd('\')
    if ($save -eq $state -or $save.StartsWith($state+'\',[StringComparison]::OrdinalIgnoreCase) -or $state.StartsWith($save+'\',[StringComparison]::OrdinalIgnoreCase)) { throw 'Save and state directories must not overlap.' }
    $files=@(Get-ChildItem -LiteralPath $save -File -Force | Where-Object { $_.Name -match '^SGTA5[0-9]{4}$' })
    if (-not $files.Count) { throw 'No recognized fixture save files found.' }
    foreach($f in $files) { Assert-NoLinks $f.FullName }
    if ($WhatIf) { return "Would back up $($files.Count) fixture saves." }
    $destination=Join-Path (Join-Path $state 'Save Backups') ((Get-Date -Format 'yyyyMMdd-HHmmss-fff')+'-'+[guid]::NewGuid().ToString('N'))
    Assert-NoLinks $destination; New-Item -ItemType Directory -Path $destination | Out-Null
    $records=@(foreach($f in $files) { $hash=Get-Hash $f.FullName; $out=Join-Path $destination $f.Name; Copy-Item -LiteralPath $f.FullName -Destination $out; if ((Get-Hash $out) -ne $hash -or (Get-Hash $f.FullName) -ne $hash) { throw "Save changed during backup: $($f.Name)" }; @{name=$f.Name;sha256=$hash} })
    @{schema=1;kind='fixture-only';files=$records} | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $destination 'backup-complete.json') -Encoding utf8
    return $destination
}
function Remove-Managed($Manifest,[string]$SourceRoot,[string]$Target,[string]$StateRoot,[switch]$WhatIf) {
    Assert-ManagedRole $SourceRoot 'Source'; Assert-ManagedRole $Target 'Target'; Assert-ManagedRole $StateRoot 'State'
    $paths=@($SourceRoot,$Target,$StateRoot) | ForEach-Object { [IO.Path]::GetFullPath($_).TrimEnd('\') }
    for($i=0;$i -lt $paths.Count;$i++){for($j=$i+1;$j -lt $paths.Count;$j++){if($paths[$i] -eq $paths[$j] -or $paths[$i].StartsWith($paths[$j]+'\',[StringComparison]::OrdinalIgnoreCase) -or $paths[$j].StartsWith($paths[$i]+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Source, target, and state paths must not overlap.'}}}
    $null=Test-ComponentManifest $Manifest $SourceRoot
    Assert-NoTransactionArtifacts $StateRoot
    if (-not (Get-State $StateRoot)) { return Test-Deployment $Manifest $Target $StateRoot }
    $null=Test-Deployment $Manifest $Target $StateRoot
    if ($WhatIf) { return 'Would remove managed files.' }
    Invoke-WithLock $StateRoot {
        Assert-NoTransactionArtifacts $StateRoot
        $null=Test-ComponentManifest $Manifest $SourceRoot
        if (-not (Get-State $StateRoot)) { return Test-Deployment $Manifest $Target $StateRoot }
        $null=Test-Deployment $Manifest $Target $StateRoot
        $snapshot=New-VerifiedSnapshot $Manifest $Target $StateRoot
        $journal=Join-Path $StateRoot 'journal.json'
        $record=@{schema=1;id=[guid]::NewGuid().ToString('N');operation='remove';target=[IO.Path]::GetFullPath($Target);manifest=(Get-ManifestIdentity $Manifest);backup=(Split-Path -Leaf $snapshot);files=@($Manifest.files | ForEach-Object { @{destination=$_.destination;hash=(Get-Hash (Resolve-ManagedPath $snapshot $_.destination))} })}
        Write-NewJournal $StateRoot $record
        $removed=[Collections.Generic.List[string]]::new()
        $committed=$false
        try {
            foreach ($f in $Manifest.files) {
                $p=Resolve-ManagedPath $Target $f.destination
                $backup=Resolve-ManagedPath $snapshot $f.destination
                if ((Get-Hash $p) -ne (Get-Hash $backup)) { throw "Managed file changed during removal: $p" }
                Remove-Item -LiteralPath $p -Force; $removed.Add($f.destination)
                Invoke-FixtureCheckpoint 'remove-after-delete' $Target
            }
            Remove-Item -LiteralPath (Join-Path $StateRoot 'deployment.json') -Force
            $committed=$true
            Remove-Item -LiteralPath $journal -Force
        } catch {
            if (-not $committed) {
                foreach ($relative in $removed) {
                    $p=Resolve-ManagedPath $Target $relative
                    if (Test-Path -LiteralPath $p) { throw "Rollback refused to overwrite: $p" }
                    $expected=@($record.files | Where-Object { $_.destination -eq $relative })[0].hash
                    Copy-VerifiedReplacement (Resolve-ManagedPath $snapshot $relative) $p $expected $false $record.id
                }
                Remove-Item -LiteralPath $journal -Force
            }
            throw
        }
        'disabled'
    } -Target $Target
}
function Recover-Managed($Manifest,[string]$SourceRoot,[string]$Target,[string]$StateRoot) {
    Assert-ManagedRole $SourceRoot 'Source'; Assert-ManagedRole $Target 'Target'; Assert-ManagedRole $StateRoot 'State'
    $paths=@($SourceRoot,$Target,$StateRoot) | ForEach-Object { [IO.Path]::GetFullPath($_).TrimEnd('\') }
    for($i=0;$i -lt $paths.Count;$i++){for($k=$i+1;$k -lt $paths.Count;$k++){if($paths[$i] -eq $paths[$k] -or $paths[$i].StartsWith($paths[$k]+'\',[StringComparison]::OrdinalIgnoreCase) -or $paths[$k].StartsWith($paths[$i]+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Source, target, and state paths must not overlap.'}}}
    Invoke-WithLock $StateRoot {
        $null=Test-ComponentManifest $Manifest $SourceRoot
        foreach ($name in @('journal.pending.json','journal.next.json','deployment.pending.json')) {
            $artifact=Join-Path $StateRoot $name; Assert-NoLinks $artifact
            if (Get-Item -LiteralPath $artifact -Force -ErrorAction SilentlyContinue) { throw "Ambiguous temporary transaction artifact; preserve for manual inspection: $artifact. Copy the state and target to a separate backup, then compare journal, ledger, file hashes and completed backups before any manual changes." }
        }
        $journal=Join-Path $StateRoot 'journal.json'; Assert-NoLinks $journal
        if (-not (Test-Path -LiteralPath $journal -PathType Leaf)) {
            $backupRoot=Get-ManagedBackupRoot $StateRoot; Assert-NoLinks $backupRoot
            foreach($dir in @(Get-ChildItem -LiteralPath $backupRoot -Directory -ErrorAction SilentlyContinue)) { if (-not (Test-Path -LiteralPath (Join-Path $dir.FullName 'backup-complete.json') -PathType Leaf)) { throw "Incomplete backup requires manual inspection; preserve: $($dir.FullName)" } }
            return 'no transaction'
        }
        try { $j=Get-Content -LiteralPath $journal -Raw | ConvertFrom-Json } catch { throw 'Invalid recovery journal.' }
        if ($j.schema -ne 1 -or $j.id -notmatch '^[0-9a-f]{32}$' -or $j.operation -notin @('install','remove','restore') -or $j.target -ne [IO.Path]::GetFullPath($Target) -or $j.manifest -ne (Get-ManifestIdentity $Manifest) -or @($j.files).Count -ne @($Manifest.files).Count) { throw 'Invalid recovery journal identity.' }
        if ($j.operation -eq 'restore') {
            if ($j.backup -notmatch '^\d{8}-\d{6}-\d{3}-[0-9a-f]{32}$') { throw 'Invalid recovery backup name.' }
            $restoreBackup=Resolve-ManagedPath (Get-ManagedBackupRoot $StateRoot) $j.backup
            if (-not (Test-CompleteBackup $restoreBackup $Manifest $Target)) { throw 'Recovery backup incomplete.' }
            $temporary=@(Get-ChildItem -LiteralPath $Target -Recurse -File -Force -Filter ('.modmanager-'+$j.id+'-*.tmp') -ErrorAction Stop | ForEach-Object { Assert-NoLinks $_.FullName; $_.FullName })
            throw "Interrupted restore requires manual inspection. Preserve journal: $journal ; backup: $restoreBackup ; target: $Target ; transaction temporary files: $($temporary -join ', '). Copy these paths before comparing hashes; do not overwrite or delete unresolved files."
        }
        $snapshot=$null; $backupRecord=$null
        if ($j.operation -eq 'remove') {
            if ($j.backup -notmatch '^\d{8}-\d{6}-\d{3}-[0-9a-f]{32}$') { throw 'Invalid recovery backup name.' }
            $snapshot=Resolve-ManagedPath (Get-ManagedBackupRoot $StateRoot) $j.backup
            if (-not (Test-CompleteBackup $snapshot $Manifest $Target)) { throw 'Recovery backup incomplete.' }
            $backupRecord=Get-Content -LiteralPath (Join-Path $snapshot 'backup-complete.json') -Raw | ConvertFrom-Json
        }
        foreach($f in $Manifest.files) {
            $entry=@($j.files | Where-Object { $_.destination -eq $f.destination })
            if ($entry.Count -ne 1 -or $entry[0].hash -notmatch '^[a-fA-F0-9]{64}$') { throw 'Invalid recovery journal entries.' }
            if ($j.operation -eq 'remove') {
                $backupEntry=@($backupRecord.files | Where-Object { $_.path -eq $f.destination })
                if ($backupEntry.Count -ne 1 -or $backupEntry[0].hash -ne $entry[0].hash) { throw 'Recovery journal and backup disagree.' }
            } elseif (-not (Test-Mutable $f) -and $entry[0].hash -ne $f.hash) { throw 'Recovery journal and manifest disagree.' }
            elseif (Test-Mutable $f) {
                $trusted=@($f.hash)
                $backupRoot=Get-ManagedBackupRoot $StateRoot; Assert-NoLinks $backupRoot
                foreach($dir in @(Get-ChildItem -LiteralPath $backupRoot -Directory -ErrorAction SilentlyContinue)) {
                    if (Test-CompleteBackup $dir.FullName $Manifest $Target) { $p=Resolve-ManagedPath $dir.FullName $f.destination; if (Test-Path -LiteralPath $p -PathType Leaf) { $trusted+=Get-Hash $p } }
                }
                if ($entry[0].hash -notin $trusted) { throw 'Recovery mutable hash is not backed by a verified source.' }
            }
        }
        if ($j.operation -eq 'install') {
            if (-not $j.PSObject.Properties['completed']) { throw 'Invalid recovery journal progress.' }
            $done=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            foreach($relative in $j.completed) { if (-not $done.Add([string]$relative) -or @($Manifest.files | Where-Object { $_.destination -eq $relative }).Count -ne 1) { throw 'Invalid recovery journal progress.' } }
        }
        $state=Get-State $StateRoot
        if ($state) {
            if (-not $state.PSObject.Properties['schema'] -or -not $state.PSObject.Properties['files'] -or -not $state.PSObject.Properties['target'] -or -not $state.PSObject.Properties['manifest'] -or $state.schema -ne 2 -or $state.target -ne [IO.Path]::GetFullPath($Target) -or $state.manifest -ne (Get-ManifestIdentity $Manifest) -or @($state.files).Count -ne @($Manifest.files).Count) { throw 'Invalid recovery deployment ledger.' }
            foreach($f in $Manifest.files) { $entry=@($state.files | Where-Object { $_.destination -eq $f.destination }); if ($entry.Count -ne 1 -or $entry[0].hash -ne $f.hash) { throw 'Invalid recovery deployment ledger.' } }
        }
        # Check every path before changing any: never replace unexpected content.
        foreach($f in $Manifest.files) {
            $p=Resolve-ManagedPath $Target $f.destination
            $expected=@($j.files | Where-Object { $_.destination -eq $f.destination })[0].hash
            $parent=Split-Path -Parent $p
            if (Test-Path -LiteralPath $parent -PathType Container) {
                $artifacts=@(Get-ChildItem -LiteralPath $parent -Filter ('.modmanager-'+$j.id+'-*.tmp') -Force)
                if ($artifacts.Count) { throw "Transaction-owned temporary file requires manual inspection: $($artifacts[0].FullName)" }
            }
            if (Test-Path -LiteralPath $p) {
                if ($j.operation -eq 'install' -and -not $state -and -not $done.Contains([string]$f.destination)) { throw "Recovery cannot establish file ownership; preserve and inspect: $p" }
                if (-not (Test-Path -LiteralPath $p -PathType Leaf) -or (Get-Hash $p) -ne $expected) { throw "Recovery conflict; preserve and inspect: $p" }
                if ($j.operation -eq 'remove' -and -not $state) { throw "Recovery conflict after removal commit: $p" }
            } elseif ($j.operation -eq 'install' -and $state) { throw "Recovery conflict; committed file missing: $p" }
        }
        if ($j.operation -eq 'install' -and -not $state) {
            foreach($f in $Manifest.files) { $p=Resolve-ManagedPath $Target $f.destination; if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force } }
        } elseif ($j.operation -eq 'remove' -and $state) {
            foreach($f in $Manifest.files) { $p=Resolve-ManagedPath $Target $f.destination; if (-not (Test-Path -LiteralPath $p)) { New-Item -ItemType Directory -Path (Split-Path -Parent $p) -Force | Out-Null; $expected=@($j.files | Where-Object { $_.destination -eq $f.destination })[0].hash; Copy-VerifiedReplacement (Resolve-ManagedPath $snapshot $f.destination) $p $expected $false $j.id } }
        }
        Remove-Item -LiteralPath $journal -Force
        return 'recovered'
    } -Target $Target
}

# Actual-game operations use the same engine, with exact paths and a fail-closed
# reviewed policy. No caller-supplied target or force flag can enter this scope.
function Assert-NoGameProcessNames([string[]]$Names) {
    $running=@($Names | Where-Object { $_ -match '(?i)^(GTA5|PlayGTAV|GTAVLauncher|Rockstar|SocialClub)' })
    if ($running.Count) { throw "BLOCKED: close game and launcher processes: $($running -join ', ')" }
}
function Assert-ClosedGame {
    $names=@(Get-Process -ErrorAction Stop | Select-Object -ExpandProperty ProcessName)
    Assert-NoGameProcessNames $names
}
function Assert-ReviewedDeploymentPolicy($policy,[string]$Action,[bool]$AuthorizeDeployment) {
    if ($policy.schema -ne 1 -or $policy.approved -isnot [bool] -or !$policy.approved -or !$policy.securityEvidence -or !$policy.compatibilityEvidence -or !$policy.componentEvidence -or $policy.gameVersion -ne '1.0.1013.20' -or $policy.executableSha256 -notmatch '^[0-9a-fA-F]{64}$' -or $policy.inventorySha256 -notmatch '^[0-9a-fA-F]{64}$' -or $policy.profileSha256 -notmatch '^[0-9a-fA-F]{64}$' -or $policy.signerThumbprint -notmatch '^[0-9a-fA-F]{40,64}$') { throw 'BLOCKED: independent security, authenticity and exact-build compatibility review is incomplete.' }
    if ($Action -notin @('Status','Verify') -and !$AuthorizeDeployment) { throw 'BLOCKED: explicit deployment authorization is required.' }
}
function Get-ActualSaveProfile([string]$StateRoot) {
    $record=Join-Path $StateRoot 'verified-save-profile.json'; Assert-NoLinks $record
    if (!(Test-Path -LiteralPath $record -PathType Leaf)) { throw 'BLOCKED: GTA V Enhanced save location has not been verified on this machine.' }
    $p=Get-Content -LiteralPath $record -Raw | ConvertFrom-Json
    if ($p.schema -ne 1 -or $p.edition -ne 'Enhanced' -or !$p.evidence -or ![IO.Path]::IsPathFullyQualified([string]$p.path)) { throw 'BLOCKED: invalid verified save profile record.' }
    $save=[IO.Path]::GetFullPath([string]$p.path).TrimEnd('\')
    if ($save -eq [IO.Path]::GetPathRoot($save).TrimEnd('\')) { throw 'BLOCKED: save profile cannot be a drive root.' }
    foreach($root in @($script:ActualRoot,$script:ActualTarget)) {
        if ($save -eq $root -or $save.StartsWith($root+'\',[StringComparison]::OrdinalIgnoreCase) -or $root.StartsWith($save+'\',[StringComparison]::OrdinalIgnoreCase)) { throw 'BLOCKED: save profile overlaps game or manager.' }
    }
    Assert-NoLinks $save
    if (!(Test-Path -LiteralPath $save -PathType Container)) { throw 'BLOCKED: verified save directory is unavailable.' }
    return $save
}
function Get-ActualSaveEntries([string]$Save) {
    $files=@(Get-ChildItem -LiteralPath $Save -File -Force -ErrorAction Stop | Where-Object { $_.Name -match '^SGTA5[0-9]{4}(\.bak)?$' })
    if (!@($files | Where-Object { $_.Name -match '^SGTA5[0-9]{4}$' }).Count) { throw 'BLOCKED: no recognized Story Mode saves in the configured profile.' }
    foreach($f in $files) { Assert-NoLinks $f.FullName; [pscustomobject]@{name=$f.Name;sha256=(Get-Hash $f.FullName)} }
}
function Backup-ActualSaves([string]$StateRoot,[switch]$WhatIf) {
    $save=Get-ActualSaveProfile $StateRoot
    Assert-ClosedGame
    $entries=@(Get-ActualSaveEntries $save)
    $base=Join-Path $script:ActualRoot 'Backups\Game Saves'; Assert-NoLinks $base
    if ($WhatIf) { return "Would copy $($entries.Count) saves from verified profile: $save" }
    $dest=Join-Path $base ((Get-Date -Format 'yyyyMMdd-HHmmss-fff')+'-'+[guid]::NewGuid().ToString('N'))
    Assert-NoLinks $dest; New-Item -ItemType Directory -Path $dest | Out-Null
    foreach($e in $entries) {
        Assert-ClosedGame
        $from=Resolve-ManagedPath $save $e.name
        Copy-VerifiedReplacement $from (Resolve-ManagedPath $dest $e.name) $e.sha256 $false
        if ((Get-Hash $from) -ne $e.sha256) { throw "Save changed during backup: $from" }
    }
    $after=@(Get-ActualSaveEntries $save)
    if ($after.Count -ne $entries.Count) { throw 'Save set changed during backup.' }
    foreach($e in $entries) { if (@($after | Where-Object { $_.name -eq $e.name -and $_.sha256 -eq $e.sha256 }).Count -ne 1) { throw 'Save set changed during backup.' } }
    $pending=Join-Path $dest 'backup-pending.json'
    @{schema=1;kind='enhanced-story-mode';source=$save;files=$entries} | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $pending -Encoding utf8
    Move-Item -LiteralPath $pending -Destination (Join-Path $dest 'backup-complete.json')
    return $dest
}
function Assert-CurrentSaveBackup([string]$StateRoot) {
    $save=Get-ActualSaveProfile $StateRoot; $entries=@(Get-ActualSaveEntries $save)
    $base=Join-Path $script:ActualRoot 'Backups\Game Saves'; Assert-NoLinks $base
    foreach($dir in @(Get-ChildItem -LiteralPath $base -Directory -ErrorAction SilentlyContinue)) {
        Assert-NoLinks $dir.FullName
        $index=Join-Path $dir.FullName 'backup-complete.json'; Assert-NoLinks $index
        if (!(Test-Path -LiteralPath $index -PathType Leaf)) { continue }
        try {
            $record=Get-Content -LiteralPath $index -Raw | ConvertFrom-Json
            if ($record.schema -ne 1 -or $record.kind -ne 'enhanced-story-mode' -or $record.source -ne $save -or @($record.files).Count -ne $entries.Count) { continue }
            $matches=$true
            foreach($e in $entries) {
                $p=Resolve-ManagedPath $dir.FullName $e.name
                if (@($record.files | Where-Object { $_.name -eq $e.name -and $_.sha256 -eq $e.sha256 }).Count -ne 1 -or !(Test-Path -LiteralPath $p -PathType Leaf) -or (Get-Hash $p) -ne $e.sha256) { $matches=$false; break }
            }
            if ($matches) { return }
        } catch { continue }
    }
    throw 'BLOCKED: no verified backup matches current Story Mode saves.'
}
function Assert-ActualSafety($Context) {
    foreach($role in @('Source','Target','State','Backups')) { Assert-NoLinks $Context[$role] }
    if ((Get-Hash $Context.PolicyPath) -ne $Context.PolicyHash -or (Get-Hash $Context.InventoryPath) -ne $Context.Policy.inventorySha256 -or (Get-Hash $Context.ProfilePath) -ne $Context.Policy.profileSha256) { throw 'BLOCKED: reviewed deployment inputs changed.' }
    Assert-ClosedGame
    $exe=Join-Path $Context.Target 'GTA5_Enhanced.exe'; Assert-NoLinks $exe
    $sig=Get-AuthenticodeSignature -LiteralPath $exe
    if ($sig.Status -ne 'Valid' -or !$sig.SignerCertificate -or $sig.SignerCertificate.Thumbprint -ne $Context.Policy.signerThumbprint -or (Get-Item -LiteralPath $exe).VersionInfo.FileVersion -ne $Context.Policy.gameVersion -or (Get-Hash $exe) -ne $Context.Policy.executableSha256) { throw 'BLOCKED: game version, signer or reviewed executable hash mismatch.' }
    foreach($file in @(Get-ChildItem -LiteralPath $Context.Target -File -Force | Where-Object { $_.Name -match '(?i)\.asi$|^scripthook|^(dsound|version|dinput8|xinput1_4|socialclub|rune64)\.dll$' })) {
        Assert-NoLinks $file.FullName
        if (@($Context.Manifest.files | Where-Object { $_.destination -eq $file.Name }).Count) { continue } # engine handles ownership and collisions
        $hash=Get-Hash $file.FullName
        $review=@($Context.Policy.reviewedExistingFiles | Where-Object { $_.name -eq $file.Name -and $_.sha256 -eq $hash })
        if ($file.Name -ieq 'RUNE64.dll' -or $review.Count -ne 1 -or (Get-AuthenticodeSignature -LiteralPath $file.FullName).Status -ne 'Valid') { throw "BLOCKED: unresolved executable/proxy candidate: $($file.FullName)" }
    }
    $required=[long]0
    foreach($f in $Context.Manifest.files) {
        $p=Resolve-ManagedPath $Context.Source $f.source
        if (!(Test-Path -LiteralPath $p -PathType Leaf) -or (Get-Hash $p) -ne $f.hash) { throw "BLOCKED: reviewed component changed: $p" }
        $required+=(Get-Item -LiteralPath $p).Length
    }
    foreach($root in @($Context.Target,$Context.State,$Context.Backups)) {
        if ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($root)).AvailableFreeSpace -lt (3*$required+256MB)) { throw "BLOCKED: insufficient free space at $root" }
    }
    if ($Context.Action -in @('Install','Enable') -and $Context.Profile -ne 'Vanilla') { Assert-CurrentSaveBackup $Context.State }
}
function Invoke-ManagedRoute($Manifest,[string]$SourceRoot,[string]$Target,[string]$StateRoot,[string]$Action,[string]$Profile='Rampage',[string]$BackupPath,[int]$BackupChoice=0,[switch]$Replace,[switch]$WhatIf,[switch]$Interactive) {
    Assert-ManagedRole $SourceRoot 'Source'; Assert-ManagedRole $Target 'Target'; Assert-ManagedRole $StateRoot 'State'
    switch ($Action) {
        { $_ -in 'Status','Verify' } {
            $null=Test-ComponentManifest $Manifest $SourceRoot
            $active=Test-Deployment $Manifest $Target $StateRoot
            $backup=Get-ManagedBackupStatus $Manifest $Target $StateRoot
            if ($Action -eq 'Verify' -and $backup.InvalidCount) { throw 'Incomplete or invalid backups detected.' }
            "Managed state: $active; verified backups: $($backup.ValidCount); invalid backups: $($backup.InvalidCount); latest valid: $($backup.Latest)"
        }
        { $_ -in 'Install','Enable' } {
            if ($Profile -eq 'Vanilla') { Remove-Managed $Manifest $SourceRoot $Target $StateRoot -WhatIf:$WhatIf }
            else { Install-Managed $Manifest $SourceRoot $Target $StateRoot -WhatIf:$WhatIf }
        }
        { $_ -in 'Disable','Uninstall' } { Remove-Managed $Manifest $SourceRoot $Target $StateRoot -WhatIf:$WhatIf }
        'Backup' { Backup-Managed $Manifest $SourceRoot $Target $StateRoot -WhatIf:$WhatIf }
        'Restore' {
            if (!$BackupPath) {
                $available=Get-ManagedBackupStatus $Manifest $Target $StateRoot
                if (!$available.ValidCount) { throw 'No verified backups are available.' }
                for($i=0;$i -lt $available.ValidCount;$i++){ Write-Host ("{0}. {1}" -f ($i+1),$available.ValidPaths[$i]) }
                if (!$BackupChoice) { $answer=Read-Host 'Select a verified backup by number'; if (![int]::TryParse($answer,[ref]$BackupChoice)) { throw 'Invalid backup selection.' } }
                if ($BackupChoice -lt 1 -or $BackupChoice -gt $available.ValidCount) { throw 'Invalid backup selection.' }
                $BackupPath=$available.ValidPaths[$BackupChoice-1]
            }
            Restore-Managed $Manifest $SourceRoot $Target $StateRoot -BackupPath $BackupPath -Replace:$Replace -WhatIf:$WhatIf -Interactive:$Interactive
        }
        'Recover' { if ($WhatIf) { 'Would inspect and recover the transaction.' } else { Recover-Managed $Manifest $SourceRoot $Target $StateRoot } }
        default { throw "Unsupported managed action: $Action" }
    }
}
function Invoke-ActualGameAction([string]$Action,[string]$Profile='Rampage',[string]$BackupPath,[int]$BackupChoice=0,[switch]$Replace,[switch]$AuthorizeDeployment,[switch]$WhatIf,[switch]$Interactive) {
    if ($Action -notin @('Status','Verify','Install','Enable','Disable','Backup','Restore','BackupGameSaves','Recover','Uninstall') -or $Profile -notin @('Vanilla','Rampage')) { throw 'BLOCKED: unsupported action or profile.' }
    $root=[IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot)).TrimEnd('\')
    if ($root -ine $script:ActualRoot) {
        if ($Action -eq 'BackupGameSaves') { throw 'BLOCKED: GTA V Enhanced save location has not been verified on this machine.' }
        throw 'BLOCKED: actual operations require the exact operational manager location.'
    }
    Assert-NoLinks $root
    $state=Join-Path $root 'State'; Assert-NoLinks $state
    if ($Action -eq 'BackupGameSaves') { return (Backup-ActualSaves $state -WhatIf:$WhatIf) }
    $policyPath=Join-Path $root 'Manifests\DeploymentApproval.json'; Assert-NoLinks $policyPath
    if (!(Test-Path -LiteralPath $policyPath -PathType Leaf)) { throw 'BLOCKED: deployment review record missing.' }
    $policy=Get-Content -LiteralPath $policyPath -Raw | ConvertFrom-Json
    $promptForAuthorization=$Interactive -and !$AuthorizeDeployment -and $Action -notin @('Status','Verify')
    $policyAction=if ($promptForAuthorization) { 'Verify' } else { $Action }
    Assert-ReviewedDeploymentPolicy $policy $policyAction ([bool]$AuthorizeDeployment)
    $inventoryPath=Join-Path $root 'Manifests\Components.json'; $profilePath=Join-Path $root 'Profiles\Rampage.json'
    Assert-NoLinks $inventoryPath; Assert-NoLinks $profilePath
    if ((Get-Hash $inventoryPath) -ne $policy.inventorySha256 -or (Get-Hash $profilePath) -ne $policy.profileSha256) { throw 'BLOCKED: inventory or profile is not the reviewed revision.' }
    $manifest=Convert-InventoryProfile (Get-Content -LiteralPath $inventoryPath -Raw | ConvertFrom-Json) (Get-Content -LiteralPath $profilePath -Raw | ConvertFrom-Json)
    foreach($f in $manifest.files) {
        if (!$f.source.StartsWith('Components\',[StringComparison]::OrdinalIgnoreCase)) { throw 'BLOCKED: source outside component inventory.' }
        $f.source=$f.source.Substring('Components\'.Length)
        $allowedRoot=@('dinput8.dll','ScriptHookV.dll','xinput1_4.dll','Rampage.asi','DirectStorageFix.asi')
        $allowedPlugin=@('RampageFiles\Plugins\fmod.dll','RampageFiles\Plugins\fmodstudio.dll')
        $isData=$f.destination -match '^RampageFiles\\(Hotkeys\.json|Settings\.json|Favourite Vehicles\\VehicleData\.json|IPLS\\ExampleSet\.xml|Language\\Example\.xml|Lists\\(AddonVehicles\.txt|ClothingDb\.xml|ClothingPropsDb\.xml|IPLList\.xml|ObjectList\.txt|PedAnimList\.txt|Scenarios\.txt)|Textures\\(Animated|Textures)\.ytd)$'
        if ($f.destination -notin $allowedRoot -and $f.destination -notin $allowedPlugin -and !$isData) { throw "BLOCKED: destination outside reviewed mod scope: $($f.destination)" }
        if ($f.mutable -and (!$isData -or [IO.Path]::GetExtension($f.destination) -notin @('.json','.xml','.ini','.txt'))) { throw 'BLOCKED: non-data component cannot be mutable.' }
    }
    $allowedDirs=@('RampageFiles\Logs','RampageFiles\Map Mods\AutoLoad','RampageFiles\Saved Loadouts','RampageFiles\Saved Outfits','RampageFiles\Saved Teleports','RampageFiles\Saved Vehicles','RampageFiles\Sounds','RampageFiles\Spooner\INI','RampageFiles\Spooner\JSON','RampageFiles\Spooner\XML')
    foreach($dir in @(Get-ManifestDirectories $manifest)) { if ($dir -notin $allowedDirs) { throw "BLOCKED: unexpected directory: $dir" } }
    $context=@{Source=(Join-Path $root 'Components');Target=$script:ActualTarget;State=$state;Backups=(Join-Path $root 'Backups\Managed');Policy=$policy;PolicyPath=$policyPath;PolicyHash=(Get-Hash $policyPath);InventoryPath=$inventoryPath;ProfilePath=$profilePath;Manifest=$manifest;Action=$Action;Profile=$Profile}
    Assert-ActualSafety $context
    $script:ActualContext=$context
    try {
        if ($promptForAuthorization -and !$WhatIf) {
            if ($Action -in @('Install','Enable') -and $Profile -ne 'Vanilla') {
                Invoke-ManagedRoute $manifest $context.Source $context.Target $context.State $Action $Profile -WhatIf | ForEach-Object { Write-Host $_ }
            }
            if ((Read-Host "Type $($Action.ToUpperInvariant()) to authorize $Action for $($context.Target)") -cne $Action.ToUpperInvariant()) {
                throw "$Action cancelled. No changes made."
            }
            $AuthorizeDeployment=$true
            Assert-ReviewedDeploymentPolicy $policy $Action ([bool]$AuthorizeDeployment)
        }
        Invoke-ManagedRoute $manifest $context.Source $context.Target $context.State $Action $Profile -BackupPath $BackupPath -BackupChoice $BackupChoice -Replace:$Replace -WhatIf:$WhatIf -Interactive:$Interactive
    } finally { $script:ActualContext=$null }
}

Export-ModuleMember -Function Assert-NoLinks,Resolve-ManagedPath,Convert-InventoryProfile,Test-ComponentManifest,Test-Deployment,Install-Managed,Remove-Managed,Backup-Managed,Get-ManagedBackupStatus,Restore-Managed,Backup-FixtureSaves,Recover-Managed,Invoke-WithLock,Invoke-ManagedRoute,Invoke-ActualGameAction
