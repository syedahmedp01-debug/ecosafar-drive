// A pretend lead-acid battery with acid in it, after Copetti, Lorenzo and Chenlo, "A general battery model for PV system simulation" (1993).
#pragma once
#include <math.h>
struct LeadAcid {
  float c10 = 170;    // Ah it can give in ten hours. A new one with 200 Ah printed on it has 170, a worn one less
  float out = 0;      // Ah taken out since it was full
  float gain = 0.9f;  // of what is charged comes out again
  float bulk = 56.4f, flt = 54;
  bool floating = false;
  float held = 0;     // seconds at the bulk voltage: the inverter stays there for ten minutes at least
  float slow = 0;     // the current of the last hour: a battery that is emptied fast has less in it
  float room(float a) const { return 1.67f * c10 / (1 + 0.67f * powf(fmaxf(a, 0.5f) / (c10 / 10), 0.9f)); }
  float state() const { return fmaxf(0.02f, 1 - out / room(slow)); }
  float volt(float a) const {  // a above 0: charging
    const float s = state();
    if (a <= 0) return 24 * (2.085f - 0.12f * (1 - s) + a / c10 * (4 / (1 + powf(-a, 1.3f)) + 0.27f / powf(s, 1.5f) + 0.02f));
    return 24 * (2 + 0.16f * s + a / c10 * (6 / (1 + powf(a, 0.86f)) + 0.48f / powf(fmaxf(0.004f, 1 - s), 1.2f) + 0.036f));
  }
  // want: the watt that are left for it, below 0: that it has to give. Returns the current that flows, v is its voltage then.
  float step(float want, float seconds, float& v) {
    float a = want / 50;
    if (want > 0) {  // the charger holds the voltage, so the current falls towards the end
      const float top = floating ? flt : bulk;
      if (volt(a) > top) { float low = 0, high = a; for (int i = 0; i < 20; i++) { float m = (low + high) / 2; (volt(m) > top ? high : low) = m; } a = low; }
      v = fminf(top, volt(a));
      if (!floating && v >= top - 0.05f) held += seconds;
      if (held > 600 && a < 0.02f * c10) floating = true;
    } else {
      for (int i = 0; i < 3; i++) a = want / volt(a);
      v = volt(a);
      if (out > 0.05f * c10) floating = false, held = 0;
    }
    slow += (fmaxf(0, -a) - slow) * fminf(1, seconds / 3600);
    out = fmaxf(0, out - a * (a > 0 ? gain : 1) * seconds / 3600);
    return a;
  }
};
