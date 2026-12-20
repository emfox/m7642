#!/bin/bash
# run-probe.sh <tag> [expected_x30]
#
# 按 Documentation/mstar/m7642/FLOW-handover.md 的流程走一遍，判据是 stash 而不是 Debian。
#
# 为什么不能只跑 boot-file.sh：
#   探针镜像在插桩点就交接走了，永远不会进 Debian。boot-file.sh 的
#   "did not reach Debian" 对探针镜像**没有意义**（FLOW-handover.md §2）。
#
# 判据：
#   0x23080000 处 = "M764"(34 36 37 4d) + "MMMU"(4d 4d 4d 55)，且（可选）x30 == expected
#   读不到就打印原文并写 INCONCLUSIVE —— 不写"失败"（RULES.md §3:65）
#
# 前置：tools/host/preflight.sh 必须 PASS（本脚本先跑）。
#
# usage: run-probe.sh d0pa 0xffffffc080843a34
set -u
ROOT=$HOME/coding/m7642
ADB=$ROOT/tools/tv/adb/platform-tools/adb
TV=192.168.10.61:5555
OUT=$HOME/coding/m7642-build/out
KO=$ROOT/probes/probeRW/probeRW.ko
TAG=${1:?usage: run-probe.sh <tag> [expected_x30]}
EXP=${2:--}
IMG=$OUT/m7642-$TAG.img
STASH=${STASH:-0x23080000}   # 记录页；桩改了要跟着改（RULES §7:140 说 0x23081000 一带会被 Android 清零）
LEN=0xF0

say(){ echo "[$(date +%H:%M:%S)] $*"; }
adbc(){ timeout 15 "$ADB" connect $TV >/dev/null 2>&1; }
# probeRW 的输出文件；读不到就返回空
prw(){ adbc; timeout 60 "$ADB" -s $TV shell "su -c 'toybox rmmod probeRW 2>/dev/null; insmod /data/local/tmp/probeRW.ko addr=$STASH len=$LEN op=r; toybox rmmod probeRW; cat /data/local/tmp/probeRW.out'" </dev/null 2>/dev/null | tr -d '\r'; }
android_up(){ adbc; [ "$(timeout 15 "$ADB" -s $TV shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ]; }

[ -f "$IMG" ] || { say "找不到 $IMG"; exit 1; }
say "== $TAG md5 $(md5sum "$IMG" | cut -d' ' -f1) size $(stat -c %s "$IMG")"

# --- 0 门禁 -------------------------------------------------------------
if ! timeout 300 "$ROOT/tools/host/preflight.sh" >/tmp/pf.$$ 2>&1; then
	tail -5 /tmp/pf.$$; say "== preflight 未 PASS ⟹ 不许刷（RULES.md §8:189）"; rm -f /tmp/pf.$$
	exit 1
fi
rm -f /tmp/pf.$$
say "== preflight PASS"

# --- 1 放镜像（Android → /data/local/root/boot/our.img，双向 md5）------
# 不借 boot-file.sh：它按"纯启动镜像"设计，会等 Debian 200 s，而探针镜像
# 永远不会进 Debian ⟹ 那 200 s 是纯浪费（一次 run 从 7 min 降到 ~3 min）。
adbc; android_up || { say "== 设备不在 Android（先 powercycle 恢复）"; exit 1; }
timeout 90 "$ADB" -s $TV push "$IMG" /data/local/tmp/our.img >/dev/null 2>&1 </dev/null \
	|| { say "== push 失败"; exit 1; }
got=$(timeout 60 "$ADB" -s $TV shell 'su -c "mkdir -p /data/local/root/boot; cp /data/local/tmp/our.img /data/local/root/boot/our.img; rm -f /data/local/tmp/our.img; /vendor/bin/busybox sync; /vendor/bin/busybox md5sum /data/local/root/boot/our.img"' 2>/dev/null | tr -d '\r' | cut -d' ' -f1)
want=$(md5sum "$IMG" | cut -d' ' -f1)
[ "$got" = "$want" ] || { say "== ABORT: 镜像不符 got=$got want=$want"; exit 1; }
say "== image in place (md5 $got)"

# --- 2 打 BCB（只这次从 recovery 路径启动）-----------------------------
timeout 40 "$ADB" -s $TV shell 'su -c "printf boot-recovery | /vendor/bin/busybox dd of=/dev/block/by-name/misc bs=1 conv=notrunc 2>/dev/null; /vendor/bin/busybox sync"' >/dev/null 2>&1 \
	|| { say "== 打 BCB 失败"; exit 1; }
say "== BCB armed"

# --- 3 冷启动（不等 Debian，直接等 Android）----------------------------
timeout 120 "$ROOT/tools/host/powercycle" >/dev/null 2>&1
say "== powercycled"

# --- 4 等 Android 回来（同一次上电，不额外复位）------------------------
say "== 等 Android 回来（≤120 s）"
ok=0
for i in $(seq 1 24); do
	sleep 5
	if android_up; then say "   android up (+$((i*5))s)"; ok=1; break; fi
done
if [ "$ok" != 1 ]; then
	say "== 120 s 内 Android 没回来 ⟹ 无记录可读 ⟹ INCONCLUSIVE"
	exit 2
fi

# --- 5 读 stash ---------------------------------------------------------
timeout 30 "$ADB" -s $TV push "$KO" /data/local/tmp/probeRW.ko >/dev/null 2>&1 </dev/null
REC=$(prw | grep "^0000")
echo "$REC" | head -6 | sed 's/^/    /'
if [ -z "$REC" ]; then say "== ⚠️ 记录读不到 ⟹ INCONCLUSIVE"; exit 2; fi

# --- 6 判定 -------------------------------------------------------------
# probeRW op=r 输出的是 **32 位字**（例如 "0000ffff ffff0000"），不是字节流。
# 桩用 str w7 写 "M764" = u32 0x3436374d，"MMMU" = u32 0x554d4d4d；
# x30 写在 +0x10，是两个连续字（低字在前）。
printf '%s\n' "$REC" > /tmp/rec.$$
python3 - "$EXP" /tmp/rec.$$ <<'PY'
import sys
exp, path = sys.argv[1], sys.argv[2]
w = []
for ln in open(path):
    ln = ln.strip()
    if not ln.startswith('0000') or ':' not in ln:
        continue
    w += [int(x, 16) for x in ln.split(':', 1)[1].split()]
if len(w) < 2:
    print("  ⟹ ⚠️ 记录不足两个 32 位字 ⟹ INCONCLUSIVE"); raise SystemExit
print("  words=%s" % ' '.join('%08x' % x for x in w[:8]))
ok = (w[0] == 0x3436374d) and (w[1] == 0x554d4d4d)
if len(w) >= 4:
    x30 = w[2] | (w[3] << 32)
    print("  x30=%#x 期望=%s" % (x30, exp))
    if exp != '-':
        ok = ok and (x30 == int(exp, 0))
print("  ⟹ %s" % ("✅ 到达（stash 验证通过）" if ok else "⚠️ INCONCLUSIVE（stash 不符）"))
PY
rm -f /tmp/rec.$$
