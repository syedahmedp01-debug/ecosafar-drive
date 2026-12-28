// The inverter's RS232 port on two pins of the ESP32, without a converter board.
//
// RS232 rests at -5 to -12 V and is upside down compared with the ESP32's own serial signal. The ESP32's serial port can turn
// the signal over by itself, and an RS232 input accepts its 0 and 3.3 V. The voltage from the inverter is taken off by one
// resistor (47k, 20k to 68k is fine) in the wire from the inverter's sending pin; the ESP32 pin must never get it without.
// A MAX3232 board also works: the two are told apart by feeling the pins.
//
// The plain ESP32 and the S3 also measure the voltage on their pins. So it notices when the resistor is in the wrong wire, before the other
// one, with its -5 to -12 V, is connected without a resistor.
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
#elif CONFIG_IDF_TARGET_ESP32S3
static const int PIN_A = 1, PIN_B = 3, PIN_BOOT = 0;  // both can measure, and boards with a camera leave them free (it has 4 to 13 and 15 to 18)
#ifdef EMULATED
#define INVERTER_SERIAL Serial1  // the emulated S3 has no third one, and can not measure
#else
#define INVERTER_SERIAL Serial2
#define CAN_MEASURE 1
#include <driver/rtc_io.h>
#if ESP_ARDUINO_VERSION_MAJOR < 3
#include <driver/adc.h>
#endif
#endif
#else  // the plain ESP32
#define INVERTER_SERIAL Serial2
static const int PIN_A = 32, PIN_B = 33, PIN_BOOT = 0;
#ifndef EMULATED
#define CAN_MEASURE 1
#if ESP_ARDUINO_VERSION_MAJOR < 3
#include <driver/adc.h>
#endif
#endif
#endif

// The time for a "since when" in which 0 means never. It is never ahead of millis(), or "millis() - since" would be 49 days.
static inline uint32_t stamp(uint32_t now = millis()) { return now ? now : UINT32_MAX; }

struct Hold {
  SemaphoreHandle_t s;
  explicit Hold(SemaphoreHandle_t x) : s(x) { xSemaphoreTake(s, portMAX_DELAY); }
  ~Hold() { xSemaphoreGive(s); }
  Hold(const Hold&) = delete;
};

// What each pin feels: 'n' nothing, 'l' an RS232 wire, 'h' a positive voltage (the output of a MAX3232 board, or a supply), 'r' a
// wire without voltage behind the resistor: the inverter is off, or this is the wire it listens on.
struct Felt {
  char a = 'n', b = 'n';
  bool direct = true, swapped = false;
  int mv[4] = {-1, -1, -1, -1};  // millivolts with the pin pulled up and down, first on A, then on B
};

class Wires : public Line {
 public:
  void begin() { lock = xSemaphoreCreateMutex(); }

  Felt felt() {
    Hold h(lock);
    return last;
  }

  // Feels the pins and opens the serial port. Which wire sends can not always be felt, so it is tried both ways in turn, first the
  // one that worked last.
  void open() {
    INVERTER_SERIAL.end();
    talked = false;
    Felt f = felt();
    f.a = feel(PIN_A, f.mv);
    f.b = feel(PIN_B, f.mv + 2);
    f.direct = f.a != 'h' && f.b != 'h';
    if (!f.direct && f.a != f.b) f.swapped = f.b == 'h';
    else f.swapped = tries++ % 2 ? !right : right;
    { Hold h(lock); last = f; }
    int rx = f.swapped ? PIN_B : PIN_A, tx = f.swapped ? PIN_A : PIN_B;
    INVERTER_SERIAL.setRxBufferSize(1024);
    INVERTER_SERIAL.begin(2400, SERIAL_8N1, rx, tx, f.direct);  // the last one turns the signal over
    // With a wire the resistor alone sets the level. Without one the pin would catch the hum of the mains and take it for an answer.
    if (f.direct) gpio_set_pull_mode((gpio_num_t)rx, (f.swapped ? f.b : f.a) == 'n' ? GPIO_PULLDOWN_ONLY : GPIO_FLOATING);
    gpio_set_drive_capability((gpio_num_t)tx, GPIO_DRIVE_CAP_0);    // weakest, harmless if it meets another output
  }

  void works() {
    right = felt().swapped;
    tries = 0;
  }
  bool answered() const { return talked; }  // anything at all since open()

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
    talked = talked || !in.empty();
    return in;
  }

  void pause(uint32_t ms) override { vTaskDelay(pdMS_TO_TICKS(ms)); }

  void remember(const std::string& question, const std::string& reply) override {
    Hold h(lock);
    bool known = replies.count(question);
    if (known ? !reply.empty() : replies.size() < 60) replies[question] = reply;  // silence does not replace what it said before
  }
  void forget(bool onlyUnanswered = false) {
    Hold h(lock);
    for (auto r = replies.begin(); r != replies.end();) r = onlyUnanswered && !r->second.empty() ? std::next(r) : replies.erase(r);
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
  bool right = false, talked = false;  // right: which way round it worked
  unsigned tries = 0;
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
  static char feel(int pin, int* mv) {
    bool held = mostlyHigh(pin, INPUT_PULLDOWN), up = mostlyHigh(pin, INPUT_PULLUP);
#ifdef CAN_MEASURE
    mv[0] = lowest(pin, GPIO_PULLUP_ONLY);
    mv[1] = lowest(pin, GPIO_PULLDOWN_ONLY);
    pinMode(pin, INPUT);  // digital again
    // Against the pull-up of about 45k the sending wire stays below 0 V behind 47k. The listening wire comes to 1.8 V behind it,
    // to 0.3 V without it, and no wire at all to 3.3 V. Behind 20k it comes to 1.2 V. The limits allow for 33k to 47k with
    // pull-ups of 30k to 80k, for 20k to 68k with 35k to 60k, and for a poor meter.
    if (!held && mv[0] > 740 && mv[0] < 2700) return 'r';
#endif
    return held ? 'h' : up ? 'n' : 'l';
  }
#ifdef CAN_MEASURE
  // Millivolts. The lowest in 25 ms, more than one wave of the mains: neither hum nor a late reply on the wire can hide its rest.
  static int lowest(int pin, gpio_pull_mode_t pull) {
    analogRead(pin);  // makes it an analog pin, and switches its pulls off
    gpio_set_pull_mode((gpio_num_t)pin, pull);
#if CONFIG_IDF_TARGET_ESP32S3  // an analog pin has pulls of its own there
    if (pull == GPIO_PULLUP_ONLY) rtc_gpio_pullup_en((gpio_num_t)pin);
    else rtc_gpio_pulldown_en((gpio_num_t)pin);
#endif
    delay(10);
    int low = 4095;
    for (int i = 0; i < 25; i++) {
#if ESP_ARDUINO_VERSION_MAJOR < 3
      low = std::min(low, adc1_get_raw((adc1_channel_t)digitalPinToAnalogChannel(pin)));  // analogRead would switch the pulls off again
#else
      low = std::min(low, (int)analogRead(pin));
#endif
      delay(1);
    }
#if CONFIG_IDF_TARGET_ESP32S3
    rtc_gpio_pullup_dis((gpio_num_t)pin);
    rtc_gpio_pulldown_dis((gpio_num_t)pin);
    return low * 3100 / 4095;
#else
    return 142 + low * 806 / 1000;
#endif
  }
#endif
};
