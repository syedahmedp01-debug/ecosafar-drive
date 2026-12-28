#pragma once
typedef int gpio_num_t;
#define GPIO_DRIVE_CAP_0 0
inline void gpio_set_drive_capability(gpio_num_t, int) {}
typedef enum { GPIO_PULLUP_ONLY = 5, GPIO_PULLDOWN_ONLY = 9, GPIO_FLOATING = 1 } gpio_pull_mode_t;  // as Arduino's INPUT_...
void gpio_set_pull_mode(gpio_num_t, gpio_pull_mode_t);
