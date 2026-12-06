import sys, subprocess, re, bisect
NM='/home/emfox/coding/m7642-build/toolchain/gcc13/bin/aarch64-buildroot-linux-gnu-nm'
OD='/home/emfox/coding/m7642-build/toolchain/gcc13/bin/aarch64-buildroot-linux-gnu-objdump'
ko, fn = sys.argv[1], sys.argv[2]
out=subprocess.run([NM,ko],capture_output=True,text=True).stdout
syms=[]
for l in out.splitlines():
    p=l.split()
    if len(p)==3 and p[1] in 'tT': syms.append((int(p[0],16),p[2]))
syms.sort(); addrs=[a for a,_ in syms]
start=next(a for a,n in syms if n==fn)
i=bisect.bisect_right(addrs,start); end=addrs[i] if i<len(addrs) else start+0x2000
dis=subprocess.run([OD,'-d','--start-address=%d'%start,'--stop-address=%d'%end,ko],
                   capture_output=True,text=True).stdout
PAGES={0x240:'GOP',0x260:'OSD',0x261:'B15',0x262:'TG',0x266:'D266',0x267:'D267',0x201:'CLK',0x20e:'AFBC',0x2c4:'D2C4'}
base={}; imm={}; hits=[]
for line in dis.splitlines():
    m=re.match(r'\s*([0-9a-f]+):\s+[0-9a-f]+\s+(\S+)\s*(.*)$', line)
    if not m: continue
    op, args = m.group(2), m.group(3)
    if op=='add' and 'lsl #12' in args:
        mm=re.match(r'(x\d+), (x\d+), #0x([0-9a-f]+)', args)
        if mm:
            page=int(mm.group(3),16)
            if page in PAGES: base[mm.group(1)]=page<<12
            else: base.pop(mm.group(1),None)
    elif op=='mov':
        mm=re.match(r'(w\d+|x\d+), #0x([0-9a-f]+)', args)
        if mm: imm[mm.group(1)]=int(mm.group(2),16)
    elif op=='strh':
        mm=re.match(r'(w\d+), \[(x\d+)(?:, #(\d+))?\]', args)
        if mm:
            rt,rn,disp=mm.group(1),mm.group(2),int(mm.group(3) or 0)
            if rn in base and rt in imm:
                hits.append((base[rn]+disp, imm[rt], int(m.group(1),16)))
print(f"{fn}: {len(hits)} constant writes")
for a,v,at in hits[:50]: print(f"   0x{a:08x} <- 0x{v:04x}")
