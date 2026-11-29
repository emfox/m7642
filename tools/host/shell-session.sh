#!/bin/bash
# shell-session.sh <tag> -- flash an image that serves the resident debug shell, make
# the listener persistent, and attach.
#
# The image must carry: the proven /init with the shell hook, a *64-bit static*
# busybox at /bin/sh, and /etc/m7642-shell in the initramfs
# (Documentation/mstar/m7642/UPSTREAM.md section 45).
#
# busybox "nc -l" serves exactly one connection, and the hook in /init starts it once.
# So the first session is used as a bootstrap: it starts a self-respawning listener,
# after which any number of sessions can be opened.
set -u
TAG=${1:?usage: shell-session.sh <tag>}
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
TV=${TV:-192.168.10.61}
PORT=${PORT:-2323}
PERSIST=${PERSIST:-2324}

FAST=0 WAIT_S=${WAIT_S:-40} "$ROOT/tools/host/run-image.sh" "$TAG" >"$ROOT/logs/run-$TAG-shell.log" 2>&1 &

BOOTSTRAP='setsid /bin/sh -c "while true; do /bin/busybox nc -l -p '"$PERSIST"' -e /bin/sh; done" </dev/null >/dev/null 2>&1 &
echo BOOTSTRAPPED'

for i in $(seq 1 90); do
	out=$(printf 'echo READY\n%s\nexit\n' "$BOOTSTRAP" | timeout 4 nc -q 3 "$TV" "$PORT" 2>/dev/null)
	if echo "$out" | grep -q BOOTSTRAPPED; then
		echo "== resident shell is up (poll ${i}); persistent listener on $TV:$PERSIST"
		sleep 2
		exec nc "$TV" "$PERSIST"
	fi
	if echo "$out" | grep -q READY; then
		echo "== shell answered but bootstrap output was lost; retrying" >&2
	fi
	sleep 2
done
echo "== shell never answered; see $ROOT/logs/run-$TAG-shell.log" >&2
exit 1
