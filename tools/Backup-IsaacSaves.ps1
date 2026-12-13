[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$SteamDir,
    [string]$Destination = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Isaac-Backups')
)
$ErrorActionPreference = 'Stop'
if (Get-Process -Name 'isaac-ng' -ErrorAction SilentlyContinue) {
    throw 'Close Isaac before taking the snapshot, so that all files are consistent.'
}
$profiles = Join-Path (Resolve-Path -LiteralPath $SteamDir).Path 'userdata'
$sources = @(Get-ChildItem -LiteralPath $profiles -Directory | ForEach-Object {
    $folder = Join-Path $_.FullName '250900\remote'
    if (Test-Path -LiteralPath $folder -PathType Container) { $folder }
})
$local = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'My Games\Binding of Isaac Repentance'
if (Test-Path -LiteralPath $local -PathType Container) { $sources += $local }
$dest = [System.IO.Path]::GetFullPath($Destination)
foreach ($source in $sources) {
    if (($dest + '\').StartsWith(($source + '\'),[System.StringComparison]::OrdinalIgnoreCase)) {
        throw 'Choose an output directory outside the active saves.'
    }
}
$archive = Join-Path $dest ('Repentance-' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
if (Test-Path -LiteralPath $archive) { throw 'Choose a new, empty location.' }
$entries = @()
$profile = 0
foreach ($source in $sources) {
    $files = @(Get-ChildItem -LiteralPath $source -File | Where-Object {
        $_.Name -match '^(rep_)?(persistentgamedata|gamestate|rerunstate)[123]\.dat$'
    })
    if (!$files.Count) { continue }
    $profile += 1
    $label = if ($source -eq $local) { 'Local' } else { "Steam-$profile" }
    $folder = Join-Path $archive $label
    $null = New-Item -ItemType Directory -Path $folder -Force
    foreach ($file in $files) {
        $hash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
        $copy = Join-Path $folder $file.Name
        Copy-Item -LiteralPath $file.FullName -Destination $copy
        if ((Get-FileHash -LiteralPath $copy -Algorithm SHA256).Hash -ne $hash) {
            throw "Inconsistent copy of $($file.Name). Retry once Steam sync finishes."
        }
        $entries += "$hash  $label/$($file.Name)"
    }
}
if (!$entries.Count) { throw 'No Repentance save files found.' }
$entries | Set-Content -LiteralPath (Join-Path $archive 'SHA256SUMS.txt') -Encoding ASCII
Write-Output "Verified $($entries.Count) files at $archive"
