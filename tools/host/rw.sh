#!/bin/bash
# rw.sh <addr> <len> [outfile] — read physical memory through probeRW on Android.
# NOTE: busybox rmmod is broken here ("chdir(/lib/modules)"); toybox rmmod works,
# and the module only does its work in module_exit (rmmod).
set -u
A=${1:?addr}; L=${2:?len}; OUT=${3:-/dev/stdout}
ADB=/home/emfox/coding/m7642/tools/tv/adb/platform-tools/adb
TV=192.168.10.60:5555
timeout 8 $ADB kill-server >/dev/null 2>&1
timeout 10 $ADB start-server >/dev/null 2>&1
timeout 8 $ADB connect $TV >/dev/null 2>&1
sleep 1
sh_(){ timeout 60 $ADB -s $TV shell "su -c '$1'" </dev/null 2>&1 | tr -d '\r'; }
sh_ "rmmod probeRW" >/dev/null 2>&1
sh_ "rm -f /data/local/tmp/probeRW.out" >/dev/null
sh_ "insmod /data/local/tmp/probeRW.ko addr=$A len=$L op=r" >/dev/null
sleep 1
sh_ "rmmod probeRW" >/dev/null
sleep 1
sh_ "cat /data/local/tmp/probeRW.out" > "$OUT"
