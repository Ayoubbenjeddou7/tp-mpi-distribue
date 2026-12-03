/*
 * TP MPI - Communications collectives sur un grand tableau
 *   1. Scatterv  : distribution equilibree de A = [1..N]
 *   2. Bcast     : diffusion du parametre "facteur"
 *   3. Traitement local : A[i] *= facteur
 *   4. Gatherv   : rassemblement du resultat sur le maitre
 *   5. Reduce    : somme globale
 *
 * Usage : mpiexec -n P tpScatter.exe N [facteur]   (facteur = 2 par defaut)
 */
#include <mpi.h>
#include <stdio.h>
#include <stdlib.h>

#define MAITRE 0
#define AFFICHAGE_MAX 100 /* on n'affiche les tableaux que si N <= AFFICHAGE_MAX */

/* Equilibrage de charge : chaque process recoit N/P elements, et les
 * (N % P) premiers en recoivent un de plus. Ecart max entre deux process = 1. */
static void calculer_repartition(int n, int p, int *counts, int *displs)
{
    int base = n / p, reste = n % p, offset = 0;
    for (int i = 0; i < p; i++) {
        counts[i] = base + (i < reste ? 1 : 0);
        displs[i] = offset;
        offset += counts[i];
    }
}

static void afficher(const char *titre, const long long *t, int n)
{
    printf("%s [", titre);
    for (int i = 0; i < n; i++) printf("%s%lld", i ? " " : "", t[i]);
    printf("]\n");
}

int main(int argc, char **argv)
{
    int rang, p, lg_nom;
    char nom_machine[MPI_MAX_PROCESSOR_NAME];

    MPI_Init(&argc, &argv);
    MPI_Comm_rank(MPI_COMM_WORLD, &rang);
    MPI_Comm_size(MPI_COMM_WORLD, &p);
    MPI_Get_processor_name(nom_machine, &lg_nom);

    if (argc < 2) {
        if (rang == MAITRE) fprintf(stderr, "Usage : mpiexec -n P %s N [facteur]\n", argv[0]);
        MPI_Finalize();
        return 1;
    }
    int n = atoi(argv[1]);
    if (n <= 0) {
        if (rang == MAITRE) fprintf(stderr, "Erreur : N doit etre > 0\n");
        MPI_Finalize();
        return 1;
    }

    /* Repartition calculee par tous (deterministe, pas besoin de la diffuser) */
    int *counts = malloc(p * sizeof(int));
    int *displs = malloc(p * sizeof(int));
    calculer_repartition(n, p, counts, displs);

    /* Le maitre initialise A = [1..N] */
    long long *A = NULL;
    long long facteur = 0;
    if (rang == MAITRE) {
        A = malloc((size_t)n * sizeof(long long));
        for (int i = 0; i < n; i++) A[i] = i + 1;
        facteur = (argc >= 3) ? atoll(argv[2]) : 2;
        printf("=== TP Scatterv/Gatherv : N=%d, P=%d, facteur=%lld ===\n", n, p, facteur);
        if (n <= AFFICHAGE_MAX) afficher("A initial      :", A, n);
    }

    MPI_Barrier(MPI_COMM_WORLD);
    double t0 = MPI_Wtime();

    /* 1. Scatterv */
    int nloc = counts[rang];
    long long *Aloc = malloc((size_t)(nloc > 0 ? nloc : 1) * sizeof(long long));
    MPI_Scatterv(A, counts, displs, MPI_LONG_LONG, Aloc, nloc, MPI_LONG_LONG, MAITRE, MPI_COMM_WORLD);

    /* 2. Bcast du facteur */
    MPI_Bcast(&facteur, 1, MPI_LONG_LONG, MAITRE, MPI_COMM_WORLD);

    /* 3. Traitement local + somme partielle */
    long long somme_loc = 0;
    for (int i = 0; i < nloc; i++) {
        Aloc[i] *= facteur;
        somme_loc += Aloc[i];
    }

    /* Trace par process (ordonnee via le maitre pour un affichage lisible) */
    {
        char ligne[512]; /* assez grand pour un nom de machine de MPI_MAX_PROCESSOR_NAME caracteres */
        snprintf(ligne, sizeof ligne, "  P%-3d sur %-15s : %d elements (indices %d..%d), somme locale = %lld",
                 rang, nom_machine, nloc, displs[rang], displs[rang] + nloc - 1, somme_loc);
        if (rang == MAITRE) {
            printf("Repartition :\n%s\n", ligne);
            for (int r = 1; r < p; r++) {
                MPI_Recv(ligne, sizeof ligne, MPI_CHAR, r, 0, MPI_COMM_WORLD, MPI_STATUS_IGNORE);
                printf("%s\n", ligne);
            }
        } else {
            MPI_Send(ligne, sizeof ligne, MPI_CHAR, MAITRE, 0, MPI_COMM_WORLD);
        }
    }

    /* 4. Gatherv */
    MPI_Gatherv(Aloc, nloc, MPI_LONG_LONG, A, counts, displs, MPI_LONG_LONG, MAITRE, MPI_COMM_WORLD);

    /* 5. Reduce : somme globale */
    long long somme = 0;
    MPI_Reduce(&somme_loc, &somme, 1, MPI_LONG_LONG, MPI_SUM, MAITRE, MPI_COMM_WORLD);

    double t1 = MPI_Wtime();

    if (rang == MAITRE) {
        if (n <= AFFICHAGE_MAX) afficher("A apres calcul :", A, n);
        long long attendu = facteur * (long long)n * (n + 1) / 2;
        printf("Somme globale (Reduce) = %lld | attendue = facteur*N(N+1)/2 = %lld -> %s\n",
               somme, attendu, somme == attendu ? "OK" : "ERREUR");
        printf("Temps parallele : %.6f s\n", t1 - t0);
        free(A);
    }

    free(Aloc);
    free(counts);
    free(displs);
    MPI_Finalize();
    return 0;
}
