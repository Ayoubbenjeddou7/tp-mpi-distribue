#!/usr/bin/env bash
# =============================================================================
#  Mesures automatiques du PMV et courbes d'acceleration (meme CSV/courbes que bench.ps1)
#   - Experience 1 : acceleration = f(N), P fixe (par defaut P max)
#   - Experience 2 : acceleration = f(P), N fixe
#  P max = nombre de vCPU (local) ou somme des slots de linux/hosts (--cluster).
#
#  bash linux/bench.sh [--cluster] [--ns "500 1000"] [--ps "1 2 3"] [--fixed-n 2000]
#                      [--fixed-p 4] [--reps 3] [--runs 1] [--versions "lignes colonnes"]
#
#  Valeurs par defaut adaptees au mode :
#    local   : N = 500..8000, N fixe 4000, 10 repetitions x 3 lancements, 3 versions
#    cluster : N = 500..3000, N fixe 2000,  3 repetitions x 1 lancement,  lignes + colonnes
#              (via Internet, envoyer A est lent : quelques secondes pour N = 3000)
# =============================================================================
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

cluster=0; ns=""; ps=""; fixed_n=""; fixed_p=0; reps=""; runs=""; versions=""
while [[ $# -gt 0 ]]; do
    case $1 in
        --cluster) cluster=1 ;;
        --ns) ns=$2; shift ;;
        --ps) ps=$2; shift ;;
        --fixed-n) fixed_n=$2; shift ;;
        --fixed-p) fixed_p=$2; shift ;;
        --reps) reps=$2; shift ;;
        --runs) runs=$2; shift ;;
        --versions) versions=$2; shift ;;
        -h|--help) sed -n '2,15p' "$0"; exit 0 ;;
        *) die "option inconnue : $1" ;;
    esac
    shift
done

if [[ $cluster -eq 1 ]]; then
    mode=cluster; maxp=$(total_slots); run_mode=(--cluster)
    : "${ns:=500 1000 2000 3000}" "${fixed_n:=2000}" "${reps:=3}" "${runs:=1}" "${versions:=lignes colonnes}"
else
    mode=local; maxp=$(nproc); run_mode=()
    : "${ns:=500 1000 2000 3000 4000 6000 8000}" "${fixed_n:=4000}" "${reps:=10}" "${runs:=3}" \
      "${versions:=lignes colonnes colonnes_vector}"
fi
[[ -n $ps ]] || ps=$(seq -s ' ' 1 "$maxp")
[[ $fixed_p -gt 0 ]] || fixed_p=$maxp

mkdir -p "$ROOT/results"
csv=$ROOT/results/bench_${mode}_$(date +%Y%m%d_%H%M%S).csv
echo 'experience,version,N,P,tseq,tpar,tcalc,ok,mode,t_scatter,t_bcast,t_calcul0,t_rassemblement' > "$csv"

mesure() {  # mesure <experience> <version> <N> <P>
    local exp=$1 version=$2 n=$3 p=$4 prog extra=() lines=() out l
    prog=pmv_$version
    if [[ $version == colonnes_vector ]]; then prog=pmv_colonnes; extra=(vector); fi
    for ((r = 0; r < runs; r++)); do
        out=$(bash "$LINUX_DIR/run.sh" "$prog" -n "$p" "${run_mode[@]}" -- "$n" "$reps" "${extra[@]}" 2>&1) || true
        l=$(grep '^CSV;' <<< "$out" | tail -1) || true
        if [[ -z $l ]]; then
            printf '\033[1;31m  ECHEC %s N=%s P=%s :\033[0m\n%s\n' "$version" "$n" "$p" "$out" >&2
            return
        fi
        lines+=("$l")
    done
    # Lancement median selon Tpar (6e champ)
    l=$(printf '%s\n' "${lines[@]}" | sort -t';' -k6 -g | sed -n "$(((${#lines[@]} + 1) / 2))p")
    IFS=';' read -r _ v nn pp tseq tpar tcalc okv tsc tbc tc0 tra <<< "$l"
    echo "$exp,$v,$nn,$pp,$tseq,$tpar,$tcalc,$okv,$mode,$tsc,$tbc,$tc0,$tra" >> "$csv"
    awk -v v="$version" -v n="$nn" -v p="$pp" -v ts="$tseq" -v tp="$tpar" -v ok="$okv" 'BEGIN {
        printf "  %-15s N=%-6s P=%-3s Tseq=%.4fs Tpar=%.4fs  S=%.2f  %s\n", v, n, p, ts, tp, ts / tp, (ok == 1 ? "OK" : "ERREUR") }'
}

info "=== Mode $mode | P max = $maxp | $runs lancement(s) x $reps repetitions par point ==="
info "--- Experience 1 : acceleration = f(N), P = $fixed_p ---"
for v in $versions; do for n in $ns; do mesure vsN "$v" "$n" "$fixed_p"; done; done
info "--- Experience 2 : acceleration = f(P), N = $fixed_n ---"
for v in $versions; do for p in $ps; do mesure vsP "$v" "$fixed_n" "$p"; done; done

ok "Resultats : $csv"
if python3 -c 'import matplotlib' 2> /dev/null; then
    python3 "$ROOT/scripts/plot_speedup.py" "$csv"
else
    warn "matplotlib absent : sudo apt install python3-matplotlib (ou copiez le CSV sur Windows et lancez scripts/plot_speedup.py)"
fi
