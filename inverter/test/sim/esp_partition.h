#pragma once
#include "esp_flash.h"
typedef enum { ESP_PARTITION_TYPE_APP = 0, ESP_PARTITION_TYPE_DATA = 1 } esp_partition_type_t;
typedef enum { ESP_PARTITION_SUBTYPE_DATA_SPIFFS = 0x82, ESP_PARTITION_SUBTYPE_ANY = 0xFF } esp_partition_subtype_t;
struct esp_partition_t { esp_flash_t* flash_chip; esp_partition_type_t type; esp_partition_subtype_t subtype; uint32_t address, size; char label[17]; bool encrypted; };
// min_spiffs.csv has 128 KB for files, which this program does not use otherwise
inline const esp_partition_t* esp_partition_find_first(esp_partition_type_t, esp_partition_subtype_t, const char*) {
  static const esp_partition_t p = {&simChip, ESP_PARTITION_TYPE_DATA, ESP_PARTITION_SUBTYPE_DATA_SPIFFS, 0x3D0000, 0x20000, "spiffs", false};
  return &p;
}
inline esp_err_t esp_partition_register_external(esp_flash_t* chip, size_t offset, size_t size, const char*, esp_partition_type_t t, esp_partition_subtype_t s, const esp_partition_t** out) {
  static esp_partition_t p;
  if (offset + size > chip->size) return ESP_FAIL;  // the real one looks at this too
  p = {chip, t, s, (uint32_t)offset, (uint32_t)size, "log", false};
  *out = &p;
  return ESP_OK;
}
inline esp_err_t esp_partition_read(const esp_partition_t* p, size_t at, void* to, size_t n) { return at + n <= p->size && simFlash.read(p->address + at, to, n) ? ESP_OK : ESP_FAIL; }
inline esp_err_t esp_partition_write(const esp_partition_t* p, size_t at, const void* from, size_t n) { return at + n <= p->size && simFlash.write(p->address + at, from, n) ? ESP_OK : ESP_FAIL; }
inline esp_err_t esp_partition_erase_range(const esp_partition_t* p, size_t at, size_t n) { return at + n <= p->size && simFlash.erase(p->address + at, n) ? ESP_OK : ESP_FAIL; }
