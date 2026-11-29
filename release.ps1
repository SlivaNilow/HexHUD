<#
    Cuts a release in one step: bumps the version in the .toc, commits that, tags it, pushes both and
    builds the zip for CurseForge.

        .\release.ps1 1.0.1

    The zip (HexHUD-<version>.zip, one HexHUD folder inside, without the repository paperwork) is written
    next to this script and copied to E:\World of Warcraft\CurseForge. changelog-<version>.md is the one
    CHANGELOG.md section to paste into CurseForge's per-file changelog.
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

$toc = 'HexHUD.toc'
$text = Get-Content $toc -Raw
$updated = [regex]::Replace($text, '(?m)^## Version:.*$', "## Version: $Version")
if ($updated -ne $text) {
    [IO.File]::WriteAllText((Join-Path $PSScriptRoot $toc), $updated, (New-Object Text.UTF8Encoding($false)))
}

# The one section for this release, ready to paste into CurseForge.
$log = 'CHANGELOG.md'
if (Test-Path $log) {
    $lines = Get-Content $log -Encoding UTF8
    $start = -1
    $end = $lines.Count
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($start -lt 0) {
            if ($lines[$i] -eq "## $Version") { $start = $i + 1 }
        } elseif ($lines[$i] -match '^## ') { $end = $i; break }
    }
    if ($start -lt 0) {
        Write-Host "No '## $Version' section in $log - skipping the extract." -ForegroundColor Yellow
    } else {
        $slice = $lines[$start..($end - 1)]
        while ($slice.Count -gt 0 -and $slice[0].Trim() -eq '') { $slice = $slice[1..($slice.Count - 1)] }
        while ($slice.Count -gt 0 -and $slice[-1].Trim() -eq '') { $slice = $slice[0..($slice.Count - 2)] }
        Set-Content -Path "changelog-$Version.md" -Value $slice -Encoding utf8
        Write-Host "Wrote changelog-$Version.md" -ForegroundColor Green
    }
}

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

if ((git status --porcelain $toc)) { git add $toc; git commit -m "Release $Version" }
git tag -a $tag -m $Version
if (-not $NoPush) {
    git push
    git push origin $tag
}

Write-Host ""
Write-Host "Released $tag. Upload the zip to CurseForge by hand (automatic packaging is off)." -ForegroundColor Green
