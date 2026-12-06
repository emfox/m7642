#!/bin/sh
# emac-handover.sh -- hand the EMAC node from the vendor driver to macb, with an
# automatic rollback.
#
# The board has no serial console and no usable watchdog, so the only way back
# from a bad macb probe is for the box to stay alive long enough to unbind.  This
# script therefore runs the rollback in the background *before* it touches
# anything: if the link is not passing traffic within ROLLBACK_S seconds, the
# vendor driver gets the node back.
#
# usage: emac-handover.sh [seconds-before-rollback]   (default 25)
#
# It prints what it did at each step so the output survives in a log file; run it
# with `... | tee /root/handover-$(date +%s).log`.
set -u
DEV=1f204000.ethernet
VEND=mstar-emac
NEW=macb
ROLLBACK_S=${1:-25}
LOG=/root/handover.log

say() { echo "[$(date +%H:%M:%S)] $*" | tee -a "$LOG"; }

say "== before: driver=$(basename "$(readlink /sys/bus/platform/devices/$DEV/driver 2>/dev/null)")"
say "== rx_packets=$(cat /sys/class/net/eth0/statistics/rx_packets 2>/dev/null)"

# --- arm the rollback first ---------------------------------------------------
(
	sleep "$ROLLBACK_S"
	rxa=$(cat /sys/class/net/eth0/statistics/rx_packets 2>/dev/null || echo 0)
	sleep 5
	rxb=$(cat /sys/class/net/eth0/statistics/rx_packets 2>/dev/null || echo 0)
	if [ "$rxb" -le "$rxa" ] 2>/dev/null; then
		echo "[$(date +%H:%M:%S)] ROLLBACK: no rx between $rxa and $rxb" >> "$LOG"
		echo "$DEV" > /sys/bus/platform/drivers/$NEW/unbind 2>/dev/null
		echo "$DEV" > /sys/bus/platform/drivers/$VEND/bind 2>/dev/null
		echo "[$(date +%H:%M:%S)] ROLLBACK done: driver=$(basename "$(readlink /sys/bus/platform/devices/$DEV/driver 2>/dev/null)")" >> "$LOG"
	fi
) &
ROLLBACK_PID=$!
say "rollback armed: ${ROLLBACK_S}s + 5s, pid $ROLLBACK_PID"

# --- hand over ----------------------------------------------------------------
echo 1 > /sys/module/macb/parameters/m7642_enable 2>/dev/null || say "WARN: m7642_enable missing"
echo "$DEV" > /sys/bus/platform/drivers/$VEND/unbind || { say "unbind failed"; exit 1; }
say "vendor unbound"
echo "$DEV" > /sys/bus/platform/drivers/$NEW/bind || say "WARN: macb bind returned $?"
say "after bind: driver=$(basename "$(readlink /sys/bus/platform/devices/$DEV/driver 2>/dev/null)")"

ip link set eth0 up || say "WARN: ip link up failed"
ip addr add 192.168.10.61/24 dev eth0 2>/dev/null
say "eth0 up: $(ip -br link show eth0 2>/dev/null)"

# --- evidence ----------------------------------------------------------------
sleep 5
say "rx=$(cat /sys/class/net/eth0/statistics/rx_packets 2>/dev/null) tx=$(cat /sys/class/net/eth0/statistics/tx_packets 2>/dev/null)"
ping -c 3 -W 2 192.168.10.1 2>&1 | tail -3 | tee -a "$LOG"

say "== done; rollback still armed for ${ROLLBACK_S}s"
