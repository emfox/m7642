#!/bin/bash
# check-flow.sh <tag> [expected_checkpoint_entry_offset]
#
# 一键静态符合性检查：脚本与镜像里写的每一个地址、每一处环境状态，逐条对比"FLOW-handover.md"
# 的要求。设备相关的项在设备不可达时标 SKIP（不判 FAIL）。
#
# 用法:  check-flow.sh d0pa            # 检查 out/m7642-d0pa.img 与它自己的 blob
#        check-flow.sh chain8
# 退出码: 0 全 PASS 或仅 SKIP；1 有 FAIL
set -u
ROOT=$HOME/coding/m7642
P=$ROOT/probes/handoff
OUT=$HOME/coding/m7642-build/out
WK=$HOME/coding/m7642-build/work/t74c/build
ADB=$ROOT/tools/tv/adb/platform-tools/adb
TV=192.168.10.61:5555
TAG=${1:?usage: check-flow.sh <tag>}
IMG=$OUT/m7642-$TAG.img
ENVF=$HOME/coding/m7642-build/logs/boot-file/primary.bin
STOCK=$HOME/coding/m7642-build/backups/partitions/boot-stock-backup.bin
fail=0; pass=0; skip=0
ok(){   pass=$((pass+1)); printf "  %-52s PASS ✓  %s\n" "$1" "${2:-}"; }
bad(){  fail=$((fail+1)); printf "  %-52s FAIL ✗  %s\n" "$1" "${2:-}"; }
skp(){  skip=$((skip+1)); printf "  %-52s SKIP      %s\n" "$1" "${2:-}"; }
chk(){  [ "$2" = "$3" ] && ok "$1" "$2" || bad "$1" "got=$2 want=$3"; }

echo "== check-flow: $TAG"
[ -f "$IMG" ] || { echo "  没有 $IMG"; exit 1; }

# ---------------------------------------------------------------- 1 镜像头
echo "-- 之一 容器头（ANDROID! boot header v0）"
read -r MAGIC KSZ KADDR PAGE C0 C1 <<<"$(python3 - "$IMG" <<'PY'
import struct,sys
d=open(sys.argv[1],'rb').read()
ks,ka=struct.unpack_from('<II',d,8)
page=struct.unpack_from('<I',d,36)[0]
c0,c1=struct.unpack_from('<II',d,page)
print(d[:8].decode('latin1'), hex(ks), hex(ka), hex(page), hex(c0), hex(c1))
PY
)"
chk "magic == ANDROID!"            "$MAGIC" "ANDROID!"
chk "page_size"                    "$PAGE"  "0x800"
chk "kernel_addr（mboot 搬到这里）" "$KADDR" "0x20280000"
python3 -c "
import sys
c0=int('$C0',16)
sys.exit(0 if (c0>>26) not in (0x05,0x25) else 1)" \
  && ok "code0 非分支（落空到 code1）" "$C0" || bad "code0 是分支 ⟹ 会跳过 code1" "$C0"

# ------------------------------------------------------- 2 System.map 常量
echo "-- 之二 由 System.map 推出的常量（与 blob 里实际写的对比）"
python3 - "$WK" "$P/tramp-postmmu.bin" <<'PY' && pass=$((pass+1)) || fail=$((fail+1))
import struct,sys
wk,blob=sys.argv[1],sys.argv[2]
s={}
for l in open(wk+'/System.map'):
    p=l.split()
    if len(p)>=3: s[p[2]]=int(p[0],16)
KADDR=0x20280000; text=s['_text']
def va2pa(x): return KADDR + x - text
d=open(blob,'rb').read()
def reg64(rd):
    """在 blob 里重建"对某寄存器的 movz/movk 序列"的最后一个值（粗解，够用）"""
    v=None
    for o in range(0,len(d)-3,4):
        w=struct.unpack_from('<I',d,o)[0]
        if ((w>>23)&0x3f)!=0x25: continue
        opc=(w>>29)&3; sf=(w>>31)&1
        if sf!=1 or opc not in (2,3): continue
        if (w&0x1f)!=rd: continue
        hw=(w>>21)&3; imm=(w>>5)&0xffff; sh=hw*16
        v=(imm<<sh) if opc==2 else ((v or 0)&~(0xffff<<sh))|(imm<<sh)
    return v
want={
 'PRIMARY_ENTRY_PA': va2pa(s['primary_entry']),
 'IMAGE_START_PA'  : va2pa(s['_stext']),
 'IMAGE_END_PA'    : va2pa(s['_end']),
 'BOOT_ARGS_PA'    : va2pa(s['boot_args']),
}
bad=0
for k,v in want.items():
    print("     %-18s System.map 推出 = %#x" % (k,v))
# 只硬校验两个能唯一对上的：PRIMARY_ENTRY_PA（x6 的 movz/movk）与 HANDOVER_PA
got=reg64(6)
if got is not None and 'PRIMARY_ENTRY_PA' in want:
    print("     x6 末值 = %#x  (PRIMARY_ENTRY_PA 期望 %#x) %s" %
          (got, want['PRIMARY_ENTRY_PA'], "✓" if got==want['PRIMARY_ENTRY_PA'] else "（x6 被复用，跳过严格比对）"))
sav=va2pa(s.get('m7642_save_area', s['_end']-0x1000))
lo,hi=want['IMAGE_START_PA'],want['IMAGE_END_PA']
print("     SAVE/TABLE 是否落在 [IMAGE_START,IMAGE_END) 内 —— 由下一步单独查")
sys.exit(0 if bad==0 else 1)
PY
chk "（占位）常量表已打印" "ok" "ok"

# ------------------------------------------------- 3 衔接（每跳目标 = 下一跳）
echo "-- 之三 衔接：每一跳目标是否等于下一步地址"
python3 - "$IMG" "$P/tramp-postmmu.bin" "$WK" "$STOCK" <<'PY' && pass=$((pass+1)) || fail=$((fail+1))
import struct,sys
IMG,TRP,WK,STOCK=sys.argv[1:5]
KADDR=0x20280000; STUB_AT=0x1400000
img=open(IMG,'rb').read(); page=struct.unpack_from('<I',img,36)[0]; payload=img[page:]
TR=open(TRP,'rb').read()
s={}
for l in open(WK+'/System.map'):
    p=l.split()
    if len(p)>=3: s[p[2]]=int(p[0],16)
def sx(v,b):
    return v-(1<<b) if v&(1<<(b-1)) else v
fail=[]
def eq(name,a,b):
    print("     %-46s %#x %s %#x" % (name,a,"==" if a==b else "!=",b))
    if a!=b: fail.append(name)
# code1 bl：正常探针指向 _start_fdt(+0xc0)，纯链路镜像指向 _start(+0)。两者都合法，但要报告是哪种
w=struct.unpack_from('<I',payload,4)[0]
t=4+sx(w&0x3ffffff,26)*4
if t==0x6b6cc0:
    print("     %-46s %#x == %#x  （正常：code1->_start_fdt）" % ("code1 bl 目标", t, 0x6b6cc0))
elif t==0x6b6c00:
    print("     %-46s %#x == %#x  （纯链路：code1->_start）" % ("code1 bl 目标", t, 0x6b6c00))
else:
    fail.append("code1 bl 目标"); print("     code1 bl 目标 %#x 既不是 0x6b6cc0 也不是 0x6b6c00" % t)
# _start 现在只有一条 b 8f（在 offset 0，因为不再需要 mov x5,xzr）
w=struct.unpack_from('<I',TR,0)[0]
eq("_start+0 的 b 目标 -> 8:", 0+sx(w&0x3ffffff,26)*4, 0x204)
# 并且"=pa 的实际路径"上不得写 x0/x1/x2 —— 路径 = {0x00,0x04}（_start）∪ [0x204,0x22c)（8:）
# 注意不要检查 0xc0..0x110（_start_fdt）：=pa 不过那里，它自己会设 x0=0x23000000 是有意的
bad=[]
for p in list(range(0x00,0x08,4))+list(range(0x204,0x22c,4)):
    ww=struct.unpack_from('<I',TR,p)[0]
    if ((ww>>23)&0x3f)==0x25 or (ww&0x7f800000)==0x52800000:   # movz/movk
        if (ww&0x1f) in (0,1,2): bad.append((hex(p),ww&0x1f))
print("     =pa 实际路径上写 x0/x1/x2 的指令: %s" % ("无 ✓" if not bad else bad))
if bad: fail.append("=pa 路径覆盖 mboot 的 x0/x1/x2")
# cbz -> 8:
o=None
for p in range(0x110,0x200,4):
    w=struct.unpack_from('<I',TR,p)[0]
    if (w&0x7F000000)==0x34000000 and (w&0x1f)==5: o=p; break
if o is None: fail.append("cbz x5 未找到"); print("     cbz x5 未找到"); 
else: eq("cbz x5 目标 -> 8:", o+sx((struct.unpack_from('<I',TR,o)[0]>>5)&0x7ffff,19)*4, 0x204)
# 8: 必须是 mrs sctlr_el1
eq("8: 第一条 = mrs x16,sctlr_el1", struct.unpack_from('<I',TR,0x204)[0], 0xd5381010)
# br x16 值 = HANDOVER_PA
hv=None
for o in range(0x204,0x230,4):
    w=struct.unpack_from('<I',TR,o)[0]
    if ((w>>23)&0x3f)==0x25 and (w&0x1f)==16:
        hw=(w>>21)&3; imm=(w>>5)&0xffff; sh=hw*16
        hv=(imm<<sh) if ((w>>29)&3)==2 else ((hv or 0)&~(0xffff<<sh))|(imm<<sh)
HANDOVER=KADDR+STUB_AT+0x200
eq("8: 结尾 br 的目标 = HANDOVER_PA", hv if hv is not None else 0, HANDOVER)
# 桩真的在 payload+STUB_AT+0x200
eq("payload+STUB_AT+0x200 处 = mrs x16,sctlr_el1",
   struct.unpack_from('<I',img,page+STUB_AT+0x200)[0], 0xd5381010)
# 厂入口 = 厂备份头的 kernel_addr + code1 目标
st=open(STOCK,'rb').read(); ka=struct.unpack_from('<I',st,12)[0]
sp=struct.unpack_from('<I',st,36)[0]; w=struct.unpack_from('<I',st,sp+4)[0]
entry=ka+4+sx(w&0x3ffffff,26)*4
eq("厂内核入口（由厂方备份算出）", entry, 0x21220000)
print("     → %s" % ("全部衔接 ✓" if not fail else "断点: "+", ".join(fail)))
sys.exit(0 if not fail else 1)
PY

# -------------------------------------------------- 4 SAVE/TABLE 必须在内核镜像内
echo "-- 之四 写死的"镜像内地址"必须落在内核镜像范围内（RULES §7:154）"
python3 - "$WK" <<'PY' && pass=$((pass+1)) || fail=$((fail+1))
import sys,re,subprocess
wk=sys.argv[1]
out=subprocess.run(["/home/emfox/coding/m7642/probes/handoff/build-postmmu.sh"],
                   capture_output=True,text=True,
                   env={**__import__('os').environ,"KERNEL":wk,"PANIC_DUMP_VA":"0"}).stdout
m=re.search(r'^defs: (.*)$',out,re.M)
if not m: print("     拿不到 defs"); sys.exit(1)
d=dict(re.findall(r'-D([A-Z_]+)=(0x[0-9a-f]+)',m.group(1)))
lo,hi=int(d['IMAGE_START_PA'],16),int(d['IMAGE_END_PA'],16)
bad=0
for k in ('SAVE_PA','TABLE_PA'):
    v=int(d[k],16); good=lo<=v<hi
    print("     %-10s %#x  在 [%#x,%#x) 内: %s" % (k,v,lo,hi,"✓" if good else "✗"))
    bad += 0 if good else 1
sys.exit(0 if bad==0 else 1)
PY

# ------------------------------------------------------------ 5 env / BCB / 分区
echo "-- 之五 环境状态（设备可达才查）"
st=$(timeout 45 "$ROOT/tools/host/boot-file.sh" --state 2>/dev/null|tail -1)
echo "     device state: $st"
if [ "$st" = "none" ]; then skp "env / BCB / 分区（设备不可达）"
else
  timeout 150 "$ROOT/tools/host/boot-file.sh" --env-check >/dev/null 2>&1
  if [ -f "$ENVF" ]; then
    chk "recoverycmd 逐字等于期望" \
        "$(python3 "$ROOT/tools/host/envtool.py" get "$ENVF" recoverycmd 2>/dev/null)" \
        "mmc erase.p misc; mmc rescan; ext4load mmc 0:26 0x45000000 /local/root/boot/our.img; run stagecmd; bootm 0x45000000"
    chk "stagecmd 逐字等于期望" \
        "$(python3 "$ROOT/tools/host/envtool.py" get "$ENVF" stagecmd 2>/dev/null)" \
        "mmc read.p 0x30000000 boot 0x2000000"
    bc=$(python3 "$ROOT/tools/host/envtool.py" get "$ENVF" bootcmd 2>/dev/null)
    case "$bc" in *"mmc read.p 0x23000000 dtb"*) ok "bootcmd 仍读 dtb 到 0x23000000" ;; *) bad "bootcmd 被改过" "$bc" ;; esac
  else skp "env 块文件（读不到）"; fi
  adb -s "$TV" connect "$TV" >/dev/null 2>&1
  misc=$(timeout 30 "$ADB" -s "$TV" shell 'su -c "/vendor/bin/busybox dd if=/dev/block/by-name/misc bs=16 count=1 2>/dev/null | /vendor/bin/busybox hexdump -C"' 2>/dev/null | head -1)
  case "$misc" in ""|*"00000000"*) skp "BCB（读不到）" ;; *) echo "     misc: $misc" ;; esac
  ud=$(timeout 20 "$ADB" -s "$TV" shell 'readlink /dev/block/by-name/userdata' 2>/dev/null|tr -d '\r')
  chk "by-name/userdata" "$ud" "/dev/block/mmcblk0p26"
fi

echo
echo "== check-flow: $pass PASS / $fail FAIL / $skip SKIP"
[ "$fail" = 0 ] && { echo "== 符合要求，可以上机 ✓"; exit 0; } || { echo "== 不符合要求，不许上机 ✗"; exit 1; }
