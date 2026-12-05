#!/bin/bash
# Read a physical window on the board through /dev/mem and save it locally.
#
#   tools/host/mmio-read.sh <phys-addr> <length> <label> [host]
#
# Produces artifacts/mmio/<label>.txt in the probeRW hexdump format, so a GOP
# window can be compared against artifacts/gop-1f240000.txt with plain diff.
# Read-only by construction: see mmio-dump.c.
set -u

REPO=$(cd "$(dirname "$0")/../.." && pwd)
BUILD=${MSTAR_WORK:-$HOME/coding/m7642-build}
CC=$BUILD/toolchain/gcc13/bin/aarch64-buildroot-linux-gnu-gcc
SRC=$REPO/tools/host/mmio-dump.c
BIN=$BUILD/tmp/mmio-dump
KEY=$BUILD/keys/id_m7642

addr=${1:?usage: mmio-read.sh <phys-addr> <length> <label> [host]}
len=${2:?}
label=${3:?}
host=${4:-192.168.10.61}
out=$REPO/artifacts/mmio/$label.txt

mkdir -p "$BUILD/tmp" "$REPO/artifacts/mmio"
[ -x "$BIN" ] && [ "$BIN" -nt "$SRC" ] || {
	"$CC" -static -O2 -o "$BIN" "$SRC" || exit 1
	echo "built $BIN"
}

ssh_run() {
	ssh -F /dev/null -i "$KEY" -o StrictHostKeyChecking=no \
	    -o UserKnownHostsFile=/dev/null -o BatchMode=yes -o ConnectTimeout=10 \
	    "root@$host" "$@"
}

scp -q -F /dev/null -i "$KEY" -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null "$BIN" "root@$host:/tmp/mmio-dump" || exit 1
ssh_run "/tmp/mmio-dump $addr $len -" > "$out" || exit 1
echo "== $out  ($(grep -c ':.* ' "$out") lines)"
head -3 "$out"
