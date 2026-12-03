@echo off
REM Lance le demon MPI (smpd) sur ce PC. Laisser cette fenetre ouverte pendant les calculs.
REM Inutile si setup-node.ps1 a ete lance avec -AutoStart.
echo Demarrage de smpd (Ctrl+C pour arreter)...
"%MSMPI_BIN%smpd.exe" -d 0
pause
