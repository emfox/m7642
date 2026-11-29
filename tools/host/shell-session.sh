#!/bin/bash
# shell-session.sh <tag> -- flash an image that serves the resident debug shell and
# attach to it as soon as it answers.
#
# The image must carry (a) the proven /init with the shell hook, (b) a *64-bit static*
# busybox at /bin/sh, and (c) /etc/m7642-shell in the initramfs.  See
# Documentation/mstar/m7642/UPSTREAM.md section 45.
#
# The window is limited by the 60 s watchdog (m7642_wdg=60): the shell answers from
# the moment /init configures eth0 until the watchdog resets the box, so this script
# polls continuously while the image boots.
set -u
TAG=${1:?usage: shell-session.sh <tag>}
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
TV=${TV:-192.168.10.61}
PORT=${PORT:-2323}

FAST=0 WAIT_S=${WAIT_S:-40} "$ROOT/tools/host/run-image.sh" "$TAG" >"$ROOT/logs/run-$TAG-shell.log" 2>&1 &
RUN=$!

for i in $(seq 1 90); do
	if printf 'echo READY; uname -m\n' | timeout 3 nc -q 2 "$TV" "$PORT" 2>/dev/null | grep -q READY; then
		echo "== shell is up (after ${i}s of polling) -- interactive session, 'exit' to close"
		exec nc "$TV" "$PORT"
	fi
	sleep 2
done
echo "== shell never answered; see logs/run-$TAG-shell.log" >&2
kill $RUN 2>/dev/null
exit 1
