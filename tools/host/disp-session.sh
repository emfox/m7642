#!/bin/bash
# disp-session.sh -- put the board into "look at the panel" state, in one go.
#
# Everything here was verified on 2026-12-06: the image builds from the current
# tree, boots in ~40 s over the recovery path, the driver loads with enable=1,
# the quadrant pattern is written into 0x24e00000, and the SC source-select pair
# is set to the values Android actually uses (0x1f201754=0x000c,
# 0x1f205c04=0x0030, measured by probe20).
#
# What it cannot do: tell you whether the panel changed.  That needs eyes.
set -u
ROOT=$HOME/coding/m7642
BUILD=$HOME/coding/m7642-build
IMG=$BUILD/out/m7642-disp1.img
KO=$BUILD/work/disp1/build/drivers/video/fbdev/mstar-gflip.ko
KEY=$BUILD/keys/id_m7642
BOARD=192.168.10.61
SSH="ssh -F /dev/null -i $KEY -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes -o ConnectTimeout=8 root@$BOARD"
SCP="scp -F /dev/null -i $KEY -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null"

cd "$ROOT" || exit 1

echo "== [1/5] build + package (records the kernel commit in .meta)"
tools/host/ws.sh build disp1 2>&1 | grep -E "kimage|kernel git|error|warning" || exit 1
tools/host/ws.sh image disp1 2>&1 | tail -1 || exit 1

echo "== [2/5] preflight"
tools/host/preflight.sh 2>&1 | tail -2

echo "== [3/5] boot (recovery path, ~40 s)"
tools/host/boot-file.sh "$IMG" 2>&1 | tail -2 || exit 1
$SSH 'head -1 /etc/debian_version' 2>/dev/null | grep -q '^13\.' || {
	echo "!! did not come up in Debian"; exit 1; }

echo "== [4/5] load driver (gflip only -- mstar-pnl is a 16 ms extra writer)"
$SCP "$KO" root@$BOARD:/root/ >/dev/null 2>&1
$SSH 'insmod /root/mstar-gflip.ko enable=1; dmesg | grep mstar-gflip | tail -4'

echo "== [5/5] pattern + Android's mux pair"
$SSH '/root/tools/fb-pattern 0x24e00000 1920 1080 16'
tools/host/disp-apply-mux.sh

echo
echo "================ LOOK AT THE PANEL NOW ================"
echo " question: is the top-left quadrant RED?"
echo " yes   -> the path works; we write it into the driver and finish"
echo " no    -> RUNBOOK-display.md section 3 (B2: --exact, then B3/B4/B5)"
echo " back to Android at any time:  tools/host/powercycle"
echo "======================================================="
