"""Trace les courbes d'acceleration a partir d'un CSV produit par bench.ps1.

Usage : python plot_speedup.py results/bench_xxx.csv
Produit, a cote du CSV :
  <nom>_vsN.png     : acceleration en fonction de N (P fixe)
  <nom>_vsP.png     : acceleration en fonction de P (N fixe)
  <nom>_decomp.png  : decomposition du temps parallele (ou part le temps ?)
"""
import csv
import sys
from collections import defaultdict
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt

COULEURS = {"lignes": "#2a6fdb", "colonnes": "#e07b39", "colonnes_vector": "#8a8a8a"}
LIBELLES = {
    "lignes": "blocs de lignes",
    "colonnes": "blocs de colonnes",
    "colonnes_vector": "colonnes (MPI_Type_vector)",
}
PHASES = [
    ("t_scatter", "Distribution de A (Scatterv)", "#d64545"),
    ("t_bcast", "Diffusion de X (Bcast)", "#f2b134"),
    ("t_calcul0", "Calcul local", "#3a9d5d"),
    ("t_rassemblement", "Rassemblement de Y (+ attente)", "#6c5ce7"),
]


def charger(chemin):
    data = defaultdict(list)  # (experience, version) -> [dict]
    meta = {}
    with open(chemin, newline="") as f:
        for r in csv.DictReader(f):
            d = {k: float(r[k]) for k in ("tseq", "tpar", "tcalc")}
            d["N"], d["P"] = int(r["N"]), int(r["P"])
            d["x"] = d["N"] if r["experience"] == "vsN" else d["P"]
            for cle, _, _ in PHASES:
                d[cle] = float(r[cle]) if r.get(cle) not in (None, "") else None
            data[(r["experience"], r["version"])].append(d)
            meta[r["experience"]] = d["P"] if r["experience"] == "vsN" else d["N"]
            meta["mode"] = r["mode"]
    for k in data:
        data[k].sort(key=lambda d: d["x"])
    return data, meta


def accelerations(d):
    tot = d["tseq"] / d["tpar"]
    calc = d["tseq"] / d["tcalc"]
    # Sans la distribution de A : on retire le Scatterv du temps parallele
    sans = d["tseq"] / (d["tpar"] - d["t_scatter"]) if d["t_scatter"] is not None else None
    return tot, sans, calc


def tracer_acceleration(data, meta, exp, sortie):
    titres = [
        "1) Acceleration totale\n(distribution de A incluse)",
        "2) Sans la distribution de A\n(Bcast X + calcul + rassemblement)",
        "3) Calcul seul",
    ]
    fig, axes = plt.subplots(1, 3, figsize=(17, 5))
    for idx, ax in enumerate(axes):
        for version in ("lignes", "colonnes", "colonnes_vector"):
            pts = data.get((exp, version))
            if not pts:
                continue
            ys = [accelerations(d)[idx] for d in pts]
            if any(y is None for y in ys):
                continue
            style = ":" if version == "colonnes_vector" else "-"
            ax.plot([d["x"] for d in pts], ys, "o" + style, color=COULEURS[version],
                    label=LIBELLES[version], linewidth=2)
        if exp == "vsP":
            xs = sorted({d["x"] for k, v in data.items() if k[0] == exp for d in v})
            ax.plot(xs, xs, "--", color="gray", label="ideale (S = P)")
            ax.set_xlabel("Nombre de processus P")
            ax.set_xticks(xs)
        else:
            ax.axhline(meta["vsN"], ls="--", color="gray", label=f"ideale (S = {meta['vsN']})")
            ax.set_xlabel("Taille N (matrice N x N)")
        ax.axhline(1, color="black", lw=0.8)
        ax.set_ylim(bottom=0)
        ax.set_ylabel("Acceleration S = Tseq / Tpar")
        ax.set_title(titres[idx], fontsize=11)
        ax.grid(alpha=0.3)
        ax.legend(fontsize=8.5)
    if exp == "vsN":
        sup = f"PMV : acceleration en fonction de N (P = {meta['vsN']}, mode {meta['mode']})"
    else:
        sup = f"PMV : acceleration en fonction de P (N = {meta['vsP']}, mode {meta['mode']})"
    fig.suptitle(sup, fontsize=13, fontweight="bold")
    fig.tight_layout()
    fig.savefig(sortie, dpi=150)
    plt.close(fig)
    print(f"Courbe : {sortie}")


def tracer_decomposition(data, meta, sortie):
    """Barres empilees : chaque phase divisee par Tseq. Hauteur totale = Tpar/Tseq = 1/S.
    Si la barre rouge (distribution de A) atteint deja la ligne 1, alors S < 1 quoi qu'il arrive."""
    versions = [v for v in ("lignes", "colonnes") if (("vsN", v) in data or ("vsP", v) in data)]
    if not versions or data[next(k for k in data)][0]["t_scatter"] is None:
        return
    fig, axes = plt.subplots(len(versions), 2, figsize=(15, 4.6 * len(versions)), squeeze=False)
    for li, version in enumerate(versions):
        for ci, exp in enumerate(("vsN", "vsP")):
            ax = axes[li][ci]
            pts = data.get((exp, version), [])
            labels = [str(d["x"]) for d in pts]
            bas = [0.0] * len(pts)
            for cle, nom, coul in PHASES:
                h = [d[cle] / d["tseq"] for d in pts]
                ax.bar(labels, h, bottom=bas, color=coul, label=nom, width=0.65)
                bas = [b + x for b, x in zip(bas, h)]
            for i, d in enumerate(pts):
                ax.text(i, bas[i] + 0.03, f"S={d['tseq'] / d['tpar']:.2f}", ha="center", fontsize=8.5)
            ax.axhline(1, color="black", lw=1.5, ls="--", label="Tseq (temps sequentiel)")
            ax.set_ylabel("Temps / Tseq")
            ax.set_ylim(0, max(bas) * 1.18 if bas else 1)
            if exp == "vsN":
                ax.set_xlabel("Taille N")
                ax.set_title(f"{LIBELLES[version]} : P = {meta['vsN']}", fontsize=11)
            else:
                ax.set_xlabel("Nombre de processus P")
                ax.set_title(f"{LIBELLES[version]} : N = {meta['vsP']}", fontsize=11)
            ax.grid(axis="y", alpha=0.3)
    handles, labels = axes[0][0].get_legend_handles_labels()
    fig.legend(handles, labels, loc="lower center", ncol=5, fontsize=9.5, frameon=False)
    fig.suptitle("Ou part le temps parallele ? (chaque phase divisee par Tseq ; barre > 1 => S < 1)",
                 fontsize=13, fontweight="bold")
    fig.tight_layout(rect=(0, 0.04, 1, 1))
    fig.savefig(sortie, dpi=150)
    plt.close(fig)
    print(f"Courbe : {sortie}")


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    chemin = Path(sys.argv[1])
    data, meta = charger(chemin)
    for exp in ("vsN", "vsP"):
        if any(k[0] == exp for k in data):
            tracer_acceleration(data, meta, exp, chemin.with_name(f"{chemin.stem}_{exp}.png"))
    tracer_decomposition(data, meta, chemin.with_name(f"{chemin.stem}_decomp.png"))


if __name__ == "__main__":
    main()
