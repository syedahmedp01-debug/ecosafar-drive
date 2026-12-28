#pragma once
#include "Arduino.h"
#ifdef SIM_THREADS
inline int64_t esp_timer_get_time() { return (int64_t)(realMs() - startMs) * 1000; }
#else
inline int64_t esp_timer_get_time() { return (int64_t)simMs * 1000; }
#endif
