#!/bin/sh
# Debian root, runlevel 2 equivalent: bring the network up and start sshd.
#
# ---------------------------------------------------------------------------
# RECONSTRUCTED 2026-12-09 from the behaviour observed on the board -- the
# original lives only at /data/local/root/etc/m7642/runlevel2.sh (1132 bytes)
# and could not be read back because the box was powered down.  Diff it
# against that file before trusting this copy byte for byte.
#
# What it has to do, and why (all measured):
#   * m7642-net start  -- static IPv4 on eth0.  The vendor emac defers itself
#     by 20 s (m7642_emac_late), so the interface must be waited for, not
#     touched at a guessed time; m7642-net does that and logs to the black box.
#   * /run/sshd must exist BEFORE sshd starts.  rcS replaces /run with a fresh
#     tmpfs (S01mountkernfs.sh), so whoever calls this must create it after
#     rcS -- init.m7642 does.  Without it sshd dies with
#     "Missing privilege separation directory: /run/sshd" and exits 255.
#   * /dev/pts must be a devpts mount or sshd cannot allocate a pty.
# ---------------------------------------------------------------------------

L=/mnt/m7642-trace.log
step() { echo "m7642-trace: $*" >> $L 2>/dev/null; }

mkdir -p /run/sshd /dev/pts
/bin/mount -t devpts devpts /dev/pts 2>/dev/null

if [ -x /etc/init.d/m7642-net ]; then
	/etc/init.d/m7642-net start
	step "m7642-net rc=$?"
else
	step "m7642-net MISSING"
fi

# sshd: -D would keep it in the foreground; run it detached and verify.
if [ -x /usr/sbin/sshd ]; then
	/usr/sbin/sshd 2>>/mnt/sshd.err
	step "sshd rc=$?"
else
	step "sshd MISSING"
fi

step "runlevel2 done"
exit 0
