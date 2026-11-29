#include <ANEMonitorCore/Monitor.hpp>
#include <ANEMonitorCore/MonitorC.h>
#include <cstdlib>
#include <cstring>
#include <exception>
#include <stdexcept>
struct ane_monitor {ane::Monitor value;explicit ane_monitor(ane::Config c):value(c){}};
namespace {
char* copy(const char* s){const auto n=std::strlen(s)+1;auto p=static_cast<char*>(std::malloc(n));if(p)std::memcpy(p,s,n);return p;}
void fail(char** error,const char* text){if(error)*error=copy(text);}
}
extern "C" {
ane_monitor* ane_monitor_create(char** error) {
    if(error)*error=nullptr;
    try {return new ane_monitor({});}
    catch(const std::exception& e){fail(error,e.what());}catch(...){fail(error,"unknown creation error");}return nullptr;
}
char* ane_monitor_poll_json(ane_monitor* p,char** error) {
    if(error)*error=nullptr;
    try {if(!p)throw std::invalid_argument("null monitor");auto text=ane::toJSON(p->value.poll());auto out=copy(text.c_str());if(!out)throw std::bad_alloc();return out;}
    catch(const std::exception& e){fail(error,e.what());}catch(...){fail(error,"unknown sampling error");}return nullptr;
}
void ane_monitor_reset(ane_monitor* p){if(p)p->value.reset();}
void ane_monitor_destroy(ane_monitor* p){delete p;}
void ane_monitor_string_free(char* s){std::free(s);}
}
