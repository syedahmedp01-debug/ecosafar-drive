// A program that came over Wi-Fi is on trial at first. If it gets stuck or starts again within its first three minutes, the board goes
// back to the program from before by itself, and nobody has to fetch the box and a cable.
#pragma once
#include <Arduino.h>
#include <esp_ota_ops.h>

extern "C" bool verifyRollbackLater() { return true; }  // without this Arduino keeps every program at once

class Trial {
 public:
  void begin() {
    esp_ota_img_states_t state;
    on = esp_ota_get_state_partition(esp_ota_get_running_partition(), &state) == ESP_OK && state == ESP_OTA_IMG_PENDING_VERIFY;
    since = millis();
  }
  bool running() const { return on; }
  // It has run long enough, or somebody uses it: a new Wi-Fi, another update. From now on it stays.
  void passed() {
    if (on) esp_ota_mark_app_valid_cancel_rollback();
    on = false;
  }
  void step() { if (on && millis() - since > 180000) passed(); }

 private:
  bool on = false;
  uint32_t since = 0;
};
