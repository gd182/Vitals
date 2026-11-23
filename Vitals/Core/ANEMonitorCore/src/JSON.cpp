#include <ANEMonitorCore/Monitor.hpp>
#include <sstream>
#include <iomanip>
#include <locale>
#include <type_traits>

namespace ane {
namespace {
std::string q(const std::string& s) {
    std::ostringstream o;o<<'"';
    for(unsigned char c:s) {
        if(c=='"' || c=='\\')o<<'\\'<<c;
        else if(c<32)o<<"\\u"<<std::hex<<std::setw(4)<<std::setfill('0')<<int(c)<<std::dec;
        else o<<c;
    }
    o<<'"';return o.str();
}
std::string timestamp(Time t) {
    return "{\"uptime_ns\":"+q(std::to_string(t.uptimeNs))+",\"continuous_ns\":"+q(std::to_string(t.continuousNs))+",\"wall_unix_ns\":"+q(std::to_string(t.wallUnixNs))+"}";
}
std::string quality(const Quality& x) {
    return "{\"status\":"+q(statusName(x.status))+",\"detail\":"+q(x.detail)+",\"native_error\":"+(x.nativeError?std::to_string(*x.nativeError):"null")+"}";
}
template<class T> std::string value(const Value<T>& x) {
    std::string v="null";
    if(x.value) {
        if constexpr(std::is_same_v<T,bool>)v=*x.value?"true":"false";
        else if constexpr(std::is_same_v<T,std::string>)v=q(*x.value);
        else v=std::to_string(*x.value);
    }
    return "{\"value\":"+v+",\"quality\":"+quality(x.quality)+",\"source\":"+q(x.source)+",\"unit\":"+q(x.unit)+",\"time\":"+timestamp(x.time)+"}";
}
}
std::string toJSON(const Snapshot& s) {
    std::ostringstream o;
    o.imbue(std::locale::classic());
    o << "{\"schema_version\":33,\"time\":" << timestamp(s.time)
      << ",\"hardware\":{\"quality\":" << quality(s.hardware.quality)
      << ",\"time\":" << timestamp(s.hardware.time)
      << ",\"reported_ane_count\":" << value(s.hardware.reportedANECount) << ",\"devices\":[";
    bool comma = false;
    for (const auto& d : s.hardware.devices) {
        if (comma) o << ',';
        comma = true;
        o << "{\"registry_id\":" << q(d.registryID) << ",\"name\":" << q(d.name)
          << ",\"reported_core_count\":" << value(d.reportedCoreCount)
          << ",\"architecture\":" << value(d.architecture)
          << ",\"firmware_loaded\":" << value(d.firmwareLoaded) << '}';
    }
    o << "]},\"power\":{\"registry_id\":" << q(s.power.registryID) << ",\"on\":" << value(s.power.on) << "}}";
    return o.str();
}
}
