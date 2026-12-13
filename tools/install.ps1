[CmdletBinding()]
param([Parameter(Mandatory=$true)][string]$GameDir)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath $GameDir).Path
if (-not (Test-Path -LiteralPath (Join-Path $root 'isaac-ng.exe') -PathType Leaf)) {
    throw 'Select the folder containing isaac-ng.exe.'
}
$source = Join-Path (Split-Path -Parent $PSScriptRoot) 'isaac_speedrun_ai'
$dest = Join-Path $root 'mods\isaac_speedrun_ai'
if (Test-Path -LiteralPath $dest) {
    $meta = Join-Path $dest 'metadata.xml'
    if (-not (Test-Path -LiteralPath $meta) -or
        ([xml](Get-Content -LiteralPath $meta -Raw)).metadata.name -ne 'Isaac Speedrun AI') {
        throw "Unrecognized mod folder. No files copied to $dest."
    }
}
$null = New-Item -ItemType Directory -Path (Join-Path $dest 'speedrun_ai') -Force
$files = Get-ChildItem -LiteralPath $source -Recurse -File | Where-Object { $_.Extension -in '.xml','.lua' }
foreach ($item in $files) {
    $relative = $item.FullName.Substring($source.Length + 1)
    $target = Join-Path $dest $relative
    Copy-Item -LiteralPath $item.FullName -Destination $target -Force
    if ((Get-FileHash -LiteralPath $target).Hash -ne (Get-FileHash -LiteralPath $item.FullName).Hash) {
        throw "Verification failed for $relative"
    }
}
Write-Output "Verified $($files.Count) files in $dest."
