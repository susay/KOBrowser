/* touchfix: lets KOBrowser use the Paperwhite 3's touchscreen (cyttsp4_mt).
 * Preloaded through run.sh. BSD-3-Clause, see LICENSE. The panel and Linux 3.0 lack:
 *  - INPUT_PROP_DIRECT (PROP=0): Chromium doesn't take it for a touchscreen
 *  - EVIOCGMTSLOTS (newer kernels only): answered with "no finger down"
 *  - EVIOCSCLOCKID (newer kernels only): event times are rewritten here */
typedef unsigned int u32; typedef int s32; typedef unsigned char u8;
extern int *__errno_location(void);
extern int clock_gettime(int, void *); extern int dprintf(int, const char *, ...);
#define NR(r) ((r) & 0xff)
#define TYPE(r) (((r) >> 8) & 0xff)
#define SIZE(r) (((r) >> 16) & 0x3fff)
#define RD(n, s) (0x80000000u | ((u32)(s) << 16) | ('E' << 8) | (n))
struct ev { s32 sec, usec; unsigned short type, code; s32 value; };
static u8 stamp[1024];                 /* fds whose event times we rewrite */
/* Raw system calls, no dlsym(): it allocates memory, and Chromium's allocator
 * itself calls read() while starting (/dev/urandom, as 3.0 has no getrandom). */
static long sys3(long nr, long a, long b, long c) {
  register long r7 __asm__("r7") = nr; register long r0 __asm__("r0") = a;
  register long r1 __asm__("r1") = b; register long r2 __asm__("r2") = c;
  __asm__ volatile("svc 0" : "+r"(r0) : "r"(r7), "r"(r1), "r"(r2) : "memory", "cc");
  if ((unsigned long)r0 > -4096UL) { *__errno_location() = -r0; return -1; }
  return r0;
}
extern int touchfix_test_ioctl(int, unsigned long, void *) __attribute__((weak)); /* tests only */
static int n_ioctl(int fd, unsigned long rq, void *arg) {
  if (touchfix_test_ioctl) return touchfix_test_ioctl(fd, rq, arg);
  return sys3(54, fd, rq, (long)arg);
}
static int bit(const u8 *b, int i) { return b[i >> 3] >> (i & 7) & 1; }

static int is_touch(int fd) {
  u8 a[8] = {0}, k[96] = {0};
  if (n_ioctl(fd, RD(0x20 + 3, sizeof a), a) < 0 || n_ioctl(fd, RD(0x20 + 1, sizeof k), k) < 0) return 0;
  return bit(a, 0x35) && bit(a, 0x36) && bit(k, 0x14a);  /* MT x, MT y, BTN_TOUCH */
}
__attribute__((visibility("default"))) int ioctl(int fd, unsigned long rq, void *arg) {
  int r = n_ioctl(fd, rq, arg);
  if (TYPE(rq) != 'E' || !arg) return r;
  int e = *__errno_location();
  if (NR(rq) == 0x09 && (rq >> 30) == 2 && SIZE(rq) && is_touch(fd)) {          /* EVIOCGPROP */
    if (r < 0) { for (u32 i = 0; i < SIZE(rq); i++) ((volatile u8 *)arg)[i] = 0; r = SIZE(rq); }
    if (!(((u8 *)arg)[0] & 2)) { ((u8 *)arg)[0] |= 2;
      s32 x[6] = {0}, y[6] = {0}; n_ioctl(fd, RD(0x40 + 0x35, 24), x); n_ioctl(fd, RD(0x40 + 0x36, 24), y);
      dprintf(2, "touchfix: fd %d is a touchscreen, x %d..%d y %d..%d\n", fd, x[1], x[2], y[1], y[2]); }
    return r;
  }
  if (NR(rq) == 0x0a && r < 0) {                                                /* EVIOCGMTSLOTS */
    s32 *v = arg; s32 fill = v[0] == 0x39 ? -1 : 0;
    for (u32 i = 1; i < SIZE(rq) / 4; i++) ((volatile s32 *)v)[i] = fill;
    return 0;
  }
  if (NR(rq) == 0xa0 && r < 0 && (rq >> 30) == 1 && fd >= 0 && fd < 1024) {     /* EVIOCSCLOCKID */
    stamp[fd] = 1; dprintf(2, "touchfix: fd %d, setting event times\n", fd); return 0;
  }
  *__errno_location() = e; return r;
}
/* Tells run.sh about touches and the power button through small files. */
static void mark(const char *path) {
  int f = sys3(5, (long)path, 01 | 0100 | 01000, 0644);
  if (f >= 0) sys3(6, f, 0, 0);
}
static s32 last_mark;
__attribute__((visibility("default"))) s32 read(int fd, void *buf, u32 n) {
  s32 r = sys3(3, fd, (long)buf, n);
  if (r > 0 && fd >= 0 && fd < 1024 && stamp[fd] && r % sizeof(struct ev) == 0) {
    s32 now[2]; clock_gettime(1, now); struct ev *p = buf;
    for (u32 i = 0; i < r / sizeof *p; i++) { p[i].sec = now[0]; p[i].usec = (u32)now[1] / 1000u;
      if (p[i].type == 1 && p[i].code == 116 && p[i].value == 1) mark("/var/tmp/kobrowser.power");
      if (p[i].type == 3 && now[0] - last_mark > 5) { last_mark = now[0]; mark("/var/tmp/kobrowser.touch"); } }
  }
  return r;
}
__attribute__((visibility("default"))) int close(int fd) {
  if (fd >= 0 && fd < 1024) stamp[fd] = 0;
  return sys3(6, fd, 0, 0);
}
