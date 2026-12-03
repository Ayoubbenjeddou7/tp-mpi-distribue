Search Tools

Je vais examiner les deux énoncés, puis recouper leurs exigences avec l’arborescence et le code réel du dossier afin de produire une explication fidèle, jusqu’au déroulement de chaque ligne utile.

Ran terminal command: Get-ChildItem -Force; Get-ChildItem -Force -Recurse -File | Select-Object FullName,Length

Read 
Completed with input: {
  "path": "C:\\Users\\Ayoub\\Documents\\IGL4\\Sem1\\AP\\TP\\src\\pmv_common.h"
}

Ran terminal command: Get-Command pdftotext, mutool, qpdf, python, py -ErrorAction SilentlyContinue | Select-Object Name,Source
Tool execution failed with exit code 1

Read 
Completed with input: {
  "path": "C:\\Users\\Ayoub\\Documents\\IGL4\\Sem1\\AP\\TP\\src\\tpScatter.c"
}

Read 
Completed with input: {
  "path": "C:\\Users\\Ayoub\\Documents\\IGL4\\Sem1\\AP\\TP\\src\\pmv_lignes.c"
}

Read 
Completed with input: {
  "path": "C:\\Users\\Ayoub\\Documents\\IGL4\\Sem1\\AP\\TP\\src\\pmv_colonnes.c"
}

Read 
Completed with input: {
  "path": "C:\\Users\\Ayoub\\Documents\\IGL4\\Sem1\\AP\\TP\\README.md"
}

Read 
Completed with input: {
  "path": "C:\\Users\\Ayoub\\Documents\\IGL4\\Sem1\\AP\\TP\\DEMO.md"
}

Read 
Completed with input: {
  "path": "C:\\Users\\Ayoub\\Documents\\IGL4\\Sem1\\AP\\TP\\rapport\\rapport.html"
}

Ran terminal command: @'
import importlib.util
for name in ['pypdf','PyPDF2','fitz','pdfplumber']:
 print(name, bool(importlib.util.find_spec(name)))
'@ | python -

J’ai repéré trois programmes C distincts : l’exercice de répartition générale, puis les deux variantes du produit matrice-vecteur. Je vais maintenant extraire les exigences précises des PDF et confronter les choix d’implémentation, les sorties et les mesures aux consignes, en signalant aussi les limites à reconnaître à l’oral.

Ran terminal command: @'
from pypdf import PdfReader
from pathlib import Path
root = Path(r'C:\Users\Ayoub\Documents\IGL4\Sem1\AP\TP')
out = Path(r'C:\Users\Ayoub\.copilot\session-state\5ee42ca3-e5e4-4fea-8c6b-1fb2afdaeddb\files')
out.mkdir(parents=True, exist_ok=True)
for name, dest in [('TP - Enonce  - MPI scatterV et GatherV.pdf','scatter_enonce.txt'), ('TP MPI PMV.pdf','pmv_enonce.txt'), ('rapport\Rapport_TP_MPI.pdf','rapport_pdf.txt')]:
    reader = PdfReader(str(root / name))
    text = '\n\n'.join(f'===== PAGE {i+1} =====\n{page.extract_text() or ""}' for i, page in enumerate(reader.pages))
    (out / dest).write_text(text, encoding='utf-8')
    print(f'{name}: {len(reader.pages)} pages, {len(text)} chars -> {dest}')
'@ | python -

Read 
Completed with input: {
  "path": "C:\\Users\\Ayoub\\.copilot\\session-state\\5ee42ca3-e5e4-4fea-8c6b-1fb2afdaeddb\\files\\scatter_enonce.txt"
}

Read 
Completed with input: {
  "path": "C:\\Users\\Ayoub\\.copilot\\session-state\\5ee42ca3-e5e4-4fea-8c6b-1fb2afdaeddb\\files\\pmv_enonce.txt"
}

Read 
Completed with input: {
  "path": "C:\\Users\\Ayoub\\Documents\\IGL4\\Sem1\\AP\\TP\\build.ps1"
}

Read 
Completed with input: {
  "path": "C:\\Users\\Ayoub\\Documents\\IGL4\\Sem1\\AP\\TP\\run.ps1"
}

Read 
Completed with input: {
  "path": "C:\\Users\\Ayoub\\Documents\\IGL4\\Sem1\\AP\\TP\\bench.ps1"
}

Read 
Completed with input: {
  "path": "C:\\Users\\Ayoub\\Documents\\IGL4\\Sem1\\AP\\TP\\results\\bench_local_20261124_095227.csv"
}

Read 
Completed with input: {
  "path": "C:\\Users\\Ayoub\\Documents\\IGL4\\Sem1\\AP\\TP\\results\\exemples\\pmv_lignes_n3_N7.txt"
}

Read 
Completed with input: {
  "path": "C:\\Users\\Ayoub\\Documents\\IGL4\\Sem1\\AP\\TP\\results\\exemples\\pmv_colonnes_n3_N7.txt"
}

Search for `^`

Read 
Completed with input: {
  "path": "C:\\Users\\Ayoub\\Documents\\IGL4\\Sem1\\AP\\TP\\scripts\\common.ps1"
}

Read 
Completed with input: {
  "path": "C:\\Users\\Ayoub\\Documents\\IGL4\\Sem1\\AP\\TP\\scripts\\plot_speedup.py"
}

Read 
Completed with input: {
  "path": "C:\\Users\\Ayoub\\Documents\\IGL4\\Sem1\\AP\\TP\\deploy.ps1"
}

Read 
Completed with input: {
  "path": "C:\\Users\\Ayoub\\Documents\\IGL4\\Sem1\\AP\\TP\\hosts.txt"
}

Search for `^`

Read , lines 1 to 120
Completed with input: {
  "path": "C:\\Users\\Ayoub\\Documents\\IGL4\\Sem1\\AP\\TP\\scripts\\make_report.py",
  "view_range": [
    1,
    120
  ]
}

Search for `int main|MPI_Init|MPI_Comm_rank|MPI_Comm_size|calculer_repartition|MPI_Scatte...`

Search for `MPI_Init|MPI_Comm_rank|MPI_Comm_size|MPI_Scatterv|MPI_Bcast|MPI_Gatherv|MPI_R...`

Ran terminal command: $exe = Join-Path (Get-Command mpiexec.exe -ErrorAction Stop).Source 'x'; Write-Output $exe
Tool execution failed with exit code 1

Read , lines 120 to 300
Completed with input: {
  "path": "C:\\Users\\Ayoub\\Documents\\IGL4\\Sem1\\AP\\TP\\scripts\\make_report.py",
  "view_range": [
    120,
    300
  ]
}

Read 
Completed with input: {
  "path": "C:\\Users\\Ayoub\\Documents\\IGL4\\Sem1\\AP\\TP\\setup-node.ps1"
}

Ran terminal command: $mpi = 'C:\Program Files\Microsoft MPI\Bin\mpiexec.exe'; if (Test-Path $mpi) { Write-Output "MS-MPI found: $mpi"; & $mpi -n 4 .\bin\tpScatter.exe 3; & $mpi -n 4 .\bin\pmv_lignes.exe 2; & $mpi -n 4 .\bin\pmv_colonnes.exe 2; & $mpi -n 4 .\bin\pmv_colonnes.exe 2 1 vector } else { Write-Output 'MS-MPI mpiexec not found at the standard install path.' }

Ran terminal command: $base = 'C:\Users\Ayoub\.copilot\session-state\5ee42ca3-e5e4-4fea-8c6b-1fb2afdaeddb\files'; Remove-Item -LiteralPath (Join-Path $base 'scatter_enonce.txt'), (Join-Path $base 'pmv_enonce.txt'), (Join-Path $base 'rapport_pdf.txt') -ErrorAction SilentlyContinue; Get-ChildItem -LiteralPath $base -Force

# Analyse du TP MPI

J’ai comparé les deux énoncés avec les sources, les scripts, les exemples de sortie et les mesures déjà présentes dans le dossier. Le projet contient **deux exercices liés mais distincts** :

1. distribuer et transformer un tableau avec `Scatterv`, `Bcast`, `Gatherv` et `Reduce` ;
2. calculer \(Y=A\times X\) selon deux répartitions — par lignes ou par colonnes.

Les références principales sont l’`énoncé Scatterv/Gatherv`, l’`énoncé PMV`, le `code Scatterv/Gatherv`, le `code PMV par lignes`, le `code PMV par colonnes` et les `fonctions communes`.

## 1. Les notions MPI à savoir expliquer

- **MPI** est une interface de programmation pour faire communiquer plusieurs processus. Ici, les programmes sont en C et utilisent MS-MPI.
- Un **processus** est une instance du programme. `MPI_Comm_rank` lui donne son rang, généralement de `0` à `P-1`. Le rang `0`, défini ici comme `MAITRE`, possède les données initiales et récupère les résultats.
- `MPI_COMM_WORLD` est le communicateur contenant tous les processus lancés par `mpiexec -n P`.
- Une **communication collective** implique tous les processus de ce communicateur. Ils doivent appeler les mêmes collectives, dans le même ordre. Les données envoyées ou reçues varient toutefois selon la fonction.
- **`MPI_Scatterv`** distribue depuis le maître des portions dont la taille peut varier d’un processus à l’autre. Le `v` signifie que les tailles sont variables.
- **`MPI_Bcast`** diffuse une même donnée du maître vers tous les processus.
- **`MPI_Gatherv`** rassemble au maître des portions variables venant des processus.
- **`MPI_Reduce`** combine les données de tous les processus avec une opération, par exemple `MPI_SUM` ou `MPI_MAX`. Seul le processus racine reçoit le résultat final.
- Les tableaux **`counts`** et **`displs`** décrivent les tailles et les positions des portions. Les déplacements sont exprimés en unités du type MPI utilisé, pas en octets — ou plus précisément en unités de son *extent* pour un type dérivé.

À distinguer : `MPI_Barrier` synchronise les processus, mais ne distribue pas de données. Le code de l’exercice Scatterv utilise aussi un `MPI_Send`/`MPI_Recv` pour ordonner l’affichage des traces ; ce n’est pas le mécanisme de distribution du tableau.

## 2. Équilibrer correctement les données

Pour `N` éléments et `P` processus, on pose :

```text
base = N / P
reste = N % P
```

Les `reste` premiers processus reçoivent `base + 1` éléments ; les autres en reçoivent `base`. L’écart maximal est donc un élément, et le total distribué reste exactement `N`.

**Attention : l’énoncé Scatterv contient une formule erronée** : il dit que les premiers processus reçoivent `N/P + reste`. Pour `N=10` et `P=4`, cela distribuerait 12 éléments. Le code applique la formule correcte, `base + 1`, dans `le calcul de répartition` et dans l’`helper partagé`.

Exemple `N=10`, `P=4` :

```text
counts = [3, 3, 2, 2]
displs = [0, 3, 6, 8]
```

`displs` indique le premier indice global de chaque portion. Cette méthode fonctionne aussi si `P>N` : certains processus reçoivent zéro élément.

## 3. Exercice 1 : `Scatterv`, traitement, `Gatherv`, `Reduce`

L’énoncé demande de partir de `A=[1, 2, ..., N]`, de diffuser un facteur, de multiplier chaque élément, de rassembler le tableau transformé et d’en calculer la somme. Le programme correspondant est `tpScatter.c`.

### Déroulement du code

1. **Démarrage et rangs** — `MPI_Init`, `MPI_Comm_rank` et `MPI_Comm_size` initialisent MPI et déterminent le rang local ainsi que le nombre total de processus.
2. **Arguments** — le programme lit `N`, puis le facteur facultatif, qui vaut `2` par défaut. Il vérifie que `N>0`.
3. **Répartition** — chaque processus calcule les mêmes `counts` et `displs`. Comme la règle est déterministe, il n’est pas nécessaire de transmettre ces tableaux.
4. **Données initiales** — le maître crée `A=[1..N]`, lit le facteur et, si le tableau est petit, l’affiche.
5. **Synchronisation et chronométrage** — une barrière marque le début de la partie mesurée.
6. **Distribution — `MPI_Scatterv`** : chaque processus reçoit sa portion dans `Aloc`. Le maître fournit `A`, `counts` et `displs`.
7. **Diffusion — `MPI_Bcast`** : le facteur, lu par le maître, est envoyé à tous.
8. **Calcul local** — chaque processus multiplie ses éléments et calcule aussi une somme partielle `somme_loc`.
9. **Trace ordonnée** — chaque processus prépare une ligne indiquant son rang, sa machine, ses indices et sa somme locale. Les autres processus l’envoient au maître par `MPI_Send`, qui les affiche dans l’ordre des rangs.
10. **Rassemblement — `MPI_Gatherv`** : les portions transformées sont replacées dans le tableau complet `A` sur le maître.
11. **Somme globale — `MPI_Reduce`** : les sommes locales sont combinées avec `MPI_SUM`.
12. **Vérification** — le programme compare cette somme à la valeur attendue, `facteur × N × (N+1) / 2`, puis libère la mémoire et appelle `MPI_Finalize`.

Pour `N=10`, `P=4`, facteur `4`, les portions sont de tailles `3, 3, 2, 2`. Le tableau final est `[4, 8, ..., 40]` et la somme vaut `220`.

## 4. Le problème mathématique PMV

On veut calculer le produit d’une matrice carrée par un vecteur :

\[
Y_i=\sum_{j=0}^{N-1} A_{i,j}X_j,\quad 0\le i<N.
\]

`A` contient donc \(N^2\) entiers ; `X` et `Y` contiennent chacun `N` éléments. L’énoncé PMV demande deux décompositions différentes, l’initialisation de `A` et `X` sur le maître, la diffusion du vecteur complet, des communications collectives, une comparaison au résultat séquentiel et des courbes d’accélération selon `N` et `P`.

### Fonctions partagées

Le `header commun` évite de répéter plusieurs opérations :

- `pmv_repartition` calcule le nombre d’unités attribuées et leur indice de départ.
- `pmv_initialiser` produit les mêmes valeurs reproductibles dans les deux programmes, avec une graine fixe et des valeurs entre `-9` et `9`.
- `pmv_sequentiel` calcule la référence \(Y\) sur le maître.
- `pmv_lire_args` lit `N` et le nombre de répétitions ; le contrôle de \(N^2\) limite les décomptes MPI à des valeurs représentables en `int`.
- `pmv_afficher_placement` rassemble les noms des machines et affiche combien de lignes ou colonnes chaque rang traite.
- `pmv_resultat` imprime les temps, les accélérations, la vérification et une ligne CSV destinée au benchmark.

Le code stocke la matrice en **ordre ligne par ligne** dans le cas initial : les éléments d’une ligne sont voisins en mémoire. Les résultats utilisent `long long`, notamment pour accumuler les produits sans déborder.

## 5. Cas 1 PMV : découpage en blocs de lignes

L’implémentation est dans `pmv_lignes.c`.

### Déroulement du code

1. MPI est initialisé, puis le processus récupère son rang et `P`. Les arguments sont validés.
2. Le programme calcule le nombre de lignes et la première ligne de chaque processus.
3. Il convertit ces quantités pour distribuer la matrice : un processus recevant `r` lignes reçoit `r*N` entiers. Ainsi, pour les lignes, `counts[r] = nb_lignes[r]*N` et `displs[r] = debut_ligne[r]*N`.
4. Seul le maître alloue et initialise la matrice et le vecteur. Il calcule ensuite le résultat séquentiel de référence.
5. `pmv_barriere_douce` permet aux autres processus d’attendre sans rester en attente active pendant le calcul séquentiel : ils utilisent `MPI_Ibarrier`, testent l’état avec `MPI_Test` et dorment brièvement.
6. Pour chaque répétition, `MPI_Barrier` synchronise le départ du calcul mesuré.
7. `MPI_Scatterv` distribue des blocs de lignes contiguës, puis `MPI_Bcast` envoie le vecteur `X` complet à tous.
8. Chaque processus calcule un résultat partiel contenant uniquement les lignes qui lui sont attribuées. Une ligne produit une seule valeur `Ypart[i]`.
9. `MPI_Gatherv` rassemble ces parties dans `Y` sur le maître ; les comptes et déplacements sont alors en **unités de lignes**, car les éléments reçus sont des `long long`.
10. Le maître compare `Y` à la référence séquentielle avec `memcmp`, affiche éventuellement les données, puis produit la ligne de résultat.

La sortie d’exemple `N=7, P=3` montre `3, 2, 2` lignes attribuées aux rangs. C’est équilibré et couvre exactement les sept lignes.

## 6. Cas 2 PMV : découpage en blocs de colonnes

L’implémentation est dans `pmv_colonnes.c`. La différence mathématique essentielle est que chaque processus calcule un vecteur partiel de taille `N` :

\[
Y^{(r)}=\sum_{j\in\text{colonnes du processus }r} A[:,j]X_j,
\qquad Y=\sum_r Y^{(r)}.
\]

### Déroulement du calcul

1. Les colonnes sont réparties avec le même principe d’équilibrage que les lignes.
2. Le maître initialise les données et calcule la référence séquentielle.
3. Chaque processus reçoit ses colonnes et le vecteur complet `X`, comme le demande l’énoncé.
4. `Ypart` est remis à zéro avant chaque répétition.
5. Pour chaque colonne locale, le processus récupère le bon élément de `X` avec l’indice global `debut_col[rang]+c`, puis ajoute cette colonne pondérée à toutes les composantes de `Ypart`.
6. `MPI_Reduce` avec `MPI_SUM` additionne les vecteurs partiels et produit `Y` sur le maître.
7. Le résultat parallèle est comparé au résultat séquentiel.

Le vecteur entier est bien diffusé, mais chaque rang n’utilise réellement que les composantes correspondant à ses colonnes. Cette diffusion est donc redondante du point de vue du calcul, mais respecte l’exigence de l’énoncé.

### Les deux modes de distribution des colonnes

Une colonne n’est pas contiguë lorsque la matrice est stockée par lignes. Le programme propose donc deux moyens de traiter ce problème :

- **Mode par défaut : transposition par tuiles.** Le maître transpose la matrice en blocs de `64×64` avant les mesures. Les colonnes deviennent des blocs contigus ; un `MPI_Scatterv` ordinaire avec `MPI_INT` suffit.
- **Mode `vector` : type dérivé MPI.** `MPI_Type_vector(N, 1, N, MPI_INT, ...)` décrit une colonne : un entier par ligne, avec un saut de `N` entiers entre deux éléments. `MPI_Type_create_resized` réduit ensuite l’extent à un entier pour que les déplacements de `MPI_Scatterv` désignent les colonnes successives. Le processus receveur stocke son bloc de façon contiguë.

Ce mode illustre un concept MPI avancé, mais peut être plus lent : le maître doit parcourir la matrice avec des accès espacés, moins favorables au cache. Le rapport observe cette différence dans les mesures.

## 7. Architecture générale du dossier

- `build.ps1` compile les trois programmes avec GCC et MS-MPI.
- `run.ps1` choisit le programme et le nombre de processus, en local ou en mode cluster.
- `bench.ps1` exécute les mesures pour les variantes, selon plusieurs tailles de matrice ou nombres de processus.
- `plot_speedup.py` produit les courbes à partir du CSV.
- Le `README du projet` et le `guide de démonstration` décrivent les commandes et le déploiement.
- En mode cluster, `mpiexec` contacte le service `smpd` des machines ; les processus MPI échangent ensuite les données sur le réseau. `hosts.txt` configure les machines et leur nombre de processus.

Le cluster est donc **prévu par les scripts**, mais les mesures du CSV présent sont locales. Le guide de démonstration décrit un problème cluster à deux PC qui n’était pas résolu ; il faut éviter de présenter ces mesures comme une validation distribuée. Pour un lancement local, les exemples documentés sont `.\run.ps1 pmv_lignes -Np 3 7` et `.\run.ps1 pmv_colonnes -Np 3 7`.

## 8. Mesures et interprétation

Le programme calcule deux accélérations :

\[
S_{\mathrm{total}}=\frac{T_{\mathrm{seq}}}{T_{\mathrm{par}}}
\quad\text{et}\quad
S_{\mathrm{calcul}}=\frac{T_{\mathrm{seq}}}{T_{\mathrm{calc}}}.
\]

- **`Tpar`** comprend la distribution, le calcul et le rassemblement du résultat.
- **`Tcalc`** correspond au temps de calcul local le plus lent parmi les processus ; un `MPI_Reduce` avec `MPI_MAX` le détermine.
- Pour chaque répétition, le code conserve le meilleur temps mesuré.

Dans le CSV existant, pour `N=4000`, `P=4`, la version lignes donne environ `15,0 ms` au total contre `9,0 ms` séquentiellement : accélération totale d’environ `0,60`. Le calcul seul accélère d’environ `2,12`. Les colonnes par défaut donnent environ `0,54` au total ; le mode `vector`, environ `0,06`, principalement à cause de sa distribution.

C’est cohérent avec le coût du PMV : le calcul est de l’ordre de \(N^2\), mais la matrice doit aussi être distribuée depuis le maître. Par conséquent, une bonne accélération du **calcul seul** ne garantit pas une bonne accélération de bout en bout. Sur la machine décrite dans le rapport, les quatre processus logiques ne correspondent qu’à deux cœurs physiques, ce qui limite le gain au-delà de deux processus.

## 9. Points à ne pas surinterpréter à l’oral

- **Les petits `N` ne donnent pas des mesures fiables.** J’ai vérifié le cas `P>N` : les trois variantes produisent le bon résultat, y compris les rangs recevant zéro donnée. Mais pour des très petits calculs, le temps séquentiel peut s’arrondir à zéro et le calcul du ratio afficher `NaN`. Ce n’est pas un échec du calcul ; c’est une limite de mesure.
- **L’affichage des plages vides est maladroit.** Un rang qui reçoit zéro élément peut afficher une plage telle que `3..2`. Cela signifie simplement qu’il n’a aucun indice à traiter.
- **La transposition du mode colonnes par défaut est hors du temps mesuré.** Elle est faite avant la boucle de mesures. Pour comparer le coût d’une seule exécution de bout en bout, il faudrait aussi compter ce prétraitement.
- **Le nombre de répétitions indiqué dans les documents n’est pas uniforme.** Le rapport PDF annonce 10 répétitions, alors que le script a une valeur par défaut de 3 et que le guide suggère notamment 5. Pour défendre les chiffres, indiquez la commande et le `-Reps` réellement utilisés, plutôt que de reprendre le nombre du rapport sans le vérifier.
- Dans les scripts, le nombre de processus par défaut vient de `ProcessorCount`, donc du nombre de processeurs **logiques**, pas nécessairement du nombre de cœurs physiques. C’est à garder en tête pour commenter les courbes.

### Résumé oral en une phrase

> « Dans les deux exercices, le rang 0 prépare les données, `Scatterv` répartit des portions équilibrées, `Bcast` diffuse les paramètres communs, puis chaque processus calcule localement. Pour le PMV par lignes, les résultats partiels sont des segments finaux de `Y` rassemblés par `Gatherv`; par colonnes, chaque processus construit un vecteur partiel complet, et `Reduce(SUM)` les additionne. On compare ensuite au calcul séquentiel, et les mesures montrent que les communications peuvent dépasser le gain du calcul parallèle. »