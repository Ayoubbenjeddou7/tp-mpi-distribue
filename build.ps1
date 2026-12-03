<#
.SYNOPSIS
  Compile les 3 programmes MPI (tpScatter, pmv_lignes, pmv_colonnes) dans .\bin
  et les copie dans C:\MPI_TP\bin (chemin commun a tous les PCs).
#>
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\scripts\common.ps1"

$gcc = Get-Command gcc -ErrorAction SilentlyContinue
if (-not $gcc) { throw "gcc introuvable. Installez-le : winget install -e --id BrechtSanders.WinLibs.POSIX.UCRT (puis rouvrez le terminal)" }

$inc = if ($env:MSMPI_INC) { $env:MSMPI_INC } else { 'C:\Program Files (x86)\Microsoft SDKs\MPI\Include\' }
$lib = if ($env:MSMPI_LIB64) { $env:MSMPI_LIB64 } else { 'C:\Program Files (x86)\Microsoft SDKs\MPI\Lib\x64\' }
if (-not (Test-Path (Join-Path $inc 'mpi.h'))) { throw "SDK MS-MPI introuvable. Installez-le : winget install -e --id Microsoft.msmpisdk" }

New-Item -ItemType Directory -Force $BinDir | Out-Null
foreach ($p in $Programs) {
    $src = Join-Path $ProjectRoot "src\$p.c"
    $out = Join-Path $BinDir "$p.exe"
    Write-Host "gcc $p.c -> bin\$p.exe"
    # -static : libgcc/winpthread integres -> les autres PCs n'ont besoin QUE du runtime MS-MPI
    & gcc -O2 -std=c99 -Wall -static $src -I $inc.TrimEnd('\') -L $lib.TrimEnd('\') -lmsmpi -o $out
    if ($LASTEXITCODE -ne 0) { throw "Echec de compilation de $p.c" }
}

# Copie locale dans le chemin commun (necessaire pour le mode cluster)
try {
    New-Item -ItemType Directory -Force $RemoteBin | Out-Null
    Copy-Item (Join-Path $BinDir '*.exe') $RemoteBin -Force
    Write-Host "Copie dans $RemoteBin : OK"
} catch {
    Write-Warning "Impossible de copier dans $RemoteBin ($($_.Exception.Message)). Lancez setup-node.ps1 en admin."
}
Write-Host "Compilation terminee." -ForegroundColor Green
