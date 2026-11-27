# Checks that victory.exe gains the D3D12 Agility SDK exports when
# D3D12Core.dll is put beside it only AFTER a first build (what launchers do).
#
# usage: scripts\check-agility-late-dll.ps1 -Dll <path to D3D12Core.dll 1.620.x>
# Builds the diag profile twice; moves the repo's D3D12\ folder and
# target\diag\D3D12\ aside while it runs and puts them back afterwards.
param([Parameter(Mandatory)][string]$Dll)
$ErrorActionPreference = 'Stop'
$root = Resolve-Path (Join-Path $PSScriptRoot '..')
$exe = Join-Path $root 'target\diag\victory.exe'
$profDll = Join-Path $root 'target\diag\D3D12'
$repoDll = Join-Path $root 'D3D12'

function Test-Exports([string]$path) {
    $b = [IO.File]::ReadAllBytes($path)
    $pe = [BitConverter]::ToInt32($b, 0x3c)
    $exportRva = [BitConverter]::ToUInt32($b, $pe + 24 + 112)
    if ($exportRva -eq 0) { return $false }
    $text = [Text.Encoding]::ASCII.GetString($b)
    return $text.Contains("D3D12SDKVersion`0") -and $text.Contains("D3D12SDKPath`0")
}
function Invoke-Build {
    $previous = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    & cargo build --locked --profile diag -p victory --features diagnostics 2>&1 | Out-Null
    $code = $LASTEXITCODE; $ErrorActionPreference = $previous
    if ($code -ne 0) { throw "cargo build failed ($code)" }
}

$aside = @()
foreach ($d in $repoDll, $profDll) {
    if (Test-Path $d) { Rename-Item $d "$d.check-aside"; $aside += $d }
}
Push-Location $root
try {
    Invoke-Build
    if (Test-Exports $exe) { throw 'FAIL: exports present although no D3D12Core.dll was there' }
    'ok: first build without the DLL has no exports'

    New-Item -ItemType Directory -Force $profDll | Out-Null
    Copy-Item $Dll (Join-Path $profDll 'D3D12Core.dll')
    Invoke-Build
    if (-not (Test-Exports $exe)) { throw 'FAIL: DLL added after the first build, but the rebuild has no exports' }
    'ok: rebuild after the DLL was added has both exports'
}
finally {
    Pop-Location
    Remove-Item $profDll -Recurse -Force -ErrorAction SilentlyContinue
    foreach ($d in $aside) { Rename-Item "$d.check-aside" (Split-Path $d -Leaf) }
}
