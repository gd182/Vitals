#ifndef MEMORY_STATS_HPP
#define MEMORY_STATS_HPP

#include <cstdint>
#include <optional>

namespace Vitals
{
    enum class MemoryPressure : uint8_t
    {
        normal,
        warning,
        critical,
    };
    struct SwapUsage
    {
        uint64_t totalBytes;
        uint64_t usedBytes;
    };

    struct MemoryUsage
    {
        uint64_t totalBytes = 0;
        uint64_t usedBytes = 0;
        float usedPercent = 0;
        uint64_t appBytes = 0;
        uint64_t wiredBytes = 0;
        uint64_t compressedBytes = 0;
        uint64_t cachedBytes = 0;
        bool available = false;
    };

    struct MemoryPages {
        uint64_t anonymous, purgeable, wired, compressed, fileBacked, speculative;
    };

    class MemoryStats
    {
    public:
        MemoryStats();
        ~MemoryStats() = default;
        MemoryUsage getUsage();
        static MemoryUsage calculateUsage(uint64_t totalBytes, uint64_t pageSize, const MemoryPages& pages);
        std::optional<SwapUsage> getSwapUsage() const;
        std::optional<MemoryPressure> getMemoryPressure() const;
    private:
        MemoryUsage memoryUsage{};
    };
}


#endif // MEMORY_STATS_HPP
