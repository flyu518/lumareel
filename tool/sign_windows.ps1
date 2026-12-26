# Optional Authenticode signing for Lumareel Windows artifacts.
#
# No certificate is bundled with Lumareel. Provide either a certificate
# thumbprint from the current-user certificate store, or a PFX file + password.
#
# Usage:
#   powershell -ExecutionPolicy Bypass -File tool\sign_windows.ps1 -Thumbprint <SHA1>
#   powershell -ExecutionPolicy Bypass -File tool\sign_windows.ps1 -PfxPath C:\secure\lumareel.pfx -PfxPassword <password>
#   ... -Paths build\windows\x64\runner\Release\lumareel.exe,dist\Lumareel-0.15.0-windows-x64-setup.exe
#
# Sign the staged portable\lumareel.exe BEFORE running tool\package_windows.ps1
# (or re-run packaging with -SkipBuild after signing the Release exe), then sign
# the resulting setup.exe. Signing a file invalidates any earlier signature on
# that same file, so sign the inner exe first and the setup.exe last.
param(
  [string]$Thumbprint = '',
  [string]$PfxPath = '',
  [string]$PfxPassword = '',
  [string]$TimestampUrl = 'http://timestamp.digicert.com',
  [string[]]$Paths = @()
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location -LiteralPath $root

if ([string]::IsNullOrWhiteSpace($Thumbprint) -and [string]::IsNullOrWhiteSpace($PfxPath)) {
  Write-Host 'No certificate specified. Provide -Thumbprint or -PfxPath (see comments in tool\sign_windows.ps1).'
  exit 1
}
if (-not [string]::IsNullOrWhiteSpace($PfxPath) -and -not (Test-Path -LiteralPath $PfxPath)) {
  throw "PFX file not found: $PfxPath"
}

$signtool = $null
$cmd = Get-Command signtool.exe -ErrorAction SilentlyContinue
if ($cmd) { $signtool = $cmd.Source }
if (-not $signtool) {
  $kits = 'C:\Program Files (x86)\Windows Kits\10\bin'
  if (Test-Path -LiteralPath $kits) {
    $found = Get-ChildItem -LiteralPath $kits -Recurse -File -Filter 'signtool.exe' -ErrorAction SilentlyContinue |
      Where-Object { $_.FullName -match '\\x64\\signtool\.exe$' } |
      Sort-Object FullName -Descending |
      Select-Object -First 1
    if ($found) { $signtool = $found.FullName }
  }
}
if (-not $signtool) {
  throw 'signtool.exe was not found. Install the Windows SDK signing tools and try again.'
}

if ($Paths.Count -eq 0) {
  $targets = @()
  $releaseExe = Join-Path $root 'build\windows\x64\runner\Release\lumareel.exe'
  if (Test-Path -LiteralPath $releaseExe) { $targets += $releaseExe }
  $dist = Join-Path $root 'dist'
  if (Test-Path -LiteralPath $dist) {
    $targets += Get-ChildItem -LiteralPath $dist -File -Filter 'Lumareel-*-setup.exe' | Select-Object -ExpandProperty FullName
  }
  $Paths = $targets
}
if ($Paths.Count -eq 0) {
  throw 'No files to sign. Build the release / installer first or pass -Paths.'
}

foreach ($file in $Paths) {
  if (-not (Test-Path -LiteralPath $file)) { throw "File not found: $file" }
  $args = @('sign', '/fd', 'SHA256', '/tr', $TimestampUrl, '/td', 'SHA256')
  if (-not [string]::IsNullOrWhiteSpace($PfxPath)) {
    $args += @('/f', $PfxPath)
    if (-not [string]::IsNullOrWhiteSpace($PfxPassword)) { $args += @('/p', $PfxPassword) }
  } else {
    $args += @('/sha1', $Thumbprint)
  }
  $args += $file
  Write-Host "Signing $file ..."
  & $signtool @args
  if ($LASTEXITCODE -ne 0) { throw "signtool failed for $file (exit $LASTEXITCODE)" }
}
Write-Host 'Signing completed.'
