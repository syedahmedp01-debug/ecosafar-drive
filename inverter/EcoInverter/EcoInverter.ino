// EcoSafar Inverter: ESP32 on the RS232 port of a Ziewnic Diamond PV8500, with its app on http://inverter.local
// Wiring and first start: ../README.md. The ESP32 must never touch the RJ45 port without the MAX3232 board.
#include <Arduino.h>
#include <ESPmDNS.h>
#include <Preferences.h>
#include <WebServer.h>
#include <WiFi.h>
#include <driver/gpio.h>
#include "page.h"
#include "pi30.h"

static const int PIN_A = 16;     // the two data wires of the MAX3232 board, either way round:
static const int PIN_B = 17;     // openSerial() finds out which one the board sends on
static const int PIN_BOOT = 0;   // BOOT button: hold 5 seconds to erase Wi-Fi and PIN
static const char* AP_NAME = "EcoSafar-Inverter";
static const char* AP_PASS = "solar12345";

struct Probe { const char* name; uint32_t baud; std::string reply; };

// Shared between the serial task and the web server, only touched while holding stateLock.
struct State {
  bool linked = false, everLinked = false, hasLive = false, hasSettings = false, hasPv2 = false;
  bool board = false;  // the MAX3232 board was felt on one of the two pins
  uint32_t liveAt = 0;
  uint32_t baud = 2400;
  char mode = '?';
  pi30::Live live;
  pi30::Pv2 pv2;
  pi30::Settings set;
  std::vector<int> totalOptions, gridOptions;
  std::vector<std::string> warnings;
  Probe probes[4] = {{"PI30", 2400, ""}, {"PI30", 9600, ""}, {"PI18", 2400, ""}, {"Modbus", 9600, ""}};
};

static State state;
static SemaphoreHandle_t stateLock, serialLock;
static Preferences prefs;
static WebServer web(80);
static String wifiName, wifiPass, pin;
static bool apOn = false, mdnsOn = false;
static uint32_t offlineSince = 0, onlineSince = 0, lastJoin = 0;
static int pinFails = 0;
static uint32_t pinBlockedAt = 0;

struct Hold {
  SemaphoreHandle_t s;
  explicit Hold(SemaphoreHandle_t x) : s(x) { xSemaphoreTake(s, portMAX_DELAY); }
  ~Hold() { xSemaphoreGive(s); }
};

// ---------- serial line ----------

static std::string exchangeRaw(const std::string& out, bool untilCr, uint32_t timeoutMs) {
  while (Serial2.available()) Serial2.read();
  Serial2.write((const uint8_t*)out.data(), out.size());
  Serial2.flush();
  std::string in;
  uint32_t start = millis(), last = start;
  while (millis() - start < timeoutMs && in.size() < 300) {
    if (!Serial2.available()) {
      if (!untilCr && !in.empty() && millis() - last > 60) break;  // Modbus ends with silence
      vTaskDelay(pdMS_TO_TICKS(5));
      continue;
    }
    char c = Serial2.read();
    last = millis();
    if (untilCr && c == '\r') break;
    in += c;
  }
  return in;
}

// Caller holds serialLock.
static bool ask(const std::string& cmd, std::string& body) {
  return pi30::unframe(exchangeRaw(pi30::frame(cmd), true, 2000), body);
}

static bool query(const std::string& cmd, std::string& body) {
  Hold h(serialLock);
  return ask(cmd, body) && body != "NAK";
}

static void readSettings(const std::string& body) {
  pi30::Settings s;
  if (!pi30::parseSettings(body, s)) return;
  Hold h(stateLock);
  state.set = s;
  state.hasSettings = true;
}

// A MAX3232 output rests high, its input floats. With the pins pulled down softly only the output stays high.
static void openSerial() {
  static bool swapped = false;
  int highA = 0, highB = 0;
  Hold h(serialLock);
  Serial2.end();
  pinMode(PIN_A, INPUT_PULLDOWN);
  pinMode(PIN_B, INPUT_PULLDOWN);
  delay(20);
  for (int i = 0; i < 40; i++) {
    highA += digitalRead(PIN_A) == HIGH;
    highB += digitalRead(PIN_B) == HIGH;
    delay(1);
  }
  bool a = highA > 20, b = highB > 20;
  if (a != b) swapped = b;
  else swapped = !swapped;  // the board has its own pull-ups, or none was felt: try both ways in turn
  int rx = swapped ? PIN_B : PIN_A, tx = swapped ? PIN_A : PIN_B;
  Serial2.setRxBufferSize(512);
  Serial2.begin(2400, SERIAL_8N1, rx, tx);
  gpio_set_drive_capability((gpio_num_t)tx, GPIO_DRIVE_CAP_0);  // weakest, harmless if it meets the board's output
  Hold s(stateLock);
  state.board = a || b;
}

// Only questions are sent here, never a setting.
static bool findInverter() {
  openSerial();
  static const uint8_t modbusRead[] = {0x01, 0x03, 0x00, 0xC9, 0x00, 0x01, 0x54, 0x34};
  for (int i = 0; i < 4; i++) {
    std::string raw, body;
    {
      Hold h(serialLock);
      Serial2.updateBaudRate(state.probes[i].baud);
      delay(50);
      if (i < 2) {
        raw = exchangeRaw(pi30::frame("QPI"), true, 1200);
        // Some copies do not know QPI, but a full status reply is proof enough.
        pi30::Live l;
        if (!(pi30::unframe(raw, body) && body.rfind("PI30", 0) == 0)) {
          std::string second = exchangeRaw(pi30::frame("QPIGS"), true, 1500);
          if (!second.empty()) raw = second;
          if (!(pi30::unframe(second, body) && pi30::parseLive(body, l))) body.clear();
        }
      } else if (i == 2) {
        raw = exchangeRaw(pi30::frame("^P005PI"), true, 1200);
      } else {
        raw = exchangeRaw(std::string((const char*)modbusRead, sizeof modbusRead), false, 1000);
      }
    }
    Hold h(stateLock);
    state.probes[i].reply = raw;
    if (i < 2 && !body.empty()) {
      state.linked = state.everLinked = true;
      state.baud = state.probes[i].baud;
      return true;
    }
  }
  return false;
}

static void serialTask(void*) {
  int fails = 0, pv2Fails = 0;
  uint32_t settingsAt = 0;
  bool first = true;
  for (;;) {
    if (!state.linked) {
      fails = pv2Fails = 0;
      first = true;
      if (!findInverter()) { vTaskDelay(pdMS_TO_TICKS(4000)); continue; }
    }
    std::string b;
    pi30::Live l;
    if (query("QPIGS", b) && pi30::parseLive(b, l)) {
      fails = 0;
      Hold h(stateLock);
      state.live = l;
      state.hasLive = true;
      state.liveAt = millis();
    } else if (++fails >= 5) {
      Hold h(stateLock);
      state.linked = false;
      state.hasSettings = false;  // no control until it is identified and read again
      continue;
    }
    if (query("QMOD", b) && !b.empty()) { Hold h(stateLock); state.mode = b[0]; }
    if (query("QPIWS", b)) { auto w = pi30::parseWarnings(b); Hold h(stateLock); state.warnings = w; }
    if (pv2Fails < 3) {
      pi30::Pv2 p;
      bool ok = query("QPIGS2", b) && pi30::parsePv2(b, p);
      pv2Fails = ok ? 0 : pv2Fails + 1;
      Hold h(stateLock);
      if (ok) { state.pv2 = p; state.hasPv2 = true; }
      else if (pv2Fails >= 3) state.hasPv2 = false;
    }
    if (first || millis() - settingsAt > 30000) {
      if (query("QPIRI", b)) readSettings(b);
      bool needOptions;
      { Hold h(stateLock); needOptions = first || state.totalOptions.empty() || state.gridOptions.empty(); }
      if (needOptions) {
        if (query("QMCHGCR", b)) { auto o = pi30::parseOptions(b); Hold h(stateLock); state.totalOptions = o; }
        if (query("QMUCHGCR", b)) { auto o = pi30::parseOptions(b); Hold h(stateLock); state.gridOptions = o; }
      }
      settingsAt = millis();
      first = false;
    }
    vTaskDelay(pdMS_TO_TICKS(1000));
  }
}

// ---------- web ----------

static String quoted(const std::string& s) {
  String o = "\"";
  char b[8];
  for (unsigned char c : s) {
    if (c == '"' || c == '\\') { o += '\\'; o += (char)c; }
    else if (c < 32 || c > 126) { snprintf(b, sizeof b, "\\u%04x", c); o += b; }
    else o += (char)c;
  }
  return o + "\"";
}

static String list(const std::vector<int>& v) {
  String o = "[";
  for (size_t i = 0; i < v.size(); i++) { if (i) o += ','; o += v[i]; }
  return o + "]";
}

static void sendJson(int code, const String& s) {
  web.sendHeader("Cache-Control", "no-store");
  web.send(code, "application/json", s);
}

static void sendMessage(int code, bool ok, const char* message) {
  sendJson(code, String("{\"ok\":") + (ok ? "true" : "false") + ",\"message\":" + quoted(message) + "}");
}

static void handleStatus() {
  State s;
  { Hold h(stateLock); s = state; }
  auto num = [](float f) { return String(f, 1); };
  bool online = WiFi.status() == WL_CONNECTED;
  String o = "{\"linked\":";
  o += s.linked ? "true" : "false";
  o += ",\"everLinked\":"; o += s.everLinked ? "true" : "false";
  o += ",\"board\":"; o += s.board ? "true" : "false";
  o += ",\"baud\":" + String(s.baud);
  o += ",\"setup\":"; o += pin.length() ? "true" : "false";
  o += ",\"uptime\":" + String(millis() / 1000);
  o += ",\"wifi\":{\"name\":" + quoted(wifiName.c_str()) + ",\"online\":" + (online ? "true" : "false") +
       ",\"ip\":" + quoted(online ? WiFi.localIP().toString().c_str() : "") + ",\"rssi\":" + String(online ? WiFi.RSSI() : 0) + "}";
  if (s.hasLive) {
    const auto& l = s.live;
    o += ",\"age\":" + String((millis() - s.liveAt) / 1000);
    o += ",\"mode\":" + quoted(std::string(1, s.mode));
    o += ",\"live\":{\"gridV\":" + num(l.gridV) + ",\"gridHz\":" + num(l.gridHz) + ",\"outV\":" + num(l.outV) + ",\"outHz\":" + num(l.outHz) +
         ",\"loadVA\":" + num(l.loadVA) + ",\"loadW\":" + num(l.loadW) + ",\"loadPct\":" + num(l.loadPct) + ",\"battV\":" + String(l.battV, 2) +
         ",\"chargeA\":" + num(l.chargeA) + ",\"dischargeA\":" + num(l.dischargeA) + ",\"battPct\":" + num(l.battPct) + ",\"tempC\":" + num(l.tempC) +
         ",\"pv1V\":" + num(l.pv1V) + ",\"pv1A\":" + num(l.pv1A) + ",\"pv1W\":" + num(l.pv1W);
    if (s.hasPv2) o += ",\"pv2V\":" + num(s.pv2.v) + ",\"pv2A\":" + num(s.pv2.a) + ",\"pv2W\":" + num(s.pv2.w);
    o += "}";
  }
  o += ",\"warnings\":[";
  for (size_t i = 0; i < s.warnings.size(); i++) { if (i) o += ','; o += quoted(s.warnings[i]); }
  o += "]";
  if (s.hasSettings)
    o += ",\"settings\":{\"output\":" + String(s.set.output) + ",\"charger\":" + String(s.set.charger) + ",\"maxTotal\":" + String(s.set.maxTotalA) +
         ",\"maxGrid\":" + String(s.set.maxGridA) + ",\"totalOptions\":" + list(s.totalOptions) + ",\"gridOptions\":" + list(s.gridOptions) + "}";
  o += ",\"probes\":[";
  for (int i = 0; i < 4; i++) {
    std::string hex;
    char b[4];
    for (unsigned char c : s.probes[i].reply) { snprintf(b, sizeof b, "%02X ", c); hex += b; }
    if (i) o += ',';
    o += "{\"name\":" + quoted(s.probes[i].name) + ",\"baud\":" + String(s.probes[i].baud) + ",\"text\":" + quoted(s.probes[i].reply) + ",\"hex\":" + quoted(hex) + "}";
  }
  sendJson(200, o + "]}");
}

// The PIN travels in a header: another website open on the same phone cannot send that header here.
static bool pinOk() {
  if (pinFails >= 5) {
    if (millis() - pinBlockedAt < 60000) { sendMessage(429, false, "Too many wrong PINs. Wait one minute."); return false; }
    pinFails = 0;
  }
  if (web.header("X-Pin") == pin) { pinFails = 0; return true; }
  if (++pinFails >= 5) pinBlockedAt = millis();
  sendMessage(403, false, "Wrong PIN. Nothing was changed.");
  return false;
}

static void handleSetup() {
  String newPin = web.header("X-Pin"), ssid = web.arg("ssid"), pass = web.arg("pass");
  if (pin.length()) {
    if (!pinOk()) return;
  } else {
    bool digits = newPin.length() >= 6 && newPin.length() <= 12;
    for (char c : newPin) if (!isdigit((unsigned char)c)) digits = false;
    if (!digits) return sendMessage(400, false, "The PIN must be 6 to 12 digits.");
  }
  if (!ssid.length() || ssid.length() > 32) return sendMessage(400, false, "Enter the name of your home Wi-Fi.");
  if (pass.length() && (pass.length() < 8 || pass.length() > 63)) return sendMessage(400, false, "A Wi-Fi password has 8 to 63 characters.");
  if (!pin.length()) { pin = newPin; prefs.putString("pin", pin); }
  wifiName = ssid;
  wifiPass = pass;
  prefs.putString("ssid", wifiName);
  prefs.putString("pass", wifiPass);
  sendMessage(200, true, "Saved. The ESP32 is joining your Wi-Fi.");
  delay(300);
  startAp();  // stays on until the home Wi-Fi works
  WiFi.disconnect();
  joinHome();
}

static void handleSet() {
  if (!pin.length()) return sendMessage(403, false, "Finish the Wi-Fi and PIN setup first.");
  if (!pinOk()) return;
  std::string name = web.arg("name").c_str();
  String text = web.arg("value");
  bool numeric = text.length() > 0 && text.length() <= 3;
  for (char c : text) if (!isdigit((unsigned char)c)) numeric = false;
  int value = numeric ? text.toInt() : -1;

  std::vector<std::string> cmds;
  bool ready;
  int before;
  {
    Hold h(stateLock);
    ready = state.linked && state.hasSettings;
    before = pi30::current(name, state.set);
    cmds = pi30::setCommands(name, value, state.totalOptions, state.gridOptions);
  }
  if (!ready) return sendMessage(409, false, "The inverter is not connected. Nothing was sent.");
  if (cmds.empty()) return sendMessage(400, false, "This inverter does not offer that value. Nothing was sent.");
  // The inverter keeps settings in memory that wears out, so an unchanged value is not written again.
  if (before == value) return sendMessage(200, true, "The inverter already has this setting.");

  bool refused = false, confirmed = false, read = false;
  std::string last;
  {
    Hold h(serialLock);
    std::string b;
    for (auto& c : cmds) {
      refused = ask(c, b) && b == "NAK";
      if (!refused) break;  // accepted, or no clear answer: read back before anything else is sent
    }
    // What the inverter says afterwards decides, not the ACK.
    for (int i = 0; i < 4 && !confirmed && !(refused && read); i++) {
      delay(500);
      pi30::Settings s;
      if (ask("QPIRI", b) && pi30::parseSettings(b, s)) { read = true; last = b; confirmed = pi30::current(name, s) == value; }
    }
  }
  if (read) readSettings(last);
  if (confirmed) return sendMessage(200, true, "Done. The inverter confirms the new setting.");
  if (refused) return sendMessage(409, false, "The inverter refused this setting.");
  if (read) return sendMessage(409, false, "The inverter did not take the change. The app shows what it has now.");
  sendMessage(504, false, "No clear answer from the inverter. Check the setting on its screen.");
}

// ---------- Wi-Fi ----------

static void startAp() {
  if (apOn) return;
  WiFi.mode(WIFI_AP_STA);
  apOn = WiFi.softAP(AP_NAME, AP_PASS);
  Serial.printf("Own Wi-Fi %s, open http://%s\n", AP_NAME, WiFi.softAPIP().toString().c_str());
}

static void joinHome() {
  lastJoin = offlineSince = millis();
  WiFi.begin(wifiName.c_str(), wifiPass.length() ? wifiPass.c_str() : nullptr);
}

static void keepWifi() {
  if (!wifiName.length()) return;
  uint32_t now = millis();
  if (WiFi.status() == WL_CONNECTED) {
    if (!onlineSince) {
      onlineSince = now;
      if (!mdnsOn && MDNS.begin("inverter")) { MDNS.addService("http", "tcp", 80); mdnsOn = true; }
      Serial.printf("Home Wi-Fi, open http://inverter.local or http://%s\n", WiFi.localIP().toString().c_str());
    }
    // Two minutes more, so the phone that did the setup can read the new address.
    if (apOn && now - onlineSince > 120000) { WiFi.softAPdisconnect(true); WiFi.mode(WIFI_STA); apOn = false; }
    return;
  }
  if (onlineSince) { onlineSince = 0; offlineSince = now; }
  if (now - offlineSince > 60000) startAp();
  // Searching for the router disturbs the ESP32's own Wi-Fi, so not while a phone is using it.
  if (now - lastJoin > 30000 && !(apOn && WiFi.softAPgetStationNum() > 0)) {
    lastJoin = now;
    WiFi.disconnect();
    WiFi.begin(wifiName.c_str(), wifiPass.length() ? wifiPass.c_str() : nullptr);
  }
}

static void watchBootButton() {
  static uint32_t down = 0;
  if (digitalRead(PIN_BOOT) == HIGH) { down = 0; return; }
  if (!down) down = millis() | 1;
  if (millis() - down > 5000) {
    prefs.clear();
    Serial.println("Wi-Fi and PIN erased");
    delay(200);
    ESP.restart();
  }
}

void setup() {
  Serial.begin(115200);
  pinMode(PIN_BOOT, INPUT_PULLUP);
  stateLock = xSemaphoreCreateMutex();
  serialLock = xSemaphoreCreateMutex();

  prefs.begin("inverter");
  wifiName = prefs.getString("ssid", "");
  wifiPass = prefs.getString("pass", "");
  pin = prefs.getString("pin", "");
  WiFi.persistent(false);
  WiFi.setHostname("inverter");
  WiFi.setAutoReconnect(false);  // keepWifi() does it
  if (wifiName.length()) { WiFi.mode(WIFI_STA); joinHome(); }
  else startAp();

  static const char* headers[] = {"X-Pin"};
  web.collectHeaders(headers, 1);
  web.on("/", HTTP_GET, [] { web.send_P(200, "text/html; charset=utf-8", PAGE); });
  web.on("/api/status", HTTP_GET, handleStatus);
  web.on("/api/setup", HTTP_POST, handleSetup);
  web.on("/api/set", HTTP_POST, handleSet);
  web.onNotFound([] { web.send(404, "text/plain", "Not found"); });
  web.begin();
  xTaskCreatePinnedToCore(serialTask, "inverter", 8192, nullptr, 1, nullptr, 0);
}

void loop() {
  web.handleClient();
  keepWifi();
  watchBootButton();
  delay(2);
}
