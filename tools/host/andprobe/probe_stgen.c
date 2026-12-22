/* Read-only Android probe: compare GOP0/GOP2 INT and STGEN/SYNC candidates. */
extern void *dlsym(void *h, const char *n);
extern void *dlopen(const char *p, int f);
static long sc(long n, long a, long b, long c)
{ register long r0 __asm__("r0")=a, r1 __asm__("r1")=b, r2 __asm__("r2")=c, r7 __asm__("r7")=n;
  __asm__ volatile("svc 0" : "+r"(r0) : "r"(r1), "r"(r2), "r"(r7) : "memory"); return r0; }
static void put(const char *s){ unsigned long n=0; while(s[n])n++; sc(4,2,(long)s,n); }
static void puthex(unsigned long v){char b[12];int k;static const char*d="0123456789abcdef";
  b[0]='0';b[1]='x';for(k=0;k<8;k++)b[2+k]=d[(v>>((7-k)*4))&0xf];b[10]=' ';sc(4,2,(long)b,11);}
static int has(const char*h,long n,const char*nd){long q=0,k,t;while(nd[q])q++;
  for(k=0;k+q<=n;k++){for(t=0;t<q;t++)if(h[k+t]!=nd[t])break;if(t==q)return 1;}return 0;}
static unsigned long find_off(unsigned long pa)
{ static char b[16384]; char off[16]; int i,p=15; long fd=sc(5,(long)"/proc/self/maps",0,0),n; unsigned long res=0,v=pa;
  if(fd<0)return 0; n=sc(3,fd,(long)b,sizeof(b)-1); sc(6,fd,0,0);
  if(n<=0)return 0; b[n]=0;
  off[15]=0; do{int d=v&0xf;off[--p]=d<10?'0'+d:'a'+d-10;v>>=4;}while(v);
  for(i=p;i<16;i++)off[i-p]=off[i]; off[16-p]=0;
  { long s=0; while(s<n){long e=s,k,m=-1;unsigned long st=0;
    while(e<n&&b[e]!='\n')e++;
    if(has(b+s,e-s,"/dev/miomap")&&has(b+s,e-s,off)){
      for(k=s;k<e;k++)if(b[k]=='-'){m=k;break;}
      if(m>s)for(k=s;k<m;k++){char c=b[k];
        if(c>='0'&&c<='9')st=st*16+(c-'0');else if(c>='a'&&c<='f')st=st*16+(c-'a'+10);}
      if(st){res=st;break;}}
    s=e+1; } }
  return res; }
static unsigned long riu;
static unsigned int r16(unsigned long pa){ return *(volatile unsigned short *)(riu + (pa - 0x1f200000UL)); }
__attribute__((constructor)) static void probe(void)
{
  void *h=dlopen("/data/local/tmp/libutopia.so",2);
  unsigned long addrs[]={0x1f240420UL,0x1f241020UL,0x1f262148UL,0x1f262004UL,0x1f262014UL,0x1f264004UL,0x1f264040UL,0x1f260018UL};
  unsigned int first[8],last[8],chg[8]; int i; unsigned long n,j;
  if(!h){put("[stgen] dlopen failed\n");return;}
  { int (*mi)(void)=dlsym(h,"MDrv_MMIO_Init"); if(mi) mi(); }
  riu=find_off(0x1f200000UL); put("[stgen] RIU "); puthex(riu); put("\n");
  if(!riu)return;
  for(i=0;i<8;i++){first[i]=last[i]=r16(addrs[i]);chg[i]=0;}
  for(n=0;n<2000000;n++) for(j=0;j<8;j++){
    unsigned int v=r16(addrs[j]);
    if(v!=last[j]){chg[j]++;last[j]=v;}
  }
  for(i=0;i<8;i++){
    puthex(addrs[i]);put(": ");puthex(first[i]);put("->");puthex(last[i]);
    put(" changes=");puthex(chg[i]);put("\n");
  }
}
