#pragma once
#include "esp_partition.h"
// What the bootloader knows of the program that runs. A new one it tries once: unless it is kept by then, the next start brings back the one before.
typedef enum { ESP_OTA_IMG_NEW, ESP_OTA_IMG_PENDING_VERIFY, ESP_OTA_IMG_VALID, ESP_OTA_IMG_INVALID, ESP_OTA_IMG_ABORTED, ESP_OTA_IMG_UNDEFINED = -1 } esp_ota_img_states_t;
struct SimOta { esp_ota_img_states_t state = ESP_OTA_IMG_UNDEFINED; };  // undefined: programmed over a cable
inline SimOta simOta;
inline const esp_partition_t* esp_ota_get_running_partition() {
  static const esp_partition_t p = {&simChip, ESP_PARTITION_TYPE_APP, (esp_partition_subtype_t)0x11, 0x1F0000, 0x1E0000, "app1", false};
  return &p;
}
inline esp_err_t esp_ota_get_state_partition(const esp_partition_t*, esp_ota_img_states_t* s) { *s = simOta.state; return ESP_OK; }
inline esp_err_t esp_ota_mark_app_valid_cancel_rollback() { simOta.state = ESP_OTA_IMG_VALID; return ESP_OK; }
