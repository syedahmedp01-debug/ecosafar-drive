#pragma once
#include <sys/time.h>
typedef void (*sntp_sync_time_cb_t)(struct timeval*);
extern sntp_sync_time_cb_t simSynced;  // called when the internet has set the clock
inline void sntp_set_time_sync_notification_cb(sntp_sync_time_cb_t f) { simSynced = f; }
