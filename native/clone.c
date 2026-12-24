// Copy-on-write cloning for gush: clonefile(2) on macOS; elsewhere "not supported", so
// gush falls back to hard links or copies.
#include <errno.h>

#if defined(__APPLE__)
#include <sys/clonefile.h>

int gush_clonefile(const char *src, const char *dst, unsigned int flags) {
    return clonefile(src, dst, flags);
}
#else
int gush_clonefile(const char *src, const char *dst, unsigned int flags) {
    (void)src;
    (void)dst;
    (void)flags;
    errno = ENOTSUP;
    return -1;
}
#endif
