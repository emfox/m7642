#!/bin/bash
# 把 base005 的 Debian 根 overlay 铺到板上，**不需要板子进 Debian**。
#
# 两种情形：
#   A. 板子已经在 Debian 里  → 直接在板上 apt install，然后铺 overlay（最简单）
#   B. 板子在 Android 里     → 用这个脚本：在**主机**上取 .deb、解开、adb push 过去
#
# 为什么需要 B：Android 里没有 apt、也没有 Debian 的包数据库，所以只能把
# 包解开成文件树推过去。overlay 里的 8 个文件本身可以随便推（见下），
# 但 sysv-rc / initscripts / sysvinit-core / sysvinit-utils 的**文件内容**
# 必须来自 Debian 13 (trixie) arm64 的包，不能手搓。
#
# 用法：
#   tools/tv/debian/rootfs-overlay-apply.sh deb      # 只在主机上下载并解开 .deb
#   tools/tv/debian/rootfs-overlay-apply.sh push     # 解开 + adb push + 铺进 Debian 根
#   tools/tv/debian/rootfs-overlay-apply.sh check    # 铺完后的核对
set -eu
ROOT=$(cd "$(dirname "$0")/../../.." && pwd)
# 这份 overlay 只对本基线成立，所以 BASE 从脚本自身的位置推导：
# 把 apply.sh 连同 overlay 一起复制到另一份基线，它自然指向那一份，不需要改。
BASE=$(cd "$(dirname "$0")" && pwd)
ADB=${ADB:-$ROOT/tools/tv/adb/platform-tools/adb}
DEST=${DEST:-/data/local/root}
STAGE=${STAGE:-$ROOT/../m7642-build/debs}
PKGS="sysv-rc sysvinit-core initscripts sysvinit-utils"
SUITE=trixie            # Debian 13.8 = trixie
ARCH=arm64

fetch() {
	mkdir -p "$STAGE"; cd "$STAGE"
	for p in $PKGS; do
		# apt-get download 不需要 root，但要让它取 arm64 的包。
		# 主机若是 amd64，先 dpkg --add-architecture arm64（需要 root）；
		# 没有 root 时退回直接抓 mirror 上的文件名（用 Packages 索引查）。
		if apt-get download "${p}:${ARCH}" 2>/dev/null; then continue; fi
		echo "!! 取不到 ${p}:${ARCH}，改用 mirror 索引" >&2
		idx=$(mktemp)
		curl -fsSL "http://deb.debian.org/debian/dists/${SUITE}/main/binary-${ARCH}/Packages.gz" |
			gunzip -c > "$idx"
		fn=$(awk -v p="$p" '
			/^Package: /{cur=$2}
			cur==p && /^Filename: /{print $2; exit}' "$idx")
		rm -f "$idx"
		[ -n "${fn:-}" ] || { echo "!! 索引里没有 $p" >&2; exit 1; }
		curl -fsSL -O "http://deb.debian.org/debian/${fn}"
	done
}

unpack() {
	mkdir -p "$STAGE/root"
	rm -rf "$STAGE/root"; mkdir -p "$STAGE/root"
	for d in "$STAGE"/*.deb; do
		dpkg-deb -x "$d" "$STAGE/root"
	done
	# 我们的 8 个文件盖在上面（链接要保住，tar 默认保）
	tar -C "$BASE" -cf - . | tar -C "$STAGE/root" -xpf -
	rm -f "$STAGE/root/README.md"
	echo "== 合并后的树：$STAGE/root"
}

push() {
	"$ADB" kill-server >/dev/null 2>&1 || true
	sleep 1; "$ADB" start-server >/dev/null 2>&1 || true
	sleep 2; "$ADB" connect 192.168.10.61:5555 >/dev/null 2>&1 || true
	sleep 5
	tar -C "$STAGE/root" -czf "$STAGE/overlay.tgz" .
	"$ADB" push "$STAGE/overlay.tgz" /data/local/tmp/overlay.tgz
	"$ADB" shell "su -c 'mkdir -p /data/local/tmp/ov && \\
		tar -C /data/local/tmp/ov -xzf /data/local/tmp/overlay.tgz && \\
		cp -a /data/local/tmp/ov/. $DEST/ && \\
		echo pushed'"
	echo "== 已铺进 $DEST"
}

check() {
	"$ADB" shell "su -c '
		echo \"--- inittab\"; grep -E \"sysinit|initdefault\" $DEST/etc/inittab
		echo \"--- rc2.d\"; ls -l $DEST/etc/rc2.d/
		echo \"--- init.m7642\"; ls -l $DEST/sbin/init.m7642
		echo \"--- 包文件数\"; find $DEST/etc/init.d $DEST/etc/rcS.d -type f | wc -l'"
}

case "${1:-}" in
deb)   fetch; unpack ;;
push)  fetch; unpack; push ;;
check) check ;;
*)     echo "usage: $0 {deb|push|check}" >&2; exit 1 ;;
esac
