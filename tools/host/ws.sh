#!/bin/bash
# ws.sh -- workspace manager.  See Documentation/mstar/m7642/WORKFLOW.md
#
# Everything that produces an artifact goes through here: config synthesis, initramfs
# population, module copying, kernel build, image packing, boot verification.
# Nothing in this script writes to baseline/<tag>/ -- it is read-only by construction.
set -u

REPO=$(cd "$(dirname "$0")/../.." && pwd)
WORK=${MSTAR_WORK:-$HOME/coding/m7642-work}
SRC=${MSTAR_SRC:-$HOME/coding/m7642-build/kernel/linux-git}
CC=${MSTAR_CC:-aarch64-buildroot-linux-gnu-}
TOOLCHAIN=${MSTAR_TOOLCHAIN:-$HOME/coding/m7642-build/toolchain/gcc13/bin}
export PATH=$TOOLCHAIN:$PATH

die() { echo "ws: $*" >&2; exit 1; }
say() { printf '== %s\n' "$*"; }

wsdir() { echo "$WORK/$1"; }
need_ws() { [ -d "$(wsdir "$1")" ] || die "no such workspace: $1 (see: ws.sh list)"; }
base_of() { sed -n 's/^BASE=//p' "$(wsdir "$1")/ws.conf"; }

cmd=${1:-}; shift 2>/dev/null || true

case "$cmd" in

init)
	tag=${1:?usage: ws.sh init <baseline-tag> <ws-name>}; ws=${2:?}
	b=$REPO/baseline/$tag
	[ -d "$b" ] || die "no such baseline: $b"
	# R1: the archive must be pristine.  If it is not, the baseline is not a baseline.
	[ -z "$(git -C "$REPO" status --porcelain -- "baseline/$tag" 2>/dev/null)" ] \
		|| die "baseline/$tag is dirty in git -- refusing to build from it"
	d=$(wsdir "$ws"); [ -e "$d" ] && die "workspace exists: $d (use: ws.sh rm $ws)"
	mkdir -p "$d"/{out,logs,runs}
	# R4: the initramfs is a copy, made by this script, traceable to the tag.
	cp -a "$b/initramfs" "$d/initramfs"
	cp -a "$b/kernel/config.used" "$d/config.used"
	cp -a "$b/kernel/config.raw"  "$d/config.raw" 2>/dev/null || true
	printf 'BASE=%s\nCHANGES=\n' "$tag" > "$d/ws.conf"
	say "workspace $ws created from baseline $tag"
	say "  $d/initramfs      ($(find "$d/initramfs" \( -type f -o -type l \) | wc -l) files)"
	say "  $d/config.used"
	;;

set)
	ws=${1:?usage: ws.sh set <ws> KEY=VALUE ...}; shift
	need_ws "$ws"; d=$(wsdir "$ws")
	[ $# -gt 0 ] || die "nothing to set"
	cur=$(sed -n 's/^CHANGES=//p' "$d/ws.conf")
	add="$*"
	if [ -n "$cur" ]; then new="$cur $add"; else new="$add"; fi
	sed -i "s|^CHANGES=.*|CHANGES=$new|" "$d/ws.conf"
	say "changes now: $new"
	;;

list)
	for w in "$WORK"/*/; do [ -d "$w" ] || continue
		n=$(basename "$w"); printf '%-24s base=%-10s %s\n' "$n" "$(base_of "$n")" \
			"$(sed -n 's/^CHANGES=//p' "$w/ws.conf")"
	done
	;;

status)
	ws=${1:?usage: ws.sh status <ws>}; need_ws "$ws"; d=$(wsdir "$ws")
	tag=$(base_of "$ws")
	say "baseline   : $tag"
	say "changes    : $(sed -n 's/^CHANGES=//p' "$d/ws.conf")"
	if [ -f "$d/config.used" ]; then
		say "config diff vs baseline:"
		diff <(grep -vE '^#|^$' "$REPO/baseline/$tag/kernel/config.used" | sort) \
		     <(grep -vE '^#|^$' "$d/config.used" | sort) | sed 's/^/    /' | head -30
	fi
	if [ -d "$d/initramfs" ]; then
		say "initramfs: $(find "$d/initramfs" \( -type f -o -type l \) | wc -l) files, \
$(find "$d/initramfs" -name '*.ko' | wc -l) modules"
		say "initramfs diff vs baseline:"
		diff -rq "$REPO/baseline/$tag/initramfs" "$d/initramfs" 2>&1 | sed 's/^/    /' | head -20
	fi
	;;

build)
	ws=${1:?usage: ws.sh build <ws>}; need_ws "$ws"; d=$(wsdir "$ws"); tag=$(base_of "$ws")
	[ -z "$(git -C "$REPO" status --porcelain -- "baseline/$tag" 2>/dev/null)" ] \
		|| die "baseline/$tag became dirty -- aborting"
	mkdir -p "$d/build" "$d/logs"

	# [1] config = baseline config + declared CONFIG_* changes
	say "[1/5] config"
	cp -f "$REPO/baseline/$tag/kernel/config.used" "$d/config.used"
	for kv in $(sed -n 's/^CHANGES=//p' "$d/ws.conf"); do
		case "$kv" in
		CONFIG_*=*) k=${kv%%=*}; v=${kv#*=}
			if [ "$v" = "n" ] || [ "$v" = "0" ]; then
				$SRC/scripts/config --file "$d/config.used" -d "${k#CONFIG_}"
			else
				$SRC/scripts/config --file "$d/config.used" --set-val "${k#CONFIG_}" "$v"
			fi ;;
		esac
	done
	# [2] INITRAMFS_SOURCE must be THIS workspace's copy (never a build dir, never the archive)
	$SRC/scripts/config --file "$d/config.used" --set-str INITRAMFS_SOURCE "$d/initramfs"
	mkdir -p "$d/build"
	cp -f "$d/config.used" "$d/build/.config"
	make -C "$SRC" O="$d/build" ARCH=arm64 CROSS_COMPILE="$CC" olddefconfig \
		> "$d/logs/config.log" 2>&1 || die "olddefconfig failed (see logs/config.log)"
	val=$(sed -n 's/^CONFIG_INITRAMFS_SOURCE="\(.*\)"/\1/p' "$d/build/.config")
	[ "$val" = "$d/initramfs" ] || die "INITRAMFS_SOURCE is '$val', expected '$d/initramfs'"
	say "      INITRAMFS_SOURCE ok"

	# [3] dtbs, then vmlinux (modpost needs it), then modules, then the modules go INTO the
	# workspace initramfs, then Image is relinked so the new initramfs is embedded.
	# Order matters: modpost cannot resolve symbols against a vmlinux that does not exist yet
	# on a fresh O= directory (that is exactly how the first macb=m build failed).
	say "[2/5] dtbs + vmlinux + modules"
	make -C "$SRC" O="$d/build" ARCH=arm64 CROSS_COMPILE="$CC" -j"$(nproc)" dtbs \
		> "$d/logs/dtbs.log" 2>&1 || die "dtbs failed"
	make -C "$SRC" O="$d/build" ARCH=arm64 CROSS_COMPILE="$CC" -j"$(nproc)" vmlinux \
		> "$d/logs/vmlinux.log" 2>&1 || die "vmlinux failed (see logs/vmlinux.log)"
	if grep -qx 'CONFIG_MODULES=y' "$d/build/.config"; then
		make -C "$SRC" O="$d/build" ARCH=arm64 CROSS_COMPILE="$CC" -j"$(nproc)" modules \
			> "$d/logs/modules.log" 2>&1 || die "modules failed (see logs/modules.log)"
		krel=$(cat "$d/build/include/config/kernel.release" 2>/dev/null || echo unknown)
		mkdir -p "$d/initramfs/lib/modules/$krel"
		n=0
		while IFS= read -r ko; do
			cp -f "$ko" "$d/initramfs/lib/modules/$krel/" && n=$((n+1))
		done < <(find "$d/build" -name '*.ko')
		say "      $n modules -> initramfs/lib/modules/$krel"
	else
		say "      CONFIG_MODULES is off, no modules"
	fi

	# [4] the initramfs object must be regenerated: make does not notice content changes,
	# and the workspace's /init must be BUILT FROM ITS OWN init.c, otherwise editing the
	# source has no effect at all (that is what happened on 2026-12-04: the mount flags were
	# changed in init.c and the image still carried the archive's prebuilt init).
	say "[3/5] initramfs"
	if [ -f "$d/initramfs/init.c" ]; then
		${MSTAR_CC:-aarch64-buildroot-linux-gnu-}gcc -static -O2 -o "$d/initramfs/init" \
			"$d/initramfs/init.c" > "$d/logs/init.log" 2>&1 \
			|| die "compiling initramfs/init.c failed (see logs/init.log)"
		say "      init rebuilt from init.c ($(stat -c%s "$d/initramfs/init") bytes)"
	fi
	rm -f "$d"/build/usr/initramfs_data.o "$d"/build/usr/initramfs_data.cpio \
	      "$d"/build/usr/.initramfs_data.cpio.cmd
	for x in dev proc run sys tmp; do mkdir -p "$d/initramfs/$x"; done

	# [5] kernel
	say "[4/5] Image (relinked so the new initramfs is embedded)"
	make -C "$SRC" O="$d/build" ARCH=arm64 CROSS_COMPILE="$CC" -j"$(nproc)" Image \
		> "$d/logs/image.log" 2>&1 || die "Image build failed (see logs/image.log)"

	say "[5/5] meta"
	{
		echo "ws        : $ws"
		echo "baseline  : $tag"
		echo "changes   : $(sed -n 's/^CHANGES=//p' "$d/ws.conf")"
		echo "config    : md5 $(md5sum "$d/build/.config" | cut -d' ' -f1)"
		echo "initramfs : $(find "$d/initramfs" \( -type f -o -type l \) | wc -l) entries, md5 $( \
			find "$d/initramfs" -type f -exec md5sum {} + | LC_ALL=C sort | md5sum | cut -d' ' -f1)"
		echo "modules   : $(find "$d/initramfs" -name '*.ko' | xargs -r -n1 basename | sort | tr '\n' ' ')"
		echo "image_size: $(python3 -c "import struct;print(hex(struct.unpack_from('<Q',open('$d/build/arch/arm64/boot/Image','rb').read(),16)[0]))")"
		echo "kimage    : md5 $(md5sum "$d/build/arch/arm64/boot/Image" | cut -d' ' -f1)"
		echo "built     : $(date -Is)"
	} > "$d/out/$ws.meta"
	cat "$d/out/$ws.meta"
	;;

image)
	ws=${1:?usage: ws.sh image <ws>}; need_ws "$ws"; d=$(wsdir "$ws")
	[ -f "$d/build/arch/arm64/boot/Image" ] || die "build first: ws.sh build $ws"
	panic=$(awk '$3=="panic"{print $1}' "$d/build/System.map" | head -1)
	[ -n "$panic" ] || die "no panic symbol in System.map"
	poff=$(python3 -c "print(hex(int('$panic',16) - 0xffffffc080000000))")
	( cd "$REPO/probes/handoff" && env KERNEL="$d/build" PANIC_DUMP_VA=0 \
		${TRAMP_AT:+TRAMP_AT="$TRAMP_AT"} \
		./mk-multi.sh "$ws" d0=save "$poff=restore" ) > "$d/logs/pack.log" 2>&1 \
		|| { tail -5 "$d/logs/pack.log"; die "pack failed"; }
	tail -3 "$d/logs/pack.log"
	;;

verify)
	ws=${1:?usage: ws.sh verify <ws>}; need_ws "$ws"; d=$(wsdir "$ws")
	img=$HOME/coding/m7642-build/out/m7642-$ws.img
	[ -f "$img" ] || die "no image: $img"
	run=$d/runs/$(date +%Y%m%d-%H%M%S); mkdir -p "$run"
	cp -f "$img" "$d/out/" 2>/dev/null || true
	md5sum "$img" > "$run/image.md5"
	ADB=$REPO/tools/tv/adb/platform-tools/adb
	timeout 12 $ADB connect 192.168.10.61:5555 >/dev/null 2>&1
	timeout 10 $ADB shell 'true' >/dev/null 2>&1 || {
		timeout 90 "$REPO/tools/host/powercycle" >/dev/null 2>&1
		for i in $(seq 1 10); do sleep 3
			timeout 6 $ADB connect 192.168.10.61:5555 >/dev/null 2>&1
			timeout 6 $ADB shell 'true' >/dev/null 2>&1 && break; done; }
	timeout 90 $ADB push "$img" /data/local/tmp/our.img >/dev/null 2>&1
	timeout 30 $ADB shell 'su -c "cp /data/local/tmp/our.img /data/local/root/boot/our.img"' >/dev/null 2>&1
	timeout 20 $ADB shell 'su -c "printf boot-recovery | /vendor/bin/busybox dd of=/dev/block/by-name/misc bs=1 conv=notrunc 2>/dev/null; /vendor/bin/busybox sync"' >/dev/null 2>&1
	timeout 60 "$REPO/tools/host/powercycle" >/dev/null 2>&1
	r=$(timeout 250 "$REPO/tools/host/wait-boot.sh" 240)
	echo "wait-boot: $r" | tee "$run/wait-boot.txt"
	ip=$(echo "$r" | awk '{print $2}')
	if [ -n "$ip" ]; then
		timeout 25 ssh -F /dev/null -i "$HOME/coding/m7642-build/keys/id_m7642" \
			-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes \
			-o ConnectTimeout=10 "root@$ip" '
			head -1 /etc/debian_version; ip -br link; ip -br addr; dmesg | grep -iE "macb|cdns" | tail -20' \
			> "$run/board.txt" 2>&1
		sed 's/^/    /' "$run/board.txt"
	else
		echo "not debian -- see $run" | tee -a "$run/wait-boot.txt"
	fi
	say "run recorded: $run"
	;;

rm)
	ws=${1:?usage: ws.sh rm <ws>}; d=$(wsdir "$ws")
	[ -d "$d" ] || die "no such workspace: $ws"
	rm -rf "$d" && say "removed $d"
	;;

*)
	cat <<'EOF'
ws.sh -- m7642 workspace manager (see Documentation/mstar/m7642/WORKFLOW.md)

  ws.sh init   <baseline-tag> <ws>       create a workspace (copies the archive's initramfs + config)
  ws.sh set    <ws> CONFIG_X=y ...       declare changes (recorded in ws.conf, nothing else touched)
  ws.sh list                             list workspaces
  ws.sh status <ws>                      what differs from the baseline
  ws.sh build  <ws>                      config -> dtbs -> modules -> initramfs -> Image -> meta
  ws.sh image  <ws>                      pack into a flashable .img
  ws.sh verify <ws>                      install, boot, record the board output under runs/
  ws.sh rm     <ws>                      delete a workspace (baseline untouched)

Environment: MSTAR_WORK (default ~/coding/m7642-work), MSTAR_SRC, MSTAR_CC, MSTAR_TOOLCHAIN
EOF
	exit 1
	;;
esac
