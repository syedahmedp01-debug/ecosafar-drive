// A program that came over Wi-Fi is on trial at first. If it crashes or gets stuck in its first minutes, the board goes back to the
// program from before by itself, and nobody has to fetch the box and a cable.
#pragma once
#include <Arduino.h>
#include <esp_ota_ops.h>
#include <esp_timer.h>

#ifndef TRIAL_SECONDS
#define TRIAL_SECONDS 180
#endif

extern "C" bool verifyRollbackLater() { return true; }  // without this Arduino keeps every program at once

class Trial {
 public:
  void begin() {
    esp_ota_img_states_t state;
    on = esp_ota_get_state_partition(esp_ota_get_running_partition(), &state) == ESP_OK && state == ESP_OTA_IMG_PENDING_VERIFY;
    since = millis();
    if (!on) return;
    esp_timer_create_args_t late = {};
    late.callback = [](void* trial) { if (((Trial*)trial)->on) abort(); };  // step() was not called: stuck. The next start is the old program
    late.arg = this;
    late.name = "trial";
    esp_timer_handle_t timer;
    if (esp_timer_create(&late, &timer) == ESP_OK) esp_timer_start_once(timer, TRIAL_SECONDS * 2000000ULL);
  }
  bool running() const { return on; }
  // It has run long enough, or somebody uses it: a new Wi-Fi, another update. From now on it stays.
  void passed() {
    if (on) esp_ota_mark_app_valid_cancel_rollback();
    on = false;
  }
  void step() { if (on && millis() - since > TRIAL_SECONDS * 1000) passed(); }

 private:
  volatile bool on = false;
  uint32_t since = 0;
};
