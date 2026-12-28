// The firmware with its real tasks at the same time, for the race detector (see race.sh):
//   g++ -std=c++17 -g -O1 -fsanitize=thread -DSIM_THREADS -DSIM_NET -I inverter/test/sim -o /tmp/tasks inverter/test/tasks.cpp -lpthread
#include "Arduino.h"
#include "HTTPClient.h"
#include "Update.h"
#include "WiFi.h"
#include "inverters.h"
static void startAp(); static void joinHome();
#include "../EcoInverter/EcoInverter.ino"
uint64_t simMs = 0, startMs = realMs();
int64_t simClock = -1;
SimWifi WiFi;
SimUpdate Update;
std::function<SimReply(const std::string&, const std::string&, const std::string&)> simServer;
int main(int, char** arg) {
  inverter = new Axpert(Axpert::Twin);
  setenv("TZ", "PKT-5", 1);
  tzset();
  simClock = 1798400000;
  setup();
  for (uint32_t end = millis() + atoi(arg[1]) * 1000; millis() < end;) loop();
  _exit(0);
}
