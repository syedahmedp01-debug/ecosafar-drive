// Modbus (SMG II type inverters: Easun, Anenji, PowMr and their copies). RS232, 9600 baud, address 1.
// Registers follow the "SMG RS232 Communication Protocol V1.0" and "Anenji RS232" documents.
#pragma once
#include "model.h"

class Smg : public Driver {
 public:
  const char* name() const override { return "Modbus"; }

  bool detect(Line& line) override {
    *this = Smg();
    line.baud(9600);
    std::vector<uint16_t> r;
    return read(line, 201, 1, r, 1) && r[0] <= 6;
  }

  bool live(Line& line, Live& out) override {
    std::vector<uint16_t> r;
    if (!read(line, 201, 34, r)) return false;
    out = parseLive(r);
    return true;
  }

  static Live parseLive(const std::vector<uint16_t>& r) {  // registers 201 to 234
    auto at = [&r](int reg) { return (float)(int16_t)r[reg - 201]; };
    Live l;
    static const char modes[] = {'P', 'S', 'L', 'B', 'Y', 'C', 'F'};
    l.mode = r[0] <= 6 ? modes[r[0]] : '?';
    l.gridV = at(202) / 10; l.gridHz = at(203) / 100; l.gridW = at(204); l.gridMeasured = true;
    l.outV = at(210) / 10; l.outHz = at(212) / 100; l.loadW = at(213); l.loadVA = at(214); l.loadPct = at(225);
    l.battV = at(215) / 10; l.battPct = at(229); l.tempC = fmaxf(at(226), at(227));
    float amps = at(232) / 10;
    l.chargeA = fmaxf(0, amps); l.dischargeA = fmaxf(0, -amps);
    l.pvV[0] = at(219) / 10; l.pvW[0] = at(223);
    return l;
  }

  bool status(Line& line, Status& out) override {
    std::vector<uint16_t> f, w;
    if (!read(line, 100, 2, f) || !read(line, 108, 2, w)) return false;
    uint32_t fault = (uint32_t)f[0] << 16 | f[1], warn = (uint32_t)w[0] << 16 | w[1];
    out = Status();
    for (int i = 1; i < 32 && !out.fault; i++) if (fault >> i & 1) out.fault = 100 + i;  // own fault list, the app adds 100
    static const char* const codes[] = {nullptr, "gridWave", nullptr, nullptr, "gridHz", "gridHz", nullptr, "hot", "battLow", "battOpen",
                                        "overload", "equalizing", "battEmpty", "powerLimit", "fan", nullptr, "parallel", "parallel", "parallel"};
    for (size_t i = 0; i < sizeof codes / sizeof *codes; i++) if ((warn >> i & 1) && codes[i]) out.warnings.push_back(codes[i]);
    return true;
  }

  void info(Line& line, Info& out, const struct tm*) override {
    std::vector<uint16_t> r;
    if (out.serial.empty() && read(line, 186, 12, r)) out.serial = letters(r);
    if (out.firmware.empty() && read(line, 626, 8, r)) out.firmware = letters(r);
    if (read(line, 643, 1, r)) out.ratedW = r[0];
    out.battNominal = nominal;
  }

  bool settings(Line& line, Settings& out) override {
    static const int blocks[][2] = {{300, 11}, {313, 1}, {320, 2}, {323, 5}, {329, 1}, {331, 7}};
    static const int extra[][2] = {{322, 1}, {330, 1}, {338, 1}, {341, 3}, {351, 1}};
    std::vector<uint16_t> r;
    if (!known) {
      wide = read(line, 184, 1, r) && r[0] == 1;  // the longer register list
      if (read(line, 215, 1, r)) nominal = r[0] > 360 ? 48 : r[0] > 180 ? 24 : 12;
      known = true;
    }
    for (auto& b : blocks) if (!load(line, b[0], b[1]) && b[0] == 300) return false;
    if (wide) for (auto& b : extra) load(line, b[0], b[1]);
    out = build();
    return true;
  }

  Answer set(Line& line, const std::string& id, float v, Settings& out) override {
    int reg = registerOf(id);
    if (!reg) return Answer::Unknown;
    int scale = scaleOf(reg);
    int raw = id == "battType" && v > 20 ? (int)lroundf(v) - 18 : (int)lroundf(v * scale);
    std::string out10;
    for (int b : {1, 0x10, reg >> 8, reg & 0xFF, 0, 1, 2, raw >> 8 & 0xFF, raw & 0xFF}) out10 += (char)b;
    std::string reply = line.exchange(withCrc(out10), false, 1000);
    bool good = checked(reply), refused = good && (uint8_t)reply[1] == 0x90;
    line.remember("W" + std::to_string(reg) + "=" + std::to_string(raw), reply);
    if (reg == 425) return refused ? Answer::Refused : good ? Answer::Sent : Answer::Unclear;
    bool readBack = false;
    for (int i = 0; i < 4 && !(refused && readBack); i++) {
      line.pause(400);
      if (!load(line, reg, 1)) continue;
      readBack = true;
      out = build();
      if (values[reg] == raw) return Answer::Done;
    }
    return refused ? Answer::Refused : readBack ? Answer::Ignored : Answer::Unclear;
  }

  static uint16_t crc(const std::string& s) {
    uint16_t c = 0xFFFF;
    for (unsigned char ch : s) {
      c ^= ch;
      for (int i = 0; i < 8; i++) c = c & 1 ? c >> 1 ^ 0xA001 : c >> 1;
    }
    return c;
  }
  static std::string withCrc(const std::string& s) {
    uint16_t c = crc(s);
    return s + (char)(c & 0xFF) + (char)(c >> 8);
  }
  static bool checked(const std::string& s) {
    return s.size() >= 5 && s[0] == 1 && withCrc(s.substr(0, s.size() - 2)) == s;
  }

 private:
  bool known = false, wide = false;
  float nominal = 48;
  struct Values {  // settings registers 300 to 351
    int32_t v[52];
    Values() { for (auto& x : v) x = -1; }
    int32_t& operator[](int reg) { return v[reg - 300]; }
    int32_t operator[](int reg) const { return v[reg - 300]; }
  } values;

  bool read(Line& line, int start, int count, std::vector<uint16_t>& out, int tries = 2) {
    std::string q;
    for (int b : {1, 3, start >> 8, start & 0xFF, 0, count}) q += (char)b;
    for (int i = 0; i < tries; i++) {
      std::string a = line.exchange(withCrc(q), false, 1000);
      line.remember("R" + std::to_string(start) + "+" + std::to_string(count), a);
      if (!checked(a)) continue;
      if ((uint8_t)a[1] != 3 || a.size() != (size_t)count * 2 + 5) return false;
      out.clear();
      for (int k = 0; k < count; k++) out.push_back((uint16_t)(uint8_t)a[3 + k * 2] << 8 | (uint8_t)a[4 + k * 2]);
      return true;
    }
    return false;
  }
  bool load(Line& line, int start, int count) {
    std::vector<uint16_t> r;
    if (!read(line, start, count, r)) return false;
    for (int i = 0; i < count; i++) values[start + i] = r[i];
    return true;
  }
  static std::string letters(const std::vector<uint16_t>& r) {
    std::string s;
    for (uint16_t x : r) for (int c : {x >> 8, x & 0xFF}) if (c > 32 && c < 127) s += (char)c;
    return s;
  }

  static int scaleOf(int reg) {
    if (reg == 321) return 100;
    return reg == 320 || (reg >= 323 && reg <= 329) || (reg >= 332 && reg <= 334) ? 10 : 1;
  }
  static int registerOf(const std::string& id) {
    static const struct { const char* id; int reg; } map[] = {
      {"outMode", 300}, {"output", 301}, {"inputRange", 302}, {"buzzerMode", 303}, {"backlight", 305}, {"screenHome", 306}, {"powerSave", 307},
      {"restartLoad", 308}, {"restartHot", 309}, {"bypass", 310}, {"equalize", 313}, {"outV", 320}, {"outHz", 321}, {"battType", 322},
      {"battHighV", 323}, {"bulkV", 324}, {"floatV", 325}, {"toBattV", 326}, {"toGridV", 327}, {"cutoffV", 329}, {"bulkMin", 330},
      {"charger", 331}, {"maxCharge", 332}, {"maxGridCharge", 333}, {"equalizeV", 334}, {"equalizeMin", 335}, {"equalizeMax", 336},
      {"equalizeDays", 337}, {"autoOutput", 338}, {"toGridPct", 341}, {"toBattPct", 342}, {"cutoffPct", 343}, {"maxDischarge", 351}, {"equalizeNow", 425}};
    for (auto& m : map) if (id == m.id) return m.reg;
    return 0;
  }

  // The program numbers differ between the sellers of these inverters, so none are given.
  Settings build() const {
    Settings v;
    const float n = nominal / 12;
    auto has = [this](int reg) { return values[reg] >= 0; };
    auto val = [this](int reg) { return (float)values[reg] / scaleOf(reg); };
    auto toggle = [&](const char* id, int reg) { if (has(reg)) v.push_back(onOff(id, 0, val(reg))); };
    if (has(301)) v.push_back(choice("output", 0, val(301), wide ? std::vector<float>{0, 1, 2, 3} : std::vector<float>{0, 1, 2}));
    if (has(332)) v.push_back(choice("maxCharge", 0, val(332), range(10, 200, 10)));
    if (has(333)) {
      auto o = range(10, 150, 10);
      o.insert(o.begin(), 2);
      v.push_back(choice("maxGridCharge", 0, val(333), o));
    }
    if (has(302)) v.push_back(choice("inputRange", 0, val(302), {0, 1}));
    if (has(322)) v.push_back(choice("battType", 0, values[322] > 2 ? values[322] + 18 : values[322], {0, 1, 2, 21, 22, 23, 24}));
    if (has(331)) v.push_back(choice("charger", 0, val(331), {0, 1, 2, 3}));
    if (has(320)) v.push_back(choice("outV", 0, val(320), {220, 230, 240}));
    if (has(321)) v.push_back(choice("outHz", 0, val(321), {50, 60}));
    if (has(327)) v.push_back(number("toGridV", 0, val(327), 10 * n, 14.5f * n, 0.1f));
    if (has(326)) v.push_back(number("toBattV", 0, val(326), 11 * n, 16 * n, 0.1f, 0));
    if (has(341)) v.push_back(number("toGridPct", 0, val(341), 20, 50, 1));
    if (has(342)) v.push_back(number("toBattPct", 0, val(342), 60, 100, 1));
    if (has(343)) v.push_back(number("cutoffPct", 0, val(343), 3, 30, 1));
    if (has(324)) v.push_back(number("bulkV", 0, val(324), 12 * n, 16 * n, 0.1f));
    if (has(325)) v.push_back(number("floatV", 0, val(325), 12 * n, 16 * n, 0.1f));
    if (has(329)) v.push_back(number("cutoffV", 0, val(329), 10 * n, 13.5f * n, 0.1f));
    if (has(323)) v.push_back(number("battHighV", 0, val(323), 13 * n, 16.5f * n, 0.1f));
    if (has(330)) v.push_back(number("bulkMin", 0, val(330), 1, 900, 1, 0));
    if (has(351)) v.push_back(number("maxDischarge", 0, val(351), 10, 300, 1, 0));
    toggle("equalize", 313);
    if (has(334)) v.push_back(number("equalizeV", 0, val(334), 12 * n, 16 * n, 0.1f));
    if (has(335)) v.push_back(number("equalizeMin", 0, val(335), 0, 900, 1));
    if (has(336)) v.push_back(number("equalizeMax", 0, val(336), 0, 900, 1));
    if (has(337)) v.push_back(number("equalizeDays", 0, val(337), 1, 90, 1));
    if (wide) v.push_back(action("equalizeNow", 0));
    if (has(303)) v.push_back(choice("buzzerMode", 0, val(303), {0, 1, 2, 3}));
    toggle("backlight", 305);
    toggle("screenHome", 306);
    toggle("powerSave", 307);
    toggle("restartLoad", 308);
    toggle("restartHot", 309);
    toggle("bypass", 310);
    if (wide) toggle("autoOutput", 338);
    if (values[300] > 0) v.push_back(choice("outMode", 0, val(300), {0, 1, 2, 3, 4}));
    return v;
  }
};
