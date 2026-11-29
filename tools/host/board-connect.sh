#!/bin/bash
# board-connect.sh <tag> [tries] -- flash until the resident shell answers, then keep
# that one session open (see board-sh.sh).  Booting the image is flaky, and the shell
# serves exactly one connection, so the check IS the session.
set -u
TAG=${1:?usage: board-connect.sh <tag> [tries]}
TRIES=${2:-6}
ROOT=$(cd "$(dirname "$0")/../.." && pwd)

for i in $(seq 1 "$TRIES"); do
	echo "== attempt $i/$TRIES: flashing $TAG"
	FAST=0 WAIT_S=45 "$ROOT/tools/host/run-image.sh" "$TAG" >"$ROOT/logs/run-$TAG-connect.log" 2>&1
	sleep 12
	"$ROOT/tools/host/board-sh.sh" start >/dev/null 2>&1
	"$ROOT/tools/host/board-sh.sh" send 'echo SESSION-OK; uname -m'
	sleep 4
	if "$ROOT/tools/host/board-sh.sh" tail 2000 2>/dev/null | grep -q SESSION-OK; then
		echo "== session up on attempt $i"
		"$ROOT/tools/host/board-sh.sh" tail 400
		exit 0
	fi
	"$ROOT/tools/host/board-sh.sh" stop >/dev/null 2>&1
	sleep 2
done
echo "== no session after $TRIES attempts" >&2
exit 1
