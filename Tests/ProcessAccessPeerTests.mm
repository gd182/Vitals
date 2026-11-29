#define main VitalsHelperEntryPoint
#include "../Helpers/ProcessMonitor/main.mm"
#undef main
#include <cassert>

static NSString *OwnPin(void) {
    SecCodeRef code = NULL;
    CFDictionaryRef info = NULL;
    assert(SecCodeCopySelf(kSecCSDefaultFlags, &code) == errSecSuccess);
    assert(SecCodeCopySigningInformation(code, kSecCSSigningInformation, &info) == errSecSuccess);
    CFRelease(code);
    NSDictionary *metadata = CFBridgingRelease(info);
    NSData *hash = metadata[(__bridge NSString *)kSecCodeInfoUnique];
    assert(hash.length == 20);
    NSMutableString *text = [NSMutableString stringWithString:@"cdhash H\""];
    for (NSUInteger n = 0; n < hash.length; ++n) [text appendFormat:@"%02x", ((const uint8_t *)hash.bytes)[n]];
    [text appendString:@"\""];
    return text;
}

static void check(NSString *serverPin, NSString *clientPin, bool accepted) {
    NSXPCListener *listener = NSXPCListener.anonymousListener;
    ListenerDelegate *delegate = [ListenerDelegate new];
    listener.delegate = delegate;
    [listener setConnectionCodeSigningRequirement:clientPin];
    [listener resume];
    NSXPCConnection *connection = [[NSXPCConnection alloc] initWithListenerEndpoint:listener.endpoint];
    connection.remoteObjectInterface = [NSXPCInterface interfaceWithProtocol:@protocol(VitalsProcessMonitoring)];
    [connection setCodeSigningRequirement:serverPin];
    [connection resume];
    dispatch_semaphore_t reply = dispatch_semaphore_create(0);
    __block bool success = false;
    id<VitalsProcessMonitoring> proxy = [connection remoteObjectProxyWithErrorHandler:^(NSError *error) {
        (void)error;
        dispatch_semaphore_signal(reply);
    }];
    [proxy pingWithReply:^(NSInteger version, NSInteger uid) {
        success = version == 1 && uid == geteuid();
        dispatch_semaphore_signal(reply);
    }];
    assert(dispatch_semaphore_wait(reply, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) == 0);
    assert(success == accepted);
    [connection invalidate];
    [listener invalidate];
}

int main() {
    @autoreleasepool {
        NSString *pin = OwnPin();
        NSString *other = @"cdhash H\"0000000000000000000000000000000000000000\"";
        check(pin, pin, true);
        check(pin, other, false);
        check(other, pin, false);
        puts("Ad-hoc XPC mutual CDHash validation: matching peers accepted, substituted client/server rejected");
    }
}
