#!/bin/bash
# wait-boot.sh [max_seconds] -- return the moment EITHER Debian (ssh) or Android (adb) is up.
#
# The old loops waited only for Debian, so a failed image cost the full timeout even though
# Android had come back in ~40 s (the BCB is single-shot and /init resets on failure).
# Prints "debian <ip>" or "android" and exits 0/1.
set -u
MAX=${1:-150}
ROOT=$HOME/coding/m7642
ADB=$ROOT/tools/tv/adb/platform-tools/adb
KEY=$HOME/coding/m7642-build/keys/id_m7642
DEB_IPS=${DEB_IPS:-"192.168.10.61 192.168.10.250"}
t0=$(date +%s)
while [ $(( $(date +%s) - t0 )) -lt "$MAX" ]; do
	for ip in $DEB_IPS; do
		if timeout 4 ssh -F /dev/null -i "$KEY" -o StrictHostKeyChecking=no \
		     -o UserKnownHostsFile=/dev/null -o BatchMode=yes -o ConnectTimeout=3 \
		     root@$ip true 2>/dev/null; then
			echo "debian $ip"; exit 0
		fi
	done
	timeout 5 "$ADB" connect 192.168.10.61:5555 >/dev/null 2>&1
	if timeout 5 "$ADB" shell 'test 1' >/dev/null 2>&1; then echo "android"; exit 1; fi
	sleep 2
done
echo "timeout"; exit 2
