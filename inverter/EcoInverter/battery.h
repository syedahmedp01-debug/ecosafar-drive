// Counts what goes into and out of the battery, minute by minute, and writes down every use of it: how much it gave, and how far its
// voltage fell under which load. From these lines the app works out how healthy it is. The percent that the inverter shows for a
// lead-acid battery is only its voltage in other words, and jumps with every load.
#pragma once
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <string>

class Battery {
 public:
  struct State {                 // kept over a restart, together with the energy of the day
    uint32_t at, fullAt;         // the end of the last minute that was counted; when it was full the last time, 0: not seen yet
    float missing, in, out;      // Ah since then: what is missing now, what went in and out
    float gain, ohm;             // how much of a charge comes out again; the resistance inside, 0: not known yet
    float bulkV, floatV, ah;     // from the settings and from the owner, 0: not known
    float topS;                  // seconds at the charging voltage with hardly any current left
    uint8_t top, full, unsure;   // was at the charging voltage; is full; the box was off in between and may have missed something
    uint8_t socFrom, socTo, spare[3];
    // the use that is going on
    uint32_t from, lowAt;        // 0: none
    float q, low, wh, lowWh;     // Ah and Wh since its start, below 0: taken out. low: at the lowest point
    float v, a, endV, endA, lowV, firstAh, firstV, firstA;  // v and a: the average of the last minutes
    float wasV, wasA;            // the minute before
    uint32_t toldAt;             // when "full" was written down the last time
  } s;

  Battery() { clear(); }
  void clear() { memset((void*)&s, 0, sizeof s); s.gain = 0.88f; }

  // The minute that ended at t: sec seconds with the average voltage v and watt w (above 0: charging).
  // say(code, text) gets what is worth a line in the diary.
  template <class F> void add(uint32_t t, float sec, float v, float w, uint8_t soc, F say) {
    if (!(v > 5) || !(sec > 0)) return;
    const float a = w / v, ah = a * sec / 3600;
    if (s.at && t > s.at + sec + 900) missed(say);
    // a load that comes or goes shows the resistance
    if (s.at && t < s.at + sec + 90 && a < -1 && s.wasA < -1 && fabsf(a - s.wasA) > 8) {
      const float r = (v - s.wasV) / (a - s.wasA);
      if (r > 0.002f && r < 0.5f) s.ohm = s.ohm > 0 ? s.ohm + 0.15f * (r - s.ohm) : r;
    }
    s.wasV = v; s.wasA = a; s.at = t;
    if (ah < 0) { s.out -= ah; s.missing -= ah; }
    else { s.in += ah; s.missing = fmaxf(0, s.missing - ah * s.gain); }
    use(t, sec, v, a, ah, w * sec / 3600, soc, say);
    charge(t, sec, v, a, say);
  }

  bool sure() const { return s.fullAt && !s.unsure; }  // what is missing has been counted since it was full

 private:
  // As long as nothing has come back that counts, it is one use. It ends at its lowest point.
  template <class F> void use(uint32_t t, float sec, float v, float a, float ah, float wh, uint8_t soc, F say) {
    if (!s.from) {
      if (!(ah < 0)) return;
      s.from = t - (uint32_t)sec;
      s.lowAt = t;
      s.q = s.low = s.wh = s.lowWh = s.firstAh = 0;
      s.v = v; s.a = a; s.lowV = v;
      s.socFrom = soc;
    }
    s.q += ah;
    s.wh += wh;
    const float k = fminf(1, sec / 180);
    s.v += k * (v - s.v);
    s.a += k * (a - s.a);
    if (v < s.lowV) s.lowV = v;
    if (s.q < s.low) {
      s.low = s.q; s.lowWh = s.wh; s.lowAt = t; s.endV = s.v; s.endA = s.a; s.socTo = soc;
    }
    if (!(s.firstAh > 0) && -s.q >= fmaxf(4, 0.05f * s.ah)) { s.firstAh = -s.q; s.firstV = s.v; s.firstA = s.a; }
    if (s.q - s.low > fmaxf(2, -0.1f * s.low) || t > s.lowAt + 7200) finish("", say);
  }

  template <class F> void finish(const char* why, F say) {
    if (s.from && -s.low >= fmaxf(4, 0.03f * s.ah)) {
      char b[180];
      // start, minutes, Ah, Wh | at the end V and A, lowest V | at the beginning Ah, V and A | milliohm, Ah missing at the end since it was full (-1: not known) | percent, why
      snprintf(b, sizeof b, "%lu %lu %.1f %.0f %.2f %.1f %.2f %.1f %.2f %.1f %.0f %.1f %d %d%s%s", (unsigned long)s.from, (unsigned long)(s.lowAt - s.from + 30) / 60, -s.low, -s.lowWh, s.endV, -s.endA, s.lowV,
               s.firstAh, s.firstV, -s.firstA, s.ohm * 1000, sure() ? s.missing + (s.q - s.low) * s.gain : -1.0f, s.socFrom, s.socTo, *why ? " " : "", why);
      say("use", b);
    }
    s.from = 0;
  }

  // Full: at the charging voltage it takes hardly anything any more, or the inverter has gone over to the float voltage.
  template <class F> void charge(uint32_t t, float sec, float v, float a, F say) {
    const float little = fmaxf(2.5f, s.ah > 0 ? 0.03f * s.ah : 5);  // the usual measure of battery monitors
    if (a < -0.5f) { s.top = 0; s.topS = 0; }
    else if (s.bulkV > 5 && v >= s.bulkV - 0.4f) { s.top = 1; s.topS = a <= little ? s.topS + sec : 0; }
    else if (s.floatV > 5 && v > s.floatV - 0.3f && a <= little) s.topS += s.top ? sec : sec / 4;
    if (s.full && s.missing > fmaxf(4, 0.03f * s.ah)) s.full = 0;
    // a quarter of an hour of that, or two hours when the counting says that much is still missing
    if (s.topS < (sure() && s.missing > (s.ah > 50 ? 0.1f * s.ah : 10) ? 7200 : 900)) return;
    if (!s.full) {
      const bool much = s.out >= fmaxf(5, 0.05f * s.ah);
      const float came = s.in > 0 ? s.out / s.in : 0;
      if (sure() && much && came > 0.65f && came < 1.05f) s.gain += 0.3f * (fminf(1, came) - s.gain);
      if (much || t > s.toldAt + 72000) {
        char b[48];
        snprintf(b, sizeof b, sure() ? "%.1f %.1f" : "", s.in, s.out);
        say("full", b);
        s.toldAt = t;
      }
      s.full = 1;
    }
    s.fullAt = t;
    s.missing = s.in = s.out = 0;
    s.unsure = 0;
  }

  // The box had no power. When the battery was empty, the inverter was off too, and nothing was missed.
  template <class F> void missed(F say) {
    const bool empty = s.from && s.lowAt + 180 >= s.at && s.wasA < 0 && (s.lowV < s.floatV - 6.5f || !(s.floatV > 5));
    finish(empty ? "low" : "", say);
    if (!empty) s.unsure = 1;
    s.top = 0;
    s.topS = 0;
  }
};
