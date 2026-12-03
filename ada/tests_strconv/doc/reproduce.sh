#!/bin/sh
# Reintroduces one historical upstream bug into a scratch copy of the proved
# strconv library and runs GNATprove on the unit it touches.  Nothing in
# this tree is changed.
#
# usage: ada/tests_strconv/doc/reproduce.sh DIFF SCRATCH_DIR
#
#   DIFF         one of the *.diff files next to this script
#   SCRATCH_DIR  must not exist; it is left in place (remove it afterwards)
#
# The GNATprove output goes to standard output.  See README for what each
# diff reintroduces and what GNATprove reported.
#
# GNATprove runs under "timeout ${TIMEOUT:-3600}" (seconds), as a guard
# on top of the project's own per-prover timeout.
set -eu
[ $# -eq 2 ] || { echo "usage: $0 DIFF SCRATCH_DIR" >&2; exit 2; }
here="$(cd "$(dirname "$0")" && pwd)"
ada="$(cd "$here/../.." && pwd)"
diff_file="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
scratch="$2"
[ ! -e "$scratch" ] || { echo "$scratch exists" >&2; exit 2; }
mkdir -p "$scratch/src"
scratch="$(cd "$scratch" && pwd)"
cp -r "$ada/src/root" "$ada/src/base" "$ada/src/strconv" "$scratch/src/"
cp "$ada/wuffs_common.gpr" "$ada/gnat.adc" "$ada/wuffs_strconv.gpr" "$scratch/"
patch -s -d "$scratch" -p1 < "$diff_file"
# The units the diff touches (a spec counts as its body's unit).
units=$(sed -n 's|^+++ b/src/strconv/\(.*\)\.ad[sb].*|\1.adb|p' "$diff_file" | sort -u)
cd "$ada/prove"
# shellcheck disable=SC2086
timeout "${TIMEOUT:-3600}" alr exec -- gnatprove -P "$scratch/wuffs_strconv.gpr" -u $units || true
