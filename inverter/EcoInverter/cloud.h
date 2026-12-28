// The link to the owner's Google server: sends readings, fetches changes made in the app away from home.
// The answer comes as short lines ("ok", "next 60", "set 12 output 2"), see ../cloud/EcoInverter.gs.
#pragma once
#include <Arduino.h>
#include <HTTPClient.h>
#include <Preferences.h>
#include <WiFi.h>
#include <WiFiClientSecure.h>
#include "engine.h"
#include "roots.h"

class Cloud {
 public:
  std::string id, version;
  std::function<void(Json&)> about;  // writes the box's own part of the state

  explicit Cloud(Engine& e) : engine(e) {}

  void begin() {
    lock = xSemaphoreCreateMutex();
    store.begin("cloud");
    url = store.getString("url", "").c_str();
    token = store.getString("token", "").c_str();
    join = store.getString("join", "").c_str();
    say(url.empty() ? "off" : "waiting");
  }

  static bool goodUrl(const std::string& u) {
    return u.rfind("https://script.google.com/", 0) == 0 && u.size() < 300 && u.find("/exec") != std::string::npos && u.find(' ') == std::string::npos;
  }

  // An empty url switches the link off.
  void link(const std::string& newUrl, const std::string& code) {
    Hold h(lock);
    url = newUrl;
    join = code;
    token.clear();
    store.putString("url", url.c_str());
    store.putString("join", join.c_str());
    store.putString("token", "");
    state = url.empty() ? "off" : "waiting";
    waitMs = 0;
  }

  void writeState(Json& j) {
    Hold h(lock);
    j.open('{').key("on").flag(!url.empty()).key("state").text(state);
    if (goodAt) j.key("ago").whole((millis() - goodAt) / 1000);
    j.close('}');
  }

  // One round of the internet task.
  void step() {
    std::string to, tok, code;
    bool due;
    {
      Hold h(lock);
      to = url; tok = token; code = join;
      due = millis() - triedAt >= waitMs;
    }
    // An event does not wait for its turn: when the grid goes, the router may have only seconds left.
    bool news = goodAt && !fails && engine.lastEvent() != sentEvent && millis() - goodAt > 3000;
    if (to.empty() || (tok.empty() && code.empty()) || WiFi.status() != WL_CONNECTED || (!due && !news)) {
      vTaskDelay(pdMS_TO_TICKS(500));
      return;
    }
    std::string reply, problem;
    uint32_t wait = 60;
    if (send(to, message(tok, code), reply, problem)) {
      fails = 0;
      wait = obey(reply);
    } else {
      say(problem);
      tls1.stop();  // gives their memory back
      tls2.stop();
      wait = fails < 6 ? 5u << fails : 600;
      fails++;
    }
    Hold h(lock);
    if (url == to) { triedAt = millis(); waitMs = wait * 1000; }
  }

 private:
  Engine& engine;
  Preferences store;
  SemaphoreHandle_t lock = nullptr;
  std::string url, token, join, state = "off";
  uint32_t triedAt = 0, waitMs = 0, goodAt = 0, have = 0, sentRev = 0, sentEvent = 0, daysAt = 0, tryEvent = 0, tryRev = 0;
  bool wantSettings = true, sentDays = false;
  int fails = 0;
  struct Result { std::string cmd, code, ref; };
  std::vector<Result> results;
  WiFiClientSecure tls1, tls2;  // kept open between messages: a new secure connection costs time and data
  HTTPClient http1, http2;

  void say(const std::string& s) { Hold h(lock); state = s; }

  std::string message(const std::string& tok, const std::string& code) {
    Json j;
    j.open('{').key("esp").text(id).key("fw").text(version);
    if (tok.empty()) j.key("join").text(code);
    else j.key("tok").text(tok);
    j.key("state").open('{');
    about(j);
    engine.writeState(j);
    j.close('}');
    tryRev = engine.revision();
    if ((wantSettings || tryRev != sentRev) && engine.hasSettings()) {
      j.key("settings");
      engine.writeSettings(j);
    }
    j.key("log");
    engine.writeSamples(j, have, 60);
    if (!sentDays || millis() - daysAt > 3600000) {
      j.key("days");
      engine.writeDays(j, sentDays ? 3 : Engine::DAYS);
    }
    tryEvent = engine.lastEvent();
    if (tryEvent != sentEvent) {
      j.key("events");
      engine.writeEvents(j, sentEvent);
    }
    if (!results.empty()) {
      j.key("done").open('[');
      for (auto& r : results) j.open('[').text(r.cmd).text(r.code).text(r.ref).close(']');
      j.close(']');
    }
    j.close('}');
    return j.s;
  }

  // Google answers every message with a second address where the reply is waiting.
  bool send(const std::string& to, const std::string& body, std::string& reply, std::string& problem) {
    int code = 0;
    std::string next;
    for (int i = 0; i < 2; i++) {  // the second try: the server had closed the kept connection
      tls1.setCACert(GOOGLE_ROOTS);
      http1.setReuse(true);
      http1.setTimeout(30000);
      if (!http1.begin(tls1, to.c_str())) { problem = "address"; return false; }
      http1.addHeader("Content-Type", "text/plain");
      code = http1.POST((uint8_t*)body.data(), body.size());
      next = http1.getLocation().c_str();
      if (code == 200) reply = http1.getString().c_str();
      http1.end();
      if (code > 0) break;
      tls1.stop();
    }
    if (code <= 0) { problem = "connect"; return false; }
    if (code == 200) return understood(reply, problem);
    if (code != 302 || next.empty()) { problem = "http " + std::to_string(code); return false; }
    for (int i = 0; i < 2; i++) {
      tls2.setCACert(GOOGLE_ROOTS);
      http2.setReuse(true);
      http2.setTimeout(30000);
      if (!http2.begin(tls2, next.c_str())) { problem = "address"; return false; }
      code = http2.GET();
      if (code == 200) reply = http2.getString().c_str();
      http2.end();
      if (code > 0) break;
      tls2.stop();
    }
    if (code != 200) { problem = code > 0 ? "http " + std::to_string(code) : "connect"; return false; }
    return understood(reply, problem);
  }

  static bool understood(const std::string& reply, std::string& problem) {
    if (reply.rfind("ok\n", 0) == 0) return true;
    // a sign-in page instead of the server: the script is not open to "Anyone"
    problem = reply.rfind("no ", 0) == 0 ? reply.substr(3, reply.find('\n') == std::string::npos ? std::string::npos : reply.find('\n') - 3) : "notserver";
    return false;
  }

  // Returns the seconds until the next message.
  uint32_t obey(const std::string& reply) {
    results.clear();
    sentRev = tryRev;
    sentEvent = tryEvent;
    wantSettings = false;
    if (!sentDays || millis() - daysAt > 3600000) { sentDays = true; daysAt = millis(); }
    uint32_t wait = 60;
    for (auto& line : pi::split(reply, '\n')) {
      auto f = pi::split(line, ' ');
      if (f.empty()) continue;
      auto arg = [&f](size_t i) { return i < f.size() ? f[i] : std::string(); };
      if (f[0] == "next") wait = (uint32_t)constrain(atoi(arg(1).c_str()), 2, 900);
      else if (f[0] == "have") have = strtoul(arg(1).c_str(), nullptr, 10);
      else if (f[0] == "now" && !Engine::clockNow()) {
        struct timeval tv = {(time_t)strtoul(arg(1).c_str(), nullptr, 10), 0};
        if (tv.tv_sec > 1700000000) settimeofday(&tv, nullptr);
      } else if (f[0] == "want") {
        if (arg(1) == "settings") wantSettings = true;
        if (arg(1) == "days") sentDays = false;
      } else if (f[0] == "tok" && arg(1).size() >= 16) {
        Hold h(lock);
        token = arg(1);
        join.clear();
        store.putString("token", token.c_str());
        store.putString("join", "");
      } else if (f[0] == "set") {
        Outcome o = engine.change(arg(2), pi::num(arg(3)), "net");
        results.push_back({arg(1), o.code, o.ref});
      } else if (f[0] == "timers") {
        size_t at = line.find(' ', 7);
        bool ok = engine.setTimers(at == std::string::npos ? "" : line.substr(at + 1));
        results.push_back({arg(1), ok ? "done" : "range", ""});
        wantSettings = true;
      } else if (f[0] == "copy") {
        results.push_back({arg(1), engine.saveCopy() ? "done" : "offline", ""});
        wantSettings = true;
      } else if (f[0] == "restore") {
        results.push_back({arg(1), engine.startRestore() ? "sent" : "offline", ""});
      }
    }
    Hold h(lock);
    state = "ok";
    goodAt = stamp();
    return results.empty() ? wait : 2;  // report soon what was done
  }
};
