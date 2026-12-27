// PI30 protocol (Voltronic type inverters, RS232, 2400 baud 8N1).
// Plain C++ without Arduino, so test/pi30_test.cpp can run it on a computer.
#pragma once
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string>
#include <vector>

namespace pi30 {

// CRC16/XMODEM. A CRC byte equal to '(' CR or LF is raised by one, so it can never look like a frame mark.
inline uint16_t crc(const std::string& s) {
  uint16_t c = 0;
  for (unsigned char ch : s) {
    c ^= (uint16_t)ch << 8;
    for (int i = 0; i < 8; i++) c = (c & 0x8000) ? (c << 1) ^ 0x1021 : c << 1;
  }
  uint8_t hi = c >> 8, lo = c & 0xFF;
  if (hi == 0x28 || hi == 0x0D || hi == 0x0A) hi++;
  if (lo == 0x28 || lo == 0x0D || lo == 0x0A) lo++;
  return (uint16_t)hi << 8 | lo;
}

inline std::string frame(const std::string& cmd) {
  uint16_t c = crc(cmd);
  return cmd + (char)(c >> 8) + (char)(c & 0xFF) + '\r';
}

// raw: everything received before the CR. True and the text after '(' only when the CRC is right.
inline bool unframe(const std::string& raw, std::string& out) {
  size_t start = raw.find('(');  // skips noise before the frame
  if (start == std::string::npos || raw.size() - start < 4) return false;
  std::string body = raw.substr(start, raw.size() - start - 2);
  uint16_t got = (uint16_t)(uint8_t)raw[raw.size() - 2] << 8 | (uint8_t)raw[raw.size() - 1];
  if (got != crc(body)) return false;
  out = body.substr(1);
  return true;
}

inline std::vector<std::string> split(const std::string& s) {
  std::vector<std::string> v;
  std::string cur;
  for (char ch : s) {
    if (ch == ' ') {
      if (!cur.empty()) v.push_back(cur);
      cur.clear();
    } else cur += ch;
  }
  if (!cur.empty()) v.push_back(cur);
  return v;
}

inline bool number(const std::string& s, float& out) {
  char* end = nullptr;
  out = strtof(s.c_str(), &end);
  return end != s.c_str() && *end == 0 && isfinite(out);
}

struct Live {
  float gridV = 0, gridHz = 0, outV = 0, outHz = 0, loadVA = 0, loadW = 0, loadPct = 0;
  float battV = 0, chargeA = 0, dischargeA = 0, battPct = 0, tempC = 0;
  float pv1A = 0, pv1V = 0, pv1W = 0;
};

inline bool parseLive(const std::string& body, Live& out) {  // QPIGS
  auto f = split(body);
  if (f.size() < 16) return false;
  float n[16];
  for (int i = 0; i < 16; i++) if (!number(f[i], n[i])) return false;
  Live l;
  l.gridV = n[0]; l.gridHz = n[1]; l.outV = n[2]; l.outHz = n[3];
  l.loadVA = n[4]; l.loadW = n[5]; l.loadPct = n[6];
  l.battV = n[8]; l.chargeA = n[9]; l.battPct = n[10]; l.tempC = n[11];
  l.pv1A = n[12]; l.pv1V = n[13]; l.dischargeA = n[15];
  // Older units do not send the solar power.
  if (f.size() < 20 || !number(f[19], l.pv1W)) l.pv1W = l.pv1A * l.pv1V;
  out = l;
  return true;
}

struct Pv2 { float a = 0, v = 0, w = 0; };

inline bool parsePv2(const std::string& body, Pv2& out) {  // QPIGS2
  auto f = split(body);
  Pv2 p;
  if (f.size() < 3 || !number(f[0], p.a) || !number(f[1], p.v) || !number(f[2], p.w)) return false;
  out = p;
  return true;
}

struct Settings { int maxGridA = -1, maxTotalA = -1, output = -1, charger = -1; float ratedW = 0; };

inline bool parseSettings(const std::string& body, Settings& out) {  // QPIRI
  auto f = split(body);
  if (f.size() < 18) return false;
  float w, g, t, o, c;
  if (!number(f[6], w) || !number(f[13], g) || !number(f[14], t) || !number(f[16], o) || !number(f[17], c)) return false;
  out.ratedW = w; out.maxGridA = (int)g; out.maxTotalA = (int)t; out.output = (int)o; out.charger = (int)c;
  return true;
}

inline std::vector<int> parseOptions(const std::string& body) {  // QMCHGCR, QMUCHGCR
  std::vector<int> v;
  float n;
  for (auto& s : split(body)) if (number(s, n) && n >= 0 && n <= 999) v.push_back((int)n);
  return v;
}

inline std::vector<std::string> parseWarnings(const std::string& bits) {  // QPIWS
  static const char* const names[] = {
    "Solar panels not delivering", "Inverter fault", "Bus voltage too high", "Bus voltage too low",
    "Bus soft start failed", "Grid is off", "Output short circuit", "Inverter voltage too low",
    "Inverter voltage too high", "Over temperature", "Fan blocked", "Battery voltage high",
    "Battery low", nullptr, "Battery empty, output off", "Battery derating", "Overload", "Memory (EEPROM) fault",
    "Inverter over current", "Inverter soft start failed", "Self test failed", "DC voltage on output",
    "Battery not connected", "Current sensor failed"};
  const size_t known = sizeof(names) / sizeof(names[0]);
  std::vector<std::string> v;
  for (size_t i = 0; i < bits.size(); i++) {
    if (bits[i] != '1') continue;
    if (i < known && names[i]) v.push_back(names[i]);
    else v.push_back("Warning code " + std::to_string(i));
  }
  return v;
}

// The only four settings that can ever be sent. Battery voltages and battery type are left out on purpose.
// Returns the commands to try in order; empty when the value is not allowed.
inline std::vector<std::string> setCommands(const std::string& name, int value,
                                            const std::vector<int>& totalOptions, const std::vector<int>& gridOptions) {
  auto in = [value](const std::vector<int>& o) { for (int x : o) if (x == value) return true; return false; };
  char b[24];
  if (name == "output" && value >= 0 && value <= 2) { snprintf(b, sizeof b, "POP%02d", value); return {b}; }
  if (name == "charger" && value >= 1 && value <= 3) { snprintf(b, sizeof b, "PCP%02d", value); return {b}; }
  if (name == "maxTotal" && in(totalOptions)) {
    snprintf(b, sizeof b, "MNCHGC0%03d", value);
    std::vector<std::string> v{b};
    // Old units: first digit is the machine number, so only below 100 A.
    if (value < 100) { snprintf(b, sizeof b, "MCHGC%03d", value); v.push_back(b); }
    return v;
  }
  if (name == "maxGrid" && in(gridOptions)) { snprintf(b, sizeof b, "MUCHGC%03d", value); return {b}; }
  return {};
}

inline int current(const std::string& name, const Settings& s) {
  if (name == "output") return s.output;
  if (name == "charger") return s.charger;
  if (name == "maxTotal") return s.maxTotalA;
  if (name == "maxGrid") return s.maxGridA;
  return -1;
}

}  // namespace pi30
