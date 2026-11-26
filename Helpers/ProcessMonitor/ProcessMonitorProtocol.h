#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@protocol VitalsProcessMonitoring
- (void)pingWithReply:(void (^)(NSInteger version, NSInteger uid))reply;
- (void)sampleCPU:(BOOL)cpu memory:(BOOL)memory resetCPU:(BOOL)reset
            reply:(void (^)(NSData * _Nullable data, NSError * _Nullable error))reply;
@end

NS_ASSUME_NONNULL_END
