<#
.SYNOPSIS
  Lance un des programmes MPI, en local ou sur le cluster decrit dans hosts.txt.

.EXAMPLE
  .\run.ps1 tpScatter 10 4                      # local, P = nb de coeurs
  .\run.ps1 tpScatter -Np 4 10 4                # local, 4 process
  .\run.ps1 pmv_lignes -Np 6 -Cluster 2000      # cluster : 6 process repartis selon hosts.txt
  .\run.ps1 pmv_colonnes -Cluster 2000          # cluster : P = somme des process de hosts.txt
#>
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [ValidateSet('tpScatter', 'pmv_lignes', 'pmv_colonnes')]
    [string]$Prog,
    [int]$Np = 0,
    [switch]$Cluster,
    [string]$HostsFile = '',
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$ProgArgs
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\scripts\common.ps1"
if (-not $HostsFile) { $HostsFile = Join-Path $ProjectRoot 'hosts.txt' }

$mpiexec = Get-Mpiexec
if (-not $ProgArgs) { $ProgArgs = @() }

if (-not $Cluster) {
    # ---------------- Mode LOCAL ----------------
    if ($Np -le 0) { $Np = Get-LogicalCores }
    $exe = Join-Path $BinDir "$Prog.exe"
    if (-not (Test-Path $exe)) { throw "$exe introuvable : lancez d'abord .\build.ps1" }
    $mpiArgs = @('-n', $Np, $exe) + $ProgArgs
} else {
    # ---------------- Mode CLUSTER ----------------
    $hosts = Get-ClusterHosts $HostsFile
    if (-not (Test-IsLocalHost $hosts[0].Host)) {
        $ips = (Get-LanIPv4 | ForEach-Object { "$($_.IPAddress) ($($_.InterfaceAlias))" }) -join ', '
        Write-Warning "La 1ere ligne de hosts.txt ($($hosts[0].Host)) doit etre l'IP de CE PC (le maitre). IPs actuelles : $ips"
    }
    $total = ($hosts | Measure-Object Procs -Sum).Sum
    if ($Np -le 0) { $Np = $total }
    if ($Np -gt $total) { throw "Np=$Np > $total process disponibles dans hosts.txt" }

    # Remplissage dans l'ordre de hosts.txt (le maitre d'abord)
    $alloc = @(); $restant = $Np
    foreach ($h in $hosts) {
        if ($restant -le 0) { break }
        $k = [Math]::Min($h.Procs, $restant)
        $alloc += , @($h.Host, $k)
        $restant -= $k
    }
    $mpiArgs = @('-hosts', $alloc.Count)
    foreach ($a in $alloc) { $mpiArgs += $a[0]; $mpiArgs += $a[1] }
    # PCs hors domaine (groupe de travail) : pas de Kerberos possible -> authentification NTLM
    $env:MPIEXEC_DISABLE_KERB = '2'
    $mask = Get-ClusterNetmask $hosts
    if ($mask) { $mpiArgs += @('-env', 'MPICH_NETMASK', $mask) }
    $mpiArgs += @('-wdir', $RemoteBin, (Join-Path $RemoteBin "$Prog.exe")) + $ProgArgs
    Write-Host ("Repartition : " + (($alloc | ForEach-Object { "$($_[0]) x$($_[1])" }) -join ', ')) -ForegroundColor Cyan
}

Write-Host "mpiexec $($mpiArgs -join ' ')" -ForegroundColor DarkGray
& $mpiexec @mpiArgs
exit $LASTEXITCODE
