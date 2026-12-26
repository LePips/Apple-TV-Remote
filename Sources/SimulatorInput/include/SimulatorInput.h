#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// All simulator I/O is performed on one background queue.
@interface TVSimulator : NSObject
@property (nonatomic, readonly, copy) NSString *name;
@property (nonatomic, readonly, copy) NSString *identifier;
@property (nonatomic, readonly, copy) NSString *version;
+ (nullable NSArray<TVSimulator *> *)runningWithDeveloperDir:(NSString *)path error:(NSError **)error;
@end

typedef NS_ENUM(NSInteger, TVContact) {
    TVContactBegan, TVContactMoved, TVContactEnded
};

@interface TVInput : NSObject
@property (nonatomic, readonly) BOOL hasTrackpad;
- (nullable instancetype)initWithSimulator:(TVSimulator *)simulator error:(NSError **)error;
- (BOOL)sendUsage:(uint32_t)code page:(uint32_t)page down:(BOOL)down error:(NSError **)error;
- (BOOL)touch:(TVContact)phase at:(CGPoint)point error:(NSError **)error;
/// Drain queued releases on the input queue before disposing of this connection.
- (void)close;
@end

/// A normalized snapshot of the default Mac trackpad. For three or more
/// fingers only the count matters, so system gestures can be ignored.
typedef struct {
    int32_t count;
    int32_t firstID, secondID;
    CGPoint first, second;
} TVPadFrame;

@interface TVMacTrackpad : NSObject
- (BOOL)start:(void (^)(TVPadFrame))receive;
- (void)stop;
@end

NS_ASSUME_NONNULL_END
