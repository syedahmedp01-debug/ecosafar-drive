#pragma once
#include "Arduino.h"
// All settings of the box, kept over a pretended restart. With SIM_STORE they are kept in that file.
struct SimStore {
  std::map<std::string, std::string> m;
  std::mutex lock;
  int writes = 0;
  void save() {
    const char* f = getenv("SIM_STORE");
    if (!f) return;
    FILE* o = fopen(f, "wb");
    for (auto& e : m) { fprintf(o, "%s %zu ", e.first.c_str(), e.second.size()); fwrite(e.second.data(), 1, e.second.size(), o); }
    fclose(o);
  }
  void load() {
    const char* f = getenv("SIM_STORE");
    FILE* i = f ? fopen(f, "rb") : nullptr;
    if (!i) return;
    char k[100]; size_t n;
    while (fscanf(i, "%99s %zu", k, &n) == 2) { fgetc(i); std::string v(n, 0); if (n && fread(&v[0], 1, n, i) != n) break; m[k] = v; }
    fclose(i);
  }
};
extern SimStore simStore;
struct Preferences {
  std::string ns;
  void begin(const char* n) { ns = std::string(n) + "/"; }
  std::string get(const char* k, const std::string& d) { std::lock_guard<std::mutex> g(simStore.lock); auto i = simStore.m.find(ns + k); return i == simStore.m.end() ? d : i->second; }
  void put(const char* k, const std::string& v) { std::lock_guard<std::mutex> g(simStore.lock); simStore.m[ns + k] = v; simStore.writes++; simStore.save(); }
  String getString(const char* k, const char* d) { return get(k, d); }
  void putString(const char* k, const String& v) { put(k, v.s); }
  uint32_t getUInt(const char* k, uint32_t d) { return (uint32_t)strtoul(get(k, std::to_string(d)).c_str(), nullptr, 10); }
  void putUInt(const char* k, uint32_t v) { put(k, std::to_string(v)); }
  uint8_t getUChar(const char* k, uint8_t d) { return (uint8_t)atoi(get(k, std::to_string(d)).c_str()); }
  void putUChar(const char* k, uint8_t v) { put(k, std::to_string(v)); }
  bool getBool(const char* k, bool d) { return get(k, d ? "1" : "0") == "1"; }
  void putBool(const char* k, bool v) { put(k, v ? "1" : "0"); }
  size_t getBytesLength(const char* k) { return get(k, "").size(); }
  size_t getBytes(const char* k, void* to, size_t n) { std::string v = get(k, ""); memcpy(to, v.data(), std::min(n, v.size())); return v.size(); }
  void putBytes(const char* k, const void* from, size_t n) { put(k, std::string((const char*)from, n)); }
  void remove(const char* k) { std::lock_guard<std::mutex> g(simStore.lock); simStore.m.erase(ns + k); simStore.save(); }
};
