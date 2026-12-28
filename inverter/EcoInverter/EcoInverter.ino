// EcoSafar Inverter: an ESP32 on the RS232 port of a solar inverter, with its app on http://inverter.local
// Wiring and first start: ../README.md. The wire from the inverter's pin 1 must have its resistor.
#include <Arduino.h>
#include <DNSServer.h>
#include <ESPmDNS.h>
#include <Preferences.h>
#include <Update.h>
#include <WebServer.h>
#include <WiFi.h>
#include <WiFiUdp.h>
#include <esp_sntp.h>
#include "cloud.h"
#include "engine.h"
#include "page.h"
#include "trial.h"

static const char* VERSION = "3.0";
static const char* AP_NAME = "EcoSafar-Inverter";
static const char* AP_PASS = "solar12345";
static const uint16_t FIND_PORT = 4210;  // the phone app calls here to find the box in the home Wi-Fi

static Engine engine;
static Cloud cloud(engine);
static Preferences prefs;
static WebServer web(80);
static DNSServer dns;
static WiFiUDP udp;
static Trial trial;
static String boxId, boxName, wifiName, wifiPass, pin, zone;
static bool apOn = false, mdnsOn = false, updating = false, updateOk = false;
static uint32_t offlineSince = 0, onlineSince = 0, lastJoin = 0, restartAt = 0;
static int pinFails = 0;
static uint32_t pinBlockedAt = 0;

// ---------- answers ----------

static void sendJson(int code, const std::string& s) {
  web.sendHeader("Cache-Control", "no-store");
  web.setContentLength(s.size());
  web.send(code, "application/json", "");
  web.sendContent(s.c_str(), s.size());
}

static void sendCode(int http, const char* code, const std::string& ref = "") {
  Json j;
  j.open('{').key("ok").flag(http == 200).key("code").text(code);
  if (!ref.empty()) j.key("ref").text(ref);
  sendJson(http, j.close('}').s);
}

static uint32_t number(const char* name) { return strtoul(web.arg(name).c_str(), nullptr, 10); }

// The PIN travels in a header: another website open on the same phone cannot send that header here.
static bool pinOk() {
  if (!pin.length()) { sendCode(403, "setup"); return false; }
  if (pinFails >= 5) {
    if (millis() - pinBlockedAt < 60000) { sendCode(429, "locked"); return false; }
    pinFails = 0;
  }
  if (web.header("X-Pin") == pin) { pinFails = 0; return true; }
  if (++pinFails >= 5) pinBlockedAt = millis();
  sendCode(403, "pin");
  return false;
}

static bool goodPin(const String& p) {
  if (p.length() < 4 || p.length() > 12) return false;
  for (char c : p) if (!isdigit((unsigned char)c)) return false;
  return true;
}

// The part of the state that is about the box itself, also sent to the server.
static void writeBox(Json& j) {
  bool online = WiFi.status() == WL_CONNECTED;
  j.key("id").text(boxId.c_str()).key("name").text(boxName.c_str()).key("fw").text(VERSION).key("chip").text(CONFIG_IDF_TARGET);
  j.key("now").whole(Engine::clockNow()).key("up").whole(millis() / 1000).key("free").whole(ESP.getFreeHeap());
  j.key("ip").text(online ? WiFi.localIP().toString().c_str() : "").key("rssi").whole(online ? WiFi.RSSI() : 0);
  j.key("wifi").text(wifiName.c_str()).key("low").whole(engine.lowBattery).key("clock").flag(engine.keepClock);
}

static void handleState() {
  // Without internet the phone's clock is used, so energy and timers have a date.
  uint32_t phone = number("now");
  if (engine.needsClock() && phone > 1700000000) engine.setClock(phone);
  Json j;
  j.s.reserve(1600);
  j.open('{');
  writeBox(j);
  j.key("setup").flag(pin.length() > 0).key("online").flag(WiFi.status() == WL_CONNECTED).key("net");
  cloud.writeState(j);
  engine.writeState(j);
  sendJson(200, j.close('}').s);
}

static void handleSettings() {
  Json j;
  j.s.reserve(5000);
  engine.writeSettings(j);
  sendJson(200, j.s);
}

// Long answers go out in pieces, so they never need one large block of memory.
static void startPieces() {
  web.sendHeader("Cache-Control", "no-store");
  web.setContentLength(CONTENT_LENGTH_UNKNOWN);
  web.send(200, "application/json", "");
}
static void piece(const std::string& s) { if (!s.empty()) web.sendContent(s.c_str(), s.size()); }
// All lines of a list. more(json, after) writes the next few and returns the number or time of the last one.
template <class F> static void sendList(uint32_t after, F more) {
  for (bool first = true;; first = false) {
    Json j;
    uint32_t last = more(j, after);
    if (last == after) return;
    after = last;
    piece((first ? "" : ",") + j.s.substr(1, j.s.size() - 2));
  }
}

static void handleEvents() {  // the last ones, or with ?from= all since then
  if (!web.hasArg("from")) {
    Json j;
    engine.writeEvents(j);
    return sendJson(200, j.s);
  }
  startPieces();
  piece("[");
  sendList(engine.eventBefore(number("from")), [](Json& j, uint32_t after) { return engine.writeEvents(j, after, 40); });
  piece("]");
  web.sendContent("");
}

static void handleHistory() {  // the last two days, or with ?after= and ?until= any others the box still knows
  const uint32_t until = web.hasArg("until") ? number("until") : UINT32_MAX;
  startPieces();
  Json d;
  engine.writeDays(d);
  piece("{\"days\":" + d.s + ",\"log\":[");
  // without a time only what is at hand: months would take too long
  sendList(std::max<uint32_t>(number("after"), web.hasArg("until") || !Engine::clockNow() ? 0 : Engine::clockNow() - Engine::SAMPLES * Engine::SLOT),
           [until](Json& j, uint32_t after) { return engine.writeSamples(j, after, 60, until); });
  piece("]}");
  web.sendContent("");
}

static void handleDays() {
  Json j;
  engine.writeDays(j, number("from"), number("to"));
  sendJson(200, j.s);
}

static void handleHours() {
  startPieces();
  piece("[");
  engine.writeHours(number("from"), piece);
  piece("]");
  web.sendContent("");
}

static void handleSpare() {
  Json j;
  engine.writeSpare(j);
  sendJson(200, j.s);
}

static void handleReport() {
  Json j;
  j.open('{');
  writeBox(j);
  engine.writeState(j);
  Felt f = engine.wires.felt();
  j.key("millivolts").open('[');
  for (int v : f.mv) j.whole(v);
  j.close(']').key("replies");
  engine.wires.report(j);
  sendJson(200, j.close('}').s);
}

// ---------- changes ----------

static void handleSet() {
  if (!pinOk()) return;
  Outcome o = engine.change(web.arg("id").c_str(), pi::num(web.arg("value").c_str()), "app");
  sendCode(o.ok() ? 200 : 409, o.code, o.ref);
}

static void handleTimers() {
  if (!pinOk()) return;
  bool ok = engine.setTimers(web.arg("timers").c_str());
  sendCode(ok ? 200 : 400, ok ? "done" : "range");
}

static void handleCopy() {
  if (!pinOk()) return;
  bool ok = web.arg("do") == "restore" ? engine.startRestore() : engine.saveCopy();
  sendCode(ok ? 200 : 409, ok ? "done" : "offline");
}

static void setZone(const String& z) {
  zone = z;
  sntp_set_time_sync_notification_cb([](struct timeval*) { engine.clockIsRight(); });
  configTzTime(zone.c_str(), "pool.ntp.org", "time.google.com");
}

static void handleConfig() {
  if (!pinOk()) return;
  if (web.hasArg("server")) {  // checked first, so nothing is half saved
    std::string u = web.arg("server").c_str();
    if (!u.empty() && !Cloud::goodUrl(u)) return sendCode(400, "address");
    cloud.link(u, web.arg("join").c_str());
  }
  if (web.hasArg("name") && web.arg("name").length() && web.arg("name").length() <= 40) {
    boxName = web.arg("name");
    prefs.putString("name", boxName);
  }
  if (web.hasArg("low")) {
    engine.lowBattery = (uint8_t)constrain(web.arg("low").toInt(), 0, 90);
    prefs.putUChar("low", engine.lowBattery);
  }
  if (web.hasArg("clock")) {
    engine.keepClock = web.arg("clock") == "1";
    prefs.putBool("clock", engine.keepClock);
  }
  if (web.hasArg("home") && !engine.setHome(web.arg("home").c_str())) return sendCode(400, "range");
  if (web.hasArg("newpin")) {
    if (!goodPin(web.arg("newpin"))) return sendCode(400, "badpin");
    pin = web.arg("newpin");
    prefs.putString("pin", pin);
  }
  sendCode(200, "done");
}

static void handleSetup() {
  String p = web.header("X-Pin"), ssid = web.arg("ssid"), pass = web.arg("pass");
  if (pin.length()) {
    if (!pinOk()) return;
  } else if (!goodPin(p)) {
    return sendCode(400, "badpin");
  }
  if (!ssid.length() || ssid.length() > 32) return sendCode(400, "ssid");
  if (pass.length() && (pass.length() < 8 || pass.length() > 63)) return sendCode(400, "wifipass");
  if (!pin.length()) {
    pin = p;
    prefs.putString("pin", pin);
  }
  wifiName = ssid;
  wifiPass = pass;
  prefs.putString("ssid", wifiName);
  prefs.putString("pass", wifiPass);
  sendCode(200, "done");
  delay(300);
  startAp();  // stays on until the home Wi-Fi works
  WiFi.disconnect();
  joinHome();
}

static void handleScan() {
  int n = WiFi.scanComplete();
  if (n == WIFI_SCAN_FAILED) {
    WiFi.scanNetworks(true);
    n = WIFI_SCAN_RUNNING;
  }
  Json j;
  j.open('{').key("busy").flag(n < 0).key("list").open('[');
  for (int i = 0; i < n && i < 25; i++)
    j.open('[').text(WiFi.SSID(i).c_str()).whole(WiFi.RSSI(i)).flag(WiFi.encryptionType(i) != WIFI_AUTH_OPEN).close(']');
  if (n >= 0) WiFi.scanDelete();
  sendJson(200, j.close(']').close('}').s);
}

// ---------- new firmware over Wi-Fi ----------

static void handleUpdateData() {
  HTTPUpload& up = web.upload();
  if (up.status == UPLOAD_FILE_START) {
    updateOk = false;
    updating = pin.length() && pinFails < 5 && web.header("X-Pin") == pin;
    if (updating) trial.passed();  // the place of the program from before is needed for the new one
    updating = updating && Update.begin(UPDATE_SIZE_UNKNOWN);
  } else if (up.status == UPLOAD_FILE_WRITE && updating) {
    if (Update.write(up.buf, up.currentSize) != up.currentSize) { Update.abort(); updating = false; }
  } else if (up.status == UPLOAD_FILE_END && updating) {
    updateOk = Update.end(true);
    updating = false;
  } else if (up.status == UPLOAD_FILE_ABORTED && updating) {
    Update.abort();
    updating = false;
  }
}

static void handleUpdateEnd() {
  if (!pinOk()) return;
  if (!updateOk) return sendCode(400, "badfile");
  sendCode(200, "done");
  restartAt = millis() + 800;
}

// ---------- Wi-Fi ----------

static void startAp() {
  if (apOn) return;
  WiFi.mode(WIFI_AP_STA);
  apOn = WiFi.softAP(AP_NAME, AP_PASS);
  dns.start(53, "*", WiFi.softAPIP());  // every address leads here, so the phone opens the setup page by itself
  Serial.printf("Own Wi-Fi %s, open http://%s\n", AP_NAME, WiFi.softAPIP().toString().c_str());
}

static void joinHome() {
  lastJoin = offlineSince = millis();
  onlineSince = 0;
  WiFi.begin(wifiName.c_str(), wifiPass.length() ? wifiPass.c_str() : nullptr);
}

static void keepWifi() {
  if (!wifiName.length()) return;
  uint32_t now = millis();
  if (WiFi.status() == WL_CONNECTED) {
    if (!onlineSince) {
      onlineSince = stamp(now);
      if (!mdnsOn && MDNS.begin("inverter")) {
        MDNS.addService("http", "tcp", 80);
        mdnsOn = true;
      }
      udp.begin(FIND_PORT);
      Serial.printf("Home Wi-Fi, open http://inverter.local or http://%s\n", WiFi.localIP().toString().c_str());
    }
    // Two minutes more, so the phone that did the setup can read the new address.
    if (apOn && now - onlineSince > 120000) {
      dns.stop();
      WiFi.softAPdisconnect(true);
      WiFi.mode(WIFI_STA);
      apOn = false;
    }
    return;
  }
  if (onlineSince) { onlineSince = 0; offlineSince = now; }
  if (now - offlineSince > 60000) startAp();
  // Searching for the router disturbs the box's own Wi-Fi, so not while a phone is using it.
  if (now - lastJoin > 30000 && !(apOn && WiFi.softAPgetStationNum() > 0)) {
    lastJoin = now;
    WiFi.disconnect();
    WiFi.begin(wifiName.c_str(), wifiPass.length() ? wifiPass.c_str() : nullptr);
  }
}

static void answerFinder() {
  if (!onlineSince || udp.parsePacket() < 7) return;
  char q[16] = {0};
  udp.read(q, sizeof q - 1);
  if (strncmp(q, "ECOINV?", 7)) return;
  Json j;
  j.open('{').key("id").text(boxId.c_str()).key("name").text(boxName.c_str()).key("ip").text(WiFi.localIP().toString().c_str()).close('}');
  udp.beginPacket(udp.remoteIP(), udp.remotePort());
  udp.write((const uint8_t*)j.s.data(), j.s.size());
  udp.endPacket();
}

static void watchBootButton() {  // held for 5 seconds: forget Wi-Fi and PIN
  static uint32_t down = 0;
  if (digitalRead(PIN_BOOT) == HIGH) { down = 0; return; }
  if (!down) down = stamp();
  if (millis() - down > 5000) {
    prefs.remove("ssid");
    prefs.remove("pass");
    prefs.remove("pin");
    Serial.println("Wi-Fi and PIN erased");
    trial.passed();
    delay(200);
    ESP.restart();
  }
}

// ---------- start ----------

static void serialTask(void*) { for (;;) engine.step(); }
static void cloudTask(void*) { for (;;) cloud.step(); }

void setup() {
  Serial.begin(115200);
  trial.begin();
  pinMode(PIN_BOOT, INPUT_PULLUP);
  char hex[16];
  uint64_t mac = ESP.getEfuseMac();
  snprintf(hex, sizeof hex, "%02X%02X%02X", (unsigned)(mac >> 24 & 0xFF), (unsigned)(mac >> 32 & 0xFF), (unsigned)(mac >> 40 & 0xFF));
  boxId = hex;

  prefs.begin("inverter");
  wifiName = prefs.getString("ssid", "");
  wifiPass = prefs.getString("pass", "");
  pin = prefs.getString("pin", "");
  boxName = prefs.getString("name", "My inverter");
  engine.lowBattery = prefs.getUChar("low", 20);
  engine.keepClock = prefs.getBool("clock", true);
  engine.begin();
  cloud.id = hex;
  cloud.version = VERSION;
  cloud.about = writeBox;
  cloud.begin();

  WiFi.persistent(false);
  WiFi.setHostname("inverter");
  WiFi.setAutoReconnect(false);  // keepWifi() does it
  if (wifiName.length()) {
    WiFi.mode(WIFI_STA);
    joinHome();
  } else {
    startAp();
  }
  setZone("PKT-5");

  static const char* headers[] = {"X-Pin", "If-None-Match"};
  web.collectHeaders(headers, 2);
  web.on("/", HTTP_GET, [] {
    if (web.header("If-None-Match") == PAGE_TAG) return web.send(304);
    web.sendHeader("ETag", PAGE_TAG);
    web.sendHeader("Cache-Control", "no-cache");
    web.sendHeader("Content-Encoding", "gzip");
    web.send_P(200, "text/html; charset=utf-8", (const char*)PAGE, sizeof PAGE);
  });
  web.on("/api/state", HTTP_GET, handleState);
  web.on("/api/settings", HTTP_GET, handleSettings);
  web.on("/api/events", HTTP_GET, handleEvents);
  web.on("/api/history", HTTP_GET, handleHistory);
  web.on("/api/days", HTTP_GET, handleDays);
  web.on("/api/hours", HTTP_GET, handleHours);
  web.on("/api/spare", HTTP_GET, handleSpare);
  web.on("/api/report", HTTP_GET, handleReport);
  web.on("/api/scan", HTTP_GET, handleScan);
  web.on("/api/setup", HTTP_POST, handleSetup);
  web.on("/api/set", HTTP_POST, handleSet);
  web.on("/api/timers", HTTP_POST, handleTimers);
  web.on("/api/copy", HTTP_POST, handleCopy);
  web.on("/api/config", HTTP_POST, handleConfig);
  web.on("/api/update", HTTP_POST, handleUpdateEnd, handleUpdateData);
  web.onNotFound([] {
    if (!apOn || web.uri().startsWith("/api/")) return web.send(404, "text/plain", "Not found");
    web.sendHeader("Location", String("http://") + WiFi.softAPIP().toString() + "/");
    web.send(302, "text/plain", "");
  });
  web.begin();
  xTaskCreatePinnedToCore(serialTask, "inverter", 8192, nullptr, 2, nullptr, 0);
  xTaskCreatePinnedToCore(cloudTask, "internet", 10240, nullptr, 1, nullptr, 0);
}

void loop() {
  web.handleClient();
  if (apOn) dns.processNextRequest();
  keepWifi();
  answerFinder();
  watchBootButton();
  trial.step();
  if (restartAt && (int32_t)(millis() - restartAt) > 0) { trial.passed(); ESP.restart(); }
  delay(2);
}
