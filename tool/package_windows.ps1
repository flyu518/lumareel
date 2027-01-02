# Builds the Windows packages for Lumareel: portable ZIP and Inno Setup installer.
#
# Usage (from the repository root):
#   pwsh -File tool\package_windows.ps1                 # build + stage + installer + zip
#   pwsh -File tool\package_windows.ps1 -SkipBuild      # reuse existing Release build
#   pwsh -File tool\package_windows.ps1 -IncludeTools   # also bundle local AppData tools (personal use only)
#   pwsh -File tool\package_windows.ps1 -NoInstaller    # skip Inno Setup compilation
#
# Output:
#   build\package\Lumareel-<version>-windows-x64\   (staged folder)
#   dist\Lumareel-<version>-windows-x64-portable.zip
#   dist\Lumareel-<version>-windows-x64-setup.exe   (when ISCC.exe / Inno Setup 6 is available)
param(
  [switch]$SkipBuild,
  [switch]$IncludeTools,
  [switch]$NoZip,
  [switch]$NoInstaller
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location -LiteralPath $root

$pubspec = Get-Content -LiteralPath (Join-Path $root 'pubspec.yaml') -Raw
$m = [regex]::Match($pubspec, '(?m)^version:\s*([0-9]+\.[0-9]+\.[0-9]+)(?:\+([0-9]+))?')
if (-not $m.Success) { throw 'Could not read version from pubspec.yaml' }
$version = $m.Groups[1].Value
$build = if ($m.Groups[2].Success) { $m.Groups[2].Value } else { '0' }

if (-not $SkipBuild) {
  $flutter = Get-Command flutter -ErrorAction SilentlyContinue
  if (-not $flutter) {
    $fallback = 'C:\Users\14545\flutter\bin\flutter.bat'
    if (Test-Path -LiteralPath $fallback) { $flutter = Get-Item -LiteralPath $fallback }
  }
  if (-not $flutter) { throw 'flutter was not found. Run flutter build windows --release first, then use -SkipBuild.' }
  Write-Host "Building Lumareel $version+$build (Windows release)..."
  & $flutter.Source --suppress-analytics build windows --release
  if ($LASTEXITCODE -ne 0) { throw 'flutter build windows --release failed' }
}

$release = Join-Path $root 'build\windows\x64\runner\Release'
if (-not (Test-Path -LiteralPath (Join-Path $release 'lumareel.exe'))) {
  throw "Release build not found: $release"
}

$stageRoot = Join-Path $root 'build\package'
$name = "Lumareel-$version-windows-x64"
$stage = Join-Path $stageRoot $name
if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
New-Item -ItemType Directory -Path $stage -Force | Out-Null

# 1. Application binaries, runtime DLLs and bundled Flutter/data assets.
Copy-Item -Path (Join-Path $release '*') -Destination $stage -Recurse -Force

# 2. Documentation, licenses and helper scripts.
Copy-Item -LiteralPath (Join-Path $root 'THIRD_PARTY_NOTICES.md') -Destination (Join-Path $stage 'THIRD_PARTY_NOTICES.md') -Force
Copy-Item -LiteralPath (Join-Path $root 'assets\fonts\OFL.txt') -Destination (Join-Path $stage 'OFL-NotoSansSC.txt') -Force
Copy-Item -LiteralPath (Join-Path $root 'packaging\README-WINDOWS.txt') -Destination (Join-Path $stage 'README.txt') -Force
$resolverGuide = Join-Path $root 'docs\RESOLVER_RULES.md'
if (Test-Path -LiteralPath $resolverGuide) {
    Copy-Item -LiteralPath $resolverGuide -Destination (Join-Path $stage 'RESOLVER_RULES.md') -Force
}
$subtitleGuide = Join-Path $root 'docs\SUBTITLE_PROFILE_RULES.md'
if (Test-Path -LiteralPath $subtitleGuide) {
    Copy-Item -LiteralPath $subtitleGuide -Destination (Join-Path $stage 'SUBTITLE_PROFILE_RULES.md') -Force
}
$stageTool = Join-Path $stage 'tool'
New-Item -ItemType Directory -Path $stageTool -Force | Out-Null
Copy-Item -LiteralPath (Join-Path $root 'tool\fetch_tools.ps1') -Destination (Join-Path $stageTool 'fetch_tools.ps1') -Force
Copy-Item -LiteralPath (Join-Path $root 'tool\install_windows.ps1') -Destination (Join-Path $stage 'Install-Lumareel.ps1') -Force

# 3. Optional: bundle the local AppData tools for personal portable use.
if ($IncludeTools) {
  $tools = Join-Path $env:APPDATA 'com.lumareel\lumareel\tools'
  if (Test-Path -LiteralPath $tools) {
    $stageTools = Join-Path $stage 'tools'
    New-Item -ItemType Directory -Path $stageTools -Force | Out-Null
    $names = @('ffmpeg.exe', 'ffprobe.exe', 'yt-dlp.exe', 'whisper-cli.exe', 'whisper.dll', 'ggml.dll', 'ggml-cpu.dll', 'ggml-base.dll', 'ggml-tiny.bin')
    foreach ($file in $names) {
      $src = Join-Path $tools $file
      if (Test-Path -LiteralPath $src) { Copy-Item -LiteralPath $src -Destination (Join-Path $stageTools $file) -Force }
    }
  } else {
    Write-Warning 'IncludeTools was requested but the local tools directory does not exist.'
  }
}

# 4. Inno Setup installer (uses ISCC.exe from PATH or the default per-user install).
$dist = Join-Path $root 'dist'
$installer = $null
if (-not $NoInstaller) {
  $iscc = $null
  $isccCmd = Get-Command iscc.exe -ErrorAction SilentlyContinue
  if ($isccCmd) { $iscc = $isccCmd.Source }
  if (-not $iscc) {
    $candidates = @(
      (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe'),
      'C:\Program Files (x86)\Inno Setup 6\ISCC.exe',
      'C:\Program Files\Inno Setup 6\ISCC.exe'
    )
    foreach ($candidate in $candidates) {
      if (Test-Path -LiteralPath $candidate) { $iscc = $candidate; break }
    }
  }
  if ($iscc) {
    New-Item -ItemType Directory -Path $dist -Force | Out-Null
    $iss = Join-Path $root 'tool\lumareel_installer.iss'
    & $iscc "/DAppVersion=$version" "/DAppBuild=$build" "/DStageDir=$stage" "/DOutputDir=$dist" $iss
    if ($LASTEXITCODE -ne 0) { throw 'Inno Setup compilation failed' }
    $installer = Join-Path $dist "Lumareel-$version-windows-x64-setup.exe"
    if (-not (Test-Path -LiteralPath $installer)) { throw "Installer was not produced: $installer" }
    $installerMB = [math]::Round((Get-Item -LiteralPath $installer).Length / 1MB, 1)
    Write-Host "Installer: $installer ($installerMB MB)"
  } else {
    Write-Warning 'ISCC.exe (Inno Setup 6) was not found; skipped installer build. Pass -NoInstaller to silence this.'
  }
}

# 5. Portable ZIP (zip root contains the Lumareel-... folder).
$zip = $null
if (-not $NoZip) {
  New-Item -ItemType Directory -Path $dist -Force | Out-Null
  $zip = Join-Path $dist "$name-portable.zip"
  if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force }
  & tar.exe -a -c -f $zip -C $stageRoot $name
  if ($LASTEXITCODE -ne 0) { throw 'Failed to create the portable ZIP archive' }
  $zipMB = [math]::Round((Get-Item -LiteralPath $zip).Length / 1MB, 1)
  Write-Host "Portable ZIP: $zip ($zipMB MB)"
}

$folderMB = [math]::Round(((Get-ChildItem -LiteralPath $stage -Recurse -File | Measure-Object -Property Length -Sum).Sum) / 1MB, 1)
Write-Host "Staged folder: $stage ($folderMB MB)"
Write-Host 'Done.'
