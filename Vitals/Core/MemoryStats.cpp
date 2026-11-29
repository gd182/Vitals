#include "MemoryStats.hpp"

#include <mach/mach.h>
#include <algorithm>
#include <limits>
#include <optional>
#include <sys/sysctl.h>

namespace Vitals {
    MemoryStats::MemoryStats()
    {
        uint64_t total = 0;
        size_t size = sizeof(total);
        if (sysctlbyname("hw.memsize", &total, &size, nullptr, 0) != 0 || size != sizeof(total)) total = 0;
        this->memoryUsage.totalBytes = total;
    }
    
    MemoryUsage MemoryStats::calculateUsage(uint64_t total, uint64_t pageSize, const MemoryPages& pages)
    {
        MemoryUsage usage{};
        usage.totalBytes = total;
        if (total == 0 || pageSize == 0) return usage;
        // Anonymous includes inactive application pages. Purgeable pages are reclaimable.
        const auto appPages = pages.anonymous - std::min(pages.anonymous, pages.purgeable);
        // File-backed speculative pages are also counted as free by the kernel.
        const auto filePages = pages.fileBacked - std::min(pages.fileBacked, pages.speculative);
        const auto maximum = std::numeric_limits<uint64_t>::max();
        auto bytes = [&](uint64_t count, uint64_t& value) {
            if (count > maximum / pageSize) return false;
            value = count * pageSize;
            return true;
        };
        uint64_t cachedFileBytes = 0, purgeableBytes = 0;
        if (!bytes(appPages, usage.appBytes) || !bytes(pages.wired, usage.wiredBytes) ||
            !bytes(pages.compressed, usage.compressedBytes) || !bytes(filePages, cachedFileBytes) ||
            !bytes(pages.purgeable, purgeableBytes)) return MemoryUsage{.totalBytes = total};
        if (usage.appBytes > total || usage.wiredBytes > total - usage.appBytes ||
            usage.compressedBytes > total - usage.appBytes - usage.wiredBytes ||
            purgeableBytes > maximum - cachedFileBytes) return MemoryUsage{.totalBytes = total};
        usage.usedBytes = usage.appBytes + usage.wiredBytes + usage.compressedBytes;
        usage.cachedBytes = cachedFileBytes + purgeableBytes;
        if (usage.cachedBytes > total) return MemoryUsage{.totalBytes = total};
        usage.usedPercent = static_cast<float>(100.0 * usage.usedBytes / total);
        usage.available = true;
        return usage;
    }

    MemoryUsage MemoryStats::getUsage()
    {
        vm_statistics64_data_t stats{};
        mach_msg_type_number_t count = HOST_VM_INFO64_COUNT;
        const auto host = mach_host_self();
        const auto result = host_statistics64(host, HOST_VM_INFO64, reinterpret_cast<host_info64_t>(&stats), &count);
        mach_port_deallocate(mach_task_self(), host);
        if (result != KERN_SUCCESS || count < HOST_VM_INFO64_REV1_COUNT)
            return MemoryUsage{.totalBytes = memoryUsage.totalBytes};
        return calculateUsage(memoryUsage.totalBytes, vm_kernel_page_size,
            {stats.internal_page_count, stats.purgeable_count, stats.wire_count,
             stats.compressor_page_count, stats.external_page_count, stats.speculative_count});
    }

    std::optional<SwapUsage> MemoryStats::getSwapUsage() const
    {
        xsw_usage usage{};
        size_t size = sizeof(usage);

        if (sysctlbyname("vm.swapusage", &usage, &size, nullptr, 0) != 0 ||
            size != sizeof(usage)) {
            return std::nullopt;
        }

        return SwapUsage{
            .totalBytes = usage.xsu_total,
            .usedBytes = usage.xsu_used
        };
    }

    std::optional<MemoryPressure> MemoryStats::getMemoryPressure() const
    {
        uint32_t level = 0;
        size_t size = sizeof(level);

        if (sysctlbyname(
                "kern.memorystatus_vm_pressure_level",
                &level,
                &size,
                nullptr,
                0
            ) != 0 || size != sizeof(level)) {
            return std::nullopt;
        }
        switch (level)
        {
            case 1: return MemoryPressure::normal;
            case 2: return MemoryPressure::warning;
            case 4: return MemoryPressure::critical;
            default: return std::nullopt;
        }
    }
}
