// The whole firmware against a pretend inverter:
// g++ -std=c++17 -Wall -I inverter/test/sim -o /tmp/fw_test inverter/test/firmware_test.cpp && /tmp/fw_test
#include "Arduino.h"
#include <iostream>
static void startAp(); static void joinHome();  // the Arduino IDE adds these lines itself
#include "../EcoInverter/EcoInverter.ino"

uint32_t now = 1, stopAt = 0;
Uart Serial2;
static int bad = 0, n = 0;
#define CHECK(x) do { n++; if (!(x)) { bad++; std::cout << "FAIL line " << __LINE__ << ": " #x "\n  " << web.body << "\n"; } } while (0)

// The pretend inverter and its cable.
static int boardOut = 16;          // the ESP32 pin on the board's output; 0: no board
static bool pullUps = false, on = true, ignoresSet = false, knowsMnchgc = true;
static std::string language = "PI30";
static int output = 0, charger = 2, maxTotal = 60, maxGrid = 30;
static std::vector<std::string> sent;

int digitalRead(int pin) { return pin == 0 || (boardOut && (pin == boardOut || pullUps)); }
void xSemaphoreTake(SemaphoreHandle_t m, int) {
  if (m->held) { std::cout << "DEADLOCK\n"; exit(2); }
  m->held = true;
}
static std::string answer(const std::string& c) {
  if (c == "QPI") return "PI30";
  if (c == "QPIGS") return "227.2 50.0 230.3 50.0 0829 0751 010 447 54.50 020 083 0054 02.7 323.6 00.00 00000 00010110 00 00 00879 010";
  if (c == "QPIGS2") return "03.1 327.3 01026 ";
  if (c == "QMOD") return "L";
  if (c == "QPIWS") return "00000100000000001000000000000000";
  if (c == "QMCHGCR") return "010 020 030 040 050 060 070 080 090 100 110 120";
  if (c == "QMUCHGCR") return "002 010 020 030 040 050 060";
  if (c == "QPIRI") {
    char b[160];
    snprintf(b, sizeof b, "230.0 28.2 230.0 50.0 28.2 6500 6500 48.0 48.0 42.0 54.0 52.5 2 %03d %03d 1 %d %d 9 01 0 0 50.0 0 1 480 0 070", maxGrid, maxTotal, output, charger);
    return b;
  }
  sent.push_back(c);
  int v = atoi(c.substr(c.size() - 3).c_str());
  if (c.rfind("MNCHGC", 0) == 0 && !knowsMnchgc) return "NAK";
  if (ignoresSet) return "ACK";
  if (c.rfind("POP", 0) == 0) output = c[4] - '0';
  else if (c.rfind("PCP", 0) == 0) charger = c[4] - '0';
  else if (c.rfind("MNCHGC", 0) == 0 || c.rfind("MCHGC", 0) == 0) maxTotal = v;
  else if (c.rfind("MUCHGC", 0) == 0) maxGrid = v;
  else return "NAK";
  return "ACK";
}
void Uart::write(const uint8_t* d, size_t len) {
  std::string raw((const char*)d, len);
  if (!on || !boardOut || rx != boardOut || tx != 33 - boardOut) return;
  std::string reply;
  if (language == "Modbus") {
    if (baud == 9600 && (unsigned char)raw[0] == 1) reply = std::string("\x01\x03\x02\x00\x03\xF8\x45", 7);
  } else if (baud == 2400 && raw.size() > 3) {
    std::string cmd = raw.substr(0, raw.size() - 3);
    if (pi30::frame(cmd) == raw) reply = pi30::frame("(" + answer(cmd));
  }
  for (char c : reply) in.push_back(c);
}

static void run(uint32_t ms) { stopAt = now + ms; try { serialTask(nullptr); } catch (Stop&) {} stopAt = UINT32_MAX; }
static bool has(const char* t) { handleStatus(); return web.body.find(t) != std::string::npos; }
static int set(const char* name, const char* value, const char* code = "123456") {
  sent.clear(); web.args = {{"name", name}, {"value", value}}; web.xpin = code; handleSet(); return web.code;
}
static void restart() { state = State(); output = 0; charger = 2; maxTotal = 60; maxGrid = 30; sent.clear(); }

int main() {
  setup();
  // Either wire order works at once, and only questions were sent.
  for (int pin : {16, 17}) {
    restart(); boardOut = pin; run(9000);
    CHECK(has("\"linked\":true") && has("\"board\":true") && has("\"loadW\":751.0") && has("\"pv2W\":1026.0"));
    CHECK(has("\"output\":0,\"charger\":2,\"maxTotal\":60,\"maxGrid\":30") && has("Grid is off") && sent.empty());
  }
  // A board with its own pull-ups: found by trying both ways.
  for (int pin : {16, 17}) { restart(); pullUps = true; boardOut = pin; run(60000); CHECK(has("\"linked\":true")); }
  pullUps = false;  // the last one stays connected

  // Settings: nothing before a PIN exists, nothing with a wrong one.
  CHECK(set("output", "2") == 403 && sent.empty());
  web.xpin = "12"; web.args = {{"ssid", "Home"}, {"pass", "password1"}}; handleSetup(); CHECK(web.code == 400);
  web.xpin = "123456"; handleSetup(); CHECK(web.code == 200);
  CHECK(set("output", "2", "000000") == 403 && sent.empty());
  CHECK(set("output", "2") == 200 && sent == std::vector<std::string>{"POP02"} && output == 2 && has("\"output\":2"));
  CHECK(set("output", "2") == 200 && sent.empty());  // already set: not written again
  CHECK(set("charger", "3") == 200 && charger == 3);
  CHECK(set("maxTotal", "120") == 200 && maxTotal == 120);
  CHECK(set("maxGrid", "2") == 200 && maxGrid == 2);
  CHECK(set("maxGrid", "120") == 400 && set("output", "7") == 400 && set("PBT", "2") == 400 && set("output", "x") == 400 && sent.empty());
  knowsMnchgc = false;
  CHECK(set("maxTotal", "50") == 200 && maxTotal == 50 && sent.size() == 2);
  CHECK(set("maxTotal", "110") == 409 && maxTotal == 50);
  ignoresSet = true;
  CHECK(set("output", "1") == 409 && has("\"output\":2"));  // ACK, but the read back decides
  ignoresSet = false; knowsMnchgc = true;
  for (int i = 0; i < 5; i++) set("output", "1", "999999");
  CHECK(set("output", "1") == 429 && sent.empty());
  now += 61000;
  CHECK(set("output", "1") == 200 && output == 1);

  // Inverter switched off: control closes; back on: it returns by itself.
  on = false; run(60000);
  CHECK(has("\"linked\":false") && !has("\"settings\"") && set("output", "0") == 409 && sent.empty());
  on = true; run(30000);
  CHECK(has("\"linked\":true") && has("\"settings\""));

  // No board, and an inverter with another protocol: said so, no control.
  restart(); boardOut = 0; run(20000);
  CHECK(has("\"linked\":false") && has("\"board\":false"));
  restart(); boardOut = 17; language = "Modbus"; run(30000);
  CHECK(has("\"linked\":false") && has("\"board\":true") && has("01 03 02 00 03 F8 45") && !has("\"settings\"") && set("output", "2") == 409 && sent.empty());

  std::cout << n - bad << " of " << n << " checks passed\n";
  return bad ? 1 : 0;
}
