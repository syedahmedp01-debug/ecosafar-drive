// The inverter's RS232 port on two pins of the ESP32, without a converter board.
//
// RS232 rests at -5 to -12 V and is upside down compared with the ESP32's own serial signal. The ESP32's serial port can turn
// the signal over by itself, and an RS232 input accepts its 0 and 3.3 V. The voltage from the inverter is taken off by one
// resistor (47k, 22k to 100k is fine) in the wire from the inverter's sending pin; the ESP32 pin must never get it without.
// A MAX3232 board also works: the two are told apart by feeling the pins.
#pragma once
#include <Arduino.h>
#include <driver/gpio.h>
#include <map>
#include "model.h"

#if CONFIG_IDF_TARGET_ESP32C3 || CONFIG_IDF_TARGET_ESP32C6 || CONFIG_IDF_TARGET_ESP32H2
#define INVERTER_SERIAL Serial1
static const int PIN_A = 4, PIN_B = 5, PIN_BOOT = 9;
#elif CONFIG_IDF_TARGET_ESP32S2
#define INVERTER_SERIAL Serial1
static const int PIN_A = 16, PIN_B = 17, PIN_BOOT = 0;
#else  // ESP32 and ESP32-S3
#define INVERTER_SERIAL Serial2
static const int PIN_A = 16, PIN_B = 17, PIN_BOOT = 0;
#endif

struct Hold {
  SemaphoreHandle_t s;
  explicit Hold(SemaphoreHandle_t x) : s(x) { xSemaphoreTake(s, portMAX_DELAY); }
  ~Hold() { xSemaphoreGive(s); }
  Hold(const Hold&) = delete;
};

// What each pin feels: 'n' nothing, 'l' an RS232 wire, 'h' the output of a MAX3232 board.
struct Felt {
  char a = 'n', b = 'n';
  bool direct = true, swapped = false;
};

class Wires : public Line {
 public:
  void begin() { lock = xSemaphoreCreateMutex(); }

  Felt felt() {
    Hold h(lock);
    return last;
  }

  // Feels the pins and opens the serial port. Which wire sends can not always be felt, so it is tried both ways in turn.
  void open() {
    INVERTER_SERIAL.end();
    Felt f = felt();
    f.a = feel(PIN_A);
    f.b = feel(PIN_B);
    f.direct = f.a != 'h' && f.b != 'h';
    if (!f.direct && f.a != f.b) f.swapped = f.b == 'h';
    else f.swapped = !f.swapped;
    { Hold h(lock); last = f; }
    int rx = f.swapped ? PIN_B : PIN_A, tx = f.swapped ? PIN_A : PIN_B;
    INVERTER_SERIAL.setRxBufferSize(1024);
    INVERTER_SERIAL.begin(2400, SERIAL_8N1, rx, tx, f.direct);  // the last one turns the signal over
    if (f.direct) gpio_set_pull_mode((gpio_num_t)rx, GPIO_FLOATING);  // the resistor alone sets the level
    gpio_set_drive_capability((gpio_num_t)tx, GPIO_DRIVE_CAP_0);    // weakest, harmless if it meets another output
  }

  void baud(uint32_t rate) override {
    INVERTER_SERIAL.updateBaudRate(rate);
    pause(30);
  }

  std::string exchange(const std::string& out, bool untilCr, uint32_t timeoutMs) override {
    while (INVERTER_SERIAL.available()) INVERTER_SERIAL.read();
    INVERTER_SERIAL.write((const uint8_t*)out.data(), out.size());
    INVERTER_SERIAL.flush();
    std::string in;
    uint32_t start = millis(), last = start;
    const uint32_t silence = untilCr ? 400 : 60;
    while (millis() - start < timeoutMs && in.size() < 512) {
      if (!INVERTER_SERIAL.available()) {
        if (!in.empty() && millis() - last > silence) break;
        pause(5);
        continue;
      }
      char c = (char)INVERTER_SERIAL.read();
      last = millis();
      if (untilCr && c == '\r') break;
      in += c;
    }
    return in;
  }

  void pause(uint32_t ms) override { vTaskDelay(pdMS_TO_TICKS(ms)); }

  void remember(const std::string& question, const std::string& reply) override {
    Hold h(lock);
    if (replies.size() < 60 || replies.count(question)) replies[question] = reply;
  }
  void forget() {
    Hold h(lock);
    replies.clear();
  }

  bool anyReply() {
    Hold h(lock);
    for (auto& r : replies) if (!r.second.empty()) return true;
    return false;
  }

  // Everything the inverter said last, for whoever has to find a fault from far away.
  void report(Json& j) {
    Hold h(lock);
    j.open('{');
    for (auto& r : replies) {
      bool plain = true;
      for (unsigned char c : r.second) if (c < 32 || c > 126) plain = false;
      std::string shown = r.second;
      if (!plain) {
        char b[4];
        shown = "hex";
        for (unsigned char c : r.second) { snprintf(b, sizeof b, " %02X", c); shown += b; }
      }
      j.key(r.first.c_str()).text(shown);
    }
    j.close('}');
  }

 private:
  SemaphoreHandle_t lock = nullptr;
  Felt last;
  std::map<std::string, std::string> replies;

  static bool mostlyHigh(int pin, int mode) {
    int high = 0;
    pinMode(pin, mode);
    delay(15);
    for (int i = 0; i < 30; i++) {
      high += digitalRead(pin) == HIGH;
      delay(1);
    }
    return high > 15;
  }
  static char feel(int pin) {
    if (mostlyHigh(pin, INPUT_PULLDOWN)) return 'h';  // something holds it up against the pull-down
    if (!mostlyHigh(pin, INPUT_PULLUP)) return 'l';   // something holds it down against the pull-up
    return 'n';
  }
};
