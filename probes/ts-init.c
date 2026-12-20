// SPDX-License-Identifier: GPL-2.0
/*
 * Minimal bring-up init for the M7642 test initramfs ("ts").
 *
 * Brings up eth0 with a static address and starts dropbear, then does nothing
 * else.  There is no root mount and no eMMC access at all: the point is to
 * have a shell on a board whose eMMC driver is the thing under test, so that
 * the driver can be loaded by hand and its errors read with dmesg instead of
 * taking the whole boot down with it.
 *
 * Boot with m7642_ip=<addr>/<prefix>, or the defaults below.
 */

#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <net/if.h>
#include <netinet/in.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <time.h>
#include <sys/mount.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>

#define DEFAULT_IP	"192.168.10.61"
#define DEFAULT_PREFIX	24
#define DEFAULT_GW	"192.168.10.1"





/*
 * Black box: one line per boot step, appended to the eMMC log partition.
 *
 * This is the only observation channel the board has when nothing else works
 * -- no serial, and the kernel ring buffer rolls over before anyone looks.
 * Records go to block 129 onwards: the first ten blocks of p12 hold a real
 * devicetree and must not be touched.
 */
#define BB_DEV	"/dev/mmcblk0p12"
#define BB_BLK	129	/* first block past the real devicetree */
#define BB_REC	512
#define BB_RING	1024	/* 512 KiB of ring, the partition is 1 MiB */

static int bb_fd = -1;
static unsigned int bb_seq;

/*
 * bb_open: the card is probed asynchronously, so the block node may not exist
 * yet when /init starts.  Retry for ten seconds before giving up.
 */
static void bb_open(void)
{
	int i;

	for (i = 0; i < 40 && bb_fd < 0; i++) {
		bb_fd = open(BB_DEV, O_WRONLY);
		if (bb_fd < 0)
			usleep(250 * 1000);
	}
}

/*
 * bb_log: one fixed-size record per step, walked round a ring that starts at
 * block 129.  The first ten blocks of the partition hold a real devicetree
 * and are never touched; O_APPEND is meaningless on a block device, so the
 * offset has to be set explicitly.
 */
static void bb_log(const char *tag)
{
	char rec[BB_REC];
	struct timespec ts;
	off_t pos;
	int n;

	if (bb_fd < 0)
		return;

	clock_gettime(CLOCK_MONOTONIC, &ts);
	memset(rec, 0, sizeof(rec));
	n = snprintf(rec, sizeof(rec), "M764 ts %u.%03u %s\n",
		     (unsigned)ts.tv_sec, (unsigned)(ts.tv_nsec / 1000000), tag);

	pos = (off_t)(BB_BLK + (bb_seq++ % BB_RING)) * BB_REC;
	if (lseek(bb_fd, pos, SEEK_SET) != pos)
		return;
	if (n > 0)
		(void)write(bb_fd, rec, sizeof(rec));
	(void)fsync(bb_fd);
}

static int kmsg;

static void msg(const char *fmt, ...)
{
	char buf[256];
	va_list ap;
	int n;

	va_start(ap, fmt);
	n = vsnprintf(buf, sizeof(buf), fmt, ap);
	va_end(ap);
	if (n > 0 && kmsg >= 0)
		(void)write(kmsg, buf, n);
}

/*
 * cmdline_get: read /proc/cmdline and return the value of key=..., or NULL.
 * Only the first match is returned; the buffer is static so the caller must
 * not hold more than one value at a time.
 */
static char *cmdline_get(const char *key)
{
	static char line[1024];
	static char val[128];
	char *p;
	int fd;
	ssize_t n;
	size_t kl = strlen(key);

	fd = open("/proc/cmdline", O_RDONLY);
	if (fd < 0)
		return NULL;
	n = read(fd, line, sizeof(line) - 1);
	close(fd);
	if (n <= 0)
		return NULL;
	line[n] = 0;

	for (p = line; (p = strstr(p, key)); p++) {
		if (p != line && p[-1] != ' ')
			continue;
		if (p[kl] != '=')
			continue;
		p += kl + 1;
		n = strcspn(p, " \n");
		if ((size_t)n >= sizeof(val))
			n = sizeof(val) - 1;
		memcpy(val, p, n);
		val[n] = 0;
		return val;
	}
	return NULL;
}

/*
 * if_up: set the address and netmask on ifname and bring it up, in one
 * SIOCSIFADDR / SIOCSIFNETMASK / SIOCSIFFLAGS pass.
 */
static int if_carrier(const char *ifname);

static int if_up(const char *ifname, const char *addr, int prefix)
{
	struct ifreq ifr;
	struct sockaddr_in *sin;
	uint32_t mask;
	int fd, i;

	fd = socket(AF_INET, SOCK_DGRAM, 0);
	if (fd < 0) {
		msg("ts: socket: %d\n", errno);
		return -1;
	}

	memset(&ifr, 0, sizeof(ifr));
	strncpy(ifr.ifr_name, ifname, IFNAMSIZ - 1);

	if (ioctl(fd, SIOCGIFINDEX, &ifr) != 0) {
		msg("ts: %s absent (%d)\n", ifname, errno);
		close(fd);
		return -1;
	}

	if (addr) {
		sin = (struct sockaddr_in *)&ifr.ifr_addr;
		sin->sin_family = AF_INET;
		if (inet_pton(AF_INET, addr, &sin->sin_addr) != 1) {
			msg("ts: bad address %s\n", addr);
			close(fd);
			return -1;
		}
		if (ioctl(fd, SIOCSIFADDR, &ifr) != 0)
			msg("ts: SIOCSIFADDR: %d\n", errno);
	}

	if (prefix > 0 && prefix <= 32) {
		mask = prefix == 32 ? 0xffffffffu : htonl(~((1u << (32 - prefix)) - 1));
		memset(&ifr.ifr_netmask, 0, sizeof(ifr.ifr_netmask));
		sin = (struct sockaddr_in *)&ifr.ifr_netmask;
		sin->sin_family = AF_INET;
		sin->sin_addr.s_addr = mask;
		if (ioctl(fd, SIOCSIFNETMASK, &ifr) != 0)
			msg("ts: SIOCSIFNETMASK: %d\n", errno);
	}

	/* bring it up; keep any flags the driver already had */
	memset(&ifr, 0, sizeof(ifr));
	strncpy(ifr.ifr_name, ifname, IFNAMSIZ - 1);
	if (ioctl(fd, SIOCGIFFLAGS, &ifr) == 0) {
		ifr.ifr_flags |= IFF_UP | IFF_RUNNING;
		if (ioctl(fd, SIOCSIFFLAGS, &ifr) != 0)
			msg("ts: SIOCSIFFLAGS: %d\n", errno);
	} else {
		msg("ts: SIOCGIFFLAGS: %d\n", errno);
	}

	close(fd);

	/* give the link a moment to report carrier before anyone tries ssh */
	for (i = 0; i < 50; i++) {
		if (if_carrier(ifname))
			break;
		usleep(100 * 1000);
	}
	msg("ts: %s %s/%d up, carrier=%d\n", ifname, addr ? addr : "-",
	    prefix, if_carrier(ifname));
	return 0;
}

static int if_carrier(const char *ifname)
{
	struct ifreq ifr;
	int fd, up = 0;

	fd = socket(AF_INET, SOCK_DGRAM, 0);
	if (fd < 0)
		return 0;
	memset(&ifr, 0, sizeof(ifr));
	strncpy(ifr.ifr_name, ifname, IFNAMSIZ - 1);
	if (ioctl(fd, SIOCGIFFLAGS, &ifr) == 0)
		up = !!(ifr.ifr_flags & IFF_RUNNING);
	close(fd);
	return up;
}

static void start_sshd(void)
{
	pid_t p;

	p = fork();
	if (p == 0) {
		execl("/bin/sh", "sh", "/etc/m7642/sshd.sh", (char *)NULL);
		_exit(127);
	}
	if (p < 0)
		msg("ts: fork sshd: %d\n", errno);
}

/*
 * snapshot_dmesg: the ring buffer is small and rolls over during boot, so
 * keep a copy where the shell can read it.  Refreshed once more later.
 */
static void snapshot_dmesg(const char *path)
{
	int k, f;
	char buf[4096];
	ssize_t n;

	k = open("/dev/kmsg", O_RDONLY | O_NONBLOCK);
	if (k < 0)
		return;
	f = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
	if (f < 0) {
		close(k);
		return;
	}
	while ((n = read(k, buf, sizeof(buf))) > 0)
		(void)write(f, buf, n);
	close(f);
	close(k);
}

static void refresh_later(void)
{
	pid_t p;

	p = fork();
	if (p == 0) {
		sleep(20);
		snapshot_dmesg("/tmp/boot-dmesg-late.txt");
		_exit(0);
	}
}

int main(void)
{
	char *ip, *pfx;
	int prefix = DEFAULT_PREFIX;

	mount("devtmpfs", "/dev", "devtmpfs", 0, NULL);
	/* only now does /dev/kmsg exist */
	kmsg = open("/dev/kmsg", O_WRONLY);
	if (kmsg < 0)
		kmsg = -1;
	mount("proc", "/proc", "proc", 0, NULL);
	mount("sysfs", "/sys", "sysfs", 0, NULL);
	mount("tmpfs", "/tmp", "tmpfs", 0, NULL);

	mkdir("/dev/pts", 0755);
	mount("devpts", "/dev/pts", "devpts", 0, NULL);

	bb_open();
	bb_log("init up");
	msg("ts: init up, bringing up the network\n");

	ip = cmdline_get("m7642_ip");
	pfx = cmdline_get("m7642_prefix");
	if (pfx)
		prefix = atoi(pfx);
	if (!ip)
		ip = DEFAULT_IP;

	/*
	 * eth0 is driven by the built-in vendor emac, which works in both
	 * directions on this board; the upstream macb driver only receives.
	 * Nothing to load here.
	 */
	bb_log("before if_up");
	if_up("eth0", ip, prefix);
	bb_log(if_carrier("eth0") ? "eth carrier" : "eth NO carrier");

	bb_log("eth up done");
	snapshot_dmesg("/tmp/boot-dmesg.txt");
	refresh_later();

	msg("ts: starting sshd\n");
	bb_log("before sshd");
	start_sshd();
	bb_log("sshd forked");

	bb_log("idle, waiting for ssh");
	/* Everything from here on happens over ssh. */
	for (;;)
		pause();
	return 0;
}
