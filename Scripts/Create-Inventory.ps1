$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$definitions=@(
    @{name='Script Hook V';version='3725.0 / 1013.20';dir='Components\ScriptHookV\3725.0_1013.20';base='bin';files=@('ScriptHookV.dll','dinput8.dll','xinput1_4.dll');dependencies=@();compatibility='Declared matching game build; runtime unverified.'},
    @{name='Rampage';version='1.4E';dir='Components\Rampage\1.4E';base='Rampage_Enhanced_1.0.1013.17';files=@('Rampage.asi','RampageFiles\*');dependencies=@('Script Hook V');compatibility='Developer targets 1.0.1013.17; 1.0.1013.20 unverified.'},
    @{name='DirectStorageFix';version='1.2';dir='Components\DirectStorageFix\1.2';base='';files=@('DirectStorageFix.asi');dependencies=@('Script Hook V');compatibility='Documentation says game builds 1013 and newer; runtime unverified.'}
)
$components=foreach($d in $definitions) {
    $base=Join-Path (Join-Path $root $d.dir) $d.base
    $all=Get-Content -LiteralPath (Join-Path (Join-Path $root $d.dir) 'SHA256.json') -Raw | ConvertFrom-Json
    $files=foreach($entry in $all) {
        if (-not $entry.Path.StartsWith($base.TrimEnd('\')+'\',[StringComparison]::OrdinalIgnoreCase)) { continue }
        $relative=$entry.Path.Substring($base.TrimEnd('\').Length+1)
        if ($relative -in $d.files -or ($d.name -eq 'Rampage' -and $relative.StartsWith('RampageFiles\',[StringComparison]::OrdinalIgnoreCase))) {
            [ordered]@{source=([IO.Path]::GetRelativePath($root,$entry.Path));destination=$relative;sha256=$entry.Hash;mutable=($relative -in @('RampageFiles\Settings.json','RampageFiles\Hotkeys.json'))}
        }
    }
    [ordered]@{name=$d.name;version=$d.version;dependencies=$d.dependencies;compatibility=$d.compatibility;deployment='physical copy planned; links and runtime unverified';files=@($files)}
}
@{schema=1;notice='Inventory derived from local manifests; authenticity not independently established. Not a deployment authorization.';components=@($components)} | ConvertTo-Json -Depth 12
