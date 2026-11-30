<#
    Cuts a release in one step: bumps the version in the .toc, commits that, tags it, pushes both and
    builds the zip for CurseForge.

        .\release.ps1 1.0.1

    The zip (HexHUD-<version>.zip, one HexHUD folder inside, without the repository paperwork) is written
    next to this script and copied to E:\World of Warcraft\CurseForge. The current CHANGELOG.md section
    is written to CHANGELOG-CurseForge.txt for the auto-packager and to changelog-<version>.md for manual uploads.
#>

param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^\d+\.\d+\.\d+$')]
    [string]$Version,
    [string]$ReleaseDir = 'E:\World of Warcraft\CurseForge',
    [switch]$NoPush
)

$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

# A release should be a deliberate line under finished work.
$dirty = git status --porcelain
if ($dirty) {
    Write-Host "Working tree is not clean. Commit or stash first:" -ForegroundColor Yellow
    $dirty | ForEach-Object { Write-Host "  $_" }
    exit 1
}

$tag = "v$Version"
if ((git tag -l $tag)) {
    Write-Host "Tag $tag already exists." -ForegroundColor Yellow
    exit 1
}

# Require the current release notes so the auto-packager never gets notes from an older tag.
$lines = @(Get-Content -LiteralPath 'CHANGELOG.md' -Encoding UTF8)
$start = [Array]::IndexOf($lines, "## $Version") + 1
if ($start -eq 0) { throw "Add a '## $Version' section to CHANGELOG.md before releasing." }
$end = $start
while ($end -lt $lines.Count -and $lines[$end] -notmatch '^## ') { $end++ }
while ($start -lt $end -and [string]::IsNullOrWhiteSpace($lines[$start])) { $start++ }
while ($end -gt $start -and [string]::IsNullOrWhiteSpace($lines[$end - 1])) { $end-- }
if ($start -ge $end) { throw "The CHANGELOG.md section for $Version is empty." }
$notes = $lines[$start..($end - 1)]

$toc = 'HexHUD.toc'
$packagerChangelog = 'CHANGELOG-CurseForge.txt'
$manualChangelog = "changelog-$Version.md"
$encoding = [Text.UTF8Encoding]::new($false)
$text = Get-Content -LiteralPath $toc -Raw -Encoding UTF8
$updated = [regex]::Replace($text, '(?m)^## Version:.*$', "## Version: $Version")
if ($updated -ne $text) {
    [IO.File]::WriteAllText((Join-Path $PSScriptRoot $toc), $updated, $encoding)
}
[IO.File]::WriteAllLines((Join-Path $PSScriptRoot $packagerChangelog), [string[]]$notes, $encoding)
[IO.File]::WriteAllLines((Join-Path $PSScriptRoot $manualChangelog), [string[]]$notes, $encoding)
Write-Host "Wrote $packagerChangelog and $manualChangelog" -ForegroundColor Green

# The zip: one HexHUD folder with what ships (the same set as sync.ps1).
$stage = Join-Path $env:TEMP "HexHUD-release-$Version"
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
$addon = Join-Path $stage 'HexHUD'
New-Item -ItemType Directory -Path (Join-Path $addon 'Media') -Force | Out-Null
foreach ($p in @('*.lua', '*.xml', '*.toc', 'README.md', 'LICENSE')) {
    Get-ChildItem -Path $p -File -ErrorAction SilentlyContinue | Copy-Item -Destination $addon
}
Get-ChildItem -Path 'Media' -Filter '*.tga' -File | Copy-Item -Destination (Join-Path $addon 'Media')
$zip = Join-Path $PSScriptRoot "HexHUD-$Version.zip"
if (Test-Path $zip) { Remove-Item $zip -Force }
# Not Compress-Archive: Windows PowerShell 5.1 writes "HexHUD\file" entry names, which other unzippers
# (and CurseForge) can take as one file name. Entries need forward slashes.
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$archive = [IO.Compression.ZipFile]::Open($zip, 'Create')
try {
    foreach ($f in Get-ChildItem -Path $addon -Recurse -File) {
        $name = 'HexHUD/' + $f.FullName.Substring($addon.Length + 1).Replace('\', '/')
        [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $f.FullName, $name, 'Optimal') | Out-Null
    }
} finally {
    $archive.Dispose()
}
Remove-Item $stage -Recurse -Force
Write-Host "Built $zip" -ForegroundColor Green
if ($ReleaseDir -and (Test-Path $ReleaseDir)) {
    Copy-Item $zip -Destination $ReleaseDir -Force
    Write-Host "Copied to $ReleaseDir" -ForegroundColor Green
}

if ((git status --porcelain -- $toc $packagerChangelog)) {
    git add -- $toc $packagerChangelog
    if ($LASTEXITCODE -ne 0) { throw "Could not stage release $Version." }
    git commit -m "Release $Version" -- $toc $packagerChangelog
    if ($LASTEXITCODE -ne 0) { throw "Could not commit release $Version." }
}
git tag -a $tag -m $Version
if ($LASTEXITCODE -ne 0) { throw "Could not create $tag." }
if ($NoPush) {
    Write-Host "Created $tag locally." -ForegroundColor Green
} else {
    git push
    if ($LASTEXITCODE -ne 0) { throw "Could not push the release commit." }
    git push origin $tag
    if ($LASTEXITCODE -ne 0) { throw "Could not push $tag." }
    Write-Host "Pushed $tag. CurseForge can now package it through the repository webhook." -ForegroundColor Green
}
