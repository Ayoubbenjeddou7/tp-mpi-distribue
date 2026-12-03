/*
 * Code commun aux deux implementations du Produit Matrice-Vecteur (Y = A x X).
 * A : matrice N x N d'entiers (stockage ligne par ligne), X : vecteur de N entiers,
 * Y : vecteur de N long long (evite les debordements).
 */
#ifndef PMV_COMMON_H
#define PMV_COMMON_H

#include <mpi.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#include <windows.h>
#define pmv_dormir_ms(ms) Sleep(ms)
#else
#include <unistd.h>
#define pmv_dormir_ms(ms) usleep((ms) * 1000)
#endif

#define MAITRE 0
#define GRAINE 42
#define AFFICHAGE_MAX 10 /* affichage de A, X, Y seulement si N <= AFFICHAGE_MAX */

/* Equilibrage : N/P par process, les (N % P) premiers en ont un de plus. */
static void pmv_repartition(int n, int p, int *nb, int *debut)
{
    int base = n / p, reste = n % p, offset = 0;
    for (int i = 0; i < p; i++) {
        nb[i] = base + (i < reste ? 1 : 0);
        debut[i] = offset;
        offset += nb[i];
    }
}

/* Initialisation aleatoire (graine fixe => resultats reproductibles), valeurs dans [-9, 9]. */
static void pmv_initialiser(int n, int *A, int *X)
{
    srand(GRAINE);
    for (long long k = 0; k < (long long)n * n; k++) A[k] = rand() % 19 - 9;
    for (int j = 0; j < n; j++) X[j] = rand() % 19 - 9;
}

static void pmv_sequentiel(int n, const int *A, const int *X, long long *Y)
{
    for (int i = 0; i < n; i++) {
        const int *ligne = A + (size_t)i * n;
        long long s = 0;
        for (int j = 0; j < n; j++) s += (long long)ligne[j] * X[j];
        Y[i] = s;
    }
}

static void pmv_afficher(int n, const int *A, const int *X, const long long *Y)
{
    printf("A =\n");
    for (int i = 0; i < n; i++) {
        for (int j = 0; j < n; j++) printf("%4d", A[(size_t)i * n + j]);
        printf("\n");
    }
    printf("X = [");
    for (int j = 0; j < n; j++) printf(" %d", X[j]);
    printf(" ]\nY = [");
    for (int i = 0; i < n; i++) printf(" %lld", Y[i]);
    printf(" ]\n");
}

/* Barriere "douce" : les process attendent en dormant au lieu de boucler activement.
 * Utilisee pendant que le maitre mesure le temps sequentiel, pour que les autres
 * process ne lui volent ni CPU ni bande passante memoire (mesure de Tseq fiable). */
static void pmv_barriere_douce(void)
{
    MPI_Request req;
    int fini = 0;
    MPI_Ibarrier(MPI_COMM_WORLD, &req);
    while (!fini) {
        MPI_Test(&req, &fini, MPI_STATUS_IGNORE);
        if (!fini) pmv_dormir_ms(1);
    }
}

/* Lecture des arguments : N [repetitions] */
static int pmv_lire_args(int argc, char **argv, int rang, int *n, int *reps)
{
    if (argc < 2) {
        if (rang == MAITRE) fprintf(stderr, "Usage : mpiexec -n P %s N [repetitions]\n", argv[0]);
        return 0;
    }
    *n = atoi(argv[1]);
    *reps = (argc >= 3) ? atoi(argv[2]) : 1;
    if (*n <= 0 || *reps <= 0 || (long long)(*n) * (*n) > 2147483647LL) {
        if (rang == MAITRE) fprintf(stderr, "Erreur : 0 < N <= 46340 et repetitions > 0\n");
        return 0;
    }
    return 1;
}

/* Affiche, sur le maitre, la machine utilisee par chaque process. */
static void pmv_afficher_placement(int rang, int p, const int *nb, const int *debut, const char *unite)
{
    char nom[MPI_MAX_PROCESSOR_NAME];
    int lg;
    MPI_Get_processor_name(nom, &lg);
    char *tous = NULL;
    if (rang == MAITRE) tous = malloc((size_t)p * MPI_MAX_PROCESSOR_NAME);
    MPI_Gather(nom, MPI_MAX_PROCESSOR_NAME, MPI_CHAR, tous, MPI_MAX_PROCESSOR_NAME, MPI_CHAR, MAITRE, MPI_COMM_WORLD);
    if (rang == MAITRE) {
        printf("Placement :\n");
        for (int r = 0; r < p; r++)
            printf("  P%-3d sur %-15s : %d %s (%d..%d)\n", r, tous + (size_t)r * MPI_MAX_PROCESSOR_NAME,
                   nb[r], unite, debut[r], debut[r] + nb[r] - 1);
        free(tous);
    }
}

/* Phases du temps parallele, vues par le maitre (leur somme = Tpar) :
 *   [0] distribution de A (Scatterv)   [1] diffusion de X (Bcast)
 *   [2] calcul local du maitre         [3] rassemblement de Y (Gatherv/Reduce), attente des autres incluse */
#define PMV_NB_PHASES 4

/* Ligne finale lisible par le script de benchmark (bench.ps1). */
static void pmv_resultat(const char *version, int n, int p, double tseq, double tpar, double tcalc, int ok,
                         const double *ph)
{
    printf("Temps sequentiel        : %.6f s\n", tseq);
    printf("Temps parallele (total) : %.6f s  -> acceleration %.3f\n", tpar, tseq / tpar);
    printf("Temps calcul seul (max) : %.6f s  -> acceleration %.3f\n", tcalc, tseq / tcalc);
    printf("Decomposition de Tpar (vue du maitre, en %% de Tseq) :\n");
    printf("  distribution de A (Scatterv) : %9.3f ms  (%5.0f %%)\n", ph[0] * 1e3, 100 * ph[0] / tseq);
    printf("  diffusion de X (Bcast)       : %9.3f ms  (%5.0f %%)\n", ph[1] * 1e3, 100 * ph[1] / tseq);
    printf("  calcul local                 : %9.3f ms  (%5.0f %%)\n", ph[2] * 1e3, 100 * ph[2] / tseq);
    printf("  rassemblement de Y           : %9.3f ms  (%5.0f %%)\n", ph[3] * 1e3, 100 * ph[3] / tseq);
    printf("Verification vs sequentiel : %s\n", ok ? "OK" : "ERREUR");
    printf("CSV;%s;%d;%d;%.9f;%.9f;%.9f;%d;%.9f;%.9f;%.9f;%.9f\n", version, n, p, tseq, tpar, tcalc, ok,
           ph[0], ph[1], ph[2], ph[3]);
}

#endif
