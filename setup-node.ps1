<#
.SYNOPSIS
  Prepare un PC pour participer au cluster MPI. A lancer UNE SEULE FOIS, en ADMINISTRATEUR,
  sur chaque PC (y compris le PC maitre).

  Ce script :
   1. installe le runtime MS-MPI (winget) s'il est absent ;
   2. cree C:\MPI_TP\bin (meme chemin sur tous les PCs) ;
   3. partage ce dossier sous \\<PC>\MPI_TP (pour que deploy.ps1 y copie les .exe) ;
   4. ouvre le pare-feu pour smpd / mpiexec / les programmes, UNIQUEMENT pour le reseau local ;
   5. (option -AutoStart) lance smpd automatiquement a chaque ouverture de session.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\setup-node.ps1 -AutoStart
#>
param([switch]$AutoStart)
$ErrorActionPreference = 'Stop'

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) { throw "Lancez ce script en tant qu'administrateur (clic droit > Executer en tant qu'administrateur)." }

$InstallDir = 'C:\MPI_TP'
$Bin = Join-Path $InstallDir 'bin'
$Programs = @('tpScatter', 'pmv_lignes', 'pmv_colonnes')

# 1. MS-MPI runtime
$msmpi = [Environment]::GetEnvironmentVariable('MSMPI_BIN', 'Machine')
if (-not $msmpi -or -not (Test-Path (Join-Path $msmpi 'smpd.exe'))) {
    Write-Host "[1/5] Installation de MS-MPI..." -ForegroundColor Cyan
    winget install -e --id Microsoft.msmpi --silent --accept-package-agreements --accept-source-agreements
    $msmpi = [Environment]::GetEnvironmentVariable('MSMPI_BIN', 'Machine')
    if (-not $msmpi) { $msmpi = 'C:\Program Files\Microsoft MPI\Bin\' }
} else { Write-Host "[1/5] MS-MPI deja installe ($msmpi)" -ForegroundColor Green }

# 2. Dossier commun
Write-Host "[2/5] Dossier $Bin" -ForegroundColor Cyan
New-Item -ItemType Directory -Force $Bin | Out-Null
# Les comptes du PC doivent pouvoir ecrire dedans (copie via le partage)
icacls $InstallDir /grant "*S-1-5-32-545:(OI)(CI)M" /T /Q | Out-Null   # groupe Utilisateurs

# 3. Partage reseau
Write-Host "[3/5] Partage \\$env:COMPUTERNAME\MPI_TP" -ForegroundColor Cyan
if (-not (Get-SmbShare -Name 'MPI_TP' -ErrorAction SilentlyContinue)) {
    New-SmbShare -Name 'MPI_TP' -Path $Bin -FullAccess '*S-1-1-0' | Out-Null   # Tout le monde (droits NTFS en plus)
}

# 4. Pare-feu : seulement le sous-reseau local
Write-Host "[4/5] Regles de pare-feu (LocalSubnet)" -ForegroundColor Cyan
Get-NetFirewallRule -Group 'MPI_TP' -ErrorAction SilentlyContinue | Remove-NetFirewallRule
$apps = @((Join-Path $msmpi 'smpd.exe'), (Join-Path $msmpi 'mpiexec.exe')) + ($Programs | ForEach-Object { Join-Path $Bin "$_.exe" })
foreach ($a in $apps) {
    New-NetFirewallRule -DisplayName "MPI_TP $(Split-Path $a -Leaf)" -Group 'MPI_TP' -Direction Inbound `
        -Program $a -Action Allow -Profile Any -RemoteAddress LocalSubnet | Out-Null
}
# Partage de fichiers (SMB) pour deploy.ps1
Get-NetFirewallRule -Group '@FirewallAPI.dll,-28502' -ErrorAction SilentlyContinue |
    Where-Object Direction -eq Inbound | Set-NetFirewallRule -Enabled True -Profile Any -RemoteAddress LocalSubnet

# 5. Demarrage automatique de smpd
if ($AutoStart) {
    Write-Host "[5/5] Demarrage auto de smpd a l'ouverture de session" -ForegroundColor Cyan
    $action = New-ScheduledTaskAction -Execute (Join-Path $msmpi 'smpd.exe') -Argument '-d 0'
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
    $settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit 0 -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
    Register-ScheduledTask -TaskName 'MPI_TP_smpd' -Action $action -Trigger $trigger -Settings $settings -Force | Out-Null
    Start-ScheduledTask -TaskName 'MPI_TP_smpd'
} else {
    Write-Host "[5/5] Pas de demarrage auto : lancez start-node.bat avant chaque execution" -ForegroundColor Yellow
}

$ips = (Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' }).IPAddress -join ', '
Write-Host ""
Write-Host "PC pret. Adresses IP de ce PC : $ips" -ForegroundColor Green
Write-Host "Sur le PC maitre, ajoutez dans hosts.txt :   <IP>   $([Environment]::ProcessorCount)"
