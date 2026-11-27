# VIctory-iSKi-Nvidia launcher: update, build, check, play. One file, no UI.
#
#   scripts\play.ps1 -Game D:\path\to\game        first run (the path is remembered)
#   scripts\play.ps1                               next runs
#   -SeriesX  Series X profile instead of Series S
#   -NoUpdate skip `git pull`
#   -Only update | build   do just that part (scripts\launcher.ps1 uses these)
#
# Copied on its own to any folder, it clones the fork to
# %LOCALAPPDATA%\VIctory-iSKi-Nvidia\repo first. It never downloads game files:
# -Game is the folder of your own copy (the one with game_scarlett_master.exe).
#
# Order matters on Windows 10: D3D12Core.dll is put in place BEFORE cargo
# builds, so victory.exe gets the Agility SDK exports; the exports are then
# checked, and the run stops if they are missing instead of crashing later.
param([string]$Game, [switch]$SeriesX, [switch]$NoUpdate,
      [ValidateSet('all', 'update', 'build')][string]$Only = 'all')
$ErrorActionPreference = 'Stop'

$RepoUrl   = 'https://github.com/theiski/VIctory-iSKi-Nvidia.git'
$Home_     = Join-Path $env:LOCALAPPDATA 'VIctory-iSKi-Nvidia'
$GameExe   = 'game_scarlett_master.exe'
# Microsoft.Direct3D.D3D12 1.620.2 (victory exports D3D12SDKVersion 620).
$NugetUrl  = 'https://api.nuget.org/v3-flatcontainer/microsoft.direct3d.d3d12/1.620.2/microsoft.direct3d.d3d12.1.620.2.nupkg'
$DllSha256 = '70A6D47D335B4A15180544C01A35B84474522A369DC582D85FE057313A3AEAA0'

function Step([string]$text) { Write-Host "== $text" -ForegroundColor Cyan }
function Stop-Play([string]$text) { Write-Host "STOP: $text" -ForegroundColor Red; exit 1 }

# 1. Tools ---------------------------------------------------------------
Step 'Checking tools'
foreach ($tool in 'git', 'cargo') {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        Stop-Play "$tool is missing. Install it (winget install Git.Git / winget install Rustlang.Rustup), open a new PowerShell, run this again."
    }
}
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
if (-not ((Test-Path $vswhere) -and (& $vswhere -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath))) {
    Stop-Play 'The C++ build tools are missing: winget install Microsoft.VisualStudio.2022.BuildTools --override "--quiet --wait --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended"'
}

# 2. Source --------------------------------------------------------------
$here = Split-Path $PSScriptRoot -Parent
$Repo = if (Test-Path (Join-Path $here 'apps\victory\Cargo.toml')) { $here } else { Join-Path $Home_ 'repo' }
if ((Test-Path (Join-Path $Repo 'apps\victory\Cargo.toml')) -and -not (Test-Path (Join-Path $Repo '.git'))) {
    # A "Download ZIP" copy: the sources without .git. Make it a checkout in
    # place (tracked files set to GitHub's main; target\ and D3D12\ untouched)
    # so Update works from here on.
    Step "Linking this downloaded copy to GitHub ($Repo)"
    git -C $Repo init --quiet
    git -C $Repo remote add origin $RepoUrl
    git -C $Repo fetch --quiet origin main
    if ($LASTEXITCODE) { Stop-Play 'git fetch failed (no internet?)' }
    git -C $Repo reset --quiet --hard origin/main
    git -C $Repo branch --quiet -M main
    git -C $Repo branch --quiet --set-upstream-to=origin/main main
    if ($LASTEXITCODE) { Stop-Play 'could not link this folder to GitHub' }
} elseif (-not (Test-Path (Join-Path $Repo '.git'))) {
    Step "Downloading the fork to $Repo"
    New-Item -ItemType Directory -Force (Split-Path $Repo) | Out-Null
    git clone --quiet $RepoUrl $Repo
    if ($LASTEXITCODE) { Stop-Play 'git clone failed' }
} elseif (-not $NoUpdate -and $Only -ne 'build') {
    Step 'Updating the fork'
    git -C $Repo pull --ff-only --quiet
    if ($LASTEXITCODE) { Stop-Play "git pull failed (local changes in $Repo?). Run with -NoUpdate to play the current build." }
}
if ($Only -eq 'update') { Write-Host "ok: $(git -C $Repo log -1 --format='%h %cd %s' --date=short)"; exit 0 }

# 3. D3D12 Agility SDK, before the build ------------------------------------
$dll = Join-Path $Repo 'D3D12\D3D12Core.dll'
if (-not ((Test-Path $dll) -and (Get-FileHash $dll -Algorithm SHA256).Hash -eq $DllSha256)) {
    Step 'Getting D3D12Core.dll 1.620.2 from Microsoft (NuGet)'
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ("iski-d3d12-" + [guid]::NewGuid())
    New-Item -ItemType Directory $tmp | Out-Null
    try {
        Invoke-WebRequest $NugetUrl -OutFile "$tmp\pkg.zip" -UseBasicParsing
        Expand-Archive "$tmp\pkg.zip" "$tmp\x"
        $src = "$tmp\x\build\native\bin\x64\D3D12Core.dll"
        if ((Get-FileHash $src -Algorithm SHA256).Hash -ne $DllSha256) { Stop-Play 'D3D12Core.dll does not match the pinned SHA-256' }
        $sig = Get-AuthenticodeSignature $src
        if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch 'O=Microsoft Corporation') { Stop-Play 'D3D12Core.dll is not signed by Microsoft' }
        New-Item -ItemType Directory -Force (Split-Path $dll) | Out-Null
        Copy-Item $src $dll -Force
    } finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}

# 4. Build and check -------------------------------------------------------
Step 'Building (the first build takes a while)'
Push-Location $Repo
try {
    $ErrorActionPreference = 'Continue'
    & cargo build --locked --profile diag -p victory --features diagnostics 2>&1 | ForEach-Object { "$_" } |
        Where-Object { $_ -match '^\s*(Compiling victory|Finished|error|warning: victory)' }
    $code = $LASTEXITCODE; $ErrorActionPreference = 'Stop'
} finally { Pop-Location }
if ($code) { Stop-Play "cargo build failed (exit $code)" }

$exe = Join-Path $Repo 'target\diag\victory.exe'
$b = [IO.File]::ReadAllBytes($exe)
$pe = [BitConverter]::ToInt32($b, 0x3c)
$text = [Text.Encoding]::ASCII.GetString($b)
if ([BitConverter]::ToUInt32($b, $pe + 24 + 112) -eq 0 -or -not ($text.Contains("D3D12SDKVersion`0") -and $text.Contains("D3D12SDKPath`0"))) {
    Stop-Play "victory.exe has no Agility SDK exports: Windows 10 would crash at Game Init. Delete $Repo\target\diag\D3D12 and run this again."
}
if (-not (Test-Path (Join-Path $Repo 'target\diag\D3D12\D3D12Core.dll'))) { Stop-Play 'D3D12\D3D12Core.dll is missing beside victory.exe' }
Write-Host 'ok: Agility SDK exports and D3D12Core.dll in place'
if ($Only -eq 'build') { exit 0 }

# 5. Play --------------------------------------------------------------------
New-Item -ItemType Directory -Force $Home_ | Out-Null
$gameFile = Join-Path $Home_ 'game-folder.txt'
if ($Game) { Set-Content $gameFile $Game } elseif (Test-Path $gameFile) { $Game = (Get-Content $gameFile -TotalCount 1).Trim() }
if (-not $Game) { Stop-Play 'Pass your game folder once: scripts\play.ps1 -Game D:\path\to\game' }
if (-not (Test-Path (Join-Path $Game $GameExe))) { Stop-Play "$GameExe not found in $Game" }

$env:VICTORY_GAME_DIR = $Game
$env:VICTORY_DATA_DIR = Join-Path $Home_ 'data'
$env:VICTORY_CACHE_DIR = Join-Path $Home_ 'cache'
$logs = New-Item -ItemType Directory -Force (Join-Path $Home_ 'logs')
$log = Join-Path $logs ("play-{0:yyyyMMdd-HHmmss}.log" -f (Get-Date))
$console = if ($SeriesX) { 'series-x' } else { 'series-s' }
Step "Playing ($console). Log: $log"
$ErrorActionPreference = 'Continue'
& $exe run (Join-Path $Game $GameExe) --execute --console $console 2>&1 | ForEach-Object { "$_" } | Tee-Object -FilePath $log
$code = $LASTEXITCODE
Write-Host "Exit code $code. Log: $log"
exit $code
