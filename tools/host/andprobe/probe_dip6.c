extern void *dlsym(void *h,const char*n); extern void *dlopen(const char*p,int f);
static long sc(long n,long a,long b,long c){register long r0 __asm__("r0")=a,r1 __asm__("r1")=b,r2 __asm__("r2")=c,r7 __asm__("r7")=n;__asm__ volatile("svc 0":"+r"(r0):"r"(r1),"r"(r2),"r"(r7):"memory");return r0;}
static void out(const char*s){long n=0;while(s[n])n++;sc(4,1,(long)s,n);} static void dec(long v){char b[24];int i=23;b[i]=0;int neg=v<0;if(neg)v=-v;if(!v)b[--i]='0';while(v){b[--i]='0'+v%10;v/=10;}if(neg)b[--i]='-';out(b+i);} static void hex(unsigned long v){char b[12];int i;static const char*h="0123456789abcdef";b[0]='0';b[1]='x';for(i=0;i<8;i++)b[2+i]=h[(v>>(28-4*i))&15];b[10]=' ';b[11]=0;sc(4,1,(long)b,11);} static void rv(const char*s,long r){out(s);out("=");dec(r);out("\n");}
static int has(const char*h,long n,const char*nd){long q=0,k,t;while(nd[q])q++;for(k=0;k+q<=n;k++){for(t=0;t<q;t++)if(h[k+t]!=nd[t])break;if(t==q)return 1;}return 0;}
static unsigned long find_off(unsigned long pa){static char b[16384];char off[16];int i,p=15;long fd=sc(5,(long)"/proc/self/maps",0,0),n;unsigned long res=0,v=pa;if(fd<0)return 0;n=sc(3,fd,(long)b,sizeof(b)-1);sc(6,fd,0,0);if(n<=0)return 0;b[n]=0;off[15]=0;do{int d=v&0xf;off[--p]=d<10?'0'+d:'a'+d-10;v>>=4;}while(v);for(i=p;i<16;i++)off[i-p]=off[i];off[16-p]=0;{long s=0;while(s<n){long e=s,k,m=-1;unsigned long st=0;while(e<n&&b[e]!='\n')e++;if(has(b+s,e-s,"/dev/miomap")&&has(b+s,e-s,off)){for(k=s;k<e;k++)if(b[k]=='-'){m=k;break;}if(m>s)for(k=s;k<m;k++){char c=b[k];if(c>='0'&&c<='9')st=st*16+(c-'0');else if(c>='a'&&c<='f')st=st*16+(c-'a'+10);}if(st){res=st;break;}}s=e+1;}}return res;}
static unsigned long riu; static unsigned short r16(unsigned long pa){return *(volatile unsigned short*)(riu+(pa-0x1f200000UL));}
static void p16(unsigned char*p,int o,unsigned v){p[o]=v;p[o+1]=v>>8;} static void p32(unsigned char*p,int o,unsigned v){p[o]=v;p[o+1]=v>>8;p[o+2]=v>>16;p[o+3]=v>>24;}
__attribute__((constructor)) static void run(void){out("[dip6] begin\n");void*h=dlopen("/data/local/tmp/libutopia.so",2);if(!h){out("no\n");return;}
 int(*mi)(void)=dlsym(h,"MsOS_Init"); int(*ui)(void)=dlsym(h,"UtopiaInit"); int(*mmio)(void)=dlsym(h,"MDrv_MMIO_Init"); if(mi)mi(); if(ui)ui(); if(mmio)mmio();
 int(*q)(int)=dlsym(h,"MApi_XC_DIP_QueryResource"); int(*g)(int)=dlsym(h,"MApi_XC_DIP_GetResource"); int(*init)(int)=dlsym(h,"MApi_XC_DIP_InitByDIP");
 int(*setprop)(unsigned char*,int)=dlsym(h,"MApi_XC_DIP_SetDIPWinProperty"); int(*fmt)(int,int)=dlsym(h,"MApi_XC_DIP_SetOutputDataFmt"); int(*outcap)(int,int,int)=dlsym(h,"MApi_XC_DIP_SetOutputCapture"); int(*ena)(int,int)=dlsym(h,"MApi_XC_DIP_Ena"); int(*cap)(int)=dlsym(h,"MApi_XC_DIP_CapOneFrame"); int(*rel)(int)=dlsym(h,"MApi_XC_DIP_ReleaseResource");
 if(!q||!g||!init||!setprop||!fmt||!outcap||!ena||!cap||!rel){out("missing\n");return;}
 rv("query",q(0)); long gr=g(0);rv("get",gr); if(gr<=0){out("noget\n");return;} rv("init",init(0));
 unsigned char prop[27]; for(int i=0;i<27;i++)prop[i]=0; prop[0]=1; p16(prop,1,1920); p16(prop,3,1080); p16(prop,5,1920); p32(prop,7,0x24E00000); p32(prop,11,0x26E00000); p32(prop,15,0x24E00000); p32(prop,19,0x24E00000); p32(prop,23,6);
 rv("set",setprop(prop,0)); rv("fmt",fmt(2,0)); rv("outcap",outcap(1,0,0)); rv("ena",ena(1,0)); rv("cap",cap(0));
 riu=find_off(0x1f200000UL); out("RIU ");hex(riu);out("\n"); if(riu){for(unsigned long a=0x1f266000UL;a<0x1f268000UL;a+=4){unsigned short v=r16(a); if(v){hex(a);out(" ");hex(v);out("\n");}}}
 rv("rel",rel(0)); out("[dip6] done\n");
}
