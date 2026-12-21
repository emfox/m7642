#!/system/bin/sh
# Run from Android as root (the setuid su has no CAP_CHOWN; fix ownership
# afterwards with the tvroot service, see REBUILD.md).
set -u
ROOT=/data/local/root
TAR=/data/local/tmp/rootfs-trixie.tar
OVL=/data/local/tmp/base006-overlay.tar

find "$ROOT" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
/system/bin/tar -xf "$TAR" -C "$ROOT" || true
/system/bin/tar -xf "$OVL" -C "$ROOT" || true
sync
echo "base006 rootfs extracted; run tvroot chown per REBUILD.md"
