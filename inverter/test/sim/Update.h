#pragma once
#include "Arduino.h"
#define UPDATE_SIZE_UNKNOWN 0xFFFFFFFF
struct SimUpdate {
  std::string got;
  bool running = false, installed = false;
  bool begin(uint32_t) { got.clear(); running = true; return true; }
  size_t write(uint8_t* d, size_t n) { got.append((char*)d, n); return n; }
  bool end(bool) { running = false; fprintf(stderr, "update of %zu bytes\n", got.size()); return installed = !got.empty() && (uint8_t)got[0] == 0xE9; }  // the mark of an ESP32 program
  void abort() { running = false; }
};
extern SimUpdate Update;
