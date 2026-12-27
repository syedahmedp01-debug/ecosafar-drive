#pragma once
#include "WiFi.h"
struct WiFiUDP {
  void begin(int) {} int parsePacket() { return 0; } int read(char*, size_t) { return 0; }
  IPAddress remoteIP() { return {""}; } int remotePort() { return 0; }
  void beginPacket(IPAddress, int) {} void write(const uint8_t*, size_t) {} void endPacket() {}
};
