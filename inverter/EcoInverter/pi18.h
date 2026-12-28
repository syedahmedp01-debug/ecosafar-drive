// PI18: Voltronic InfiniSolar V family (V, V II, V III, V IV, Twin and their copies). RS232, 2400 baud.
// Commands and fields follow the manufacturer's InfiniSolar V protocol documents of 2017 and 2022.
#pragma once
#include "model.h"

class Pi18 : public Driver {
 public:
  const char* name() const override { return "PI18"; }

  bool detect(Line& line) override {
    *this = Pi18();
    line.baud(2400);
    std::vector<std::string> f;
    return ask(line, "PI", f, 1) && f[0] == "18";
  }

  bool live(Line& line, Live& out) override {
    std::vector<std::string> f;
    Live l;
    if (!ask(line, "GS", f) || !parseLive(f, l)) return false;
    l.mode = ask(line, "MOD", f) ? modeOf((int)pi::num(f[0])) : out.mode;
    if (twin.yes()) l.second = (int)pi::num(second, 4);
    out = l;
    return true;
  }

  bool status(Line& line, Status& out) override {
    std::vector<std::string> f;
    if (!ask(line, "FWS", f) || f.size() < 17) return false;
    out = parseStatus(f);
    return true;
  }

  void info(Line& line, Info& out, const struct tm*) override {
    std::vector<std::string> f;
    if (out.serial.empty() && ask(line, "ID", f) && f[0].size() > 2) out.serial = f[0].substr(2, (size_t)atoi(f[0].substr(0, 2).c_str()));
    if (out.firmware.empty() && ask(line, "VFW", f)) out.firmware = f[0];
    if (out.model.empty() && maybe(line, "GMN", f, modelName)) out.model = modelOf(f[0]);
    if (ask(line, "ET", f)) out.solarTotalWh = pi::num(f[0]);
    out.ratedW = pi::num(rating, 6);
    out.battNominal = pi::num(rating, 7) / 10;
  }

  bool settings(Line& line, Settings& out) override {
    if (!refresh(line, Rating)) return false;
    refresh(line, Flags);
    std::vector<std::string> f;
    if (total.empty() && ask(line, "MCHGCR", f)) total = pi::amps(f);
    if (grid.empty() && ask(line, "MUCHGCR", f)) grid = pi::amps(f);
    refresh(line, Second);
    refresh(line, Percent);
    refresh(line, ChargeHours);
    refresh(line, LoadHours);
    refresh(line, Led);
    out = build();
    return true;
  }

  Answer set(Line& line, const std::string& id, float v, Settings& out) override {
    Order o = order(id, v);
    if (o.command.empty()) return Answer::Unknown;
    int reply = send(line, o.command);  // 1 accepted, 0 refused, -1 no clear reply
    if (o.group == None) return reply == 0 ? Answer::Refused : reply == 1 ? Answer::Sent : Answer::Unclear;
    bool read = false;
    for (int i = 0; i < 4 && !(reply == 0 && read); i++) {
      line.pause(500);
      if (!refresh(line, o.group)) continue;
      read = true;
      out = build();
      if (sameValue(valueOf(out, id), v)) return Answer::Done;
    }
    return reply == 0 ? Answer::Refused : read ? Answer::Ignored : Answer::Unclear;
  }

  bool clock(Line& line, struct tm& t) override {
    std::vector<std::string> f;
    if (!ask(line, "T", f) || f[0].size() < 14) return false;
    memset(&t, 0, sizeof t);
    if (sscanf(f[0].c_str(), "%4d%2d%2d%2d%2d%2d", &t.tm_year, &t.tm_mon, &t.tm_mday, &t.tm_hour, &t.tm_min, &t.tm_sec) != 6) return false;
    t.tm_year -= 1900;
    t.tm_mon--;
    t.tm_isdst = -1;
    return t.tm_mon >= 0 && t.tm_mon < 12 && t.tm_mday >= 1;
  }
  bool setClock(Line& line, const struct tm& t) override {
    char c[24];
    strftime(c, sizeof c, "DAT%y%m%d%H%M%S", &t);
    return send(line, c) == 1;
  }

  // ---------- frames and parsing, also used by the tests ----------

  static std::string frame(char type, const std::string& cmd) {
    char head[16];
    snprintf(head, sizeof head, "^%c%03d", type, (int)cmd.size() + 3);  // the length counts the CRC and the CR
    return pi::withCrc(head + cmd) + '\r';
  }

  static bool parseReply(const std::string& raw, std::vector<std::string>& out) {
    std::string b;
    if (!pi::unframe(raw, '^', b) || b.size() < 5 || b[0] != 'D') return false;
    out = pi::split(b.substr(4), ',');
    return true;
  }

  static bool parseLive(const std::vector<std::string>& f, Live& l) {  // GS
    if (f.size() < 27) return false;
    for (int i : {0, 1, 2, 3, 4, 5, 6, 7, 10, 11, 12, 13, 16, 18}) if (!isfinite(pi::num(f[i]))) return false;
    auto tenth = [&f](int i) { return pi::num(f[i]) / 10; };
    l.gridV = tenth(0); l.gridHz = tenth(1); l.outV = tenth(2); l.outHz = tenth(3);
    l.loadVA = pi::num(f[4]); l.loadW = pi::num(f[5]); l.loadPct = pi::num(f[6]);
    l.battV = tenth(7); l.dischargeA = pi::num(f[10]); l.chargeA = pi::num(f[11]); l.battPct = pi::num(f[12]); l.tempC = pi::num(f[13]);
    l.pvW[0] = pi::num(f[16]); l.pvV[0] = tenth(18);
    if (isfinite(pi::num(f[17])) && isfinite(pi::num(f[19])) && (pi::num(f[17]) > 0 || pi::num(f[19]) > 0)) {
      l.pvInputs = 2;
      l.pvW[1] = pi::num(f[17]); l.pvV[1] = tenth(19);
    }
    l.changed = f[20] == "1";
    int line = (int)pi::num(f[26]);  // 1: from the grid, 2: to the grid
    float balance = l.loadW + l.battW() - l.solarW();
    l.gridW = line == 0 ? 0 : line == 2 ? fminf(0, balance) : fmaxf(0, balance);
    return true;
  }

  static char modeOf(int m) {
    static const char modes[] = {'P', 'S', 'Y', 'B', 'F', 'L', 'C'};
    return m >= 0 && m < 7 ? modes[m] : '?';
  }

  static Status parseStatus(const std::vector<std::string>& f) {  // FWS
    static const char* const codes[] = {nullptr, nullptr, "short", "hot", "fan", "battHigh", "battLow", "battEmpty", "overload", "eeprom",
                                        "powerLimit", "pvHigh", "pvHigh", "mpptOverload", "mpptOverload", "battTooLow", "battTooLow", "battOpen"};
    Status s;
    s.fault = (int)pi::num(f[0]);
    for (size_t i = 1; i < f.size() && i < sizeof codes / sizeof *codes; i++)
      if (codes[i] && pi::num(f[i]) == 1) s.warnings.push_back(codes[i]);
    return s;
  }

 private:
  struct Known {
    int8_t state = 0, silent = 0;
    bool yes() const { return state > 0; }
  };
  Known twin, percent, chargeHours, loadHours, led, modelName;
  std::vector<std::string> rating, flags, second, soc, charge, supply, lights;
  std::vector<float> total, grid;

  bool ask(Line& line, const std::string& cmd, std::vector<std::string>& f, int tries = 2) {
    for (int i = 0; i < tries; i++) {
      std::string raw = line.exchange(frame('P', cmd), true, 2000), b;
      bool ok = parseReply(raw, f);
      line.remember("^P" + cmd, pi::unframe(raw, '^', b) ? "^" + b : raw);
      if (ok) return true;
      if (!b.empty()) return false;  // a clear "no"
    }
    return false;
  }
  bool maybe(Line& line, const char* cmd, std::vector<std::string>& f, Known& k) {
    if (k.state < 0) return false;
    if (ask(line, cmd, f, k.yes() ? 2 : 1)) { k.state = 1; return true; }
    if (k.state == 0 && ++k.silent >= 2) k.state = -1;
    return false;
  }
  int send(Line& line, const std::string& cmd) {
    std::string raw = line.exchange(frame('S', cmd), true, 2000), b;
    bool ok = pi::unframe(raw, '^', b);
    line.remember("^S" + cmd, ok ? "^" + b : raw);
    return !ok ? -1 : b[0] == '1' ? 1 : b[0] == '0' ? 0 : -1;
  }

  enum Group { None, Rating, Flags, Second, Percent, ChargeHours, LoadHours, Led };
  struct Order {
    Group group;
    std::string command;
    Order() : group(None) {}
    Order(Group g, const std::string& c) : group(g), command(c) {}
  };

  bool refresh(Line& line, Group g) {
    std::vector<std::string> f;
    auto keep = [&f](std::vector<std::string>& to, size_t fields) {
      if (f.size() < fields) return false;
      to = f;
      return true;
    };
    switch (g) {
      case Rating: return ask(line, "PIRI", f) && keep(rating, 19);
      case Flags: return ask(line, "FLAG", f) && keep(flags, 8);
      case Second: return maybe(line, "TWIN", f, twin) && keep(second, 5);
      case Percent: return maybe(line, "BSC", f, percent) && keep(soc, 4);
      case ChargeHours: return maybe(line, "ACCT", f, chargeHours) && keep(charge, 2);
      case LoadHours: return maybe(line, "ACLT", f, loadHours) && keep(supply, 2);
      case Led: return maybe(line, "LED", f, led) && keep(lights, 5);
      default: return false;
    }
  }

  static std::string modelOf(const std::string& code) {
    static const char* const names[] = {"InfiniSolar V", "InfiniSolar V LV", "InfiniSolar V II", "InfiniSolar V II 15KW", "InfiniSolar V III",
                                        "InfiniSolar V II LV", "InfiniSolar V II WP", "InfiniSolar V IV", "InfiniSolar V II Twin",
                                        "InfiniSolar V III Twin", nullptr, "InfiniSolar V II W"};
    int i = atoi(code.c_str());
    return i >= 0 && i < 12 && names[i] ? names[i] : "InfiniSolar " + code;
  }

  float r(int i) const { return pi::num(rating, i); }
  static int minutes(const std::string& hhmm) { int v = atoi(hhmm.c_str()); return v / 100 * 60 + v % 100; }

  struct FlagName { uint8_t at; char letter; const char* id; uint8_t program; };
  static const std::vector<FlagName>& flagNames() {
    static const std::vector<FlagName> n = {
      {3, 'D', "restartLoad", 6}, {4, 'E', "restartHot", 7}, {0, 'A', "buzzer", 18}, {2, 'C', "screenHome", 19}, {5, 'F', "backlight", 20},
      {6, 'G', "sourceBeep", 22}, {1, 'B', "bypass", 23}, {7, 'H', "faultLog", 25}, {8, 'I', "sellToGrid", 38}};
    return n;
  }

  // Codes are the same as with PI30: output 1 SUB, 2 SBU; charger 1 CSO, 2 SNU, 3 OSO. PI18 counts from 0.
  Settings build() const {
    Settings v;
    const float n = r(7) > 360 ? 4 : r(7) > 180 ? 2 : 1;
    v.push_back(choice("output", 1, r(17) + 1, {1, 2}));
    v.push_back(choice("maxCharge", 2, r(15), total));
    v.push_back(choice("inputRange", 3, r(16), {0, 1}));
    v.push_back(choice("battType", 5, r(13), {0, 1, 2, 3, 5, 6, 8, 9}));
    for (auto& f : flagNames()) if (isfinite(pi::num(flags, f.at))) v.push_back(onOff(f.id, f.program, pi::num(flags, f.at)));
    v.push_back(choice("outHz", 9, r(3) / 10, {50, 60}));
    v.push_back(choice("outV", 10, r(2) / 10, r(2) > 1600 ? std::vector<float>{202, 208, 220, 230, 240} : std::vector<float>{110, 120}));
    v.push_back(choice("maxGridCharge", 11, r(14), grid));
    std::vector<float> back = range(11 * n, 12.75f * n, n / 4), full = range(12 * n, 14.5f * n, n / 4);
    if (n == 1) back = {11, 11.3f, 11.5f, 11.8f, 12, 12.3f, 12.5f, 12.8f}, full = {12, 12.3f, 12.5f, 12.8f, 13, 13.3f, 13.5f, 13.8f, 14, 14.3f, 14.5f};
    full.insert(full.begin(), 0);
    v.push_back(choice("toGridV", 12, r(8) / 10, back));
    v.push_back(choice("toBattV", 13, r(9) / 10, full));
    if (percent.yes()) {
      v.push_back(number("cutoffPct", 29, pi::num(soc, 0), 5, 80, 1));
      v.push_back(number("toGridPct", 12, pi::num(soc, 1), 5, 95, 5));
      v.push_back(number("toBattPct", 13, pi::num(soc, 2), 10, 100, 5));
      v.push_back(number("secondPct", 60, pi::num(soc, 3), 5, 95, 5));
    }
    v.push_back(choice("charger", 16, r(18) + 1, {1, 2, 3}));
    v.push_back(number("bulkV", 26, r(11) / 10, 12 * n, 15.5f * n, 0.1f));
    v.push_back(number("floatV", 27, r(12) / 10, 12 * n, 15.5f * n, 0.1f));
    v.push_back(number("cutoffV", 29, r(10) / 10, 10 * n, 13 * n, 0.1f));
    if (isfinite(r(23))) v.push_back(choice("solarFirst", 0, r(23), {0, 1}));
    if (r(19) > 0 && isfinite(r(22))) v.push_back(choice("outMode", 28, r(22), {0, 1, 2, 3, 4}));
    if (chargeHours.yes()) {
      v.push_back(timeOfDay("gridChargeFrom", 0, minutes(charge[0])));
      v.push_back(timeOfDay("gridChargeTo", 0, minutes(charge[1])));
    }
    if (loadHours.yes()) {
      v.push_back(timeOfDay("gridLoadFrom", 0, minutes(supply[0])));
      v.push_back(timeOfDay("gridLoadTo", 0, minutes(supply[1])));
    }
    if (led.yes()) {
      v.push_back(onOff("led", 51, pi::num(lights, 0)));
      v.push_back(choice("ledBright", 52, pi::num(lights, 3), {0, 1, 2}));
      v.push_back(choice("ledSpeed", 53, pi::num(lights, 1), {0, 1, 2}));
      v.push_back(choice("ledEffect", 54, pi::num(lights, 2), {0, 1, 2, 3}));
      v.push_back(choice("ledShows", 55, pi::num(lights, 4), {0, 1, 2, 3, 4}));
    }
    v.push_back(action("clearEnergy", 37));
    v.push_back(action("factory", 0));
    return v;
  }

  Order order(const std::string& id, float v) const {
    const int i = (int)lroundf(v), tenth = (int)lroundf(v * 10);
    auto volts = [](float x) { return (int)lroundf(x); };
    auto hours = [i](const std::vector<std::string>& w, bool from, const char* f) {
      int a = minutes(w[0]), b = minutes(w[1]);
      (from ? a : b) = i;
      return pi::fmt(f, a / 60 * 100 + a % 60, b / 60 * 100 + b % 60);
    };
    for (auto& f : flagNames()) if (id == f.id) return Order(Flags, std::string(i ? "PE" : "PD") + f.letter);
    if (id == "output") return Order(Rating, pi::fmt("POP%d", i - 1));
    if (id == "charger") return Order(Rating, pi::fmt("PCP0,%d", i - 1));
    if (id == "maxCharge") return Order(Rating, pi::fmt("MCHGC0,%03d", i));
    if (id == "maxGridCharge") return Order(Rating, pi::fmt("MUCHGC0,%03d", i));
    if (id == "inputRange") return Order(Rating, pi::fmt("PGR%d", i));
    if (id == "battType") return Order(Rating, pi::fmt("PBT%d", i));
    if (id == "outHz") return Order(Rating, pi::fmt("F%02d", i));
    if (id == "outV") return Order(Rating, pi::fmt("V%04d", tenth));
    if (id == "outMode") return Order(Rating, pi::fmt("POPM0,%d", i));
    if (id == "toGridV") return Order(Rating, pi::fmt("BUCD%03d,%03d", tenth, volts(r(9))));
    if (id == "toBattV") return Order(Rating, pi::fmt("BUCD%03d,%03d", volts(r(8)), tenth));
    if (id == "bulkV") return Order(Rating, pi::fmt("MCHGV%03d,%03d", tenth, volts(r(12))));
    if (id == "floatV") return Order(Rating, pi::fmt("MCHGV%03d,%03d", volts(r(11)), tenth));
    if (id == "cutoffV") return Order(Rating, pi::fmt("PSDV%03d", tenth));
    if (id == "solarFirst") return Order(Rating, pi::fmt("PSP%d", i));
    if (id == "cutoffPct") return Order(Percent, pi::fmt("PSDS%03d", i));
    if (id == "secondPct") return Order(Percent, pi::fmt("PSDS2%03d", i));
    if (id == "toGridPct") return Order(Percent, pi::fmt("PBCS%03d", i));
    if (id == "toBattPct") return Order(Percent, pi::fmt("PBDS%03d", i));
    if (id == "gridChargeFrom" || id == "gridChargeTo") return Order(ChargeHours, hours(charge, id == "gridChargeFrom", "ACCT%04d,%04d"));
    if (id == "gridLoadFrom" || id == "gridLoadTo") return Order(LoadHours, hours(supply, id == "gridLoadFrom", "ACLT%04d,%04d"));
    if (id == "led") return Order(Led, pi::fmt("LEDE%d", i));
    if (id == "ledBright") return Order(Led, pi::fmt("LEDB%d", i));
    if (id == "ledSpeed") return Order(Led, pi::fmt("LEDS%d", i));
    if (id == "ledEffect") return Order(Led, pi::fmt("LEDM%d", i));
    if (id == "ledShows") return Order(Led, pi::fmt("LEDD%d", i));
    if (id == "clearEnergy") return Order(None, "CLE");
    if (id == "factory") return Order(None, "PF");
    return Order();
  }
};
