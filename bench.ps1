<#
.SYNOPSIS
  Mesure automatique des accelerations du PMV (lignes et colonnes) et trace les courbes.
   - Experience 1 : acceleration en fonction de N, pour P fixe (FixedP, par defaut = P max)
   - Experience 2 : acceleration en fonction de P, pour N fixe (FixedN)
  P max = nombre de coeurs (local) ou somme des process de hosts.txt (-Cluster) :
  il suffit d'ajouter un PC dans hosts.txt pour que les courbes l'incluent.

.EXAMPLE
  .\bench.ps1                         # local
  .\bench.ps1 -Cluster                # sur tous les PCs de hosts.txt
  .\bench.ps1 -Ns 1000,2000,4000 -FixedN 4000 -Reps 5
#>
param(
    [switch]$Cluster,
    [int[]]$Ns = @(500, 1000, 2000, 3000, 4000, 6000, 8000),
    [int[]]$Ps = @(),
    [int]$FixedN = 4000,
    [int]$FixedP = 0,
    [int]$Reps = 10,
    [int]$Runs = 3,
    [ValidateSet('lignes', 'colonnes', 'colonnes_vector')]
    [string[]]$Versions = @('lignes', 'colonnes', 'colonnes_vector')
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\scripts\common.ps1"

$maxP = if ($Cluster) { (Get-ClusterHosts | Measure-Object Procs -Sum).Sum } else { Get-LogicalCores }
if ($Ps.Count -eq 0) { $Ps = 1..$maxP }
if ($FixedP -le 0) { $FixedP = $maxP }
$mode = if ($Cluster) { 'cluster' } else { 'local' }

$resDir = Join-Path $ProjectRoot 'results'
New-Item -ItemType Directory -Force $resDir | Out-Null
$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$csv = Join-Path $resDir "bench_${mode}_$stamp.csv"
'experience,version,N,P,tseq,tpar,tcalc,ok,mode,t_scatter,t_bcast,t_calcul0,t_rassemblement' | Set-Content $csv -Encoding ascii

function Invoke-Mesure([string]$exp, [string]$version, [int]$n, [int]$p) {
    # colonnes_vector = pmv_colonnes avec le type derive MPI_Type_vector
    $prog = if ($version -eq 'colonnes_vector') { 'pmv_colonnes' } else { "pmv_$version" }
    [string[]]$extra = @(if ($version -eq 'colonnes_vector') { 'vector' })
    $runArgs = @{ Prog = $prog; Np = $p; Cluster = $Cluster }
    # $Runs lancements independants ; on garde celui de Tpar median (robuste au bruit du systeme)
    $lines = @()
    for ($r = 0; $r -lt $Runs; $r++) {
        $out = & "$PSScriptRoot\run.ps1" @runArgs $n $Reps @extra 6>$null 2>&1 | ForEach-Object { "$_" }
        $l = $out | Where-Object { $_ -like 'CSV;*' } | Select-Object -Last 1
        if (-not $l) {
            Write-Host "  ECHEC $version N=$n P=$p :`n$($out -join "`n")" -ForegroundColor Red
            return
        }
        $lines += $l
    }
    $sorted = @($lines | Sort-Object { [double]($_.Split(';')[5]) })
    $line = $sorted[[int][Math]::Floor(($sorted.Count - 1) / 2)]
    $f = $line.Split(';')   # CSV;version;N;P;tseq;tpar;tcalc;ok;t_scatter;t_bcast;t_calcul0;t_rassemblement
    "$exp,$($f[1]),$($f[2]),$($f[3]),$($f[4]),$($f[5]),$($f[6]),$($f[7]),$mode,$($f[8]),$($f[9]),$($f[10]),$($f[11])" |
        Add-Content $csv -Encoding ascii
    $s = [double]$f[4] / [double]$f[5]
    Write-Host ("  {0,-8} N={1,-6} P={2,-3} Tseq={3:N4}s Tpar={4:N4}s  S={5:N2}  {6}" -f $version, $n, $p,
        [double]$f[4], [double]$f[5], $s, $(if ($f[7] -eq '1') { 'OK' } else { 'ERREUR' }))
}

Write-Host "=== Mode $mode | P max = $maxP | $Runs lancements x $Reps repetitions par point ===" -ForegroundColor Cyan
Write-Host "--- Experience 1 : acceleration = f(N), P = $FixedP ---" -ForegroundColor Cyan
foreach ($v in $Versions) { foreach ($n in $Ns) { Invoke-Mesure 'vsN' $v $n $FixedP } }
Write-Host "--- Experience 2 : acceleration = f(P), N = $FixedN ---" -ForegroundColor Cyan
foreach ($v in $Versions) { foreach ($p in $Ps) { Invoke-Mesure 'vsP' $v $FixedN $p } }

Write-Host "Resultats : $csv" -ForegroundColor Green
$py = if (Get-Command py -ErrorAction SilentlyContinue) { 'py' } else { 'python' }
& $py (Join-Path $PSScriptRoot 'scripts\plot_speedup.py') $csv
