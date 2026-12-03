#!/usr/bin/env bash
# =============================================================================
#  Prepare une VM Ubuntu pour le cluster MPI (a lancer UNE fois, avec sudo).
#  Fichier autonome : un coequipier n'a besoin que de ce fichier.
#
#  Maitre (la VM qui lance les calculs, depuis le dossier du projet) :
#     sudo bash linux/setup-node.sh --master [--authkey tskey-xxx]
#  Coequipier (autre VM, autre PC) :
#     sudo bash setup-node.sh --key "ssh-ed25519 AAAA... mpi@maitre" [--authkey tskey-xxx]
#
#  Options :
#     --master          VM maitre : cree la cle SSH, installe matplotlib, copie le projet
#     --key "<cle>"     cle publique SSH du maitre (affichee par le setup du maitre)
#     --authkey <cle>   cle d'authentification Tailscale (sinon : lien de connexion affiche)
#     --no-tailscale    reseau local commun (meme Wi-Fi/LAN) : pas de Tailscale
#     --name <nom>      nom de la machine (doit etre UNIQUE dans le cluster)
#     --openmpi-only    (re)compile seulement OpenMPI
#
#  Ce que fait le script :
#   1. paquets : gcc, make, ssh, rsync (+ python3-matplotlib sur le maitre)
#   2. OpenMPI ${OMPI_VERSION} compile depuis les sources dans /opt/openmpi
#      -> MEME version sur toutes les VM, quelle que soit la version d'Ubuntu
#   3. compte "mpi" + dossier /home/mpi/mpi_tp (meme chemin partout)
#   4. serveur SSH + cle du maitre autorisee
#   5. nom de machine unique (OpenMPI confond deux VM qui ont le meme nom)
#   6. Tailscale (reseau prive entre les VM, ou qu'elles soient)
# =============================================================================
set -euo pipefail

OMPI_VERSION=4.1.8
OMPI_PREFIX=${OMPI_PREFIX:-/opt/openmpi}
MPI_USER=mpi
MPI_HOME=/home/$MPI_USER
TP_DIR=$MPI_HOME/mpi_tp

info() { printf '\033[1;36m%s\033[0m\n' "$*"; }
ok()   { printf '\033[1;32m%s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m%s\033[0m\n' "$*"; }
die()  { printf '\033[1;31mERREUR : %s\033[0m\n' "$*" >&2; exit 1; }

# -----------------------------------------------------------------------------
# Compilation d'OpenMPI (peut etre appelee seule : source setup-node.sh ; build_openmpi)
# -----------------------------------------------------------------------------
build_openmpi() {
    local prefix=${1:-$OMPI_PREFIX}
    # Tous les noeuds doivent etre compiles A L'IDENTIQUE, quelle que soit la version d'Ubuntu :
    #  - AVEC zlib, sinon "A compressed message ... could not be decompressed" ;
    #  - hwloc et libevent INTERNES (et non ceux du systeme, presents sur certaines versions),
    #    sinon "Data unpack had inadequate space" entre deux VM.
    if [[ -x $prefix/bin/mpirun ]] && "$prefix/bin/mpirun" --version 2>/dev/null | grep -q "$OMPI_VERSION"; then
        if ldd "$prefix/lib/libopen-rte.so" 2>/dev/null | grep -q 'libz\.so' \
           && ! ldd "$prefix/lib/libopen-pal.so" 2>/dev/null | grep -qE 'libhwloc|libevent'; then
            ok "OpenMPI $OMPI_VERSION deja installe dans $prefix"
            return
        fi
        warn "OpenMPI $OMPI_VERSION n'a pas la configuration commune (zlib + hwloc/libevent internes) : recompilation"
    fi
    info "Compilation d'OpenMPI $OMPI_VERSION dans $prefix (10 a 20 minutes, une seule fois)..."
    local tmp; tmp=$(mktemp -d)
    (
        cd "$tmp"
        curl -fL --retry 3 -o ompi.tar.bz2 \
            "https://download.open-mpi.org/release/open-mpi/v${OMPI_VERSION%.*}/openmpi-$OMPI_VERSION.tar.bz2"
        tar xjf ompi.tar.bz2
        cd "openmpi-$OMPI_VERSION"
        # Fortran inutile pour le TP (et c'est la partie la plus longue a compiler)
        ./configure --prefix="$prefix" --disable-mpi-fortran --enable-silent-rules \
            --with-hwloc=internal --with-libevent=internal --with-pmix=internal > configure.log 2>&1 \
            || { tail -30 configure.log; exit 1; }
        make -j"$(nproc)" > make.log 2>&1 || { tail -40 make.log; exit 1; }
        # ancienne installation effacee : sinon ses plugins (ex. mca_hwloc_external.so) resteraient
        [[ -x $prefix/bin/mpirun ]] && rm -rf "$prefix"
        make install > install.log 2>&1 || { tail -20 install.log; exit 1; }
    ) || die "echec de la compilation d'OpenMPI (voir les lignes ci-dessus)"
    rm -rf "$tmp"
    ok "OpenMPI $OMPI_VERSION installe : $("$prefix/bin/mpirun" --version | head -1)"
}

main() {
    local master=0 key="" authkey="" name="" only_ompi=0 no_ts=0
    while [[ $# -gt 0 ]]; do
        case $1 in
            --master) master=1 ;;
            --no-tailscale|--lan) no_ts=1 ;;
            --key) key=${2:-}; shift ;;
            --authkey) authkey=${2:-}; shift ;;
            --name) name=${2:-}; shift ;;
            --openmpi-only) only_ompi=1 ;;
            -h|--help) sed -n '2,27p' "$0"; exit 0 ;;
            *) die "option inconnue : $1 (voir --help)" ;;
        esac
        shift
    done
    [[ $EUID -eq 0 ]] || die "lancez ce script avec sudo"
    grep -qi ubuntu /etc/os-release || warn "Ce script est prevu pour Ubuntu."

    # 1. Paquets
    info "[1/6] Paquets systeme"
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq
    local pkgs=(build-essential curl bzip2 ca-certificates openssh-server rsync zlib1g-dev)
    [[ $master -eq 1 ]] && pkgs+=(python3 python3-matplotlib)
    apt-get install -y -qq "${pkgs[@]}" > /dev/null

    # 2. OpenMPI
    info "[2/6] OpenMPI $OMPI_VERSION"
    build_openmpi "$OMPI_PREFIX"
    echo "$OMPI_PREFIX/lib" > /etc/ld.so.conf.d/openmpi.conf && ldconfig
    cat > /etc/profile.d/openmpi.sh <<EOF
export PATH=$OMPI_PREFIX/bin:\$PATH
export HWLOC_COMPONENTS=-gl,-opencl
EOF
    [[ $only_ompi -eq 1 ]] && exit 0

    # 3. Compte mpi
    info "[3/6] Compte '$MPI_USER' et dossier $TP_DIR"
    if ! id "$MPI_USER" &>/dev/null; then
        useradd -m -s /bin/bash "$MPI_USER"
        ok "Compte $MPI_USER cree (sans mot de passe : acces uniquement par cle SSH)"
    fi
    # PATH d'OpenMPI aussi pour les connexions SSH non interactives (mpirun)
    grep -q "$OMPI_PREFIX/bin" "$MPI_HOME/.bashrc" 2>/dev/null \
        || sed -i "1i export PATH=$OMPI_PREFIX/bin:\$PATH" "$MPI_HOME/.bashrc"
    # hwloc d'Ubuntu : sans ca, le plugin GL bloque mpirun/orted sur une VM avec bureau
    grep -q HWLOC_COMPONENTS "$MPI_HOME/.bashrc" \
        || sed -i "1i export HWLOC_COMPONENTS=-gl,-opencl" "$MPI_HOME/.bashrc"
    mkdir -p "$TP_DIR" "$MPI_HOME/.ssh"
    chmod 700 "$MPI_HOME/.ssh"
    touch "$MPI_HOME/.ssh/authorized_keys"
    chmod 600 "$MPI_HOME/.ssh/authorized_keys"

    if [[ $master -eq 1 ]]; then
        # Copie du projet dans le chemin commun
        local src; src=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
        if [[ -d $src/src && $src != "$TP_DIR" ]]; then
            rsync -a --exclude bin --exclude results --exclude rapport "$src"/ "$TP_DIR"/
            ok "Projet copie dans $TP_DIR"
        fi
        find "$TP_DIR" -name '*.sh' -exec sed -i 's/\r$//' {} +   # fins de ligne Windows
        chmod +x "$TP_DIR"/linux/*.sh 2>/dev/null || true
    fi
    chown -R "$MPI_USER:$MPI_USER" "$MPI_HOME"

    # 4. SSH
    info "[4/6] Serveur SSH"
    systemctl enable --now ssh > /dev/null 2>&1 || systemctl enable --now sshd > /dev/null 2>&1 || true
    if [[ -n $key ]]; then
        [[ $key == ssh-* ]] || die "--key doit commencer par ssh-ed25519 ou ssh-rsa"
        grep -qxF "$key" "$MPI_HOME/.ssh/authorized_keys" || echo "$key" >> "$MPI_HOME/.ssh/authorized_keys"
        ok "Cle du maitre autorisee"
    fi
    if [[ $master -eq 1 ]]; then
        [[ -f $MPI_HOME/.ssh/id_ed25519 ]] \
            || sudo -u "$MPI_USER" ssh-keygen -q -t ed25519 -N "" -f "$MPI_HOME/.ssh/id_ed25519"
        local pub; pub=$(cat "$MPI_HOME/.ssh/id_ed25519.pub")
        grep -qxF "$pub" "$MPI_HOME/.ssh/authorized_keys" || echo "$pub" >> "$MPI_HOME/.ssh/authorized_keys"
    fi
    chown -R "$MPI_USER:$MPI_USER" "$MPI_HOME/.ssh"

    # 5. Nom unique
    info "[5/6] Nom de la machine"
    if [[ -z $name && $(hostname) != mpi-* ]]; then
        name="mpi-$(head -c 4 /etc/machine-id)"
    fi
    if [[ -n $name && $name != "$(hostname)" ]]; then
        local old; old=$(hostname)
        hostnamectl set-hostname "$name"
        sed -i "s/\b$old\b/$name/g" /etc/hosts
        grep -q "127.0.1.1" /etc/hosts || echo "127.0.1.1 $name" >> /etc/hosts
        ok "Nom de la machine : $old -> $name"
    fi

    # 6. Reseau : Tailscale, ou reseau local commun
    local ip
    if [[ $no_ts -eq 1 ]]; then
        info "[6/6] Reseau local (sans Tailscale)"
        # IP du reseau local (on ignore le NAT VirtualBox 10.0.2.x et Docker 172.17.x)
        ip=$(hostname -I | tr ' ' '\n' | grep -E '^[0-9.]+$' | grep -v -e '^10\.0\.2\.' -e '^172\.17\.' | head -1)
        if [[ -z $ip ]]; then
            ip=$(hostname -I | awk '{print $1}')
            warn "Seule l'IP NAT de VirtualBox ($ip) est disponible : les autres VMs ne pourront pas la joindre."
            warn "Eteignez la VM -> Configuration -> Reseau -> Mode d'acces : 'Acces par pont' (carte Wi-Fi)."
        fi
    else
        info "[6/6] Tailscale"
        command -v tailscale > /dev/null || curl -fsSL https://tailscale.com/install.sh | sh
        if ! tailscale ip -4 > /dev/null 2>&1; then
            if [[ -n $authkey ]]; then
                tailscale up --authkey "$authkey" --hostname "$(hostname)"
            else
                warn "Ouvrez le lien ci-dessous et connectez-vous au tailnet DU GROUPE :"
                tailscale up --hostname "$(hostname)"
            fi
        fi
        ip=$(tailscale ip -4 | head -1)
    fi

    echo
    ok "=== VM prete : $(hostname) ==="
    echo "  OpenMPI   : $("$OMPI_PREFIX/bin/mpirun" --version | head -1)"
    echo "  Adresse   : $ip $([[ $no_ts -eq 1 ]] && echo '(reseau local)' || echo '(Tailscale)')"
    echo "  vCPU      : $(nproc)"
    echo
    echo "Ligne a ajouter dans linux/hosts sur le maitre :"
    echo "    $ip   slots=$(nproc)"
    if [[ $master -eq 1 ]]; then
        echo
        warn "Cle publique du maitre, a envoyer aux coequipiers (elle n'est pas secrete) :"
        echo "    $(cat "$MPI_HOME/.ssh/id_ed25519.pub")"
        echo
        echo "Ensuite, travaillez en tant que mpi :   sudo -iu mpi   puis   cd ~/mpi_tp"
    fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then main "$@"; fi
