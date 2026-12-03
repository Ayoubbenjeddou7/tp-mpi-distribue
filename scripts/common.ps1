# Fonctions communes aux scripts du projet (charge par dot-sourcing).
# Remarque : pas d'accents dans les .ps1 (Windows PowerShell 5.1 lit les fichiers en ANSI).

$Script:ProjectRoot = Split-Path -Parent $PSScriptRoot
$Script:BinDir      = Join-Path $ProjectRoot 'bin'
$Script:InstallDir  = 'C:\MPI_TP'                       # meme chemin sur TOUS les PCs
$Script:RemoteBin   = Join-Path $InstallDir 'bin'
$Script:ShareName   = 'MPI_TP'
$Script:Programs    = @('tpScatter', 'pmv_lignes', 'pmv_colonnes')

function Get-MsmpiBin {
    if ($env:MSMPI_BIN -and (Test-Path (Join-Path $env:MSMPI_BIN 'mpiexec.exe'))) { return $env:MSMPI_BIN }
    $m = [Environment]::GetEnvironmentVariable('MSMPI_BIN', 'Machine')
    if ($m -and (Test-Path (Join-Path $m 'mpiexec.exe'))) { return $m }
    $default = 'C:\Program Files\Microsoft MPI\Bin\'
    if (Test-Path (Join-Path $default 'mpiexec.exe')) { return $default }
    throw "MS-MPI introuvable. Installez-le : winget install -e --id Microsoft.msmpi"
}

function Get-Mpiexec { Join-Path (Get-MsmpiBin) 'mpiexec.exe' }

# Lit hosts.txt -> liste d'objets @{ Host; Procs }
function Get-ClusterHosts([string]$HostsFile = (Join-Path $ProjectRoot 'hosts.txt')) {
    if (-not (Test-Path $HostsFile)) { throw "Fichier introuvable : $HostsFile" }
    $list = @()
    foreach ($line in Get-Content $HostsFile) {
        $l = ($line -replace '#.*$', '').Trim()
        if (-not $l) { continue }
        $parts = $l -split '\s+'
        $procs = if ($parts.Count -ge 2) { [int]$parts[1] } else { 1 }
        $list += [pscustomobject]@{ Host = $parts[0]; Procs = $procs }
    }
    if ($list.Count -eq 0) { throw "Aucun PC actif dans $HostsFile" }
    return $list
}

function Get-LocalIPv4 {
    @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | ForEach-Object { $_.IPAddress }) +
        @('127.0.0.1', 'localhost', $env:COMPUTERNAME)
}

function Test-IsLocalHost([string]$h) {
    $local = Get-LocalIPv4
    return ($local -contains $h) -or ($h -ieq $env:COMPUTERNAME)
}

# Reseau a utiliser pour MPI (evite les cartes VirtualBox/VMware/WSL) : le sous-reseau
# de l'interface qui porte l'IP du premier PC de hosts.txt (le maitre), avec son vrai masque.
function Get-ClusterNetmask($hosts) {
    $first = $hosts[0].Host
    if ($first -notmatch '^\d+\.\d+\.\d+\.\d+$') { return $null }
    $prefix = 24
    $itf = Get-NetIPAddress -AddressFamily IPv4 -IPAddress $first -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($itf) { $prefix = [int]$itf.PrefixLength }
    $maskInt = [uint32]([math]::Pow(2, 32) - [math]::Pow(2, 32 - $prefix))
    $ipBytes = ([Net.IPAddress]::Parse($first)).GetAddressBytes(); [Array]::Reverse($ipBytes)
    $netInt = [BitConverter]::ToUInt32($ipBytes, 0) -band $maskInt
    $toIp = { param($v) $b = [BitConverter]::GetBytes([uint32]$v); [Array]::Reverse($b); ([Net.IPAddress]$b).ToString() }
    return "$(& $toIp $netInt)/$(& $toIp $maskInt)"
}

# IPs "utiles" de ce PC (sans loopback, APIPA, VirtualBox/VMware/WSL)
function Get-LanIPv4 {
    Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' -and
                       $_.InterfaceAlias -notmatch 'VMware|VirtualBox|vEthernet|Loopback' } |
        Select-Object InterfaceAlias, IPAddress
}

function Get-LogicalCores { [Environment]::ProcessorCount }
