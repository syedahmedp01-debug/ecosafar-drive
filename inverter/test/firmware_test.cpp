// The whole firmware against pretend inverters, in pretended time:
//   g++ -std=c++17 -Wall -I inverter/test/sim -o /tmp/fw inverter/test/firmware_test.cpp && /tmp/fw
// The captured replies come from real inverters (published in the mpp-solar project) and from the manufacturer's documents.
#include "Arduino.h"
#include "HTTPClient.h"
#include "Update.h"
#include "WiFi.h"
#include "esp_ota_ops.h"
#include "inverters.h"
#include "leadacid.h"
static void startAp(); static void joinHome();  // the Arduino IDE adds these lines itself
#include "../EcoInverter/EcoInverter.ino"

uint64_t simMs = 1;
int64_t simClock = -1;
SimWifi WiFi;
SimUpdate Update;
std::function<SimReply(const std::string&, const std::string&, const std::string&)> simServer;

static int bad = 0, checks = 0;
#define CHECK(x) do { checks++; if (!(x)) { bad++; printf("FAIL line %d: %s\n", __LINE__, #x); } } while (0)
#define SAME(a, b) do { checks++; auto x_ = (a); decltype(x_) y_ = (b); if (!(x_ == y_)) { bad++; printf("FAIL line %d: %s\n  is  ", __LINE__, #a); show(x_); printf("\n  not "); show(y_); printf("\n"); } } while (0)
static void show(const std::string& s) { printf("%s", s.c_str()); }
static void show(const std::vector<std::string>& v) { for (auto& s : v) printf("[%s]", s.c_str()); }
static void show(double v) { printf("%g", v); }
static bool nearly(double a, double b, double by = 0.01) { return fabs(a - b) <= by; }

// The engine is one global in the sketch; a restart of the ESP32 is a new one on the same store.
static void restart() {
  engine.~Engine();
  new (&engine) Engine();
  Serial2 = SimUart();
  pinFails = 0;
  setup();
}
static void fresh(Pretend* i, char w = 'd', int sender = 32, uint32_t megabytes = 16) {
  simStore.m.clear();
  simFlash.blank(megabytes << 20);
  simChip.size = 4 << 20;
  simReset = ESP_RST_POWERON;
  simClock = -1;
  WiFi = SimWifi();
  inverter = i; simWires = w; simSender = sender;
  restart();
}
static void run(uint32_t ms) { for (uint64_t end = simMs + ms; simMs < end;) engine.step(); }
static std::string state() { return web.get("/api/state"); }
static bool has(const std::string& s, const char* part) { return s.find(part) != std::string::npos; }
static std::string change(const std::string& id, float v) { return engine.change(id, v, "app").code; }
static std::string field(const std::string& json, const std::string& key) {  // the plain value after "key":
  size_t at = json.find("\"" + key + "\":");
  if (at == std::string::npos) return "";
  at += key.size() + 3;
  int depth = 0;
  size_t e = at;
  for (bool quoted = false; e < json.size(); e++) {
    char c = json[e];
    if (c == '"') quoted = !quoted;
    if (quoted) continue;
    if (c == '[' || c == '{') depth++;
    if (c == ']' || c == '}') { if (!depth) break; depth--; }
    if (c == ',' && !depth) break;
  }
  return json.substr(at, e - at);
}
static void setClockTo(int y, int mo, int d, int h, int mi) {
  struct tm t = {};
  t.tm_year = y - 1900; t.tm_mon = mo - 1; t.tm_mday = d; t.tm_hour = h; t.tm_min = mi;
  simClock = (int64_t)mktime(&t) - simSeconds();
}

struct Listed { std::string id; char kind; float value; std::vector<float> options, range; float off; };
static std::vector<Listed> settingsNow() {  // read back from the JSON, as the app sees it
  std::vector<Listed> v;
  std::string s = web.get("/api/settings");
  for (size_t at = s.find("{\"id\":\""); at != std::string::npos; at = s.find("{\"id\":\"", at + 1)) {
    std::string one = s.substr(at, s.find('}', at) - at + 1);
    Listed l;
    auto bare = [&one](const char* k) { std::string f = field(one, k); return f.size() > 1 && f[0] == '"' ? f.substr(1, f.size() - 2) : f; };
    auto many = [&bare](const char* k) {
      std::vector<float> o;
      std::string f = bare(k);
      if (f.size() > 2) for (auto& x : pi::split(f.substr(1, f.size() - 2), ',')) o.push_back(strtof(x.c_str(), nullptr));
      return o;
    };
    l.id = bare("id"); l.kind = bare("k")[0];
    l.value = bare("v") == "null" || bare("v").empty() ? NAN : strtof(bare("v").c_str(), nullptr);
    l.options = many("o"); l.range = many("r");
    l.off = bare("off").empty() ? NAN : strtof(bare("off").c_str(), nullptr);
    v.push_back(l);
  }
  return v;
}
static float nowOf(const std::string& id) { for (auto& l : settingsNow()) if (l.id == id) return l.value; return NAN; }

// ---------- 1. frames ----------

static void frames() {
  std::string b;
  auto raw = [](const char* s, size_t n) { return std::string(s, n); };
#define RAW(s) raw(s, sizeof(s) - 1)
  SAME(pi::withCrc("QPI"), std::string("QPI\xBE\xAC"));
  SAME(pi::withCrc("QPIGS"), std::string("QPIGS\xB7\xA9"));
  SAME(pi::withCrc("POP02"), std::string("POP02\xE2\x0B"));  // the CRC is E20A, a line feed is raised
  CHECK(pi::unframe(RAW("(PI30\x9a\x0b"), '(', b) && b == "PI30");
  CHECK(pi::unframe(RAW("(ACK\x39\x20"), '(', b) && b == "ACK");
  CHECK(pi::unframe(RAW("(NAK\x73\x73"), '(', b) && b == "NAK");
  CHECK(pi::unframe(RAW("\x00\xff((ACK\x39\x20"), '(', b) && b == "ACK");  // noise before the frame
  CHECK(!pi::unframe(RAW("(ACK\x39\x21"), '(', b) && !pi::unframe("(", '(', b) && !pi::unframe("", '(', b) && !pi::unframe("garbage", '(', b));

  Live l;
  CHECK(pi::unframe(RAW("(227.2 50.0 230.3 50.0 0829 0751 010 447 54.50 020 083 0054 02.7 323.6 00.00 00000 00010110 00 00 00879 010\xf1\x8c"), '(', b) && Pi30::parseLive(b, l));
  CHECK(nearly(l.gridV, 227.2) && l.loadW == 751 && nearly(l.battV, 54.5) && l.battPct == 83 && l.chargeA == 20 && l.dischargeA == 0 && nearly(l.pvV[0], 323.6) && l.pvW[0] == 879 && !l.changed);
  Live old;  // a model with a charger that reports the current into the battery
  CHECK(pi::unframe(RAW("(000.0 00.0 230.0 49.9 0161 0119 003 460 57.50 012 100 0069 0014 103.8 57.45 00000 00110110 00 00 00856 010\x24\x8c"), '(', b) && Pi30::parseLive(b, old) && old.pvW[0] == 856);
  CHECK(Pi30::parseLive(b.substr(0, b.find(" 00110110")), old) && nearly(old.pvW[0], 14 * 57.5));
  CHECK(!Pi30::parseLive("227.2 50.0", l) && !Pi30::parseLive("227.2 50.0 230.3 xx 0829 0751 010 447 54.50 020 083 0054 02.7 323.6 00.00 00000", l));
  CHECK(pi::unframe(RAW("(03.1 327.3 01026 \xc9\x8b"), '(', b));
  Pi30::parsePv2(b, l);
  CHECK(l.pvInputs == 2 && l.pvW[1] == 1026 && l.solarW() == 879 + 1026);
  CHECK(pi::unframe(RAW("(00000100000000001000000000000000\x56\xA6"), '(', b));
  SAME(Pi30::parseStatus(b, false).warnings, (std::vector<std::string>{"overload"}));  // "no grid" is not a warning
  SAME(Pi30::parseStatus("010000000000000000000000000000000501", true).fault, 5);
  SAME(Pi30::parseStatus("010000000000000000000000000000005100", false).fault, 5);

  std::vector<std::string> f;
  SAME(Pi18::frame('P', "PI"), std::string("^P005PI\x71\x8B\r"));
  SAME(Pi18::frame('P', "PIRI").substr(0, 9), std::string("^P007PIRI"));
  SAME(Pi18::frame('S', "MUCHGC0,030").substr(0, 5), std::string("^S014"));
  CHECK(Pi18::parseReply(RAW("^D00518;\x03"), f) && f.size() == 1 && f[0] == "18");
  CHECK(Pi18::parseReply(RAW("^D01105580051\x0b\x9f"), f) && f[0] == "05580051");
  CHECK(Pi18::parseReply(RAW("^D034010,020,030,040,050,060,070,080\x16" "1"), f) && f.size() == 8 && f[7] == "080");
  CHECK(!Pi18::parseReply(RAW("^1\x0b\xc2"), f) && pi::unframe(RAW("^1\x0b\xc2"), '^', b) && b == "1" && pi::unframe(RAW("^0\x1b\xe3"), '^', b) && b == "0");
  Live v;
  CHECK(Pi18::parseLive(pi::split("2232,499,2232,499,0971,0710,019,008,000,000,000,000,000,044,000,000,0520,0000,1941,0000,0,2,0,1,0,2,1,0", ','), v));
  CHECK(nearly(v.gridV, 223.2) && v.loadW == 710 && v.pvW[0] == 520 && nearly(v.pvV[0], 194.1) && v.gridW == 190 && v.pvInputs == 1);

  // From the Modbus document: read 202 to 204, and set the output voltage to 220 V.
  SAME(Smg::withCrc(RAW("\x01\x03\x00\xCA\x00\x03")), RAW("\x01\x03\x00\xCA\x00\x03\x25\xF5"));
  CHECK(Smg::checked(RAW("\x01\x03\x06\x08\xFC\x13\x88\x04\xB0\xF7\xF3")) && Smg::checked(RAW("\x01\x10\x01\x40\x00\x01\x01\xE1")));
  SAME(Smg::withCrc(RAW("\x01\x10\x01\x40\x00\x01\x02\x08\x98")), RAW("\x01\x10\x01\x40\x00\x01\x02\x08\x98\xBE\x3A"));
}

// ---------- 2. what the pins feel, whatever the parts are like, and finding every inverter over every way of wiring ----------

static std::string feels(int resistorOn) {  // for each way of wiring: the letter of the pin with the resistor, then of the other
  std::string all;
  for (const char* w : {"d", "1", "n", "2", "d off", "r", "+", "b"}) {
    simWires = w[0]; simOff = w[1]; simSender = resistorOn;
    Wires x;
    x.begin();
    x.open();
    Felt f = x.felt();
    if (!all.empty()) all += ' ';
    all += resistorOn == PIN_A ? std::string{f.a, f.b} : std::string{f.b, f.a};
  }
  simOff = false;
  return all;
}

static void feeling() {
  const std::string right = "ll ln nn rn rl lr hn hn";
  for (int pin : {PIN_A, PIN_B}) for (float rests : {-5.0f, -12.0f}) for (float r : {20.0f, 33.0f, 47.0f, 68.0f}) for (float in : {3.0f, 7.0f}) for (float pull : {30.0f, 80.0f})
    for (float limit : {0.83f, 2.47f}) for (float meter : {0.92f, 1.08f}) {
      simRests = rests; simResistor = r; simInput = in; simPullK = r > 30 && r < 50 ? pull : fmaxf(35, fminf(60, pull)); simThreshold = limit; simMeter = meter;
      SAME(feels(pin), right);
    }
  simUsual();
  simHum = 0.4f;
  SAME(feels(PIN_A), right);
  simUsual();
}

static uint32_t untilLinked() {
  uint64_t from = simMs;
  while (simMs - from < 90000 && !has(state(), "\"linked\":true")) engine.step();
  return (uint32_t)(simMs - from);
}

static void finding() {
  Axpert max2(Axpert::Max2), old(Axpert::Old), twin(Axpert::Twin);
  Infini infini;
  Registers modbus;
  struct { Pretend* i; const char* name; } all[] = {{&max2, "PI30"}, {&old, "PI30"}, {&twin, "PI30"}, {&infini, "PI18"}, {&modbus, "Modbus"}};
  for (auto& a : all) for (char w : {'d', 'b'}) for (int sender : {32, 33}) {
    a.i->orders.clear();
    fresh(a.i, w, sender);
    run(40000);
    std::string s = state();
    CHECK(has(s, "\"linked\":true"));
    SAME(field(s, "talks"), "\"" + std::string(a.name) + "\"");
    SAME(field(s, "direct"), std::string(w == 'd' ? "true" : "false"));
    CHECK(field(s, "loadW") == "751" && field(s, "battV") == "54.5" && field(s, "soc") == "83" && settingsNow().size() > 15);
    CHECK(a.i->orders.empty());  // only questions were asked
  }
  // The way of the guide is tried first, and after a loss the way that worked.
  fresh(&max2);
  uint32_t first = untilLinked();
  fresh(&max2, 'd', 33);
  uint32_t second = untilLinked();
  inverter = nullptr;
  while (has(state(), "\"linked\":true")) engine.step();
  inverter = &max2;
  uint32_t again = untilLinked();
  printf("  linked after %u ms, the other way round after %u ms, again after a loss after %u ms\n", first, second, again);
  CHECK(first < 4000 && second < 25000 && again < 4000);
  fresh(&max2);  // a few inverters rest at 0 V: the box misses the voltage, but finds them all the same
  simRests = 0;
  CHECK(untilLinked() < 4000 && has(state(), "\"a\":\"r\""));
  simUsual();
  // Nothing connected, one wire loose, switched off, and an inverter that is switched on later.
  fresh(&max2, 'n');
  run(30000);
  CHECK(has(state(), "\"linked\":false") && has(state(), "\"a\":\"n\",\"b\":\"n\"") && has(state(), "\"heard\":false"));
  fresh(&max2, '1');
  run(30000);
  CHECK(has(state(), "\"linked\":false") && has(state(), "\"a\":\"l\",\"b\":\"n\""));
  fresh(nullptr);
  run(30000);
  CHECK(has(state(), "\"linked\":false") && has(state(), "\"a\":\"l\",\"b\":\"l\"") && settingsNow().empty());
  CHECK(change("output", 1) == "offline");
  inverter = &max2;
  run(30000);
  CHECK(has(state(), "\"linked\":true"));
  // One that knows the first question but gives no readings: never shown as connected, and the report holds what it said.
  struct Stranger : Axpert {
    Stranger() : Axpert(Max2) {}
    std::string answer(const std::string& in, uint32_t rate) override { return starts(in, "QPIGS") ? pi::withCrc("(NAK") + '\r' : Axpert::answer(in, rate); }
  } stranger;
  fresh(&stranger);
  for (int i = 0; i < 60; i++) {
    engine.step();
    std::string s = state();
    CHECK(has(s, "\"linked\":false") && has(s, "\"ever\":false") && !has(s, "\"live\"") && (i < 3 || has(s, "\"heard\":true")));
    if (i >= 3) CHECK(has(web.get("/api/report"), "\"QPIGS\":\"NAK\""));
  }
  inverter = nullptr;
  run(40000);
  CHECK(has(state(), "\"heard\":false") && has(web.get("/api/report"), "\"QPIGS\":\"NAK\""));
  CHECK(!has(web.get("/api/events"), "lost") && !has(web.get("/api/events"), "found"));
}

// ---------- 3. every setting of every inverter, every kind of value ----------

static void everySetting(Pretend* i, const char* name, size_t least) {
  fresh(i);
  run(20000);
  auto all = settingsNow();
  CHECK(all.size() >= least);
  if (all.size() < least) printf("  %s offers only %d settings\n", name, (int)all.size());
  int done = 0;
  std::vector<std::string> failed;
  for (auto& s : all) {
    if (s.id == "outMode" || s.id == "factory") continue;  // tried below
    std::vector<float> tries;
    if (s.kind == 'a') tries = {1};
    else if (s.kind == 'b') tries = {1 - s.value, s.value};
    else if (s.kind == 'c') { tries = s.options; if (isfinite(s.value)) tries.push_back(s.value); }
    else if (s.kind == 't') tries = {1035, 0};
    else {
      for (float v : {s.value + s.range[2], s.value - s.range[2]}) if (v >= s.range[0] && v <= s.range[1]) tries.push_back(v);
      if (isfinite(s.off)) tries.push_back(s.off);
      tries.push_back(s.value);
    }
    for (float v : tries) {
      size_t before = i->orders.size();
      float was = nowOf(s.id);
      std::string r = change(s.id, v);
      bool special = s.kind == 'a' || s.id == "logMin";
      if (r == "same") { if (i->orders.size() != before || !nearly(was, v)) failed.push_back(s.id + " same?"); continue; }
      if (r == "refused" || r == "under" || r == "over") {  // the lists are a little longer than what some models take; nothing may have moved
        if (!nearly(nowOf(s.id), was)) failed.push_back(s.id + " moved after " + r);
        if (r != "refused" && i->orders.size() != before) failed.push_back(s.id + " sent in spite of " + r);
        continue;
      }
      if (special ? r != "sent" : r != "done" || !nearly(nowOf(s.id), v)) failed.push_back(s.id + "=" + Engine::plain(v) + " " + r);
      else done++;
    }
    size_t before = i->orders.size();
    float wrong = s.kind == 'n' ? s.range[1] + 1 : s.kind == 't' ? 1500 : 77;
    if (change(s.id, wrong) != "range" || change(s.id, NAN) != "range" || i->orders.size() != before) failed.push_back(s.id + " took a wrong value");
  }
  SAME(failed, std::vector<std::string>());
  CHECK(done > (int)all.size());
  size_t before = i->orders.size();
  CHECK(change("PBT", 1) == "unknown" && change("", 1) == "unknown" && i->orders.size() == before);
  printf("  %-9s %2d settings, %3d changes confirmed\n", name, (int)all.size(), done);
}

static void settings() {
  Axpert max2(Axpert::Max2), max(Axpert::Max2), old(Axpert::Old), twin(Axpert::Twin), lithium(Axpert::Twin);
  lithium.type = 8;
  max.ledBright = 5; max.ledEffect = 2; max.ledShows = -1;
  Infini infini, infiniTwin;
  infiniTwin.twin = true;
  Registers wide, narrow(false);
  max2.eq = max.eq = twin.eq = 1;
  everySetting(&max2, "MAX II", 39);
  everySetting(&max, "MAX", 38);
  everySetting(&old, "old", 24);
  everySetting(&twin, "Twin", 45);
  everySetting(&infini, "Infini", 26);
  everySetting(&infiniTwin, "Infini Tw", 35);
  everySetting(&wide, "Modbus", 30);
  everySetting(&narrow, "Modbus 1", 24);

  // Exactly what goes over the wire.
  fresh(&max2);
  run(20000);
  max2.orders.clear();
  CHECK(change("output", 2) == "done" && change("output", 2) == "same" && change("charger", 3) == "done" && change("maxCharge", 120) == "done");
  CHECK(change("toBattV", 0) == "done" && change("bulkV", 57.6f) == "done" && change("equalizeV", 59.2f) == "done" && change("buzzer", 0) == "done");
  SAME(max2.orders, (std::vector<std::string>{"POP02", "PCP03", "MNCHGC0120", "PBDV00.0", "PCVV57.6", "PBEQV59.20", "PDa"}));
  fresh(&max);
  run(20000);
  CHECK(nowOf("ledEffect") == 12 && change("ledEffect", 13) == "done" && max.ledEffect == 3 && change("ledEffect", 1) == "range" && !isfinite(nowOf("ledShows")));
  CHECK(change("ledBright", 1) == "done" && change("ledBright", 9) == "done" && change("ledBright", 1) == "done");
  fresh(&max);
  run(20000);
  CHECK(change("ledBright", 9) == "range" && change("ledBright", 0) == "refused" && change("ledBright", 9) == "done" && max.ledBright == 9);
  old.maxTotal = 60;
  fresh(&old);
  run(20000);
  old.orders.clear();
  CHECK(change("maxCharge", 50) == "done" && old.maxTotal == 50);  // the older forms are tried one after the other
  SAME(old.orders, (std::vector<std::string>{"MNCHGC0050", "MNCHGC050", "MCHGC050"}));
  CHECK(!isfinite(nowOf("equalize")) && !isfinite(nowOf("second")) && !isfinite(nowOf("maxDischarge")));  // not offered when the inverter does not have them
  twin.type = 2;
  fresh(&twin);
  run(20000);
  twin.orders.clear();
  CHECK(change("secondFrom", 8) == "done" && change("secondTo", 17) == "done" && change("secondMin", 999) != "range" && change("second", 0) == "done");
  CHECK(twin.orders[0] == "PTOPS08 23" && twin.orders[1] == "PTOPS08 17" && twin.l2 == 0);
  CHECK(isfinite(nowOf("secondV")) && !isfinite(nowOf("toGridPct")));
  fresh(&lithium);
  run(20000);
  CHECK(isfinite(nowOf("toGridPct")) && isfinite(nowOf("secondPct")) && !isfinite(nowOf("toGridV")) && change("cutoffPct", 7) == "done" && lithium.pctCut == 7);

  // Values that do not fit together are not sent at all.
  fresh(&max2);
  max2.bulk = 56.4f; max2.flt = 54; max2.type = 2; max2.toBatt = 54;
  run(20000);
  max2.orders.clear();
  Outcome o = engine.change("bulkV", 53, "app");
  CHECK(!strcmp(o.code, "under") && o.ref == "floatV" && !o.ok());
  o = engine.change("floatV", 57, "app");
  CHECK(!strcmp(o.code, "over") && o.ref == "bulkV");
  CHECK(change("floatV", 56.4f) == "done" && max2.orders.size() == 1);
  CHECK(change("cutoffV", 47) == "over" && change("toGridV", 44) == "under");

  // Refused, ignored, silent.
  max2.type = 0;  // battery values can only be set for a user-defined battery
  engine.askAgain();
  run(3000);
  CHECK(change("bulkV", 57) == "refused" && nearly(nowOf("bulkV"), 56.4));
  max2.deaf = true;
  CHECK(change("output", 1) == "ignored" && nowOf("output") == 2);  // it said ACK, but the read back decides
  max2.deaf = false;
  inverter = nullptr;
  CHECK(change("output", 1) == "unclear");
  inverter = &max2;
  CHECK(change("outMode", 1) == "refused" && change("factory", 1) == "sent");
  run(3000);
  CHECK(nowOf("output") == 0 && nowOf("battType") == 0);
}

// ---------- 4. energy, history, events ----------

static void energy() {
  Axpert a(Axpert::Max2);
  fresh(&a);
  setClockTo(2026, 12, 27, 10, 0);
  a.clock = "20261227100000";
  a.p.loadW = 1000; a.p.pvW[0] = 2000; a.p.pvW[1] = 1000; a.p.battV = 50; a.p.chargeA = 30; a.p.gridV = 230;  // 1000 W are left over
  run(20000);
  CHECK(field(state(), "gridW") == "0" && field(state(), "solarW") == "3000" && field(state(), "battW") == "1500");
  run(3600000);
  auto day = [] { std::string t = field(state(), "today"); return pi::split(t.substr(1, t.size() - 2), ','); };
  auto d = day();
  CHECK(d[0] == "20261227" && nearly(pi::num(d[1]), 3000, 40) && nearly(pi::num(d[2]), 1000, 15) && nearly(pi::num(d[3]), 1500, 20) && d[4] == "0" && d[5] == "0");
  CHECK(nearly(pi::num(d[7]), 60, 1) && nearly(pi::num(d[8]), 60, 1) && d[9] == "3000" && d[10] == "1000");
  a.p.pvW[0] = a.p.pvW[1] = 0;  // night on the grid: home and battery are bought
  run(1800000);
  d = day();
  CHECK(nearly(pi::num(d[5]), 1250, 25) && field(state(), "gridW") == "2500" && field(state(), "gridSure") == "false");
  a.p.gridV = 0; a.p.mode = 'B'; a.p.chargeA = 0; a.p.dischargeA = 21;  // load shedding
  run(1800000);
  d = day();
  CHECK(nearly(pi::num(d[7]), 90, 1) && nearly(pi::num(d[8]), 120, 1) && nearly(pi::num(d[4]), 525, 15) && field(state(), "gridW") == "0");

  std::string h = web.get("/api/history");
  std::string log = field(h, "log");
  int n = 0;
  for (size_t at = log.find("[1"); at != std::string::npos; at = log.find("[1", at + 1)) n++;
  CHECK(n >= 23 && n <= 25);
  CHECK(has(log, ",3000,1000,1500,0,83,5,50.0,100]") && has(log, ",0,1000,-1050,0,83,0,50.0,100]"));
  std::string later = web.get("/api/history?after=" + std::to_string(Engine::clockNow() - 900));
  CHECK(later.size() < h.size() / 4);

  // Power cut to the ESP32 in the evening: the day goes on where it was.
  float solar = pi::num(d[1]);
  run(600000);
  restart();
  setClockTo(2026, 12, 27, 13, 0);
  run(20000);
  CHECK(nearly(pi::num(day()[1]), solar, 5) && pi::num(day()[8]) >= 119);
  // Midnight: a new day, the old one is kept, also over a restart.
  setClockTo(2026, 12, 27, 23, 59);
  run(180000);
  CHECK(day()[0] == "20261228" && pi::num(day()[2]) < 60);
  std::string days = field(web.get("/api/history"), "days");
  CHECK(has(days, "[20261227,") && has(days, "[20261228,"));
  run(600000);
  restart();
  setClockTo(2026, 12, 29, 6, 0);
  run(20000);
  days = field(web.get("/api/history"), "days");
  CHECK(has(days, "[20261227,") && has(days, "[20261228,") && has(days, "[20261229,"));

  // Without a clock nothing is lost: it counts, and the phone brings the time.
  fresh(&a);
  a.p.loadW = 1200;
  a.clock = "20200101000000";  // the inverter's clock is wrong too
  run(1800000);
  CHECK(day()[0] == "0" && nearly(pi::num(day()[2]), 600, 15));
  setClockTo(2026, 12, 30, 9, 0);
  int64_t good = simClock + simSeconds();
  simClock = -1;
  web.get("/api/state?now=" + std::to_string(good));
  run(5000);
  CHECK(day()[0] == "20261230" && nearly(pi::num(day()[2]), 600, 15));
  // What happened before the clock was set gets its time afterwards.
  CHECK(nearly(atof(web.get("/api/events").c_str() + 4), good - 1800, 3));
  run(1900000);
  CHECK(a.clock.substr(0, 8) == "20261230");  // and the inverter's clock is put right
}

static std::vector<std::string> newEvents(size_t& seen) {
  std::vector<std::string> v;
  std::string e = web.get("/api/events");
  for (size_t at = e.find('[', 1); at != std::string::npos; at = e.find('[', at + 1)) {
    auto f = pi::split(e.substr(at + 1, e.find(']', at) - at - 1), ',');
    if ((size_t)atoi(f[0].c_str()) <= seen) continue;
    seen = atoi(f[0].c_str());
    std::string t = f[2].substr(1, f[2].size() - 2) + " " + f[3].substr(1, f[3].size() - 2);
    if (t.back() == ' ') t.pop_back();
    v.push_back(t);
  }
  return v;
}

static void events() {
  typedef std::vector<std::string> V;
  Axpert a(Axpert::Max2);
  fresh(&a);
  size_t seen = 0;
  SAME(newEvents(seen), V{"start"});
  run(30000);
  SAME(newEvents(seen), V{});
  a.p.gridV = 0; a.p.mode = 'B';
  a.p.warn[5] = '1';
  run(20000);
  SAME(newEvents(seen), V{"gridOff"});
  a.p.gridV = 228;  // a single flicker is not an event
  engine.step();
  a.p.gridV = 0;
  run(10000);
  SAME(newEvents(seen), V{});
  a.p.gridV = 228; a.p.mode = 'L'; a.p.warn[5] = '0';
  run(20000);
  SAME(newEvents(seen), V{"gridOn"});
  a.p.soc = 19;
  run(10000);
  a.p.soc = 21;
  run(10000);
  a.p.soc = 20;
  run(10000);
  SAME(newEvents(seen), V{"low 19"});  // once, not at every wobble
  a.p.soc = 60;
  a.p.warn[16] = '1';
  run(10000);
  SAME(newEvents(seen), V{"warn overload"});
  a.p.mode = 'F'; a.p.warn = "010000001000000010000000000000000701";
  run(10000);
  auto e = newEvents(seen);
  CHECK(e.size() == 3 && e[0] == "fault 7");
  CHECK(field(state(), "fault") == "7" && field(state(), "mode") == "\"F\"");
  a.p.mode = 'L'; a.p.warn = std::string(36, '0');
  run(10000);
  CHECK(field(state(), "fault") == "0" && newEvents(seen).empty());
  a.output = 2;  // changed on the inverter's own screen
  run(70000);
  SAME(newEvents(seen), V{"set screen output 0 2"});
  change("output", 1);
  run(70000);
  SAME(newEvents(seen), V{"set app output 2 1"});  // our own change is not reported twice
  inverter = nullptr;
  run(60000);
  SAME(newEvents(seen), V{"lost"});
  CHECK(has(state(), "\"linked\":false") && has(state(), "\"ever\":true") && settingsNow().empty() && change("output", 2) == "offline");
  inverter = &a;
  run(30000);
  SAME(newEvents(seen), V{"found PI30"});
  CHECK(nowOf("output") == 1);
  // A line full of noise: wrong replies are dropped, right ones are used.
  for (int i = 0; i < 200; i++) { Serial2.in.push_back((char)(i * 37)); if (i % 20 == 0) engine.step(); }
  CHECK(has(state(), "\"linked\":true"));
}

// ---------- 5. timers and the copy of the settings ----------

static void timers() {
  Axpert a(Axpert::Max2);
  fresh(&a);
  setClockTo(2026, 12, 28, 16, 50);  // a Monday
  run(20000);
  CHECK(!engine.setTimers("1 127 1020 battType 2") && !engine.setTimers("1 127 1500 output 2") && !engine.setTimers("nonsense"));
  CHECK(engine.setTimers("1 127 1020 output 2;1 31 1320 output 1;0 127 1021 charger 3;1 96 1022 charger 1"));
  a.orders.clear();
  run(11 * 60000);
  CHECK(a.output == 2 && a.orders == std::vector<std::string>{"POP02"} && a.charger == 2);  // 17:00, not the one switched off, not Saturday's
  change("output", 0);
  run(5 * 60000);
  CHECK(a.output == 0);  // changed by hand afterwards: left alone
  restart();
  setClockTo(2026, 12, 28, 21, 59);
  a.deaf = true;
  run(5 * 60000);
  CHECK(a.output == 0);
  a.deaf = false;
  run(2 * 60000);
  CHECK(a.output == 1);  // kept over the restart, and tried again until the inverter took it
  CHECK(has(web.get("/api/settings"), "\"timers\":\"1 127 1020 output 2;1 31 1320 output 1;0 127 1021 charger 3;1 96 1022 charger 1\""));
  setClockTo(2027, 1, 2, 16, 59);  // Saturday
  run(5 * 60000);
  CHECK(a.output == 2 && a.charger == 1);
}

static void copies() {
  Axpert a(Axpert::Max2);
  a.eq = 1;
  fresh(&a);
  setClockTo(2026, 12, 27, 10, 0);
  run(20000);  // the first copy is made by itself
  CHECK(has(web.get("/api/settings"), "\"output\":0.0") && !has(web.get("/api/settings"), "\"copyAt\":0"));
  // Everything changed, with a battery type that locks the voltages.
  a.output = 2; a.charger = 3; a.maxTotal = 100; a.type = 0; a.bulk = 60; a.flt = 59; a.toGrid = 49; a.flags['a'] = false; a.eqMin = 90;
  run(70000);
  CHECK(engine.startRestore() && !engine.startRestore());
  run(30000);
  CHECK(a.output == 0 && a.charger == 2 && a.maxTotal == 60 && a.type == 2 && nearly(a.bulk, 56.4) && nearly(a.flt, 54) && a.toGrid == 46 && a.flags['a'] && a.eqMin == 60);
  CHECK(field(state(), "restore") == "\"9\"");
  change("output", 1);
  CHECK(engine.saveCopy() && has(web.get("/api/settings"), "\"output\":1.0"));
  restart();
  run(20000);
  CHECK(has(web.get("/api/settings"), "\"output\":1.0"));
}

// ---------- 6. the app's way in ----------

static void access() {
  Axpert a(Axpert::Max2);
  fresh(&a);
  run(20000);
  a.orders.clear();
  CHECK(has(state(), "\"setup\":false"));
  CHECK(has(web.post("/api/set", "id=output&value=2", ""), "\"code\":\"setup\"") && web.code == 403);
  CHECK(has(web.post("/api/setup", "ssid=Home&pass=password1", "12"), "badpin") && has(web.post("/api/setup", "ssid=Home&pass=password1", "12a4"), "badpin"));
  CHECK(has(web.post("/api/setup", "ssid=&pass=password1", "1234"), "ssid") && has(web.post("/api/setup", "ssid=Home&pass=short", "1234"), "wifipass"));
  CHECK(has(state(), "\"setup\":false"));  // a mistake does not set the PIN
  CHECK(has(web.post("/api/setup", "ssid=My+Home%26Co&pass=pass%20word1", "1234"), "\"ok\":true") && wifiName == "My Home&Co" && wifiPass == "pass word1" && WiFi.joined == "My Home&Co");
  CHECK(has(web.post("/api/setup", "ssid=Evil&pass=password1", "9999"), "\"pin\"") && wifiName == "My Home&Co");
  CHECK(has(web.post("/api/set", "id=output&value=2", "0000"), "\"pin\"") && a.orders.empty());
  CHECK(has(web.post("/api/set", "id=output&value=2", "1234"), "\"code\":\"done\"") && web.code == 200 && a.output == 2);
  CHECK(has(web.post("/api/set", "id=output&value=7", "1234"), "\"code\":\"range\"") && has(web.post("/api/set", "id=output&value=x", "1234"), "range") && web.code == 409);
  CHECK(has(web.post("/api/set", "id=bulkV&value=50", "1234"), "\"code\":\"under\",\"ref\":\"floatV\""));
  for (int i = 0; i < 5; i++) web.post("/api/set", "id=output&value=1", "9999");
  CHECK(has(web.post("/api/set", "id=output&value=1", "1234"), "locked") && web.code == 429 && a.output == 2);
  simMs += 61000;
  CHECK(has(web.post("/api/set", "id=output&value=1", "1234"), "done"));
  CHECK(has(web.post("/api/config", "name=Ghar&low=35&clock=0", "1234"), "done") && has(state(), "\"name\":\"Ghar\"") && has(state(), "\"low\":35"));
  CHECK(has(web.post("/api/config", "server=http://evil.example/exec", "1234"), "address") && has(web.post("/api/config", "newpin=12", "1234"), "badpin"));
  CHECK(has(web.post("/api/config", "newpin=8642", "1234"), "done") && has(web.post("/api/set", "id=output&value=2", "1234"), "\"pin\"") && has(web.post("/api/set", "id=output&value=2", "8642"), "done"));
  CHECK(has(web.post("/api/timers", "timers=1+127+1020+output+2", "8642"), "done") && has(web.post("/api/timers", "timers=1+127+9999+output+2", "8642"), "range"));
  CHECK(has(web.get("/api/scan"), "\"busy\":true") && has(web.get("/api/scan"), "[\"PTCL-BB\",-62,true]"));
  CHECK(has(web.get("/api/report"), "\"QPIGS\":\"227.2 50.0") && has(web.get("/api/report"), "\"QDOP\":\"NAK\""));
  web.get("/nothing");
  CHECK(web.code == 302);  // while its own Wi-Fi is on every address leads to the app
  web.get("/api/nothing");
  CHECK(web.code == 404);
  web.get("/");
  CHECK(web.code == 200 && web.out["Content-Encoding"] == "gzip" && web.body.size() == sizeof PAGE);
  web.request(HTTP_GET, "/", {{"if-none-match", PAGE_TAG}}, "");
  CHECK(web.code == 304);

  auto upload = [](const std::string& file, const char* p) {
    web.request(HTTP_POST, "/api/update", {{"x-pin", p}, {"content-type", "multipart/form-data; boundary=XX"}},
                "--XX\r\nContent-Disposition: form-data; name=\"f\"; filename=\"a.bin\"\r\n\r\n" + file + "\r\n--XX--\r\n");
    return web.body;
  };
  std::string program = "\xE9" + std::string(5000, 'x');
  Update = SimUpdate();
  CHECK(has(upload(program, "1111"), "\"pin\"") && Update.got.empty());
  CHECK(has(upload("not a program", "8642"), "badfile") && has(upload(program, "8642"), "done") && Update.installed && Update.got == program);

  auto loops = [](uint32_t ms) { for (uint64_t end = simMs + ms; simMs < end && !ESP.restarted;) loop(); return ESP.restarted; };
  CHECK(!loops(500) && loops(2000));  // it starts again with the new program, but answers first
  ESP.restarted = false;
  restartAt = 0;
  restart();

  // The new program is on trial for three minutes. Until then the bootloader would bring back the old one at the next start.
  auto tried = [] { simOta.state = ESP_OTA_IMG_PENDING_VERIFY; ESP.restarted = false; restartAt = 0; restart(); };
  auto kept = [] { return simOta.state == ESP_OTA_IMG_VALID; };
  CHECK(!loops(200000) && simOta.state == ESP_OTA_IMG_UNDEFINED);  // one that came over a cable is not
  tried();
  CHECK(!loops(178000) && !kept() && !loops(4000) && kept());
  tried();  // the owner uses it: another update, or a new Wi-Fi, after which the box starts again
  CHECK(has(upload(program, "1111"), "\"pin\"") && !kept() && has(upload("not a program", "8642"), "badfile") && kept());
  tried();
  restartAt = millis() + 1;
  CHECK(loops(1000) && kept());
  simOta = SimOta();
  ESP.restarted = false;
  restartAt = 0;
  restart();

  // The BOOT button gives the box back to someone who forgot the PIN, but keeps the history. A short touch does nothing.
  for (int i = 0; i < 4; i++) {
    simMs += 1000 - simMs % 1000 + i;
    simBoot = true;
    CHECK(!loops(4000));
    simBoot = false;
    CHECK(!loops(100));
  }
  CHECK(has(state(), "\"setup\":true"));
  simBoot = true;
  CHECK(loops(6000));
  simBoot = false;
  ESP.restarted = false;
  restart();
  CHECK(has(state(), "\"setup\":false") && has(state(), "\"name\":\"Ghar\""));

  // After the set-up its own Wi-Fi stays for two more minutes, so the phone in it can read the new address.
  for (int i = 0; i < 4; i++) {
    fresh(&a);
    loops(1000);
    CHECK(apOn);
    simMs += 1000 - simMs % 1000 + i;
    web.post("/api/setup", "ssid=Home&pass=password1", "1234");
    loops(100000);
    CHECK(apOn && has(state(), "\"online\":true"));
    loops(30000);
    CHECK(!apOn);
  }
}

// ---------- 7. the link to the server ----------

static void internet() {
  Axpert a(Axpert::Max2);
  fresh(&a);
  setClockTo(2026, 12, 27, 10, 0);
  WiFi.state = WL_CONNECTED;
  std::vector<std::string> got;
  std::string reply = "ok\nnow 1766800000\nnext 60\n", once, url = "https://script.google.com/macros/s/AKfy/exec";
  int posts = 0;
  simServer = [&](const std::string& m, const std::string& u, const std::string& b) -> SimReply {
    if (m == "POST") { posts++; got.push_back(b); CHECK(u == url); return {302, "https://script.googleusercontent.com/macros/echo?x=1", ""}; }
    CHECK(has(u, "googleusercontent"));
    std::string now = once.empty() ? reply : once;
    once.clear();
    return {200, "", now};
  };
  auto net = [](uint32_t ms) { for (uint64_t end = simMs + ms; simMs < end;) { engine.step(); cloud.step(); } };
  net(30000);
  CHECK(posts == 0 && has(state(), "\"net\":{\"on\":false"));
  web.post("/api/setup", "ssid=Home&pass=password1", "1234");
  CHECK(has(web.post("/api/config", "server=" + url + "&join=K7M4-Q2XP", "1234"), "done"));
  reply = "ok\ntok abcdef0123456789abcdef\nnext 60\nhave 0\n";
  net(1000);
  CHECK(posts == 1 && has(got[0], "\"join\":\"K7M4-Q2XP\"") && has(got[0], "\"esp\":\"A1B2C3\"") && has(got[0], "\"settings\":{") && has(got[0], "\"days\":"));
  CHECK(!has(got[0], "\"log\":") && !has(got[0], "\"events\":["));  // first it asks what the server has already
  CHECK(!has(got[0], "1234"));  // the PIN never leaves the house
  CHECK(!has(got[0], "password1"));
  CHECK(has(state(), "\"net\":{\"on\":true,\"state\":\"ok\""));
  reply = "ok\nnext 60\nhave 0\n";
  net(120000);
  CHECK(posts == 3 && has(got[1], "\"tok\":\"abcdef0123456789abcdef\"") && !has(got[1], "join") && has(got[1], "\"log\":") && has(got[1], "\"events\":[[1,"));
  net(60000);
  CHECK(posts == 4 && !has(got[3], "\"settings\"") && !has(got[3], "\"days\":[") && !has(got[3], "\"events\":["));
  // A change from far away is carried out and reported at once.
  once = "ok\nnext 60\nset 17 output 2\nset 18 bulkV 50\n";
  size_t before = got.size();
  net(66000);
  CHECK(a.output == 2 && got.size() >= before + 2 && has(got[before + 1], "\"done\":[[\"17\",\"done\",\"\"],[\"18\",\"under\",\"floatV\"]]") && has(got[before + 1], "\"set\",\"net output 0 2\""));
  // When the grid goes, the server hears it within seconds.
  a.p.gridV = 0;
  before = got.size();
  net(15000);
  CHECK(got.size() == before + 1 && has(got.back(), "gridOff"));
  a.p.gridV = 230;
  net(15000);
  CHECK(got.size() == before + 2 && has(got.back(), "gridOn") && !has(got.back(), "gridOff"));
  // Samples are sent once, from the time the server already has.
  net(1200000);
  std::string log = field(got.back(), "log");
  CHECK(has(log, "[1"));
  std::string newest = log.substr(log.rfind('[') + 1, 10);
  reply = "ok\nnext 60\nhave " + newest + "\n";
  net(130000);
  CHECK(!has(field(got.back(), "log"), newest.c_str()));
  // The internet fails for two hours: nothing is lost, and the server is not flooded.
  auto works = simServer;
  int tries = 0;
  simServer = [&](const std::string& m, const std::string&, const std::string&) -> SimReply { if (m == "POST") tries++; return {-1, "", ""}; };
  net(7200000);
  CHECK(tries < 60 && has(state(), "\"state\":\"connect\""));
  simServer = works;
  net(700000);
  int samples = 0;
  for (auto& g : got) { std::string l = field(g, "log"); int n = 0; for (size_t at = l.find("[1"); at != std::string::npos; at = l.find("[1", at + 1)) n++; samples = std::max(samples, n); }
  CHECK(samples >= 24);
  // Said plainly when it is not the server that answers, or when it refuses.
  reply = "<html>Sign in";
  net(70000);
  CHECK(has(state(), "\"state\":\"notserver\""));
  reply = "no removed\n";
  net(700000);
  CHECK(has(state(), "\"state\":\"removed\""));
  // When the server is too busy to write everything down, everything is sent again.
  reply = "ok\nnext 60\n";
  net(700000);
  change("buzzer", 0);
  once = "no busy\n";
  before = got.size();
  net(100000);
  CHECK(got.size() >= before + 2 && has(got[before], "app buzzer 1 0") && has(got[before + 1], "app buzzer 1 0") && has(got[before + 1], "\"settings\":{") && !has(got.back(), "app buzzer"));
  once = "ok\nnext 60\ntimers 5 1 127 1020 output 1;1 127 60 charger 2\n";
  before = got.size();
  net(700000);
  bool told = false;
  for (size_t i = before; i < got.size(); i++) told = told || has(got[i], "[\"5\",\"done\",\"\"]");
  CHECK(told && has(web.get("/api/settings"), "\"timers\":\"1 127 1020 output 1;1 127 60 charger 2\""));
  // The token is kept over a restart.
  cloud.~Cloud();
  new (&cloud) Cloud(engine);
  restart();
  WiFi.state = WL_CONNECTED;
  before = got.size();
  net(70000);
  CHECK(got.size() > before && has(got[before], "\"tok\":\"abcdef0123456789abcdef\"") && has(got[before], "\"days\""));
  // After weeks without internet, and with a server that is connected only after weeks, it does not wait for millis() to come round.
  WiFi.state = 0;
  simMs += 26 * 86400000ull;
  net(5000);
  WiFi.state = WL_CONNECTED;
  before = got.size();
  net(20000);
  CHECK(got.size() > before);
  simMs += 9 * 86400000ull;
  for (int days = 0; days < 50; days += 5) {
    simMs += 5 * 86400000ull;
    web.post("/api/config", "server=" + url + "&join=K7M4-Q2XP", "1234");
    before = got.size();
    net(10000);
    CHECK(got.size() > before && has(got[before], "K7M4-Q2XP"));
  }
  simServer = nullptr;
}

// ---------- 8. the long memory ----------

static Record made(uint32_t n) {  // a record from which can be told whether it is whole
  Record r = {0, 1700000000 + n, 'm', 0, {0}, 0};
  for (int i = 0; i < 20; i++) r.data[i] = (uint8_t)(n * 7 + i);
  return r;
}
static void flash() {
  simStore.m.clear();
  srand(5);
  // The size of the memory decides how often and for how long.
  struct { uint32_t megabytes, every, days; } boards[] = {{4, 300, 12}, {8, 60, 85}, {16, 60, 267}, {32, 60, 267}};
  for (auto& b : boards) {
    simFlash.blank(b.megabytes << 20);
    simChip.size = 4 << 20;
    FlashLog l;
    l.begin();
    CHECK(l.works() && l.every == b.every && l.roomDays() == b.days && l.oldest() == 0 && l.minutes.next() == 0);
  }
  // Around and around on a small board. What is older than the ring is gone, everything else is there.
  simFlash.blank(4 << 20);
  auto all = [](FlashLog& l) { std::vector<uint32_t> v; l.each(0, UINT32_MAX, [&v](const Record& r, uint32_t t) { bool whole = !memcmp(r.data, made(t - 1700000000).data, 20); v.push_back(whole ? t - 1700000000 : 0xFFFFFFFF); return true; }); return v; };
  {
    FlashLog l;
    l.begin();
    const uint32_t places = l.minutes.places();
    CHECK(places == 28 * 128);
    for (uint32_t n = 0; n < places * 3 + 77; n++) CHECK(l.write(l.minutes, made(n)));
    auto v = all(l);
    CHECK(v.size() == places - 128 + 77 && v.back() == places * 3 + 76 && v.front() == places * 2 + 128);
    for (size_t i = 1; i < v.size(); i++) if (v[i] != v[i - 1] + 1) { CHECK(false); break; }
    FlashLog again;
    again.begin();
    CHECK(again.minutes.next() == places * 3 + 77 && all(again) == v && again.oldest() == 1700000000 + v.front());
    // from a certain time on
    uint32_t first = 0, n = 0;
    again.each(1700000000 + places * 3, 1700000000 + places * 3 + 50, [&](const Record&, uint32_t t) { if (!n++) first = t; return true; });
    CHECK(first == 1700000000 + places * 3 && n == 50);
  }
  CHECK(simFlash.wrong == 0);
  // The power goes at any moment while it writes or erases, thousands of times. Nothing that was written before is lost or damaged,
  // apart from what the ring has overtaken, and it always goes on.
  simFlash.blank(4 << 20);
  std::vector<uint32_t> written;  // the ones known to be complete
  std::vector<std::string> told;
  std::string text;
  uint32_t n = 1;
  for (int cut = 0; cut < 3000; cut++) {
    FlashLog l;
    l.begin();
    auto v = all(l);
    size_t from = written.size() > v.size() ? written.size() - v.size() : 0;
    bool half = !v.empty() && !written.empty() && v.back() != written.back();  // the last one was complete just before the power went
    if (half) { written.push_back(v.back()); from = written.size() - v.size(); }
    if (v.size() < std::min<size_t>(written.size(), 26 * 128) || !std::equal(v.begin(), v.end(), written.begin() + from)) { CHECK(false); break; }
    std::vector<std::string> d;
    l.notes(0, [&d](uint32_t, uint32_t, const std::string& t) { d.push_back(t); return true; });
    if (!d.empty() && d.back() == text && (told.empty() || told.back() != text)) told.push_back(text);
    size_t same = std::min<size_t>(told.size(), 60);
    if (d.size() < same || !std::equal(d.end() - same, d.end(), told.end() - same)) { CHECK(false); break; }
    simFlash.until = rand() % (cut % 3 ? 700 : 6000);
    try {
      for (;;) {
        if (rand() % 20 == 0) {
          text = std::to_string(n) + std::string(rand() % 60, (char)('a' + rand() % 26));
          for (auto& r : FlashLog::inRecords(text, n)) l.write(l.diary, r);
          told.push_back(text);
        }
        l.write(l.minutes, made(n));
        written.push_back(n++);
      }
    } catch (PowerCut&) { n++; }
    if (told.size() > 400) told.erase(told.begin(), told.end() - 200);
  }
  CHECK(n > 40000 && simFlash.wrong == 0);
  // Junk that was in the memory before is not taken for readings.
  for (auto& b : simFlash.m) b = (uint8_t)rand();
  FlashLog l;
  l.begin();
  CHECK(l.minutes.next() == 0 && l.diary.next() == 0);
  for (uint32_t i = 1; i < 300; i++) l.write(l.minutes, made(i));
  CHECK(all(l).size() == 299);
  simFlash.blank(16 << 20);
}

static std::vector<std::vector<double>> lines(const std::string& list) {  // [[1,2],[3,4]] as numbers
  std::vector<std::vector<double>> v;
  for (size_t at = list.find('[', 1); at != std::string::npos; at = list.find('[', at + 1)) {
    std::vector<double> row;
    for (auto& f : pi::split(list.substr(at + 1, list.find(']', at) - at - 1), ',')) row.push_back(atof(f.c_str()));
    v.push_back(row);
  }
  return v;
}
static int64_t trueTime = 0;  // what the clock on the wall shows at simMs 0
static uint32_t wall() { return (uint32_t)(trueTime + simSeconds()); }
static void wallClockTo(int y, int mo, int d, int h, int mi) { setClockTo(y, mo, d, h, mi); trueTime = simClock; simClock = -1; }
static void internetTime() { simClock = trueTime; if (simSynced) simSynced(nullptr); }  // as the internet sets it
static void powerCut(uint32_t minutes) { simMs += minutes * 60000ull; simClock = -1; restart(); }

static void memories() {
  Axpert a(Axpert::Max2);
  fresh(&a);
  wallClockTo(2026, 12, 20, 6, 0);
  a.clock = "20200101000000";  // an inverter whose clock is of no use
  a.p.pvW[1] = 0; a.p.gridV = 230;
  // Ten days with load shedding, power cuts to the box and hours without internet. The same is counted here with a pencil.
  std::map<uint32_t, double> solar, load;  // Wh of every hour
  double gone = 0;
  std::vector<std::pair<uint32_t, uint32_t>> cuts;
  internetTime();
  srand(11);
  uint32_t end = wall() + 10 * 86400;
  auto live = [&](uint32_t seconds) {
    for (uint32_t until = wall() + seconds; wall() < until;) {
      uint32_t t0 = wall();
      float h = (t0 + 5 * 3600) % 86400 / 3600.0f;
      a.p.pvW[0] = h > 7 && h < 17 ? roundf(4000 * sinf((h - 7) / 10 * (float)M_PI)) : 0;
      a.p.loadW = 400 + (int)(h * 40);
      uint64_t from = simMs;
      engine.step();
      double hours = (simMs - from) / 3600000.0;
      solar[t0 / 3600] += a.p.pvW[0] * hours;
      load[t0 / 3600] += a.p.loadW * hours;
    }
  };
  while (wall() < end) {
    live(1800 + rand() % 40000);
    uint32_t off = 5 + rand() % 200;
    cuts.push_back({wall(), wall() + off * 60});
    powerCut(off);
    int net = rand() % 3;       // the internet is back after some seconds, after some minutes, after hours
    live(net == 0 ? 20 : net == 1 ? 400 : 3000 + rand() % 20000);
    CHECK(net == 0 || field(state(), "now") == "0");
    internetTime();
    live(10);
    CHECK(nearly(atof(field(state(), "now").c_str()), wall(), 2));
  }
  live(300);
  // Every hour is there, with the right time.
  std::string all240 = web.get("/api/hours?from=0");
  CHECK(all240.rfind("[[17", 0) == 0 && !has(all240, ",,") && !has(all240, "][") && has(all240, "]]"));
  auto hours = lines(all240);
  std::map<uint32_t, std::vector<double>> by;
  for (auto& r : hours) { CHECK(r.size() == 11 && !by.count((uint32_t)r[0] / 3600)); by[(uint32_t)r[0] / 3600] = r; }
  double kept = 0, all = 0, worst = 0;
  for (auto& s : load) {
    if (s.first >= wall() / 3600) continue;
    double got = by.count(s.first) ? by[s.first][4] : 0;
    all += s.second; kept += got;
    worst = std::max(worst, fabs(got - s.second));
  }
  gone = all - kept;
  printf("  of %.1f units %.3f are missing after %zu power cuts, in one hour at most %.0f Wh\n", all / 1000, gone / 1000, cuts.size(), worst);
  CHECK(cuts.size() > 25 && gone < all * 0.004 && gone > -all * 0.002 && worst < 60);
  double sun = 0, seen = 0;
  for (auto& s : solar) if (s.first < wall() / 3600) { sun += s.second; if (by.count(s.first)) seen += by[s.first][1]; }
  CHECK(nearly(seen, sun, sun * 0.005));
  // The days too, and they are the same when the box has forgotten everything but the flash.
  auto days = lines(field(web.get("/api/history"), "days"));
  CHECK(days.size() == 11 && days[0][0] == 20261220 && days[10][0] == 20261230);
  for (size_t i = 1; i < days.size(); i++) CHECK(days[i][0] == days[i - 1][0] + 1);
  double total = 0;
  for (auto& d : days) total += d[2];
  CHECK(nearly(total, all, all * 0.006));
  simStore.m.erase("engine/days"); simStore.m.erase("engine/now");
  powerCut(1);
  internetTime();
  live(20);
  auto again = lines(field(web.get("/api/history"), "days"));
  CHECK(again.size() == days.size());
  for (size_t i = 0; i < days.size() && i < again.size(); i++) CHECK(again[i][0] == days[i][0] && nearly(again[i][2], days[i][2], 70) && nearly(again[i][1], days[i][1], 70));  // a minute at most
  // It says for every cut from when to when it was off.
  std::string ev = web.get("/api/events?from=1");
  size_t told = 0, at = 0;
  for (auto& c : cuts) {
    if (c.second - c.first <= 240) continue;
    size_t e = ev.find("\"off\",\"", at);
    if (e == std::string::npos) { CHECK(false); break; }
    at = e + 7;
    auto f = pi::split(ev.substr(at, ev.find('"', at) - at), ' ');
    CHECK(f.size() == 3 && nearly(atof(f[0].c_str()), c.first, 62) && nearly(atof(f[1].c_str()), c.second, 3));
    told++;
  }
  CHECK(told > 25 && !has(ev, ",0,\"start\""));
  // The curve of any day, and the days of any span
  auto curve = lines(field(web.get("/api/history?after=" + std::to_string(wall() - 7 * 86400) + "&until=" + std::to_string(wall() - 6 * 86400)), "log"));
  CHECK(curve.size() > 150 && curve.size() <= 288 && curve[0].size() == 9);
  for (size_t i = 1; i < curve.size(); i++) if (curve[i][0] <= curve[i - 1][0]) { CHECK(false); break; }
  CHECK(simFlash.wrong == 0);

  // After months the older days come from the flash.
  simStore.m.erase("engine/days");
  powerCut(1);
  internetTime();
  live(20);
  const uint32_t dec22 = 1797879600;  // midnight in Pakistan
  auto span = lines(web.get("/api/days?from=" + std::to_string(dec22) + "&to=" + std::to_string(dec22 + 3 * 86400)));
  CHECK(span.size() == 3 && span[0][0] == 20261222 && nearly(span[0][2], days[2][2], 40) && nearly(span[2][1], days[4][1], 40));
}

static std::string lastOff();
static std::vector<std::string> told(const char* code) {  // the texts of all events of that kind
  std::vector<std::string> v;
  const std::string e = web.get("/api/events?from=1"), k = std::string("\"") + code + "\",\"";
  for (size_t at = e.find(k); at != std::string::npos; at = e.find(k, at + 1)) v.push_back(e.substr(at + k.size(), e.find('"', at + k.size()) - at - k.size()));
  return v;
}
static std::vector<float> numbers(const std::string& s) { std::vector<float> v; for (auto& f : pi::split(s, ' ')) v.push_back((float)atof(f.c_str())); return v; }

static void battery() {
  Axpert a(Axpert::Max2);
  LeadAcid b;  // a battery with 200 Ah printed on it, as good as new
  fresh(&a);
  a.clock = "20200101000000";
  a.output = 2;
  a.maxTotal = 100;
  a.p.pvW[1] = 0;
  wallClockTo(2026, 12, 20, 7, 0);
  internetTime();
  web.post("/api/setup", "ssid=Home&pass=password1", "1234");
  SAME(web.post("/api/config", "home=price=60;ah=200;kw=4.6;place=Lahore", "1234"), std::string("{\"ok\":true,\"code\":\"done\"}"));
  SAME(web.post("/api/config", "home=<b>", "1234"), std::string("{\"ok\":false,\"code\":\"range\"}"));
  CHECK(has(web.get("/api/settings"), "\"home\":\"price=60;ah=200;kw=4.6;place=Lahore\""));
  float out = 0, wh = 0;  // with the pencil: what the battery gave since it was full
  auto live = [&](float hours, float load, float sun, bool steps = false) {
    for (uint64_t end = simMs + (uint64_t)(hours * 3600000); simMs < end;) {
      const uint64_t from = simMs;
      const float l = load + (steps && simMs / 420000 % 2 ? 700 : 0);
      a.p.gridV = 0;
      a.p.mode = 'B';
      a.p.loadW = l; a.p.loadVA = l * 1.08f;
      float v = 50, w = sun - l / 0.93f, i = b.step(w, 0, v);
      a.p.pvW[0] = i > 0 && w > 0 ? fminf(sun, l / 0.93f + i * v) : sun;
      a.p.battV = v;
      a.p.chargeA = i > 0 ? roundf(i) : 0;
      a.p.dischargeA = i < 0 ? roundf(-i) : 0;
      a.p.soc = fmaxf(0, fminf(100, (v - 44) / 8 * 100));
      engine.step();
      const float s = (simMs - from) / 1000.0f;
      b.step(w, s, v);
      if (i < 0) { out -= i * s / 3600; wh -= i * v * s / 3600; } else out = fmaxf(0, out - i * s / 3600 * 0.9f);
    }
  };
  CHECK(has(state(), "\"missing\":null,\"full\":0"));
  b.out = 5;
  live(7, 400, 3200);  // the morning fills it
  CHECK(told("full").size() == 1 && told("use").empty());
  CHECK(has(state(), "\"missing\":0.0"));
  // an evening with load shedding
  out = wh = 0;
  live(5, 300, 0, true);
  std::string s = field(state(), "battery");
  CHECK(nearly(atof(field(s, "missing").c_str()), out, out * 0.04) && atof(field(s, "mohm").c_str()) > 5 && atof(field(s, "mohm").c_str()) < 90);
  CHECK(has(s, "\"use\":["));
  const float gave = out, units = wh;
  live(9, 400, 3500);
  auto uses = told("use");
  CHECK(uses.size() == 1 && told("full").size() == 2);
  auto u = numbers(uses[0]);
  CHECK(u.size() == 14 && nearly(u[1], 300, 3) && nearly(u[2], gave, gave * 0.04) && nearly(u[3], units, units * 0.05) && nearly(u[11], gave, gave * 0.04));
  CHECK(u[4] > 46 && u[4] < 50 && u[6] <= u[4] && nearly(u[7], 10, 1.5) && u[8] > u[4]);
  // a night until the inverter gives up, and the box with it
  out = wh = 0;
  uint32_t night = wall();
  while (a.p.battV > 44.0f || a.p.chargeA > 0) live(1 / 60.0f, 900, 0);
  const float all = out, most = wh, hours = (wall() - night) / 3600.0f;
  CHECK(all > 60 && all < 175 && told("use").size() == 1);
  powerCut(150);
  a.p.gridV = 230;
  run(40000);
  CHECK(told("use").size() == 1);
  internetTime();
  run(20000);
  live(1, 100, 2500);
  uses = told("use");
  CHECK(uses.size() == 2);
  u = numbers(uses.back());
  CHECK(has(uses.back(), " low") && nearly(u[1], hours * 60, 4) && nearly(u[2], all, all * 0.04) && nearly(u[3], most, most * 0.05) && nearly(u[4], 44.1, 0.4) && nearly(u[11], all, all * 0.04));
  SAME(lastOff(), std::string("battery"));
  CHECK(!has(state(), "\"missing\":null"));  // the inverter was off too, nothing has been missed
  // restarts in between change nothing: every use is told once
  powerCut(1);
  internetTime();
  live(0.5, 100, 2500);
  powerCut(2);
  internetTime();
  live(8, 300, 3800);
  CHECK(told("use").size() == 2 && told("full").size() == 3);
  // The box was away while the inverter worked on: what is missing is not known until the battery has been full again.
  live(2, 800, 0);
  powerCut(300);
  a.p.battV = 47.5f;
  internetTime();
  live(0.5, 800, 0);
  CHECK(has(state(), "\"missing\":null"));
  live(12, 300, 3800);
  CHECK(has(state(), "\"missing\":0.0"));
  // months without a flash to write to
  CHECK(simFlash.wrong == 0);

  // How much a water heater may take: nothing before the battery is nearly full, then all that would go into it, and more when the panels are held back.
  a.p.battV = 53; a.p.chargeA = 50; a.p.dischargeA = 0; a.p.soc = 60; a.p.pvW[0] = 3000; a.p.gridV = 0;
  engine.log.every = 60;
  live(3, 700, 0);
  a.p.battV = 53; a.p.chargeA = 50; a.p.dischargeA = 0; a.p.soc = 60; a.p.pvW[0] = 3000;
  run(6000);
  std::string sp = web.get("/api/spare");
  CHECK(nearly(atof(field(sp, "spare").c_str()), 53 * 50 - 20 * 53, 5) && has(sp, "\"more\":false"));
  a.p.battV = 56.4f; a.p.chargeA = 4;
  run(6000);
  sp = web.get("/api/spare");
  CHECK(nearly(atof(field(sp, "spare").c_str()), 56.4 * 4, 2) && has(sp, "\"more\":true") && has(state(), "\"held\":true"));
  a.p.chargeA = 0; a.p.dischargeA = 10; a.p.battV = 50;
  run(6000);
  CHECK(has(web.get("/api/spare"), "{\"spare\":0,\"more\":false"));
}

static void unitLimit() {  // the owner is told before the units of the month pass the limit
  Axpert a(Axpert::Max2);
  fresh(&a);
  a.clock = "20200101000000";
  wallClockTo(2027, 1, 9, 12, 0);
  internetTime();
  a.p.pvW[0] = a.p.pvW[1] = 0; a.p.chargeA = 0; a.p.loadW = 2000; a.p.gridV = 230; a.p.mode = 'L';
  engine.setHome("limit=200;bill=12");
  run(2 * 86400000u);  // the 11th at noon: 96 units, which belong to the old bill
  CHECK(told("units").empty());
  run(4 * 86400000u);  // the 15th at noon: 168 units since the 12th
  CHECK(told("units").size() == 0);
  run(6 * 3600000u);   // 180
  SAME(told("units"), std::vector<std::string>({"180 200"}));
  powerCut(1);
  internetTime();
  run(20 * 3600000u);
  SAME(told("units"), std::vector<std::string>({"180 200", "200 200"}));
  run(2 * 86400000u);
  CHECK(told("units").size() == 2);
  engine.setHome("limit=100;bill=16");
  run(120000);
  CHECK(told("units").size() == 3);  // another meter day, another count
}

static std::string lastOff() {
  std::string e = web.get("/api/events");
  size_t at = e.rfind("\"off\",\"");
  if (at == std::string::npos) return "";
  auto f = pi::split(e.substr(at + 7, e.find('"', at + 7) - at - 7), ' ');
  return f.size() == 3 ? f[2] : "?";
}
static void reasons() {
  Axpert a(Axpert::Max2);
  fresh(&a);
  a.clock = "20200101000000";
  wallClockTo(2026, 12, 20, 18, 0);
  internetTime();
  run(600000);
  // The first time it dies with the grid on, load shedding is the most likely reason.
  powerCut(90);
  internetTime();
  run(20000);
  SAME(lastOff(), std::string("grid"));
  // It has gone on without the grid: so it has its power from the inverter.
  a.p.gridV = 0; a.p.mode = 'B'; a.p.chargeA = 0; a.p.dischargeA = 20; a.p.pvW[0] = a.p.pvW[1] = 0; a.p.battV = 49; a.p.soc = 70;
  run(400000);
  a.p.gridV = 230; a.p.mode = 'L'; a.p.dischargeA = 0; a.p.chargeA = 10;
  run(100000);
  powerCut(90);
  internetTime();
  run(20000);
  SAME(lastOff(), std::string("power"));
  // On battery until it was empty
  a.p.gridV = 0; a.p.mode = 'B'; a.p.chargeA = 0; a.p.dischargeA = 20; a.p.battV = 45.1f; a.p.soc = 21;
  run(400000);
  powerCut(300);
  internetTime();
  run(20000);
  SAME(lastOff(), std::string("battery"));
  // On battery, but far from empty
  a.p.battV = 50; a.p.soc = 80;
  run(400000);
  powerCut(300);
  internetTime();
  run(20000);
  SAME(lastOff(), std::string("power"));
  // A new program: no word about it
  size_t before = web.get("/api/events").size();
  simReset = ESP_RST_SW;
  powerCut(1);
  internetTime();
  run(20000);
  std::string e = web.get("/api/events");
  CHECK(has(e, "\"start\",\"update\"") && e.size() < before + 60);
  simReset = ESP_RST_POWERON;
  // Four hours without the inverter are not four hours without the box.
  inverter = nullptr;
  run(4 * 3600000);
  powerCut(30);
  inverter = &a;
  internetTime();
  run(30000);
  e = web.get("/api/events");
  auto f = pi::split(e.substr(e.rfind("\"off\",\"") + 7, 21), ' ');
  CHECK(f.size() == 2 && atof(f[1].c_str()) - atof(f[0].c_str()) < 45 * 60);

  // The inverter's clock is taken for want of a better one. It was wrong by an hour; everything moves to its place when the internet comes.
  fresh(&a);
  a.p.gridV = 230; a.p.mode = 'L';
  wallClockTo(2026, 12, 20, 9, 0);
  internetTime();
  run(3600000);
  powerCut(60);
  a.clock = "20261220120000";  // it is 11
  const uint32_t started = wall();
  run(3600000);
  uint32_t now = (uint32_t)atof(field(state(), "now").c_str());
  CHECK(nearly(now, wall() + 3600, 15) && engine.needsClock());
  CHECK(has(web.get("/api/events"), "\"off\""));  // said after ten minutes, with the clock it has
  internetTime();
  run(20000);
  CHECK(!engine.needsClock() && nearly(atof(field(state(), "now").c_str()), wall(), 2));
  auto log = lines(field(web.get("/api/history"), "log"));
  CHECK(log.size() >= 22 && log.back()[0] < wall());
  int between = 0;
  for (auto& r : log) between += r[0] > started - 3600 && r[0] < started - 300;  // it was off then
  CHECK(between == 0);
  auto e2 = lines(web.get("/api/events"));
  for (auto& x : e2) CHECK(x[1] <= wall() + 1);
  // and stays there after the next start
  powerCut(5);
  internetTime();
  run(20000);
  auto hours = lines(web.get("/api/hours?from=0"));
  CHECK(hours.size() == 2 && hours[0][10] == 60 && hours[1][10] == 60 && hours[1][0] == hours[0][0] + 7200);

  // Never the time: the readings are left out, but nothing else is harmed.
  fresh(&a);
  a.clock = "20200101000000";
  wallClockTo(2026, 12, 20, 9, 0);
  run(1800000);
  powerCut(60);
  internetTime();
  run(1800000);
  log = lines(field(web.get("/api/history"), "log"));
  CHECK(log.size() >= 5 && log.size() <= 7);
  CHECK(!has(web.get("/api/events?from=0"), ",0,\""));

  // An update from version 2: its days and the day so far are taken over.
  fresh(&a);
  Day old;
  old.clear(20261219);
  old.load = 7000; old.seenS = 86000;
  simStore.m["engine/days"] = std::string((char*)&old, sizeof old);
  old.date = 20261220; old.load = 2500; old.seenS = 30000;
  simStore.m["engine/today"] = std::string((char*)&old, sizeof old);
  wallClockTo(2026, 12, 20, 12, 0);
  a.p.loadW = 1000;
  restart();
  internetTime();
  run(3600000);
  auto days = lines(field(web.get("/api/history"), "days"));
  CHECK(days.size() == 2 && days[0][2] == 7000 && nearly(days[1][2], 3500, 20));
  powerCut(3);
  internetTime();
  run(10000);
  days = lines(field(web.get("/api/history"), "days"));
  CHECK(days.size() == 2 && nearly(days[1][2], 3500, 30));
}

// A week without internet and with power cuts: the server gets everything afterwards, once, in order and with the right time.
static void catchUp() {
  Axpert a(Axpert::Max2);
  fresh(&a);
  a.clock = "20200101000000";
  wallClockTo(2026, 12, 10, 8, 0);
  WiFi.state = WL_CONNECTED;
  std::string url = "https://script.google.com/macros/s/AKfy/exec";
  std::map<uint32_t, std::string> rows;  // what the server has
  std::vector<std::string> events;
  uint32_t have = 0;
  size_t twice = 0, longest = 0, posts = 0;
  bool there = true, newer = false;  // newer: a server from version 2 on
  std::string answer;
  simServer = [&](const std::string& m, const std::string&, const std::string& b) -> SimReply {
    if (!there) return {-1, "", ""};
    if (m != "POST") return {200, "", answer};
    posts++;
    longest = std::max(longest, b.size());
    std::string log = field(b, "log"), ev = b.substr(std::min(b.size(), b.rfind("\"events\":[") + 9));
    for (size_t at = log.find("[1"); at != std::string::npos; at = log.find("[1", at + 1)) {
      uint32_t t = (uint32_t)atol(log.c_str() + at + 1);
      if (t <= have) { twice++; continue; }
      have = t;
      rows[t] = log.substr(at, log.find(']', at) - at + 1);
    }
    if (has(b, "\"events\":[[")) for (size_t at = ev.find("[", 1); at != std::string::npos; at = ev.find("[", at + 1)) events.push_back(ev.substr(at, ev.find(']', at) - at + 1));
    answer = "ok\nnow " + std::to_string(wall()) + "\nhave " + std::to_string(have) + (has(b, "\"join\"") ? "\ntok abcdef0123456789abcdef" : "") + (newer ? "\nseen 0" : "") + "\nnext 60\n";
    return {302, "https://script.googleusercontent.com/x", ""};
  };
  auto net = [](uint64_t ms) { for (uint64_t end = simMs + ms; simMs < end;) { engine.step(); cloud.step(); } };
  auto boot = [&](uint32_t minutes) { simMs += minutes * 60000ull; simClock = -1; cloud.~Cloud(); new (&cloud) Cloud(engine); restart(); WiFi.state = WL_CONNECTED; };
  web.post("/api/setup", "ssid=Home&pass=password1", "1234");
  web.post("/api/config", "server=" + url + "&join=K7M4-Q2XP", "1234");
  net(3600000);
  CHECK(rows.size() >= 11 && events.size() == 1);
  for (auto& r : rows) CHECK(pi::split(r.second, ',').size() == 8);  // a server from before version 2 takes nothing else
  there = false;
  int cuts = 0;
  for (const uint32_t week = wall() + 7 * 86400; wall() < week;) {
    net(20 * 3600000ull);
    a.p.gridV = 0; net(60000); a.p.gridV = 230; net(60000);
    boot(45);
    cuts++;
    if (cuts == 3) { a.clock = "20261213230000"; } else a.clock = "20200101000000";  // one of them knows the time from the inverter
    net(cuts % 2 ? 60000 : 9 * 3600000ull);  // the others from the phone, soon or only after hours
    web.get("/api/state?now=" + std::to_string(wall()));
  }
  size_t before = posts;
  there = true;
  net(180000);
  printf("  a week arrives in %zu messages, the longest %zu KB\n", posts - before, longest / 1024);
  CHECK(twice == 0 && posts - before < 25 && longest < 24000);
  std::string h = web.get("/api/hours?from=0");
  // Every five minutes the box was on and knew the time, or learned it later, are there.
  size_t expected = 0;
  engine.log.each(0, UINT32_MAX, [&](const Record&, uint32_t t) { static uint32_t last = 0; if (t / 300 != last && t / 300 < (wall() - 70) / 300) { expected++; last = t / 300; CHECK(rows.count(last * 300)); } return true; });
  CHECK(rows.size() - expected < 2 && expected > 1800);
  size_t offs = 0, off = 0, nonet = 0;
  for (auto& e : events) { offs += has(e, "\"off\""); off += has(e, "\"gridOff\""); nonet += has(e, "\"nonet\""); }
  CHECK((int)offs == cuts && (int)off == cuts && nonet == 1);
  std::map<std::string, int> same;
  for (auto& e : events) CHECK(++same[e] == 1);
  // After a restart it does not start all over.
  before = posts;
  size_t had = events.size();
  boot(3);
  net(130000);
  CHECK(twice == 0 && posts - before < 6 && events.size() == had + 1);
  // A new server gets everything from the beginning.
  rows.clear(); events.clear(); have = 0;
  newer = true;
  web.post("/api/config", "server=" + url + "&join=NEWC-ODE1", "1234");
  net(180000);
  CHECK(rows.size() >= expected && events.size() == had + 1);
  for (auto& r : rows) CHECK(pi::split(r.second, ',').size() == 9);
  // Only the Wi-Fi was gone, together with the grid
  a.p.gridV = 0;
  net(10000);
  WiFi.state = 0;
  net(1800000);
  a.p.gridV = 230;
  WiFi.state = WL_CONNECTED;
  net(150000);
  CHECK(has(events[events.size() - 2] + events.back(), "\"nonet\"") && has(events[events.size() - 2] + events.back(), " grid\""));
  simServer = nullptr;
}

int main(int argc, char** argv) {  // with words: only the parts that have one of them in their name
  setenv("TZ", "PKT-5", 1);
  tzset();
  struct { const char* name; void (*run)(); } parts[] = {{"frames", frames}, {"feeling the wires", feeling}, {"finding the inverter", finding}, {"settings", settings}, {"energy and history", energy},
                                                         {"events", events}, {"timers", timers}, {"copy and restore", copies}, {"access", access}, {"internet", internet},
                                                         {"flash memory", flash}, {"ten days with power cuts", memories}, {"why it was off", reasons}, {"the battery", battery}, {"units of the month", unitLimit}, {"a week without internet", catchUp}};
  for (auto& p : parts) {
    bool wanted = argc < 2;
    for (int i = 1; i < argc; i++) wanted = wanted || strstr(p.name, argv[i]);
    if (!wanted) continue;
    int b = bad, c = checks;
    p.run();
    printf("%-22s %4d checks%s\n", p.name, checks - c, bad > b ? "  FAILED" : "");
  }
  printf("%d of %d checks passed\n", checks - bad, checks);
  return bad ? 1 : 0;
}
