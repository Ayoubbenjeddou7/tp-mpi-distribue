# TP MPI distribués : Scatterv/Gatherv et Produit Matrice-Vecteur

> **Deux versions, mêmes sources C (`src/`) :**
> - **Windows + MS-MPI** : ce README (scripts `*.ps1`).
> - **Linux (VMs Ubuntu) + OpenMPI** : [`linux/README.md`](linux/README.md) et [`ETAPES_CLUSTER.md`](ETAPES_CLUSTER.md).
>
> Cloner dans une VM Ubuntu :
> ```bash
> sudo apt update && sudo apt install -y git
> git clone https://github.com/Ayoubbenjeddou7/tp-mpi-distribue.git ~/TP
> cd ~/TP && sudo bash linux/setup-node.sh --master --no-tailscale
> ```

Les deux TPs tournent **sur ton PC seul** ou **sur N PCs Windows du même réseau** (Wi-Fi/LAN),
avec **MS-MPI** (le MPI de Microsoft, celui de l'énoncé).

```
src/tpScatter.c      TP 1 : Scatterv + Bcast + traitement + Gatherv + Reduce
src/pmv_lignes.c     TP 2 cas 1 : PMV, A découpée en blocs de lignes  (Scatterv + Bcast + Gatherv)
src/pmv_colonnes.c   TP 2 cas 2 : PMV, A découpée en blocs de colonnes (Scatterv type dérivé + Bcast + Reduce)
src/pmv_common.h     code commun (répartition, init aléatoire, séquentiel, affichage)
hosts.txt            liste des PCs du cluster  <- LE SEUL FICHIER À MODIFIER pour ajouter un PC
build.ps1            compile -> bin\ et C:\MPI_TP\bin
run.ps1              lance un programme (local ou -Cluster)
bench.ps1            mesures automatiques + courbes d'accélération (results\)
setup-node.ps1       prépare un PC (une seule fois, en admin)
start-node.bat       démarre le démon smpd sur un PC
deploy.ps1           copie les .exe sur tous les PCs de hosts.txt et vérifie qu'ils répondent
```

---

## 1. Comment les PCs communiquent

```
     PC maître (run.ps1)                         PC 2                        PC 3
 ┌──────────────────────┐   TCP 8677    ┌──────────────────┐        ┌──────────────────┐
 │ mpiexec ─────────────┼──────────────▶│ smpd             │        │ smpd             │
 │ smpd                 │               │  └ pmv.exe P2,P3 │        │  └ pmv.exe P4,P5 │
 │  └ pmv.exe P0,P1     │◀═════════════▶│                  │◀══════▶│                  │
 └──────────────────────┘ sockets TCP MPI (Scatterv, Bcast, Gatherv, Reduce)
```

* **mpiexec** (sur le maître) contacte le démon **smpd** de chaque PC (port TCP 8677)
  et lui demande de lancer *k* processus.
* Les processus MPI échangent ensuite directement leurs données en **TCP/IP** sur le réseau local.
* L'exécutable doit se trouver **au même chemin sur tous les PCs** : `C:\MPI_TP\bin\`.
  `deploy.ps1` l'y copie via le partage réseau `\\PC\MPI_TP` créé par `setup-node.ps1`.
* MPI n'utilise que le réseau du premier PC de `hosts.txt` (variable `MPICH_NETMASK`).
  Les cartes VirtualBox/VMware/WSL sont donc ignorées.

---

## 2. Installation sur le PC maître (une fois)

En PowerShell **administrateur** :

```powershell
winget install -e --id Microsoft.msmpi
winget install -e --id Microsoft.msmpisdk
winget install -e --id BrechtSanders.WinLibs.POSIX.UCRT
python -m pip install matplotlib
```

Ferme et rouvre le terminal, puis dans le dossier du projet :

```powershell
powershell -ExecutionPolicy Bypass -File .\setup-node.ps1 -AutoStart
.\build.ps1
```

## 3. Utilisation en local (ton PC seul)

```powershell
.\run.ps1 tpScatter -Np 4 10 4          # = mpiexec -n 4 tpScatter.exe 10 4
.\run.ps1 tpScatter -Np 3 10            # facteur = 2 par défaut
.\run.ps1 pmv_lignes   -Np 4 8          # N=8 : affiche A, X, Y
.\run.ps1 pmv_colonnes -Np 4 3000 3     # N=3000, meilleur temps sur 3 répétitions
.\run.ps1 pmv_colonnes -Np 4 3000 3 vector   # variante avec le type dérivé MPI_Type_vector
.\bench.ps1                             # courbes d'accélération -> results\
python scripts\make_report.py           # rapport PDF -> rapport\Rapport_TP_MPI.pdf (dernier benchmark)
```

Sans `-Np`, le nombre de processus est le nombre de cœurs de la machine.

---

## 4. Ajouter un PC au cluster (environ 2 minutes par PC)

**Sur le nouveau PC** (Windows, même Wi-Fi/LAN) :

1. Copie-lui `setup-node.ps1` (clé USB, mail…).
2. Clic droit sur PowerShell, *Exécuter en tant qu'administrateur*, puis :
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\setup-node.ps1 -AutoStart
   ```
   À la fin, le script affiche **l'adresse IP** du PC et le nombre de cœurs.
   Avec `-AutoStart`, smpd démarre tout seul à chaque ouverture de session.
   Sinon, double-clique sur `start-node.bat` avant chaque séance.

**Sur le PC maître** :

3. Ajoute une ligne dans `hosts.txt` :
   ```
   192.168.1.157   4      # maître, toujours en premier
   192.168.1.20    4      # nouveau PC
   ```
4. Déploie et vérifie :
   ```powershell
   .\deploy.ps1
   ```
   La première fois, le script demande le compte Windows du PC distant (ex. `PC-AMINE\amine`).
   Chaque PC doit afficher `copie OK` et `smpd OK`.
5. Lance :
   ```powershell
   .\run.ps1 pmv_lignes -Cluster 4000          # P = somme des process de hosts.txt
   .\run.ps1 tpScatter -Cluster -Np 6 20 3     # 6 process : 4 sur le maître, 2 sur le PC suivant
   .\bench.ps1 -Cluster                        # courbes avec P = 1 .. total
   ```

Pour retirer un PC, mets `#` devant sa ligne dans `hosts.txt`.
Après chaque modification du code, refais `.\build.ps1` puis `.\deploy.ps1`.

---

## 5. Benchmark (`bench.ps1`)

| Paramètre | Défaut | Rôle |
|---|---|---|
| `-Cluster` | non | utilise `hosts.txt` au lieu du PC local |
| `-Ns` | 500,1000,2000,3000,4000,6000,8000 | tailles pour la courbe S = f(N) |
| `-FixedP` | P max | P utilisé pour S = f(N) |
| `-Ps` | 1..P max | valeurs de P pour S = f(P) |
| `-FixedN` | 4000 | N utilisé pour S = f(P) |
| `-Reps` | 3 | répétitions, on garde le meilleur temps |

P max = nombre de cœurs (local) ou somme de `hosts.txt` (cluster). Il s'adapte donc tout seul
quand on ajoute un PC. Le script produit `results\bench_<mode>_<date>.csv` et deux PNG
(`_vsN.png`, `_vsP.png`). Chaque PNG montre l'accélération **totale** (avec communications)
et celle du **calcul seul**.

---

## 6. Dépannage

| Symptôme | Solution |
|---|---|
| `gcc` introuvable | rouvrir le terminal après l'installation de WinLibs |
| `smpd ne repond pas` | lancer `start-node.bat` sur ce PC ; vérifier que les PCs se pinguent |
| Blocage au démarrage en cluster | pare-feu : relancer `setup-node.ps1` ; vérifier que le 1er PC de `hosts.txt` est sur le même réseau que les autres |
| `ECHEC copie` | partage `\\PC\MPI_TP` absent (relancer `setup-node.ps1`) ou mauvais identifiants |
| Wi-Fi « Public » | les règles créées s'appliquent à tous les profils mais seulement au sous-réseau local, rien à faire |
| Erreur « Aborting: smpd on X is not reachable » | IP erronée dans `hosts.txt`, ou PC en veille |
