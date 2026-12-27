#pragma once
#include "Arduino.h"
#define WL_CONNECTED 3
#define WIFI_AP_STA 3
#define WIFI_STA 1
struct Ip { String toString() const { return "192.168.1.9"; } };
struct {
  int state = 0;
  int status() { return state; }
  Ip localIP() { return Ip(); } Ip softAPIP() { return Ip(); }
  int RSSI() { return -50; } int softAPgetStationNum() { return 0; }
  void mode(int) {} bool softAP(const char*, const char*) { return true; } void softAPdisconnect(bool) {}
  void disconnect() {} void begin(const char*, const char*) {} void persistent(bool) {} void setHostname(const char*) {} void setAutoReconnect(bool) {}
} static WiFi;
