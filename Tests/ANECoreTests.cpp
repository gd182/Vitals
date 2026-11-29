#include <ANEMonitorCore/Monitor.hpp>
#include <ANEMonitorCore/MonitorC.h>
#include <iostream>
#include <stdexcept>
#include <string>

void checkPayload(const std::string& json, bool hasDevice) {
    for (const auto* key : {"\"schema_version\":33", "\"hardware\":", "\"reported_ane_count\":", "\"devices\":[", "\"power\":"})
        if (json.find(key) == std::string::npos) throw std::runtime_error(std::string("Missing essential field: ") + key);
    if (hasDevice) {
        for (const auto* key : {"\"reported_core_count\":", "\"architecture\":", "\"firmware_loaded\":"})
            if (json.find(key) == std::string::npos) throw std::runtime_error(std::string("Missing device field: ") + key);
    }
    for (const auto* key : {"ioreport", "throttle", "version_code", "busy_time", "metrics", "rail"})
        if (json.find(key) != std::string::npos) throw std::runtime_error("Unexpected telemetry in minimal snapshot");
}

int main() {
    bool rejected = false;
    try { ane::Monitor invalid({0}); } catch (const std::invalid_argument&) { rejected = true; }
    if (!rejected) throw std::runtime_error("Invalid rediscovery interval accepted");
    ane::Snapshot unavailable;
    const auto unavailableJSON = ane::toJSON(unavailable);
    checkPayload(unavailableJSON, false);
    if (unavailableJSON.find("\"devices\":[]") == std::string::npos ||
        unavailableJSON.find("\"on\":{\"value\":null") == std::string::npos)
        throw std::runtime_error("Unavailable hardware must retain empty devices and unknown power");
    ane::Snapshot withDevice;
    withDevice.hardware.devices.emplace_back();
    const auto deviceJSON = ane::toJSON(withDevice);
    checkPayload(deviceJSON, true);
    if (deviceJSON.find("\"reported_core_count\":{\"value\":null") == std::string::npos ||
        deviceJSON.find("\"architecture\":{\"value\":null") == std::string::npos ||
        deviceJSON.find("\"firmware_loaded\":{\"value\":null") == std::string::npos)
        throw std::runtime_error("Missing device properties must remain unknown");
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
    // Hosted runners may have no ANE device; device serialization is checked above.
    checkPayload(json, false);
    std::cout << "Minimal ANE native ABI, invalid configuration and essential-only payload passed\n";
}
