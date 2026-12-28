// Finds the inverter, keeps asking it, records energy and events, and carries out changes.
#pragma once
#include <Arduino.h>
#include <Preferences.h>
#include <esp_system.h>
#include <esp_timer.h>
#include <time.h>
#include <atomic>
#include <deque>
#include "battery.h"
#include "flashlog.h"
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
  uint32_t seq;  // goes on over a restart
  uint32_t t;    // 0: only up is known, the seconds from the start of the box to the event
  std::string code, text;
  uint32_t up;
};

struct Minute {  // the averages of one minute, on boards with little memory of five: the data of a Record of kind m
  uint16_t solar, load;
  int16_t batt, grid;           // W
  uint16_t battV, pvV;          // 0.01 V, 0.1 V
  uint16_t sec, gridS, freeS;   // seconds watched, with grid, and with the panels giving all they can
  uint8_t soc;                  // 255: not known
  char mode;
};
static_assert(sizeof(Minute) == sizeof(Record::data), "a reading fills its record");

struct Sample {  // the average of five minutes
  uint32_t t;
  int16_t solar, load, batt, grid;  // W
  uint16_t battV;                   // 0.1 V
  uint8_t soc, gridMin, freePct;
};

struct Folder {  // makes five minutes out of the readings
  static const int SLOT = 300;
  uint32_t slot = 0;
  double solar = 0, load = 0, batt = 0, grid = 0, battV = 0, s = 0, gridS = 0, freeS = 0;
  uint8_t soc = 0;
  // Returns true when five minutes are complete; they are in out.
  bool add(const Minute& m, uint32_t t, Sample& out) {
    bool full = t / SLOT != slot && s > 0;
    if (full) take(out);
    if (t / SLOT != slot) { *this = Folder(); slot = t / SLOT; }
    solar += (double)m.solar * m.sec; load += (double)m.load * m.sec; batt += (double)m.batt * m.sec; grid += (double)m.grid * m.sec;
    battV += (double)m.battV * m.sec; s += m.sec; gridS += m.gridS; freeS += m.freeS;
    if (m.soc != 255) soc = m.soc;
    return full;
  }
  void take(Sample& x) const {
    auto avg = [this](double v) { return (int16_t)lround(fmax(-32000, fmin(32000, v / s))); };
    x = {slot * SLOT, avg(solar), avg(load), avg(batt), avg(grid), (uint16_t)lround(battV / s / 10), soc, (uint8_t)lround(gridS / s * SLOT / 60), (uint8_t)lround(freeS / s * 100)};
  }
};

struct Day {
  uint32_t date;  // 20261227, 0: the clock was not set yet
  float solar, load, charge, discharge, bought, sold;  // Wh
  uint32_t gridS, seenS;  // seconds with grid, seconds watched
  uint16_t peakSolar, peakLoad;
  uint8_t minSoc, maxSoc, spare[2];
  void clear(uint32_t newDate) {
    memset((void*)this, 0, sizeof *this);
    date = newDate;
    minSoc = 100;
  }
  void peaks(uint16_t solarW, uint16_t loadW, uint8_t low, uint8_t high) {
    if (solarW > peakSolar) peakSolar = solarW;
    if (loadW > peakLoad) peakLoad = loadW;
    if (low < minSoc) minSoc = low;
    if (high > maxSoc) maxSoc = high;
  }
  void add(const Minute& m) {
    const float h = m.sec / 3600.0f;
    solar += m.solar * h; load += m.load * h;
    (m.batt > 0 ? charge : discharge) += abs(m.batt) * h;
    (m.grid > 0 ? bought : sold) += abs(m.grid) * h;
    gridS += m.gridS; seenS += m.sec;
    peaks(m.solar, m.load, m.soc == 255 ? 100 : m.soc, m.soc == 255 ? 0 : m.soc);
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
  static const int SLOT = Folder::SLOT;  // seconds in one Sample
  static const size_t SAMPLES = 576;     // two days, everything older is read from the flash
  static const size_t DAYS = 62;
  static const size_t EVENTS = 60;
  static const size_t TIMERS = 10;

  Wires wires;
  FlashLog log;
  std::atomic<uint8_t> lowBattery{20};  // percent, an event is written below it
  std::atomic<bool> keepClock{true};    // set the inverter's clock when it is wrong

  void begin() {
    data = xSemaphoreCreateMutex();
    lineLock = xSemaphoreCreateMutex();
    born = esp_timer_get_time();
    wires.begin();
    log.begin();
    store.begin("engine");
    feed = store.getUChar("feed", 1);
    readDays(days);
    today.clear(0);
    copy = readCopy(store.getString("copy", "").c_str(), copyAt);
    readTimers(store.getString("timers", "").c_str());
    home = store.getString("home", "").c_str();
    battery.s.ah = homeValue("ah");
    log.notes(0, [this](uint32_t n, uint32_t t, const std::string& all) {
      if (!t) return true;
      size_t gap = all.find(' ');
      events.push_back({n + 1, t, all.substr(0, gap), gap == std::string::npos ? "" : all.substr(gap + 1), 0});
      if (events.size() > EVENTS) events.pop_front();
      return true;
    });
    nextNote = log.diary.next() + 1;
    if (!events.empty()) eventSeq = events.back().seq;
    log.last(life, lifeAt, reading, readingAt);
    oldest = log.oldest();
    note("start", whyStarted());
  }

  // One round of the serial task.
  void step() {
    round();
    keep();
  }

 private:
  void round() {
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
    if (++rounds % 2 == 0 || l.mode == 'F') readStatus();
    if (wantSettings || screen || now - settingsAt > 60000) readSettings();
    if (now - infoAt > 1800000 || !infoAt) readInfo();
    if (restoring) restore();
    runTimers();
    wires.pause(800);
  }

 public:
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

  // What the owner has told the app about the home, the same on every phone: "price=60;ah=200;kw=4.6;limit=200;bill=12;..."
  bool setHome(const std::string& text) {
    if (text.size() > 500) return false;
    for (char c : text) if (!isalnum((unsigned char)c) && !strchr(" .,;=-_", c)) return false;
    store.putString("home", text.c_str());
    Hold h(data);
    home = text;
    battery.s.ah = homeValue("ah");
    settingsRev++;
    return true;
  }

  // ---------- what the app sees ----------

  static uint32_t clockNow() { time_t t = time(nullptr); return t > 1700000000 ? (uint32_t)t : 0; }
  uint32_t up() const { return (uint32_t)((esp_timer_get_time() - born) / 1000000); }  // seconds since the start

  // The phone and the internet know the time. The inverter's clock is only taken until one of them has spoken.
  void setClock(uint32_t t, bool sure = true) {
    struct timeval tv = {(time_t)t, 0};
    settimeofday(&tv, nullptr);
    guessed = !sure;
  }
  bool needsClock() const { return !clockNow() || guessed; }
  void clockIsRight() { guessed = false; }
  bool settled() const { return timeWas == 2; }  // the time is sure, and what was written before has been put right

  int gridIs() const { return gridState; }  // -1: not known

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
      j.key("held").flag(!allSun(l)).close('}');  // the panels could give more than the home and the battery take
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
    const Battery::State& b = battery.s;
    j.key("battery").open('{').key("missing").num(battery.sure() ? b.missing : NAN, 1).key("full").whole(b.fullAt).key("mohm").num(b.ohm * 1000).key("gain").num(b.gain, 2);
    if (b.from) j.key("use").open('[').whole(b.from).num(-b.low, 1).num(-b.lowWh).close(']');
    j.close('}');
    j.key("memory").open('{').key("days").whole(log.roomDays()).key("every").whole(log.every).key("since").whole(oldest).close('}');
    j.key("rev").whole(settingsRev).key("events").whole(eventSeq);
    if (restoring || !restoreText.empty()) j.key("restore").text(restoreText);
  }

  void writeSettings(Json& j) {
    Hold h(data);
    j.open('{').key("rev").whole(settingsRev).key("list").open('[');
    for (auto& s : settings) writeSetting(j, s);
    j.close(']').key("copyAt").whole(copyAt).key("copy").open('{');
    for (auto& c : copy) j.key(c.first.c_str()).num(c.second, 1);
    j.close('}').key("timers").text(writeTimers()).key("home").text(home).close('}');
  }

  // For a water heater or anything else that can wait for the sun: how many watt may it take now, without the battery or the grid giving any?
  // more: the panels are being held back, so it may try a step above that and ask again.
  void writeSpare(Json& j) {
    Hold h(data);
    const Live& l = live;
    const bool fresh = linked && millis() - liveAt < 15000, held = fresh && !allSun(l), full = held || battery.s.full || l.battPct >= 95;
    const float ah = battery.s.ah > 0 ? battery.s.ah : 100, first = full ? 0 : 0.1f * ah * l.battV;  // the battery fills first, with a tenth of its size
    const float spare = !fresh || l.gridW > 50 ? 0 : fmaxf(0, l.battW() - first);
    j.open('{').key("spare").num(isfinite(spare) ? spare : 0).key("more").flag(held).key("solarW").num(fresh ? l.solarW() : 0).key("soc").num(l.battPct)
        .key("grid").flag(fresh && l.gridOn()).key("age").whole(everLinked ? (millis() - liveAt) / 1000 : -1).close('}');
  }

  uint32_t revision() { Hold h(data); return settingsRev; }
  bool hasSettings() { Hold h(data); return !settings.empty(); }
  uint32_t lastEvent() { Hold h(data); return eventSeq; }

  // The events the box has at hand, the newest ones.
  void writeEvents(Json& j) {
    Hold h(data);
    j.open('[');
    for (auto& e : events) writeEvent(j, e.seq, e.t ? e.t : timeAt(e.up), e.code, e.text);
    j.close(']');
  }

  // The events after number `after`, the oldest first, also those that are only in the flash. Returns the number of the last one written.
  uint32_t writeEvents(Json& j, uint32_t after, size_t most) {
    uint32_t last = after, near;
    { Hold h(data); near = events.empty() ? 0 : events.front().seq; }
    j.open('[');
    if (after + 1 < near) {
      log.notes(after, [&](uint32_t n, uint32_t t, const std::string& all) {
        if (n + 1 >= near || !most) return false;
        if (!t) return true;
        size_t gap = all.find(' ');
        writeEvent(j, last = n + 1, t, all.substr(0, gap), gap == std::string::npos ? "" : all.substr(gap + 1));
        most--;
        return true;
      });
    }
    Hold h(data);
    for (auto& e : events) {
      if (e.seq <= last || !most) continue;
      most--;
      writeEvent(j, last = e.seq, e.t ? e.t : timeAt(e.up), e.code, e.text);
    }
    j.close(']');
    return last;
  }

  // The number of the last event up to that time.
  uint32_t eventBefore(uint32_t time) {
    uint32_t last = 0;
    log.notes(0, [&](uint32_t n, uint32_t t, const std::string&) { if (t && t <= time) last = n + 1; return true; });
    return last;
  }

  // Five minutes in a line, newer than `after` and before `until`, at most `most`. Returns the time of the last one written.
  // The last two days are at hand, everything older comes from the flash.
  // short: without the part of the time with all sun, for a server from before version 2.
  uint32_t writeSamples(Json& j, uint32_t after, size_t most, uint32_t until = UINT32_MAX, bool brief = false) {
    uint32_t last = after, near;
    { Hold h(data); near = std::min(clockNow() / SLOT * SLOT, samples.empty() ? UINT32_MAX : samples.front().t); }
    j.open('[');
    if (after + SLOT < near) {
      Folder f;
      Sample x;
      auto put = [&] { if (x.t <= after || !most) return; most--; last = x.t; writeSample(j, x, brief); };
      const uint32_t end = std::min(until, near);
      log.each((after / SLOT + 1) * SLOT, end, [&](const Record& r, uint32_t t) { if (f.add(minuteOf(r), t, x)) put(); return most > 0; });
      if (f.s > 0) { f.take(x); put(); }
    }
    Hold h(data);
    for (auto& s : samples) {
      if (s.t <= last || s.t >= until || !most) continue;
      most--;
      last = s.t;
      writeSample(j, s, brief);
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

  // The days from one time to another, worked out from the flash when they are no longer at hand.
  void writeDays(Json& j, uint32_t from, uint32_t to) {
    std::deque<Day> all;
    { Hold h(data); all = days; if (today.date) all.push_back(today); }
    const uint32_t near = all.empty() ? UINT32_MAX : all.front().date;
    DayOf of;
    Day d;
    d.clear(0);
    j.open('[');
    auto put = [&] { if (d.seenS && d.date < near) writeDay(j, d); };
    log.each(from, to, [&](const Record& r, uint32_t t) {
      const uint32_t date = of.date(t);
      if (date >= near) return false;
      if (date != d.date) { put(); d.clear(date); }
      d.add(minuteOf(r));
      return true;
    });
    put();
    if (to) for (auto& x : all) if (x.date >= dateOf(from) && x.date <= dateOf(to - 1)) writeDay(j, x);
    j.close(']');
  }

  // One line an hour, for what the app learns from them: start, then Wh from the panels, the same only from the time they gave all they
  // could, the minutes of that time, Wh of the home, into and out of the battery, bought, sold, minutes with grid, minutes watched.
  // piece(text) gets them a few at a time.
  template <class F> void writeHours(uint32_t from, F piece) {
    struct { uint32_t t; double solar, freeWh, freeS, load, in, out, bought, sold, gridS, s; } x = {0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0};
    Json j;
    auto put = [&] {
      if (x.s < 1) return;
      j.open('[').whole(x.t);
      for (double v : {x.solar, x.freeWh}) j.whole(lround(v));
      j.whole(lround(x.freeS / 60));
      for (double v : {x.load, x.in, x.out, x.bought, x.sold}) j.whole(lround(v));
      j.whole(lround(x.gridS / 60)).whole(lround(x.s / 60)).close(']');
      if (j.s.size() > 1500) { piece(j.s); j.s.clear(); }
    };
    log.each(from, UINT32_MAX, [&](const Record& r, uint32_t t) {
      const Minute m = minuteOf(r);
      const double h = m.sec / 3600.0;
      if (t / 3600 * 3600 != x.t) { put(); x = {t / 3600 * 3600, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}; }
      x.solar += m.solar * h; x.freeWh += m.solar * (m.freeS / 3600.0); x.freeS += m.freeS; x.load += m.load * h;
      (m.batt > 0 ? x.in : x.out) += abs(m.batt) * h;
      (m.grid > 0 ? x.bought : x.sold) += abs(m.grid) * h;
      x.gridS += m.gridS; x.s += m.sec;
      return true;
    });
    put();
    piece(j.s);
  }

  // at: seconds since the start, when it did not happen just now.
  void note(const std::string& code, const std::string& text, uint32_t at = UINT32_MAX) {
    Hold h(data);
    if (at == UINT32_MAX) at = up();
    eventSeq = nextNote;
    events.push_back({nextNote, 0, code, text, at});
    if (events.size() > EVENTS) events.pop_front();
    auto r = FlashLog::inRecords(text.empty() ? code : code + " " + text, at);
    nextNote += r.size();
    if (log.works()) newNotes.insert(newNotes.end(), r.begin(), r.end());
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
  uint32_t rounds = 0, liveAt = 0, settingsAt = 0, infoAt = 0, clockAt = 0, savedAt = 0, settingsRev = 0, eventSeq = 0;
  Live live;
  Status status;
  Info info;
  Settings settings;
  std::deque<Event> events;
  std::deque<Sample> samples;
  std::deque<Day> days;
  Day today;
  std::vector<std::pair<std::string, float>> copy;
  uint32_t copyAt = 0;
  std::string restoreText;
  std::vector<Timer> timers;
  // grid on/off is believed after two equal readings
  std::atomic<int> gridState{-1};
  int gridCandidate = -1;
  bool wasLow = false;

  // ---------- what goes into the flash ----------
  // The box starts without knowing the time. What happens until then waits here; its t is the seconds since the start.
  int64_t born = 0;
  std::atomic<bool> guessed{false};            // the clock is only the inverter's
  std::vector<Record> newNotes, newMinutes;    // newMinutes belongs to the serial task alone
  uint32_t nextNote = 1;                       // the number of the next event: its place in the diary + 1
  std::atomic<int> timeWas{0};                 // 0 unknown, 1 guessed, 2 sure
  bool looked = false, open = false;           // open: records are being written without a sure time
  uint32_t aliveAt = 0, oldestAt = 0, unitsAt = 0;
  Record life, reading;                        // the last ones before this start
  uint32_t lifeAt = 0, readingAt = 0;
  std::atomic<uint32_t> oldest{0};
  int feed = 1;                                // above 0: the box seems to keep its power when the grid goes
  float offGridS = 0;
  Folder folder;
  Battery battery;
  std::vector<std::pair<std::string, std::string>> said;  // events found while data is held, written down afterwards
  std::string home;
  struct Average {                             // the minute being averaged
    uint32_t key = 0, up = 0;
    double solar = 0, load = 0, batt = 0, grid = 0, battV = 0, pvV = 0, s = 0, gridS = 0, freeS = 0;
    float soc = NAN;
    char mode = '?';
  } minute;
  // where the inverter holds the panels back
  float bulkV = NAN, floatV = NAN, mostA = NAN;
  bool solarFirst = false;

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

  static uint32_t dateOf(uint32_t t) {
    struct tm x;
    time_t tt = t;
    localtime_r(&tt, &x);
    return (x.tm_year + 1900) * 10000 + (x.tm_mon + 1) * 100 + x.tm_mday;
  }
  struct DayOf {  // the same for many times one after the other
    uint32_t from = 1, to = 0, last = 0;
    uint32_t date(uint32_t t) {
      if (t >= from && t < to) return last;
      struct tm x;
      time_t tt = t;
      localtime_r(&tt, &x);
      from = t - x.tm_hour * 3600 - x.tm_min * 60 - x.tm_sec;
      to = from + 86400;
      return last = dateOf(t);
    }
  };
  static Minute minuteOf(const Record& r) { Minute m; memcpy((void*)&m, r.data, sizeof m); return m; }

  static void writeEvent(Json& j, uint32_t seq, uint32_t t, const std::string& code, const std::string& text) {
    j.open('[').whole(seq).whole(t).text(code).text(text).close(']');
  }
  static void writeSample(Json& j, const Sample& s, bool brief) {
    j.open('[').whole(s.t).whole(s.solar).whole(s.load).whole(s.batt).whole(s.grid).whole(s.soc).whole(s.gridMin).num(s.battV / 10.0f, 1);
    if (!brief) j.whole(s.freePct);
    j.close(']');
  }

  static void writeDay(Json& j, const Day& d) {
    j.open('[').whole(d.date).num(d.solar).num(d.load).num(d.charge).num(d.discharge).num(d.bought).num(d.sold)
        .whole(d.gridS / 60).whole(d.seenS / 60).whole(d.peakSolar).whole(d.peakLoad).whole(d.seenS ? d.minSoc : 0).whole(d.maxSoc).close(']');
  }

  // The unix time of a moment since the start, 0 while the time is not known.
  uint32_t timeAt(uint32_t upAt) const { uint32_t t = clockNow(); return t ? t - (up() - upAt) : 0; }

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
    // Does the box keep its power when the grid goes? That tells later why it was off.
    offGridS = l.gridOn() ? 0 : offGridS + gap;
    if (offGridS > 180 && feed < 3) store.putUChar("feed", feed = 3);
  }

  void add(const Live& l, float s) {
    auto fine = [](float v) { return isfinite(v) ? v : 0; };
    const float solar = fine(l.solarW()), load = fine(l.loadW), batt = fine(l.battW()), grid = fine(l.gridW), h = s / 3600;
    const uint32_t t = clockNow(), key = (t ? t : up()) / log.every;
    if (key != minute.key) closeMinute();
    if (t) {
      uint32_t date = dateOf(t);
      if (today.date && today.date != date) endDay(date, t);
      today.date = date;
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
    const uint8_t soc = isfinite(l.battPct) ? (uint8_t)l.battPct : 255;
    today.peaks((uint16_t)fminf(solar, 65535), (uint16_t)fminf(load, 65535), soc == 255 ? 100 : soc, soc == 255 ? 0 : soc);
    minute.key = key;
    if (!(s > 0)) return;
    if (!(minute.s > 0)) minute.up = up();
    minute.solar += solar * s; minute.load += load * s; minute.batt += batt * s; minute.grid += grid * s;
    minute.battV += fine(l.battV) * s; minute.pvV += fine(l.pvV[0]) * s; minute.s += s;
    if (l.gridOn()) minute.gridS += s;
    if (allSun(l)) minute.freeS += s;
    minute.soc = l.battPct;
    minute.mode = l.mode;
  }
  float seconds = 0;

  // Do the panels give all they can? With a full battery and little to do the inverter holds them back.
  bool allSun(const Live& l) const {
    if (l.dischargeA > l.chargeA) return true;  // the home takes more than they give
    if (isfinite(mostA) && l.chargeA > mostA - 1.5f) return false;
    if (l.gridW > 150 && solarFirst) return true;
    if (isfinite(bulkV) && l.battV > bulkV - 0.3f) return false;
    return !(isfinite(floatV) && l.battV > floatV - 0.3f && l.battV < floatV + 0.5f && l.chargeA < 6);
  }

  // The minute that has passed becomes a record, and with the others of its five minutes a point of the curve.
  void closeMinute() {
    if (minute.s >= 1) {
      auto avg = [this](double v, double low, double high) { return lround(fmax(low, fmin(high, v / minute.s))); };
      Minute m;
      m.solar = (uint16_t)avg(minute.solar, 0, 65535); m.load = (uint16_t)avg(minute.load, 0, 65535);
      m.batt = (int16_t)avg(minute.batt, -32000, 32000); m.grid = (int16_t)avg(minute.grid, -32000, 32000);
      m.battV = (uint16_t)avg(minute.battV * 100, 0, 65535); m.pvV = (uint16_t)avg(minute.pvV * 10, 0, 65535);
      m.sec = (uint16_t)lround(minute.s); m.gridS = (uint16_t)lround(minute.gridS); m.freeS = (uint16_t)lround(minute.freeS);
      m.soc = isfinite(minute.soc) ? (uint8_t)minute.soc : 255;
      m.mode = minute.mode;
      Record r = {0, minute.up, 'm', 1, {0}, 0};
      memcpy(r.data, &m, sizeof m);
      waiting(r);
      if (timeWas) {
        fold(folder, m, timeAt(minute.up), samples);
        count(battery, m, timeAt(minute.up), timeWas == 2);
      }
    }
    minute = Average();
    // Today is saved with the time up to which it is complete: a minute later is added from the flash after a restart.
    if (timeWas == 2 && millis() - savedAt > 600000) saveToday(clockNow());
  }
  void waiting(const Record& r) {
    newMinutes.push_back(r);
    if (newMinutes.size() > 600) newMinutes.erase(newMinutes.begin());  // only when there is no flash to write to
  }
  void count(Battery& b, const Minute& m, uint32_t t, bool sure) {
    b.add(t + m.sec, m.sec, m.battV / 100.0f, m.batt, m.soc == 255 ? 0 : m.soc, [&](const char* code, const char* text) { if (sure) said.push_back({code, text}); });
  }
  static void fold(Folder& f, const Minute& m, uint32_t t, std::deque<Sample>& to) {
    Sample x;
    if (!f.add(m, t, x)) return;
    to.push_back(x);
    if (to.size() > SAMPLES) to.pop_front();
  }

  // ---------- days ----------

  struct Saved { Day day; uint32_t until; Battery::State battery; };

  void readDays(std::deque<Day>& to) {
    to.clear();
    size_t n = store.getBytesLength("days") / sizeof(Day);
    if (!n || n > DAYS) return;
    std::vector<Day> d(n);
    store.getBytes("days", d.data(), n * sizeof(Day));
    to.assign(d.begin(), d.end());
  }
  void saveDays(const std::deque<Day>& all) {
    std::vector<Day> flat(all.begin(), all.end());
    store.putBytes("days", flat.data(), flat.size() * sizeof(Day));
  }
  void saveToday(uint32_t until) {
    Saved s = {today, until - 2, battery.s};  // the seconds of the two clocks do not change at the same moment
    savedAt = stamp();
    store.putBytes("now", &s, sizeof s);
  }
  static void putDay(std::deque<Day>& all, const Day& d) {
    if (!d.date || !d.seenS) return;
    for (auto& x : all) if (x.date == d.date) { if (d.seenS > x.seenS) x = d; return; }
    all.push_back(d);
    if (all.size() > DAYS) all.pop_front();
  }
  void endDay(uint32_t date, uint32_t t) {
    putDay(days, today);
    today.clear(date);
    if (timeWas != 2) return;  // a guessed date is not kept: replay() works it out again
    saveDays(days);
    saveToday(t / log.every * log.every);
  }

  // Works out today, the days before it and the curve again: from what was saved, and the readings since then.
  void replay() {
    const uint32_t now = clockNow(), date = dateOf(now);
    std::deque<Day> all;
    std::deque<Sample> curve;
    readDays(all);
    Saved s;
    s.day.clear(0);
    s.until = 0;
    if (store.getBytesLength("now") == sizeof s) store.getBytes("now", &s, sizeof s);
    else if (store.getBytesLength("today") == sizeof s.day) store.getBytes("today", &s.day, sizeof s.day);  // from before version 3
    Day d = s.day;
    Battery b;
    if (s.until) b.s = s.battery;
    const bool sure = !guessed;
    DayOf of;
    Folder f;
    const uint32_t near = now - SAMPLES * SLOT;
    auto put = [&](const Record& r, uint32_t t) {
      const Minute m = minuteOf(r);
      if (t >= near) fold(f, m, t, curve);
      if (t < s.until) return true;
      if (of.date(t) != d.date) { putDay(all, d); d.clear(of.date(t)); }
      d.add(m);
      count(b, m, t, sure);
      return true;
    };
    log.each(std::min(near, std::max(s.until, now - (uint32_t)DAYS * 86400)), now + 60, put);
    for (auto& r : newMinutes) if (r.kind == 'm') put(r, timeAt(r.t));
    if (d.date != date) {
      if (d.date < date) putDay(all, d);  // a day in the future comes from a wrong clock
      d.clear(date);
    }
    of.date(now);
    Hold h(data);
    if (up() < now - of.from) d.peaks(today.peakSolar, today.peakLoad, today.minSoc, today.maxSoc);  // more exact than the averages of a minute
    days.swap(all);
    today = d;
    samples.swap(curve);
    folder = f;
    b.s.bulkV = battery.s.bulkV > 0 ? battery.s.bulkV : b.s.bulkV;
    b.s.floatV = battery.s.floatV > 0 ? battery.s.floatV : b.s.floatV;
    b.s.ah = battery.s.ah;
    battery = b;
  }

  // ---------- the flash ----------

  // After every round: writes down what is new, and puts right what was written before the time was known.
  void keep() {
    if (!linked && up() - aliveAt >= 600) {
      aliveAt = up();
      waiting({0, aliveAt, 'a', 1, {0}, 0});
    }
    const uint32_t t = clockNow();
    const int is = !t ? 0 : guessed ? 1 : 2;
    if (is != timeWas) {
      { Hold h(data); closeMinute(); }
      if (is) {
        if (is == 2) {
          Hold h(data);
          for (auto& e : events) if (!e.t) e.t = timeAt(e.up);
        }
        if (open) log.correct(timeAt(0));
        if (is == 2) { lookBack(); open = false; write(true); }
        replay();
        if (is == 2) { Hold h(data); saveDays(days); saveToday(t); }
      }
      timeWas = is;
    }
    if (!said.empty()) {
      decltype(said) all;
      { Hold h(data); all.swap(said); }
      for (auto& x : all) note(x.first, x.second);
      if (is == 2) { Hold h(data); saveToday(t); }  // so that a restart does not find them once more
    }
    if (is == 1 && !looked && up() >= 600) lookBack();
    if (is == 2 || up() >= 600) write(is == 2);
    if (up() - oldestAt >= 86400) { oldestAt = up(); oldest = log.oldest(); }
    if (is == 2 && up() - unitsAt >= 60) { unitsAt = up(); watchUnits(t); }
  }

  void write(bool sure) {
    std::vector<Record> all;
    { Hold h(data); all.swap(newNotes); }
    if (!log.works() || (all.empty() && newMinutes.empty())) return;
    const uint32_t start = timeAt(0);
    if (!sure && !open) { log.unsure(start); open = true; }
    auto put = [&](Ring& ring, Record r) {
      if (sure) { r.t += start; r.up = 0; }
      log.write(ring, r);
    };
    for (auto& r : all) put(log.diary, r);
    for (auto& r : newMinutes) put(log.minutes, r);
    newMinutes.clear();
    if (sure && !oldest) oldest = log.oldest();
  }

  // Two warnings before the units of a month pass the owner's limit: above it every unit may cost more.
  void watchUnits(uint32_t t) {
    float limit, wh;
    uint32_t from;
    {
      Hold h(data);
      limit = homeValue("limit");
      if (!(limit > 0)) return;
      const uint32_t bill = (uint32_t)constrain((int)homeValue("bill"), 1, 28), date = dateOf(t), month = date / 100;
      from = date % 100 >= bill ? month * 100 + bill : (month % 100 == 1 ? month - 89 : month - 1) * 100 + bill;
      wh = today.date >= from ? today.bought : 0;
      for (auto& d : days) if (d.date >= from && d.date != today.date) wh += d.bought;
    }
    const uint32_t level = wh >= limit * 1000 ? 2 : wh >= limit * 900 ? 1 : 0, was = store.getUInt("units", 0);
    if (!level || (was / 4 == from && was % 4 >= level)) return;
    store.putUInt("units", from * 4 + level);
    note("units", std::to_string((int)(wh / 1000)) + " " + plain(limit));
  }

  static const char* whyStarted() {
    switch (esp_reset_reason()) {
      case ESP_RST_SW: return "update";
      case ESP_RST_PANIC: case ESP_RST_INT_WDT: case ESP_RST_TASK_WDT: case ESP_RST_WDT: return "crash";
      case ESP_RST_BROWNOUT: return "weak";
      default: return "";
    }
  }

  // How long was the box off, and why? Known as soon as it has the time again.
  void lookBack() {
    if (looked) return;
    looked = true;
    const Minute m = minuteOf(reading);
    const bool reads = life.kind == 'm';  // the inverter was heard until the end
    const uint32_t start = timeAt(0), end = lifeAt + (reads ? m.sec : 0);
    if (!lifeAt || start < end + log.every + 240) return;
    const char* why = "power";
    if (reads && !m.gridS && m.batt < 0) {
      float cut = NAN;
      { Hold h(data); cut = valueOf(settings, "cutoffV"); }
      if (m.battV / 100.0f < (isfinite(cut) ? cut : 44) + 2.5f || m.soc <= std::max<int>(15, lowBattery)) why = "battery";
    } else if (reads && m.gridS) {
      if (feed > 0) store.putUChar("feed", --feed);
      if (!feed) why = "grid";
    }
    note("off", std::to_string(end) + " " + std::to_string(start) + " " + why, 0);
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
      bulkV = valueOf(s, "bulkV");
      floatV = valueOf(s, "floatV");
      mostA = valueOf(s, "maxCharge");
      solarFirst = valueOf(s, "output") > 0;
      if (bulkV > 5) battery.s.bulkV = bulkV;
      if (floatV > 5) battery.s.floatV = floatV;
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
        if (!clockNow() && theirs > (time_t)std::max<uint32_t>(1700000000, lifeAt)) {  // no internet: better than none, unless it is behind what was written down
          setClock((uint32_t)theirs, false);
        } else if (t && !guessed && keepClock && labs((long)(theirs - (time_t)t)) > 90 && (!clockAt || millis() - clockAt > 72000000)) {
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
  float homeValue(const char* key) const {
    for (auto& part : pi::split(home, ';')) {
      const size_t e = part.find('=');
      if (e != std::string::npos && part.compare(0, e, key) == 0) return strtof(part.c_str() + e + 1, nullptr);
    }
    return 0;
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
