#pragma once
#include "Arduino.h"
#include "esp_err.h"
#ifdef SIM_THREADS
inline int64_t esp_timer_get_time() { return (int64_t)(realMs() - startMs) * 1000; }
#else
inline int64_t esp_timer_get_time() { return (int64_t)simMs * 1000; }
#endif
// The only one of the program goes off when it is stuck. test/emulated tries that.
struct esp_timer_create_args_t { void (*callback)(void*); void* arg; int dispatch_method; const char* name; bool skip_unhandled_events; };
typedef struct esp_timer* esp_timer_handle_t;
inline esp_err_t esp_timer_create(const esp_timer_create_args_t*, esp_timer_handle_t* t) { *t = nullptr; return ESP_OK; }
inline esp_err_t esp_timer_start_once(esp_timer_handle_t, uint64_t) { return ESP_OK; }
