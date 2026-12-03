#!/bin/bash
# mk-config.sh -- (re)generate the kernel .config for the m7642 build tree.
#
# Why this exists: running `make` *inside* the O= directory (e.g.
#   cd linux-735-base && make arch/arm64/kernel/foo.o
# ) makes kbuild read Kconfig with defaults instead of the O= setup, which
# silently rewrites .config: CONFIG_ARM_MSTAR/ARCH_MSTAR disappears and
# CONFIG_ARM64_VA_BITS flips 39 -> 52.  The resulting kernel is a generic arm64
# kernel that boots to a black screen and "hangs", which on 2026-11-27 cost four
# rounds of chasing a non-existent image bug.  Every make invocation must be
#     make -C <src> O=<out> ARCH=arm64 CROSS_COMPILE=... <target>
#
# This script builds the config the only way that is reproducible: start from an
# archived (normalised) config, settle it with olddefconfig through the correct
# invocation, then apply the options this port needs.
#
#   mk-config.sh                 # from probes/configs/m7642-735-up1.config
#   mk-config.sh <config-file>   # from an arbitrary archived config
#   mk-config.sh --with-ext4     # ... plus CONFIG_EXT4_FS (experimental)
#   mk-config.sh --with-fs       # baseline + EXT4_FS + TMPFS + QUOTA (mount debug)
#   mk-config.sh --with-wifi     # baseline + the mt7663u module set
#   mk-config.sh --with-net      # baseline + the mstar EMAC ethernet driver
#   mk-config.sh --check         # only verify the current .config
set -eu
ROOT=$HOME/coding/m7642
SRC=$HOME/coding/m7642-build/kernel/linux-git
OUT=${K:-$HOME/coding/m7642-build/kernel/linux-735-base}
CFG=${1:-$ROOT/probes/configs/m7642-735-up1.config}
export PATH=$HOME/coding/m7642-build/toolchain/gcc13/bin:$PATH
MK="make -C $SRC O=$OUT ARCH=arm64 CROSS_COMPILE=aarch64-buildroot-linux-gnu-"

verify() {
	local bad=0
	# The two that decide whether the eMMC has any partition nodes at all.
	for kv in CONFIG_MSTAR_M7642_PARTITION=y CONFIG_MMC_BLOCK_MINORS=32 \
		  CONFIG_ARCH_MSTAR=y CONFIG_MMC_MSTAR_MCI=y \
		  CONFIG_MSTAR_M7642_BUILTIN_DTB=y CONFIG_ARM64_VA_BITS=39 \
		  CONFIG_MMC_BLOCK_MINORS=32 \
		  CONFIG_DEVMEM=y CONFIG_DEVTMPFS=y CONFIG_MAGIC_SYSRQ=y; do
		grep -qx "$kv" "$OUT/.config" || { echo "  MISSING $kv" >&2; bad=1; }
	done
	grep -qx "# CONFIG_STRICT_DEVMEM is not set" "$OUT/.config" || { echo "  MISSING '# CONFIG_STRICT_DEVMEM is not set'" >&2; bad=1; }
	if [ "${WITH_NET:-0}" = 1 ]; then
		for kv in CONFIG_NET=y CONFIG_INET=y CONFIG_NETDEVICES=y \
			  CONFIG_MSTAR_EMAC=y CONFIG_MII=y; do
			grep -qx "$kv" "$OUT/.config" || { echo "  MISSING $kv (no ethernet)" >&2; bad=1; }
		done
	fi
	if [ "${WITH_MACB_MOD:-0}" = 1 ]; then
	for opt in NET NETDEVICES INET PACKET UNIX MDIO PHYLIB OF_MDIO PHYLINK; do
		$SRC/scripts/config --file "$OUT/.config" --enable "$opt"
	done
	$SRC/scripts/config --file "$OUT/.config" --module MACB
	$SRC/scripts/config --file "$OUT/.config" --enable COMMON_CLK
	# No vendor emac: the WiFi stack is the management link.  Booting without eth0 and
	# then loading macb by hand is simpler than letting the vendor driver own the node and
	# unbinding it -- an unbind dance was pointless (the user was right).
	$SRC/scripts/config --file "$OUT/.config" --disable MSTAR_EMAC
	$SRC/scripts/config --file "$OUT/.config" --set-str INITRAMFS_SOURCE \
		"$HOME/coding/m7642-build/initramfs-mt76"
fi

if [ "${WITH_MACB:-0}" = 1 ]; then
		for kv in CONFIG_NET=y CONFIG_INET=y CONFIG_NETDEVICES=y \
			  CONFIG_MACB=y CONFIG_PHYLIB=y CONFIG_OF_MDIO=y; do
			grep -qx "$kv" "$OUT/.config" || { echo "  MISSING $kv (macb spike)" >&2; bad=1; }
		done
		grep -qx "# CONFIG_MSTAR_EMAC is not set" "$OUT/.config" || \
			{ echo "  MSTAR_EMAC still on (would claim the node)" >&2; bad=1; }
	fi
	if [ "${WITH_WIFI:-0}" = 1 ]; then
		for sym in MT7663U CFG80211 MAC80211; do
			grep -qE "^CONFIG_$sym=[ym]$" "$OUT/.config" || { echo "  MISSING CONFIG_$sym" >&2; bad=1; }
		done
		if [ "${WIFI_BUILTIN:-0}" = 1 ]; then
			for sym in MT7663U CFG80211 MAC80211 MT76_USB MT76_CONNAC_LIB \
				   MT7615_COMMON MT7663_USB_SDIO_COMMON; do
				grep -qx "CONFIG_$sym=y" "$OUT/.config" || { echo "  CONFIG_$sym is not built in" >&2; bad=1; }
			done
		fi
		grep -qx "CONFIG_NET=y" "$OUT/.config" || { echo "  MISSING CONFIG_NET=y" >&2; bad=1; }
		for kv in CONFIG_INET=y CONFIG_PACKET=y CONFIG_UNIX=y CONFIG_EXT4_FS=y \
			  CONFIG_USB_EHCI_MSTAR=y CONFIG_PHY_MSTAR_M7642_USB2=y; do
			grep -qx "$kv" "$OUT/.config" || { echo "  MISSING $kv (no USB host controller, no dongle)" >&2; bad=1; }
		done
	fi
	# Compress the built-in initramfs: the hand-over stub copies the kernel to
	# 0x20280000 and the factory kernel occupies that region up to 0x21554a00, so an
	# uncompressed initramfs (busybox + wpa_supplicant are ~6 MB) pushes the image
	# past the limit and the box then simply does not boot.
	$SRC/scripts/config --file "$OUT/.config" --enable INITRAMFS_COMPRESSION_GZIP
	grep -q '^CONFIG_INITRAMFS_SOURCE="' "$OUT/.config" || { echo "  MISSING CONFIG_INITRAMFS_SOURCE" >&2; bad=1; }
	return $bad
}

for a in "$@"; do
	[ "$a" = "--with-ext4" ] && WITH_EXT4=1
	[ "$a" = "--with-fs" ] && WITH_FS=1
	[ "$a" = "--with-wifi" ] && WITH_WIFI=1
	[ "$a" = "--with-net" ] && WITH_NET=1
	[ "$a" = "--with-macb" ] && WITH_MACB=1
	# --with-macb-mod: keep the WiFi stack AND the vendor eth0 (so the box always has a
	# management link), but build macb as a *module*.  Then the probe can be run on a
	# booted, observable system with `insmod macb.ko` instead of at boot, which is what
	# made every earlier attempt blind: a boot-time hang leaves no evidence.
	[ "$a" = "--with-macb-mod" ] && WITH_WIFI=1 && WITH_MACB_MOD=1
	[ "$a" = "--wifi-builtin" ] && WIFI_BUILTIN=1
	[ "$a" = "--with-wifi-mod" ] && WIFI_MOD=1
done
[ "${1:-}" = "--with-ext4" ] && CFG=$ROOT/probes/configs/m7642-735-up1.config
# --with-fs starts from the *baseline* config, so the result differs from
# emmc1 only by the filesystems: that keeps every other fact (partition
# parser, 32 minors, VA_BITS, ...) identical to the baseline while an ext4
# mount is being debugged.
[ "${1:-}" = "--with-fs" ] && CFG=$ROOT/probes/configs/m7642-735-emmc.config
# --with-wifi: same baseline, plus the modules the MT7663U dongle needs.  The
# important part is what it does NOT change: the partition parser and the minor
# count.  The 11-27 wifi .config drifted and lost CONFIG_MSTAR_M7642_PARTITION,
# so on a disk with no MBR and no GPT there were no partition nodes at all and
# every experiment that touched one (including the media logger) silently had
# nowhere to write.  generate from the baseline instead of trusting that file.
# ... and it has to start from the wifi base, not from the emmc baseline: the
# baseline has CONFIG_NET off entirely, so every wireless symbol is dropped by
# olddefconfig again.  The archived wifi config is the only base that has the
# network stack; what it lost is the MStar partition parser (2026-11-28), and
# verify() below now asserts that, so this cannot regress silently.
# 2026-11-28: start from the *baseline* (emmc1) and add the network/wireless
# chain here, instead of inheriting the archived wifi config -- that base had
# drifted (no partition parser, then a series of config edits) and its images
# stopped booting while the baseline kept booting.
[ "${1:-}" = "--with-wifi" ] && CFG=$ROOT/probes/configs/m7642-735-emmc.config
# --with-net: same baseline plus the ethernet stack and the ported MStar EMAC
# driver (drivers/net/ethernet/mstar/emac, compatible "mstar-emac").  The RJ45
# port is real: under the vendor kernel eth0 comes up at 100 Mbps with the cable
# in (carrier=1, measured 2026-11-28), so this is a wiring job, not a port.
[ "${1:-}" = "--with-net" ] && CFG=$ROOT/probes/configs/m7642-735-emmc.config
# --with-macb: the upstreaming spike.  The MAC turned out to be a Cadence GEM
# (register table identical to drivers/net/ethernet/cadence/macb.h), so this
# profile builds *upstream* macb plus a small m7642 glue instead of the ported
# vendor driver.  MSTAR_EMAC must be off: both would claim the same node.
[ "${1:-}" = "--with-macb" ] && CFG=$ROOT/probes/configs/m7642-735-emmc.config
[ "${1:-}" = "--with-macb-mod" ] && CFG=$ROOT/probes/configs/m7642-735-emmc.config

if [ "${1:-}" = "--check" ]; then
	echo "== verifying $OUT/.config"
	verify && echo "   OK ($(md5sum "$OUT/.config" | cut -d' ' -f1))"
	exit $?
fi

echo "== from $CFG"
cp "$CFG" "$OUT/.config"
$MK olddefconfig >/dev/null 2>&1
$SRC/scripts/config --file "$OUT/.config" --enable MSTAR_M7642_PARTITION
# This disk has 26 partitions and mmc_blk allocates them as minors under the
# disk: with CONFIG_MMC_BLOCK_MINORS=8 only mmcblk0p1..p7 exist and everything
# above (system, userdata, dtb, ...) is unreachable -- which is exactly what
# made p12 report ENXIO after the parser started listing 26 partitions.
$SRC/scripts/config --file "$OUT/.config" --set-val MMC_BLOCK_MINORS 32
# ext4 is EXPERIMENTAL on this port (mount() hangs -- see emmc.md), so it is NOT
# part of the emmc1 baseline: with it enabled the config md5 changes and the
# baseline is no longer reproducible from its archived config.  Pass
# --with-ext4 for file-level experiments.
if [ "${WITH_EXT4:-0}" = 1 ]; then
	$SRC/scripts/config --file "$OUT/.config" --enable EXT4_FS
fi
# --with-fs: the two filesystems the mount experiments need, and nothing else.
# TMPFS matters even for an ext4 test: mount("none", mnt, "tmpfs") is the
# control that separates "the mount path is broken" from "ext4 is broken".
# Without CONFIG_TMPFS the control mount fails with EINVAL (shmem registers
# "tmpfs" but rejects every option), i.e. the control proves nothing.
if [ "${WITH_NET:-0}" = 1 ]; then
	# Plain IPv4 networking plus the vendor EMAC driver.  MII is needed because
	# the vendor driver keeps its own MII bus (MDev_EMAC_mdio_read/write) instead
	# of using phylib; PHYLIB itself is not required.
	# COMPAT lets the kernel run the AArch32 binaries that ship in Android
	# (/vendor/bin/busybox is a 32-bit ARM ELF, and without CONFIG_COMPAT exec()
	# fails with ENOEXEC -- which is exactly the "exit status 127" we chased).
	for opt in NET NETDEVICES INET PACKET UNIX MII MSTAR_EMAC; do
		$SRC/scripts/config --file "$OUT/.config" --enable "$opt"
	done
	# The instrumented initramfs: it prints carrier/speed for every interface
	# and takes the wpa/mcu switches on the command line.  The baseline image
	# pointed at ~/coding/m7642-build/initramfs, which has neither.
	$SRC/scripts/config --file "$OUT/.config" --set-str INITRAMFS_SOURCE \
		"$HOME/coding/m7642-build/initramfs-mt76"
fi

if [ "${WITH_MACB:-0}" = 1 ]; then
	for opt in NET NETDEVICES INET PACKET UNIX MDIO PHYLIB OF_MDIO PHYLINK MACB; do
		$SRC/scripts/config --file "$OUT/.config" --enable "$opt"
	done
	# macb wants pclk/hclk; the DT supplies a fixed-clock for both.
	$SRC/scripts/config --file "$OUT/.config" --enable COMMON_CLK
	$SRC/scripts/config --file "$OUT/.config" --disable MSTAR_EMAC
	$SRC/scripts/config --file "$OUT/.config" --set-str INITRAMFS_SOURCE \
		"$HOME/coding/m7642-build/initramfs-mt76"
fi

if [ "${WITH_WIFI:-0}" = 1 ]; then
	# The most important two: this board's EHCI controller and its UTMI PHY
	# are *our* drivers (local additions).  The archived wifi base predates
	# them, so without these lines there is no USB host controller at all --
	# dmesg shows no "ehci-mstar ... EHCI Host Controller" and the dongle
	# never enumerates, which is indistinguishable from "the bulk test is
	# broken" (that is exactly how 2026-11-28's wf1..wf8 went).
	# ext4, read-only: the WiFi userspace (wpa_supplicant) lives on /data and
	# is mounted read-only with noload, so no journal replay and no quota
	# support is needed.
	$SRC/scripts/config --file "$OUT/.config" --enable EXT4_FS
	# Networking the way wpa_supplicant needs it: AF_INET for its control
	# socket, AF_PACKET for EAPOL frames.  Without CONFIG_INET even
	# socket(AF_INET) fails with EAFNOSUPPORT (measured 2026-11-28).
	for opt in NET NETDEVICES WIRELESS WLAN PACKET UNIX INET; do
		$SRC/scripts/config --file "$OUT/.config" --enable "$opt"
	done
	# Keep the wired port as the management link: once eth0 is being replaced by
	# the upstream macb driver we need at least one known-good way in, and until
	# then it is the only one.  (Previously this profile silently dropped
	# MSTAR_EMAC, so eth0 vanished from the WiFi image.)
	$SRC/scripts/config --file "$OUT/.config" --enable MSTAR_EMAC
	$SRC/scripts/config --file "$OUT/.config" --enable MII
	$SRC/scripts/config --file "$OUT/.config" --enable USB_EHCI_MSTAR
	$SRC/scripts/config --file "$OUT/.config" --enable PHY_MSTAR_M7642_USB2
	$SRC/scripts/config --file "$OUT/.config" --enable USB_EHCI_HCD
	# USB_EHCI_MSTAR depends on this one (root hub TT support); without it
	# olddefconfig drops the controller silently.
	$SRC/scripts/config --file "$OUT/.config" --enable USB_EHCI_ROOT_HUB_TT
	# The archived wifi base still points the built-in initramfs at a host
	# /tmp directory from an old experiment; the WiFi images use their own
	# initramfs (it carries /bulk-test and the modules).
	$SRC/scripts/config --file "$OUT/.config" --set-str INITRAMFS_SOURCE \
		"$HOME/coding/m7642-build/initramfs-mt76"
	# The wireless stack is not reachable from the baseline at all: without
	# CONFIG_NETDEVICES (and WLAN/WIRELESS above it) olddefconfig silently
	# drops every one of these again, which is exactly how the 11-26 round
	# lost a whole evening.  Set the whole chain, deepest first.
	for opt in NETDEVICES WIRELESS WLAN RFKILL; do
		$SRC/scripts/config --file "$OUT/.config" --enable "$opt"
	done
	# The wifi base builds these in (=y).  Only add what is missing; do not
	# flip them to =m, which would change the module set the images expect.
	# Keep them modular even when the base builds them in: a built-in
	# mt7663u probes and claims the dongle's interfaces at boot, so the
	# usbfs bulk test cannot claim them (EBUSY) -- and the whole point of
	# that test is to drive the endpoint without mt76 in the way.
	# --wifi-builtin: link the whole stack in instead.  The initramfs carries no
	# lib/modules (nothing ever put .ko files there), so a modular build would
	# reach the association step with no driver at all.  Built-in also matches
	# what the factory kernel does, so the dongle probes on its own.
	for opt in CFG80211 MAC80211 MT76_USB MT76_CONNAC_LIB MT7615_COMMON \
		   MT7663_USB_SDIO_COMMON MT7663U; do
		if [ "${WIFI_BUILTIN:-0}" = 1 ]; then
			$SRC/scripts/config --file "$OUT/.config" --enable "$opt"
		else
			# Modules on purpose: with =y the firmware is loaded during probe and every
			# experiment needs a new flash.  As a module we rmmod/insmod over the
			# resident shell and can push new .ko/.bin without touching the flash.
			$SRC/scripts/config --file "$OUT/.config" --module "$opt"
			$SRC/scripts/config --file "$OUT/.config" --disable "${opt}__BUILTIN"
		fi
	done
fi
if [ "${WITH_FS:-0}" = 1 ]; then
	$SRC/scripts/config --file "$OUT/.config" --enable EXT4_FS
	$SRC/scripts/config --file "$OUT/.config" --enable TMPFS
	# The card's own write cache only becomes durable through FLUSH_CACHE,
	# which emmc.md §4 records as a busy-wait that has hung this box before.
	# jbd2 (ext4's journal) issues flushes/barriers on every commit, so with
	# the cache on, "mount without noload" hangs in journal replay -- measured
	# 2026-11-28 (bbf6: ro+noload mounts, ro hangs).  Turning the cache off
	# removes the flush path entirely and is the documented fix.
	$SRC/scripts/config --file "$OUT/.config" --enable M7642_DISABLE_CACHE
	# The Android /data filesystem carries the *quota* feature.  ext4 refuses a
	# read-write mount of such a filesystem when the kernel has no quota
	# support: "The kernel was not built with CONFIG_QUOTA and CONFIG_QFMT_V2",
	# and mount(2) then returns EINVAL.  Read-only mounts do not need it, which
	# is exactly why only the rw mount failed (measured 2026-11-28, bbf9).
	$SRC/scripts/config --file "$OUT/.config" --enable QUOTA
	$SRC/scripts/config --file "$OUT/.config" --enable QUOTACTL
	$SRC/scripts/config --file "$OUT/.config" --enable QFMT_V2
	$SRC/scripts/config --file "$OUT/.config" --enable QUOTA_TREE
fi
$MK olddefconfig >/dev/null 2>&1

echo "== verifying"
verify || { echo "ABORT: the generated config is not usable" >&2; exit 1; }
echo "   OK  md5=$(md5sum "$OUT/.config" | cut -d' ' -f1)"
echo "   note: this is the config to archive next to the image (.meta records it)"

# --with-wifi-mod: force the whole wifi stack to be modular.  This has to run after
# every other block (they use --enable), otherwise a later --enable turns the symbols
# back into =y -- which is what makes the firmware load during probe and forces a
# reflash for every experiment.
if [ "${WIFI_MOD:-0}" = 1 ]; then
	$SRC/scripts/config --file "$OUT/.config" --enable MODULES
	$SRC/scripts/config --file "$OUT/.config" --enable MODULE_UNLOAD
	for opt in CFG80211 MAC80211 MT76_USB MT76_CONNAC_LIB MT7615_COMMON \
		   MT7663_USB_SDIO_COMMON MT7663U; do
		$SRC/scripts/config --file "$OUT/.config" --module "$opt"
	done
fi
