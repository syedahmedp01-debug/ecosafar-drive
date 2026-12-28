// Finds the inverter, keeps asking it, records energy and events, and carries out changes.
#pragma once
#include <Arduino.h>
#include <Preferences.h>
#include <time.h>
#include <atomic>
#include <deque>
#include "model.h"
#include "pi18.h"
#include "pi30.h"
#include "smg.h"
#include "wires.h"

struct Outcome {
  const char* code;     // done same sent refused ignored unclear offline unknown range under over; the app has the texts
  std::string ref;      // under, over: the setting that stands in the way
  bool ok() const { return !strcmp(code, "done") || !strcmp(code, "same") || !strcmp(code, "sent"); }
};

struct Event {
  uint32_t seq;
  uint32_t t;  // 0: the clock was not set yet, writeEvents() works it out later
  std::string code, text;
  uint32_t ms;
};

struct Sample {  // the average of five minutes
  uint32_t t;
  int16_t solar, load, batt, grid;  // W
  uint16_t battV;                   // 0.1 V
  uint8_t soc, gridMin;
};

struct Day {
  uint32_t date;  // 20261227, 0: the clock was not set yet
  float solar, load, charge, discharge, bought, sold;  // Wh
  uint32_t gridS, seenS;  // seconds with grid, seconds watched
  uint16_t peakSolar, peakLoad;
  uint8_t minSoc, maxSoc, spare[2];
  void add(const Day& o) {
    solar += o.solar; load += o.load; charge += o.charge; discharge += o.discharge; bought += o.bought; sold += o.sold;
    gridS += o.gridS; seenS += o.seenS;
    if (o.peakSolar > peakSolar) peakSolar = o.peakSolar;
    if (o.peakLoad > peakLoad) peakLoad = o.peakLoad;
    if (o.minSoc < minSoc) minSoc = o.minSoc;
    if (o.maxSoc > maxSoc) maxSoc = o.maxSoc;
  }
};

struct Timer {
  bool on;
  uint8_t days;  // bit 0 Monday to bit 6 Sunday
  uint16_t minute;
  std::string id;
  float value;
  int doneDay;  // day of the year it last ran
};

class Engine {
 public:
  static const int SLOT = 300;         // seconds in one Sample
  static const size_t SAMPLES = 576;   // two days
  static const size_t DAYS = 62;
  static const size_t EVENTS = 60;
  static const size_t TIMERS = 10;

  Wires wires;
  std::atomic<uint8_t> lowBattery{20};  // percent, an event is written below it
  std::atomic<bool> keepClock{true};    // set the inverter's clock when it is wrong

  void begin() {
    data = xSemaphoreCreateMutex();
    lineLock = xSemaphoreCreateMutex();
    wires.begin();
    store.begin("engine");
    clear(today);
    clear(stored);
    if (store.getBytesLength("today") == sizeof stored) store.getBytes("today", &stored, sizeof stored);
    size_t n = store.getBytesLength("days") / sizeof(Day);
    if (n && n <= DAYS) {
      std::vector<Day> d(n);
      store.getBytes("days", d.data(), n * sizeof(Day));
      days.assign(d.begin(), d.end());
    }
    copy = readCopy(store.getString("copy", "").c_str(), copyAt);
    readTimers(store.getString("timers", "").c_str());
    note("start", "");
  }

  // One round of the serial task.
  void step() {
    if (!driver) {
      search();
      if (!driver) { wires.pause(2500); return; }
    }
    uint32_t now = millis();
    Live l = live;
    bool ok;
    { Hold h(lineLock); ok = driver->live(wires, l); }
    if (!ok) {
      if (++fails >= 4) lose();
      else wires.pause(500);
      return;
    }
    fails = 0;
    bool screen = l.changed && !live.changed;
    take(l, now);
    if (++round % 2 == 0 || l.mode == 'F') readStatus();
    if (wantSettings || screen || now - settingsAt > 60000) readSettings();
    if (now - infoAt > 1800000 || !infoAt) readInfo();
    if (restoring) restore();
    runTimers();
    wires.pause(800);
  }

  // Sends one setting. Can be called from any task. who: app, net, timer
  Outcome change(const std::string& id, float v, const char* who) {
    Settings before;
    { Hold h(data); if (linked) before = settings; }
    if (before.empty()) return {"offline", ""};
    const Setting* s = find(before, id);
    if (!s) return {"unknown", ""};
    if (!offered(*s, v)) return {"range", ""};
    Outcome bad = conflict(before, id, v);
    if (bad.code) return bad;
    // Settings are kept in memory that wears out with every write.
    if (s->kind != 'a' && sameValue(s->value, v)) return {"same", ""};
    Settings after = before;
    Answer a;
    {
      Hold h(lineLock);
      if (!driver) return {"offline", ""};
      a = driver->set(wires, id, v, after);
    }
    {
      Hold h(data);
      settings = after;
      settingsRev++;
      wantSettings = true;  // one change can move others with it
    }
    static const char* const codes[] = {"done", "sent", "refused", "ignored", "unclear", "unknown"};
    if (a == Answer::Done || a == Answer::Sent) note("set", std::string(who) + " " + id + " " + plain(s->value) + " " + plain(v));
    return {codes[(int)a], ""};
  }

  void askAgain() { wantSettings = true; }

  // ---------- the copy of all settings ----------

  bool saveCopy() {
    Settings s;
    { Hold h(data); s = settings; }
    if (s.empty()) return false;
    Hold h(data);
    keepCopy(s);
    return true;
  }
  bool startRestore() {
    Hold h(data);
    if (!linked || copy.empty() || restoring) return false;
    restoring = true;
    restoreText = "busy";
    return true;
  }

  // ---------- timers ----------

  static std::string plain(float v) {
    if (!isfinite(v)) return "?";
    char b[24];
    snprintf(b, sizeof b, fabsf(v - roundf(v)) > 0.001f ? "%.1f" : "%.0f", (double)v);
    return b;
  }

  // "1 127 1050 output 2;..." : on, days, minute of the day, setting, value
  bool setTimers(const std::string& text) {
    if (!readTimers(text)) return false;
    store.putString("timers", writeTimers().c_str());
    return true;
  }

  // ---------- what the app sees ----------

  static uint32_t clockNow() { time_t t = time(nullptr); return t > 1700000000 ? (uint32_t)t : 0; }

  void writeState(Json& j) {
    Felt f = wires.felt();
    Hold h(data);
    j.key("linked").flag(linked).key("ever").flag(everLinked);
    j.key("talks").text(linked ? driverName : "");
    j.key("wires").open('{').key("pins").open('[').whole(PIN_A).whole(PIN_B).close(']');
    j.key("a").text(std::string(1, f.a)).key("b").text(std::string(1, f.b));
    j.key("direct").flag(f.direct).key("swapped").flag(f.swapped).key("heard").flag(heard).close('}');
    if (everLinked) {
      const Live& l = live;
      j.key("age").whole((millis() - liveAt) / 1000).key("mode").text(std::string(1, l.mode));
      j.key("live").open('{');
      j.key("gridV").num(l.gridV, 1).key("gridHz").num(l.gridHz, 1).key("gridW").num(l.gridW).key("gridSure").flag(l.gridMeasured);
      j.key("outV").num(l.outV, 1).key("outHz").num(l.outHz, 1).key("loadW").num(l.loadW).key("loadVA").num(l.loadVA).key("loadPct").num(l.loadPct);
      j.key("battV").num(l.battV, 1).key("battA").num(l.chargeA - l.dischargeA, 1).key("battW").num(l.battW()).key("soc").num(l.battPct);
      j.key("temp").num(l.tempC).key("solarW").num(l.solarW());
      j.key("pv").open('[');
      for (int i = 0; i < l.pvInputs; i++) j.open('[').num(l.pvV[i], 1).num(l.pvW[i]).close(']');
      j.close(']');
      if (l.second >= 0) j.key("second").whole(l.second).key("secondA").num(l.secondA, 1);
      j.close('}');
      j.key("fault").whole(status.fault).key("warn").open('[');
      for (auto& w : status.warnings) j.text(w);
      j.close(']');
      j.key("inverter").open('{').key("model").text(info.model).key("serial").text(info.serial).key("firmware").text(info.firmware)
          .key("ratedW").num(info.ratedW).key("battNominal").num(info.battNominal);
      if (info.solarTotalWh >= 0) j.key("solarTotal").num((float)(info.solarTotalWh / 1000));
      if (info.loadTotalWh >= 0) j.key("loadTotal").num((float)(info.loadTotalWh / 1000));
      j.close('}');
    }
    j.key("today");
    writeDay(j, today);
    j.key("rev").whole(settingsRev).key("events").whole(eventSeq);
    if (restoring || !restoreText.empty()) j.key("restore").text(restoreText);
  }

  void writeSettings(Json& j) {
    Hold h(data);
    j.open('{').key("rev").whole(settingsRev).key("list").open('[');
    for (auto& s : settings) writeSetting(j, s);
    j.close(']').key("copyAt").whole(copyAt).key("copy").open('{');
    for (auto& c : copy) j.key(c.first.c_str()).num(c.second, 1);
    j.close('}').key("timers").text(writeTimers()).close('}');
  }

  uint32_t revision() { Hold h(data); return settingsRev; }
  bool hasSettings() { Hold h(data); return !settings.empty(); }
  uint32_t lastEvent() { Hold h(data); return eventSeq; }

  void writeEvents(Json& j, uint32_t after, size_t most = EVENTS) {
    Hold h(data);
    const uint32_t now = clockNow();
    j.open('[');
    for (auto& e : events) {
      if (!e.t && now) e.t = now - (millis() - e.ms) / 1000;
      if (e.seq <= after || !most) continue;
      most--;
      j.open('[').whole(e.seq).whole(e.t).text(e.code).text(e.text).close(']');
    }
    j.close(']');
  }

  // Samples newer than after, at most `most`; returns the time of the last one written.
  uint32_t writeSamples(Json& j, uint32_t after, size_t most) {
    Hold h(data);
    uint32_t last = after;
    j.open('[');
    for (auto& s : samples) {
      if (s.t <= after || !most) continue;
      most--;
      last = s.t;
      j.open('[').whole(s.t).whole(s.solar).whole(s.load).whole(s.batt).whole(s.grid).whole(s.soc).whole(s.gridMin).num(s.battV / 10.0f, 1).close(']');
    }
    j.close(']');
    return last;
  }

  void writeDays(Json& j, size_t most = DAYS) {
    Hold h(data);
    j.open('[');
    for (size_t i = days.size() > most ? days.size() - most : 0; i < days.size(); i++) writeDay(j, days[i]);
    if (today.date) writeDay(j, today);
    j.close(']');
  }

  void note(const std::string& code, const std::string& text) {
    Hold h(data);
    events.push_back({++eventSeq, clockNow(), code, text, millis()});
    if (events.size() > EVENTS) events.pop_front();
  }

  void keepToday() {
    Day d;
    { Hold h(data); d = today; if (!d.date) return; }
    store.putBytes("today", &d, sizeof d);
  }

 private:
  SemaphoreHandle_t data = nullptr, lineLock = nullptr;  // never take lineLock while holding data
  Preferences store;
  Pi30 pi30;
  Pi18 pi18;
  Smg smg;
  Driver* driver = nullptr;  // changed only by the serial task, while holding lineLock
  const char* driverName = "";
  bool linked = false, everLinked = false, heard = false, answered = false;
  std::atomic<bool> restoring{false}, wantSettings{false};
  int fails = 0, searches = 0;
  uint32_t round = 0, liveAt = 0, settingsAt = 0, infoAt = 0, clockAt = 0, savedAt = 0, settingsRev = 0, eventSeq = 0;
  Live live;
  Status status;
  Info info;
  Settings settings;
  std::deque<Event> events;
  std::deque<Sample> samples;
  std::deque<Day> days;
  Day today, stored;
  std::vector<std::pair<std::string, float>> copy;
  uint32_t copyAt = 0;
  std::string restoreText;
  std::vector<Timer> timers;
  // grid on/off is believed after two equal readings
  int gridState = -1, gridCandidate = -1;
  bool wasLow = false;
  // the five minutes being averaged
  uint32_t slot = 0;
  double sumSolar = 0, sumLoad = 0, sumBatt = 0, sumGrid = 0, sumS = 0, sumGridOn = 0;

  // ---------- finding and losing the inverter ----------

  void search() {
    Driver* const all[] = {&pi30, &pi18, &smg};
    static const char* const names[] = {"PI30", "PI18", "Modbus"};
    Hold h(lineLock);
    wires.open();
    for (int i = 0; i < 3; i++) {
      if (!all[i]->detect(wires)) continue;
      wires.works();
      driver = all[i];
      Hold d(data);
      driverName = names[i];
      info = Info();
      status = Status();
      settingsAt = infoAt = 0;
      wantSettings = true;
      fails = 0;
      break;
    }
    if (!driver) {
      bool before = answered;
      answered = wires.answered();
      Hold d(data);
      heard = answered || before;  // every second round has the wires the wrong way round
    }
  }

  void lose() {
    { Hold h(lineLock); driver = nullptr; }
    bool was;
    {
      Hold h(data);
      was = linked;
      linked = false;
      heard = true;
      settings.clear();  // nothing can be changed until it has been read again
      settingsRev++;
      gridState = gridCandidate = -1;
    }
    if (!was) return;  // it answered the first question but gave no reading: the report shows what it said
    wires.forget();
    note("lost", "");
  }

  // ---------- live readings, energy, events ----------

  static void clear(Day& d) {
    memset(&d, 0, sizeof d);
    d.minSoc = 100;
  }
  static uint32_t dateOf(uint32_t t) {
    struct tm x;
    time_t tt = t;
    localtime_r(&tt, &x);
    return (x.tm_year + 1900) * 10000 + (x.tm_mon + 1) * 100 + x.tm_mday;
  }

  static void writeDay(Json& j, const Day& d) {
    j.open('[').whole(d.date).num(d.solar).num(d.load).num(d.charge).num(d.discharge).num(d.bought).num(d.sold)
        .whole(d.gridS / 60).whole(d.seenS / 60).whole(d.peakSolar).whole(d.peakLoad).whole(d.seenS ? d.minSoc : 0).whole(d.maxSoc).close(']');
  }

  void take(const Live& l, uint32_t now) {
    float gap = (now - liveAt) / 1000.0f;
    bool gridJust = false, gridIs = l.gridOn(), found;
    {
      Hold h(data);
      found = !linked;
      linked = everLinked = true;  // only now: before the first reading there is nothing to show
      if (!liveAt || gap > 30) gap = 0;  // the first reading after a pause counts nothing
      add(l, gap);
      live = l;
      liveAt = now;
      if (gridCandidate == (int)gridIs && gridState != (int)gridIs) {
        gridJust = gridState >= 0;
        gridState = gridIs;
      }
      gridCandidate = gridIs;
    }
    if (found) wires.forget(true);  // what was tried before
    if (found && searches++) note("found", driverName);
    if (gridJust) note(gridIs ? "gridOn" : "gridOff", "");
    if (isfinite(l.battPct)) {
      if (!wasLow && l.battPct > 0 && l.battPct <= lowBattery) { wasLow = true; note("low", plain(l.battPct)); }
      if (l.battPct > lowBattery + 5) wasLow = false;
    }
    if (now - savedAt > 600000) {
      savedAt = now;
      keepToday();
    }
  }

  void add(const Live& l, float s) {
    auto fine = [](float v) { return isfinite(v) ? v : 0; };
    const float solar = fine(l.solarW()), load = fine(l.loadW), batt = fine(l.battW()), grid = fine(l.gridW), h = s / 3600;
    uint32_t t = clockNow();
    if (t) {
      uint32_t date = dateOf(t);
      if (!today.date) {  // the clock has just been set: continue the day that was saved before a restart
        today.date = date;
        if (stored.date == date) today.add(stored);
        else if (stored.date) keepDay(stored);
        clear(stored);
      } else if (today.date != date) {
        keepDay(today);
        clear(today);
        today.date = date;
      }
    }
    today.solar += solar * h;
    today.load += load * h;
    (batt > 0 ? today.charge : today.discharge) += fabsf(batt) * h;
    (grid > 0 ? today.bought : today.sold) += fabsf(grid) * h;
    seconds += s;
    if (seconds >= 1) {
      uint32_t whole = (uint32_t)seconds;
      seconds -= whole;
      today.seenS += whole;
      if (l.gridOn()) today.gridS += whole;
    }
    if (solar > today.peakSolar) today.peakSolar = (uint16_t)fminf(solar, 65535);
    if (load > today.peakLoad) today.peakLoad = (uint16_t)fminf(load, 65535);
    if (isfinite(l.battPct)) {
      if (l.battPct < today.minSoc) today.minSoc = (uint8_t)l.battPct;
      if (l.battPct > today.maxSoc) today.maxSoc = (uint8_t)l.battPct;
    }
    if (!t) return;
    uint32_t nowSlot = t / SLOT;
    if (slot && nowSlot != slot && sumS > 0) {
      Sample x;
      x.t = slot * SLOT;
      auto avg = [this](double v) { return (int16_t)lround(fmax(-32000, fmin(32000, v / sumS))); };
      x.solar = avg(sumSolar); x.load = avg(sumLoad); x.batt = avg(sumBatt); x.grid = avg(sumGrid);
      x.battV = (uint16_t)(fine(l.battV) * 10);
      x.soc = (uint8_t)fine(l.battPct);
      x.gridMin = (uint8_t)lround(sumGridOn / sumS * SLOT / 60);
      samples.push_back(x);
      if (samples.size() > SAMPLES) samples.pop_front();
      sumSolar = sumLoad = sumBatt = sumGrid = sumS = sumGridOn = 0;
    }
    slot = nowSlot;
    sumSolar += solar * s; sumLoad += load * s; sumBatt += batt * s; sumGrid += grid * s; sumS += s;
    if (l.gridOn()) sumGridOn += s;
  }
  float seconds = 0;

  void keepDay(const Day& d) {
    days.push_back(d);
    if (days.size() > DAYS) days.pop_front();
    std::vector<Day> flat(days.begin(), days.end());
    store.putBytes("days", flat.data(), flat.size() * sizeof(Day));
  }

  void readStatus() {
    Status s;
    { Hold h(lineLock); if (!driver->status(wires, s)) return; }
    if (live.mode != 'F' && s.fault < 100) s.fault = 0;  // PI30 leaves the last fault number standing
    std::vector<std::string> fresh;
    int fault = 0;
    {
      Hold h(data);
      for (auto& w : s.warnings) {
        bool had = w == "equalizing";
        for (auto& o : status.warnings) if (o == w) had = true;
        if (!had) fresh.push_back(w);
      }
      if (s.fault && s.fault != status.fault) fault = s.fault;
      status = s;
    }
    if (fault) note("fault", std::to_string(fault));
    for (auto& w : fresh) note("warn", w);
  }

  void readSettings() {
    Settings s;
    wantSettings = false;
    { Hold h(lineLock); if (!driver->settings(wires, s)) return; }
    std::vector<std::string> moved;
    {
      Hold h(data);
      bool differs = s.size() != settings.size();
      for (auto& x : s) {
        const Setting* o = find(settings, x.id);
        if (!o || (isfinite(x.value) && !sameValue(o->value, x.value))) differs = true;
        // the second output and equalizing switch by themselves
        if (o && isfinite(o->value) && isfinite(x.value) && !sameValue(o->value, x.value) && strcmp(x.id, "second") && strcmp(x.id, "equalizeNow"))
          moved.push_back("screen " + std::string(x.id) + " " + plain(o->value) + " " + plain(x.value));
      }
      settings = s;
      settingsAt = millis();
      if (differs) settingsRev++;
      if (copy.empty()) keepCopy(s);  // as the inverter was found, to go back to
    }
    for (auto& m : moved) note("set", m);
  }

  void readInfo() {
    Info i;
    { Hold h(data); i = info; }
    uint32_t t = clockNow();
    struct tm now;
    time_t tt = t;
    localtime_r(&tt, &now);
    {
      Hold h(lineLock);
      driver->info(wires, i, t ? &now : nullptr);
      struct tm c;
      if (driver->clock(wires, c)) {
        time_t theirs = mktime(&c);
        if (!t && theirs > 1700000000) {  // no internet: the inverter's clock is better than none
          struct timeval tv = {theirs, 0};
          settimeofday(&tv, nullptr);
        } else if (t && keepClock && labs((long)(theirs - (time_t)t)) > 90 && (!clockAt || millis() - clockAt > 72000000)) {
          driver->setClock(wires, now);
          clockAt = stamp();  // at most once a day, should the inverter not keep it
        }
      }
    }
    Hold h(data);
    info = i;
    infoAt = stamp();
  }

  // ---------- changes ----------

  static Outcome conflict(const Settings& all, const std::string& id, float v) {
    static const struct { const char *low, *high; } pairs[] = {
      {"floatV", "bulkV"}, {"cutoffV", "toGridV"}, {"toGridV", "toBattV"}, {"cutoffPct", "toGridPct"}, {"toGridPct", "toBattPct"}, {"bulkV", "battHighV"}};
    for (auto& p : pairs) {
      bool low = id == p.low, high = id == p.high;
      if (!low && !high) continue;
      float other = valueOf(all, low ? p.high : p.low);
      if (!isfinite(other) || (high ? v : other) == 0) continue;  // 0: battery full
      bool same = !strcmp(p.low, "floatV") && sameValue(v, other);  // float may equal bulk
      if (low && v >= other && !same) return {"over", p.high};
      if (high && v <= other && !same) return {"under", p.low};
    }
    return {nullptr, ""};
  }

  void keepCopy(const Settings& s) {
    copy.clear();
    for (auto& x : s) if (x.kind != 'a' && isfinite(x.value) && strcmp(x.id, "second") && strcmp(x.id, "equalizeNow")) copy.push_back({x.id, x.value});
    copyAt = clockNow();
    std::string t = std::to_string(copyAt);
    for (auto& c : copy) t += ";" + c.first + "=" + plain(c.second);
    store.putString("copy", t.c_str());
  }
  static std::vector<std::pair<std::string, float>> readCopy(const std::string& text, uint32_t& at) {
    std::vector<std::pair<std::string, float>> v;
    auto parts = pi::split(text, ';');
    at = (uint32_t)strtoul(parts[0].c_str(), nullptr, 10);
    for (size_t i = 1; i < parts.size(); i++) {
      size_t e = parts[i].find('=');
      if (e != std::string::npos) v.push_back({parts[i].substr(0, e), strtof(parts[i].c_str() + e + 1, nullptr)});
    }
    return v;
  }

  // Values depend on each other (battery type, float below bulk), so what is refused is tried again after the others.
  void restore() {
    std::vector<std::pair<std::string, float>> want;
    { Hold h(data); want = copy; }
    int changed = 0;
    std::string left;
    for (int pass = 0; pass < 3; pass++) {
      left.clear();
      for (auto& c : want) {
        Settings now;
        { Hold h(data); now = settings; }
        const Setting* s = find(now, c.first);
        if (!s || sameValue(s->value, c.second)) continue;
        if (change(c.first, c.second, "copy").ok()) changed++;
        else left += (left.empty() ? "" : " ") + c.first;
      }
      if (left.empty()) break;
      readSettings();
    }
    Hold h(data);
    restoring = false;
    restoreText = std::to_string(changed) + (left.empty() ? "" : " " + left);
  }

  bool readTimers(const std::string& text) {
    static const char* const allowed[] = {"output", "charger", "maxCharge", "maxGridCharge", "second"};
    std::vector<Timer> v;
    for (auto& part : pi::split(text, ';')) {
      if (part.empty()) continue;
      auto f = pi::split(part, ' ');
      if (f.size() != 5 || v.size() >= TIMERS) return false;
      Timer t;
      t.on = f[0] == "1";
      t.days = (uint8_t)atoi(f[1].c_str());
      t.minute = (uint16_t)atoi(f[2].c_str());
      t.id = f[3];
      t.value = pi::num(f[4]);
      t.doneDay = -1;
      bool known = false;
      for (auto a : allowed) if (t.id == a) known = true;
      if (!known || t.minute > 1439 || t.days > 127 || !isfinite(t.value)) return false;
      v.push_back(t);
    }
    Hold h(data);
    timers = v;
    return true;
  }
  std::string writeTimers() {
    std::string s;
    for (auto& t : timers)
      s += (s.empty() ? "" : ";") + std::string(t.on ? "1 " : "0 ") + std::to_string(t.days) + " " + std::to_string(t.minute) + " " + t.id + " " + plain(t.value);
    return s;
  }

  void runTimers() {
    uint32_t t = clockNow();
    if (!t) return;
    struct tm x;
    time_t tt = t;
    localtime_r(&tt, &x);
    int minute = x.tm_hour * 60 + x.tm_min, day = (x.tm_wday + 6) % 7;
    size_t n;
    { Hold h(data); n = timers.size(); }
    for (size_t i = 0; i < n; i++) {
      Timer c;
      {
        Hold h(data);
        if (i >= timers.size()) return;
        c = timers[i];
      }
      int late = minute - c.minute;  // tried again for ten minutes when the inverter does not take it
      if (!c.on || !(c.days >> day & 1) || late < 0 || late > 10 || c.doneDay == x.tm_yday) continue;
      Outcome o = change(c.id, c.value, "timer");
      if (!o.ok() && late < 10) continue;
      if (!o.ok()) note("timer", c.id + " " + plain(c.value) + " " + o.code);
      Hold h(data);
      if (i < timers.size()) timers[i].doneDay = x.tm_yday;
    }
  }
};
