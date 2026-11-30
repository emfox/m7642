#!/bin/bash
# tvsh.sh '<shell command>'  -- run one root shell command on the TV, retrying
#
# The TV's adbd drops the TCP connection often (it is the same link the run
# loop uses), so every caller needs the same dance: connect, and on failure
# kill/start the server once, then retry.  This is that dance in one place.
set -u
ADB=/home/emfox/coding/m7642/tools/tv/adb/platform-tools/adb
TV=${TV:-192.168.10.61:5555}
CMD=${1:?usage: tvsh.sh '<command>'}

for k in 1 2 3 4 5; do
	if [ "$k" -gt 2 ]; then
		timeout 8 $ADB kill-server >/dev/null 2>&1
		timeout 12 $ADB start-server >/dev/null 2>&1
	fi
	timeout 8 $ADB connect "$TV" >/dev/null 2>&1
	out=$(timeout 90 $ADB -s "$TV" shell "su -c '$CMD'" </dev/null 2>&1 | tr -d '\r')
	case "$out" in
	*"not found"*|*"no devices"*|*"error: "*)
		sleep 2 ;;
	*) printf '%s\n' "$out"; exit 0 ;;
	esac
done
echo "tvsh: cannot reach $TV" >&2
exit 1
