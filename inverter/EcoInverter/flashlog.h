// The box's long memory, in the flash that its program leaves free: one reading a minute, and a diary of everything that happened.
// It outlives a power cut at any moment: every record has a number and a check sum, and one that was cut off is skipped.
// Behind the first 4 MB a board with 16 MB has room for 9 months, one with 8 MB for 3. With 4 MB there is a spare piece for 12 days,
// with one reading every five minutes.
#pragma once
#include <Arduino.h>
#include <Preferences.h>
#include <esp_flash.h>
#include <esp_partition.h>
#include <vector>
#include "wires.h"

struct Record {
  uint32_t seq;      // its number; the place in the ring follows from it
  uint32_t t;        // unix time, or with up = 1 the seconds since the box started
  uint8_t kind, up;  // kind: m a reading, a still alive, e an event, c the rest of its text
  uint8_t data[20];
  uint16_t sum;
};
static_assert(sizeof(Record) == 32, "whole records must fit into the sectors of the flash");

static inline uint32_t less(uint32_t a, uint32_t b) { return a < b ? a : b; }

// Records in a circle. The oldest sector is erased when the newest one is full, so the wear is spread evenly.
class Ring {
 public:
  static const uint32_t SECTOR = 4096, EACH = SECTOR / sizeof(Record);

  void begin(const esp_partition_t* p, uint32_t from, uint32_t sectors) {
    part = p;
    base = from * SECTOR;
    count = sectors * EACH;
    head = 0;
    bool any = false;
    uint32_t newest = 0;
    Record r;
    for (uint32_t place = 0; place < count; place += EACH)
      if (load(place, &r, 1) && good(r, place) && (!any || r.seq > newest)) { any = true; newest = r.seq; }
    if (!any) return;
    // behind the last place that is used in that sector, also when the power went while it was written
    std::vector<Record> all(EACH);
    if (!load(newest % count, all.data(), EACH)) return;
    uint32_t used = EACH;
    while (used > 1 && blank(all[used - 1])) used--;
    head = newest + used;
  }

  uint32_t next() const { return head; }  // the number the next record will get
  uint32_t first() const { uint32_t end = (head + EACH - 1) / EACH * EACH; return end > count ? end - count : 0; }
  uint32_t places() const { return count; }

  bool write(Record r) {
    uint32_t place = head % count;
    if (place % EACH == 0 && esp_partition_erase_range(part, base + place * sizeof r, SECTOR) != ESP_OK) return false;
    r.seq = head;
    r.sum = sumOf(r);
    head++;  // also when it fails: the place is used up
    return esp_partition_write(part, base + place * sizeof r, &r, sizeof r) == ESP_OK;
  }

  // Records from number seq on. What is gone or damaged comes back with kind 0.
  void read(uint32_t seq, Record* to, uint32_t n) const {
    while (n) {
      uint32_t place = seq % count, some = less(n, count - place);
      bool ok = load(place, to, some);
      for (uint32_t i = 0; i < some; i++) if (!ok || to[i].seq != seq + i || !good(to[i], place + i)) to[i].kind = 0;
      seq += some;
      to += some;
      n -= some;
    }
  }

 private:
  const esp_partition_t* part = nullptr;
  uint32_t base = 0, count = EACH, head = 0;

  bool load(uint32_t place, Record* to, uint32_t n) const { return esp_partition_read(part, base + place * sizeof(Record), to, n * sizeof(Record)) == ESP_OK; }
  bool good(const Record& r, uint32_t place) const { return r.seq % count == place && r.sum == sumOf(r) && r.kind; }
  static bool blank(const Record& r) {
    for (size_t i = 0; i < sizeof r; i++) if (((const uint8_t*)&r)[i] != 0xFF) return false;
    return true;
  }
  static uint16_t sumOf(const Record& r) {
    uint32_t w[8], h = 0xEC05AFA4;
    memcpy(w, &r, sizeof w);
    w[7] &= 0xFFFF;  // the other half is the sum itself
    for (uint32_t x : w) { h = (h ^ x) * 0x9E3779B1u; h ^= h >> 15; }
    return (uint16_t)h;
  }
};

class FlashLog {
 public:
  Ring minutes, diary;
  uint32_t every = 60;  // seconds between two readings

  void begin() {
    lock = xSemaphoreCreateMutex();
    const uint32_t program = 4 << 20;
    uint32_t real = 0;
    // The program is made for 4 MB, which every board has. More is found by asking the chip itself.
    if (esp_flash_get_physical_size(esp_flash_default_chip, &real) == ESP_OK && real >= 2 * program) {
      real = less(real, 4 * program);  // what is beyond 16 MB needs longer addresses
      esp_flash_default_chip->size = real;
      if (esp_partition_register_external(esp_flash_default_chip, program, real - program, "log", ESP_PARTITION_TYPE_DATA, (esp_partition_subtype_t)0x99, &part) != ESP_OK) part = nullptr;
    }
    if (!part) part = esp_partition_find_first(ESP_PARTITION_TYPE_DATA, ESP_PARTITION_SUBTYPE_DATA_SPIFFS, nullptr);
    if (part && part->size < 16 * Ring::SECTOR) part = nullptr;
    if (!part) return;
    uint32_t sectors = part->size / Ring::SECTOR, few = sectors >= 512 ? 64 : 4;
    every = part->size >= 1 << 20 ? 60 : 300;
    diary.begin(part, 0, few);
    minutes.begin(part, few, sectors - few);
    store.begin("log");
    starts.resize(less(store.getBytesLength("starts") / sizeof(Start), MOST));
    if (!starts.empty()) store.getBytes("starts", starts.data(), starts.size() * sizeof(Start));
  }

  bool works() const { return part; }
  uint32_t roomDays() const { return works() ? (uint64_t)minutes.places() * every / 86400 : 0; }

  // Only the serial task writes.
  bool write(Ring& ring, const Record& r) { Hold h(lock); return ring.write(r); }

  // ---------- readings made before the box knew the time ----------
  // They carry the seconds since the start. What has to be added to them is kept here, and corrected as soon as it is known better.

  void unsure(uint32_t offset) {
    Hold h(lock);
    if (starts.size() >= MOST) starts.erase(starts.begin());
    starts.push_back({minutes.next(), diary.next(), offset});
    save();
  }
  void correct(uint32_t offset) {
    Hold h(lock);
    if (starts.empty() || starts.back().offset == offset) return;
    starts.back().offset = offset;
    save();
  }

  // ---------- reading, from any task ----------

  // The time of the oldest reading, 0 when there is none.
  uint32_t oldest() {
    uint32_t t = 0;
    if (works()) each(0, UINT32_MAX, [&t](const Record&, uint32_t at) { t = at; return false; });
    return t;
  }

  // The last sign of life before this start, and the last reading. Their time is 0 when it is not known.
  void last(Record& life, uint32_t& lifeAt, Record& reading, uint32_t& readingAt) {
    life.kind = reading.kind = 0;
    lifeAt = readingAt = 0;
    if (!works()) return;
    Hold h(lock);
    for (uint32_t at = minutes.next(), end = minutes.first(), n = 0; at > end && n < 600 && !reading.kind; n++) {
      Record r;
      minutes.read(--at, &r, 1);
      if (!r.kind) continue;
      if (!life.kind) { life = r; lifeAt = timeOf(r, false); }
      if (r.kind == 'm') { reading = r; readingAt = timeOf(r, false); }
    }
  }

  // The readings from one time up to another in the order they were made: f(record, time) returns false to stop.
  template <class F> void each(uint32_t from, uint32_t to, F f) {
    if (!works()) return;
    std::vector<Record> r(CHUNK);
    uint32_t times[CHUNK], end = 0;
    for (uint32_t at = placeOf(from, end); at < end;) {
      uint32_t n = less(CHUNK, end - at);
      {
        Hold h(lock);
        minutes.read(at, r.data(), n);
        for (uint32_t i = 0; i < n; i++) times[i] = r[i].kind == 'm' ? timeOf(r[i], false) : 0;
      }
      for (uint32_t i = 0; i < n; i++) {
        if (!times[i] || times[i] < from) continue;
        if (times[i] >= to || !f(r[i], times[i])) return;
      }
      at += n;
    }
  }

  // The events from number `from` on: f(number, time, text) returns false to stop.
  template <class F> void notes(uint32_t from, F f) {
    if (!works()) return;
    std::vector<Record> r(CHUNK);
    uint32_t times[CHUNK], number = 0, t = 0, at, end;
    std::string text;
    size_t size = 0;  // of the text being put together
    {
      Hold h(lock);
      at = std::max(from, diary.first());
      end = diary.next();
    }
    while (at < end) {
      uint32_t n = less(CHUNK, end - at);
      {
        Hold h(lock);
        diary.read(at, r.data(), n);
        for (uint32_t i = 0; i < n; i++) times[i] = timeOf(r[i], true);
      }
      for (uint32_t i = 0; i < n; i++) {
        const char* d = (const char*)r[i].data;
        if (r[i].kind == 'e') {
          size = r[i].data[0];
          text.assign(d + 1, less(size, sizeof r[i].data - 1));
          number = r[i].seq;
          t = times[i];
        } else if (r[i].kind == 'c' && size) {
          text.append(d, less(size - text.size(), sizeof r[i].data));
        } else {
          size = 0;  // a text without its end is left out
        }
        if (!size || text.size() < size) continue;
        size = 0;
        if (!f(number, t, text)) return;
      }
      at += n;
    }
  }

  // The records of one event.
  static std::vector<Record> inRecords(const std::string& text, uint32_t t) {
    std::vector<Record> v;
    const std::string all = (char)less(text.size(), 200) + text.substr(0, 200);
    for (size_t i = 0; i < all.size(); i += sizeof(Record::data)) {
      Record r = {0, t, (uint8_t)(i ? 'c' : 'e'), 1, {0}, 0};
      memcpy(r.data, all.data() + i, less(all.size() - i, sizeof r.data));
      v.push_back(r);
    }
    return v;
  }

 private:
  struct Start { uint32_t minute, diary, offset; };  // from which records on, and the unix time of that start (0: not known)
  static const uint32_t MOST = 40, CHUNK = 64;
  SemaphoreHandle_t lock = nullptr;
  const esp_partition_t* part = nullptr;
  Preferences store;
  std::vector<Start> starts;

  void save() { store.putBytes("starts", starts.data(), starts.size() * sizeof(Start)); }

  uint32_t timeOf(const Record& r, bool ofDiary) const {
    if (!r.up) return r.t;
    uint32_t offset = 0;
    for (auto& s : starts) {
      if ((ofDiary ? s.diary : s.minute) > r.seq) break;
      offset = s.offset;
    }
    return offset ? offset + r.t : 0;
  }

  // The sector with the first reading of that time or later. Looks back from the newest: old ones are seldom asked for.
  uint32_t placeOf(uint32_t t, uint32_t& end) {
    uint32_t at, first;
    {
      Hold h(lock);
      first = minutes.first();
      end = minutes.next();
    }
    if (!t) return first;
    for (at = end / Ring::EACH * Ring::EACH; at > first; at -= Ring::EACH) {
      Record r;
      Hold h(lock);
      minutes.read(at, &r, 1);
      uint32_t x = r.kind ? timeOf(r, false) : 0;
      if (x && x <= t) break;
    }
    return std::max(at, first);
  }
};
