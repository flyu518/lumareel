# Installs the portable Lumareel folder into the current user's profile and
# creates Start Menu (and optionally Desktop) shortcuts. No admin rights are
# required. Running lumareel.exe directly from the portable folder also works.
#
# Usage:
#   powershell -ExecutionPolicy Bypass -File .\Install-Lumareel.ps1
#   powershell -ExecutionPolicy Bypass -File .\Install-Lumareel.ps1 -NoDesktopShortcut
param(
  [switch]$NoDesktopShortcut,
  [switch]$Launch
)
$ErrorActionPreference = 'Stop'
$source = Split-Path -Parent $MyInvocation.MyCommand.Path
$dest = Join-Path $env:LOCALAPPDATA 'Programs\Lumareel'

$srcFull = [System.IO.Path]::GetFullPath($source).TrimEnd('\')
$dstFull = [System.IO.Path]::GetFullPath($dest).TrimEnd('\')
if ($srcFull -ne $dstFull) {
  New-Item -ItemType Directory -Path $dest -Force | Out-Null
  Copy-Item -Path (Join-Path $source '*') -Destination $dest -Recurse -Force
} else {
  Write-Host 'Already running from the install folder; skipping copy.'
}

$exe = Join-Path $dest 'lumareel.exe'
if (-not (Test-Path -LiteralPath $exe)) { throw "lumareel.exe not found in $dest" }

$shell = New-Object -ComObject WScript.Shell
$startMenu = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'
New-Item -ItemType Directory -Path $startMenu -Force | Out-Null
$startLink = $shell.CreateShortcut((Join-Path $startMenu 'Lumareel.lnk'))
$startLink.TargetPath = $exe
$startLink.WorkingDirectory = $dest
$startLink.IconLocation = "$exe,0"
$startLink.Description = 'Lumareel desktop video player'
$startLink.Save()

if (-not $NoDesktopShortcut) {
  $desktop = [Environment]::GetFolderPath('Desktop')
  $deskLink = $shell.CreateShortcut((Join-Path $desktop 'Lumareel.lnk'))
  $deskLink.TargetPath = $exe
  $deskLink.WorkingDirectory = $dest
  $deskLink.IconLocation = "$exe,0"
  $deskLink.Description = 'Lumareel desktop video player'
  $deskLink.Save()
}

Write-Host "Installed Lumareel to: $dest"
Write-Host 'Start Menu shortcut created (Desktop shortcut optional via -NoDesktopShortcut).'
Write-Host 'Optional tools (ffmpeg / yt-dlp / whisper.cpp) remain in %APPDATA%\com.lumareel\lumareel\tools.'
Write-Host 'Run tool\fetch_tools.ps1 to download ffmpeg, yt-dlp and the Whisper tiny model.'
if ($Launch) { Start-Process -FilePath $exe }
