param([Parameter(Mandatory)][string]$Fixture,[ValidateSet('Install','Remove','Restore','Recover','Backup')][string]$Operation='Install',[string]$BackupPath)
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'ModManager.psm1') -Force -DisableNameChecking
$manifest=Get-Content -LiteralPath (Join-Path $Fixture 'manifest.json') -Raw | ConvertFrom-Json
$source=Join-Path $Fixture 'Source'; $target=Join-Path $Fixture 'Game'; $state=Join-Path $Fixture 'State'
switch($Operation) {
    'Install' { Install-Managed $manifest $source $target $state }
    'Remove' { Remove-Managed $manifest $source $target $state }
    'Restore' { Restore-Managed $manifest $source $target $state -BackupPath $BackupPath -Replace }
    'Recover' { Recover-Managed $manifest $source $target $state }
    'Backup' { Backup-Managed $manifest $source $target $state }
}
