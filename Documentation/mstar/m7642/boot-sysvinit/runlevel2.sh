#!/bin/sh
# sysv-rc's rc2, without sysv-rc.
log() { echo "m7642: bb[0/0]R: sysv: $*" > /dev/kmsg 2>/dev/null; }

# Wait for the device instead of guessing when the driver probes: the vendor
# emac defers itself by 20 s (m7642_emac_late), and an ifup before that is what
# made this look like a Debian bug.
i=0
while [ ! -e /sys/class/net/eth0 ] && [ "$i" -lt 300 ]; do
	sleep 0.1; i=$((i + 1))
done
if [ -e /sys/class/net/eth0 ]; then
	log "eth0 present after ${i}00 ms: $(cat /sys/class/net/eth0/address 2>/dev/null)"
else
	log "eth0 NEVER appeared"
fi

ip addr add 192.168.10.61/24 dev eth0 >/dev/null 2>&1 || log "addr add failed"
ip link set eth0 up >/dev/null 2>&1 || log "link up failed"
ip route add default via 192.168.10.1 >/dev/null 2>&1 || log "route add failed"
log "net configured: $(ip -br addr show eth0 2>/dev/null)"

for s in /etc/rc2.d/S*; do
	[ -x "$s" ] || continue
	case "$s" in
	*macb-handover*|*wifi-24g*)	# bring-up experiments, not for a normal boot
		log "skip $(basename $s)"
		continue ;;
	esac
	log "run $(basename $s)"
	"$s" start >/dev/null 2>&1
	log "$(basename $s): rc=$?"
done
log "runlevel2 done"
