#pragma once
typedef int adc1_channel_t;
int adc1_get_raw(adc1_channel_t channel);
inline int digitalPinToAnalogChannel(int pin) { return pin; }
