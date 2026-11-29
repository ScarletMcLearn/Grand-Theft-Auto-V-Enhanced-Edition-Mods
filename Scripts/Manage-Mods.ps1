[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='Medium')]
param(
    [ValidateSet('Status','Verify','Install','Enable','Disable','Backup','Restore','BackupGameSaves','Recover','Uninstall','Test','Help')]
    [string]$Action='Status',
    [ValidateSet('Rampage','Vanilla')][string]$Profile='Rampage',
    [string]$FixtureRoot,
    [string]$BackupPath,
    [int]$BackupChoice=0,
    [switch]$Replace,
    [switch]$AuthorizeDeployment
)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $PSScriptRoot 'ModManager.psm1') -Force -DisableNameChecking
function Verify-Staged {
    foreach($relative in @('Components\ScriptHookV\3725.0_1013.20','Components\Rampage\1.4E','Components\DirectStorageFix\1.2')) {
        $base=[IO.Path]::GetFullPath((Join-Path $root $relative)).TrimEnd('\')+'\'
        $index=Join-Path $base 'SHA256.json'; Assert-NoLinks $index
        if (!(Test-Path -LiteralPath $index -PathType Leaf)) { throw "Missing integrity manifest: $index" }
        $entries=@(Get-Content -LiteralPath $index -Raw | ConvertFrom-Json)
        if (!$entries.Count) { throw "Empty integrity manifest: $index" }
        $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach($entry in $entries) {
            $p=[IO.Path]::GetFullPath([string]$entry.Path)
            if (!$p.StartsWith($base,[StringComparison]::OrdinalIgnoreCase) -or $entry.Hash -notmatch '^[a-fA-F0-9]{64}$' -or !$seen.Add($p)) { throw "Unsafe or duplicate integrity entry: $p" }
            Assert-NoLinks $p
            if (!(Test-Path -LiteralPath $p -PathType Leaf) -or (Get-FileHash -LiteralPath $p).Hash -ne $entry.Hash) { throw "Missing or changed component: $p" }
        }
        foreach($file in Get-ChildItem -LiteralPath $base -File -Recurse -Force) { Assert-NoLinks $file.FullName; if ($file.FullName -ne $index -and !$seen.Contains($file.FullName)) { throw "Unexpected component file: $($file.FullName)" } }
        "Staged integrity: $relative ($($entries.Count) files match local manifest)"
    }
    'Local hashes establish consistency, not authenticity.'
}
function Get-GamePreflight([string]$game='G:\Games\Grand Theft Auto V Enhanced') {
    $exe=Join-Path $game 'GTA5_Enhanced.exe'; Assert-NoLinks $exe
    if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) { throw "Game executable missing: $exe" }
    $item=Get-Item -LiteralPath $exe
    $version=$item.VersionInfo.FileVersion
    $signature=(Get-AuthenticodeSignature -LiteralPath $exe).Status
    $inventoryPath=Join-Path $root 'Manifests\Components.json'; Assert-NoLinks $inventoryPath
    $profilePath=Join-Path $root 'Profiles\Rampage.json'; Assert-NoLinks $profilePath
    $inventory=Get-Content -LiteralPath $inventoryPath -Raw | ConvertFrom-Json
    $profile=Get-Content -LiteralPath $profilePath -Raw | ConvertFrom-Json
    $manifest=Convert-InventoryProfile $inventory $profile
    $conflicts=[Collections.Generic.List[string]]::new()
    foreach($file in $manifest.files) { $p=Resolve-ManagedPath $game $file.destination; if (Test-Path -LiteralPath $p) { $conflicts.Add($p) } }
    $rampage=Join-Path $game 'RampageFiles'
    if (Test-Path -LiteralPath $rampage) { $conflicts.Add($rampage) }
    $candidates=@(Get-ChildItem -LiteralPath $game -File -Force | Where-Object { $_.Name -match '(?i)\.asi$|^scripthook|^(dsound|version|dinput8|xinput1_4)\.dll$' } | Select-Object -ExpandProperty Name)
    $running=@(Get-Process -ErrorAction Stop | Where-Object { $_.ProcessName -match '(?i)^(GTA5|PlayGTAV|Rockstar|SocialClub)' } | Select-Object -ExpandProperty ProcessName)
    "Game version: $version; executable signature: $signature; version match: $($version -eq '1.0.1013.20')."
    "Destination conflicts: $($conflicts.Count)."
    foreach($p in $conflicts) { "Conflict: $p" }
    "Existing proxy/loader/plugin candidates: $(if($candidates.Count){$candidates -join ', '}else{'none detected'}) (identity not established)."
    "Game/launcher process snapshot: $(if($running.Count){$running -join ', '}else{'none detected'})."
    'Deployment authorization: BLOCKED. Rampage runtime compatibility: UNVERIFIED.'
    if ($version -ne '1.0.1013.20' -or $signature -ne 'Valid' -or $conflicts.Count) { throw 'Game preflight found a version, signature or destination conflict.' }
}
if ($Action -eq 'Help') { 'Actions: Status Verify Install Enable Disable Backup Restore BackupGameSaves Recover Uninstall Test Help. Use -FixtureRoot only for isolated test data. Real-game deployment is blocked; real save location is unverified.'; return }
if ($Action -eq 'Test') { if ($PSCmdlet.ShouldProcess('isolated fixtures','Run shared-engine, integrated, launcher, interruption, synchronization and preflight tests')) { & (Join-Path $PSScriptRoot 'Test-SharedEngine.ps1'); & (Join-Path $PSScriptRoot 'Test-Mods.ps1'); & (Join-Path $PSScriptRoot 'Test-Launchers.ps1'); & (Join-Path $PSScriptRoot 'Test-Interruption.ps1'); & (Join-Path $PSScriptRoot 'Test-Sync.ps1'); & (Join-Path $PSScriptRoot 'Test-Preflight.ps1'); & (Join-Path $PSScriptRoot 'Test-ManagedRoute.ps1') }; return }
if (!$FixtureRoot) {
    $approval=Join-Path $root 'Manifests\DeploymentApproval.json'; Assert-NoLinks $approval
    $reviewed=$false
    if (Test-Path -LiteralPath $approval -PathType Leaf) { $record=Get-Content -LiteralPath $approval -Raw | ConvertFrom-Json; $reviewed=($record.approved -is [bool] -and $record.approved) }
    if ($Action -in @('Status','Verify') -and $reviewed) {
        Verify-Staged
        Invoke-ActualGameAction -Action $Action -Profile $Profile
        return
    }
    if ($Action -eq 'Status') {
        "Selected profile: $Profile"; 'Active profile: not established for actual game; deployment is BLOCKED.'
        $index=Join-Path $root 'Manifests\Components.json'; Assert-NoLinks $index
        if (Test-Path -LiteralPath $index -PathType Leaf) { $inventory=Get-Content -LiteralPath $index -Raw | ConvertFrom-Json; foreach($c in $inventory.components) { "Component: $($c.name) $($c.version)" } }
        try { Verify-Staged } catch { throw "Staged component integrity: FAILED or unavailable: $($_.Exception.Message)" }
        Get-GamePreflight
        "Backup directory present: $(Test-Path -LiteralPath (Join-Path $root 'Backups') -PathType Container) (contents not validated)."
        'Actual transaction status: not established; legacy simulation and backups preserved.'
        'Runtime compatibility: UNVERIFIED. Disabled managed mods do not establish a clean game.'; return
    }
    if ($Action -eq 'Verify') { Verify-Staged; Get-GamePreflight; return }
    Invoke-ActualGameAction -Action $Action -Profile $Profile -BackupPath $BackupPath -BackupChoice $BackupChoice -Replace:$Replace -AuthorizeDeployment:$AuthorizeDeployment -WhatIf:$WhatIfPreference
    return
}
$fixture=[IO.Path]::GetFullPath($FixtureRoot)
$allowed=[IO.Path]::GetFullPath((Join-Path $root 'Engine Tests')).TrimEnd('\')+'\'
if (!$fixture.StartsWith($allowed,[StringComparison]::OrdinalIgnoreCase)) { throw 'Security gate: fixture must be inside Engine Tests.' }
Assert-NoLinks $fixture
$source=Join-Path $fixture 'Source'; $target=Join-Path $fixture 'Game'; $state=Join-Path $fixture 'State'
foreach($p in @($source,$target,$state)) { Assert-NoLinks $p }
$versionFile=Join-Path $target 'game-version.txt'; Assert-NoLinks $versionFile
if (!(Test-Path -LiteralPath $versionFile -PathType Leaf) -or (Get-Content -LiteralPath $versionFile -Raw).Trim() -ne '1.0.1013.20') { throw 'Unsupported or missing simulated game version.' }
$inventoryPath=Join-Path $fixture 'Components.json'; $rampagePath=Join-Path $fixture 'Rampage.json'; $vanillaPath=Join-Path $fixture 'Vanilla.json'
foreach($p in @($inventoryPath,$rampagePath,$vanillaPath)) { Assert-NoLinks $p; if (!(Test-Path -LiteralPath $p -PathType Leaf)) { throw "Missing fixture manifest or profile: $p" } }
$inventory=Get-Content -LiteralPath $inventoryPath -Raw | ConvertFrom-Json
$rampage=Get-Content -LiteralPath $rampagePath -Raw | ConvertFrom-Json
$vanilla=Get-Content -LiteralPath $vanillaPath -Raw | ConvertFrom-Json
$manifest=Convert-InventoryProfile $inventory $rampage
$empty=Convert-InventoryProfile $inventory $vanilla
if (@($empty.files).Count -ne 0 -or @($manifest.files).Count -eq 0) { throw 'Invalid fixture profiles.' }
switch ($Action) {
    'Status' {
        $null=Test-ComponentManifest $manifest $source
        $active=Test-Deployment $manifest $target $state
        "Selected profile: $Profile"; "Active profile: $(if($active -eq 'enabled') {'Rampage'} else {'Vanilla'})"; "State: $active"
        foreach($component in $inventory.components) { "Component: $($component.name) $($component.version)" }
        $backupStatus=Get-ManagedBackupStatus $manifest $target $state
        'Component integrity: fixture hashes match'; "Verified backups: $($backupStatus.ValidCount); incomplete or invalid: $($backupStatus.InvalidCount); latest valid: $($backupStatus.Latest)"; 'Interrupted transaction: none detected.'
        'Actual deployment: BLOCKED; runtime compatibility: UNVERIFIED. Disabled managed mods do not establish a clean game.'
    }
    'Verify' { $null=Test-ComponentManifest $manifest $source; $active=Test-Deployment $manifest $target $state; $backupStatus=Get-ManagedBackupStatus $manifest $target $state; if ($backupStatus.InvalidCount) { throw "Incomplete or invalid backups detected: $($backupStatus.InvalidCount)" }; "Fixture state: $active; verified backups: $($backupStatus.ValidCount)" }
    { $_ -in 'Install','Enable' } {
        if ($Profile -eq 'Vanilla') { if ($PSCmdlet.ShouldProcess($target,'Switch isolated profile to Vanilla')) { Remove-Managed $manifest $source $target $state } }
        elseif ($PSCmdlet.ShouldProcess($target,'Enable isolated Rampage profile')) { Install-Managed $manifest $source $target $state }
    }
    { $_ -in 'Disable','Uninstall' } { if ($PSCmdlet.ShouldProcess($target,'Disable isolated managed components')) { Remove-Managed $manifest $source $target $state } }
    'Backup' { if ($PSCmdlet.ShouldProcess($target,'Back up isolated managed components')) { Backup-Managed $manifest $source $target $state } }
    'Restore' {
        if (-not $BackupPath) {
            $available=Get-ManagedBackupStatus $manifest $target $state
            if (-not $available.ValidCount) { throw 'No verified backups are available.' }
            for($i=0;$i -lt $available.ValidCount;$i++){ Write-Host ("{0}. {1}" -f ($i+1),$available.ValidPaths[$i]) }
            if (-not $BackupChoice) { $answer=Read-Host 'Select a verified backup by number'; if (-not [int]::TryParse($answer,[ref]$BackupChoice)) { throw 'Invalid backup selection.' } }
            if ($BackupChoice -lt 1 -or $BackupChoice -gt $available.ValidCount) { throw 'Invalid backup selection.' }
            $BackupPath=$available.ValidPaths[$BackupChoice-1]
        }
        if ($PSCmdlet.ShouldProcess($target,'Restore isolated configuration data')) { Restore-Managed $manifest $source $target $state -BackupPath $BackupPath -Replace:$Replace }
    }
    'BackupGameSaves' { if ($PSCmdlet.ShouldProcess((Join-Path $fixture 'Save Fixtures'),'Back up isolated fixture saves')) { Backup-FixtureSaves (Join-Path $fixture 'Save Fixtures') $state } }
    'Recover' { if ($PSCmdlet.ShouldProcess($target,'Recover isolated transaction')) { Recover-Managed $manifest $source $target $state } }
    default { throw "Unsupported action: $Action" }
}
