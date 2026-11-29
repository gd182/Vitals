#include <ANEMonitorCore/Monitor.hpp>
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <mach/mach_time.h>
#include <chrono>
#include <set>
#include <stdexcept>

namespace ane {
namespace {
struct CF {
    CFTypeRef v=nullptr;
    explicit CF(CFTypeRef p=nullptr):v(p){}
    ~CF(){reset();}
    CF(const CF&)=delete;CF& operator=(const CF&)=delete;
    void reset(CFTypeRef p=nullptr){if(v)CFRelease(v);v=p;}
};
struct IO {
    io_object_t v=IO_OBJECT_NULL;
    ~IO(){reset();}
    void reset(io_object_t p=IO_OBJECT_NULL){if(v)IOObjectRelease(v);v=p;}
};
std::string string(CFTypeRef p) {
    if(!p || CFGetTypeID(p)!=CFStringGetTypeID())return {};
    auto s=static_cast<CFStringRef>(p);const auto n=CFStringGetMaximumSizeForEncoding(CFStringGetLength(s),kCFStringEncodingUTF8)+1;
    std::string out(size_t(n),'\0');if(!CFStringGetCString(s,out.data(),n,kCFStringEncodingUTF8))return {};
    out.resize(std::char_traits<char>::length(out.c_str()));return out;
}
std::optional<int64_t> number(CFTypeRef p) {
    int64_t n=0;if(!p || CFGetTypeID(p)!=CFNumberGetTypeID() || CFNumberIsFloatType(static_cast<CFNumberRef>(p)) || !CFNumberGetValue(static_cast<CFNumberRef>(p),kCFNumberSInt64Type,&n))return {};
    return n;
}
CFTypeRef get(CFTypeRef p,CFStringRef key) {
    return p && CFGetTypeID(p)==CFDictionaryGetTypeID()?CFDictionaryGetValue(static_cast<CFDictionaryRef>(p),key):nullptr;
}
Quality error(kern_return_t code,const std::string& context) {
    const auto status=code==kIOReturnNotPrivileged || code==kIOReturnNotPermitted ? Status::permissionDenied : Status::unavailable;
    return {status,context,int64_t(code)};
}
Value<int64_t> property(CFTypeRef props,CFStringRef key,const std::string& source,const std::string& unit,Time t) {
    auto p=get(get(props,CFSTR("DeviceProperties")),key);auto n=number(p);
    return {n,{n?Status::ok:p?Status::invalidData:Status::unavailable,n?"reported_property":p?"wrong_integer_type":"property_missing",{}},source,unit,t};
}
struct Backend {
    IO powerService;
    std::string powerID;
    Hardware discover() {
        powerService.reset();powerID.clear();Hardware hardware;hardware.time=now();
        hardware.reportedANECount={{},{Status::unavailable,"property_missing",{}},"IORegistry/ANEDriverRoot/DeviceProperties/ANEDevicePropertyNumANEs","reported_devices",hardware.time};
        std::set<uint64_t> seen;
        hardware.quality={Status::unavailable,"no_matching_service",{}};
        for(const char* name:{"H11ANE","H11ANEIn","ANEDriverRoot"}) {
            IO iterator;const auto code=IOServiceGetMatchingServices(kIOMainPortDefault,IOServiceNameMatching(name),&iterator.v);
            if(code!=KERN_SUCCESS){hardware.quality=error(code,"service_matching_failed");continue;}
            io_service_t entry;
            while((entry=IOIteratorNext(iterator.v))) {
                IO owner;owner.v=entry;uint64_t id=0;
                if(IORegistryEntryGetRegistryEntryID(entry,&id)!=KERN_SUCCESS || !seen.insert(id).second)continue;
                char registryName[128]{};IORegistryEntryGetName(entry,registryName);
                CFMutableDictionaryRef p=nullptr;const auto result=IORegistryEntryCreateCFProperties(entry,&p,kCFAllocatorDefault,0);CF props(p);
                if(result!=KERN_SUCCESS){hardware.quality=error(result,"properties_read_failed");if(std::string(registryName)=="ANEDriverRoot")hardware.reportedANECount.quality=hardware.quality;continue;}
                if(!props.v || CFGetTypeID(props.v)!=CFDictionaryGetTypeID()){hardware.quality={Status::invalidData,"properties_not_dictionary",{}};continue;}
                const std::string base=std::string("IORegistry/")+registryName+"/DeviceProperties/";
                if(std::string(registryName)=="ANEDriverRoot") {
                    hardware.reportedANECount=property(props.v,CFSTR("ANEDevicePropertyNumANEs"),base+"ANEDevicePropertyNumANEs","reported_devices",hardware.time);
                    if(hardware.reportedANECount.value && *hardware.reportedANECount.value<=0)hardware.reportedANECount.quality={Status::invalidData,"non_positive_device_count",{}};
                    continue;
                }
                Device device;device.registryID=std::to_string(id);device.name=registryName;
                device.reportedCoreCount=property(props.v,CFSTR("ANEDevicePropertyNumANECores"),base+"ANEDevicePropertyNumANECores","reported_cores",hardware.time);
                if(device.reportedCoreCount.value && *device.reportedCoreCount.value<=0)device.reportedCoreCount.quality={Status::invalidData,"non_positive_core_count",{}};
                // Allowlisted metadata from ANE Lab telemetry_v35.cpp.
                const auto arch=get(get(props.v,CFSTR("DeviceProperties")),CFSTR("ANEDevicePropertyTypeANEArchitectureTypeStr"));
                const bool validArch=arch && CFGetTypeID(arch)==CFStringGetTypeID();
                device.architecture={validArch?std::optional<std::string>(string(arch)):std::nullopt,
                    {validArch?Status::ok:arch?Status::invalidData:Status::unavailable,validArch?"reported_property":"architecture_missing_or_invalid",{}},
                    base+"ANEDevicePropertyTypeANEArchitectureTypeStr","driver_string",hardware.time};
                const auto firmware=get(props.v,CFSTR("FirmwareLoaded"));
                const bool validFirmware=firmware && CFGetTypeID(firmware)==CFBooleanGetTypeID();
                device.firmwareLoaded={validFirmware?std::optional<bool>(CFBooleanGetValue(static_cast<CFBooleanRef>(firmware))):std::nullopt,
                    {validFirmware?Status::ok:firmware?Status::invalidData:Status::unavailable,validFirmware?"reported_property":"firmware_missing_or_invalid",{}},
                    std::string("IORegistry/")+registryName+"/FirmwareLoaded","boolean",hardware.time};
                hardware.devices.push_back(device);
                if(!powerService.v && get(get(props.v,CFSTR("IOPowerManagement")),CFSTR("CurrentPowerState"))) {
                    powerService.v=entry;owner.v=IO_OBJECT_NULL;powerID=std::to_string(id);
                }
            }
        }
        if(!hardware.devices.empty())hardware.quality={Status::ok,"reported_service_properties",{}};
        return hardware;
    }
    Power power() {
        Power out;out.registryID=powerID;std::optional<int64_t> state;
        out.on.source="IOKit/IOPowerManagement/CurrentPowerState";out.on.unit="boolean";
        Quality quality{Status::unavailable,"service_missing",{}};
        if(powerService.v) {
            CF prop(IORegistryEntryCreateCFProperty(powerService.v,CFSTR("IOPowerManagement"),kCFAllocatorDefault,0));
            if(!prop.v) {
                CFMutableDictionaryRef p=nullptr;const auto code=IORegistryEntryCreateCFProperties(powerService.v,&p,kCFAllocatorDefault,0);CF owner(p);
                quality=code==KERN_SUCCESS?Quality{Status::unavailable,"property_missing_no_specific_error",{}}:error(code,"property_read_failed");
            } else {
                const auto value=get(prop.v,CFSTR("CurrentPowerState"));state=number(value);
                quality={state?Status::ok:Status::invalidData,state?"reported_power_state":"wrong_power_schema",{}};
            }
        }
        out.on.time=now();out.on.quality=quality;
        if(state) {
            if(*state==0 || *state==1)out.on.value=*state==1;
            else out.on.quality={Status::invalidData,"unvalidated_power_state_mapping",{}};
        }
        return out;
    }
};
}
const char* statusName(Status status) {
    switch (status) {
        case Status::ok: return "ok";
        case Status::unavailable: return "unavailable";
        case Status::permissionDenied: return "permissionDenied";
        case Status::invalidData: return "invalidData";
        case Status::warmingUp: return "warmingUp";
    }
    return "unavailable";
}
Time now() {
    static const auto scale=[] {mach_timebase_info_data_t x{};mach_timebase_info(&x);return x;}();
    auto ns=[&](uint64_t ticks){return uint64_t((__uint128_t(ticks)*scale.numer)/scale.denom);};
    Time t;t.uptimeNs=ns(mach_absolute_time());t.continuousNs=ns(mach_continuous_time());
    t.wallUnixNs=uint64_t(std::chrono::duration_cast<std::chrono::nanoseconds>(std::chrono::system_clock::now().time_since_epoch()).count());return t;
}
struct Monitor::Impl {
    Config config;
    Backend backend;
    Snapshot cache;
    uint64_t nextDiscovery = 0;
    std::optional<Time> last;
    explicit Impl(Config c): config(c) {
        if (c.rediscoveryIntervalMs < 1000 || c.rediscoveryIntervalMs > 3600000)
            throw std::invalid_argument("invalid rediscovery interval");
    }
};
Monitor::Monitor(Config c): impl_(std::make_unique<Impl>(c)) {}
Monitor::~Monitor() = default;
void Monitor::reset() { impl_->nextDiscovery = 0; }
Snapshot Monitor::poll() {
    auto& p = *impl_;
    const auto start = now();
    bool discontinuity = false;
    if (p.last) {
        discontinuity = start.continuousNs < p.last->continuousNs || start.uptimeNs < p.last->uptimeNs;
        if (!discontinuity)
            discontinuity = start.continuousNs - p.last->continuousNs > start.uptimeNs - p.last->uptimeNs + 50000000ULL;
    }
    if (!p.nextDiscovery || start.continuousNs >= p.nextDiscovery || discontinuity) {
        p.cache.hardware = p.backend.discover();
        p.nextDiscovery = start.continuousNs + uint64_t(p.config.rediscoveryIntervalMs) * 1000000ULL;
    }
    // Vitals owns the sampling cadence; no second scheduling gate or timer here.
    p.cache.power = p.backend.power();
    p.last = start;
    p.cache.time = now();
    return p.cache;
}
}
