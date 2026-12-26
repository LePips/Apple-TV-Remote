#import "SimulatorInput.h"
#import <dlfcn.h>
#import <stdatomic.h>

// macOS delivers NSTouch to the view under the pointer. The nonexclusive
// MultitouchSupport contact stream also works outside the remote's bounds.
// Its private frame layout is documented by OpenMultitouchSupport.
typedef struct {
    int32_t frame;
    double time;
    int32_t identifier, state, finger, hand;
    float x, y;
    uint8_t unused[56];
} PadContact;
_Static_assert(sizeof(PadContact) == 96 && offsetof(PadContact, x) == 32, "Unexpected touch layout");

typedef void (*FrameCallback)(void *, const PadContact *, int32_t, double, int32_t);
static struct {
    void *(*create)(void);
    bool (*available)(void);
    void (*observe)(void *, FrameCallback);
    void (*remove)(void *, FrameCallback);
    int32_t (*start)(void *, int);
    int32_t (*stop)(void *);
    void (*release)(void *);
} mt;

static BOOL loadTrackpad(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *lib = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport",
                           RTLD_LOCAL | RTLD_NOW);
        if (!lib) return;
        mt.create = dlsym(lib, "MTDeviceCreateDefault");
        mt.available = dlsym(lib, "MTDeviceIsAvailable");
        mt.observe = dlsym(lib, "MTRegisterContactFrameCallback");
        mt.remove = dlsym(lib, "MTUnregisterContactFrameCallback");
        mt.start = dlsym(lib, "MTDeviceStart");
        mt.stop = dlsym(lib, "MTDeviceStop");
        mt.release = dlsym(lib, "MTDeviceRelease");
    });
    return mt.create && mt.available && mt.observe && mt.remove && mt.start && mt.stop && mt.release;
}

// The app has one remote window. Keep the receiver on the main queue and
// invalidate queued frames when that window resigns key or changes target.
static void (^handler)(TVPadFrame);
static _Atomic(uint64_t) epoch;
static void contacts(void *device, const PadContact *input, int32_t count, double time, int32_t index) {
    uint64_t token = atomic_load(&epoch);
    if (!(token & 1) || count < 0 || count > 32 || (count && !input)) return;
    TVPadFrame frame = {0};
    for (int32_t i = 0; i < count; ++i) {
        const PadContact *p = input + i;
        if ((p->state != 3 && p->state != 4) || !isfinite(p->x) || !isfinite(p->y)) continue;
        if (++frame.count > 2) break;
        CGPoint location = CGPointMake(fmin(1, fmax(0, p->x)), fmin(1, fmax(0, p->y)));
        if (frame.count == 1) {
            frame.firstID = p->identifier;
            frame.first = location;
        } else {
            frame.secondID = p->identifier;
            frame.second = location;
        }
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (token == atomic_load(&epoch) && handler) handler(frame);
    });
}

@implementation TVMacTrackpad {
    void *_device;
}

- (BOOL)start:(void (^)(TVPadFrame))receive {
    NSAssert(NSThread.isMainThread, @"Start on the main thread");
    if (_device) return YES;
    if (handler || !loadTrackpad() || !mt.available()) return NO;
    _device = mt.create();
    if (!_device) return NO;
    handler = [receive copy];
    atomic_fetch_add(&epoch, 1);
    mt.observe(_device, contacts);
    if (mt.start(_device, 0) != 0) {
        [self stop];
        return NO;
    }
    return YES;
}

- (void)stop {
    if (!_device) return;
    atomic_fetch_add(&epoch, 1);
    handler = nil;
    mt.remove(_device, contacts);
    mt.stop(_device);
    mt.release(_device);
    _device = NULL;
}

- (void)dealloc {
    [self stop];
}
@end
