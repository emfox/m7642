#!/bin/bash
# board-wait.sh <tag> -- flash, then wait *passively* until the black box shows that
# /init started the shell, and only then connect once and keep that session.
#
# Polling the TCP port is wrong: busybox "nc -l" serves exactly one connection, so a
# probe that connects before the shell is ready burns the only chance.  The medium is
# a passive witness, so we watch that instead.
set -u
TAG=${1:?usage: board-wait.sh <tag>}
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
TRIES=${2:-6}

newest_shell_line() {
	python3 - "$ROOT" <<'PY'
import struct,glob,os,sys
root=sys.argv[1]
f=sorted(glob.glob(os.path.join(root,'..','m7642-build','logs','bb-2026*.img')), key=os.path.getmtime)[-1]
d=open(f,'rb').read(); BASE=496; MAGIC=0x3436374d
def blk(n):
    o=(n-BASE)*512
    return d[o:o+512] if 0<=o and o+512<=len(d) else b''
recs=[]
for i in range(520,520+512):
    r=blk(i)
    if len(r)<512 or struct.unpack_from('<I',r,0)[0]!=MAGIC: continue
    _,ver,tag,b,seq,ms,ln,_=struct.unpack_from('<IIIIIIII',r,0)
    recs.append((b,r[32:32+min(ln,480)].decode('latin1','replace')))
if not recs: print(""); raise SystemExit
nb=max(b for b,_ in recs)
for b,t in recs:
    if b==nb and 'shell: starting' in t:
        print("boot %d: %s" % (nb, t.strip()[:80])); raise SystemExit
print("boot %d: no shell line yet" % nb)
PY
}

for i in $(seq 1 "$TRIES"); do
	echo "== attempt $i/$TRIES: flash $TAG"
	FAST=0 WAIT_S=${WAIT_S:-40} "$ROOT/tools/host/run-image.sh" "$TAG" >"$ROOT/logs/run-$TAG-wait.log" 2>&1
	for w in $(seq 1 20); do
		"$ROOT/tools/host/bb-read.sh" >/dev/null 2>&1
		line=$(newest_shell_line)
		case "$line" in *"shell: starting"*) echo "== $line"; exit 0;; esac
		sleep 4
	done
	echo "   (no shell line this attempt)"
done
echo "== gave up" >&2; exit 1
