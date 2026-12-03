# Guide d'explication ligne par ligne des solutions MPI

Ce guide suit le code présent dans `src/`. Il explique les deux exercices :

1. le tableau `A = [1, 2, ..., N]`, son équilibrage, sa transformation et sa somme ;
2. le produit matrice-vecteur `Y = A x X`, avec un découpage par lignes puis par colonnes.

Les sections suivent l'ordre d'exécution des fichiers. Les instructions sont expliquées individuellement ou par petits groupes cohérents ; les commentaires, accolades et lignes vides sont expliqués avec le bloc auquel ils appartiennent.

Fichiers utilisés :

- [`tpScatter.c`](./src/tpScatter.c) : exercice tableau, `Scatterv`, `Bcast`, `Gatherv` et `Reduce`.
- [`pmv_common.h`](./src/pmv_common.h) : fonctions partagées par les programmes PMV.
- [`pmv_lignes.c`](./src/pmv_lignes.c) : PMV distribué par blocs de lignes.
- [`pmv_colonnes.c`](./src/pmv_colonnes.c) : PMV distribué par blocs de colonnes, avec deux variantes d'envoi.

## 1. Modèle MPI et vocabulaire indispensable

### 1.1 Processus, rang et communicateur

`mpiexec -n P programme ...` lance `P` instances du programme. Chaque instance exécute le même code, mais connaît un rang différent :

- le rang `0`, appelé ici `MAITRE`, possède les données complètes à l'initialisation et reçoit les résultats finaux ;
- les rangs `1` à `P-1` sont des travailleurs, même si le rang 0 participe lui aussi aux calculs ;
- `MPI_COMM_WORLD` est le communicateur qui contient tous les processus du lancement.

Les appels suivants établissent cette information :

```c
MPI_Init(&argc, &argv);
MPI_Comm_rank(MPI_COMM_WORLD, &rang);
MPI_Comm_size(MPI_COMM_WORLD, &p);
```

`MPI_Init` initialise la bibliothèque MPI et lui transmet les arguments du programme. `MPI_Comm_rank` obtient le rang local. `MPI_Comm_size` obtient le nombre de processus. Ces valeurs doivent être demandées par chaque processus.

### 1.2 Communications collectives

Une collective est appelée par tous les processus du communicateur, dans le même ordre. Si un processus omet une collective ou en appelle une autre à sa place, le programme peut rester bloqué.

| Fonction | Rôle dans ce TP |
|---|---|
| `MPI_Barrier` | Attendre que tous les processus atteignent le point de synchronisation. Ne transporte pas le tableau de travail. |
| `MPI_Scatterv` | Distribuer depuis un processus racine des portions de tailles éventuellement différentes. |
| `MPI_Bcast` | Envoyer la même donnée du processus racine à tous les membres du communicateur. |
| `MPI_Gatherv` | Rassembler des portions de tailles éventuellement différentes sur le processus racine. |
| `MPI_Reduce` | Combiner des valeurs provenant de tous les processus, par exemple avec `MPI_SUM` ou `MPI_MAX`. Le résultat utile est obtenu au processus racine. |
| `MPI_Gather` | Rassembler des blocs de même taille ; le programme PMV l'utilise pour les noms des machines, pas pour le résultat mathématique. |

Le suffixe `v` dans `Scatterv` et `Gatherv` indique que les nombres d'éléments peuvent varier d'un rang à l'autre. Avec les versions simples `Scatter` et `Gather`, chaque rang doit recevoir ou envoyer la même quantité.

### 1.3 `counts`, `displs` et les types MPI

Dans `MPI_Scatterv`, `counts[r]` est le nombre d'éléments envoyés au rang `r`, et `displs[r]` est le déplacement à partir du début du tampon source. `MPI_Gatherv` utilise le même principe pour placer les contributions dans le tampon de réception.

Les déplacements ne sont pas exprimés en octets. Ils sont exprimés en unités du type MPI transmis ; pour un type dérivé, le déplacement se base sur l'extent de ce type. Cette distinction est importante dans la variante `MPI_Type_vector` du programme par colonnes.

Le processus racine fournit le tampon source de `Scatterv` ou le tampon destination de `Gatherv`. Les arguments du tampon qui ne sont pas utilisés par un rang non racine ne sont pas sa source de données effective.

## 2. Équilibrage de charge commun aux exercices

Pour répartir `N` éléments sur `P` processus :

```text
base  = N / P
reste = N % P
```

Les `reste` premiers rangs reçoivent `base + 1` éléments ; les autres reçoivent `base`. Le nombre total est exactement `N` et le plus grand bloc ne dépasse le plus petit que d'un élément.

Exemple pour `N=10`, `P=4` :

```text
rang       0  1  2  3
counts     3  3  2  2
displs     0  3  6  8
```

**Correction importante de l'énoncé Scatterv :** il indique que les « reste premiers » reçoivent `N/P + reste`. Cette formule ne convient pas : dans l'exemple ci-dessus elle distribuerait 12 valeurs au lieu de 10. Les sources utilisent bien la formule correcte `base + 1`.

Si `P>N`, certains rangs ont `counts[r]=0`. Les collectives restent valides : ces rangs ne traitent aucun élément. Les allocations locales réservent tout de même un petit tampon dans plusieurs programmes afin d'éviter de dépendre d'une allocation de taille nulle.

---

# Partie I — Tableau, `Scatterv`, `Bcast`, `Gatherv` et `Reduce`

Fichier étudié : `src/tpScatter.c`.

## 3. En-tête, bibliothèques et constantes

### Commentaire descriptif initial

Le commentaire de tête annonce le déroulement voulu : distribuer `A=[1..N]`, diffuser `facteur`, multiplier localement, rassembler le tableau et calculer la somme. La forme de lancement est `mpiexec -n P tpScatter.exe N [facteur]`.

### Directives `#include`

- `#include <mpi.h>` donne les déclarations MPI : `MPI_Init`, `MPI_Scatterv`, les types MPI, etc.
- `#include <stdio.h>` est nécessaire à `printf`, `fprintf` et `snprintf`.
- `#include <stdlib.h>` fournit notamment `malloc`, `free`, `atoi` et `atoll`.

### Constantes

- `MAITRE` vaut `0` : tous les appels collectifs utilisent le rang 0 comme racine.
- `AFFICHAGE_MAX` vaut `100` : le programme n'affiche pas un million d'éléments dans le terminal ; au-delà de cette limite, il affiche surtout la répartition, la somme et le temps.

## 4. Fonction `calculer_repartition`

Cette fonction construit deux tableaux de taille `p` :

```c
static void calculer_repartition(int n, int p, int *counts, int *displs)
```

- `n` est le nombre global d'éléments ;
- `p` est le nombre de processus ;
- `counts` reçoit le nombre d'éléments pour chaque rang ;
- `displs` reçoit l'indice de départ de chaque portion.

`static` limite la visibilité de la fonction au fichier C.

La ligne qui calcule `base`, `reste` et `offset` initialise :

- `base = n / p`, division entière ;
- `reste = n % p`, le nombre d'éléments à distribuer en plus ;
- `offset = 0`, le premier indice disponible.

La boucle `for` visite chaque rang `i` de `0` à `p-1` :

1. `counts[i] = base + (i < reste ? 1 : 0)` ajoute un élément aux `reste` premiers rangs ;
2. `displs[i] = offset` enregistre l'indice de départ de leur portion ;
3. `offset += counts[i]` déplace l'indice après la portion courante.

À la fin, les portions sont contiguës, sans trou ni chevauchement. Par exemple avec `N=10`, `P=4`, la boucle construit successivement les départs `0`, `3`, `6`, `8`.

## 5. Fonction `afficher`

```c
static void afficher(const char *titre, const long long *t, int n)
```

Elle reçoit un titre, un tableau de `long long` et sa taille. Le premier `printf` ouvre l'affichage par `titre [` ; la boucle affiche les nombres en séparant les éléments par un espace, mais pas avant le premier ; le dernier `printf` ferme le crochet et passe à la ligne.

L'expression `i ? " " : ""` est un opérateur conditionnel : pour `i=0`, le séparateur est vide ; ensuite, il vaut un espace. `%lld` correspond à `long long`.

## 6. Début de `main` : initialiser MPI et valider les entrées

```c
int rang, p, lg_nom;
char nom_machine[MPI_MAX_PROCESSOR_NAME];
```

`rang` et `p` décrivent le processus. `lg_nom` reçoit la longueur du nom de machine. Le tableau `nom_machine` est suffisamment grand selon la constante MPI.

`MPI_Init`, `MPI_Comm_rank` et `MPI_Comm_size` initialisent MPI et déterminent l'identité de chaque processus. `MPI_Get_processor_name` obtient ensuite le nom de la machine ; il servira uniquement à rendre la trace plus informative.

### Validation des arguments

Le programme exige au moins un argument après le nom de l'exécutable : `N`.

- Si `argc < 2`, seul le rang maître écrit le message d'utilisation sur `stderr`.
- Tous les processus appellent ensuite `MPI_Finalize` avant de retourner avec le code `1`.
- `atoi(argv[1])` convertit l'argument en entier.
- Si `n <= 0`, le rang maître écrit une erreur, puis tous les processus finalisent et retournent `1`.

`argv[0]` est le nom de l'exécutable ; les arguments suivants commencent à `argv[1]`. Le facteur est facultatif et sera lu par le maître plus tard.

## 7. Créer les tableaux de répartition

Chaque processus alloue `counts` et `displs`, deux tableaux de `p` entiers. Il appelle ensuite `calculer_repartition`.

La répartition est déterministe : chaque processus reçoit les mêmes paramètres `n` et `p`, et exécute le même algorithme. Il n'est donc pas nécessaire de diffuser `counts` et `displs`. Cela ne veut pas dire que `Scatterv` n'en a pas besoin : chaque processus en possède simplement une copie cohérente.

## 8. Initialisation maître de `A` et du facteur

```c
long long *A = NULL;
long long facteur = 0;
```

`A` est initialisé à `NULL` car seul le maître doit posséder le tableau complet avant la distribution. Les autres processus n'ont pas besoin de cette copie globale.

Dans le bloc `if (rang == MAITRE)` :

1. le maître alloue `n` éléments `long long` ;
2. la boucle remplit `A[i] = i + 1`, ce qui donne `[1, 2, ..., N]` ;
3. `atoll(argv[2])` lit le facteur si un argument correspondant existe, sinon le facteur vaut `2` ;
4. un résumé `N`, `P` et `facteur` est affiché ;
5. le tableau initial est affiché seulement si `n <= AFFICHAGE_MAX`.

Le type `long long` permet à la fois de représenter les valeurs transformées et d'accumuler des sommes plus grandes qu'un `int`.

## 9. Barrière et chronométrage

`MPI_Barrier(MPI_COMM_WORLD)` oblige tous les processus à atteindre ce point avant de commencer la partie chronométrée. `MPI_Wtime()` renvoie une horloge en secondes ; la valeur `t0` servira de début de mesure.

La barrière rend le départ plus comparable entre les rangs, mais ne rend pas les durées parfaitement déterministes : le système d'exploitation, le runtime MPI et les autres processus peuvent encore influencer le temps.

## 10. Étape 1 — distribution avec `MPI_Scatterv`

`nloc = counts[rang]` donne la taille du bloc local.

Le tampon `Aloc` est réservé pour `nloc` valeurs. Quand `nloc=0`, l'expression réserve un élément plutôt qu'une allocation de zéro octet ; le compte MPI reste bien zéro.

```c
MPI_Scatterv(A, counts, displs, MPI_LONG_LONG,
             Aloc, nloc, MPI_LONG_LONG, MAITRE, MPI_COMM_WORLD);
```

Interprétation des arguments :

1. `A` : tampon complet sur le maître ;
2. `counts` : nombre de `long long` destinés à chaque rang ;
3. `displs` : indices de départ dans `A` ;
4. `MPI_LONG_LONG` : type MPI des valeurs envoyées ;
5. `Aloc` : destination locale ;
6. `nloc` : nombre reçu par ce processus ;
7. `MPI_LONG_LONG` : type reçu ;
8. `MAITRE` : racine ;
9. `MPI_COMM_WORLD` : ensemble des participants.

Les arguments significatifs pour l'envoi global sont ceux du maître. Chaque rang reçoit son bloc et l'enregistre dans son `Aloc`.

## 11. Étape 2 — diffusion de `facteur`

```c
MPI_Bcast(&facteur, 1, MPI_LONG_LONG, MAITRE, MPI_COMM_WORLD);
```

Le maître fournit la valeur de `facteur`, et la collective la copie vers tous les processus. Le premier argument est une adresse car MPI a besoin de l'emplacement mémoire de la donnée. La quantité est `1`, et le type est `MPI_LONG_LONG`.

Avant le `Bcast`, seul le maître a une valeur utile de `facteur`. Après son retour, chaque processus participant possède la même valeur.

## 12. Étape 3 — traitement local et somme partielle

Chaque processus initialise `somme_loc` à zéro. La boucle ne parcourt que les `nloc` éléments reçus :

```c
Aloc[i] *= facteur;
somme_loc += Aloc[i];
```

La première instruction transforme l'élément local. La seconde accumule la valeur transformée. La somme calculée ici est partielle : elle ne concerne que le bloc du processus courant.

Le maître traite lui aussi son propre bloc, comme n'importe quel autre rang.

## 13. Trace des processus avec `MPI_Send` et `MPI_Recv`

Le bloc local construit une chaîne contenant le rang, le nom de machine, le nombre d'éléments, la plage d'indices et la somme locale.

- `snprintf` construit la ligne dans un tampon limité à 256 caractères, ce qui empêche d'écrire au-delà de ce tampon.
- Le maître affiche sa propre ligne, puis reçoit une ligne de chaque rang `1..p-1`.
- Chaque autre processus envoie sa ligne au maître avec `MPI_Send`.
- La balise `0` permet d'identifier le type de message ; tous ces messages utilisent le même communicateur.
- `MPI_STATUS_IGNORE` indique que le maître n'a pas besoin de conserver les détails du statut de réception.

Cette communication point-à-point sert à ordonner l'affichage. Elle ne remplace ni `Scatterv`, ni `Gatherv`, ni `Reduce`.

Si un rang reçoit zéro élément, il affiche une somme locale nulle. La plage produite par `displs[rang]` à `displs[rang]+nloc-1` peut alors ressembler à `3..2` : c'est une représentation un peu maladroite d'un bloc vide, pas une erreur dans la distribution.

## 14. Étape 4 — rassemblement avec `MPI_Gatherv`

```c
MPI_Gatherv(Aloc, nloc, MPI_LONG_LONG,
            A, counts, displs, MPI_LONG_LONG, MAITRE, MPI_COMM_WORLD);
```

Chaque processus envoie son bloc transformé depuis `Aloc`. Le maître reçoit les différentes quantités dans `A`, aux positions spécifiées par `counts` et `displs`. Comme la même répartition est utilisée qu'à l'envoi, les éléments reviennent à leur position globale.

Après la collective, le maître retrouve le tableau complet transformé. Les autres processus n'ont pas besoin de recevoir ce tableau global.

## 15. Étape 5 — somme globale avec `MPI_Reduce`

```c
long long somme = 0;
MPI_Reduce(&somme_loc, &somme, 1, MPI_LONG_LONG,
           MPI_SUM, MAITRE, MPI_COMM_WORLD);
```

Chaque rang fournit sa `somme_loc`. `MPI_SUM` additionne les contributions et place le résultat final dans `somme` sur le maître. Les tampons de réception des rangs non racines ne sont pas utilisés comme résultat.

Le programme arrête ensuite le chronomètre. Sur le maître, il affiche le tableau si celui-ci est petit, puis compare la somme MPI à :

```text
facteur × (1 + 2 + ... + N)
= facteur × N × (N+1) / 2
```

Cette vérification est indépendante du calcul local : elle permet de détecter une portion oubliée, une erreur d'indice ou une mauvaise somme.

Enfin, le maître libère `A`, chaque processus libère son `Aloc`, ses tableaux de répartition, puis tous appellent `MPI_Finalize`.

---

# Partie II — Code commun aux deux solutions PMV

Fichier étudié : `src/pmv_common.h`.

## 16. Garde d'inclusion et bibliothèques

`#ifndef PMV_COMMON_H`, `#define PMV_COMMON_H` et le `#endif` final empêchent d'inclure plusieurs fois le contenu du header dans une même unité de compilation.

- `mpi.h` donne accès aux types et fonctions MPI.
- `stdio.h` fournit les fonctions d'affichage.
- `stdlib.h` fournit `malloc`, `free`, `atoi`, `rand` et `srand`.
- `string.h` fournit `memcmp`, `memset` et `strcmp`.

## 17. Pause portable entre Windows et les autres systèmes

Le bloc `#ifdef _WIN32` choisit l'implémentation selon la plateforme :

- sous Windows, le header `windows.h` est inclus et `pmv_dormir_ms(ms)` appelle `Sleep(ms)` ;
- ailleurs, le header `unistd.h` est inclus et la macro convertit les millisecondes en microsecondes pour appeler `usleep`.

Cette pause est utilisée par la barrière douce décrite plus bas.

## 18. Constantes PMV

- `MAITRE` reste le rang `0`.
- `GRAINE` vaut `42` et fixe le début de la séquence pseudo-aléatoire.
- `AFFICHAGE_MAX` vaut `10`, seuil plus petit que dans l'exercice du tableau, car l'affichage d'une matrice croît en \(N^2\).

## 19. `pmv_repartition`

Cette fonction applique le même équilibrage que dans l'exercice précédent, mais retourne des unités de travail génériques : lignes dans `pmv_lignes.c`, colonnes dans `pmv_colonnes.c`.

- `nb[i]` contient la quantité attribuée au rang `i` ;
- `debut[i]` contient l'indice de début ;
- `offset` avance à chaque itération ;
- les premiers `n % p` rangs reçoivent une unité supplémentaire.

Comme dans `tpScatter.c`, tous les processus recalculent cette répartition localement.

## 20. `pmv_initialiser`

`srand(GRAINE)` réinitialise le générateur pseudo-aléatoire à la même graine. Le maître remplit ensuite les \(N^2\) cases de `A` avec des valeurs `rand() % 19 - 9`, donc entre `-9` et `9`, puis les `N` cases de `X` de la même façon.

La graine fixe rend l'entrée reproductible pour une exécution avec le même environnement C. Les deux programmes PMV appellent cette fonction de la même manière, ce qui facilite la comparaison des résultats.

La boucle sur la matrice utilise `long long k` dans l'indice de parcours afin que le produit `n*n` ne soit pas calculé comme un petit entier signé dans la condition de boucle.

## 21. `pmv_sequentiel`

Cette fonction calcule une référence sans MPI :

1. la boucle extérieure parcourt toutes les lignes `i` ;
2. `A + (size_t)i*n` obtient l'adresse de la première case de la ligne `i` ;
3. `s` est remis à zéro pour chaque ligne ;
4. la boucle intérieure parcourt tous les `j` ;
5. chaque terme `A[i,j] * X[j]` est ajouté à `s` ;
6. le cast en `long long` est fait avant la multiplication, de sorte que l'accumulation se fasse dans ce type ;
7. la somme devient `Y[i]`.

Cette fonction est appelée uniquement sur le maître et sert à vérifier les deux résultats parallèles.

## 22. `pmv_afficher`

La fonction affiche `A` comme une matrice, puis `X` et `Y` comme des vecteurs. L'indexation `A[(size_t)i*n+j]` correspond au stockage par lignes. Les formats `%4d` et `%lld` réservent une largeur cohérente pour rendre les nombres lisibles.

L'affichage est protégé par `AFFICHAGE_MAX` dans les programmes appelants afin de ne pas produire une sortie gigantesque.

## 23. `pmv_barriere_douce`

Le maître mesure le calcul séquentiel avant le calcul parallèle. Pendant cette mesure, les autres processus doivent attendre. Une attente active en boucle occuperait inutilement du temps CPU.

La fonction :

1. déclare une requête MPI `req` ;
2. démarre une barrière non bloquante avec `MPI_Ibarrier` ;
3. teste l'avancement avec `MPI_Test` ;
4. tant que la barrière n'est pas terminée, appelle `pmv_dormir_ms(1)`.

Tous les processus appellent cette fonction. Le maître arrive à la barrière après avoir calculé sa référence ; les autres y attendent en dormant. Lorsque tous y sont arrivés, ils poursuivent.

## 24. `pmv_lire_args`

Les arguments attendus sont `N [repetitions]`. La fonction :

- vérifie que `N` est présent ;
- lit `N` avec `atoi` ;
- lit les répétitions si elles sont fournies, sinon en choisit une ;
- rejette `N<=0`, un nombre de répétitions non positif, ou un `N*N` supérieur à `2147483647`.

Le plafond protège les quantités et déplacements passés aux collectives MPI, qui sont ici de type `int`. Si l'entrée est invalide, le message d'erreur est imprimé par le maître seulement, puis la fonction renvoie `0`. Les appelants finalisent alors MPI et quittent le programme.

## 25. `pmv_afficher_placement`

Chaque rang récupère son nom de machine avec `MPI_Get_processor_name`. Le maître alloue un tampon assez grand pour `p` noms, puis `MPI_Gather` collecte des chaînes de taille fixe.

Le maître parcourt ensuite les rangs et affiche :

- son rang ;
- le nom de la machine ;
- le nombre de lignes ou colonnes ;
- les bornes globales du bloc.

Le `MPI_Gather` sert seulement au diagnostic de placement. Il n'intervient pas dans le résultat PMV ni dans les collectives de distribution des matrices.

## 26. `pmv_resultat`

La fonction affiche `Tseq`, `Tpar` et `Tcalc`, puis leurs rapports d'accélération. Elle imprime aussi `OK` ou `ERREUR` selon le résultat de comparaison.

La dernière ligne, au format `CSV;version;N;P;...`, est destinée au script de benchmark. Elle permet à `bench.ps1` de récupérer les mesures sans devoir analyser les autres lignes de texte.

---

# Partie III — PMV découpé par blocs de lignes

Fichier étudié : `src/pmv_lignes.c`.

## 27. Commentaire, header et démarrage

Le commentaire de tête précise le principe : chaque processus reçoit des lignes contiguës, calcule les composantes correspondantes de `Y`, et le maître rassemble les résultats.

`#include "pmv_common.h"` rend disponibles MPI et les fonctions PMV communes. `main` déclare le rang, le nombre de processus, `n` et le nombre de répétitions. Les trois appels MPI initiaux initialisent l'environnement et identifient le rang courant. `pmv_lire_args` valide la commande ; en cas d'échec, chaque rang finalise MPI puis retourne le code d'erreur.

## 28. Calcul des portions de matrice

Le programme alloue :

- `nb_lignes[r]`, nombre de lignes du rang `r` ;
- `debut_ligne[r]`, première ligne globale du rang `r` ;
- `counts[r]`, nombre d'entiers de matrice transmis à ce rang ;
- `displs[r]`, déplacement dans la matrice aplatie.

Après l'appel à `pmv_repartition`, la boucle convertit les unités « lignes » en unités « entiers » :

```c
counts[r] = nb_lignes[r] * n;
displs[r] = debut_ligne[r] * n;
```

Une ligne contient `n` entiers. Par exemple, pour `n=7`, un rang recevant deux lignes reçoit `14` entiers. `nloc` est ensuite la quantité de lignes attribuée au rang courant.

## 29. Allocation et calcul de référence sur le maître

`X` est alloué sur tous les processus, car tous le recevront via `MPI_Bcast`. `A`, `Y` et `Yseq` sont initialisés à `NULL` et alloués uniquement sur le maître :

- `A` contient la matrice complète initiale ;
- `Y` recevra le résultat parallèle assemblé ;
- `Yseq` stocke la référence séquentielle.

Dans le bloc maître, `pmv_initialiser` génère `A` et `X`. Le maître affiche le titre, puis exécute `pmv_sequentiel` `reps` fois. `MPI_Wtime` mesure uniquement cette fonction et `best` retient la durée la plus courte. Le résultat de référence demeure dans `Yseq`.

La mesure séquentielle est faite avant la barrière douce ; c'est pourquoi les autres processus attendent sans charger inutilement la machine.

## 30. Placement et tampons locaux

Après la barrière douce, `pmv_afficher_placement` rend visible la distribution prévue.

`Aloc` réserve de la mémoire pour `nloc` lignes complètes, soit `nloc*n` entiers. Si le rang n'a aucune ligne, une ligne de capacité est quand même réservée pour éviter une allocation de taille nulle ; le compte MPI de ce rang demeure zéro.

`Ypart` ne contient qu'une valeur par ligne locale. `tpar` et `tcalc` commencent à une grande valeur pour que la première mesure les remplace.

## 31. Boucle parallèle et synchronisation

Pour chaque répétition :

1. `MPI_Barrier` attend que tous les processus soient prêts ;
2. `MPI_Wtime` note le début du temps parallèle total ;
3. `MPI_Scatterv` distribue les lignes ;
4. `MPI_Bcast` diffuse `X` au complet.

Dans le `Scatterv`, les comptes et déplacements sont en `MPI_INT`, donc en entiers de matrice : `counts[r]` vaut `nb_lignes[r]*n` et `displs[r]` vaut `debut_ligne[r]*n`.

## 32. Calcul de `Ypart`

Le chronomètre local de calcul `tc` démarre après les communications d'entrée. Pour chaque ligne locale `i` :

1. `Aloc + (size_t)i*n` pointe sur le début de la ligne locale ;
2. `s` est remis à zéro ;
3. une boucle sur `j` calcule le produit scalaire entre cette ligne et `X` ;
4. `Ypart[i]` reçoit le résultat.

Le cast en `long long` précède la multiplication. Le temps `tc` s'arrête après le calcul des lignes locales ; il ne comprend donc pas `Scatterv`, `Bcast` ou `Gatherv`.

## 33. Rassemblement des sorties et temps mesurés

`MPI_Gatherv` rassemble `nloc` éléments `long long` par rang. Ici `nb_lignes` et `debut_ligne` sont exprimés en **lignes de résultat**, et non plus en entiers de matrice. Chaque rang écrit ses valeurs à la position des lignes qu'il vient de calculer.

Juste après `Gatherv`, `MPI_Wtime()-t0` donne le temps total de la répétition jusqu'au résultat rassemblé. Ensuite, `MPI_Reduce` avec `MPI_MAX` rassemble les temps de calcul local et donne au maître le temps du rang le plus lent.

Le programme conserve le meilleur temps total et le meilleur maximum de calcul rencontrés parmi les répétitions. Ces deux meilleurs temps peuvent provenir de répétitions différentes ; ils sont des indicateurs distincts.

## 34. Vérification finale et nettoyage

Sur le maître :

- `memcmp(Y, Yseq, n*sizeof(long long))` compare les représentations binaires des `n` résultats. Les valeurs sont des entiers déterministes, donc une égalité exacte est appropriée ;
- `pmv_afficher` affiche les données si `n` est petit ;
- `pmv_resultat` imprime les temps, la vérification et la ligne CSV ;
- `A`, `Y` et `Yseq` sont libérés.

Tous les rangs libèrent ensuite `X`, `Aloc`, `Ypart`, les tableaux de répartition et appellent `MPI_Finalize`.

---

# Partie IV — PMV découpé par blocs de colonnes

Fichier étudié : `src/pmv_colonnes.c`.

## 35. Particularité mathématique du découpage par colonnes

Avec les lignes, une ligne calcule directement une composante de `Y`. Avec les colonnes, un processus ne possède qu'une partie des colonnes : il ne peut donc pas terminer seul les composantes de `Y`.

Pour chaque colonne globale `j` qui lui appartient, le rang ajoute :

```text
A[i][j] × X[j]
```

à chaque composante `i` de son résultat local. Il calcule donc un vecteur partiel de taille `N`. Les vecteurs partiels sont ensuite additionnés avec `MPI_Reduce(MPI_SUM)`.

## 36. Transposition par tuiles

La fonction `transposer` prépare le stockage contigu utilisé par le mode par défaut :

- `B=64` définit la taille d'une tuile ;
- les boucles `ii` et `jj` parcourent les blocs de la matrice ;
- les boucles `i` et `j` parcourent les cases d'une tuile ;
- les conditions `i<n` et `j<n` traitent correctement les blocs incomplets en bord de matrice ;
- `At[j*n+i] = A[i*n+j]` écrit la transposée.

Une transposition naïve accèderait souvent à des positions mémoire éloignées. Les tuiles gardent les opérations voisines dans des zones mémoire de taille limitée, ce qui améliore généralement l'utilisation du cache.

## 37. Démarrage et choix du mode

La fonction `main` initialise MPI, récupère rang et nombre de processus, puis valide `N` et les répétitions comme la version lignes.

`mode_vector` est vrai uniquement si le troisième argument de programme vaut exactement `"vector"`. La commande est donc de la forme :

```text
mpiexec -n P pmv_colonnes.exe N [repetitions] [vector]
```

Sans `"vector"`, le programme choisit la représentation contiguë par colonnes après l'initialisation.

## 38. Répartition et tableaux `counts`/`displs`

`nb_col` et `debut_col` sont calculés avec `pmv_repartition`, exactement comme pour les lignes mais en unités de colonnes.

Pour le mode contigu, le programme convertit les colonnes en nombres d'entiers :

```c
counts[r] = nb_col[r] * n;
displs[r] = debut_col[r] * n;
```

Chaque colonne transposée contient `n` entiers consécutifs. Ainsi, `nb_col[r]` colonnes forment un bloc contigu de `nb_col[r]*n` entiers.

## 39. Création du type dérivé `colonne`

Les trois appels de création de type sont exécutés par tous les rangs, afin que le type local soit défini partout :

```c
MPI_Type_vector(n, 1, n, MPI_INT, &col_tmp);
MPI_Type_create_resized(col_tmp, 0, sizeof(int), &colonne);
MPI_Type_commit(&colonne);
MPI_Type_free(&col_tmp);
```

- `MPI_Type_vector(n, 1, n, MPI_INT, ...)` décrit `n` blocs, chacun de longueur `1` entier, espacés de `n` entiers. C'est la forme d'une colonne dans une matrice stockée par lignes.
- Un type dérivé possède une **signature** (les valeurs et types qu'il contient) et un **extent** (l'espacement utilisé lorsqu'on répète ce type).
- `MPI_Type_create_resized` conserve la colonne décrite mais fixe son extent à `sizeof(int)`. Les déplacements de `MPI_Scatterv` peuvent ainsi désigner les colonnes successives en unités d'entiers.
- `MPI_Type_commit` rend le type prêt à l'emploi dans les communications.
- Le type temporaire `col_tmp` peut être libéré après la création du type redimensionné.

Dans la variante `vector`, le nombre envoyé à chaque rang sera un nombre de **colonnes** (`nb_col[r]`) de type `colonne`. Le nombre reçu reste `nloc*n` éléments `MPI_INT`, car le tampon local est un bloc contigu de nombres ordinaires.

## 40. Initialisation, référence et stockage choisi

Comme dans la version lignes, chaque processus alloue `X`, mais seul le maître possède `A`, `Y` et `Yseq`.

Le maître :

1. alloue les trois tableaux ;
2. appelle `pmv_initialiser`, garantissant les mêmes entrées que la version lignes ;
3. calcule le résultat séquentiel et retient le meilleur temps ;
4. affiche éventuellement la matrice et la référence ;
5. en mode par défaut, alloue `At`, appelle `transposer`, libère l'ancien `A` puis fait pointer `A` vers la matrice transposée.

En mode `vector`, aucune transposition n'est faite : le `Scatterv` lira directement des colonnes non contiguës dans la matrice originale.

La référence séquentielle est calculée avant cette modification de stockage. Elle reçoit donc toujours la matrice originale dans le format attendu par `pmv_sequentiel`.

## 41. Tampons locaux et démarrage des répétitions

La barrière douce et l'affichage de placement fonctionnent comme dans la version lignes, mais les quantités affichées sont des colonnes.

`Aloc` est dimensionné pour `nloc` colonnes, chaque colonne contenant `n` entiers. `Ypart`, par contre, contient toujours `n` sommes partielles, même si le rang n'a aucune colonne : il doit pouvoir participer à la réduction de `N` valeurs.

Chaque répétition commence par une barrière MPI et le début du chronométrage.

## 42. Les deux appels possibles à `MPI_Scatterv`

Le `if (mode_vector)` choisit la méthode d'envoi :

### Mode `vector`

```c
MPI_Scatterv(A, nb_col, debut_col, colonne,
             Aloc, nloc * n, MPI_INT, MAITRE, MPI_COMM_WORLD);
```

Le maître envoie un nombre variable de colonnes décrites par le type dérivé. Les déplacements indiquent les colonnes de départ. Le tampon récepteur reçoit les entiers de ces colonnes sous forme contiguë.

### Mode par colonnes contiguës

```c
MPI_Scatterv(A, counts, displs, MPI_INT,
             Aloc, nloc * n, MPI_INT, MAITRE, MPI_COMM_WORLD);
```

Ici, le maître a déjà transposé la matrice : les blocs sont des plages contiguës ordinaires. Les comptes et déplacements sont directement en nombres d'entiers.

Après l'un ou l'autre `Scatterv`, `MPI_Bcast` diffuse le vecteur complet `X`. Dans les deux cas, `Aloc` est présenté au calcul sous la forme :

```text
Aloc[c*N + i] = valeur de la ligne i dans la colonne locale c
```

## 43. Calcul du vecteur partiel par colonnes

`memset` met `Ypart` à zéro au début de chaque répétition. Sans cette remise à zéro, les résultats des répétitions précédentes seraient ajoutés aux nouveaux.

La boucle `c` parcourt les colonnes locales :

- `Aloc + c*n` pointe sur la colonne locale `c` ;
- `X[debut_col[rang]+c]` sélectionne la composante de `X` correspondant à la colonne globale ;
- `xj` est de type `long long`, de sorte que le terme ajouté est calculé dans ce type ;
- la boucle `i` ajoute `col[i]*xj` à `Ypart[i]`.

À la fin, chaque `Ypart[i]` contient la somme des produits issus des colonnes détenues par ce rang, pour la ligne `i`.

## 44. Réduction des contributions et vérification

`MPI_Reduce(Ypart, Y, n, MPI_LONG_LONG, MPI_SUM, MAITRE, MPI_COMM_WORLD)` additionne les `n` composantes fournies par chaque rang. Le maître obtient le vecteur final `Y`.

Le temps total est pris après cette réduction de résultat, donc il inclut la distribution, la diffusion, le calcul et la réduction. Une seconde réduction calcule le maximum des temps locaux de calcul `tc`; elle sert à rapporter `Tcalc`.

Le maître compare ensuite `Y` à `Yseq` avec `memcmp`, affiche le vecteur parallèle si `N` est petit, imprime les métriques et libère ses tableaux. Tous les rangs libèrent le type MPI dérivé `colonne`, leurs tampons et leurs tableaux de répartition, puis finalisent MPI.

---

# Partie V — Lire les résultats et expliquer les choix

## 45. Différence entre les deux répartitions PMV

| Aspect | Découpage par lignes | Découpage par colonnes |
|---|---|---|
| Travail attribué | Un bloc de lignes de `A` | Un bloc de colonnes de `A` |
| Résultat local | Quelques composantes finales de `Y` | Un vecteur partiel de taille `N` |
| Collectif de sortie | `MPI_Gatherv` | `MPI_Reduce` avec `MPI_SUM` |
| Mémoire locale idéale | Lignes contiguës | Colonnes rendues contiguës, ou type dérivé |
| Effet si `P>N` | Certains rangs ont zéro ligne | Certains rangs ont zéro colonne mais contribuent un vecteur nul |

Le découpage par lignes est souvent plus direct : chaque ligne produit son résultat final. Le découpage par colonnes illustre naturellement la réduction d'un vecteur de contributions.

## 46. Comprendre les trois temps

- `Tseq` : durée du calcul séquentiel sur le maître.
- `Tpar` : durée parallèle totale mesurée dans la boucle. Elle inclut les communications nécessaires autour du calcul.
- `Tcalc` : maximum du calcul local entre les rangs, mesuré après les distributions d'entrée et avant le rassemblement.

Les accélérations sont :

```text
accélération totale = Tseq / Tpar
accélération calcul = Tseq / Tcalc
```

Une accélération totale inférieure à `1` signifie que l'exécution mesurée avec MPI a pris plus de temps que le calcul séquentiel. Ce n'est pas forcément un défaut du résultat parallèle : la distribution et les collectives ont un coût.

Dans la version colonnes par défaut, la transposition de la matrice se produit avant la boucle de chronométrage. `Tpar` ne comprend donc pas ce prétraitement. Il faut le préciser si l'on compare le coût d'une exécution complète depuis les données initiales.

Dans `tpScatter.c`, le temps est pris autour de la distribution, du calcul, de la trace ordonnée, du rassemblement et de la réduction. Il comprend donc également les messages `MPI_Send`/`MPI_Recv` et l'affichage des lignes de répartition ; ce temps illustre le chemin complet de l'exercice, mais ne mesure pas uniquement le coût des collectives mathématiques.

Pour les très petites tailles, les opérations peuvent durer moins que la résolution utile de la mesure. `Tseq` ou `Tcalc` peut alors s'afficher comme zéro et un ratio peut devenir `NaN`. Les performances se commentent avec des tailles assez grandes et plusieurs répétitions, et non avec ces mesures minuscules.

Enfin, les sources ne vérifient pas le résultat de chaque appel à `malloc`, et `atoi`/`atoll` ne distinguent pas toutes les entrées mal formées d'une valeur numérique. Les exemples et mesures du TP utilisent des paramètres valides ; pour un programme de production, il faudrait ajouter ces vérifications et traiter explicitement les échecs d'allocation.

## 47. Cas `P>N`

La répartition reste correcte lorsque certains rangs reçoivent zéro travail :

- dans l'exercice du tableau, `nloc=0`, les boucles locales ne font aucune itération, `Gatherv` reçoit zéro élément et la somme locale reste zéro ;
- pour les lignes, le `Scatterv` et le `Gatherv` du rang vide utilisent des comptes nuls ;
- pour les colonnes, un rang vide conserve `Ypart` à zéro et participe quand même à `MPI_Reduce`.

Cela permet au programme de rester valable pour un nombre quelconque de processus positif, y compris supérieur à `N`.

## 48. Commandes pour illustrer le code

Depuis le dossier du projet :

```powershell
.\build.ps1
.\run.ps1 tpScatter -Np 4 10 4
.\run.ps1 pmv_lignes -Np 3 7
.\run.ps1 pmv_colonnes -Np 3 7
.\run.ps1 pmv_colonnes -Np 3 7 1 vector
```

- La première commande compile les sources.
- La deuxième montre le tableau `[1..10]`, les portions `3,3,2,2`, le facteur `4` et la somme `220`.
- La troisième montre le PMV par lignes, avec une petite matrice visible.
- La quatrième compare le résultat du PMV par colonnes au même résultat.
- La dernière sélectionne le type dérivé MPI ; `1` est le nombre de répétitions et `vector` le mode de distribution.

## 49. Résumé à présenter à l'oral

> « Le maître initialise les données. Tous les processus calculent la même répartition équilibrée. `Scatterv` distribue les portions qui peuvent être de tailles différentes et `Bcast` diffuse les données communes. Dans l'exercice du tableau, chaque rang transforme sa portion, puis `Gatherv` reconstruit le tableau et `Reduce` calcule la somme globale. Pour le PMV par lignes, les rangs calculent des composantes distinctes de `Y`, réunies par `Gatherv`. Par colonnes, chaque rang calcule un vecteur partiel complet, et `Reduce(SUM)` additionne ces vecteurs. Enfin, le maître compare le résultat MPI à une référence séquentielle. Les mesures distinguent le coût du calcul seul du coût total, qui inclut les communications. »
