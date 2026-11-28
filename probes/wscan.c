/* Minimal nl80211 scanner: trigger a scan on an interface and print the BSS
 * list.  No libnl, no iw -- just generic netlink, because the initramfs has
 * nothing else and this is the only way to prove the radio works. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <unistd.h>
#include <errno.h>
#include <net/if.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <linux/netlink.h>
#include <linux/genetlink.h>

#define NL80211_CMD_GET_WIPHY 1
#define NL80211_CMD_TRIGGER_SCAN 33
#define NL80211_CMD_NEW_SCAN_RESULTS 34
#define NL80211_CMD_GET_SCAN 32

#define NL80211_ATTR_IFINDEX 3
#define NL80211_ATTR_SSID 52
#define NL80211_ATTR_SCAN_SSIDS 7
#define NL80211_ATTR_BSS 47
#define NL80211_BSS_BSSID 1
#define NL80211_BSS_FREQUENCY 2
#define NL80211_BSS_INFORMATION_ELEMENTS 4
#define NL80211_BSS_SIGNAL_MBM 5

static int nlfd, famid;
static unsigned int seqno;

static int send_cmd(int cmd, int flags, void *attrs, int alen)
{
	char buf[4096];
	struct nlmsghdr *nh = (struct nlmsghdr *)buf;
	struct genlmsghdr *gh;
	int len;

	memset(buf, 0, sizeof(buf));
	nh->nlmsg_len = NLMSG_LENGTH(GENL_HDRLEN);
	nh->nlmsg_type = famid;
	nh->nlmsg_flags = NLM_F_REQUEST | flags;
	nh->nlmsg_seq = ++seqno;
	gh = (struct genlmsghdr *)NLMSG_DATA(nh);
	gh->cmd = cmd;
	gh->version = 1;
	if (alen) {
		memcpy(buf + nh->nlmsg_len, attrs, alen);
		nh->nlmsg_len += NLMSG_ALIGN(alen);
	}
	len = nh->nlmsg_len;
	if (send(nlfd, buf, len, 0) < 0)
		return -errno;
	return 0;
}

static int attr_put(char *buf, int *off, int type, const void *data, int len)
{
	struct nlattr *a = (struct nlattr *)(buf + *off);

	a->nla_type = type;
	a->nla_len = NLA_HDRLEN + len;
	if (data && len)
		memcpy((char *)a + NLA_HDRLEN, data, len);
	*off += NLA_ALIGN(a->nla_len);
	return 0;
}

static void parse_bss(struct nlattr *bss)
{
	int rem = bss->nla_len - NLA_HDRLEN;
	struct nlattr *a = (struct nlattr *)((char *)bss + NLA_HDRLEN);
	static char ssid[64];
	unsigned char *bssid = NULL;
	int freq = 0, sig = 0;
	static const unsigned char *ies = NULL;
	int ielen = 0;

	ssid[0] = 0;
	while (rem > 0) {
		int t = a->nla_type & 0x3fff;
		int l = a->nla_len - NLA_HDRLEN;
		void *d = (char *)a + NLA_HDRLEN;

		switch (t) {
		case NL80211_BSS_BSSID: bssid = d; break;
		case NL80211_BSS_FREQUENCY: freq = *(int *)d; break;
		case NL80211_BSS_SIGNAL_MBM: sig = *(int *)d; break;
		case NL80211_BSS_INFORMATION_ELEMENTS: ies = d; ielen = l; break;
		}
		rem -= NLA_ALIGN(a->nla_len);
		a = (struct nlattr *)((char *)a + NLA_ALIGN(a->nla_len));
	}
	/* SSID is element 0 inside the IE blob */
	if (ies) {
		int off = 0;

		while (off + 2 <= ielen) {
			int id = ies[off], il = ies[off + 1];

			if (off + 2 + il > ielen)
				break;
			if (id == 0) {
				int n = il > 32 ? 32 : il;

				memcpy(ssid, ies + off + 2, n);
				ssid[n] = 0;
				break;
			}
			off += 2 + il;
		}
	}
	printf("bss %02x:%02x:%02x:%02x:%02x:%02x freq=%d sig=%d ssid=\"%s\"\n",
	       bssid ? bssid[0] : 0, bssid ? bssid[1] : 0, bssid ? bssid[2] : 0,
	       bssid ? bssid[3] : 0, bssid ? bssid[4] : 0, bssid ? bssid[5] : 0,
	       freq, sig, ssid);
	fflush(stdout);
}

int main(int argc, char **argv)
{
	const char *ifn = argc > 1 ? argv[1] : "wlan0";
	struct sockaddr_nl sa = { .nl_family = AF_NETLINK };
	char attrs[512];
	int off = 0, ifidx = if_nametoindex(ifn);
	struct timeval tv = { .tv_sec = 20 };
	char rbuf[8192];

	/* The netdev can appear a moment after the driver finishes init, so wait
	 * for it instead of failing once (measured: wlan0 showed up 60 ms after
	 * the first lookup). */
	{
		int i;

		for (i = 0; i < 60 && !ifidx; i++) {
			if (i)
				usleep(500 * 1000);
			ifidx = if_nametoindex(ifn);
		}
	}
	if (!ifidx) {
		printf("wscan: no such interface %s (%s)\n", ifn, strerror(errno));
		return 1;
	}
	/* bring the interface up: mac80211 refuses to scan a down netdev */
	{
		int s = socket(AF_INET, SOCK_DGRAM, 0);
		struct ifreq ifr;

		if (s >= 0) {
			memset(&ifr, 0, sizeof(ifr));
			strncpy(ifr.ifr_name, ifn, IFNAMSIZ - 1);
			if (ioctl(s, SIOCGIFFLAGS, &ifr) == 0) {
				ifr.ifr_flags |= IFF_UP | IFF_RUNNING;
				if (ioctl(s, SIOCSIFFLAGS, &ifr) != 0)
					printf("wscan: cannot bring %s up (%s)\n",
					       ifn, strerror(errno));
				else
					printf("wscan: %s is up\n", ifn);
			} else {
				printf("wscan: SIOCGIFFLAGS failed (%s)\n", strerror(errno));
			}
			close(s);
		}
	}

	nlfd = socket(AF_NETLINK, SOCK_RAW, NETLINK_GENERIC);
	if (nlfd < 0) { perror("socket"); return 1; }
	if (bind(nlfd, (struct sockaddr *)&sa, sizeof(sa)) < 0) { perror("bind"); return 1; }
	setsockopt(nlfd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));

	/* resolve the nl80211 family id */
	{
		char b[256];
		struct nlmsghdr *nh = (struct nlmsghdr *)b;
		struct genlmsghdr *gh;
		struct nlattr *a;
		int n;

		memset(b, 0, sizeof(b));
		nh->nlmsg_len = NLMSG_LENGTH(GENL_HDRLEN);
		nh->nlmsg_type = GENL_ID_CTRL;
		nh->nlmsg_flags = NLM_F_REQUEST;
		nh->nlmsg_seq = ++seqno;
		gh = (struct genlmsghdr *)NLMSG_DATA(nh);
		gh->cmd = CTRL_CMD_GETFAMILY;
		gh->version = 1;
		a = (struct nlattr *)(b + nh->nlmsg_len);
		a->nla_type = CTRL_ATTR_FAMILY_NAME;
		a->nla_len = NLA_HDRLEN + strlen("nl80211") + 1;
		strcpy((char *)a + NLA_HDRLEN, "nl80211");
		nh->nlmsg_len += NLA_ALIGN(a->nla_len);
		if (send(nlfd, b, nh->nlmsg_len, 0) < 0) { perror("send"); return 1; }
		n = recv(nlfd, b, sizeof(b), 0);
		if (n < 0) { perror("recv family"); return 1; }
		for (a = (struct nlattr *)(b + NLMSG_LENGTH(GENL_HDRLEN));
		     (char *)a < b + n; a = (struct nlattr *)((char *)a + NLA_ALIGN(a->nla_len))) {
			if ((a->nla_type & 0x3fff) == CTRL_ATTR_FAMILY_ID) {
				famid = *(unsigned short *)((char *)a + NLA_HDRLEN);
				break;
			}
		}
		if (!famid) { printf("wscan: nl80211 family not found\n"); return 1; }
	}

	/* trigger a scan */
	off = 0;
	attr_put(attrs, &off, NL80211_ATTR_IFINDEX, &ifidx, 4);
	attr_put(attrs, &off, NL80211_ATTR_SCAN_SSIDS, NULL, 0);
	if (send_cmd(NL80211_CMD_TRIGGER_SCAN, 0, attrs, off) < 0) {
		printf("wscan: trigger failed\n");
		return 1;
	}
	{
		int n = recv(nlfd, rbuf, sizeof(rbuf), 0);
		struct nlmsghdr *nh = (struct nlmsghdr *)rbuf;

		if (n < 0) { printf("wscan: no reply (%s)\n", strerror(errno)); return 1; }
		if (nh->nlmsg_type == NLMSG_ERROR) {
			struct nlmsgerr *e = (struct nlmsgerr *)NLMSG_DATA(nh);

			printf("wscan: trigger error %d (%s)\n", e->error, strerror(-e->error));
			return 1;
		}
	}
	printf("wscan: scan triggered on %s, waiting\n", ifn);
	fflush(stdout);
	sleep(6);

	/* dump the results */
	off = 0;
	attr_put(attrs, &off, NL80211_ATTR_IFINDEX, &ifidx, 4);
	send_cmd(NL80211_CMD_GET_SCAN, NLM_F_DUMP, attrs, off);
	for (;;) {
		int n = recv(nlfd, rbuf, sizeof(rbuf), 0);
		struct nlmsghdr *nh = (struct nlmsghdr *)rbuf;

		if (n < 0) break;
		for (; NLMSG_OK(nh, (unsigned)n); nh = NLMSG_NEXT(nh, n)) {
			struct genlmsghdr *gh;
			struct nlattr *a;
			int rem;

			if (nh->nlmsg_type == NLMSG_DONE)
				return 0;
			if (nh->nlmsg_type == NLMSG_ERROR)
				return 0;
			gh = (struct genlmsghdr *)NLMSG_DATA(nh);
			rem = nh->nlmsg_len - NLMSG_LENGTH(GENL_HDRLEN);
			for (a = (struct nlattr *)((char *)gh + GENL_HDRLEN); rem > 0;
			     a = (struct nlattr *)((char *)a + NLA_ALIGN(a->nla_len))) {
				rem -= NLA_ALIGN(a->nla_len);
				if ((a->nla_type & 0x3fff) == NL80211_ATTR_BSS) {
					struct nlattr *b;
					int brem = a->nla_len - NLA_HDRLEN;

					b = (struct nlattr *)((char *)a + NLA_HDRLEN);
					while (brem > 0) {
						if ((b->nla_type & 0x3fff) == NL80211_BSS_BSSID)
							break;
						brem -= NLA_ALIGN(b->nla_len);
						b = (struct nlattr *)((char *)b + NLA_ALIGN(b->nla_len));
					}
					parse_bss(a);
				}
			}
		}
	}
	return 0;
}
