// What every inverter language (pi30.h, pi18.h, smg.h) is translated into, and the small JSON writer.
// Plain C++ without Arduino, so ../test can run it on a computer.
#pragma once
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <string>
#include <vector>

// ---------- JSON ----------

class Json {
 public:
  std::string s;
  Json& open(char c) { comma(); s += c; fresh = true; return *this; }
  Json& close(char c) { s += c; fresh = false; return *this; }
  Json& key(const char* k) { comma(); quote(k); s += ':'; fresh = true; return *this; }
  Json& num(float v, int decimals = 0) {
    comma();
    if (!isfinite(v)) { s += "null"; return *this; }
    char b[32];
    snprintf(b, sizeof b, "%.*f", decimals, (double)v);
    s += b;
    return *this;
  }
  Json& whole(long long v) { comma(); s += std::to_string(v); return *this; }
  Json& flag(bool v) { comma(); s += v ? "true" : "false"; return *this; }
  Json& text(const std::string& v) { comma(); quote(v); return *this; }
  Json& raw(const std::string& v) { comma(); s += v; return *this; }

 private:
  bool fresh = true;
  void comma() {
    if (!fresh) s += ',';
    fresh = false;
  }
  void quote(const std::string& v) {
    char b[8];
    s += '"';
    for (unsigned char c : v) {
      if (c == '"' || c == '\\') { s += '\\'; s += (char)c; }
      else if (c < 32 || c > 126) { snprintf(b, sizeof b, "\\u%04x", c); s += b; }
      else s += (char)c;
    }
    s += '"';
  }
};

// ---------- live readings ----------

struct Live {
  float gridV = NAN, gridHz = NAN, outV = NAN, outHz = NAN;
  float loadVA = NAN, loadW = NAN, loadPct = NAN;
  float battV = NAN, chargeA = 0, dischargeA = 0, battPct = NAN, tempC = NAN;
  float pvV[2] = {NAN, NAN}, pvW[2] = {0, 0};
  int pvInputs = 1;
  float gridW = NAN;         // bought from the grid, below 0 sold to it
  bool gridMeasured = false; // false: worked out from the other powers
  char mode = '?';           // P power on, S standby, L grid line, Y bypass, B battery, C charging, E eco, F fault, D shut down
  int second = -1;           // second output: -1 none, 0 off, 1 on
  float secondA = NAN;
  bool changed = false;      // the inverter says a setting was changed on its screen

  float solarW() const { return pvW[0] + (pvInputs > 1 ? pvW[1] : 0); }
  float battW() const { return battV * (chargeA - dischargeA); }  // above 0: charging
  bool gridOn() const { return gridV > 90; }

  // PI30 does not report grid power. What the home and the battery take and the panels do not give, comes from there.
  void workOutGrid() {
    if (isfinite(gridW)) return;
    if (!gridOn() || !(mode == 'L' || mode == 'Y' || mode == 'C' || mode == 'E')) gridW = 0;
    else gridW = fmaxf(0, loadW + battW() - solarW());
  }
};

struct Status {
  std::vector<std::string> warnings;  // short codes, the app has the texts
  int fault = 0;
};

struct Info {
  std::string model, serial, firmware;
  float ratedW = NAN, battNominal = NAN;
  double solarTotalWh = -1, loadTotalWh = -1;  // counted by the inverter itself, -1: it does not
};

// ---------- settings ----------

struct Setting {
  const char* id;        // the same for every inverter; the app has the names and explanations
  uint8_t program = 0;   // number on the inverter's screen, 0: not on the screen
  char kind = 'c';       // c choice, b on/off, n number, t time of day in minutes, a action
  float value = NAN;     // NAN: the inverter does not report it
  float min = 0, max = 0, step = 1;
  float off = NAN;       // a value outside the range that means off, automatic or full
  std::vector<float> options;
};
typedef std::vector<Setting> Settings;

inline Setting choice(const char* id, int program, float value, std::vector<float> options) {
  Setting s;
  s.id = id; s.program = program; s.kind = 'c'; s.value = value;
  bool known = !isfinite(value);
  for (float o : options) if (fabsf(o - value) < 0.01f) known = true;
  if (!known) options.insert(options.begin(), value);  // never hide what is set now
  s.options = options;
  return s;
}
inline Setting onOff(const char* id, int program, float value) {
  Setting s;
  s.id = id; s.program = program; s.kind = 'b'; s.value = value;
  return s;
}
inline Setting number(const char* id, int program, float value, float min, float max, float step, float off = NAN) {
  Setting s;
  s.id = id; s.program = program; s.kind = 'n'; s.value = value;
  s.min = min; s.max = max; s.step = step; s.off = off;
  return s;
}
inline Setting timeOfDay(const char* id, int program, float value) {
  Setting s;
  s.id = id; s.program = program; s.kind = 't'; s.value = value;
  s.max = 1439;
  return s;
}
inline Setting action(const char* id, int program) {
  Setting s;
  s.id = id; s.program = program; s.kind = 'a';
  return s;
}
inline const Setting* find(const Settings& all, const std::string& id) {
  for (auto& s : all) if (id == s.id) return &s;
  return nullptr;
}
inline float valueOf(const Settings& all, const std::string& id) {
  const Setting* s = find(all, id);
  return s ? s->value : NAN;
}
inline bool sameValue(float a, float b) { return fabsf(a - b) < 0.005f; }

inline bool offered(const Setting& s, float v) {
  if (!isfinite(v)) return false;
  if (s.kind == 'a') return sameValue(v, 1);
  if (s.kind == 'b') return sameValue(v, 0) || sameValue(v, 1);
  if (s.kind == 'c') {
    for (float o : s.options) if (sameValue(o, v)) return true;
    return false;
  }
  if (isfinite(s.off) && sameValue(s.off, v)) return true;
  if (v < s.min - 0.005f || v > s.max + 0.005f) return false;
  float steps = (v - s.min) / s.step;
  return fabsf(steps - roundf(steps)) < 0.02f;
}

inline std::vector<float> range(float from, float to, float step) {
  std::vector<float> v;
  for (float x = from; x < to + step / 2; x += step) v.push_back(x);
  return v;
}

inline void writeSetting(Json& j, const Setting& s) {
  int d = s.kind == 'n' && s.step < 0.99f ? 1 : 0;
  auto decimals = [](float v) { return fabsf(v - roundf(v)) > 0.001f ? 1 : 0; };
  j.open('{').key("id").text(s.id).key("p").whole(s.program).key("k").text(std::string(1, s.kind));
  if (s.kind != 'a') j.key("v").num(s.value, isfinite(s.value) ? decimals(s.value) : 0);
  if (s.kind == 'c') {
    j.key("o").open('[');
    for (float o : s.options) j.num(o, decimals(o));
    j.close(']');
  }
  if (s.kind == 'n') {
    j.key("r").open('[').num(s.min, d).num(s.max, d).num(s.step, d).close(']');
    if (isfinite(s.off)) j.key("off").num(s.off, decimals(s.off));
  }
  j.close('}');
}

// ---------- the wire and the language spoken on it ----------

struct Line {
  virtual ~Line() {}
  virtual void baud(uint32_t rate) = 0;
  // Sends, then reads up to the CR (which is left out) or, for Modbus, until the line falls silent.
  virtual std::string exchange(const std::string& out, bool untilCr, uint32_t timeoutMs) = 0;
  virtual void pause(uint32_t ms) = 0;
  // The last reply to each question, for the report in the app.
  virtual void remember(const std::string& question, const std::string& reply) { (void)question; (void)reply; }
};

enum class Answer {
  Done,     // read back: the inverter has the new value
  Sent,     // accepted, but the inverter has no way to read it back
  Refused,  // the inverter said no
  Ignored,  // read back: the old value is still there
  Unclear,  // no usable reply
  Unknown,  // this inverter does not have it
};

struct Driver {
  virtual ~Driver() {}
  virtual const char* name() const = 0;
  virtual bool detect(Line& line) = 0;                       // only asks, never sets
  virtual bool live(Line& line, Live& out) = 0;
  virtual bool status(Line& line, Status& out) = 0;
  virtual void info(Line& line, Info& out, const struct tm* today) = 0;
  virtual bool settings(Line& line, Settings& out) = 0;      // reads everything that can be changed
  // Sends one checked value and reads it back. out: all settings as they are afterwards.
  virtual Answer set(Line& line, const std::string& id, float value, Settings& out) = 0;
  virtual bool clock(Line& line, struct tm& out) { (void)line; (void)out; return false; }
  virtual bool setClock(Line& line, const struct tm& t) { (void)line; (void)t; return false; }
};

// ---------- shared by PI30 and PI18 ----------

namespace pi {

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

inline std::string withCrc(const std::string& text) {
  uint16_t c = crc(text);
  return text + (char)(c >> 8) + (char)(c & 0xFF);
}

// raw: everything received before the CR. Finds the frame that begins with start and ends with a right CRC.
inline bool unframe(const std::string& raw, char start, std::string& out) {
  if (raw.size() < 4) return false;
  uint16_t got = (uint16_t)(uint8_t)raw[raw.size() - 2] << 8 | (uint8_t)raw[raw.size() - 1];
  for (size_t at = raw.find(start); at != std::string::npos && at + 3 < raw.size(); at = raw.find(start, at + 1)) {
    std::string body = raw.substr(at, raw.size() - at - 2);
    if (got == crc(body)) { out = body.substr(1); return true; }
  }
  return false;
}

inline std::vector<std::string> split(const std::string& s, char by) {
  std::vector<std::string> v;
  std::string cur;
  for (char ch : s) {
    if (ch != by) { cur += ch; continue; }
    if (by != ' ' || !cur.empty()) v.push_back(cur);  // two commas: an empty field; two spaces: nothing
    cur.clear();
  }
  if (by != ' ' || !cur.empty()) v.push_back(cur);
  return v;
}

inline float num(const std::string& s) {
  char* end = nullptr;
  float v = strtof(s.c_str(), &end);
  while (end && *end == ' ') end++;
  return end != s.c_str() && *end == 0 && isfinite(v) ? v : NAN;
}
inline float num(const std::vector<std::string>& f, size_t i) { return i < f.size() ? num(f[i]) : NAN; }

inline std::string fmt(const char* f, double v) {
  char b[40];
  snprintf(b, sizeof b, f, v);
  return b;
}
inline std::string fmt(const char* f, int a) {
  char b[40];
  snprintf(b, sizeof b, f, a);
  return b;
}
inline std::string fmt(const char* f, int a, int c) {
  char b[40];
  snprintf(b, sizeof b, f, a, c);
  return b;
}

inline std::vector<float> amps(const std::vector<std::string>& f) {
  std::vector<float> v;
  for (auto& s : f) {
    float n = num(s);
    if (n >= 1 && n <= 999) v.push_back(n);  // some models fill up with zeros
  }
  return v;
}

}  // namespace pi
