#!/bin/bash
# tvsh.sh '<shell command>'  -- run one root shell command on the TV, retrying
#
# Android production adbd is UID 2000; its factory su currently does not
# elevate `su -c` for shell callers.  The box has a root loop watching
# /data/local/tmp/tvroot.cmd (see documentation notes 89).  Prefer that
# channel when present, and keep the historical su -c path as fallback.
set -u
ADB=/home/emfox/coding/m7642/tools/tv/adb/platform-tools/adb
TV=${TV:-192.168.10.61:5555}
CMD=${1:?usage: tvsh.sh '<command>'}

adb_do() {
	timeout 8 "$ADB" connect "$TV" >/dev/null 2>&1
}

# Prefer the root loop; it is root-owned and watches tvroot.cmd.
if adb_do; then
	tmp=$(mktemp)
	{
		echo '#!/system/bin/sh'
		printf '%s\n' "$CMD"
		echo 'chmod 666 /data/local/tmp/tvroot.out'
	} > "$tmp"
	if timeout 10 "$ADB" -s "$TV" push "$tmp" /data/local/tmp/tvsh-cmd.sh >/dev/null 2>&1; then
		rm -f "$tmp"
		adb_do
		timeout 8 "$ADB" -s "$TV" shell 'rm -f /data/local/tmp/tvroot.out; printf "%s\n" "sh /data/local/tmp/tvsh-cmd.sh" > /data/local/tmp/tvroot.cmd' >/dev/null 2>&1
		for i in $(seq 1 40); do
			sleep 0.25
			out=$(timeout 8 "$ADB" -s "$TV" shell 'cat /data/local/tmp/tvroot.out 2>/dev/null' 2>/dev/null | tr -d '\r')
			case "$out" in
			*DONE*) printf '%s\n' "$out" | grep -v '^DONE$'; exit 0 ;;
			esac
		done
	else
		rm -f "$tmp"
	fi
fi

for k in 1 2 3 4 5; do
	if [ "$k" -gt 2 ]; then
		timeout 8 "$ADB" kill-server >/dev/null 2>&1
		timeout 12 "$ADB" start-server >/dev/null 2>&1
	fi
	adb_do
	out=$(timeout 90 "$ADB" -s "$TV" shell "su -c '$CMD'" </dev/null 2>&1 | tr -d '\r')
	case "$out" in
	*"not found"*|*"no devices"*|*"error: "*)
		sleep 2 ;;
	*) printf '%s\n' "$out"; exit 0 ;;
	esac
done
echo "tvsh: cannot reach $TV" >&2
exit 1
