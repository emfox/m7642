/*
 * and-peek.c -- read RIU registers on Android by piggybacking on a vendor
 * process's existing /dev/miomap mapping.  Touches neither /dev/miomap nor the
 * display driver, so it cannot disturb the pipeline the way a fresh mmap does
 * (measured: three fresh-mmap attempts, three reboots).
 *
 * How: scan /proc/<pid>/maps for the window that contains the target PA, take
 * that mapping's VA, then PTRACE_ATTACH + PTRACE_PEEKDATA (read-only) and detach.
 * Target selection prefers a quiet vendor daemon over surfaceflinger.
 *
 * Usage: and-peek <pa> [pa ...]
 *        and-peek --list          (show processes and windows)
 */
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <dirent.h>
#include <ctype.h>
#include <errno.h>
#include <unistd.h>
#include <fcntl.h>
#include <sys/ptrace.h>
#include <sys/uio.h>
#include <sys/wait.h>
#include <sys/types.h>

#define MAXPA 16

struct win { unsigned long off, len, va; int pid; char comm[32]; };

static int read_comm(int pid, char *out, int n)
{
	char p[64]; int fd, r;
	snprintf(p, sizeof p, "/proc/%d/comm", pid);
	fd = open(p, O_RDONLY);
	if (fd < 0) return -1;
	r = read(fd, out, n - 1);
	close(fd);
	if (r <= 0) return -1;
	out[r] = 0;
	for (r = 0; out[r]; r++) if (out[r] == '\n') out[r] = 0;
	return 0;
}

/* Find the first mapping (preferring a non-surfaceflinger process) that covers pa. */
static int find_window(unsigned long pa, struct win *w)
{
	DIR *d = opendir("/proc");
	struct dirent *e;
	int best = -1;

	if (!d) return -1;
	while ((e = readdir(d))) {
		char path[80], line[256], comm[32];
		FILE *f;
		int pid;

		if (!isdigit((unsigned char)e->d_name[0])) continue;
		pid = atoi(e->d_name);
		snprintf(path, sizeof path, "/proc/%d/maps", pid);
		f = fopen(path, "r");
		if (!f) continue;
		if (read_comm(pid, comm, sizeof comm)) comm[0] = 0;
		while (fgets(line, sizeof line, f)) {
			unsigned long va0, va1, off;
			char perms[8], dev[16];
			unsigned long ino;
			char name[128];

			if (strstr(line, "miomap") == NULL) continue;
			if (sscanf(line, "%lx-%lx %7s %lx %15s %lu %127s",
				   &va0, &va1, perms, &off, dev, &ino, name) < 6)
				continue;
			if (pa < off || pa >= off + (va1 - va0)) continue;
			/* prefer daemons that are not the compositor */
			if (best < 0 || (strstr(w->comm, "surfacefinger") != NULL &&
					 strstr(comm, "surfacefinger") == NULL)) {
				w->off = off; w->len = va1 - va0; w->va = va0;
				w->pid = pid; snprintf(w->comm, sizeof w->comm, "%s", comm);
				best = 0;
			}
		}
		fclose(f);
	}
	closedir(d);
	return best;
}

/*
 * Two ways in.  /proc/<pid>/mem is the reliable one: PTRACE_PEEKDATA on a 32-bit
 * tracee from a 64-bit tracer returns EIO for addresses above its own idea of
 * the range, even though the mapping is perfectly valid.
 */
static int peek_mem(pid_t pid, unsigned long va, unsigned int *out)
{
	char p[64];
	ssize_t n;
	int fd;

	snprintf(p, sizeof p, "/proc/%d/mem", pid);
	fd = open(p, O_RDONLY);
	if (fd < 0) return -1;
	n = pread(fd, out, sizeof *out, (off_t)va);
	close(fd);
	return (n == sizeof *out) ? 0 : -1;
}

static int peek(pid_t pid, unsigned long va, unsigned int *out)
{
	long v;

	if (peek_mem(pid, va, out) == 0)
		return 0;
	errno = 0;
	v = ptrace(PTRACE_PEEKDATA, pid, (void *)va, NULL);
	if (errno) return -1;
	*out = (unsigned int)v;
	return 0;
}

int main(int argc, char **argv)
{
	unsigned long pas[MAXPA];
	int n = 0, i;

	setvbuf(stdout, NULL, _IOLBF, 0);
	if (argc < 2) { printf("usage: %s <pa> [pa ...] | --list\n", argv[0]); return 2; }

	if (!strcmp(argv[1], "--list")) {
		struct win w;
		unsigned long probe[] = { 0x1F000000UL, 0x1F200000UL, 0x1F600000UL,
					  0x1F800000UL, 0x14000000UL };
		for (i = 0; i < 5; i++)
			if (!find_window(probe[i] + 0x1000, &w))
				printf("off 0x%08lx len 0x%-6lx pid %d %-16s va 0x%lx\n",
			       w.off, w.len, w.pid, w.comm, w.va);
		return 0;
	}
	for (i = 1; i < argc && n < MAXPA; i++) pas[n++] = strtoul(argv[i], NULL, 16);

	for (i = 0; i < n; i++) {
		struct win w;
		unsigned long va;
		unsigned int v;
		pid_t pid;
		int st;

		if (find_window(pas[i], &w)) {
			printf("0x%08lx: no vendor mapping covers it\n", pas[i]);
			continue;
		}
		pid = w.pid;
		if (ptrace(PTRACE_ATTACH, pid, NULL, NULL)) {
			printf("0x%08lx: attach pid %d: %s\n", pas[i], pid, strerror(errno));
			continue;
		}
		waitpid(pid, &st, 0);
		va = w.va + (pas[i] - w.off);
		if (peek(pid, va, &v))
			printf("0x%08lx: peek at va 0x%lx (off 0x%lx len 0x%lx pid %d): %s\n",
			       pas[i], va, w.off, w.len, pid, strerror(errno));
		else
			printf("0x%08lx = 0x%08x   (pid %d %s, va 0x%lx)\n", pas[i], v,
			       pid, w.comm, va);
		ptrace(PTRACE_DETACH, pid, NULL, NULL);
	}
	printf("done\n");
	return 0;
}
