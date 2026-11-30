#!/bin/bash
# tvsh.sh '<command>' [wait_seconds] [port]
#
# Run a command in the board's shell (socat + pty on TCP 2323/2324) and print its
# output.  Measured behaviour of that pty, so the next person does not repeat it:
#
#   * `printf 'cmd\n' | nc -q N` works, provided N is long enough for the command
#     to finish (2 s silently truncated slower commands -> false "no output",
#     false "it hangs").
#   * Keeping stdin open with a `sleep` around the printf did NOT work here; the
#     simple form is the one that behaves.
#   * Anything slow must run detached and write a file; poll the file later
#     (`setsid sh script.sh > log 2>&1 &`), because a command that outlives the
#     connection loses its output.
set -u
CMD=${1:?usage: tvsh.sh '<command>' [wait_s] [port]}
WAIT=${2:-8}
PORT=${3:-2323}
TV=${TV:-192.168.10.61}
printf '%s\n' "$CMD" | nc -q "$WAIT" "$TV" "$PORT"
