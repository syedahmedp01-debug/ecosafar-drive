#pragma once
#include "Arduino.h"
#include "esp_err.h"
// The flash memory, kept over a pretended restart (with SIM_FLASH in that file). Like the real one it is erased in sectors of 4 KB to all
// ones, and writing can only turn ones into zeros. The power can be cut in the middle of writing or erasing.
struct PowerCut {};
struct SimFlash {
  std::vector<uint8_t> m;
  uint32_t real = 16 << 20;       // what the chip has. The program only knows of 4 MB
  int64_t until = -1;             // bytes written or sectors erased until the power goes, below 0: never
  int64_t written = 0, erased = 0;
  int wrong = 0;                  // written onto something that was not erased
  std::mutex lock;
  void blank(uint32_t size) { m.clear(); real = size; until = -1; wrong = 0; written = erased = 0; }
  uint8_t* at(uint32_t a, size_t n) { if (m.size() < real) m.resize(real, 0xFF); return a + n <= real ? &m[a] : nullptr; }
  bool cut() { if (until < 0) return false; if (until == 0) { until = -1; return true; } until--; return false; }
  bool read(uint32_t a, void* to, size_t n) { std::lock_guard<std::mutex> g(lock); uint8_t* p = at(a, n); if (p) memcpy(to, p, n); return p; }
  bool write(uint32_t a, const void* from, size_t n) {
    std::lock_guard<std::mutex> g(lock);
    uint8_t* p = at(a, n);
    if (!p) return false;
    for (size_t i = 0; i < n; i++) {
      uint8_t v = ((const uint8_t*)from)[i];
      if (cut()) { p[i] &= v | 0x5A; throw PowerCut(); }  // the last byte is half written
      if (v & ~p[i]) wrong++;
      p[i] &= v;
      written++;
    }
    return true;
  }
  bool erase(uint32_t a, size_t n) {
    std::lock_guard<std::mutex> g(lock);
    uint8_t* p = at(a, n);
    if (!p || a % 4096 || n % 4096) return false;
    for (size_t s = 0; s < n; s += 4096) {
      if (cut()) { for (int i = 0; i < 4096; i++) if (i % 7) p[s + i] |= (uint8_t)(i * 31); throw PowerCut(); }  // half erased: some bits are back, some are not
      memset(p + s, 0xFF, 4096);
      erased++;
    }
    return true;
  }
};
extern SimFlash simFlash;
struct esp_flash_t { uint32_t size; };
extern esp_flash_t simChip;
#define esp_flash_default_chip (&simChip)
inline esp_err_t esp_flash_get_physical_size(esp_flash_t*, uint32_t* to) { *to = simFlash.real; return ESP_OK; }
