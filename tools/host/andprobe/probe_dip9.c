extern void *dlsym(void *h,const char*n); extern void *dlopen(const char*p,int f);
static long sc(long n,long a,long b,long c){register long r0 __asm__("r0")=a,r1 __asm__("r1")=b,r2 __asm__("r2")=c,r7 __asm__("r7")=n;__asm__ volatile("svc 0":"+r"(r0):"r"(r1),"r"(r2),"r"(r7):"memory");return r0;}
static void out(const char*s){long n=0;while(s[n])n++;sc(4,1,(long)s,n);} static void dec(long v){char b[24];int i=23;b[i]=0;int neg=v<0;if(neg)v=-v;if(!v)b[--i]='0';while(v){b[--i]='0'+v%10;v/=10;}if(neg)b[--i]='-';out(b+i);} static void rv(const char*s,long r){out(s);out("=");dec(r);out("\n");}
static void p16(unsigned char*p,int o,unsigned v){p[o]=v;p[o+1]=v>>8;} static void p32(unsigned char*p,int o,unsigned v){p[o]=v;p[o+1]=v>>8;p[o+2]=v>>16;p[o+3]=v>>24;}
__attribute__((constructor)) static void run(void){out("[dip9] begin\n");void*h=dlopen("/data/local/tmp/libutopia.so",2);if(!h){out("no\n");return;}
 int(*mi)(void)=dlsym(h,"MsOS_Init"); int(*ui)(void)=dlsym(h,"UtopiaInit"); if(mi)mi(); if(ui)ui();
 int(*q)(int)=dlsym(h,"MApi_XC_DIP_QueryResource"); int(*g)(int)=dlsym(h,"MApi_XC_DIP_GetResource"); int(*init)(int)=dlsym(h,"MApi_XC_DIP_InitByDIP"); int(*setprop)(unsigned char*,int)=dlsym(h,"MApi_XC_DIP_SetDIPWinProperty"); int(*fmt)(int,int)=dlsym(h,"MApi_XC_DIP_SetOutputDataFmt"); int(*outcap)(int,int,int)=dlsym(h,"MApi_XC_DIP_SetOutputCapture"); int(*ena)(int,int)=dlsym(h,"MApi_XC_DIP_Ena"); int(*cap)(int)=dlsym(h,"MApi_XC_DIP_CapOneFrame"); int(*capf)(int)=dlsym(h,"MApi_XC_DIP_CapOneFrameFast"); int(*rel)(int)=dlsym(h,"MApi_XC_DIP_ReleaseResource");
 if(!q||!g||!init||!setprop||!fmt||!outcap||!ena||!cap||!rel){out("missing\n");return;}
 for(int w=0;w<3;w++){
  out("=== win ");dec(w);out("\n"); rv("query",q(w)); long gr=g(w); rv("get",gr); if(gr<=0){out("skip\n");continue;} rv("init",init(w));
  unsigned char prop[27]; for(int i=0;i<27;i++)prop[i]=0; prop[0]=1; p16(prop,1,1920); p16(prop,3,1080); p16(prop,5,1920); p32(prop,7,0x24E00000); p32(prop,11,0x26E00000); p32(prop,15,0x24E00000); p32(prop,19,0x24E00000); p32(prop,23,6);
  rv("set",setprop(prop,w)); rv("fmt",fmt(2,w)); rv("outcap",outcap(1,0,w)); rv("ena",ena(1,w)); rv("cap",cap(w)); if(capf)rv("capf",capf(w)); rv("rel",rel(w));
 }
 out("[dip9] done\n");
}
