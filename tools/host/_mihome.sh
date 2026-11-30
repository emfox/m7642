#!/bin/bash
# Shared helpers for poweroff/poweron/ir-switch/powercycle.
# The Mi Home side has three distinct things, and conflating them cost us a day:
#   * the smart PLUG (siid=2 piid=1, action aiid=1) -- the only thing that really
#     cuts power; a POWER press while the TV is in recovery does nothing.
#   * the IR POWER key (ir-send) -- only wakes the TV from standby.
#   * adb reboot -- not the same as a power cut and never use it for that.
set -u
M=${MIHOME:-$HOME/.local/bin/mihome-ctl}
DID=${DID:-2188570626}
REMOTE=${REMOTE:-电视}

plug_state() {   # True / False, empty when unreachable
	timeout 10 "$M" prop-get --did "$DID" --siid 2 --piid 1 2>/dev/null |
		tail -1 | sed 's/.*= *//'
}

plug_toggle() {
	timeout 12 "$M" action --did "$DID" --siid 2 --aiid 1 >/dev/null 2>&1
}

# plug_set <True|False> [timeout_s]
plug_set() {
	local want=$1 deadline=$(( $(date +%s) + ${2:-40} ))
	while [ "$(date +%s)" -lt "$deadline" ]; do
		[ "$(plug_state)" = "$want" ] && return 0
		plug_toggle
		sleep 2
	done
	return 1
}

ir_power() {
	timeout 15 "$M" ir-send --remote "$REMOTE" --key POWER 2>&1 | tail -1
}
