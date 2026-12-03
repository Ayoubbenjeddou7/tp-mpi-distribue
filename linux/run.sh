#!/usr/bin/env bash
# =============================================================================
#  Lance un programme MPI, en local ou sur le cluster decrit dans linux/hosts.
#
#  bash linux/run.sh <programme> [-n P] [--cluster] [arguments du programme]
#     programme : tpScatter | pmv_lignes | pmv_colonnes
#
#  Exemples :
#     bash linux/run.sh tpScatter -n 4 10 4              # local, 4 process
#     bash linux/run.sh pmv_lignes --cluster 2000        # cluster, P = somme des slots
#     bash linux/run.sh pmv_colonnes --cluster -n 3 2000 3 vector
# =============================================================================
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

[[ $# -ge 1 ]] || { sed -n '3,12p' "$0"; exit 1; }
prog=$1; shift
[[ " ${PROGS[*]} " == *" $prog "* ]] || die "programme inconnu : $prog (choix : ${PROGS[*]})"
[[ $EUID -ne 0 ]] || die "ne lancez pas MPI en root : passez sur le compte mpi (sudo -iu mpi)"
[[ -x $BIN_DIR/$prog ]] || die "$BIN_DIR/$prog introuvable : lancez d'abord bash linux/build.sh (ou deploy.sh)"

np=0; cluster=0; args=()
while [[ $# -gt 0 ]]; do
    case $1 in
        -n|-np) np=$2; shift ;;
        --cluster) cluster=1 ;;
        --) shift; args+=("$@"); break ;;
        *) args+=("$1") ;;
    esac
    shift
done

# Options communes : copie memoire simple (evite les erreurs CMA dans les VM/conteneurs)
cmd=(mpirun --mca btl_vader_single_copy_mechanism none)

if [[ $cluster -eq 0 ]]; then
    # ---------------- Mode LOCAL ----------------
    [[ $np -gt 0 ]] || np=$(nproc)
    cmd+=(-n "$np" --use-hwthread-cpus)
    [[ $np -le $(nproc) ]] || cmd+=(--oversubscribe)
else
    # ---------------- Mode CLUSTER ----------------
    total=$(total_slots)
    [[ $np -gt 0 ]] || np=$total
    [[ $np -le $total ]] || die "-n $np > $total slots disponibles dans $HOSTS_FILE"
    first=$(read_hosts | head -1 | awk '{print $1}')
    is_local_host "$first" || warn "La 1re ligne de linux/hosts ($first) devrait etre l'IP de CETTE VM (le maitre)."

    hostfile=$(mktemp)
    trap 'rm -f "$hostfile"' EXIT
    read_hosts | awk '{ print $1, "slots=" $2 }' > "$hostfile"
    # Repartition (remplissage dans l'ordre de hosts : le maitre d'abord)
    read_hosts | awk -v n="$np" '{ k = (n < $2 ? n : $2); if (k > 0) printf "%s%s x%d", (s++ ? ", " : "Repartition : "), $1, k; n -= k }
                                 END { print "" }' >&2

    net=$(mpi_net)
    cmd+=(--prefix "$OMPI_PREFIX" --hostfile "$hostfile" -n "$np" --map-by slot --mca btl tcp,vader,self)
    if [[ -n $net ]]; then
        cmd+=(--mca btl_tcp_if_include "$net" --mca oob_tcp_if_include "$net")
    else
        warn "Reseau MPI non restreint (hosts contient des noms) : risque de blocage via l'IP NAT 10.0.2.15"
    fi
    # Un process qui attend un message cede le CPU au lieu de boucler : sur une VM dont
    # l'hote a peu de coeurs, la boucle active affame la carte reseau virtuelle (VM injoignable).
    cmd+=(--mca mpi_yield_when_idle 1)
    cmd+=(--mca plm_rsh_no_tree_spawn 1
          --mca plm_rsh_args "-o BatchMode=yes -o StrictHostKeyChecking=accept-new"
          --wdir "$BIN_DIR")
fi

printf '\033[0;90m%s\033[0m\n' "${cmd[*]} $BIN_DIR/$prog ${args[*]:-}" >&2
# < /dev/null : les programmes ne lisent rien, et mpirun ne doit pas avaler l'entree du script appelant
"${cmd[@]}" -x HWLOC_COMPONENTS "$BIN_DIR/$prog" "${args[@]}" < /dev/null
