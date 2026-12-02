// touchprobe: list MultitouchSupport devices and log contact frames.
// Build: clang -O2 touchprobe.c -o touchprobe -F/System/Library/PrivateFrameworks \
//          -framework MultitouchSupport -framework CoreFoundation
// Run:   ./touchprobe [seconds]
#include <CoreFoundation/CoreFoundation.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct { float x, y; } MTPoint;
typedef struct { MTPoint pos, vel; } MTVector;
typedef struct {
    int frame;
    double timestamp;
    int identifier, state, fingerID, handID;
    MTVector normalized;
    float size;
    int zero1;
    float angle, majorAxis, minorAxis;
    MTVector mm;
    int zero2[2];
    float density;
} MTTouch;

typedef void *MTDeviceRef;
typedef int (*MTContactCallback)(MTDeviceRef, MTTouch *, int, double, int);

extern CFArrayRef MTDeviceCreateList(void);
extern void MTRegisterContactFrameCallback(MTDeviceRef, MTContactCallback);
extern void MTDeviceStart(MTDeviceRef, int);
extern int MTDeviceGetFamilyID(MTDeviceRef, int *);
extern int MTDeviceGetDeviceID(MTDeviceRef, uint64_t *);
extern bool MTDeviceIsBuiltIn(MTDeviceRef);

static CFAbsoluteTime t0;
static int printed = 0;

static int callback(MTDeviceRef dev, MTTouch *t, int n, double ts, int frame) {
    int family = 0;
    MTDeviceGetFamilyID(dev, &family);
    // Throttle output: log every frame with contacts, but at most 1500 lines.
    if (printed++ > 1500) return 0;
    printf("%7.3f fam=%d frame=%d n=%d", CFAbsoluteTimeGetCurrent() - t0, family, frame, n);
    for (int i = 0; i < n; i++)
        printf(" | id=%d st=%d x=%.3f y=%.3f vx=%.2f vy=%.2f size=%.2f", t[i].identifier, t[i].state,
               t[i].normalized.pos.x, t[i].normalized.pos.y, t[i].normalized.vel.x,
               t[i].normalized.vel.y, t[i].size);
    printf("\n");
    return 0;
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    double seconds = argc > 1 ? atof(argv[1]) : 60;
    t0 = CFAbsoluteTimeGetCurrent();
    CFArrayRef list = MTDeviceCreateList();
    CFIndex count = list ? CFArrayGetCount(list) : 0;
    printf("devices: %ld\n", (long)count);
    for (CFIndex i = 0; i < count; i++) {
        MTDeviceRef dev = (MTDeviceRef)CFArrayGetValueAtIndex(list, i);
        int family = 0;
        uint64_t id = 0;
        MTDeviceGetFamilyID(dev, &family);
        MTDeviceGetDeviceID(dev, &id);
        printf("  [%ld] family=%d id=0x%llx builtIn=%d\n", (long)i, family, id, MTDeviceIsBuiltIn(dev));
        MTRegisterContactFrameCallback(dev, callback);
        MTDeviceStart(dev, 0);
    }
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, seconds, false);
    printf("done\n");
    return 0;
}
