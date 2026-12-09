#!/bin/sh
# sysv-rc's rcS, without sysv-rc: run the standard single-user scripts in
# /etc/rcS.d, in their own S-number order, and log each step where the eMMC
# black box will pick it up (the kernel side copies 'm7642: bb[' lines).
log() { echo "m7642: bb[0/0]S: sysv: $*" > /dev/kmsg 2>/dev/null; }

log "sysinit begin"
for s in /etc/rcS.d/S*; do
	[ -x "$s" ] || continue
	case "$s" in
	*hwclock*)	# no usable RTC here; this one can block, skip it
		log "skip $s (no RTC)"
		continue ;;
	esac
	log "run $(basename $s)"
	"$s" start >/dev/null 2>&1
	log "$(basename $s): rc=$?"
done
log "sysinit done"
