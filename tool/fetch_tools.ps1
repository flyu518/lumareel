# Downloads the optional runtime tools used by Lumareel into the app-data
# tools directory. Nothing is installed system-wide and no admin rights are
# required. Run:  pwsh -File tool\fetch_tools.ps1
$ErrorActionPreference = 'Stop'
$tools = Join-Path $env:APPDATA 'com.lumareel\lumareel\tools'
New-Item -ItemType Directory -Path $tools -Force | Out-Null

$ytdlp = Join-Path $tools 'yt-dlp.exe'
if (-not (Test-Path -LiteralPath $ytdlp)) {
  Write-Host 'Downloading yt-dlp...'
  & curl.exe -L --fail --retry 5 --retry-delay 2 --retry-all-errors --silent --show-error -o $ytdlp 'https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe'
  if ($LASTEXITCODE -ne 0) { throw 'yt-dlp download failed' }
} else {
  Write-Host 'yt-dlp already present.'
}

$ffmpeg = Join-Path $tools 'ffmpeg.exe'
if (-not (Test-Path -LiteralPath $ffmpeg)) {
  Write-Host 'Downloading ffmpeg essentials (~100 MB)...'
  $zip = Join-Path $tools 'ffmpeg.zip'
  & curl.exe -L --fail --retry 5 --retry-delay 2 --retry-all-errors --silent --show-error -o $zip 'https://www.gyan.dev/ffmpeg/builds/ffmpeg-release-essentials.zip'
  if ($LASTEXITCODE -ne 0) { throw 'ffmpeg download failed' }
  $extract = Join-Path $tools 'ffmpeg-extract'
  if (Test-Path -LiteralPath $extract) { Remove-Item -LiteralPath $extract -Recurse -Force }
  New-Item -ItemType Directory -Path $extract -Force | Out-Null
  & tar.exe -xf $zip -C $extract
  if ($LASTEXITCODE -ne 0) { throw 'ffmpeg extraction failed' }
  $bin = Get-ChildItem -LiteralPath $extract -Recurse -File -Filter 'ffmpeg.exe' | Select-Object -First 1
  $probe = Get-ChildItem -LiteralPath $extract -Recurse -File -Filter 'ffprobe.exe' | Select-Object -First 1
  if (-not $bin) { throw 'ffmpeg.exe not found in archive' }
  Copy-Item -LiteralPath $bin.FullName -Destination (Join-Path $tools 'ffmpeg.exe') -Force
  if ($probe) { Copy-Item -LiteralPath $probe.FullName -Destination (Join-Path $tools 'ffprobe.exe') -Force }
  Remove-Item -LiteralPath $extract -Recurse -Force -ErrorAction SilentlyContinue
  Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
} else {
  Write-Host 'ffmpeg already present.'
}

# Whisper.cpp tiny model for local subtitle recognition. The whisper-cli.exe
# binary itself is not distributed here: build it from https://github.com/ggml-org/whisper.cpp
# (cmake -DWHISPER_BUILD_EXAMPLES=ON; target whisper-cli) and copy whisper-cli.exe
# plus whisper.dll / ggml*.dll into this tools directory, or place a prebuilt
# whisper-cli.exe here.
$model = Join-Path $tools 'ggml-tiny.bin'
if (-not (Test-Path -LiteralPath $model)) {
  Write-Host 'Downloading ggml-tiny.bin (~74 MB, via hf-mirror)...'
  & curl.exe -L --fail --retry 4 --retry-delay 2 --retry-all-errors --silent --show-error -o $model 'https://hf-mirror.com/ggerganov/whisper.cpp/resolve/main/ggml-tiny.bin'
  if ($LASTEXITCODE -ne 0) { throw 'whisper model download failed' }
} else {
  Write-Host 'whisper model already present.'
}
Write-Host "Tools ready in $tools"
