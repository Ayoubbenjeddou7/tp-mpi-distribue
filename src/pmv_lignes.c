/*
 * Produit Matrice-Vecteur MPI - 1er cas : decoupage de A en blocs de LIGNES contigues.
 * Chaque process calcule une partie Ypart du vecteur resultat, puis Gatherv.
 *
 * Usage : mpiexec -n P pmv_lignes.exe N [repetitions]
 */
#include "pmv_common.h"

int main(int argc, char **argv)
{
    int rang, p, n, reps;
    MPI_Init(&argc, &argv);
    MPI_Comm_rank(MPI_COMM_WORLD, &rang);
    MPI_Comm_size(MPI_COMM_WORLD, &p);
    if (!pmv_lire_args(argc, argv, rang, &n, &reps)) { MPI_Finalize(); return 1; }

    /* Repartition des lignes, et equivalents en nombre d'entiers pour Scatterv */
    int *nb_lignes = malloc(p * sizeof(int)), *debut_ligne = malloc(p * sizeof(int));
    int *counts = malloc(p * sizeof(int)), *displs = malloc(p * sizeof(int));
    pmv_repartition(n, p, nb_lignes, debut_ligne);
    for (int r = 0; r < p; r++) { counts[r] = nb_lignes[r] * n; displs[r] = debut_ligne[r] * n; }
    int nloc = nb_lignes[rang];

    /* Le maitre initialise A et X, et calcule la reference sequentielle */
    int *A = NULL, *X = malloc((size_t)n * sizeof(int));
    long long *Y = NULL, *Yseq = NULL;
    double tseq = 0;
    if (rang == MAITRE) {
        A = malloc((size_t)n * n * sizeof(int));
        Y = malloc((size_t)n * sizeof(long long));
        Yseq = malloc((size_t)n * sizeof(long long));
        pmv_initialiser(n, A, X);
        printf("=== PMV par blocs de LIGNES : N=%d, P=%d ===\n", n, p);
        double best = 1e30;
        for (int k = 0; k < reps; k++) {
            double t = MPI_Wtime();
            pmv_sequentiel(n, A, X, Yseq);
            t = MPI_Wtime() - t;
            if (t < best) best = t;
        }
        tseq = best;
    }
    pmv_barriere_douce(); /* les autres attendent sans consommer de CPU */
    pmv_afficher_placement(rang, p, nb_lignes, debut_ligne, "lignes");

    int *Aloc = malloc((size_t)(nloc > 0 ? nloc : 1) * n * sizeof(int));
    long long *Ypart = malloc((size_t)(nloc > 0 ? nloc : 1) * sizeof(long long));
    double tpar = 1e30, tcalc = 1e30, phases[PMV_NB_PHASES] = {0};

    for (int k = 0; k < reps; k++) {
        MPI_Barrier(MPI_COMM_WORLD);
        double t0 = MPI_Wtime();

        /* Distribution des blocs de lignes + diffusion de X entier */
        MPI_Scatterv(A, counts, displs, MPI_INT, Aloc, nloc * n, MPI_INT, MAITRE, MPI_COMM_WORLD);
        double t1 = MPI_Wtime();
        MPI_Bcast(X, n, MPI_INT, MAITRE, MPI_COMM_WORLD);
        double t2 = MPI_Wtime();

        /* Calcul local de Ypart */
        for (int i = 0; i < nloc; i++) {
            const int *ligne = Aloc + (size_t)i * n;
            long long s = 0;
            for (int j = 0; j < n; j++) s += (long long)ligne[j] * X[j];
            Ypart[i] = s;
        }
        double t3 = MPI_Wtime();

        /* Rassemblement des Ypart dans Y */
        MPI_Gatherv(Ypart, nloc, MPI_LONG_LONG, Y, nb_lignes, debut_ligne, MPI_LONG_LONG, MAITRE, MPI_COMM_WORLD);
        double t4 = MPI_Wtime();

        double tc = t3 - t2, t = t4 - t0, tc_max;
        MPI_Reduce(&tc, &tc_max, 1, MPI_DOUBLE, MPI_MAX, MAITRE, MPI_COMM_WORLD);
        if (t < tpar) {
            tpar = t;
            phases[0] = t1 - t0; phases[1] = t2 - t1; phases[2] = t3 - t2; phases[3] = t4 - t3;
        }
        if (tc_max < tcalc) tcalc = tc_max;
    }

    if (rang == MAITRE) {
        int ok = memcmp(Y, Yseq, (size_t)n * sizeof(long long)) == 0;
        if (n <= AFFICHAGE_MAX) pmv_afficher(n, A, X, Y);
        pmv_resultat("lignes", n, p, tseq, tpar, tcalc, ok, phases);
        free(A); free(Y); free(Yseq);
    }
    free(X); free(Aloc); free(Ypart);
    free(nb_lignes); free(debut_ligne); free(counts); free(displs);
    MPI_Finalize();
    return 0;
}
