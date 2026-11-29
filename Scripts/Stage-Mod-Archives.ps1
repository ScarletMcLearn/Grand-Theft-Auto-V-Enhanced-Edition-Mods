$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$root = 'G:\Games\GTA V Enhanced Mods'
$sources = @(
    @{ Name='Rampage-90-1-4-1765742825.zip'; Component='Rampage\1.4E'; Hash='779B3BDAA4793DB7587237739326C512D59B8755103413DB88F81FB5A68A6D80' },
    @{ Name='ScriptHookV_3725.0_1013.20.zip'; Component='ScriptHookV\3725.0_1013.20'; Hash='7566330E2E5F9B963F771F35C0447033166B70C5324DD64E87F744F51E8A6BAD' },
    @{ Name='58cd7d-DirectStorageFix.zip'; Component='DirectStorageFix\1.2'; Hash='24F6120B816C983F5FF05850809617F821878E0BA31CA3EEE65D0DC606160D4B' }
)
foreach ($source in $sources) {
    $inputFile = Join-Path 'F:\Downloads' $source.Name
    if ((Get-FileHash -LiteralPath $inputFile -Algorithm SHA256).Hash -ne $source.Hash) { throw "Archive hash mismatch: $inputFile" }
    $archive = Join-Path (Join-Path $root 'Archives') $source.Name
    if (Test-Path -LiteralPath $archive) { if ((Get-FileHash -LiteralPath $archive).Hash -ne $source.Hash) { throw "Archive collision: $archive" } } else { Copy-Item -LiteralPath $inputFile -Destination $archive }
    $destination = Join-Path (Join-Path $root 'Components') $source.Component
    if (Test-Path -LiteralPath $destination) { throw "Component destination exists: $destination" }
    $zip = [IO.Compression.ZipFile]::OpenRead($archive)
    try {
        $base = [IO.Path]::GetFullPath($destination).TrimEnd('\') + '\'
        $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($entry in $zip.Entries) {
            $name = $entry.FullName.Replace('/', '\')
            if ($name.StartsWith('\') -or $name -match '(^|\\)\.\.(\\|$)' -or $name -match ':' -or (($entry.ExternalAttributes -shr 16) -band 0xF000) -eq 0xA000) { throw "Unsafe ZIP entry: $name" }
            $target = [IO.Path]::GetFullPath((Join-Path $destination $name))
            if (-not $target.StartsWith($base,[StringComparison]::OrdinalIgnoreCase) -or -not $seen.Add($target.TrimEnd('\'))) { throw "Unsafe or duplicate ZIP entry: $name" }
        }
        New-Item -ItemType Directory -Path $destination -Force | Out-Null
        foreach ($entry in $zip.Entries) {
            $target = Join-Path $destination ($entry.FullName.Replace('/', '\'))
            if ($entry.FullName.EndsWith('/')) { New-Item -ItemType Directory -Path $target -Force | Out-Null; continue }
            New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force | Out-Null
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry,$target,$false)
        }
    } finally { $zip.Dispose() }
    Get-ChildItem -LiteralPath $destination -File -Recurse | Get-FileHash -Algorithm SHA256 | Select-Object Path,Algorithm,Hash | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $destination 'SHA256.json') -Encoding utf8
    Write-Output "Staged $($source.Name)"
}
