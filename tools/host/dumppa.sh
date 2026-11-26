#!/bin/bash
# dumppa.sh <pa> <len> <outfile>  -- dump physical memory from Android with probeRW
#
# probeRW must be on the device (it is pushed by run-image.sh / read-cands.sh).
# Output is turned into a raw binary so it can be fed to objdump.
set -u
PA=${1:?usage: dumppa.sh <pa> <len> <outfile>}
LEN=${2:?}
OUT=${3:?}
ADB=/home/emfox/coding/m7642/tools/tv/adb/platform-tools/adb
TV=192.168.10.60:5555
TMP=$(mktemp /tmp/proberw.XXXXXX)

timeout 60 $ADB -s $TV push "$HOME/coding/m7642/probes/probeRW/probeRW.ko" \
	/data/local/tmp/probeRW.ko >/dev/null 2>&1
"$HOME/coding/m7642/tools/host/tvsh.sh" 'rmmod probeRW' >/dev/null 2>&1
"$HOME/coding/m7642/tools/host/tvsh.sh" "rm -f /data/local/tmp/probeRW.out" >/dev/null
"$HOME/coding/m7642/tools/host/tvsh.sh" \
	"insmod /data/local/tmp/probeRW.ko addr=$PA len=$LEN op=r" >/dev/null
sleep 1
"$HOME/coding/m7642/tools/host/tvsh.sh" 'rmmod probeRW' >/dev/null
sleep 1
"$HOME/coding/m7642/tools/host/tvsh.sh" 'cat /data/local/tmp/probeRW.out' > "$TMP"

python3 - "$TMP" "$OUT" <<'PY'
import re, sys
b = bytearray()
for line in open(sys.argv[1], errors='replace'):
    m = re.match(r'\s*[0-9a-fA-F]{8,16}:((?:\s+[0-9a-fA-F]{2})+)', line)
    if m:
        b += bytes(int(t, 16) for t in m.group(1).split())
open(sys.argv[2], 'wb').write(bytes(b))
print("wrote %d bytes to %s" % (len(b), sys.argv[2]))
PY
rm -f "$TMP"
