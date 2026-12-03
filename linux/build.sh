#!/usr/bin/env bash
# Compile les 3 programmes MPI dans bin/ avec le mpicc d'OpenMPI.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

command -v mpicc > /dev/null || die "mpicc introuvable : lancez d'abord sudo bash linux/setup-node.sh"
mkdir -p "$BIN_DIR"
for p in "${PROGS[@]}"; do
    # gnu11 (et non c99) : usleep() n'est declare qu'avec les extensions POSIX/GNU
    mpicc -O2 -std=gnu11 -Wall "$ROOT/src/$p.c" -o "$BIN_DIR/$p"
done
ok "Compilation OK sur $(hostname) ($(mpirun --version | head -1))"
