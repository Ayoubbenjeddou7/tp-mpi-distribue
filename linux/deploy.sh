#!/usr/bin/env bash
# =============================================================================
#  Copie les sources sur toutes les VM de linux/hosts, les compile SUR CHAQUE VM
#  (les versions d'Ubuntu peuvent differer : un binaire ne se copie pas tel quel),
#  puis verifie : SSH, version d'OpenMPI, nom unique, route Tailscale.
#  A lancer sur le maitre, en tant que mpi :   bash linux/deploy.sh
# =============================================================================
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
[[ $EUID -ne 0 ]] || die "lancez en tant que mpi (sudo -iu mpi), pas en root"
command -v mpirun > /dev/null || die "OpenMPI introuvable : sudo bash linux/setup-node.sh --master"

ref=$(mpirun --version | head -1)
sref=$(ompi_sig)   # configuration de compilation du maitre (voir common.sh)
[[ $sref == *external* || $sref == zlib=0* ]] \
    && warn "OpenMPI du maitre : '$sref' -> relancez setup-node.sh ici (attendu : zlib=1, hwloc/event internes)"
mapfile -t lignes < <(read_hosts)
[[ ${#lignes[@]} -gt 0 ]] || die "aucune VM active dans $HOSTS_FILE"

pret=1
declare -A noms=()
for l in "${lignes[@]}"; do
    read -r h slots <<< "$l"
    info "--- $h ($slots slots) ---"

    if is_local_host "$h"; then
        grep -q HWLOC_COMPONENTS ~/.bashrc || sed -i "1i $HWLOC_ENV_LINE" ~/.bashrc
        bash "$LINUX_DIR/build.sh" || pret=0
        noms[$(hostname)]+="$h "
        continue
    fi

    if ! ssh -n "${SSH_OPTS[@]}" "$h" true 2> /dev/null; then
        warn "  SSH impossible vers $USER@$h. Verifiez : VM allumee, Tailscale connecte (tailscale status),"
        warn "  et cle du maitre installee sur la VM (setup-node.sh --key \"$(cat ~/.ssh/id_ed25519.pub 2> /dev/null | cut -c1-40)...\")"
        pret=0; continue
    fi
    ok "  SSH OK"

    v=$(ssh -n "${SSH_OPTS[@]}" "$h" "$OMPI_PREFIX/bin/mpirun --version 2>/dev/null | head -1")
    if [[ $v != "$ref" ]]; then
        warn "  OpenMPI different : '${v:-absent}' (maitre : '$ref') -> relancez setup-node.sh sur cette VM"
        pret=0; continue
    fi
    ok "  $v"

    s=$(ssh -n "${SSH_OPTS[@]}" "$h" "$(declare -f ompi_sig); ompi_sig $OMPI_PREFIX")
    if [[ $s != "$sref" ]]; then
        warn "  OpenMPI compile differemment : '$s' (maitre : '$sref')"
        warn "  attendu partout : zlib=1 hwloc=hwloc201 event=libevent2022 -> relancez setup-node.sh"
        warn "  (version GitHub a jour) sur la VM qui differe : elle recompilera OpenMPI"
        pret=0; continue
    fi

    # orted (lance par SSH) a besoin de HWLOC_COMPONENTS, sinon il bloque sur une VM avec bureau
    ssh -n "${SSH_OPTS[@]}" "$h" "grep -q HWLOC_COMPONENTS ~/.bashrc || sed -i '1i $HWLOC_ENV_LINE' ~/.bashrc"
    ssh -n "${SSH_OPTS[@]}" "$h" "mkdir -p '$ROOT'"
    if rsync -az --delete -e "ssh ${SSH_OPTS[*]}" "$ROOT/src" "$ROOT/linux" "$h:$ROOT/" < /dev/null \
        && ssh -n "${SSH_OPTS[@]}" "$h" "bash '$ROOT/linux/build.sh'"; then
        ok "  sources copiees et compilees"
    else
        warn "  echec de la copie ou de la compilation"; pret=0
    fi

    n=$(ssh -n "${SSH_OPTS[@]}" "$h" hostname)
    noms[$n]+="$h "

    if [[ $h =~ ^100\. ]] && command -v tailscale > /dev/null; then
        r=$(tailscale ping -c 1 --timeout 5s "$h" 2>&1 | tail -1)
        case $r in
            *DERP*) warn "  Tailscale passe par un RELAIS (DERP) : les communications seront lentes" ;;
            *pong*) ok "  Tailscale : connexion directe" ;;
            *) warn "  tailscale ping : $r" ;;
        esac
    fi
done

for n in "${!noms[@]}"; do
    set -- ${noms[$n]}
    if [[ $# -gt 1 ]]; then
        warn "Nom de machine '$n' partage par : ${noms[$n]}-> OpenMPI les confondrait."
        warn "Renommez-les : sudo hostnamectl set-hostname mpi-<prenom>"
        pret=0
    fi
done

echo
if [[ $pret -eq 1 ]]; then ok "Cluster pret ($(total_slots) slots). Test : bash linux/run.sh tpScatter --cluster 20 3"
else warn "Certaines VM ne sont pas pretes (voir ci-dessus)."; exit 1; fi
