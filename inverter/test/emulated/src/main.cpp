#include <Arduino.h>
#include <Preferences.h>  // so PlatformIO finds the library
#include "../../../EcoInverter/engine.h"
#include "../../../EcoInverter/trial.h"

static Engine engine;
static Trial trial;
static TaskHandle_t task;
static void serialTask(void*) { for (;;) engine.step(); }

void setup() {
  Serial.begin(115200);
  trial.begin();
  Serial.printf("RUNS %s%s\n", esp_ota_get_running_partition()->label, trial.running() ? " on trial" : "");
  setenv("TZ", "PKT-5", 1);
  tzset();
  engine.begin();
  xTaskCreatePinnedToCore(serialTask, "inverter", 8192, nullptr, 2, &task, 0);
}

void loop() {  // lines from the test: "set output 2", "state", "settings", "crash", "hang"
  static std::string line;
  while (Serial.available()) {
    char c = Serial.read();
    if (c != '\n') { line += c; continue; }
    auto f = pi::split(line, ' ');
    line.clear();
    if (f[0] == "set") {
      Outcome o = engine.change(f[1], pi::num(f[2]), "app");
      Serial.printf("ANSWER %s %s\n", o.code, o.ref.c_str());
    } else if (f[0] == "crash") {
      abort();
    } else if (f[0] == "hang") {
      for (;;) delay(100);
    } else {
      Json j;
      if (f[0] == "settings") engine.writeSettings(j);
      else { j.open('{'); engine.writeState(j); j.close('}'); }
      Serial.printf("%s %s\n", f[0].c_str(), j.s.c_str());
      Serial.printf("MEMORY free %u lowest %u stack left: serial %u, main %u\n", (unsigned)ESP.getFreeHeap(), (unsigned)ESP.getMinFreeHeap(),
                    (unsigned)uxTaskGetStackHighWaterMark(task), (unsigned)uxTaskGetStackHighWaterMark(nullptr));
    }
  }
  if (trial.running()) {
    trial.step();
    if (!trial.running()) Serial.println("KEPT");
  }
  delay(20);
}
