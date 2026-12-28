// PI30: Voltronic Axpert family (VM, KS, MKS, MAX, King and their copies). RS232, 2400 baud.
// Commands and fields follow the manufacturer's "Axpert MAX", "MAX II / VM IV / MKS IV" and "Remote Panel ... Twin" documents.
#pragma once
#include "model.h"

class Pi30 : public Driver {
 public:
  const char* name() const override { return "PI30"; }

  bool detect(Line& line) override {
    *this = Pi30();
    line.baud(2400);
    std::string b;
    ask(line, "QPI", b, 1);
    Live l;  // some copies do not know QPI, but a full status reply is proof enough
    return ask(line, "QPIGS", b, 1) && parseLive(b, l);
  }

  bool live(Line& line, Live& out) override {
    std::string b;
    Live l;
    if (!ask(line, "QPIGS", b) || !parseLive(b, l)) return false;
    if (maybe(line, "QPIGS2", b, pv2)) parsePv2(b, l);
    if (ask(line, "QMOD", b) && !b.empty() && b != "NAK") l.mode = b[0];
    else l.mode = out.mode;
    if (second.yes()) {
      l.second = (int)pi::num(dop, 0);
      l.secondA = pi::num(dop, 4);
    }
    l.workOutGrid();
    out = l;
    return true;
  }

  bool status(Line& line, Status& out) override {
    std::string b;
    if (!ask(line, "QPIWS", b) || b.size() < 32) return false;
    out = parseStatus(b, rating.size() >= 28 || pv2.yes());
    return true;
  }

  void info(Line& line, Info& out, const struct tm*) override {
    std::string b;
    if (out.serial.empty()) {
      if (maybe(line, "QSID", b, longSerial) && b.size() > 2) out.serial = b.substr(2, (size_t)atoi(b.substr(0, 2).c_str()));
      else if (ask(line, "QID", b) && b != "NAK") out.serial = b;
    }
    if (out.firmware.empty() && ask(line, "QVFW", b) && b != "NAK") out.firmware = b.substr(b.find(':') + 1);
    if (out.model.empty() && maybe(line, "QMN", b, modelName)) out.model = b;
    if (maybe(line, "QET", b, energy)) out.solarTotalWh = pi::num(b);
    if (energy.yes() && ask(line, "QLT", b) && b != "NAK") out.loadTotalWh = pi::num(b);
    out.ratedW = pi::num(rating, 6);
    out.battNominal = pi::num(rating, 7);
  }

  bool settings(Line& line, Settings& out) override {
    if (!readRating(line)) return false;
    readFlags(line);
    std::string b;
    if (total.empty() && ask(line, "QMCHGCR", b)) total = pi::amps(pi::split(b, ' '));
    if (grid.empty() && ask(line, "QMUCHGCR", b)) grid = pi::amps(pi::split(b, ' '));
    readEqualize(line);
    readSecond(line);
    readLed(line);
    maybe(line, "QT", b, hasClock);
    out = build();
    return true;
  }

  Answer set(Line& line, const std::string& id, float v, Settings& out) override {
    Order o = order(id, v);
    if (o.commands.empty()) return Answer::Unknown;
    bool refused = false, accepted = false;
    std::string b;
    for (auto& c : o.commands) {
      bool got = ask(line, c, b, 1);
      refused = got && b == "NAK";
      accepted = got && b == "ACK";
      if (!refused) break;  // accepted, or no clear reply: read back before anything else is sent
    }
    if (refused && o.commands[0] == "PLEDB0") ledMax = true;  // at brightness 1 the two look the same until then
    if (o.group == None) return refused ? Answer::Refused : accepted ? Answer::Sent : Answer::Unclear;
    bool read = false;  // what the inverter says afterwards decides, not the ACK
    for (int i = 0; i < 4 && !(refused && read); i++) {
      line.pause(500);
      if (!refresh(line, o.group)) continue;
      read = true;
      out = build();
      if (sameValue(valueOf(out, id), v)) return Answer::Done;
    }
    return refused ? Answer::Refused : read ? Answer::Ignored : Answer::Unclear;
  }

  bool clock(Line& line, struct tm& t) override {
    std::string b;
    if (!maybe(line, "QT", b, hasClock) || b.size() < 14) return false;
    memset(&t, 0, sizeof t);
    if (sscanf(b.c_str(), "%4d%2d%2d%2d%2d%2d", &t.tm_year, &t.tm_mon, &t.tm_mday, &t.tm_hour, &t.tm_min, &t.tm_sec) != 6) return false;
    t.tm_year -= 1900;
    t.tm_mon--;
    t.tm_isdst = -1;
    return t.tm_mon >= 0 && t.tm_mon < 12 && t.tm_mday >= 1;
  }

  bool setClock(Line& line, const struct tm& t) override {
    char c[24];
    std::string b;
    strftime(c, sizeof c, "DAT%y%m%d%H%M%S", &t);
    if (!ask(line, c, b, 1)) return false;
    if (b == "NAK") {  // some versions want the year in four digits
      strftime(c, sizeof c, "DAT%Y%m%d%H%M%S", &t);
      if (!ask(line, c, b, 1)) return false;
    }
    return b == "ACK";
  }

  // ---------- parsing, also used by the tests ----------

  static bool parseLive(const std::string& body, Live& l) {  // QPIGS
    auto f = pi::split(body, ' ');
    if (f.size() < 16) return false;
    for (int i = 0; i < 16; i++) if (i != 7 && i != 14 && !isfinite(pi::num(f[i]))) return false;
    l.gridV = pi::num(f[0]); l.gridHz = pi::num(f[1]); l.outV = pi::num(f[2]); l.outHz = pi::num(f[3]);
    l.loadVA = pi::num(f[4]); l.loadW = pi::num(f[5]); l.loadPct = pi::num(f[6]);
    l.battV = pi::num(f[8]); l.chargeA = pi::num(f[9]); l.battPct = pi::num(f[10]); l.tempC = pi::num(f[11]);
    l.pvV[0] = pi::num(f[13]); l.dischargeA = pi::num(f[15]);
    l.pvW[0] = pi::num(f, 19);
    // Older models do not send the solar power, and their solar current is the one into the battery.
    if (!isfinite(l.pvW[0])) l.pvW[0] = pi::num(f[12]) * l.battV;
    l.changed = f.size() > 16 && f[16].size() == 8 && f[16][1] == '1';
    if (f.size() > 23 && f[21] == "1" && pi::num(f[23]) > 0) {  // feeding the grid
      l.gridW = -pi::num(f[23]);
      l.gridMeasured = true;
    }
    return true;
  }

  static void parsePv2(const std::string& body, Live& l) {  // QPIGS2
    auto f = pi::split(body, ' ');
    int v = 1, w = f.size() == 3 ? 2 : f.size() == 12 ? 3 : -1;  // MAX; older models with a second and third charger
    if (w < 0 || !isfinite(pi::num(f[v])) || !isfinite(pi::num(f[w]))) return;
    l.pvInputs = 2;
    l.pvV[1] = pi::num(f[v]);
    l.pvW[1] = pi::num(f[w]);
  }

  static Status parseStatus(const std::string& bits, bool maxLayout) {  // QPIWS
    // No panels at night (0), no grid (5) and weak sun (33) are everyday states, not warnings. 31 to 33 can hold the fault number.
    static const char* const codes[] = {
      nullptr, "inverterFault", "busHigh", "busLow", "busSoft", nullptr, "short", "outLow", "outHigh", "hot", "fan",
      "battHigh", "battLow", nullptr, "battEmpty", "battDerate", "overload", "eeprom", "overCurrent", "softStart",
      "selfTest", "dcOut", "battOpen", "sensor", "battShort", "powerLimit", "pvHigh", "mpptOverload", "mpptOverload",
      "battTooLow", "dcdc"};
    Status s;
    for (size_t i = 0; i < bits.size() && i < sizeof codes / sizeof *codes; i++)
      if (bits[i] == '1' && codes[i]) s.warnings.push_back(codes[i]);
    if (bits.size() >= 36 && bits[35] == '1') s.warnings.push_back("equalizing");
    size_t at = maxLayout ? 32 : 31;
    if (bits.size() > at + 1 && isdigit((unsigned char)bits[at]) && isdigit((unsigned char)bits[at + 1]))
      s.fault = atoi(bits.substr(at, 2).c_str());
    return s;
  }

 private:
  struct Known {  // a question this model may not have: asked until it is refused, or twice unanswered
    int8_t state = 0, silent = 0;
    bool yes() const { return state > 0; }
  };
  Known pv2, longSerial, modelName, energy, equalize, second, led, hasClock;
  std::vector<std::string> rating, eq, dop, lights;
  std::string flags;
  std::vector<float> total, grid;

  bool ask(Line& line, const std::string& cmd, std::string& body, int tries = 2) {
    for (int i = 0; i < tries; i++) {
      std::string raw = line.exchange(pi::withCrc(cmd) + '\r', true, 2000);
      bool ok = pi::unframe(raw, '(', body);
      line.remember(cmd, ok ? body : raw);
      if (ok) return true;
    }
    return false;
  }

  bool maybe(Line& line, const char* cmd, std::string& body, Known& k) {
    if (k.state < 0) return false;
    if (ask(line, cmd, body, k.yes() ? 2 : 1)) {
      if (k.state == 0) k.state = body == "NAK" ? -1 : 1;
      return body != "NAK";
    }
    if (k.state == 0 && ++k.silent >= 2) k.state = -1;
    return false;
  }

  // ---------- settings ----------

  enum Group { None, Rating, Flags, Equalize, Second, Led };
  struct Order {
    Group group;
    std::vector<std::string> commands;  // forms used by different versions, tried in order until one is not refused
    Order() : group(None) {}
    Order(Group g, std::vector<std::string> c) : group(g), commands(c) {}
  };

  bool readRating(Line& line) {
    std::string b;
    if (!ask(line, "QPIRI", b)) return false;
    auto f = pi::split(b, ' ');
    static const int needed[] = {2, 3, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17};
    for (int i : needed) if (!isfinite(pi::num(f, i))) return false;
    rating = f;
    return true;
  }
  bool readFlags(Line& line) {
    std::string b;
    if (!ask(line, "QFLAG", b) || b.empty() || (b[0] != 'E' && b[0] != 'D')) return false;
    flags = b;
    return true;
  }
  bool readList(Line& line, const char* cmd, Known& k, size_t fields, std::vector<std::string>& out) {
    std::string b;
    if (!maybe(line, cmd, b, k)) return false;
    auto f = pi::split(b, ' ');
    if (f.size() < fields) { k.state = -1; return false; }
    out = f;
    return true;
  }
  bool readEqualize(Line& line) { return readList(line, "QBEQI", equalize, 9, eq); }
  bool readSecond(Line& line) { return readList(line, "QDOP", second, 14, dop); }
  bool readLed(Line& line) {
    if (!readList(line, "QLED", led, 5, lights)) return false;
    if (pi::num(lights, 3) > 2) ledMax = true;
    return true;
  }

  bool refresh(Line& line, Group g) {
    switch (g) {
      case Rating: return readRating(line);
      case Flags: return readFlags(line);
      case Equalize: return readEqualize(line);
      case Second: return readSecond(line);
      case Led: return readLed(line);
      default: return false;
    }
  }

  float r(int i) const { return pi::num(rating, i); }
  bool lithium() const { return r(12) >= 3; }
  bool ledMax = false;  // the lights of the MAX: brightness 1, 5, 9 and effects of its own. MAX II and VM IV count 0, 1, 2

  // -1 when this model does not list the letter
  int flagOf(char letter) const {
    size_t d = flags.find('D');
    for (size_t i = 0; i < flags.size(); i++)
      if (flags[i] != 'E' && flags[i] != 'D' && tolower((unsigned char)flags[i]) == letter)
        return d == std::string::npos || i < d ? 1 : 0;
    return -1;
  }
  struct FlagName { char letter; const char* id; uint8_t program; };
  static const std::vector<FlagName>& flagNames() {
    static const std::vector<FlagName> n = {
      {'j', "powerSave", 4}, {'u', "restartLoad", 6}, {'v', "restartHot", 7}, {'a', "buzzer", 18}, {'k', "screenHome", 19},
      {'x', "backlight", 20}, {'y', "sourceBeep", 22}, {'b', "bypass", 23}, {'z', "faultLog", 25}, {'d', "sellToGrid", 38}};
    return n;
  }

  Settings build() const {
    Settings v;
    const float n = r(7) > 36 ? 4 : r(7) > 18 ? 2 : 1;  // 48, 24 or 12 V battery
    v.push_back(choice("output", 1, r(16), {0, 1, 2}));
    v.push_back(choice("maxCharge", 2, r(14), total));
    v.push_back(choice("inputRange", 3, r(15), {0, 1}));
    v.push_back(choice("battType", 5, r(12), {0, 1, 2, 3, 5, 6, 8, 9}));
    for (auto& f : flagNames()) if (flagOf(f.letter) >= 0) v.push_back(onOff(f.id, f.program, flagOf(f.letter)));
    v.push_back(choice("outHz", 9, r(3), {50, 60}));
    v.push_back(choice("outV", 10, r(2), r(2) > 160 ? std::vector<float>{220, 230, 240} : std::vector<float>{110, 120, 127}));
    v.push_back(choice("maxGridCharge", 11, r(13), grid));
    if (lithium() && second.yes()) {  // with a lithium battery the screen shows percent instead of volts
      v.push_back(number("toGridPct", 12, pi::num(dop, 8), 5, 95, 5));
      v.push_back(number("toBattPct", 13, pi::num(dop, 9), 10, 100, 5));
      v.push_back(number("cutoffPct", 29, pi::num(dop, 10), 0, 90, 1));
    } else {
      static const std::vector<float> back12 = {11, 11.3f, 11.5f, 11.8f, 12, 12.3f, 12.5f, 12.8f};
      std::vector<float> full = n == 1 ? std::vector<float>{12, 12.3f, 12.5f, 12.8f, 13, 13.3f, 13.5f, 13.8f, 14, 14.3f, 14.5f}
                                       : range(12 * n, 15.5f * n, n / 4);
      full.insert(full.begin(), 0);  // battery full
      v.push_back(choice("toGridV", 12, r(8), n == 1 ? back12 : range(11 * n, 14 * n, n / 4)));
      v.push_back(choice("toBattV", 13, r(22), full));
      v.push_back(number("cutoffV", 29, r(9), 10 * n, 13 * n, 0.1f));
    }
    v.push_back(choice("charger", 16, r(17), {1, 2, 3}));
    v.push_back(number("bulkV", 26, r(10), 12 * n, 15.5f * n, 0.1f));
    v.push_back(number("floatV", 27, r(11), 12 * n, 15.5f * n, 0.1f));
    if (r(18) > 0 && isfinite(r(21))) v.push_back(choice("outMode", 28, r(21), {0, 1, 2, 3, 4}));
    if (equalize.yes()) {
      v.push_back(onOff("equalize", 30, pi::num(eq, 0)));
      v.push_back(number("equalizeV", 31, pi::num(eq, 5), 12 * n, 15.5f * n, 0.1f));
      v.push_back(number("equalizeMin", 33, pi::num(eq, 1), 5, 900, 5));
      v.push_back(number("equalizeMax", 34, pi::num(eq, 7), 5, 900, 5));
      v.push_back(number("equalizeDays", 35, pi::num(eq, 2), 0, 90, 1));
      v.push_back(onOff("equalizeNow", 36, pi::num(eq, 8)));
    }
    if (isfinite(r(25))) v.push_back(number("bulkMin", 32, r(25), 5, 900, 5, 0));
    if (isfinite(r(27))) {
      auto o = range(30, 150, 10);
      o.insert(o.begin(), 0);
      v.push_back(choice("maxDischarge", 41, r(27), o));
    }
    if (isfinite(r(24))) v.push_back(onOff("solarBalance", 0, r(24)));
    if (r(18) > 0 && isfinite(r(23))) v.push_back(choice("solarOk", 0, r(23), {0, 1}));
    if (isfinite(r(26))) v.push_back(choice("logic", 0, r(26), {0, 1, 2}));
    if (led.yes()) {
      v.push_back(onOff("led", 51, pi::num(lights, 0)));
      v.push_back(choice("ledBright", 52, pi::num(lights, 3), ledMax ? std::vector<float>{1, 5, 9} : std::vector<float>{0, 1, 2}));
      v.push_back(choice("ledSpeed", 53, pi::num(lights, 1), {0, 1, 2}));
      if (ledMax) v.push_back(choice("ledEffect", 54, pi::num(lights, 2) + 10, {10, 12, 13}));  // the two have different effects under the same numbers
      else {
        v.push_back(choice("ledEffect", 54, pi::num(lights, 2), {0, 1, 2, 3}));
        v.push_back(choice("ledShows", 55, pi::num(lights, 4), {0, 1, 2, 3, 4}));
      }
    }
    if (second.yes() && pi::num(dop, 2) != 2) {  // 2: this model has no second output
      v.push_back(onOff("second", 0, pi::num(dop, 0)));
      if (lithium()) v.push_back(number("secondPct", 60, pi::num(dop, 11), 0, 95, 5));
      else v.push_back(number("secondV", 60, pi::num(dop, 5), 10.5f * n, 15 * n, 0.1f));
      v.push_back(number("secondMin", 61, pi::num(dop, 6), 0, 990, 5, 999));
      v.push_back(number("secondFrom", 62, pi::num(dop, 12), 0, 23, 1));
      v.push_back(number("secondTo", 62, pi::num(dop, 13), 0, 23, 1));
      v.push_back(action("secondAuto", 0));
    }
    if (energy.yes()) v.push_back(action("clearEnergy", 37));
    if (hasClock.yes()) {
      v.push_back(action("clearLog", 93));
      v.push_back(choice("logMin", 94, NAN, {3, 5, 10, 20, 30, 60}));
    }
    v.push_back(action("factory", 0));
    return v;
  }

  Order order(const std::string& id, float v) const {
    const int i = (int)lroundf(v);
    for (auto& f : flagNames()) if (id == f.id) {
      std::string pre = i ? "PE" : "PD";
      return {Flags, {pre + f.letter, pre + (char)toupper((unsigned char)f.letter)}};
    }
    if (id == "output") return {Rating, {pi::fmt("POP%02d", i)}};
    if (id == "charger") return {Rating, {pi::fmt("PCP%02d", i)}};
    if (id == "maxCharge") {
      Order o(Rating, {pi::fmt("MNCHGC0%03d", i), pi::fmt("MNCHGC%03d", i)});
      if (i < 100) o.commands.push_back(pi::fmt("MCHGC%03d", i));  // oldest form: the first digit is the machine number
      return o;
    }
    if (id == "maxGridCharge") return {Rating, {pi::fmt("MUCHGC%03d", i)}};
    if (id == "inputRange") return {Rating, {pi::fmt("PGR%02d", i)}};
    if (id == "battType") return {Rating, {pi::fmt("PBT%02d", i)}};
    if (id == "outHz") return {Rating, {pi::fmt("F%02d", i)}};
    if (id == "outV") return {Rating, {pi::fmt("V%03d", i), pi::fmt("POPV%04d", i * 10)}};
    if (id == "outMode") return {Rating, {pi::fmt("POPM%02d", i)}};
    if (id == "toGridV") return {Rating, {pi::fmt("PBCV%04.1f", v)}};
    if (id == "toBattV") return {Rating, {pi::fmt("PBDV%04.1f", v)}};
    if (id == "cutoffV") return {Rating, {pi::fmt("PSDV%04.1f", v)}};
    if (id == "bulkV") return {Rating, {pi::fmt("PCVV%04.1f", v)}};
    if (id == "floatV") return {Rating, {pi::fmt("PBFT%04.1f", v)}};
    if (id == "bulkMin") return {Rating, {pi::fmt("PCVT%03d", i)}};
    if (id == "maxDischarge") return {Rating, {pi::fmt("PBATMAXDISC%03d", i)}};
    if (id == "solarBalance") return {Rating, {pi::fmt("PSPB%d", i)}};
    if (id == "solarOk") return {Rating, {pi::fmt("PPVOKC%d", i)}};
    if (id == "logic") return {Rating, {pi::fmt("POPLG%02d", i)}};
    if (id == "equalize") return {Equalize, {pi::fmt("PBEQE%d", i)}};
    if (id == "equalizeV") return {Equalize, {pi::fmt("PBEQV%05.2f", v)}};
    if (id == "equalizeMin") return {Equalize, {pi::fmt("PBEQT%03d", i)}};
    if (id == "equalizeMax") return {Equalize, {pi::fmt("PBEQOT%03d", i)}};
    if (id == "equalizeDays") return {Equalize, {pi::fmt("PBEQP%03d", i)}};
    if (id == "equalizeNow") return {Equalize, {pi::fmt("PBEQA%d", i)}};
    if (id == "led") return {Led, {pi::fmt("PLEDE%d", i)}};
    if (id == "ledBright") return {Led, {pi::fmt("PLEDB%d", i)}};
    if (id == "ledSpeed") return {Led, {pi::fmt("PLEDS%d", i)}};
    if (id == "ledEffect") return {Led, {pi::fmt("PLEDM%d", i % 10)}};
    if (id == "ledShows") return {Led, {pi::fmt("PLEDD%d", i)}};
    if (id == "toGridPct") return {Second, {pi::fmt("PBCC%03d", i)}};
    if (id == "toBattPct") return {Second, {pi::fmt("PBDC%03d", i)}};
    if (id == "cutoffPct") return {Second, {pi::fmt("PSDC%03d", i)}};
    if (id == "second") return {Second, {pi::fmt("PTOPE%d", i)}};
    if (id == "secondPct") return {Second, {pi::fmt("PTOPVC%03d", i)}};
    if (id == "secondV") return {Second, {pi::fmt("PTOPV%04.1f", v)}};
    if (id == "secondMin") return {Second, {pi::fmt("PTOPD%03d", i)}};
    if (id == "secondFrom") return {Second, {pi::fmt("PTOPS%02d %02d", i, (int)pi::num(dop, 13))}};
    if (id == "secondTo") return {Second, {pi::fmt("PTOPS%02d %02d", (int)pi::num(dop, 12), i)}};
    if (id == "secondAuto") return {None, {"PTOPE3"}};
    if (id == "clearEnergy") return {None, {"RTEY"}};
    if (id == "clearLog") return {None, {"RTDL"}};
    if (id == "logMin") return {None, {pi::fmt("PDL%02d", i)}};
    if (id == "factory") return {None, {"PF"}};
    return {};
  }
};
