#include <ANEMonitorCore/Monitor.hpp>
#include <ANEMonitorCore/MonitorC.h>
#include <iostream>
#include <stdexcept>
#include <string>

int main() {
    bool rejected = false;
    try { ane::Monitor invalid({0}); } catch (const std::invalid_argument&) { rejected = true; }
    if (!rejected) throw std::runtime_error("Invalid rediscovery interval accepted");
    char* error = nullptr;
    auto* handle = ane_monitor_create(&error);
    if (!handle || error) throw std::runtime_error("Native monitor creation failed");
    char* data = ane_monitor_poll_json(handle, &error);
    if (!data || error) throw std::runtime_error("Native monitor read failed");
    const std::string json(data);
    ane_monitor_string_free(data);
    ane_monitor_string_free(error);
    ane_monitor_reset(handle);
    ane_monitor_destroy(handle);
    for (const auto* key : {"reported_ane_count", "reported_core_count", "architecture", "firmware_loaded", "power"})
        if (json.find(key) == std::string::npos) throw std::runtime_error("Missing essential field");
    for (const auto* key : {"ioreport", "throttle", "version_code", "busy_time", "metrics", "rail"})
        if (json.find(key) != std::string::npos) throw std::runtime_error("Unexpected telemetry in minimal snapshot");
    std::cout << "Minimal ANE native ABI, invalid configuration and essential-only payload passed\n";
}
