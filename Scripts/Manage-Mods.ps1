[CmdletBinding(SupportsShouldProcess=$true, ConfirmImpact='Medium')]
param(
    [ValidateSet('Status','Install','Enable','Disable','Verify','Backup','Restore','Uninstall','Test','Help')]
    [string]$Action = 'Status',
    [string]$BackupPath,
    [switch]$Simulation
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$game = 'G:\Games\Grand Theft Auto V Enhanced'
$sim = Join-Path $root 'Simulation'
$target = Join-Path $sim 'Game With Spaces'
$source = Join-Path $sim 'Placeholder Components'
$ledger = Join-Path $sim 'deployment.json'
$savedConfig = Join-Path $sim 'Saved Configuration\Settings.json'
$version = '1.0.1013.20'
$names = @('dinput8.dll','xinput1_4.dll','ScriptHookV.dll','Rampage.asi','DirectStorageFix.asi','RampageFiles\Settings.json')

function Hash([string]$p) { (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash }
function Verify-Staged {
    $dirs = @('Components\ScriptHookV\3725.0_1013.20','Components\Rampage\1.4E','Components\DirectStorageFix\1.2')
    foreach ($dir in $dirs) {
        $base = [IO.Path]::GetFullPath((Join-Path $root $dir)).TrimEnd('\') + '\'
        $list = Join-Path $base 'SHA256.json'; Assert-NoReparse $list
        if (-not (Test-Path -LiteralPath $list)) { throw "Missing integrity manifest: $list" }
        $entries = @(Get-Content -LiteralPath $list -Raw | ConvertFrom-Json)
        if (-not $entries.Count) { throw "Empty integrity manifest: $list" }
        $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($entry in $entries) {
            $p = [IO.Path]::GetFullPath([string]$entry.Path)
            if (-not $p.StartsWith($base,[StringComparison]::OrdinalIgnoreCase) -or $entry.Hash -notmatch '^[0-9A-Fa-f]{64}$') { throw "Unsafe integrity manifest entry: $p" }
            if (-not $seen.Add($p)) { throw "Duplicate integrity manifest entry: $p" }
            Assert-NoReparse $p
            if (-not (Test-Path -LiteralPath $p -PathType Leaf) -or (Hash $p) -ne $entry.Hash) { throw "Missing or changed component: $p" }
        }
        foreach ($file in Get-ChildItem -LiteralPath $base -File -Recurse -Force) {
            Assert-NoReparse $file.FullName
            if ($file.FullName -ne $list -and -not $seen.Contains($file.FullName)) { throw "Unexpected component file: $($file.FullName)" }
        }
        Write-Output "Staged integrity: $dir ($($entries.Count) files match local manifest)"
    }
}
function Assert-NoReparse([string]$path) {
    $p = [IO.Path]::GetFullPath($path)
    while ($p) {
        $item = Get-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue
        if ($null -ne $item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw "Reparse point refused: $p" }
        $parent = Split-Path -Parent $p
        if (-not $parent -or $parent -eq $p) { break }
        $p = $parent
    }
}
function Assert-Simulation {
    if (-not $Simulation) { throw 'BLOCKED: actual game deployment is disabled pending security review. Use -Simulation only for isolated tests.' }
    $base = [IO.Path]::GetFullPath($sim).TrimEnd('\') + '\'
    $resolved = [IO.Path]::GetFullPath($target)
    if (-not $resolved.StartsWith($base,[StringComparison]::OrdinalIgnoreCase)) { throw 'Simulation path escaped its root.' }
    foreach ($p in @($root,$sim,$target,$source,$ledger,$savedConfig,(Join-Path $sim 'Backups'))) { Assert-NoReparse $p }
}
function Assert-SafePath([string]$path) {
    $base = [IO.Path]::GetFullPath($target).TrimEnd('\') + '\'
    $full = [IO.Path]::GetFullPath($path)
    if (-not $full.StartsWith($base,[StringComparison]::OrdinalIgnoreCase)) { throw "Unsafe path: $path" }
    $part = $target
    foreach ($piece in $full.Substring($base.Length).Split('\')) {
        $part = Join-Path $part $piece
        if (Test-Path -LiteralPath $part) { if ((Get-Item -LiteralPath $part -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Reparse point refused: $part" } }
        elseif (Get-Item -LiteralPath $part -Force -ErrorAction SilentlyContinue) { throw "Broken link refused: $part" }
    }
}
function Read-Ledger {
    if (-not (Test-Path -LiteralPath $ledger)) { return $null }
    Get-Content -LiteralPath $ledger -Raw | ConvertFrom-Json
}
function Assert-Version {
    $p = Join-Path $target 'game-version.txt'
    if (-not (Test-Path -LiteralPath $p) -or (Get-Content -LiteralPath $p -Raw).Trim() -ne $version) { throw 'Unsupported or missing simulated game version.' }
}
function Assert-Sources {
    $manifestPath = Join-Path $sim 'placeholder-manifest.json'
    if (-not (Test-Path -LiteralPath $manifestPath)) { throw 'Placeholder manifest missing.' }
    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
    foreach ($name in $names) {
        $entry = @($manifest.files | Where-Object { $_.name -eq $name })
        $file = Join-Path $source $name
        Assert-NoReparse $file
        if ($entry.Count -ne 1 -or -not (Test-Path -LiteralPath $file) -or (Hash $file) -ne $entry[0].hash) { throw "Missing or modified dependency: $name" }
    }
}
function Verify-Deployment {
    $state = Read-Ledger
    if (-not $state) { Write-Output 'Simulation: disabled'; return }
    foreach ($entry in $state.files) {
        $p = Join-Path $target $entry.name
        Assert-SafePath $p
        if (-not (Test-Path -LiteralPath $p)) { throw "Missing managed file: $p" }
        if ($entry.name -ne 'RampageFiles\Settings.json' -and (Hash $p) -ne $entry.hash) { throw "Changed managed file: $p" }
    }
    Write-Output 'Simulation: enabled; managed hashes valid.'
}
function Deploy {
    Assert-Simulation; Assert-Version; Assert-Sources
    if (Read-Ledger) { Verify-Deployment; return }
    $entries = @()
    foreach ($name in $names) {
        $dst = Join-Path $target $name; Assert-SafePath $dst
        if (Test-Path -LiteralPath $dst) { throw "Unmanaged collision: $dst" }
        $src = Join-Path $source $name
        if ($name -eq 'RampageFiles\Settings.json' -and (Test-Path -LiteralPath $savedConfig)) { $src = $savedConfig }
        $entries += [pscustomobject]@{name=$name;hash=(Hash $src)}
    }
    if (-not $PSCmdlet.ShouldProcess($target,'Deploy simulation placeholders')) { return }
    $created = [Collections.Generic.List[string]]::new()
    try {
        foreach ($entry in $entries) {
            $dst = Join-Path $target $entry.name
            New-Item -ItemType Directory -Path (Split-Path -Parent $dst) -Force | Out-Null
            $src = Join-Path $source $entry.name
            if ($entry.name -eq 'RampageFiles\Settings.json' -and (Test-Path -LiteralPath $savedConfig)) { $src = $savedConfig }
            Copy-Item -LiteralPath $src -Destination $dst
            $created.Add($dst)
            if ((Hash $dst) -ne $entry.hash) { throw "Copy verification failed: $dst" }
        }
        @{schema=1;profile='Rampage Story Mode simulation';files=$entries} | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $ledger -Encoding UTF8
    } catch {
        foreach ($p in $created) { if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force } }
        throw
    }
    Verify-Deployment
}
function Remove-Deployment {
    Assert-Simulation
    $state = Read-Ledger
    if (-not $state) { Write-Output 'Simulation already disabled.'; return }
    # Validate the entire ledger and all files before deleting anything.
    if (@($state.files).Count -ne $names.Count) { throw 'Invalid deployment ledger.' }
    foreach ($name in $names) { if (@($state.files | Where-Object { $_.name -eq $name }).Count -ne 1) { throw 'Invalid deployment ledger entries.' } }
    Verify-Deployment
    if (-not $PSCmdlet.ShouldProcess($target,'Remove verified simulation placeholders')) { return }
    New-Item -ItemType Directory -Path (Split-Path -Parent $savedConfig) -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $target 'RampageFiles\Settings.json') -Destination $savedConfig -Force
    foreach ($entry in $state.files) { $p = Join-Path $target $entry.name; Assert-SafePath $p; Remove-Item -LiteralPath $p -Force }
    Remove-Item -LiteralPath $ledger -Force
    Write-Output 'Simulation disabled.'
}
switch ($Action) {
    'Help' { Write-Output 'Actions: Status Install Enable Disable Verify Backup Restore Uninstall Test Help. Mutation requires -Simulation; real deployment is blocked.' }
    'Status' { Write-Output "Actual game: $game`nActual deployment: BLOCKED (security review); runtime compatibility: UNVERIFIED."; if ($Simulation) { Assert-Simulation; Verify-Deployment } }
    'Verify' { if ($Simulation) { Assert-Simulation; Assert-Version; Assert-Sources; Verify-Deployment } else { Verify-Staged; Write-Output 'Actual deployment BLOCKED; runtime compatibility UNVERIFIED. Local manifests do not establish authenticity.' } }
    { $_ -in 'Install','Enable' } { Deploy }
    { $_ -in 'Disable','Uninstall' } { Remove-Deployment }
    'Backup' {
        Assert-Simulation
        $config = Join-Path $target 'RampageFiles\Settings.json'; Assert-SafePath $config
        if (-not (Test-Path -LiteralPath $config)) { throw 'Simulation configuration missing.' }
        $dest = Join-Path (Join-Path $sim 'Backups') ([guid]::NewGuid().ToString())
        if ($PSCmdlet.ShouldProcess($dest,'Back up simulation configuration')) { New-Item -ItemType Directory -Path $dest -Force | Out-Null; Copy-Item -LiteralPath $config -Destination (Join-Path $dest 'Settings.json'); Write-Output $dest }
    }
    'Restore' {
        Assert-Simulation
        if (-not $BackupPath) { throw 'Supply -BackupPath; existing configuration is never overwritten.' }
        $base = [IO.Path]::GetFullPath((Join-Path $sim 'Backups')).TrimEnd('\') + '\'
        $full = [IO.Path]::GetFullPath($BackupPath)
        if (-not $full.StartsWith($base,[StringComparison]::OrdinalIgnoreCase)) { throw 'Backup must be inside simulation backup directory.' }
        $src = Join-Path $full 'Settings.json'; Assert-NoReparse $src; Assert-NoReparse $savedConfig
        if (Read-Ledger) { throw 'Restore refused: disable simulation first.' }
        $dst = $savedConfig
        if (-not (Test-Path -LiteralPath $src)) { throw 'Backup missing.' }
        if (Test-Path -LiteralPath $dst) { throw 'Restore refused: configuration exists.' }
        if ($PSCmdlet.ShouldProcess($dst,"Restore from $src")) { New-Item -ItemType Directory -Path (Split-Path -Parent $dst) -Force | Out-Null; Copy-Item -LiteralPath $src -Destination $dst }
    }
    'Test' { if ($PSCmdlet.ShouldProcess((Join-Path $root 'Test Runs'),'Run isolated test suite')) { & (Join-Path $PSScriptRoot 'Test-Mods.ps1') } }
}
