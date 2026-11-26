#define main VitalsHelperEntryPoint
#include "../Helpers/ProcessMonitor/main.mm"
#undef main
#include <cassert>
#include <cstring>

int main() {
    @autoreleasepool {
        assert(geteuid() != 0);
        assert(VitalsHelperEntryPoint() == EX_NOPERM);
        char directory[] = "/private/tmp/vitals-helper-policy.XXXXXX";
        assert(mkdtemp(directory));
        int dir = open(directory, O_RDONLY | O_DIRECTORY | O_NOFOLLOW);
        assert(dir >= 0);
        const char *pin = "cdhash H\"0123456789abcdef0123456789abcdef01234567\"";
        int file = openat(dir, "clients", O_CREAT | O_EXCL | O_RDWR, 0600);
        assert(file >= 0 && write(file, pin, strlen(pin)) == (ssize_t)strlen(pin));
        assert([ReadClientRequirementAt(dir, "clients", geteuid()) isEqualToString:@(pin)]);
        assert(ReadClientRequirementAt(dir, "clients", 0) == nil);
        assert(fchmod(file, 0666) == 0);
        assert(ReadClientRequirementAt(dir, "clients", geteuid()) == nil);
        assert(fchmod(file, 0600) == 0);
        assert(symlinkat("clients", dir, "link") == 0);
        assert(ReadClientRequirementAt(dir, "link", geteuid()) == nil);
        assert(linkat(dir, "clients", dir, "hardlink", 0) == 0);
        assert(ReadClientRequirementAt(dir, "clients", geteuid()) == nil);
        unlinkat(dir, "hardlink", 0);
        assert(fchmod(dir, 0777) == 0);
        assert(ReadClientRequirementAt(dir, "clients", geteuid()) == nil);
        assert(fchmod(dir, 0700) == 0);
        assert(ftruncate(file, 0) == 0 && lseek(file, 0, SEEK_SET) == 0);
        assert(write(file, "true", 4) == 4);
        assert(ReadClientRequirementAt(dir, "clients", geteuid()) == nil);
        close(file);
        unlinkat(dir, "clients", 0);
        unlinkat(dir, "link", 0);
        close(dir);
        assert(rmdir(directory) == 0);

        __weak Session *released;
        @autoreleasepool {
            Session *session = [Session new];
            released = session;
            __block NSInteger version = 0, uid = -1;
            [session pingWithReply:^(NSInteger v, NSInteger u) { version = v; uid = u; }];
            assert(version == 1 && uid == geteuid());
            dispatch_semaphore_t first = dispatch_semaphore_create(0);
            [session sampleCPU:YES memory:YES resetCPU:YES reply:^(NSData *data, NSError *error) {
                assert(data && !error);
                NSDictionary *payload = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                assert([payload[@"cpuReady"] boolValue] == NO);
                assert([payload[@"cpu"] count] <= 10 && [payload[@"ram"] count] <= 10);
                dispatch_semaphore_signal(first);
            }];
            dispatch_semaphore_t second = dispatch_semaphore_create(0);
            // Immediate overlapping work is rejected instead of accumulating a request queue.
            [session sampleCPU:YES memory:YES resetCPU:NO reply:^(NSData *data, NSError *error) {
                assert(!data && error);
                dispatch_semaphore_signal(second);
            }];
            assert(dispatch_semaphore_wait(first, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)) == 0);
            assert(dispatch_semaphore_wait(second, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)) == 0);
            [NSThread sleepForTimeInterval:0.25];
            dispatch_semaphore_t third = dispatch_semaphore_create(0);
            [session sampleCPU:YES memory:NO resetCPU:NO reply:^(NSData *data, NSError *error) {
                assert(data && !error);
                NSDictionary *payload = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                assert([payload[@"cpuReady"] boolValue]);
                assert(payload[@"ram"] == nil);
                dispatch_semaphore_signal(third);
            }];
            assert(dispatch_semaphore_wait(third, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)) == 0);
        }
        // Dispatch owns the session only for the duration of each outstanding read.
        for (int n = 0; released && n < 100; ++n) [NSThread sleepForTimeInterval:0.01];
        assert(released == nil);
        puts("Process helper non-root refusal, bounded requests, CPU warmup and resource lifetime checks passed");
    }
}
