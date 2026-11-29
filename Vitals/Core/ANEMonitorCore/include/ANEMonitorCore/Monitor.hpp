#pragma once
#include <cstdint>
#include <memory>
#include <optional>
#include <string>
#include <vector>

namespace ane {
enum class Status { ok, unavailable, permissionDenied, invalidData, warmingUp };
const char* statusName(Status);
struct Quality { Status status=Status::unavailable; std::string detail; std::optional<int64_t> nativeError; };
struct Time { uint64_t uptimeNs=0, continuousNs=0, wallUnixNs=0; };
Time now();
template<class T> struct Value {
    std::optional<T> value;
    Quality quality;
    std::string source, unit;
    Time time;
};
struct Device {
    std::string registryID,name;
    Value<int64_t> reportedCoreCount;
    Value<std::string> architecture;
    Value<bool> firmwareLoaded;
};
struct Hardware { Value<int64_t> reportedANECount; std::vector<Device> devices; Time time; Quality quality; };
struct Power {
    Value<bool> on;
    std::string registryID;
};
struct Config { uint32_t rediscoveryIntervalMs = 60000; };
struct Snapshot {
    Time time;
    Hardware hardware;
    Power power;
};
// Single caller/thread per instance; no worker, run loop, global signal or benchmark.
// Caller owns scheduling. Only hardware discovery is cached.
class Monitor {
public:
    explicit Monitor(Config={});
    ~Monitor();
    Monitor(const Monitor&)=delete;
    Monitor& operator=(const Monitor&)=delete;
    Snapshot poll();
    void reset(); // Call on wake/topology change; automatic long-gap reset also applies.
private:
    struct Impl;
    std::unique_ptr<Impl> impl_;
};
std::string toJSON(const Snapshot&);
}
