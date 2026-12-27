// Just enough of the ESP32 Arduino core to run EcoInverter.ino on a computer against a pretend inverter.
#pragma once
#include <ctype.h>
#include <stdint.h>
#include <string.h>
#include <deque>
#include <functional>
#include <map>
#include <string>
#define PROGMEM
#define HIGH 1
#define LOW 0
#define INPUT_PULLUP 5
#define INPUT_PULLDOWN 9
#define SERIAL_8N1 0
struct String {
  std::string s;
  String(const char* c = "") : s(c) {}
  String(const std::string& c) : s(c) {}
  String(int v) : s(std::to_string(v)) {}
  String(unsigned v) : s(std::to_string(v)) {}
  String(unsigned long v) : s(std::to_string(v)) {}
  String(float v, int d) { char b[32]; snprintf(b, sizeof b, "%.*f", d, v); s = b; }
  size_t length() const { return s.size(); }
  const char* c_str() const { return s.c_str(); }
  int toInt() const { return atoi(s.c_str()); }
  const char* begin() const { return s.data(); }
  const char* end() const { return s.data() + s.size(); }
  String& operator+=(const String& o) { s += o.s; return *this; }
  String& operator+=(const char* o) { s += o; return *this; }
  String& operator+=(char o) { s += o; return *this; }
  String& operator+=(int o) { s += std::to_string(o); return *this; }
  bool operator==(const String& o) const { return s == o.s; }
};
inline String operator+(String a, const String& b) { return a += b; }
inline String operator+(String a, const char* b) { return a += b; }

struct Stop {};  // ends the endless serial task when the pretend time is up
extern uint32_t now, stopAt;
inline uint32_t millis() { return now; }
inline void delay(uint32_t ms) { now += ms; }
inline void vTaskDelay(uint32_t ms) { now += ms; if (now > stopAt) throw Stop(); }
#define pdMS_TO_TICKS(x) (x)
#define portMAX_DELAY 0
struct Mutex { bool held = false; };
typedef Mutex* SemaphoreHandle_t;
inline SemaphoreHandle_t xSemaphoreCreateMutex() { return new Mutex; }
void xSemaphoreTake(SemaphoreHandle_t m, int);
inline void xSemaphoreGive(SemaphoreHandle_t m) { m->held = false; }
inline void xTaskCreatePinnedToCore(void (*)(void*), const char*, int, void*, int, void*, int) {}
inline void pinMode(int, int) {}
int digitalRead(int pin);
struct { void begin(int) {} template <class... A> void printf(const char*, A...) {} void println(const char*) {} } static Serial;
struct Uart {
  int rx = -1, tx = -1; uint32_t baud = 0; std::deque<char> in;
  void setRxBufferSize(int) {}
  void begin(uint32_t b, int, int r, int t) { baud = b; rx = r; tx = t; }
  void end() { rx = tx = -1; in.clear(); }
  void updateBaudRate(uint32_t b) { baud = b; }
  int available() { return (int)in.size(); }
  int read() { char c = in.front(); in.pop_front(); return (unsigned char)c; }
  void write(const uint8_t* d, size_t n);
  void flush() {}
};
extern Uart Serial2;
struct { void restart() {} } static ESP;
