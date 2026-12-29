param(
  [Parameter(Mandatory = $true)]
  [string]$RepoDir,
  [string]$ProfilesDir = (Join-Path $env:APPDATA 'com.lumareel\lumareel\subtitle_profiles'),
  [string]$Subdir = 'subtitle_profiles',
  [string]$Message = ''
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $RepoDir)) {
  throw "RepoDir not found: $RepoDir"
}
$repo = (Resolve-Path -LiteralPath $RepoDir).Path
if (-not (Test-Path -LiteralPath (Join-Path $repo '.git'))) {
  throw "RepoDir is not a git repository: $repo"
}
if (-not (Test-Path -LiteralPath $ProfilesDir)) {
  throw "Profiles directory not found: $ProfilesDir"
}
$source = (Resolve-Path -LiteralPath $ProfilesDir).Path
if ($source -ieq $repo) {
  throw 'ProfilesDir and RepoDir must be different directories.'
}
$sub = $Subdir.Trim().Replace('\', '/').Trim('/')
if ([string]::IsNullOrEmpty($sub) -or [System.IO.Path]::IsPathRooted($Subdir) -or $sub.Split('/') -contains '..') {
  throw "Subdir must be a relative folder inside the repository: $Subdir"
}
$targetDir = Join-Path $repo ($sub.Replace('/', [System.IO.Path]::DirectorySeparatorChar))
if (-not (Test-Path -LiteralPath $targetDir)) {
  New-Item -ItemType Directory -Path $targetDir -Force | Out-Null
}

# Back up only private profile configs and their local README/example files.
# Never copy the app database, cloud secrets, LUT binaries, caches or logs.
$files = Get-ChildItem -LiteralPath $source -File | Where-Object {
  $_.Extension -in '.json', '.example' -or $_.Name -in @('README.txt', 'AV_PACKS_README.md')
}
if (-not $files -or $files.Count -eq 0) {
  throw "No profile files found in: $source"
}
foreach ($file in $files) {
  Copy-Item -LiteralPath $file.FullName -Destination (Join-Path $targetDir $file.Name) -Force
}

git -C $repo add -A
$status = git -C $repo status --porcelain
if (-not $status) {
  Write-Host 'No profile changes to back up.'
  exit 0
}
if (-not $Message) {
  $Message = "backup: Lumareel private profiles $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
}
git -C $repo commit -m $Message
if ($LASTEXITCODE -ne 0) {
  throw 'git commit failed.'
}
git -C $repo push origin HEAD
if ($LASTEXITCODE -ne 0) {
  throw 'git push failed. Check your git/SSH credentials for the private repository.'
}
Write-Host "Backup pushed: $repo ($sub)"
