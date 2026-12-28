// Just enough of the ESP32 Arduino core to run the whole firmware on a computer.
// Time is pretended and jumps forward, or runs at its real speed once simPaced is set. SIM_THREADS: real time and real tasks.
// SIM_NET: the web server and the internet link use real sockets.
#pragma once
#define CONFIG_IDF_TARGET "esp32"
#include <ctype.h>
#include <math.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>
#include <time.h>
#include <algorithm>
#include <chrono>
#include <ctime>
#include <deque>
#include <functional>
#include <map>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#define PROGMEM
#define PGM_P const char*
#define HIGH 1
#define LOW 0
#define INPUT 1
#define INPUT_PULLUP 5
#define INPUT_PULLDOWN 9
#define SERIAL_8N1 0
#define constrain(x, a, b) ((x) < (a) ? (a) : (x) > (b) ? (b) : (x))

struct String {
  std::string s;
  String(const char* c = "") : s(c ? c : "") {}
  String(const std::string& c) : s(c) {}
  size_t length() const { return s.size(); }
  const char* c_str() const { return s.c_str(); }
  long toInt() const { return atol(s.c_str()); }
  bool startsWith(const char* p) const { return s.rfind(p, 0) == 0; }
  const char* begin() const { return s.data(); }
  const char* end() const { return s.data() + s.size(); }
  bool operator==(const String& o) const { return s == o.s; }
  bool operator==(const char* o) const { return s == o; }
};
inline String operator+(const String& a, const String& b) { return a.s + b.s; }
inline String operator+(const String& a, const char* b) { return a.s + b; }

// ---------- time ----------
extern uint64_t simMs;          // pretended milliseconds since the start
extern int64_t simClock;        // what the clock was set to at simMs 0, below 0: not set
#ifdef SIM_THREADS
inline uint64_t realMs() { return std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now().time_since_epoch()).count(); }
extern uint64_t startMs;
inline uint32_t millis() { return (uint32_t)(realMs() - startMs); }
inline int64_t simSeconds() { return (realMs() - startMs) / 1000; }
inline void delay(uint32_t ms) { std::this_thread::sleep_for(std::chrono::milliseconds(ms)); }
#else
inline uint32_t millis() { return (uint32_t)simMs; }
inline int64_t simSeconds() { return simMs / 1000; }  // goes on when millis() starts again at 0
extern bool simPaced;
extern int simHeld;                      // locks held at the moment
extern std::function<void()> simMeanwhile;  // what the other tasks do while this one waits
inline void delay(uint32_t ms) {
  static bool inside = false;
  if (!simPaced) { simMs += ms; return; }
  for (uint32_t i = 0; i < ms; i += 5) {
    if (simMeanwhile && !inside && !simHeld) { inside = true; simMeanwhile(); inside = false; }
    std::this_thread::sleep_for(std::chrono::milliseconds(5));
    simMs += 5;
  }
}
#endif
inline time_t simTime(time_t* out) {
  time_t t = simClock < 0 ? simSeconds() : simClock + simSeconds();
  if (out) *out = t;
  return t;
}
inline int simSetTime(const struct timeval* tv, void*) { simClock = tv->tv_sec - simSeconds(); return 0; }
#define time(x) simTime(x)
#define settimeofday(a, b) simSetTime(a, b)
inline void configTzTime(const char* z, const char*, const char*) { setenv("TZ", z, 1); tzset(); }

// ---------- FreeRTOS ----------
#define pdMS_TO_TICKS(x) (x)
#define portMAX_DELAY 0
struct SimMutex { std::mutex m; bool held = false; };
typedef SimMutex* SemaphoreHandle_t;
inline SemaphoreHandle_t xSemaphoreCreateMutex() { return new SimMutex; }
#ifdef SIM_THREADS
inline void xSemaphoreTake(SemaphoreHandle_t m, int) { m->m.lock(); }
inline void xSemaphoreGive(SemaphoreHandle_t m) { m->m.unlock(); }
inline void xTaskCreatePinnedToCore(void (*f)(void*), const char*, int, void* a, int, void*, int) { std::thread(f, a).detach(); }
#else
inline void xSemaphoreTake(SemaphoreHandle_t m, int) {
  if (m->held) { printf("DEADLOCK\n"); exit(2); }
  m->held = true;
  simHeld++;
}
inline void xSemaphoreGive(SemaphoreHandle_t m) { m->held = false; simHeld--; }
inline void xTaskCreatePinnedToCore(void (*)(void*), const char*, int, void*, int, void*, int) {}
#endif
inline void vTaskDelay(uint32_t ms) { delay(ms); }

// ---------- pins and serial ports ----------
int digitalRead(int pin);
int analogRead(int pin);
void pinMode(int pin, int mode);
struct SimLog {
  void begin(int) {}
  void printf(const char* f, ...) { va_list a; va_start(a, f); vfprintf(stderr, f, a); va_end(a); }
  void println(const char* s) { fprintf(stderr, "%s\n", s); }
};
extern SimLog Serial;
struct SimUart {
  int rx = -1, tx = -1;
  uint32_t rate = 0;
  bool turned = false;
  std::deque<char> in;
  void setRxBufferSize(int) {}
  void begin(uint32_t b, int, int r, int t, bool invert = false) { rate = b; rx = r; tx = t; turned = invert; }
  void end() { rx = tx = -1; in.clear(); }
  void updateBaudRate(uint32_t b) { rate = b; }
  int available() { return (int)in.size(); }
  int read() { char c = in.front(); in.pop_front(); return (unsigned char)c; }
  void write(const uint8_t* d, size_t n);  // in inverters.h: the pretend inverter answers at once
  void flush() {}
};
extern SimUart Serial2;

struct SimEsp {
  bool restarted = false;
  uint64_t getEfuseMac() { return 0xC3B2A1000000ULL; }
  uint32_t getFreeHeap() { return 180000; }
  void restart() {
    restarted = true;
#ifdef SIM_NET
    exit(0);
#endif
  }
};
extern SimEsp ESP;
