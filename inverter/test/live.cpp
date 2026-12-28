// The whole firmware as a program with a web address, on a pretend inverter in a pretend house, for e2e.js and for trying the app:
//   g++ -std=c++17 -O1 -DSIM_NET -I inverter/test/sim -o /tmp/live inverter/test/live.cpp
//   SIM_PORT=8200 /tmp/live twin 48     (kind of inverter, hours it has already lived through) then open http://localhost:8200
// The phone app finds it too. Lines it understands: "grid off", "grid on", "grid auto", "soc 15", "fault 7", "fault 0", "off", "on", "screen output 2", "orders",
// "noclock" (the box forgets the time)
#include "Arduino.h"
#include "HTTPClient.h"
#include "Update.h"
#include "WiFi.h"
#include "inverters.h"
static void startAp(); static void joinHome();
#include "../EcoInverter/EcoInverter.ino"

uint64_t simMs = 1;
int64_t simClock = -1;
SimWifi WiFi;
SimUpdate Update;
std::function<SimReply(const std::string&, const std::string&, const std::string&)> simServer;

struct House {  // sun, cooking, load shedding, and a 9.6 kWh battery
  float e = 6000;
  int grid = -1;  // -1: by the clock
  uint32_t was = 0;
  static float bump(float h, float c, float w, float p) { return p * expf(-powf((h - c) / w, 2)); }
  void live(Pretend& i) {
    time_t t = time(nullptr);
    struct tm x;
    localtime_r(&t, &x);
    float h = x.tm_hour + x.tm_min / 60.0f, dt = was ? fminf(30, (millis() - was) / 1000.0f) : 0;
    was = millis();
    int order = 2, charge = 1;
    if (auto a = dynamic_cast<Axpert*>(&i)) order = a->output, charge = a->charger;
    if (auto a = dynamic_cast<Infini*>(&i)) order = a->output + 1, charge = a->charger + 1;
    Power& p = i.p;
    bool there = grid >= 0 ? grid : !((h >= 9 && h < 10.5) || (h >= 15 && h < 16.5) || (h >= 21 && h < 22));
    float sun = h > 6.6 && h < 17.6 ? 5200 * powf(sinf((h - 6.6f) / 11 * (float)M_PI), 1.25f) * (0.8f + 0.2f * sinf(t / 1700.0f)) : 0;
    float load = 320 + bump(h, 8, 1.1f, 800) + bump(h, 13.5f, 2, 1200) + bump(h, 20, 2.2f, 1300) + 150 * sinf(t / 700.0f), batt = 0;
    bool line = there && (order == 0 || (order == 1 && sun < load) || (order == 2 && e < 3000));
    if (line) {
      batt = order == 0 ? sun : fmaxf(0, sun - load);
      if (charge == 2 || (charge == 1 && sun < 100)) batt += 800;
    } else batt = sun - load;
    batt = fminf(3800, batt);
    if (e > 9300 && batt > 0) batt *= fmaxf(0, (9600 - e) / 300);
    float solar = line && order == 0 ? fminf(sun, batt) : fminf(sun, fmaxf(0, load + batt));
    e = fmaxf(500, fminf(9600, e + batt * dt / 3600));
    if (p.mode != 'F') p.mode = line ? 'L' : 'B';
    p.gridV = there ? 224 + 4 * sinf(t / 90.0f) : 0; p.gridHz = there ? 50 : 0;
    p.loadW = load; p.loadVA = load * 1.08f;
    p.soc = e / 96; p.battV = 49 + p.soc * 0.062f;
    p.chargeA = batt > 0 ? roundf(batt / p.battV) : 0; p.dischargeA = batt < 0 ? roundf(-batt / p.battV) : 0;
    p.pvW[0] = solar * 0.55f; p.pvW[1] = solar * 0.45f; p.pvV[0] = sun > 0 ? 342 : 0; p.pvV[1] = sun > 0 ? 318 : 0;
    p.temp = 38 + load / 200;
    p.warn[5] = there ? '0' : '1';
  }
} house;

static Pretend* made = nullptr;
static void obey(const std::string& line) {
  auto f = pi::split(line, ' ');
  if (f.empty()) return;
  auto arg = [&f](size_t i) { return i < f.size() ? f[i] : std::string(); };
  if (f[0] == "grid") house.grid = arg(1) == "auto" ? -1 : arg(1) == "on";
  else if (f[0] == "soc") house.e = atof(arg(1).c_str()) * 96;
  else if (f[0] == "fault") { int n = atoi(arg(1).c_str()); made->p.mode = n ? 'F' : 'B'; made->p.warn = std::string(36, '0'); if (n) { made->p.warn[1] = '1'; made->p.warn[32] = '0' + n / 10; made->p.warn[33] = '0' + n % 10; } }
  else if (f[0] == "off") inverter = nullptr;
  else if (f[0] == "on") inverter = made;
  else if (f[0] == "noclock") simClock = -1;
  else if (f[0] == "screen") { if (auto a = dynamic_cast<Axpert*>(made)) if (arg(1) == "output") a->output = atoi(arg(2).c_str()); }
  else if (f[0] == "orders") { for (auto& o : made->orders) printf("%s ", o.c_str()); printf("\n"); }
  printf("ok %s\n", line.c_str());
  fflush(stdout);
}
static void readOrders() {
  static std::string in;
  while (simReadable(0, 0)) {
    char c;
    if (read(0, &c, 1) != 1) exit(0);
    if (c != '\n') { in += c; continue; }
    obey(in);
    in.clear();
  }
}

int main(int n, char** arg) {
  std::string kind = n > 1 ? arg[1] : "twin";
  int hours = n > 2 ? atoi(arg[2]) : 0;
  if (kind == "infini") { auto i = new Infini; i->twin = true; made = i; }
  else if (kind == "modbus") made = new Registers;
  else if (kind == "old") made = new Axpert(Axpert::Old);
  else { auto a = new Axpert(Axpert::Twin); a->output = 2; a->charger = 1; a->maxTotal = 80; made = a; }
  inverter = made;
  simSender = 33;  // the other way round than in the guide
  setenv("TZ", "PKT-5", 1);
  tzset();
  struct timeval real;
  gettimeofday(&real, nullptr);
  simClock = real.tv_sec - hours * 3600;
  simStore.load();
  setup();
  web.on("/sim", HTTP_GET, [] { obey(web.arg("line").c_str()); web.send(200, "text/plain", std::to_string(web.asked).c_str()); });  // the same lines over the web, for the phone's tests. Answers how often the box has been asked
  for (uint64_t end = simMs + hours * 3600000ULL; simMs < end;) { house.live(*made); engine.step(); }
  gettimeofday(&real, nullptr);
  simClock = real.tv_sec - millis() / 1000;
  simPaced = true;
  simMeanwhile = [] { loop(); readOrders(); };
  printf("ready\n");
  fflush(stdout);
  for (uint32_t net = 0;;) {
    house.live(*made);
    engine.step();
    if (millis() - net > 500) { cloud.step(); net = millis(); }
  }
}
