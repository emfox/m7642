#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/mman.h>
#define RIU_PA 0x1F200000UL
int main(int argc, char **argv)
{
	unsigned gop; unsigned long long addr; double secs; int fps=30; long i,n;
	volatile uint8_t *riu; int fd; unsigned long win, bak; unsigned short ack;
	if(argc<4){fprintf(stderr,"usage: %s <gop> <addr> <secs> [fps]\n",argv[0]);return 2;}
	gop=strtoul(argv[1],NULL,0); addr=strtoull(argv[2],NULL,0); secs=atof(argv[3]); if(argc>4)fps=atoi(argv[4]);
	win=0x40600UL + gop*0x600UL; bak=0x405FCUL; ack=(unsigned short)(1u<<(12+gop));
	fd=open("/dev/mem",O_RDWR); if(fd<0){perror("open");return 1;}
	riu=mmap(NULL,0x80000,PROT_READ|PROT_WRITE,MAP_SHARED,fd,RIU_PA); if(riu==MAP_FAILED){perror("mmap");return 1;}
	*(volatile uint16_t *)(riu+win+8)=(uint16_t)(addr>>16);
	n=(long)(secs*fps);
	for(i=0;i<n;i++){
		*(volatile uint16_t *)(riu+win+4)=(uint16_t)((i&1)?2:0);
		*(volatile uint16_t *)(riu+bak)=ack;
		usleep(1000000/fps);
	}
	printf("flipped gop%u to %#llx for %.1fs at %d fps, bank0 ack=0x%x\n",gop,addr,secs,fps,ack);
	return 0;
}
