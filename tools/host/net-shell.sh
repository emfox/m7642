#!/bin/bash
# net-shell.sh -- talk to the resident m7642 debug shell (initramfs, tcp/2323).
#
#   tools/host/net-shell.sh                 # interactive
#   tools/host/net-shell.sh 'dmesg'         # one command
#   tools/host/net-shell.sh 'cat /proc/net/dev'
#
# The kernel must have been built with m7642_shell=1 in its command line (see
# Documentation/mstar/m7642/UPSTREAM.md section 39): /init then stays resident
# instead of handing over to the factory kernel, and serves these commands:
#   dmesg | cat <path> | ls <dir> | w <path> <value> | ifconfig | reboot | exit
set -u
TV=${TV:-192.168.10.61}
PORT=${PORT:-2323}
if [ $# -gt 0 ]; then
	printf '%s\n' "$*" | timeout 20 nc -q 2 "$TV" "$PORT"
else
	exec nc "$TV" "$PORT"
fi
