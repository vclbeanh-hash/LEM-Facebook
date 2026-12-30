// v2.0.51: the runtime half of @available().
//
// clang turns @available(iOS 16, *) into a call to __isOSVersionAtLeast (or
// __isPlatformVersionAtLeast on newer clang). That function lives in the
// compiler's own runtime library, not in iOS. The Makefile used to silence the
// missing symbol with "-U ___isOSVersionAtLeast", so the shipped dylib imported
// a function that exists nowhere: dyld can refuse the image, or the app aborts
// the first time a sheet is opened. Define both here, private to this dylib.
#include <stdint.h>
#include <stdlib.h>
#include <pthread.h>
#include <sys/sysctl.h>

static pthread_once_t gOnce = PTHREAD_ONCE_INIT;
static int32_t gMajor, gMinor, gPatch;

static void readVersion(void) {
    char text[32] = {0};
    size_t size = sizeof(text) - 1;
    if (sysctlbyname("kern.osproductversion", text, &size, NULL, 0) != 0) return;
    char *cursor = text;
    gMajor = (int32_t)strtol(cursor, &cursor, 10);
    if (*cursor == '.') gMinor = (int32_t)strtol(cursor + 1, &cursor, 10);
    if (*cursor == '.') gPatch = (int32_t)strtol(cursor + 1, &cursor, 10);
}

__attribute__((visibility("hidden")))
int32_t __isOSVersionAtLeast(int32_t major, int32_t minor, int32_t patch) {
    pthread_once(&gOnce, readVersion);
    if (gMajor != major) return gMajor > major;
    if (gMinor != minor) return gMinor > minor;
    return gPatch >= patch;
}

__attribute__((visibility("hidden")))
int32_t __isPlatformVersionAtLeast(uint32_t platform, uint32_t major,
                                   uint32_t minor, uint32_t patch) {
    (void)platform;
    return __isOSVersionAtLeast((int32_t)major, (int32_t)minor, (int32_t)patch);
}
