#import <Foundation/Foundation.h>
#import <Security/Security.h>
#import "ProcessMonitorProtocol.h"
#import "ClientRequirement.h"
#include "ProcessStats.hpp"
#include <unistd.h>
#include <atomic>
#include <sysexits.h>

static NSString *const ServiceID = @"com.gd182.Vitals.ProcessMonitor";

static NSArray *rows(const std::vector<Vitals::ProcessInfo>& values) {
    NSMutableArray *result = [NSMutableArray array];
    for (const auto& value : values) {
        NSString *name = [[NSString alloc] initWithBytes:value.name.data()
            length:value.name.size() encoding:NSUTF8StringEncoding];
        if (name) [result addObject:@{@"pid": @(value.pid), @"name": name, @"value": @(value.value)}];
    }
    return result;
}

@interface Session : NSObject <VitalsProcessMonitoring> {
    Vitals::ProcessStats _stats;
    dispatch_queue_t _queue;
    std::atomic_bool _reading;
    bool _cpuReady;
    NSTimeInterval _lastRead;
}
@end
@implementation Session
- (instancetype)init {
    if ((self = [super init])) _queue = dispatch_queue_create("com.gd182.Vitals.process-reader", DISPATCH_QUEUE_SERIAL_WITH_AUTORELEASE_POOL);
    return self;
}
- (void)pingWithReply:(void (^)(NSInteger, NSInteger))reply { reply(1, geteuid()); }
- (void)sampleCPU:(BOOL)cpu memory:(BOOL)memory resetCPU:(BOOL)reset
            reply:(void (^)(NSData *, NSError *))reply {
    if (_reading.exchange(true)) {
        reply(nil, [NSError errorWithDomain:ServiceID code:1 userInfo:nil]);
        return;
    }
    dispatch_async(_queue, ^{
        // Bound work per authenticated client; no background sampling timer.
        NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
        if (now - self->_lastRead < 0.2) {
            self->_reading.store(false);
            reply(nil, [NSError errorWithDomain:ServiceID code:1 userInfo:nil]);
            return;
        }
        self->_lastRead = now;
        NSMutableDictionary *payload = [@{@"version": @1, @"uid": @(geteuid())} mutableCopy];
        if (cpu) {
            if (reset) { self->_stats.resetCPUHistory(); self->_cpuReady = false; }
            payload[@"cpu"] = rows(self->_stats.getProcCPUInfo());
            payload[@"cpuReady"] = @(self->_cpuReady);
            self->_cpuReady = true;
        }
        if (memory) payload[@"ram"] = rows(self->_stats.getProcRAMInfo());
        NSError *error = nil;
        NSData *data = [NSJSONSerialization dataWithJSONObject:payload options:0 error:&error];
        self->_reading.store(false);
        reply(data, error);
    });
}
@end

@interface ListenerDelegate : NSObject <NSXPCListenerDelegate>
@property NSUInteger connections;
@property NSUInteger idleGeneration;
@end
@implementation ListenerDelegate
- (BOOL)listener:(NSXPCListener *)listener shouldAcceptNewConnection:(NSXPCConnection *)connection {
    @synchronized (self) {
        if (self.connections >= 8) return NO;
        self.connections++;
        self.idleGeneration++;
    }
    connection.exportedInterface = [NSXPCInterface interfaceWithProtocol:@protocol(VitalsProcessMonitoring)];
    connection.exportedObject = [Session new];
    __weak ListenerDelegate *weakSelf = self;
    connection.invalidationHandler = ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            ListenerDelegate *owner = weakSelf;
            if (!owner) return;
            __block NSUInteger generation;
            @synchronized (owner) {
                if (owner.connections) owner.connections--;
                generation = ++owner.idleGeneration;
            }
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                @synchronized (owner) {
                    if (owner.connections == 0 && owner.idleGeneration == generation) exit(EX_OK);
                }
            });
        });
    };
    [connection resume];
    return YES;
}
@end

int main(void) {
    @autoreleasepool {
        if (geteuid() != 0) return EX_NOPERM;
        NSString *requirement = InstalledClientRequirement();
        if (!requirement) return EX_NOPERM;
        __attribute__((objc_precise_lifetime)) NSXPCListener *listener = [[NSXPCListener alloc] initWithMachServiceName:ServiceID];
        [listener setConnectionCodeSigningRequirement:requirement];
        __attribute__((objc_precise_lifetime)) ListenerDelegate *delegate = [ListenerDelegate new];
        listener.delegate = delegate;
        [listener resume];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            @synchronized (delegate) {
                if (delegate.connections == 0 && delegate.idleGeneration == 0) exit(EX_OK);
            }
        });
        [[NSRunLoop mainRunLoop] run];
    }
    return EX_OK;
}
