[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$SteamDir,
    [string]$Destination = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Isaac-Backups'),
    [string]$GameDir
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
$protected = @($sources)
if ($GameDir) {
    $game = (Resolve-Path -LiteralPath $GameDir).Path
    if (!(Test-Path -LiteralPath (Join-Path $game 'isaac-ng.exe') -PathType Leaf)) {
        throw 'GameDir must point to the folder containing isaac-ng.exe.'
    }
    $data = Join-Path $game 'data'
    $protected += $game
}
foreach ($source in $protected) {
    if (($dest + '\').StartsWith(($source + '\'),[System.StringComparison]::OrdinalIgnoreCase)) {
        throw 'Choose an output directory outside the active saves.'
    }
}
$archive = Join-Path $dest ('Repentance-' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
if (Test-Path -LiteralPath $archive) { throw 'Choose a new, empty location.' }
$entries = @()
function Copy-IsaacSnapshotFile {
    param([System.IO.FileInfo]$File, [string]$Relative)
    $hash = (Get-FileHash -LiteralPath $File.FullName -Algorithm SHA256).Hash
    $copy = Join-Path $archive $Relative
    $null = New-Item -ItemType Directory -Path (Split-Path -Parent $copy) -Force
    Copy-Item -LiteralPath $File.FullName -Destination $copy
    if ((Get-FileHash -LiteralPath $copy -Algorithm SHA256).Hash -ne $hash) {
        throw "Inconsistent copy of $($File.Name). Retry once Steam sync finishes."
    }
    "$hash  $Relative"
}
$profile = 0
foreach ($source in $sources) {
    $files = @(Get-ChildItem -LiteralPath $source -File | Where-Object {
        $_.Name -match '^(rep_)?(persistentgamedata|gamestate|rerunstate)[123]\.dat$'
    })
    if (!$files.Count) { continue }
    $profile += 1
    $label = if ($source -eq $local) { 'Local' } else { "Steam-$profile" }
    foreach ($file in $files) {
        $entries += Copy-IsaacSnapshotFile $file "$label/$($file.Name)"
    }
}
if (!$entries.Count) { throw 'No Repentance save files found.' }
if ($GameDir) {
    $options = Join-Path $local 'options.ini'
    if (Test-Path -LiteralPath $options -PathType Leaf) {
        $entries += Copy-IsaacSnapshotFile (Get-Item -LiteralPath $options) 'Local/options.ini'
    }
    if (Test-Path -LiteralPath $data -PathType Container) {
        foreach ($mod in (Get-ChildItem -LiteralPath $data -Directory)) {
            foreach ($file in (Get-ChildItem -LiteralPath $mod.FullName -File -Filter 'save?.dat')) {
                if ($file.Name -match '^save[123]\.dat$') {
                    $entries += Copy-IsaacSnapshotFile $file "data/$($mod.Name)/$($file.Name)"
                }
            }
        }
    }
}
$entries | Set-Content -LiteralPath (Join-Path $archive 'SHA256SUMS.txt') -Encoding ASCII
Write-Output "Verified $($entries.Count) files at $archive"
