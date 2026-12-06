import sys, subprocess, struct, bisect
NM='/home/emfox/coding/m7642-build/toolchain/gcc13/bin/aarch64-buildroot-linux-gnu-nm'
READELF='/home/emfox/coding/m7642-build/toolchain/gcc13/bin/aarch64-buildroot-linux-gnu-readelf'
ko, fn = sys.argv[1], sys.argv[2]
d=open(ko,'rb').read()
syms={}
for line in subprocess.run([NM,ko],capture_output=True,text=True).stdout.splitlines():
    p=line.split()
    if len(p)==3: syms[int(p[0],16)]=p[2]
names=subprocess.run([NM,ko],capture_output=True,text=True).stdout
addr=[int(l.split()[0],16) for l in names.splitlines() if len(l.split())==3 and l.split()[1] in 'tT']
addr.sort()
def who(a):
    i=bisect.bisect_right(addr,a)-1
    if i<0: return '?'
    import subprocess as sp
    return syms.get(addr[i],'?')
start=end=None
for line in names.splitlines():
    p=line.split()
    if len(p)==3 and p[2]==fn: start=int(p[0],16)
# size from readelf symtab is easier: use next symbol
i=bisect.bisect_right(addr,start); end=addr[i] if i<len(addr) else start+0x1000
# relocations ------------------------------------------------
rel={}
out=subprocess.run([READELF,'-rW',ko],capture_output=True,text=True).stdout
for line in out.splitlines():
    p=line.split()
    if len(p)>=5 and p[2]=='R_AARCH64_CALL26':
        rel[int(p[0],16)]=p[4]
seen={}
for off in range(start,end,4):
    w=struct.unpack_from('<I',d,off)[0]
    if (w & 0xFC000000)==0x94000000:
        tgt=rel.get(off)
        if tgt: seen[tgt]=seen.get(tgt,0)+1
print(f"{fn}: {start:#x}..{end:#x} ({end-start} bytes), {sum(seen.values())} calls")
for t,n in sorted(seen.items(), key=lambda kv:-kv[1]):
    print(f"   {n:3d}x {t}")
