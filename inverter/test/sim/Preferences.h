#pragma once
#include "Arduino.h"
struct Preferences {
  std::map<std::string, String> m;
  void begin(const char*) {}
  String getString(const char* k, const char* d) { return m.count(k) ? m[k] : String(d); }
  void putString(const char* k, const String& v) { m[k] = v; }
  void clear() { m.clear(); }
};
