// Pretend inverters. They answer, store and refuse the way the manufacturer's documents describe.
#pragma once
#include "Arduino.h"
#include "Preferences.h"
#include "driver/adc.h"
#include "driver/gpio.h"
#include "esp_flash.h"
#include "esp_sntp.h"
#include "esp_system.h"
#include "../../EcoInverter/model.h"

struct Power {  // what "happens" in the house
  float gridV = 227.2f, gridHz = 50, outV = 230.3f, loadW = 751, loadVA = 829, battV = 54.5f, chargeA = 20, dischargeA = 0, soc = 83, temp = 54;
  float pvW[2] = {879, 1026}, pvV[2] = {323.6f, 327.3f};
  char mode = 'L';
  std::string warn = std::string(36, '0');
  int loadPct() const { return (int)(loadW / 65); }
};

struct Pretend {
  Power p;
  std::vector<std::string> orders;  // everything received that is not a question
  bool deaf = false;                // says ACK but changes nothing
  virtual ~Pretend() {}
  virtual std::string answer(const std::string& in, uint32_t rate) = 0;
};

static std::string text(const char* f, ...) __attribute__((format(printf, 1, 2)));
static std::string text(const char* f, ...) {
  char b[400];
  va_list a;
  va_start(a, f);
  vsnprintf(b, sizeof b, f, a);
  va_end(a);
  return b;
}
static bool starts(const std::string& s, const char* p) { return s.rfind(p, 0) == 0; }
static bool within(float v, float a, float b) { return v >= a - 0.001f && v <= b + 0.001f; }

struct Axpert : Pretend {
  enum Kind { Max2, Old, Twin } kind;
  explicit Axpert(Kind k) : kind(k) {}
  int output = 0, charger = 2, maxTotal = 60, maxGrid = 30, range = 0, type = 2, outV = 230, outHz = 50, mode28 = 0, cv = 0, logic = 0, discharge = 0, balance = 1, pvOk = 0;
  float toGrid = 46, toBatt = 54, cutoff = 44, bulk = 56.4f, flt = 54;
  std::map<char, bool> flags = {{'a', true}, {'k', true}, {'x', true}, {'y', true}, {'z', true}, {'b', false}, {'u', false}, {'v', false}};
  int eq = 0, eqMin = 60, eqDays = 30, eqMax = 120, eqNow = 0;
  float eqV = 58.4f;
  int led = 1, ledSpeed = 1, ledEffect = 3, ledBright = 1, ledShows = 4;  // ledShows -1: the lights of the MAX, which has other numbers
  int l2 = 1, l2Min = 999, l2Pct = 0, l2From = 0, l2To = 23, pctGrid = 10, pctBatt = 80, pctCut = 5;
  float l2V = 42;
  std::string clock = "20261227143000";
  double solarWh = 5230123, loadWh = 4110456;

  std::string question(const std::string& c) {
    if (c == "QPI") return "PI30";
    if (c == "QMOD") return std::string(1, p.mode);
    if (c == "QPIWS") return kind == Old ? p.warn.substr(0, 32) : p.warn;
    if (c == "QPIGS") {
      std::string s = text("%05.1f %04.1f %05.1f %04.1f %04d %04d %03d 447 %05.2f %03d %03d %04d %04.1f %05.1f %05.2f %05d 00010110", p.gridV, p.gridHz, p.outV,
                           (float)outHz, (int)p.loadVA, (int)p.loadW, p.loadPct(), p.battV, (int)p.chargeA, (int)p.soc, (int)p.temp,
                           kind == Old ? p.pvW[0] / p.battV : p.pvW[0] / fmaxf(1, p.pvV[0]), p.pvV[0], p.battV, (int)p.dischargeA);
      return kind == Old ? s : s + text(" 00 00 %05d 010 0 00 0000", (int)p.pvW[0]);
    }
    if (c == "QPIRI") {
      std::string s = text("230.0 28.2 %05.1f %04.1f 28.2 6500 6500 48.0 %04.1f %04.1f %04.1f %04.1f %d %03d %03d %d %d %d 9 01 0 %d %04.1f %d %d", (float)outV,
                           (float)outHz, toGrid, cutoff, bulk, flt, type, maxGrid, maxTotal, range, output, charger, mode28, toBatt, pvOk, balance);
      return kind == Old ? s : s + text(" %03d %d %03d", cv, logic, discharge);
    }
    if (c == "QFLAG") {
      std::string on = "E", off = "D";
      for (auto& f : flags) (f.second ? on : off) += f.first;
      return on + off;
    }
    if (c == "QMCHGCR") return kind == Max2 ? "010 020 030 040 050 060 070 080 090 100 110 120" : "010 020 030 040 050 060";
    if (c == "QMUCHGCR") return "002 010 020 030 040 050 060";
    if (c == "QID") return "92932105105335";
    if (c == "QVFW") return "VERFW:00123.01";
    if (kind == Old) return "NAK";
    if (c == "QPIGS2") return text("%04.1f %05.1f %05d ", p.pvW[1] / fmaxf(1, p.pvV[1]), p.pvV[1], (int)p.pvW[1]);
    if (c == "QSID") return "1492932105105335005535";
    if (c == "QMN") return "MAX2-6500";
    if (c == "QBEQI") return text("%d %03d %03d 080 021 %05.2f 224 %03d %d 0234", eq, eqMin, eqDays, eqV, eqMax, eqNow);
    if (c == "QLED") return text("%d %d %d %d %d 148000211255255255000255255", led, ledSpeed, ledEffect, ledBright, maxLights() ? 3 : ledShows);
    if (c == "QT") return clock;
    if (c == "QET") return text("%08.0f", solarWh);
    if (c == "QLT") return text("%08.0f", loadWh);
    if (c == "QDOP" && kind == Twin)
      return text("%d %d 0 0 03.2 %04.1f %03d 00 %03d %03d %03d %03d %02d %02d", l2, l2 ? 3 : 2, l2V, l2Min, pctGrid, pctBatt, pctCut, l2Pct, l2From, l2To);
    return "NAK";
  }

  bool maxLights() const { return ledShows < 0; }

  // Returns whether the value is taken.
  bool order(const std::string& c) {
    auto tail = [&c](size_t n) { return (float)atof(c.substr(c.size() - std::min(n, c.size())).c_str()); };
    int d2 = (int)tail(2), d1 = c.back() - '0';
    auto put = [this](int& to, int v, bool ok) { if (ok && !deaf) to = v; return ok; };
    auto putF = [this](float& to, float v, bool ok) { if (ok && !deaf) to = v; return ok; };
    if (c.size() == 3 && (starts(c, "PE") || starts(c, "PD"))) {
      if (!flags.count(c[2])) return false;  // capital letters are not known either
      if (!deaf) flags[c[2]] = c[1] == 'E';
      return true;
    }
    if (c == "PF") { if (!deaf) { auto keep = orders; Power q = p; *this = Axpert(kind); orders = keep; p = q; type = 0; } return true; }
    if (starts(c, "POPM")) return put(mode28, d2, p.mode == 'S');  // only in standby
    if (starts(c, "POPLG")) return put(logic, d2, kind != Old && within(d2, 0, 2));
    if (starts(c, "POPV")) return false;
    if (starts(c, "POP")) return put(output, d2, within(d2, 0, 2));
    if (starts(c, "PCP")) return put(charger, d2, within(d2, 1, 3));
    if (starts(c, "PGR")) return put(range, d2, within(d2, 0, 1));
    if (starts(c, "PBTX")) return false;
    if (starts(c, "PBT")) return put(type, d2, d2 <= (kind == Old ? 2 : 9) && d2 != 4 && d2 != 7);
    if (starts(c, "MNCHGC")) return kind != Old && c.size() == 10 && put(maxTotal, (int)tail(3), c[6] == '0' && within(tail(3), 10, 120));
    if (starts(c, "MCHGC")) return c.size() == 8 && put(maxTotal, d2, c[5] == '0' && within(d2, 10, 60));
    if (starts(c, "MUCHGC")) return c.size() == 9 && put(maxGrid, (int)tail(3), within(tail(3), 2, 60));
    if (c == "F50" || c == "F60") return put(outHz, d2, true);
    if (c == "V220" || c == "V230" || c == "V240") return put(outV, (int)tail(3), true);
    if (starts(c, "PBCV")) return c.size() == 8 && putF(toGrid, tail(4), within(tail(4), 44, 51));
    if (starts(c, "PBDV")) return c.size() == 8 && putF(toBatt, tail(4), tail(4) == 0 || within(tail(4), 48, 58));
    if (starts(c, "PSDV")) return c.size() == 8 && putF(cutoff, tail(4), type == 2 && within(tail(4), 42, 48));
    if (starts(c, "PCVV")) return c.size() == 8 && putF(bulk, tail(4), type == 2 && within(tail(4), 48, 62) && tail(4) >= flt);
    if (starts(c, "PBFT")) return c.size() == 8 && putF(flt, tail(4), type == 2 && within(tail(4), 48, 62) && tail(4) <= bulk);
    if (starts(c, "PSPB")) return put(balance, d1, within(d1, 0, 1));
    if (starts(c, "PPVOKC")) return put(pvOk, d1, within(d1, 0, 1));
    if (kind == Old) return false;
    if (c == "RTEY") { solarWh = loadWh = 0; return true; }
    if (c == "RTDL" || starts(c, "PDL")) return true;
    if (starts(c, "DAT")) { if (c.size() != 15) return false; clock = "20" + c.substr(3); return true; }
    if (starts(c, "PCVT")) return put(cv, (int)tail(3), within(tail(3), 0, 900));
    if (starts(c, "PBATMAXDISC")) return put(discharge, (int)tail(3), tail(3) == 0 || within(tail(3), 30, 150));
    if (starts(c, "PBEQE")) return put(eq, d1, type == 1 || type == 2);
    if (starts(c, "PBEQV")) return c.size() == 10 && putF(eqV, tail(5), within(tail(5), 48, 62));
    if (starts(c, "PBEQOT")) return put(eqMax, (int)tail(3), within(tail(3), 5, 900));
    if (starts(c, "PBEQT")) return put(eqMin, (int)tail(3), within(tail(3), 5, 900));
    if (starts(c, "PBEQP")) return put(eqDays, (int)tail(3), within(tail(3), 0, 90));
    if (starts(c, "PBEQA")) return put(eqNow, d1, eq == 1);
    if (starts(c, "PLEDE")) return put(led, d1, within(d1, 0, 1));
    if (starts(c, "PLEDS")) return put(ledSpeed, d1, within(d1, 0, 2));
    if (starts(c, "PLEDB")) return put(ledBright, d1, maxLights() ? within(d1, 1, 9) : within(d1, 0, 2));
    if (starts(c, "PLEDM")) return put(ledEffect, d1, within(d1, 0, 3) && !(maxLights() && d1 == 1));
    if (starts(c, "PLEDD")) return put(ledShows, d1, !maxLights() && within(d1, 0, 4));
    if (kind != Twin) return false;
    if (starts(c, "PBCC")) return put(pctGrid, (int)tail(3), within(tail(3), 5, 95));
    if (starts(c, "PBDC")) return put(pctBatt, (int)tail(3), within(tail(3), 10, 100));
    if (starts(c, "PSDC")) return put(pctCut, (int)tail(3), within(tail(3), 0, 90));
    if (starts(c, "PTOPVC")) return put(l2Pct, (int)tail(3), within(tail(3), 0, 95));
    if (starts(c, "PTOPV")) return putF(l2V, tail(4), within(tail(4), 42, 60));
    if (starts(c, "PTOPD")) return put(l2Min, (int)tail(3), tail(3) == 999 || within(tail(3), 0, 990));
    if (starts(c, "PTOPE")) return put(l2, d1 & 1, within(d1, 0, 3));
    if (starts(c, "PTOPS")) { if (c.size() != 10) return false; if (!deaf) { l2From = atoi(c.substr(5, 2).c_str()); l2To = d2; } return true; }
    return false;
  }

  std::string answer(const std::string& in, uint32_t rate) override {
    if (rate != 2400 || in.size() < 4 || in.back() != '\r') return "";
    std::string c = in.substr(0, in.size() - 3);
    if (pi::withCrc(c) + '\r' != in || c[0] == '^' || (unsigned char)c[0] < 32) return "";
    std::string a;
    if (c[0] == 'Q') a = question(c);
    else { orders.push_back(c); a = order(c) ? "ACK" : "NAK"; }
    return pi::withCrc("(" + a) + '\r';
  }
};

struct Infini : Pretend {
  int output = 0, charger = 1, maxTotal = 60, maxGrid = 30, range = 0, type = 2, solarPrio = 0, out28 = 0, lineDir = 1;
  int outV = 2300, outHz = 500, toGrid = 460, toBatt = 540, cutoff = 420, bulk = 564, flt = 540;
  std::string flags = "110001110";
  bool twin = false;
  int l2 = 1, pct[4] = {5, 10, 80, 20};
  std::string chargeHours = "0000,0000", loadHours = "0000,0000", clock = "20261227143000", lights = "1,1,3,1,4";

  std::string question(const std::string& c) {
    if (c == "PI") return "18";
    if (c == "T") return clock;
    if (c == "ET") return "05230123";
    if (c == "ID") return "1492932105105335000000";
    if (c == "VFW") return "05220,00000,00000";
    if (c == "GMN") return twin ? "09" : "04";
    if (c == "MOD") return text("%02d", p.mode == 'L' ? 5 : p.mode == 'B' ? 3 : p.mode == 'F' ? 4 : p.mode == 'Y' ? 2 : 1);
    if (c == "FWS") return p.mode == 'F' ? "07,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0" : "00,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0";
    if (c == "FLAG") { std::string s; for (char f : flags) s += std::string(s.empty() ? "" : ",") + f; return s; }
    if (c == "MCHGCR") return "010,020,030,040,050,060,070,080,090,100";
    if (c == "MUCHGCR") return "002,010,020,030,040,050,060";
    if (c == "GS")
      return text("%04d,%03d,%04d,%03d,%04d,%04d,%03d,%03d,000,000,%03d,%03d,%03d,%03d,000,000,%04d,%04d,%04d,%04d,0,2,2,1,%d,1,%d,0", (int)roundf(p.gridV * 10),
                  (int)(p.gridHz * 10), (int)roundf(p.outV * 10), 499, (int)p.loadVA, (int)p.loadW, p.loadPct(), (int)roundf(p.battV * 10), (int)p.dischargeA,
                  (int)p.chargeA, (int)p.soc, (int)p.temp, (int)p.pvW[0], (int)p.pvW[1], (int)roundf(p.pvV[0] * 10), (int)roundf(p.pvV[1] * 10),
                  p.chargeA > 0 ? 1 : 2, p.gridV > 90 && p.mode == 'L' ? lineDir : 0);
    if (c == "PIRI")
      return text("2300,217,%04d,%03d,217,5000,5000,480,%03d,%03d,%03d,%03d,%03d,%d,%03d,%03d,%d,%d,%d,9,1,0,%d,%d,1,00", outV, outHz, toGrid, toBatt, cutoff, bulk,
                  flt, type, maxGrid, maxTotal, range, output, charger, out28, solarPrio);
    if (c == "ACCT") return chargeHours;
    if (c == "ACLT") return loadHours;
    if (twin && c == "TWIN") return text("420,000,0000,0000,%d", l2);
    if (twin && c == "LED") return lights + ",000128128,255000000,000000255,0";
    if (twin && c == "BSC") return text("%03d,%03d,%03d,%03d", pct[0], pct[1], pct[2], pct[3]);
    return "";
  }
  bool order(const std::string& c) {
    if (deaf) return true;
    int last = c.back() - '0', n3 = atoi(c.substr(c.size() < 3 ? 0 : c.size() - 3).c_str());
    auto put = [](int& to, int v, bool ok) { if (ok) to = v; return ok; };
    if (c.size() == 3 && c[0] == 'P' && (c[1] == 'E' || c[1] == 'D') && c[2] >= 'A' && c[2] <= 'I') { flags[c[2] - 'A'] = c[1] == 'E' ? '1' : '0'; return true; }
    if (c == "CLE" || c == "PF") return true;
    if (starts(c, "POPM0,")) return put(out28, last, p.mode == 'S');
    if (starts(c, "POP")) return put(output, last, within(last, 0, 1));
    if (starts(c, "PCP0,")) return put(charger, last, within(last, 0, 2));
    if (starts(c, "PSP")) return put(solarPrio, last, within(last, 0, 1));
    if (starts(c, "PGR")) return put(range, last, within(last, 0, 1));
    if (starts(c, "PBT")) return put(type, last, last != 4 && last != 7);
    if (starts(c, "MCHGC0,")) return put(maxTotal, n3, within(n3, 10, 100));
    if (starts(c, "MUCHGC0,")) return put(maxGrid, n3, within(n3, 2, 60));
    if (c == "F50" || c == "F60") { outHz = atoi(c.c_str() + 1) * 10; return true; }
    if (c[0] == 'V' && c.size() == 5) { outV = atoi(c.c_str() + 1); return true; }
    int a = 0, b = 0;
    if (sscanf(c.c_str(), "BUCD%d,%d", &a, &b) == 2) { if (c.size() != 11 || !within(a, 440, 510) || !(b == 0 || within(b, 480, 580))) return false; toGrid = a; toBatt = b; return true; }
    if (sscanf(c.c_str(), "MCHGV%d,%d", &a, &b) == 2) { if (type != 2 || a < b || !within(a, 480, 610) || !within(b, 480, 610)) return false; bulk = a; flt = b; return true; }
    if (starts(c, "PSDV")) return put(cutoff, n3, type == 2 && within(n3, 400, 520));
    if (starts(c, "DAT")) { clock = "20" + c.substr(3); return c.size() == 15; }
    if (starts(c, "ACCT")) { chargeHours = c.substr(4); return c.size() == 13; }
    if (starts(c, "ACLT")) { loadHours = c.substr(4); return c.size() == 13; }
    if (!twin) return false;
    if (starts(c, "LED") && c.size() == 5) {
      size_t at = std::string("ESMBD").find(c[3]);
      if (at > 4 || !within(last, 0, "12324"[at] - '0')) return false;
      lights[at * 2] = c[4];
      return true;
    }
    if (starts(c, "PSDS2")) return put(pct[3], n3, within(n3, 5, 95));
    if (starts(c, "PSDS")) return put(pct[0], n3, within(n3, 5, 80));
    if (starts(c, "PBCS")) return put(pct[1], n3, within(n3, 5, 95));
    if (starts(c, "PBDS")) return put(pct[2], n3, within(n3, 10, 100));
    return false;
  }
  std::string answer(const std::string& in, uint32_t rate) override {
    if (rate != 2400 || in.size() < 9 || in[0] != '^' || in.back() != '\r') return "";
    if (pi::withCrc(in.substr(0, in.size() - 3)) + '\r' != in || atoi(in.substr(2, 3).c_str()) != (int)in.size() - 5) return "";
    std::string c = in.substr(5, in.size() - 8);
    if (in[1] == 'P') {
      std::string a = question(c);
      return a.empty() ? pi::withCrc("^0") + '\r' : pi::withCrc(text("^D%03d", (int)a.size() + 3) + a) + '\r';
    }
    orders.push_back(c);
    return pi::withCrc(order(c) ? "^1" : "^0") + '\r';
  }
};

struct Registers : Pretend {  // Modbus
  std::map<int, int> r;
  explicit Registers(bool wide = true) {
    if (wide) r[184] = 1;
    int first[] = {0, 1, 0, 3, 0, 1, 1, 0, 1, 1, 0};  // 300 to 310
    for (int i = 0; i < 11; i++) r[300 + i] = first[i];
    for (auto& x : std::map<int, int>{{313, 0}, {320, 2300}, {321, 5000}, {323, 640}, {324, 564}, {325, 540}, {326, 540}, {327, 460}, {328, 0}, {329, 420},
                                      {331, 2}, {332, 600}, {333, 300}, {334, 584}, {335, 60}, {336, 120}, {337, 30}, {643, 6200}}) r[x.first] = x.second;
    if (wide) for (auto& x : std::map<int, int>{{322, 2}, {330, 0}, {338, 1}, {341, 20}, {342, 80}, {343, 10}, {351, 150}}) r[x.first] = x.second;
  }
  uint32_t fault = 0, warn = 0;
  void live() {
    auto s16 = [](float v) { return (int)(uint16_t)(int16_t)lroundf(v); };
    r[201] = p.mode == 'L' ? 2 : p.mode == 'B' ? 3 : p.mode == 'F' ? 6 : 1;
    float batt = p.battV * (p.chargeA - p.dischargeA), grid = p.mode == 'L' ? p.loadW + batt - p.pvW[0] : 0;
    for (auto& x : std::map<int, int>{{202, s16(p.gridV * 10)}, {203, s16(p.gridHz * 100)}, {204, s16(grid)}, {210, s16(p.outV * 10)}, {212, 5000}, {213, s16(p.loadW)},
                                      {214, s16(p.loadVA)}, {215, s16(p.battV * 10)}, {219, s16(p.pvV[0] * 10)}, {223, s16(p.pvW[0])}, {225, p.loadPct()},
                                      {226, s16(p.temp)}, {227, 40}, {229, s16(p.soc)}, {232, s16((p.chargeA - p.dischargeA) * 10)}}) r[x.first] = x.second;
    r[100] = fault >> 16; r[101] = fault & 0xFFFF; r[108] = warn >> 16; r[109] = warn & 0xFFFF;
  }
  static std::string withCrc(std::string s) {
    uint16_t c = 0xFFFF;
    for (unsigned char ch : s) { c ^= ch; for (int i = 0; i < 8; i++) c = c & 1 ? c >> 1 ^ 0xA001 : c >> 1; }
    return s + (char)(c & 0xFF) + (char)(c >> 8);
  }
  std::string answer(const std::string& in, uint32_t rate) override {
    if (rate != 9600 || in.size() < 8 || in[0] != 1 || withCrc(in.substr(0, in.size() - 2)) != in) return "";
    int start = (uint8_t)in[2] << 8 | (uint8_t)in[3], count = (uint8_t)in[4] << 8 | (uint8_t)in[5];
    live();
    std::string o = in.substr(0, 2);
    if (in[1] == 3) {
      o += (char)(count * 2);
      for (int i = 0; i < count; i++) { int v = r.count(start + i) ? r[start + i] : 0; o += (char)(v >> 8); o += (char)v; }
      return withCrc(o);
    }
    if (in[1] != 0x10 || count != 1 || in.size() != 11) return "";
    int v = (uint8_t)in[7] << 8 | (uint8_t)in[8];
    orders.push_back(std::to_string(start) + "=" + std::to_string(v));
    bool ok = start == 425 || (start >= 300 && start <= 351 && r.count(start));
    if (start == 300 && p.mode != 'S') return withCrc(std::string("\x01\x90\x07", 3));
    if ((start == 332 || start == 333) && v > 1200) ok = false;
    if (start == 324 && v < r[325]) ok = false;
    if (start == 325 && v > r[324]) ok = false;
    if (!ok) return withCrc(std::string("\x01\x90\x03", 3));
    if (!deaf) r[start] = v;
    return withCrc(in.substr(0, 6));
  }
};

// ---------- the wires ----------

static Pretend* inverter = nullptr;  // nullptr: switched off
// d direct with the resistor, b MAX3232 board, 1 only the sending wire, n nothing. Wrong: 2 only the listening wire, behind the
// resistor, r a resistor in both, + a supply of 12 V behind the resistor
static char simWires = 'd';
static int simSender = 32;           // the ESP32 pin with the wire that has the resistor (or with the board's output)
// Volts: the sending wire at rest, the ESP32's limit between low and high (somewhere from 0.83 to 2.47), hum from the mains.
// Kiloohms: the resistor, the inverter's input, the ESP32's pull-ups. And how much the ESP32's meter is wrong.
static float simRests, simThreshold, simHum, simResistor, simInput, simPullK, simMeter;
static void simUsual() { simRests = -9; simThreshold = 1.65f; simHum = 0; simResistor = 47; simInput = 5; simPullK = 45; simMeter = 1; }
static const bool simStarted = (simUsual(), true);
static bool simOff = false;          // without power the sending wire has no voltage
static bool simBoot = false;         // BOOT button held
static std::map<int, int> simPull;

void pinMode(int pin, int mode) { simPull[pin] = mode; }
void gpio_set_pull_mode(gpio_num_t pin, gpio_pull_mode_t mode) { simPull[pin] = mode; }
static bool simOnPin(int pin, float& v, float& r) {  // what hangs on it: a voltage behind kiloohms
  bool first = pin == simSender;
  v = 0; r = -1;
  if (first && strchr("d1r", simWires)) { v = simOff ? 0 : simRests; r = simResistor + 0.3f; }
  if (first && simWires == '+') { v = 12; r = simResistor; }
  if (first && simWires == 'b') { v = 3.3f; r = 0.1f; }
  if ((first && simWires == '2') || (!first && simWires == 'r')) r = simResistor + simInput;
  if (!first && simWires == 'd') r = simInput;
  return r >= 0;
}
static float simVolts(int pin) {
  float v, r;
  simOnPin(pin, v, r);
  int pull = simPull[pin];
  bool pulled = pull == INPUT_PULLUP || pull == INPUT_PULLDOWN;
  float up = pull == INPUT_PULLUP ? 3.3f : 0, at = r < 0 ? up : pulled ? (v * simPullK + up * r) / (r + simPullK) : v;
  if (pulled) at += simHum * sinf(millis() * 0.314f);  // 50 Hz
  return fmaxf(-0.5f, fminf(3.8f, at));  // the pin's own protection
}
int digitalRead(int pin) { return pin == 0 ? !simBoot : simVolts(pin) > simThreshold; }
int adc1_get_raw(adc1_channel_t pin) { return (int)fmaxf(0, fminf(4095, (simVolts(pin) * 1000 - 142) / 0.806f * simMeter)); }
int analogRead(int pin) { simPull[pin] = INPUT; return adc1_get_raw(pin); }
void SimUart::write(const uint8_t* d, size_t n) {
  float v, r;
  if (rx >= 0 && !simOnPin(rx, v, r) && simPull[rx] == GPIO_FLOATING) in.insert(in.end(), {'\x80', '\xFE', '\x00', '\x7E'});  // such a pin catches the hum of the mains
  if (!inverter || !strchr("db", simWires) || turned != (simWires == 'd') || rx != simSender || tx != 65 - simSender) return;
  for (char c : inverter->answer(std::string((const char*)d, n), rate)) in.push_back(c);
}

// ---------- the parts of the pretend ESP32 ----------

SimLog Serial;
SimUart Serial2;
SimEsp ESP;
SimStore simStore;
SimFlash simFlash;
esp_flash_t simChip = {4 << 20};
esp_reset_reason_t simReset = ESP_RST_POWERON;
sntp_sync_time_cb_t simSynced = nullptr;
#ifndef SIM_THREADS
bool simPaced = false;
int simHeld = 0;
std::function<void()> simMeanwhile;
#endif
