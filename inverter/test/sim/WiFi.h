#pragma once
#include <stdlib.h>
#include <atomic>
#include "Arduino.h"
#define WL_CONNECTED 3
#define WIFI_AP_STA 3
#define WIFI_STA 1
#define WIFI_SCAN_RUNNING (-1)
#define WIFI_SCAN_FAILED (-2)
#define WIFI_AUTH_OPEN 0
struct IPAddress { std::string s; String toString() const { return s; } };
struct SimShared {  // asked by both tasks, like the state of the real radio
  std::atomic<int> v{0};
  SimShared() {}
  SimShared(const SimShared& o) : v(o.v.load()) {}
  SimShared& operator=(const SimShared& o) { v = o.v.load(); return *this; }
  SimShared& operator=(int x) { v = x; return *this; }
  operator int() const { return v; }
};
struct SimWifi {
  SimShared state;
  int scan = WIFI_SCAN_FAILED;
  std::string joined;
  int status() { return state; }
  IPAddress localIP() { return {getenv("SIM_IP") ? getenv("SIM_IP") : "127.0.0.1"}; }
  IPAddress softAPIP() { return {"192.168.4.1"}; }
  int RSSI() { return -58; }
  int softAPgetStationNum() { return 0; }
  void mode(int) {}
  bool softAP(const char*, const char*) { return true; }
  void softAPdisconnect(bool) {}
  void disconnect() { state = 0; }
  void begin(const char* n, const char* p) { joined = n; state = p && !strcmp(p, "wrongpass") ? 0 : WL_CONNECTED; }
  void persistent(bool) {}
  void setHostname(const char*) {}
  void setAutoReconnect(bool) {}
  int scanComplete() { return scan; }
  void scanNetworks(bool) { scan = 3; }
  void scanDelete() { scan = WIFI_SCAN_FAILED; }
  String SSID(int i) { static const char* n[] = {"Home", "PTCL-BB", "Neighbour"}; return n[i]; }
  int RSSI(int i) { return -48 - 14 * i; }
  int encryptionType(int i) { return i == 2 ? WIFI_AUTH_OPEN : 3; }
};
extern SimWifi WiFi;
