// libsaturation: LD_PRELOAD hook injecting an AMD CTM saturation matrix
// into every drmModeAtomicCommit() call performed by the host process
// (typically gnome-shell / Mutter), bypassing the Wayland EACCES wall.
//
// Author: ajirezk
//
// Build:
//   gcc -O2 -fPIC -shared libsaturation.c -o libsaturation.so \
//       -I/usr/include/libdrm -ldrm -lpthread -ldl
//
// Use: set LD_PRELOAD=/path/libsaturation.so in user environment.
// Tune: LIBSAT_VALUE=1.8 (default), LIBSAT_LOG=1 (verbose to stderr).

#define _GNU_SOURCE
#include <dlfcn.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <xf86drm.h>
#include <xf86drmMode.h>

#define MAX_FDS  16
#define MAX_CRTC 16

static double g_sat = -1.0;
static int    g_log = -1;

typedef int (*atomic_commit_fn)(int, drmModeAtomicReqPtr, uint32_t, void *);
static atomic_commit_fn real_atomic_commit = NULL;

struct fd_cache {
    int      fd;
    int      ready;
    int      n;
    uint32_t crtc_ids[MAX_CRTC];
    uint32_t ctm_prop_ids[MAX_CRTC];
    uint32_t blob_ids[MAX_CRTC];
};

static struct fd_cache g_fds[MAX_FDS];
static pthread_mutex_t g_lock = PTHREAD_MUTEX_INITIALIZER;

__attribute__((format(printf, 1, 2)))
static void dbg(const char *fmt, ...) {
    if (g_log <= 0) return;
    va_list ap; va_start(ap, fmt);
    fprintf(stderr, "[libsaturation] ");
    vfprintf(stderr, fmt, ap);
    fputc('\n', stderr);
    va_end(ap);
}

static double saturation(void) {
    if (g_sat < 0) {
        const char *e = getenv("LIBSAT_VALUE");
        g_sat = e ? atof(e) : 1.8;
        if (g_sat <= 0) g_sat = 1.0;
        const char *l = getenv("LIBSAT_LOG");
        g_log = (l && atoi(l) > 0) ? 1 : 0;
        dbg("init saturation=%.3f", g_sat);
    }
    return g_sat;
}

static int64_t to_s3132(double x) {
    int neg = x < 0;
    double a = neg ? -x : x;
    uint64_t mag = (uint64_t)(a * (1ULL << 32));
    if (neg) return (int64_t)((uint64_t)1ULL << 63 | mag);
    return (int64_t)mag;
}

static void build_matrix(double s, int64_t m[9]) {
    const double L = 0.299, M = 0.587, H = 0.114;
    double f[9] = {
        L + s*(1.0 - L), M - s*M,         H - s*H,
        L - s*L,         M + s*(1.0 - M), H - s*H,
        L - s*L,         M - s*M,         H + s*(1.0 - H),
    };
    for (int i = 0; i < 9; i++) m[i] = to_s3132(f[i]);
}

static struct fd_cache *cache_for(int fd) {
    for (int i = 0; i < MAX_FDS; i++)
        if (g_fds[i].ready && g_fds[i].fd == fd) return &g_fds[i];

    int slot = -1;
    for (int i = 0; i < MAX_FDS; i++)
        if (!g_fds[i].ready) { slot = i; break; }
    if (slot < 0) return NULL;

    drmModeRes *res = drmModeGetResources(fd);
    if (!res) { dbg("drmModeGetResources(fd=%d) failed", fd); return NULL; }

    int64_t mat[9];
    build_matrix(saturation(), mat);

    int valid = 0;
    int total = res->count_crtcs < MAX_CRTC ? res->count_crtcs : MAX_CRTC;
    for (int c = 0; c < total; c++) {
        uint32_t cid = res->crtcs[c];

        drmModeCrtc *crtc = drmModeGetCrtc(fd, cid);
        int active = (crtc && crtc->mode_valid && crtc->buffer_id != 0);
        if (crtc) drmModeFreeCrtc(crtc);
        if (!active) {
            dbg("crtc=%u inactive, skipping", cid);
            continue;
        }

        drmModeObjectProperties *props =
            drmModeObjectGetProperties(fd, cid, DRM_MODE_OBJECT_CRTC);
        if (!props) continue;
        uint32_t ctm_pid = 0;
        for (uint32_t p = 0; p < props->count_props; p++) {
            drmModePropertyRes *pr = drmModeGetProperty(fd, props->props[p]);
            if (pr) {
                if (strcmp(pr->name, "CTM") == 0) ctm_pid = pr->prop_id;
                drmModeFreeProperty(pr);
            }
        }
        drmModeFreeObjectProperties(props);
        if (!ctm_pid) continue;

        uint32_t blob = 0;
        if (drmModeCreatePropertyBlob(fd, mat, sizeof(mat), &blob) != 0) {
            dbg("CreatePropertyBlob crtc=%u failed", cid);
            continue;
        }
        g_fds[slot].crtc_ids[valid]    = cid;
        g_fds[slot].ctm_prop_ids[valid] = ctm_pid;
        g_fds[slot].blob_ids[valid]    = blob;
        valid++;
        dbg("crtc=%u ctm_prop=%u blob=%u ARMED (active)", cid, ctm_pid, blob);
    }
    drmModeFreeResources(res);

    g_fds[slot].fd = fd;
    g_fds[slot].n = valid;
    if (valid == 0) {
        dbg("fd=%d no active CRTCs yet, will retry", fd);
        return NULL;
    }
    g_fds[slot].ready = 1;
    dbg("fd=%d cached %d active CRTCs", fd, valid);
    return &g_fds[slot];
}

int drmModeAtomicCommit(int fd, drmModeAtomicReqPtr req,
                        uint32_t flags, void *user_data) {
    if (!real_atomic_commit)
        real_atomic_commit = dlsym(RTLD_NEXT, "drmModeAtomicCommit");

    pthread_mutex_lock(&g_lock);
    struct fd_cache *c = cache_for(fd);
    if (c) {
        for (int i = 0; i < c->n; i++) {
            drmModeAtomicAddProperty(req, c->crtc_ids[i],
                                     c->ctm_prop_ids[i], c->blob_ids[i]);
        }
    }
    pthread_mutex_unlock(&g_lock);

    return real_atomic_commit(fd, req, flags, user_data);
}
