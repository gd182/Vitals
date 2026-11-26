#import <Foundation/Foundation.h>
#import <Security/Security.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <sys/acl.h>
#include <unistd.h>
#include <errno.h>

static bool HasNoExtendedACL(int fd) {
    acl_t acl = acl_get_fd_np(fd, ACL_TYPE_EXTENDED);
    if (!acl) return errno == ENOENT;
    acl_entry_t entry;
    int result = acl_get_entry(acl, ACL_FIRST_ENTRY, &entry);
    int error = errno;
    acl_free(acl);
    return result == -1 && error == EINVAL;
}

// Read trust configuration through a validated directory descriptor, never through a user-writable path.
static NSString *ReadClientRequirementAt(int directory, const char *name, uid_t owner) {
    struct stat parent;
    if (fstat(directory, &parent) || !S_ISDIR(parent.st_mode) || parent.st_uid != owner ||
        (parent.st_mode & (S_IWGRP | S_IWOTH)) || !HasNoExtendedACL(directory)) return nil;
    int fd = openat(directory, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK);
    if (fd < 0) return nil;
    struct stat file;
    if (fstat(fd, &file) || !S_ISREG(file.st_mode) || file.st_uid != owner ||
        (file.st_mode & (S_IWGRP | S_IWOTH)) || file.st_nlink != 1 || file.st_size < 1 || file.st_size > 4096 || !HasNoExtendedACL(fd)) {
        close(fd); return nil;
    }
    char bytes[4097];
    size_t used = 0;
    while (used < sizeof(bytes) - 1) {
        ssize_t count = read(fd, bytes + used, sizeof(bytes) - 1 - used);
        if (count < 0 && errno == EINTR) continue;
        if (count < 0) { close(fd); return nil; }
        if (!count) break;
        used += (size_t)count;
    }
    close(fd);
    if (used != (size_t)file.st_size) return nil;
    NSString *text = [[NSString alloc] initWithBytes:bytes length:used encoding:NSASCIIStringEncoding];
    text = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    // The installer pins exact code directories, without identifier-only or wildcard fallbacks.
    NSRegularExpression *format = [NSRegularExpression regularExpressionWithPattern:
        @"^cdhash H\"[a-f0-9]{40}\"( or cdhash H\"[a-f0-9]{40}\")*$" options:0 error:nil];
    if (!text || ![format firstMatchInString:text options:0 range:NSMakeRange(0, text.length)]) return nil;
    SecRequirementRef requirement = NULL;
    if (SecRequirementCreateWithString((__bridge CFStringRef)text, kSecCSDefaultFlags, &requirement)) return nil;
    CFRelease(requirement);
    return text;
}

static NSString *InstalledClientRequirement(void) {
    int library = open("/Library", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (library < 0) return nil;
    struct stat info;
    if (fstat(library, &info) || info.st_uid != 0 || (info.st_mode & (S_IWGRP | S_IWOTH)) || !HasNoExtendedACL(library)) {
        close(library); return nil;
    }
    int directory = openat(library, "PrivilegedHelperTools", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    close(library);
    if (directory < 0) return nil;
    NSString *text = ReadClientRequirementAt(directory, "com.gd182.Vitals.ProcessMonitor.clients", 0);
    close(directory);
    return text;
}
