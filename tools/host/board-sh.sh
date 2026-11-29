#!/bin/bash
# board-sh.sh -- keep ONE connection to the resident debug shell open and feed it
# commands from the host, so a whole debugging session needs a single flash.
#
#   tools/host/board-sh.sh start          # open the channel (keeps nc alive)
#   tools/host/board-sh.sh send 'ls /sys/class/net'
#   tools/host/board-sh.sh tail           # everything received so far
#   tools/host/board-sh.sh stop
#
# Why a FIFO: /init waits for the nc it started, so *any* client disconnect ends the
# session (the kernel then hands over).  Keeping one nc open forever and pumping
# commands through a FIFO gives an interactive channel without that risk.
set -u
TV=${TV:-192.168.10.61}
PORT=${PORT:-2323}
DIR=${DIR:-$HOME/coding/m7642/run/board-sh}
TO=$DIR/to; FROM=$DIR/from

case "${1:-}" in
start)
	mkdir -p "$DIR"; rm -f "$TO" "$FROM"; mkfifo "$TO"; : > "$FROM"
	# hold the write end open forever, otherwise cat sees EOF and nc closes
	( exec 9>"$TO"; sleep 100000 ) &
	echo $! > "$DIR/hold.pid"
	( cat "$TO" | nc "$TV" "$PORT" >> "$FROM" 2>&1 ) &
	echo $! > "$DIR/nc.pid"
	sleep 2
	echo "channel open to $TV:$PORT (from=$(wc -c <"$FROM") bytes)"
	;;
send)
	shift
	printf '%s\n' "$*" > "$TO"
	;;
tail)
	tail -c "${2:-4000}" "$FROM"
	;;
stop)
	[ -f "$DIR/hold.pid" ] && kill "$(cat "$DIR/hold.pid")" 2>/dev/null
	[ -f "$DIR/nc.pid" ] && kill "$(cat "$DIR/nc.pid")" 2>/dev/null
	rm -f "$TO"
	echo stopped
	;;
*)
	sed -n '2,12p' "$0"; exit 1 ;;
esac
