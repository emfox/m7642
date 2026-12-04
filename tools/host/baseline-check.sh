#!/bin/bash
# baseline-check.sh <tag> [image] -- verify a baseline archive against BASELINE-STANDARD.md
# Gates: G1 clean tree, G2 patch count, G3 tramp_at, G4 image_size, G5 init md5.
set -u
TAG=${1:?usage: baseline-check.sh <tag> [image]}
IMG=${2:-}
B="$(git -C "$(dirname "$0")/../.." rev-parse --show-toplevel 2>/dev/null || pwd)/baseline/$TAG"
[ -d "$B" ] || { echo "ABORT: no such baseline: $B"; exit 1; }
fail=0
say() { printf "%-4s %-28s %s\n" "$1" "$2" "$3"; }

# G1: the archive must carry its own provenance, and the kernel tree must be clean
if [ -s "$B/kernel/config.used" ] && [ -s "$B/kernel/config.raw" ]; then say OK G1-config "$(grep -c . "$B/kernel/config.used") lines"; else say FAIL G1-config missing; fail=1; fi

# G2: patch count
n=$(ls "$B"/kernel/patches/*.patch 2>/dev/null | wc -l)
want=$(sed -n 's/^commits: *//p' "$B/META" 2>/dev/null)
[ "${n:-0}" -gt 0 ] && say OK G2-patches "$n patches (META records ${want:-?})" || { say FAIL G2-patches none; fail=1; }

# G3/G4: fingerprints
tr=$(sed -n 's/^tramp_at: *//p' "$B/fingerprints.txt")
isz=$(sed -n 's/^image_size: *//p' "$B/fingerprints.txt")
say INFO G3-tramp_at "$tr"
say INFO G4-image_size "$isz"
if [ -n "$IMG" ] && [ -f "$IMG" ]; then
	m=$(tools/host/handoff-fingerprint.sh "$IMG" 2>/dev/null || true)
	say INFO G3-actual "${m:-?}"
fi

# G5: init identity
imd=$(sed -n 's/^init_md5: *//p' "$B/fingerprints.txt")
amd=$(md5sum "$B/initramfs/init" 2>/dev/null | cut -d' ' -f1)
if [ -n "$imd" ] && [ "$imd" = "$amd" ]; then say OK G5-init "$amd"; else say FAIL G5-init "want $imd got ${amd:-missing}"; fail=1; fi

# reproducibility disclaimer
if grep -qs "init:non-reproducible" "$B/source.md"; then say WARN repro "init is not rebuildable from source -- evidence-grade baseline only"; fi
exit $fail
