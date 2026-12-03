# Fonctions et configuration communes aux scripts linux/ (charge par "source").

LINUX_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(dirname "$LINUX_DIR")
BIN_DIR=$ROOT/bin
HOSTS_FILE=${HOSTS_FILE:-$LINUX_DIR/hosts}
OMPI_PREFIX=${OMPI_PREFIX:-/opt/openmpi}
MPI_IFACE=${MPI_IFACE:-}   # interface/reseau impose a MPI (vide = detection automatique, voir mpi_net)
PROGS=(tpScatter pmv_lignes pmv_colonnes)
SSH_OPTS=(-o BatchMode=yes -o StrictHostKeyChecking=accept-new -o ConnectTimeout=10)

[[ -x $OMPI_PREFIX/bin/mpirun ]] && export PATH=$OMPI_PREFIX/bin:$PATH

# OpenMPI utilise le hwloc d'Ubuntu, dont le plugin GL tente d'ouvrir l'affichage X
# de la VM : mpirun reste alors bloque ("Authorization required..."). On le desactive.
HWLOC_ENV_LINE='export HWLOC_COMPONENTS=-gl,-opencl'
export HWLOC_COMPONENTS=${HWLOC_COMPONENTS:--gl,-opencl}

info() { printf '\033[1;36m%s\033[0m\n' "$*" >&2; }
ok()   { printf '\033[1;32m%s\033[0m\n' "$*" >&2; }
warn() { printf '\033[1;33m%s\033[0m\n' "$*" >&2; }
die()  { printf '\033[1;31mERREUR : %s\033[0m\n' "$*" >&2; exit 1; }

# Affiche "hote slots" pour chaque ligne active de linux/hosts
read_hosts() {
    [[ -f $HOSTS_FILE ]] || die "fichier introuvable : $HOSTS_FILE"
    sed -e 's/#.*//' "$HOSTS_FILE" | awk 'NF {
        s = 1
        for (i = 2; i <= NF; i++) if ($i ~ /^slots=/) { sub(/slots=/, "", $i); s = $i }
        print $1, s }'
}

total_slots() { read_hosts | awk '{ t += $2 } END { print t + 0 }'; }

# Reseau que MPI doit utiliser (valeur pour btl_tcp_if_include / oob_tcp_if_include) :
#  - MPI_IFACE si defini (ex. MPI_IFACE=enp0s3) ;
#  - "tailscale0" si le maitre (1re ligne de hosts) a une IP Tailscale 100.x ;
#  - sinon le sous-reseau local du maitre, ex. 192.168.1.0/24 : marche quel que soit
#    le nom de l'interface sur chaque VM, et ignore le NAT VirtualBox (10.0.2.15 partout).
mpi_net() {
    if [[ -n $MPI_IFACE ]]; then echo "$MPI_IFACE"; return; fi
    local first cidr a p o1 o2 o3 o4 n
    first=$(read_hosts | head -1 | awk '{print $1}')
    if [[ $first =~ ^100\.([6-9][0-9]|1[01][0-9]|12[0-7])\. ]]; then echo tailscale0; return; fi
    cidr=$(ip -o -4 addr show 2> /dev/null | awk -v ip="$first" '{ split($4, a, "/"); if (a[1] == ip) { print $4; exit } }')
    if [[ -z $cidr ]]; then
        [[ $first =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 0   # nom d'hote : pas de restriction
        cidr=$first/24
    fi
    IFS=/ read -r a p <<< "$cidr"
    IFS=. read -r o1 o2 o3 o4 <<< "$a"
    n=$(( ((o1 << 24) | (o2 << 16) | (o3 << 8) | o4) & ((0xFFFFFFFF << (32 - p)) & 0xFFFFFFFF) ))
    echo "$(( (n >> 24) & 255 )).$(( (n >> 16) & 255 )).$(( (n >> 8) & 255 )).$(( n & 255 ))/$p"
}

# Signature de compilation d'OpenMPI : doit etre IDENTIQUE sur toutes les VM
# (zlib, hwloc et libevent internes ou systeme). Sur une autre VM :
#   ssh h "$(declare -f ompi_sig); ompi_sig /opt/openmpi"
ompi_sig() {
    local p=${1:-$OMPI_PREFIX}
    printf 'zlib=%s ' "$(ldd "$p/lib/libopen-rte.so" | grep -c 'libz\.so')"
    "$p/bin/ompi_info" 2> /dev/null | awk '/MCA (hwloc|event):/ { sub(":", "", $2); printf "%s=%s ", $2, $3 }'
}

# Vrai si l'hote designe cette machine
is_local_host() {
    local h=$1
    [[ $h == localhost || $h == 127.* || $h == "$(hostname)" ]] && return 0
    local ips; ips=$(hostname -I 2>/dev/null; tailscale ip -4 2>/dev/null || true)
    grep -qw -- "$h" <<< "$ips"
}
