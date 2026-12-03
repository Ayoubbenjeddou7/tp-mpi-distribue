# Démonstration (sur mon PC seul)

Durée : environ 10 minutes. Tout se lance depuis **un PowerShell normal** (pas besoin d'admin) ouvert dans le dossier du projet.

```powershell
cd "C:\Users\Ayoub\Documents\IGL4\Sem1\AP\TP"
```

> Le mode local n'a pas besoin de smpd ni de `hosts.txt` : `mpiexec -n P` lance les P processus sur ce PC, et ils communiquent par mémoire partagée.
> Mon PC (i5-7300U) a 2 cœurs physiques / 4 threads, donc on utilise **P ≤ 4**.

---

## Étape 0 : préparation (avant que le prof arrive)

1. Fermer Brave, Docker et les autres applications lourdes, pour que les temps mesurés soient propres.
2. Recompiler pour montrer que tout part du code source :
   ```powershell
   .\build.ps1
   ```
   Attendu : `gcc tpScatter.c -> bin\tpScatter.exe` (×3) puis `Compilation terminee.`
   Si `gcc` est introuvable, fermer et rouvrir le terminal.
3. Ouvrir dans l'éditeur `src\tpScatter.c`, `src\pmv_lignes.c` et `src\pmv_colonnes.c`, pour pouvoir montrer le code.

---

## Étape 1 : TP Scatterv / Gatherv

### 1.1 Les commandes exactes de l'énoncé
```powershell
mpiexec -n 4 bin\tpScatter.exe 10
```
```powershell
mpiexec -n 4 bin\tpScatter.exe 10 4
```
(Équivalent : `.\run.ps1 tpScatter -Np 4 10 4`.)

**Ce qu'il faut montrer dans la sortie :**

| Ligne | Explication |
|---|---|
| `N=10, P=4, facteur=4` | `facteur` est lu en argument par le maître puis diffusé par **MPI_Bcast** (2 par défaut s'il est absent) |
| `P0 : 3 elements (0..2)`, `P1 : 3`, `P2 : 2`, `P3 : 2` | **Scatterv** avec équilibrage : 10 = 4×2 + 2, donc les 2 premiers processus reçoivent un élément de plus |
| `A apres calcul : [4 8 12 … 40]` | traitement local `×facteur`, puis rassemblement par **Gatherv** |
| `Somme globale (Reduce) = 220 … -> OK` | **Reduce(SUM)**, vérifiée contre `facteur·N(N+1)/2` |

### 1.2 Cas particuliers (prouve que ça marche pour tout P)
```powershell
.\run.ps1 tpScatter -Np 3 10
```
Résultat : 4 / 3 / 3 éléments, facteur par défaut 2, somme 110.
```powershell
.\run.ps1 tpScatter -Np 4 3
```
Résultat : **P3 reçoit 0 élément** (N < P), et le résultat reste correct.
```powershell
.\run.ps1 tpScatter -Np 4 1000000 3
```
Avec un grand tableau, rien n'est affiché à part la répartition, la somme (sans débordement grâce aux `long long`) et le temps.

---

## Étape 2 : TP Produit Matrice-Vecteur

### 2.1 Cas 1 : blocs de lignes (petit N pour voir les données)
```powershell
.\run.ps1 pmv_lignes -Np 3 7
```
À montrer :
- `Placement : P0 3 lignes, P1 2, P2 2` : **Scatterv** de blocs de lignes contiguës.
- A, X et Y sont affichés. A et X sont initialisés **uniquement sur le maître** (aléatoires dans [-9, 9], avec une graine fixe).
- X entier est envoyé à tous par **Bcast**, puis chaque processus calcule son `Ypart` et **Gatherv** les rassemble.
- `Verification vs sequentiel : OK` : comparaison exacte avec le calcul séquentiel.

### 2.2 Cas 2 : blocs de colonnes
```powershell
.\run.ps1 pmv_colonnes -Np 3 7
```
À montrer :
- Même A et même X que la version lignes, donc le **même Y**.
- Chaque processus calcule un vecteur partiel de taille N, et **Reduce(SUM)** fait `Y = Σ Ypart`.
- Par défaut, le maître stocke A **par colonnes**, ce qui rend un bloc de colonnes contigu.

Variante avec un type dérivé MPI, à montrer pour la partie MPI avancée :
```powershell
.\run.ps1 pmv_colonnes -Np 3 7 1 vector
```
`MPI_Type_vector(N,1,N)` décrit une colonne, et `MPI_Type_create_resized` permet d'utiliser Scatterv dessus.

### 2.3 Taille réelle, avec les temps
```powershell
.\run.ps1 pmv_lignes -Np 4 4000 5
```
```powershell
.\run.ps1 pmv_colonnes -Np 4 4000 5
```
```powershell
.\run.ps1 pmv_colonnes -Np 4 4000 5 vector
```
(N=4000, meilleur temps sur 5 répétitions.) Ordres de grandeur attendus sur mon PC :

| Version | T séquentiel | T parallèle total | Accélération totale | Accélération calcul seul |
|---|---|---|---|---|
| lignes | ≈ 9 ms | ≈ 15 ms | ≈ 0,6 | ≈ 2,1 |
| colonnes | ≈ 9 ms | ≈ 17 ms | ≈ 0,55 | ≈ 1,8 |
| colonnes `vector` | ≈ 9 ms | ≈ 150 ms | ≈ 0,06 | ≈ 1,8 |

---

## Étape 3 : courbes d'accélération (demandées par l'énoncé)

Deux options :
- **Montrer les courbes déjà mesurées** (instantané) : ouvrir
  `results\bench_local_20261124_095227_vsN.png` et `results\bench_local_20261124_095227_vsP.png`.
- **Les régénérer en direct** (environ 2 à 3 minutes) :
  ```powershell
  .\bench.ps1 -Reps 5
  ```
  Le script lance automatiquement N = 500…8000 avec P = 4, puis P = 1…4 avec N = 4000, pour les 3 versions.
  Il affiche une ligne par mesure (`S=… OK`), écrit le CSV et les 2 PNG dans `results\`.

Rapport PDF mis à jour avec les dernières mesures :
```powershell
python scripts\make_report.py
```
Résultat : `rapport\Rapport_TP_MPI.pdf`.

---

## Étape 4 : ce qu'il faut savoir expliquer à l'oral

1. **Équilibrage de charge.** L'énoncé dit « N/p + reste », mais ce serait faux : pour N=10 et P=4, ça donne 12 éléments. J'ai appliqué **N/p + 1** pour les `reste` premiers processus, ce qui donne au plus 1 élément d'écart.
2. **Pourquoi l'accélération totale du PMV est < 1.** Il y a 2N² opérations pour N² données. Distribuer A depuis le maître coûte donc autant que le calcul (O(N²) dans les deux cas), et le rapport calcul/communication ne s'améliore pas quand N augmente, d'où la courbe plate (loi d'Amdahl).
3. **Pourquoi l'accélération du calcul plafonne vers 2.** Le processeur n'a que 2 cœurs physiques (Hyper-Threading au-delà), et le PMV est limité par la bande passante mémoire. Avec P=3, deux processus partagent un cœur, d'où un creux sur la courbe.
4. **Lignes ou colonnes.** La version colonnes fait un Reduce de N valeurs **par processus**, contre un Gatherv de N valeurs au total, donc elle est un peu plus lente. Le type dérivé `vector` est environ 14× plus lent à distribuer, à cause des accès mémoire espacés de N : le choix du stockage compte.
5. **Mesures fiables.** On garde le meilleur temps sur plusieurs répétitions. Pendant la mesure du temps séquentiel, les autres processus *dorment* (`MPI_Ibarrier` + `Sleep`) au lieu d'attendre activement.

---

## Blocages rencontrés pendant le projet

### Résolus
| Problème | Cause | Solution |
|---|---|---|
| Version colonnes ~20× plus lente au début | Scatterv avec `MPI_Type_vector` : lecture de A avec un pas de N, catastrophique pour le cache | A stockée **par colonnes** sur le maître ; la variante `vector` est gardée pour comparaison |
| Temps séquentiel instable | Les autres processus faisaient de l'attente active pendant la mesure sur P0 | Barrière « douce » (`MPI_Ibarrier` + `MPI_Test` + `Sleep(1)`) |
| Courbe `vector` identique à la courbe colonnes | Bug PowerShell dans `bench.ps1` : l'argument `vector` n'était pas transmis | Corrigé et vérifié dans le CSV (11 mesures par version) |
| Premières mesures faussées | L'installation de gcc tournait en parallèle (antivirus) | Mesures refaites, machine au repos |
| Mode cluster cassé après un changement de réseau | L'IP du PC est passée de 192.168.1.157 à 172.20.10.4 (partage de connexion), et un masque /24 était supposé | `hosts.txt` mis à jour, masque calculé depuis la vraie interface, avertissement si la 1re ligne n'est pas ce PC |
| `deploy.ps1` : « network password is not correct » | Le 2e PC se connecte avec un **compte Microsoft + PIN** : le PIN n'est pas accepté par le réseau | Compte local dédié avec mot de passe sur le 2e PC ; la copie fonctionne |
| smpd : `unable to connect to the smpd service … Access is denied` | PCs hors domaine : pas de Kerberos, et NTLM exige le **même compte avec le même mot de passe** des deux côtés | `run.ps1` force NTLM (`MPIEXEC_DISABLE_KERB=2`) et un compte `AYoub` identique a été créé sur le 2e PC ; l'authentification au service passe |

### Non résolu (mode cluster à 2 PCs)
| Problème | Cause probable | Piste |
|---|---|---|
| `unable to connect to the smpd manager on 192.168.100.10:… error 5` | Sur le 2e PC, smpd tourne sous le compte `ahmed`, alors que la connexion vient de `Ayoub` | Faire tourner smpd sous `AYoub` sur le 2e PC |
| La tâche planifiée qui lance smpd sous `AYoub` ne démarre pas | À diagnostiquer (`Get-ScheduledTaskInfo MPI_TP_smpd`, code de résultat) | Test manuel possible : `runas /user:AYoub "\"C:\Program Files\Microsoft MPI\Bin\smpd.exe\" -d 0"` |

### Envisagé mais pas mis en place
- **Tailscale** pour travailler à distance avec le groupe. Faisable, mais il faudrait ouvrir le pare-feu à `100.64.0.0/10`, adapter le masque MPI et distribuer les .exe autrement. Surtout, mon tailnet contient des serveurs personnels : il faudrait un tailnet séparé pour le groupe. Les performances seraient de toute façon très faibles via Internet.
