#!/bin/sh
# sshd.sh -- bring up dropbear out of the initramfs, and make its diagnostics
# land on the black box instead of a console nobody can read (this board has no
# serial port).
#
# Two hard lessons are baked in here:
#
#  1. dropbear must be STATIC.  The first ts2 image shipped a "half static" PIE
#     binary (no DT_NEEDED, but undefined libc symbols and a PT_INTERP); all it
#     produced was "sshd listening=0", and its loader error reached neither p12
#     (the kernel only copies lines tagged "m7642: bb[") nor the DRAM page
#     (Android had already booted over it).
#  2. Everything it says must be tagged, for the same reason.
#
# Every line written as "m7642: bb[0/0]<S|R>: ..." is picked up by
# arch/arm64/kernel/m7642-bblog.c and lands in the p12 ring; that is what makes
# a failed exec, a missing host key or a bind error readable after a reset.
set -u

BB=/bin/busybox
bb() {	# bb <S|R> <text>
	printf 'm7642: bb[0/0]%s: %s\n' "$1" "$2" > /dev/kmsg 2>/dev/null || :
}

bb S "sshd.sh: start"

[ -x /sbin/dropbear ] || { bb R "sshd.sh: /sbin/dropbear MISSING"; exit 1; }
for k in /etc/dropbear/db_ed25519_host_key /etc/dropbear/db_rsa_host_key \
	 /etc/dropbear/db_ecdsa_host_key; do
	[ -r "$k" ] || bb R "sshd.sh: host key NOT readable: $k"
done
[ -r /root/.ssh/authorized_keys ] || bb R "sshd.sh: authorized_keys NOT readable"
[ -r /etc/passwd ] || bb R "sshd.sh: /etc/passwd missing (login would fail)"
# Static binary: prove it before exec'ing, so "cannot run" is a record and not
# a silent death.  -V prints the version to stderr and exits.
v=$(/sbin/dropbear -V 2>&1 | head -1)
bb R "sshd.sh: dropbear self-test: ${v:-NO OUTPUT}"

mkdir -p /etc/dropbear /run /root/.ssh /dev/pts /var/log /var/run 2>/dev/null || :

# The initramfs is packed by an unprivileged user, so every file inside it is
# owned by uid 1000.  dropbear's strict mode then refuses to authenticate and
# the reason only shows up in its own log:
#   "/root/.ssh must be owned by user or root, and not writable by group or others"
# (measured: boot 2, 2026-12-10 22:4x -- two connection attempts, both "Exit
# before auth").  Fix the ownership and record what it was, so the next image
# does not have to rediscover this.
bb R "sshd.sh: authorized_keys before: $(ls -ln /root/.ssh/authorized_keys 2>/dev/null | awk '{print "uid="$3" gid="$4" mode="$1}')"
$BB chown 0:0 /root /root/.ssh /root/.ssh/authorized_keys 2>/dev/null || bb R "sshd.sh: chown /root/.ssh FAILED"
$BB chown 0:0 /etc/dropbear /etc/dropbear/* 2>/dev/null || :
$BB chmod 700 /root /root/.ssh 2>/dev/null || :
$BB chmod 600 /root/.ssh/authorized_keys 2>/dev/null || :
$BB chmod 600 /etc/dropbear/* 2>/dev/null || :
bb R "sshd.sh: authorized_keys after: $(ls -ln /root/.ssh/authorized_keys 2>/dev/null | awk '{print "uid="$3" gid="$4" mode="$1}')"

# ssh needs a pty; without devpts the session dies at "PTY allocation request
# failed", which looks exactly like "sshd is up but the board rejects me".
grep -q " /dev/pts " /proc/mounts 2>/dev/null || $BB mount -t devpts devpts /dev/pts 2>/dev/null || :
grep -q " /run " /proc/mounts 2>/dev/null || $BB mount -t tmpfs tmpfs /run 2>/dev/null || :

bb S "sshd.sh: exec dropbear"
# Forward a bounded number of dropbear's own lines into the black box: unbounded
# forwarding would push the ladder out of the 512-record ring.
n=0
/sbin/dropbear -F -E \
	-r /etc/dropbear/db_ed25519_host_key \
	-r /etc/dropbear/db_rsa_host_key \
	-r /etc/dropbear/db_ecdsa_host_key \
	-p 22 -P /run/dropbear.pid 2>&1 | while IFS= read -r l; do
		n=$((n + 1))
		[ "$n" -le 20 ] && bb R "sshd: $l"
	done
bb R "sshd.sh: dropbear exited"
exit 0
