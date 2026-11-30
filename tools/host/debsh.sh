#!/bin/bash
# debsh.sh '<command>' [wait_seconds] [port]
#
# Run a command in the *Debian* shell that our /init exposes on TCP 2323/2324
# (socat + pty).  This is NOT tools/host/tvsh.sh: that one goes through adb to
# Android's root shell and must stay as it is (preflight, clear-bcb, set-env-rec
# and the run loop all call it).  Use this one once the box has switch_root'ed
# into the tree on /data.
#
# When sshd is up, prefer plain ssh/scp -- it does not have the pty problems below.
#
# Measured behaviour of the pty, so nobody repeats today's mistakes:
#   * `printf 'cmd\n' | nc -q N` works, but N must outlast the command; -q 2
#     silently truncated slower commands and looked like "it hangs / no output".
#   * Wrapping the printf in { ...; sleep N; } to hold stdin open was worse.
#   * Anything slow must run detached and log to a file, then be read later:
#       setsid sh /root/x.sh > /root/x.log 2>&1 &
set -u
CMD=${1:?usage: debsh.sh '<command>' [wait_s] [port]}
WAIT=${2:-8}
PORT=${3:-2323}
TV=${TV:-192.168.10.61}
printf '%s\n' "$CMD" | nc -q "$WAIT" "$TV" "$PORT"
