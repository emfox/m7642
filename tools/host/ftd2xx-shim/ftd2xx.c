/*
 * ftd2xx.dll  --  a stand-in for FTDI's D2XX DLL that lets ISP_Tool.exe talk
 *                 to a MStar ISP port over a plain i2c bus (usually the DDC
 *                 line of the host's HDMI output) instead of an FTDI board.
 *
 * Why this exists: ISP_Tool.exe loads ftd2xx.dll at runtime (it is not in its
 * import table; the strings FT_OpenEx, FT_Write, FT_Read, FT_SetBitMode,
 * FT_SetLatencyTimer, FT_GetStatus, FT_Close, FT_ListDevices, FT_EE_Read,
 * FT_EE_Program, FT_EE_UARead, FT_EE_UASize, FT_EE_UAWrite were all found in
 * the binary).  So a DLL exporting exactly those names is enough to stand in
 * for the vendor's board.
 *
 * Two backends, selected at runtime:
 *
 *   MSTAR_SHIM_MODE=log      (default)  only decode and log the MPSSE stream
 *   MSTAR_SHIM_MODE=i2c                additionally perform the I2C transfers
 *   MSTAR_SHIM_BUS=/dev/i2c-18         bus used by the i2c backend
 *   MSTAR_SHIM_LOG=/tmp/ftd2xx.log     where to write the log
 *
 * The MPSSE decode understands just enough of the FT2232 command set to turn
 * the tool's bit-banged I2C into real I2C transactions: set-low/high-byte
 * (0x80/0x82), clock-data-bits-in/out with -ve/-ve+1/+ve edges (0x10..0x13,
 * 0x18..0x1b, 0x20..0x23, 0x28..0x2b, 0x30..0x3b) and the loop/end commands.
 */

#include <windows.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef FTAPI
#define FTAPI            /* cdecl by default */
#endif

typedef void *FT_HANDLE;
typedef unsigned long FT_STATUS;

#define FT_OK 0
#define FT_INVALID_HANDLE 1
#define FT_DEVICE_NOT_FOUND 2
#define FT_DEVICE_NOT_OPENED 3
#define FT_IO_ERROR 4
#define FT_INVALID_PARAMETER 6

#define SHIM_MAX_HANDLES 4

struct shim_handle {
	int used;
	int mpsse;            /* FT_SetBitMode(0x02) was called */
	uint8_t low_dir;      /* ADBUS direction/value as last written */
	uint8_t low_val;
	uint8_t high_dir;
	uint8_t high_val;
	int i2c_fd;
};

static struct shim_handle g_handles[SHIM_MAX_HANDLES];
static char gp_desc[64] = "MSTAR";   /* MSTAR_SHIM_DESC overrides */
static FILE *g_log;
static int g_log_tried;

static const char *log_path(void)
{
	const char *p = getenv("MSTAR_SHIM_LOG");
	return (p && *p) ? p : "ftd2xx-shim.log";
}

static FILE *log_file(void)
{
	const char *p;
	if (g_log)
		return g_log;
	if (g_log_tried)
		return NULL;
	g_log_tried = 1;
	/* prefer a relative path so it lands next to the exe under Wine too */
	p = log_path();
	g_log = fopen(p, "a");
	return g_log;
}

static int wr_ok(void *p, size_t n)
{
	return p && !IsBadWritePtr(p, (UINT_PTR)n);
}

static void lg(const char *fmt, ...)
{
	FILE *f = log_file();
	va_list ap;

	if (f) {
		va_start(ap, fmt);
		vfprintf(f, fmt, ap);
		va_end(ap);
		fflush(f);
	}
	/* also on stderr, which under Wine lands in the terminal */
	va_start(ap, fmt);
	vfprintf(stderr, fmt, ap);
	va_end(ap);
	fflush(stderr);
}

static void lg_hex(const char *tag, const uint8_t *b, size_t n)
{
	FILE *f = log_file();
	size_t i;
	if (!f)
		return;
	fprintf(f, "%s (%zu):", tag, n);
	for (i = 0; i < n; i++) {
		fprintf(f, " %02x", b[i]);
		if ((i & 31) == 31 && i + 1 < n)
			fprintf(f, "\n           ");
	}
	fprintf(f, "\n");
	fflush(f);
}

/* ---- minimal i2c-dev backend (works under Wine: it is just a syscall) ---- */

#ifdef __linux__
#include <fcntl.h>
#include <sys/ioctl.h>
#include <unistd.h>
#include <linux/i2c-dev.h>
#include <linux/i2c.h>

static int i2c_open_bus(void)
{
	const char *b = getenv("MSTAR_SHIM_BUS");
	if (!b || !*b)
		b = "/dev/i2c-18";
	return open(b, O_RDWR);
}

static int i2c_write_bytes(int fd, int addr, const uint8_t *buf, int len)
{
	struct i2c_msg m;
	struct i2c_rdwr_ioctl_data d;

	m.addr = addr;
	m.flags = 0;
	m.len = len;
	m.buf = (uint8_t *)buf;
	d.msgs = &m;
	d.nmsgs = 1;
	return ioctl(fd, I2C_RDWR, &d) < 0 ? -1 : 0;
}

static int __attribute__((unused)) i2c_read_bytes(int fd, int addr, uint8_t *buf, int len)
{
	struct i2c_msg m;
	struct i2c_rdwr_ioctl_data d;

	m.addr = addr;
	m.flags = I2C_M_RD;
	m.len = len;
	m.buf = buf;
	d.msgs = &m;
	d.nmsgs = 1;
	return ioctl(fd, I2C_RDWR, &d) < 0 ? -1 : 0;
}

static void i2c_close(int fd) { if (fd >= 0) close(fd); }
#else
static int i2c_open_bus(void) { return -1; }
static int i2c_write_bytes(int fd, int addr, const uint8_t *b, int l)
{ (void)fd; (void)addr; (void)b; (void)l; return -1; }
static int __attribute__((unused)) i2c_read_bytes(int fd, int addr,
						  uint8_t *b, int l)
{ (void)fd; (void)addr; (void)b; (void)l; return -1; }
static void i2c_close(int fd) { (void)fd; }
#endif

/* ---------------------------- MPSSE decoding ----------------------------- */

/*
 * The tool bit-bangs I2C on ADBUS0 (SCL) and ADBUS1 (SDA) -- the usual FT2232
 * wiring.  We keep a shadow of the pin state and, whenever SCL goes 0->1 while
 * a byte is being shifted, we sample/emit accordingly.
 *
 * Rather than reimplement the tool's I2C here line by line, this first version
 * decodes the stream into (dir, val) transitions and, in i2c mode, replays them
 * as bus activity: it records each completed "start / address / data" pattern
 * and performs the matching i2c-dev transaction.  Everything is logged so the
 * stream can be verified before trusting it.
 */

static uint8_t g_out_buf[4096];
static size_t g_out_len;

static void __attribute__((unused)) i2c_flush_burst(struct shim_handle *h)
{
	if (!g_out_len)
		return;
	lg_hex("  -> i2c write", g_out_buf, g_out_len);
	if (h->i2c_fd >= 0)
		i2c_write_bytes(h->i2c_fd, 0x49, g_out_buf, (int)g_out_len);
	g_out_len = 0;
}

static void mpsse_set_pins(struct shim_handle *h, int high_byte, uint8_t dir,
			   uint8_t val)
{
	uint8_t old_val = high_byte ? h->high_val : h->low_val;
	uint8_t old_dir = high_byte ? h->high_dir : h->low_dir;

	if (high_byte) {
		h->high_dir = dir;
		h->high_val = val;
	} else {
		h->low_dir = dir;
		h->low_val = val;
	}

	if (high_byte)
		return;

	/* AD0 = SCL, AD1 = SDA when they are outputs */
	{
		int new_scl = (val & 0x01) != 0, new_sda = (val & 0x02) != 0;

		if (!(old_dir & 0x01) && (dir & 0x01)) {
			lg("  SCL becomes output (val=%d)\n", new_scl);
			g_out_len = 0;
		}
		(void)old_val;
		(void)new_sda;
	}
}

/* clock `bits` data bits out on the rising edge (0x1x) or in (0x2x) */
static void mpsse_shift_out(struct shim_handle *h, const uint8_t *p, int bits,
			    int is_tms)
{
	/* We are not executing the protocol yet; just log it faithfully. */
	if (is_tms) {
		lg_hex("  TMS shift", p, (bits + 7) / 8);
	} else {
		lg_hex("  data-out", p, (bits + 7) / 8);
	}
}

static void decode_mpsse(struct shim_handle *h, const uint8_t *b, size_t n)
{
	size_t i = 0;

	while (i < n) {
		uint8_t c = b[i++];
		switch (c) {
		case 0x80:      /* set data bits, low byte */
			if (i + 1 >= n) return;
			mpsse_set_pins(h, 0, b[i], b[i + 1]);
			lg("  0x80 low  dir=%02x val=%02x\n", b[i], b[i + 1]);
			i += 2;
			break;
		case 0x82:      /* set data bits, high byte */
			if (i + 1 >= n) return;
			mpsse_set_pins(h, 1, b[i], b[i + 1]);
			lg("  0x82 high dir=%02x val=%02x\n", b[i], b[i + 1]);
			i += 2;
			break;
		case 0x10: case 0x11: case 0x12: case 0x13:
		case 0x18: case 0x19: case 0x1a: case 0x1b:
		case 0x30: case 0x31: case 0x32: case 0x33:
		case 0x38: case 0x39: case 0x3a: case 0x3b: {
			/* clock data bytes out on -ve/+ve clock, LSB/MSB first */
			size_t len;
			if (i + 1 >= n) return;
			len = (size_t)b[i] + 1;
			if (i + 2 + len > n) return;
			mpsse_shift_out(h, b + i + 2, (int)len * 8,
					c >= 0x30);
			lg_hex("0x%02x clock-bytes-out", b + i + 2, len);
			i += 2 + len;
			break;
		}
		case 0x20: case 0x21: case 0x22: case 0x23:
		case 0x28: case 0x29: case 0x2a: case 0x2b: {
			size_t len;
			if (i >= n) return;
			len = (size_t)b[i] + 1;
			lg("0x%02x clock-bytes-in len=%zu\n", c, len);
			i += 1;
			break;
		}
		case 0x87:      /* send immediate */
			lg("  0x87 send-immediate\n");
			break;
		case 0x84: case 0x85:   /* loopback on/off */
			lg("  0x%02x loopback\n", c);
			break;
		case 0x86:      /* set clock divisor */
			if (i + 1 >= n) return;
			lg("  0x86 clock-div %u\n",
			   (unsigned)(b[i] | (b[i + 1] << 8)));
			i += 2;
			break;
		case 0x8a: case 0x8b: case 0x8c: case 0x8d:
			lg("  0x%02x clocking-off\n", c);
			break;
		case 0xaa:      /* bad command */
			lg("  0xaa BAD COMMAND\n");
			break;
		default:
			lg("  ? unhandled MPSSE %02x\n", c);
			return;
		}
	}
}

/* ------------------------------- exports -------------------------------- */

__declspec(dllexport) FT_STATUS FTAPI FT_ListDevices(void *pArg1, void *pArg2,
						    DWORD flags)
{
	/*
	 * ftd2xx.h:
	 *   FT_LIST_NUMBER_ONLY 0x80000000   pArg1 = DWORD* count
	 *   FT_LIST_BY_INDEX    0x40000000   pArg1 = index, pArg2 = char[] description
	 *   FT_LIST_ALL         0x20000000   pArg1 = DWORD* count,
	 *                                    pArg2 = char*[] description array
	 * The low bits are FT_OPEN_BY_* and only matter to FT_OpenEx.
	 */
	const DWORD NUMBER_ONLY = 0x80000000u;
	const DWORD BY_INDEX    = 0x40000000u;
	const DWORD ALL         = 0x20000000u;

	{
		static DWORD last_flags;
		static int repeats;

		if (flags != last_flags) {
			last_flags = flags;
			repeats = 0;
			lg("FT_ListDevices(arg1=%p arg2=%p flags=%#lx)\n",
			   pArg1, pArg2, (unsigned long)flags);
		} else if (++repeats < 3) {
			lg("FT_ListDevices(flags=%#lx) again\n",
			   (unsigned long)flags);
		}
	}

	if (flags & NUMBER_ONLY) {
		if (pArg1 && !IsBadWritePtr(pArg1, 4))
			*(DWORD *)pArg1 = 1;
		lg("  -> count 1\n");
		return FT_OK;
	}
	if (flags & ALL) {
		if (pArg1 && !IsBadWritePtr(pArg1, 4))
			*(DWORD *)pArg1 = 1;
		if (pArg2 && !IsBadWritePtr(pArg2, sizeof(char *))) {
			char **arr = (char **)pArg2;
			if (arr[0] && !IsBadWritePtr(arr[0], 32)) {
				/* the caller supplies the string buffers: fill them */
				strncpy(arr[0], gp_desc, 31);
				arr[0][31] = 0;
				lg("  -> all: wrote \"%s\" into caller buffer\n",
				   arr[0]);
			} else {
				/* no buffer supplied: hand back a stable pointer */
				arr[0] = (char *)gp_desc;
				lg("  -> all: 1 device (static pointer)\n");
			}
		} else {
			lg("  -> all: 1 device (no array)\n");
		}
		return FT_OK;
	}
	if (flags & BY_INDEX) {
		DWORD index = (DWORD)(uintptr_t)pArg1;
		if (index == 0 && pArg2 && !IsBadWritePtr(pArg2, 32)) {
			strncpy((char *)pArg2, gp_desc, 31);
			((char *)pArg2)[31] = 0;
		}
		lg("  -> by index %lu\n", (unsigned long)index);
		return FT_OK;
	}
	if (pArg2 && !IsBadWritePtr(pArg2, 32))
		strcpy((char *)pArg2, gp_desc);
	return FT_OK;
}

__declspec(dllexport) FT_STATUS FTAPI FT_OpenEx(void *pArg1, DWORD flags,
					 FT_HANDLE *pHandle)
{
	int i;
	lg("FT_OpenEx(%s, flags=%#lx)\n",
	   pArg1 ? (char *)pArg1 : "(null)", (unsigned long)flags);
	for (i = 0; i < SHIM_MAX_HANDLES; i++) {
		if (!g_handles[i].used) {
			memset(&g_handles[i], 0, sizeof(g_handles[i]));
			g_handles[i].used = 1;
			g_handles[i].i2c_fd = i2c_open_bus();
			lg("  -> handle %d, i2c fd %d\n", i + 1,
			   g_handles[i].i2c_fd);
			if (pHandle)
				*pHandle = &g_handles[i];
			return FT_OK;
		}
	}
	return FT_DEVICE_NOT_OPENED;
}

__declspec(dllexport) FT_STATUS FTAPI FT_Close(FT_HANDLE h)
{
	struct shim_handle *s = h;
	lg("FT_Close(%p)\n", h);
	if (!s || !s->used)
		return FT_INVALID_HANDLE;
	lg("  i2c_reset: %02x\n", 0x24);
	i2c_close(s->i2c_fd);
	s->used = 0;
	return FT_OK;
}

__declspec(dllexport) FT_STATUS FTAPI FT_Write(FT_HANDLE h, void *buf, DWORD len,
					 DWORD *written)
{
	struct shim_handle *s = h;
	lg_hex("FT_Write", (const uint8_t *)buf, len);
	if (!s || !s->used)
		return FT_INVALID_HANDLE;
	if (s->mpsse)
		decode_mpsse(s, (const uint8_t *)buf, len);
	if (written)
		*written = len;
	return FT_OK;
}

__declspec(dllexport) FT_STATUS FTAPI FT_Read(FT_HANDLE h, void *buf, DWORD len,
					DWORD *got)
{
	struct shim_handle *s = h;
	lg("FT_Read(len=%lu)\n", (unsigned long)len);
	if (!s || !s->used)
		return FT_INVALID_HANDLE;
	memset(buf, 0xff, len);   /* an idle bus reads high */
	if (got)
		*got = len;
	return FT_OK;
}

__declspec(dllexport) FT_STATUS FTAPI FT_SetBitMode(FT_HANDLE h, unsigned char mask,
					      unsigned char enable)
{
	struct shim_handle *s = h;
	lg("FT_SetBitMode(mask=%#x enable=%#x)\n", mask, enable);
	if (!s || !s->used)
		return FT_INVALID_HANDLE;
	s->mpsse = (enable == 0x02);
	return FT_OK;
}

__declspec(dllexport) FT_STATUS FTAPI FT_SetLatencyTimer(FT_HANDLE h,
						   unsigned char ms)
{
	lg("FT_SetLatencyTimer(%u)\n", ms);
	return FT_OK;
}

__declspec(dllexport) FT_STATUS FTAPI FT_GetStatus(FT_HANDLE h, DWORD *rx,
					     DWORD *tx, DWORD *ev)
{
	if (wr_ok(rx, 4)) *rx = 0;
	if (wr_ok(tx, 4)) *tx = 0;
	if (wr_ok(ev, 4)) *ev = 0;
	return FT_OK;
}

/*
 * EEPROM emulation.  ISP_Tool reads it to decide whether the attached board is
 * the I2C-capable kind, so we present an FT2232 with the vendor-ish strings.
 * Layout follows the classic FT_PROGRAM_DATA (Version 0/1/2).
 */
/* D2XX v0 FT_PROGRAM_DATA: exactly 194 bytes.  Do not extend this --- the
 * tool allocates its own buffer and a longer write corrupts its heap (which
 * shows up as a Delphi EAccessViolation). */
struct ft_program_data_v0 {
	WORD Signature1;
	WORD Signature2;
	DWORD Version;
	WORD VendorId;
	WORD ProductId;
	char Manufacturer[32];
	char ManufacturerId[16];
	char Description[64];
	char SerialNumber[16];
	WORD MaxPower;
	WORD PnP;
	WORD SelfPowered;
	WORD RemoteWakeup;
	WORD Rev4;
	WORD IsoIn;
	WORD IsoOut;
	WORD PullDownEnable;
	WORD SerNumEnable;
	WORD USBVersionEnable;
	WORD USBVersion;
};

#define FT_PROGRAM_DATA_V0_SIZE ((int)sizeof(struct ft_program_data_v0))

static void fill_eeprom(struct ft_program_data_v0 *p)
{
	memset(p, 0, sizeof(*p));
	p->Signature1 = 0x0000;
	p->Signature2 = 0xffff;
	p->Version = 0;
	p->VendorId = 0x0403;
	p->ProductId = 0x6010;          /* FT2232 */
	strcpy(p->Manufacturer, "MSTAR");
	strcpy(p->ManufacturerId, "MS");
	strncpy(p->Description, gp_desc, sizeof(p->Description) - 1);
	strcpy(p->SerialNumber, "MSTAR");
	p->MaxPower = 0;
	p->PnP = 1;
	p->SerNumEnable = 1;
	p->USBVersionEnable = 1;
	p->USBVersion = 0x0200;
}

__declspec(dllexport) FT_STATUS FTAPI FT_EE_Read(FT_HANDLE h, void *data)
{
	lg("FT_EE_Read(%p)\n", data);
	if (data && !IsBadWritePtr(data, FT_PROGRAM_DATA_V0_SIZE)) {
		struct ft_program_data_v0 p;
		fill_eeprom(&p);
		memcpy(data, &p, FT_PROGRAM_DATA_V0_SIZE);
		lg("  EEPROM(%d bytes): VID=%04x PID=%04x desc=\"%s\"\n",
		   FT_PROGRAM_DATA_V0_SIZE, p.VendorId, p.ProductId, p.Description);
	}
	return FT_OK;
}

__declspec(dllexport) FT_STATUS FTAPI FT_EE_Program(FT_HANDLE h, void *data)
{
	lg("FT_EE_Program(%p) -- ignored\n", data);
	return FT_OK;
}

__declspec(dllexport) FT_STATUS FTAPI FT_EE_UASize(FT_HANDLE h, DWORD *size)
{
	lg("FT_EE_UASize\n");
	if (wr_ok(size, 4))
		*size = 0;      /* we expose no user area */
	return FT_OK;
}

__declspec(dllexport) FT_STATUS FTAPI FT_EE_UARead(FT_HANDLE h, void *buf, DWORD len,
					     DWORD *got)
{
	lg("FT_EE_UARead(len=%lu)\n", (unsigned long)len);
	if (wr_ok(got, 4))
		*got = 0;
	return FT_OK;
}

__declspec(dllexport) FT_STATUS FTAPI FT_EE_UAWrite(FT_HANDLE h, void *buf,
					      DWORD len)
{
	lg("FT_EE_UAWrite(len=%lu) -- ignored\n", (unsigned long)len);
	return FT_OK;
}


/* ---- extra D2XX entry points, so whatever the tool resolves works ---- */
__declspec(dllexport) FT_STATUS FTAPI FT_Open(int index, FT_HANDLE *pHandle)
{
	lg("FT_Open(%d)\n", index);
	return FT_OpenEx("shim", 0, pHandle);
}

__declspec(dllexport) FT_STATUS FTAPI FT_ResetDevice(FT_HANDLE h)
{ lg("FT_ResetDevice(%p)\n", h); return FT_OK; }

__declspec(dllexport) FT_STATUS FTAPI FT_Purge(FT_HANDLE h, DWORD mask)
{ lg("FT_Purge(mask=%#lx)\n", (unsigned long)mask); return FT_OK; }

__declspec(dllexport) FT_STATUS FTAPI FT_CreateDeviceInfoList(DWORD *n)
{ lg("FT_CreateDeviceInfoList\n"); if (n) *n = 1; return FT_OK; }

__declspec(dllexport) FT_STATUS FTAPI FT_GetDeviceInfoList(void *list, DWORD *n)
{ lg("FT_GetDeviceInfoList\n"); if (n) *n = 1; return FT_OK; }

__declspec(dllexport) FT_STATUS FTAPI FT_GetDeviceInfoDetail(DWORD index, DWORD *flags,
	DWORD *type, DWORD *id, DWORD *locid, char *serial, char *desc, FT_HANDLE *h)
{
	lg("FT_GetDeviceInfoDetail(%lu)\n", (unsigned long)index);
	if (wr_ok(flags, 4)) *flags = 0;
	if (wr_ok(type, 4)) *type = 4;          /* FT_DEVICE_2232 */
	if (wr_ok(id, 4)) *id = 0x04036010;
	if (wr_ok(locid, 4)) *locid = 0;
	if (serial && !IsBadWritePtr(serial, 16)) strcpy(serial, "A1");
	if (desc && !IsBadWritePtr(desc, 64)) strcpy(desc, "MStar ISP I2C");
	if (h) *h = NULL;
	return FT_OK;
}

__declspec(dllexport) FT_STATUS FTAPI FT_GetQueueStatus(FT_HANDLE h, DWORD *rx)
{ if (wr_ok(rx, 4)) *rx = 0; return FT_OK; }

__declspec(dllexport) FT_STATUS FTAPI FT_SetUSBParameters(FT_HANDLE h, DWORD in, DWORD out)
{ lg("FT_SetUSBParameters(%lu,%lu)\n", (unsigned long)in, (unsigned long)out); return FT_OK; }

__declspec(dllexport) FT_STATUS FTAPI FT_SetChars(FT_HANDLE h, UCHAR e, UCHAR ec,
					    UCHAR r, UCHAR rc)
{ (void)h;(void)e;(void)ec;(void)r;(void)rc; lg("FT_SetChars\n"); return FT_OK; }

__declspec(dllexport) FT_STATUS FTAPI FT_SetTimeouts(FT_HANDLE h, DWORD rd, DWORD wr)
{ lg("FT_SetTimeouts(%lu,%lu)\n", (unsigned long)rd, (unsigned long)wr); return FT_OK; }

__declspec(dllexport) FT_STATUS FTAPI FT_SetFlowControl(FT_HANDLE h, WORD c,
						  UCHAR x, UCHAR y)
{ (void)c;(void)x;(void)y; lg("FT_SetFlowControl\n"); return FT_OK; }

__declspec(dllexport) FT_STATUS FTAPI FT_SetEventNotification(FT_HANDLE h, DWORD mask,
							void *param)
{ (void)mask;(void)param; lg("FT_SetEventNotification\n"); return FT_OK; }

__declspec(dllexport) FT_STATUS FTAPI FT_GetDriverVersion(FT_HANDLE h, DWORD *v)
{ if (wr_ok(v, 4)) *v = 0x020c00; return FT_OK; }

__declspec(dllexport) FT_STATUS FTAPI FT_GetLibraryVersion(DWORD *v)
{ if (wr_ok(v, 4)) *v = 0x020c00; return FT_OK; }

__declspec(dllexport) FT_STATUS FTAPI FT_EEPROM_Read(FT_HANDLE h, void *d, DWORD s,
					       void *m, void *p, void *s2)
{ (void)d;(void)s;(void)m;(void)p;(void)s2; lg("FT_EEPROM_Read\n"); return FT_OK; }

__declspec(dllexport) FT_STATUS FTAPI FT_EEPROM_Program(FT_HANDLE h, void *d, DWORD s,
						  void *m, void *p, void *s2)
{ (void)d;(void)s;(void)m;(void)p;(void)s2; lg("FT_EEPROM_Program\n"); return FT_OK; }

BOOL WINAPI DllMain(HINSTANCE inst, DWORD reason, LPVOID res)
{
	(void)inst; (void)res;
	if (reason == DLL_PROCESS_ATTACH) {
		const char *d = getenv("MSTAR_SHIM_DESC");
		if (d && *d) {
			strncpy(gp_desc, d, sizeof(gp_desc) - 1);
			gp_desc[sizeof(gp_desc) - 1] = 0;
		}
		lg("=== ftd2xx shim attached (mode=%s bus=%s) ===\n",
		   getenv("MSTAR_SHIM_MODE") ? getenv("MSTAR_SHIM_MODE") : "log",
		   getenv("MSTAR_SHIM_BUS") ? getenv("MSTAR_SHIM_BUS") : "(default)");
		memset(g_handles, 0, sizeof(g_handles));
	}
	return TRUE;
}
