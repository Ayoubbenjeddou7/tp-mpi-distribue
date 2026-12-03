/*
 * Produit Matrice-Vecteur MPI - 2eme cas : decoupage de A en blocs de COLONNES contigues.
 * Chaque process calcule un vecteur partiel Ypart (taille N), et Y = somme des Ypart (Reduce).
 *
 * Deux facons de distribuer les colonnes (3eme argument) :
 *  - par defaut : le maitre stocke A PAR COLONNES (column-major). Un bloc de colonnes
 *    est alors contigu en memoire -> Scatterv direct, aussi rapide que la version lignes.
 *  - "vector"   : A reste stockee par lignes ; on utilise un type derive "colonne"
 *    (MPI_Type_vector redimensionne) pour que Scatterv extraie les colonnes.
 *    Plus elegant cote MPI, mais beaucoup plus lent (acces memoire avec un pas de N).
 *
 * Dans les deux cas chaque process recoit son bloc stocke colonne par colonne :
 *   Aloc[c*N + i] = A[i][debut+c]
 *
 * Usage : mpiexec -n P pmv_colonnes.exe N [repetitions] [vector]
 */
#include "pmv_common.h"

/* Transposition par tuiles (efficace pour le cache) : At[j*n + i] = A[i*n + j] */
static void transposer(int n, const int *A, int *At)
{
    const int B = 64;
    for (int ii = 0; ii < n; ii += B)
        for (int jj = 0; jj < n; jj += B)
            for (int i = ii; i < ii + B && i < n; i++)
                for (int j = jj; j < jj + B && j < n; j++)
                    At[(size_t)j * n + i] = A[(size_t)i * n + j];
}

int main(int argc, char **argv)
{
    int rang, p, n, reps;
    MPI_Init(&argc, &argv);
    MPI_Comm_rank(MPI_COMM_WORLD, &rang);
    MPI_Comm_size(MPI_COMM_WORLD, &p);
    if (!pmv_lire_args(argc, argv, rang, &n, &reps)) { MPI_Finalize(); return 1; }
    int mode_vector = (argc >= 4 && strcmp(argv[3], "vector") == 0);

    int *nb_col = malloc(p * sizeof(int)), *debut_col = malloc(p * sizeof(int));
    pmv_repartition(n, p, nb_col, debut_col);
    int nloc = nb_col[rang];

    /* Mode contigu : un bloc de nb_col[r] colonnes = nb_col[r]*N entiers consecutifs */
    int *counts = malloc(p * sizeof(int)), *displs = malloc(p * sizeof(int));
    for (int r = 0; r < p; r++) { counts[r] = nb_col[r] * n; displs[r] = debut_col[r] * n; }

    /* Mode vector : une colonne = N entiers espaces de N ; extent ramene a 1 int
     * pour que la colonne j commence au deplacement j. */
    MPI_Datatype col_tmp, colonne;
    MPI_Type_vector(n, 1, n, MPI_INT, &col_tmp);
    MPI_Type_create_resized(col_tmp, 0, sizeof(int), &colonne);
    MPI_Type_commit(&colonne);
    MPI_Type_free(&col_tmp);

    int *A = NULL, *X = malloc((size_t)n * sizeof(int));
    long long *Y = NULL, *Yseq = NULL;
    double tseq = 0;
    if (rang == MAITRE) {
        A = malloc((size_t)n * n * sizeof(int));
        Y = malloc((size_t)n * sizeof(long long));
        Yseq = malloc((size_t)n * sizeof(long long));
        pmv_initialiser(n, A, X); /* memes valeurs que la version lignes */
        printf("=== PMV par blocs de COLONNES (%s) : N=%d, P=%d ===\n",
               mode_vector ? "type derive MPI_Type_vector" : "stockage par colonnes", n, p);
        double best = 1e30;
        for (int k = 0; k < reps; k++) {
            double t = MPI_Wtime();
            pmv_sequentiel(n, A, X, Yseq);
            t = MPI_Wtime() - t;
            if (t < best) best = t;
        }
        tseq = best;
        if (n <= AFFICHAGE_MAX) { printf("(Y = resultat sequentiel)\n"); pmv_afficher(n, A, X, Yseq); }
        if (!mode_vector) { /* stockage par colonnes de A (fait a l'initialisation) */
            int *At = malloc((size_t)n * n * sizeof(int));
            transposer(n, A, At);
            free(A);
            A = At;
        }
    }
    pmv_barriere_douce();
    pmv_afficher_placement(rang, p, nb_col, debut_col, "colonnes");

    int *Aloc = malloc((size_t)(nloc > 0 ? nloc : 1) * n * sizeof(int));
    long long *Ypart = malloc((size_t)n * sizeof(long long));
    double tpar = 1e30, tcalc = 1e30, phases[PMV_NB_PHASES] = {0};

    for (int k = 0; k < reps; k++) {
        MPI_Barrier(MPI_COMM_WORLD);
        double t0 = MPI_Wtime();

        /* Distribution des blocs de colonnes + diffusion de X entier */
        if (mode_vector)
            MPI_Scatterv(A, nb_col, debut_col, colonne, Aloc, nloc * n, MPI_INT, MAITRE, MPI_COMM_WORLD);
        else
            MPI_Scatterv(A, counts, displs, MPI_INT, Aloc, nloc * n, MPI_INT, MAITRE, MPI_COMM_WORLD);
        double t1 = MPI_Wtime();
        MPI_Bcast(X, n, MPI_INT, MAITRE, MPI_COMM_WORLD);
        double t2 = MPI_Wtime();

        /* Ypart = somme sur les colonnes locales de A[:,j] * X[j] */
        memset(Ypart, 0, (size_t)n * sizeof(long long));
        for (int c = 0; c < nloc; c++) {
            const int *col = Aloc + (size_t)c * n;
            long long xj = X[debut_col[rang] + c];
            for (int i = 0; i < n; i++) Ypart[i] += col[i] * xj;
        }
        double t3 = MPI_Wtime();

        /* Y = somme des Ypart */
        MPI_Reduce(Ypart, Y, n, MPI_LONG_LONG, MPI_SUM, MAITRE, MPI_COMM_WORLD);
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
        if (n <= AFFICHAGE_MAX) {
            printf("Y parallele = [");
            for (int i = 0; i < n; i++) printf(" %lld", Y[i]);
            printf(" ]\n");
        }
        pmv_resultat(mode_vector ? "colonnes_vector" : "colonnes", n, p, tseq, tpar, tcalc, ok, phases);
        free(A); free(Y); free(Yseq);
    }
    MPI_Type_free(&colonne);
    free(X); free(Aloc); free(Ypart); free(nb_col); free(debut_col); free(counts); free(displs);
    MPI_Finalize();
    return 0;
}
