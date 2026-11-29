<#
    Copies the addon into the game, so the repository can live outside it.

        .\sync.ps1

    The repository lives here, not in Interface\AddOns: the CurseForge app replaces the addon folder on
    Update and would take .git and every ignored file with it. Work here, then copy in.

    Only what ships is copied, so the game folder ends up matching the zip: no .git, no notes, no build
    scripts. Nothing is deleted at the far end beyond the files being replaced.
#>

param(
    [string]$GamePath = 'E:\World of Warcraft\_forever_\Interface\AddOns\HexHUD'
)

$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

# The same set the release archive carries.
$patterns = @('*.lua', '*.xml', '*.toc', 'README.md', 'LICENSE')

if (-not (Test-Path $GamePath)) {
    New-Item -ItemType Directory -Path $GamePath -Force | Out-Null
    Write-Host "Created $GamePath"
}

$n = 0
foreach ($p in $patterns) {
    foreach ($f in Get-ChildItem -Path $p -File -ErrorAction SilentlyContinue) {
        Copy-Item -Path $f.FullName -Destination $GamePath -Force
        $n++
    }
}
# the textures
$media = Join-Path $GamePath 'Media'
if (-not (Test-Path $media)) { New-Item -ItemType Directory -Path $media -Force | Out-Null }
foreach ($f in Get-ChildItem -Path 'Media' -Filter '*.tga' -File) {
    Copy-Item -Path $f.FullName -Destination $media -Force
    $n++
}

Write-Host "Copied $n files to $GamePath" -ForegroundColor Green
Write-Host "/reload in game to pick them up (a new file needs a full client restart)."
