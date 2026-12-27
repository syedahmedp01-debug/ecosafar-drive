#pragma once
typedef int gpio_num_t;
#define GPIO_DRIVE_CAP_0 0
#define GPIO_FLOATING 0
inline void gpio_set_drive_capability(gpio_num_t, int) {}
inline void gpio_set_pull_mode(gpio_num_t, int) {}
