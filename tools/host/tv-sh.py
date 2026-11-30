#!/usr/bin/env python3
"""Talk to the board's shell on TCP 2323/2324 and print ALL of the output.

Why this exists: the shells are served by `socat ... EXEC:/bin/sh,pty`, and with
`nc` the tail of the output routinely got lost -- the connection closed while the
pty still held the last lines.  That produced several wrong conclusions here
("ip link show hangs", "iw dev hangs", "no module found"): the command had worked
and the output was simply gone.  This reader appends a sentinel `echo` and keeps
reading until it sees it, so a missing result now really means "no result".

  tv-sh.py '<command>' [timeout_s] [port]

Exit status: 0 if the sentinel came back, 3 on timeout (output still printed).
"""
import socket
import sys
import time

TV = "192.168.10.61"
cmd = sys.argv[1] if len(sys.argv) > 1 else "echo no-command"
timeout = float(sys.argv[2]) if len(sys.argv) > 2 else 30.0
port = int(sys.argv[3]) if len(sys.argv) > 3 else 2323
sentinel = "__TVSH_DONE_%d__" % int(time.time() * 1000)

s = socket.create_connection((TV, port), timeout=10)
s.settimeout(1.0)
s.sendall(("%s\necho %s\n" % (cmd, sentinel)).encode())

buf = b""
end = time.time() + timeout
ok = False
while time.time() < end:
    try:
        chunk = s.recv(65536)
    except socket.timeout:
        continue
    except OSError:
        break
    if not chunk:
        break
    buf += chunk
    if sentinel.encode() in buf:
        ok = True
        break
s.close()

text = buf.decode("utf-8", "replace")
# Drop the echoed command line(s) and the sentinel itself: they are noise.
out = [ln for ln in text.splitlines()
       if sentinel not in ln and not ln.startswith(cmd.split("\n")[0][:40])]
print("\n".join(out))
sys.exit(0 if ok else 3)
