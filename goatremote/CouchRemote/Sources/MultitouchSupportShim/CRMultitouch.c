#include "MultitouchSupport.h"
#include <stdio.h>
#include <string.h>

static MTDeviceRef gDevice = NULL;
static CRTouchFrameCallback gCallback = NULL;
static void *gCtx = NULL;
static int gRunning = 0;

static void frameCallback(MTDeviceRef device,
                          MTTouch touches[],
                          size_t numTouches,
                          double timestamp,
                          size_t frame,
                          void *refcon) {
    (void)device;
    (void)timestamp;
    (void)frame;
    (void)refcon;
    if (!gCallback) return;
    CRTouch out[16];
    int n = (int)numTouches;
    if (n > 16) n = 16;
    for (int i = 0; i < n; i++) {
        out[i].x = touches[i].normalizedVector.position.x;
        out[i].y = touches[i].normalizedVector.position.y;
        out[i].size = touches[i].zTotal;
        out[i].state = (int)touches[i].state;
    }
    gCallback(out, n, timestamp, gCtx);
}

static void crlog(const char *msg) {
    FILE *f = fopen("/tmp/couchremote.log", "a");
    if (!f) return;
    fprintf(f, "%s\n", msg);
    fclose(f);
}

int CRMultitouchStart(CRTouchFrameCallback callback, void *ctx) {
    CRMultitouchStop();
    gCallback = callback;
    gCtx = ctx;
    CFArrayRef list = MTDeviceCreateList();
    if (!list) {
        crlog("trackpad: MTDeviceCreateList nil");
        return 0;
    }
    CFIndex count = CFArrayGetCount(list);
    char buf[160];
    snprintf(buf, sizeof(buf), "trackpad: %ld MT device(s)", (long)count);
    crlog(buf);
    MTDeviceRef chosen = NULL;
    for (CFIndex i = 0; i < count; i++) {
        MTDeviceRef dev = (MTDeviceRef)CFArrayGetValueAtIndex(list, i);
        int builtin = 0;
        int family = -1;
        if (MTDeviceIsBuiltIn) {
            builtin = MTDeviceIsBuiltIn(dev) ? 1 : 0;
        }
        if (MTDeviceGetFamilyID) {
            MTDeviceGetFamilyID(dev, &family);
        }
        snprintf(buf, sizeof(buf), "trackpad: device %ld builtin=%d family=%d", (long)i, builtin, family);
        crlog(buf);
        if (!builtin && !chosen) {
            chosen = dev;
        }
    }
    if (!chosen && count > 0) {
        /* BLE Siri Remote sometimes reports as built-in. Prefer last device. */
        chosen = (MTDeviceRef)CFArrayGetValueAtIndex(list, count - 1);
        crlog("trackpad: falling back to last MT device");
    }
    if (chosen) CFRetain(chosen);
    CFRelease(list);
    if (!chosen) return 0;
    gDevice = chosen;
    MTRegisterContactFrameCallbackWithRefcon(gDevice, frameCallback, ctx);
    MTDeviceStart(gDevice, 0);
    gRunning = 1;
    crlog("trackpad: started");
    return 1;
}

void CRMultitouchStop(void) {
    if (gDevice && gRunning) {
        MTUnregisterContactFrameCallback(gDevice, frameCallback);
        MTDeviceStop(gDevice);
    }
    if (gDevice) CFRelease(gDevice);
    gDevice = NULL;
    gCallback = NULL;
    gCtx = NULL;
    gRunning = 0;
}
