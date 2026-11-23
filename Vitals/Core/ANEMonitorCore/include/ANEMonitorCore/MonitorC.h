#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct ane_monitor ane_monitor;
// All exceptions remain inside the C ABI. JSON/error strings are caller-owned.
ane_monitor* ane_monitor_create(char** error);
char* ane_monitor_poll_json(ane_monitor*,char** error);
void ane_monitor_reset(ane_monitor*);
void ane_monitor_destroy(ane_monitor*);
void ane_monitor_string_free(char*);
#ifdef __cplusplus
}
#endif
