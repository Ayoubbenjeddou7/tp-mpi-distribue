<#
.SYNOPSIS
  Copie les executables de .\bin vers C:\MPI_TP\bin sur tous les PCs de hosts.txt
  (via le partage \\<PC>\MPI_TP cree par setup-node.ps1), puis verifie que smpd repond.
  Si l'acces est refuse, les identifiants du PC distant sont demandes (une fois par PC).
#>
param([string]$HostsFile = '')
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\scripts\common.ps1"
if (-not $HostsFile) { $HostsFile = Join-Path $ProjectRoot 'hosts.txt' }

$exes = Get-ChildItem (Join-Path $BinDir '*.exe')
if (-not $exes) { throw "Aucun .exe dans $BinDir : lancez d'abord .\build.ps1" }

$ok = $true
foreach ($h in Get-ClusterHosts $HostsFile) {
    $name = $h.Host
    Write-Host "--- $name ---" -ForegroundColor Cyan
    try {
        if (Test-IsLocalHost $name) {
            New-Item -ItemType Directory -Force $RemoteBin | Out-Null
            Copy-Item $exes.FullName $RemoteBin -Force
        } else {
            $share = "\\$name\$ShareName"
            if (-not (Test-Path $share -ErrorAction SilentlyContinue)) {
                Write-Host "Identifiants Windows du PC $name (compte qui a lance setup-node.ps1) :"
                $cred = Get-Credential -Message "Compte Windows sur $name (ex: $name\utilisateur)"
                # Connexion SMB authentifiee (le mot de passe ne passe pas en ligne de commande)
                New-PSDrive -Name ("MPI" + ($name -replace '\W', '')) -PSProvider FileSystem -Root $share -Credential $cred | Out-Null
            }
            Copy-Item $exes.FullName $share -Force
        }
        Write-Host "  copie OK" -ForegroundColor Green
    } catch {
        Write-Host "  ECHEC copie : $($_.Exception.Message)" -ForegroundColor Red; $ok = $false
    }
    # smpd ecoute sur le port 8677
    $smpd = Test-NetConnection -ComputerName $name -Port 8677 -InformationLevel Quiet -WarningAction SilentlyContinue
    if ($smpd) { Write-Host "  smpd OK (port 8677)" -ForegroundColor Green }
    else { Write-Host "  smpd ne repond pas : lancez start-node.bat sur $name" -ForegroundColor Yellow; $ok = $false }
}
if ($ok) { Write-Host "`nCluster pret." -ForegroundColor Green } else { Write-Host "`nCertains PCs ne sont pas prets." -ForegroundColor Yellow }
