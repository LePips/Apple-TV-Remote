#import "SimulatorInput.h"
#import <dlfcn.h>
#import <malloc/malloc.h>
#import <xpc/xpc.h>

// Only this file knows the private CoreSimulator, DTUHID and SimulatorKit interfaces.
// The wire format is documented in Meta's idb project (see README).
@protocol TRContext
+ (id)sharedServiceContextForDeveloperDir:(NSString *)path error:(NSError **)error;
- (id)defaultDeviceSetWithError:(NSError **)error;
- (NSArray *)availableDevices;
@end

@protocol TRDevice
- (NSString *)name;
- (NSUUID *)UDID;
- (NSUInteger)state;
- (id)runtime;
- (NSString *)identifier;
- (NSString *)versionString;
- (mach_port_t)lookup:(NSString *)service error:(NSError **)error;
@end

@protocol TRLegacyInput
- (instancetype)initWithDevice:(id)device error:(NSError **)error;
- (void)sendWithMessage:(void *)message freeWhenDone:(BOOL)free
        completionQueue:(dispatch_queue_t)queue completion:(void (^)(NSError *))completion;
@end

static NSError *failure(NSString *message) {
    return [NSError errorWithDomain:@"TVRemote" code:1
                            userInfo:@{NSLocalizedDescriptionKey: message}];
}

@interface TVSimulator ()
@property (nonatomic, strong) id<TRDevice> device;
@property (nonatomic, copy) NSString *developerDir;
@end

@implementation TVSimulator

+ (NSArray *)runningWithDeveloperDir:(NSString *)path error:(NSError **)error {
    @try {
        static id<TRContext> devices;
        if (!devices) {
            if (!dlopen("/Library/Developer/PrivateFrameworks/CoreSimulator.framework/CoreSimulator", RTLD_NOW)) {
                *error = failure(@"Install Xcode and open it once to set up CoreSimulator.");
                return nil;
            }
            Class<TRContext> cls = NSClassFromString(@"SimServiceContext");
            if (!cls) {
                *error = failure(@"This version of CoreSimulator is incompatible.");
                return nil;
            }
            id<TRContext> context = [cls sharedServiceContextForDeveloperDir:path error:error];
            devices = [context defaultDeviceSetWithError:error];
            if (!devices) return nil;
        }

        NSMutableArray *result = [NSMutableArray array];
        for (id<TRDevice> device in [devices availableDevices]) {
            id<TRDevice> runtime = device.runtime;
            if (device.state != 3 || ![runtime.identifier hasPrefix:@"com.apple.CoreSimulator.SimRuntime.tvOS-"]) continue;
            TVSimulator *sim = [TVSimulator new];
            sim.device = device;
            sim.developerDir = path;
            sim->_identifier = [device.UDID.UUIDString copy];
            sim->_name = [device.name copy];
            sim->_version = [runtime.versionString copy];
            [result addObject:sim];
        }
        return result;
    } @catch (NSException *exception) {
        *error = failure(exception.reason ?: @"Could not read the simulator list.");
        return nil;
    }
}
@end

static const char *service = "com.apple.coredevice.feature.remote.hid.digitizer";
typedef xpc_endpoint_t (*MakeEndpoint)(mach_port_t, uint64_t, uint64_t) NS_RETURNS_RETAINED;
typedef void (*EnableSimulator)(xpc_connection_t);
typedef void *(*TrackpadMessage)(CGPoint, uint32_t);

static xpc_object_t button(uint32_t page, uint32_t usage, BOOL down, BOOL barrier) {
    xpc_object_t event = xpc_dictionary_create_empty();
    xpc_dictionary_set_string(event, "featureIdentifier", service);
    xpc_dictionary_set_bool(event, "isBarrier", barrier);
    xpc_dictionary_set_string(event, "messageType", page == 7 ? "IndigoKeyboardButtonEvent" : "IndigoButtonEvent");
    xpc_object_t payload = xpc_dictionary_create_empty();
    if (page != 7) xpc_dictionary_set_uint64(payload, "usagePage", page);
    xpc_dictionary_set_uint64(payload, "usageCode", usage);
    xpc_dictionary_set_uint64(payload, "state", down ? 1 : 2);
    xpc_dictionary_set_value(event, "payload", payload);
    return event;
}

@interface TVInput ()
@property (atomic, strong) NSError *connectionError;
@end

@implementation TVInput {
    xpc_connection_t _channel;
    id<TRLegacyInput> _pad;
    TrackpadMessage _makeContact;
    dispatch_semaphore_t _lastLift;
}

- (instancetype)initWithSimulator:(TVSimulator *)simulator error:(NSError **)error {
    self = [super init];
    if (!self) return nil;
    @try {
        MakeEndpoint make = dlsym(RTLD_DEFAULT, "xpc_endpoint_create_mach_port_4sim");
        EnableSimulator enable = dlsym(RTLD_DEFAULT, "xpc_connection_enable_sim2host_4sim");
        if (!make || !enable) {
            *error = failure(@"This macOS version lacks simulator input services.");
            return nil;
        }
        mach_port_t port = [simulator.device lookup:@(service) error:error];
        if (!port) return nil;
        xpc_endpoint_t endpoint = make(port, 0, 0);
        if (!endpoint || !(_channel = xpc_connection_create_from_endpoint(endpoint))) {
            *error = failure(@"Cannot connect to the simulator input service.");
            return nil;
        }
        enable(_channel);
        __weak TVInput *weakSelf = self;
        xpc_connection_set_event_handler(_channel, ^(xpc_object_t event) {
            if (xpc_get_type(event) == XPC_TYPE_ERROR) {
                weakSelf.connectionError = failure(@"The simulator input service disconnected.");
            }
        });
        xpc_connection_resume(_channel);

        // A zero-usage key-up wakes dtuhidd without sending an actual key.
        dispatch_semaphore_t ready = dispatch_semaphore_create(0);
        __block BOOL answered = NO;
        xpc_connection_send_message_with_reply(_channel, button(7, 0, NO, YES),
            dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^(xpc_object_t reply) {
                answered = xpc_get_type(reply) != XPC_TYPE_ERROR;
                dispatch_semaphore_signal(ready);
            });
        if (dispatch_semaphore_wait(ready, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)) || !answered) {
            *error = failure(@"Waiting for tvOS input services. Check that the simulator has finished starting.");
            return nil;
        }
        [self prepareTrackpad:simulator];
        [NSThread sleepForTimeInterval:0.2];
        return self;
    } @catch (NSException *exception) {
        *error = failure(exception.reason ?: @"Could not connect to this simulator.");
        return nil;
    }
}

- (void)dealloc {
    if (_channel) xpc_connection_cancel(_channel);
}

- (void)close {
    xpc_connection_t channel = _channel;
    if (!channel) return;
    _channel = nil;
    // Cancelling XPC immediately would discard any releases still in its send queue.
    // The separate trackpad service completes its sends independently.
    dispatch_time_t deadline = dispatch_time(DISPATCH_TIME_NOW, 200 * NSEC_PER_MSEC);
    dispatch_semaphore_t flushed = dispatch_semaphore_create(0);
    xpc_connection_send_barrier(channel, ^{
        xpc_connection_cancel(channel);
        dispatch_semaphore_signal(flushed);
    });
    dispatch_semaphore_wait(flushed, deadline);
    if (_lastLift) dispatch_semaphore_wait(_lastLift, deadline);
}

- (BOOL)sendUsage:(uint32_t)code page:(uint32_t)page down:(BOOL)down error:(NSError **)error {
    NSError *problem = self.connectionError;
    // A failed trackpad send should not prevent releasing held buttons.
    if (down && problem) {
        *error = problem;
        return NO;
    }
    xpc_connection_send_message(_channel, button(page, code, down, NO));
    return YES;
}

- (void)prepareTrackpad:(TVSimulator *)simulator {
    @try {
        static void *kit;
        if (!kit) {
            NSString *contents = simulator.developerDir.stringByDeletingLastPathComponent;
            NSString *binary = [contents stringByAppendingPathComponent:@"SharedFrameworks/SimulatorKit.framework/SimulatorKit"];
            kit = dlopen(binary.fileSystemRepresentation, RTLD_NOW);
        }
        if (!kit) return;
        _makeContact = dlsym(kit, "IndigoHIDMessageForTrackpadMoveEvent");
        Class cls = NSClassFromString(@"SimulatorKit.SimDeviceLegacyHIDClient");
        if (!_makeContact || ![cls instancesRespondToSelector:@selector(sendWithMessage:freeWhenDone:completionQueue:completion:)]) return;
        NSError *problem = nil;
        _pad = [(id<TRLegacyInput>)[cls alloc] initWithDevice:simulator.device error:&problem];
    } @catch (NSException *exception) {
        // Keep the buttons usable on toolchains without the legacy client.
        _pad = nil;
    }
}

- (BOOL)hasTrackpad { return _pad != nil; }

- (BOOL)touch:(TVContact)phase at:(CGPoint)point error:(NSError **)error {
    if (!_pad || (phase != TVContactEnded && self.connectionError)) {
        *error = self.connectionError ?: failure(@"The simulator trackpad is unavailable.");
        return NO;
    }
    @try {
        // SimulatorKit supplies a moved contact. Check its packed two-payload layout
        // before setting the finger and digitizer masks for a touchdown or lift.
        uint8_t *message = _makeContact(point, 0x16);
        if (!message || malloc_size(message) < 0x160 || *(uint32_t *)(message + 0x18) != 0xa0) {
            free(message);
            *error = failure(@"Unrecognized SimulatorKit trackpad format.");
            return NO;
        }
        if (phase != TVContactMoved) {
            BOOL start = phase == TVContactBegan;
            for (int index = 0; index < 2; ++index) {
                uint8_t *payload = message + 0x20 + 0xa0 * index;
                *(uint32_t *)(payload + 0x18) = (start ? 3 : 1) | (index == 0 ? 0x20 : 0);
                if (!start) {
                    *(uint32_t *)(payload + 0x44) = 0; // range
                    *(uint32_t *)(payload + 0x48) = 0; // touch
                }
            }
        }
        __weak TVInput *weakSelf = self;
        dispatch_semaphore_t lift = phase == TVContactEnded ? dispatch_semaphore_create(0) : nil;
        if (lift) _lastLift = lift;
        [_pad sendWithMessage:message freeWhenDone:YES
              completionQueue:dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0)
                   completion:^(NSError *problem) {
            if (problem) weakSelf.connectionError = problem;
            if (lift) dispatch_semaphore_signal(lift);
        }];
        return YES;
    } @catch (NSException *exception) {
        *error = failure(exception.reason ?: @"The simulator lost trackpad input.");
        return NO;
    }
}
@end
