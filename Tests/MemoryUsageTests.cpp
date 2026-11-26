#include "MemoryStats.hpp"
#include <cassert>
#include <cmath>
#include <limits>
#include <iostream>
#include <mach/mach.h>
#include <dlfcn.h>

static bool failHostQuery = false;
extern "C" kern_return_t host_statistics64(host_t host, host_flavor_t flavor,
                                           host_info64_t info, mach_msg_type_number_t* count) {
    if (failHostQuery) return KERN_FAILURE;
    using Query = kern_return_t (*)(host_t, host_flavor_t, host_info64_t, mach_msg_type_number_t*);
    static auto original = reinterpret_cast<Query>(dlsym(RTLD_NEXT, "host_statistics64"));
    assert(original);
    return original(host, flavor, info, count);
}

int main() {
    constexpr uint64_t page = 16384;
    // Anonymous includes both active and inactive application pages.
    const Vitals::MemoryPages pages{50, 10, 10, 5, 20, 2};
    const auto usage = Vitals::MemoryStats::calculateUsage(100 * page, page, pages);
    assert(usage.available && usage.appBytes == 40 * page);
    assert(usage.wiredBytes == 10 * page && usage.compressedBytes == 5 * page);
    assert(usage.usedBytes == 55 * page && std::abs(usage.usedPercent - 55) < 0.001);
    assert(usage.cachedBytes == 28 * page);
    auto cache = pages;
    cache.fileBacked += 10;
    const auto largerCache = Vitals::MemoryStats::calculateUsage(100 * page, page, cache);
    assert(largerCache.usedBytes == usage.usedBytes && largerCache.cachedBytes > usage.cachedBytes);
    auto inactiveApp = pages;
    inactiveApp.anonymous += 10;
    const auto moreApps = Vitals::MemoryStats::calculateUsage(100 * page, page, inactiveApp);
    assert(moreApps.usedBytes == usage.usedBytes + 10 * page);
    assert(!Vitals::MemoryStats::calculateUsage(0, page, pages).available);
    assert(!Vitals::MemoryStats::calculateUsage(100 * page, 0, pages).available);
    assert(!Vitals::MemoryStats::calculateUsage(10 * page, page, pages).available);
    auto overflow = pages;
    overflow.wired = std::numeric_limits<uint64_t>::max();
    assert(!Vitals::MemoryStats::calculateUsage(100 * page, page, overflow).available);
    Vitals::MemoryStats reader;
    const auto live = reader.getUsage();
    assert(live.available);
    failHostQuery = true;
    const auto missing = reader.getUsage();
    assert(!missing.available && missing.usedBytes == 0 && missing.totalBytes == live.totalBytes);
    failHostQuery = false;
    assert(reader.getUsage().available);
    std::cout << "RAM anonymous/purgeable accounting, inactive apps, cache exclusion and bounds passed\n";
}
