// g++ -std=c++11 -Wall -Wextra -o /tmp/pi30_test inverter/test/pi30_test.cpp && /tmp/pi30_test
// The replies are captures from real PI30 inverters, published in the mpp-solar project.
#include "../EcoInverter/pi30.h"
#include <iostream>
using namespace pi30;
static int bad = 0, n = 0;
#define CHECK(x) do { n++; if (!(x)) { bad++; std::cout << "FAIL line " << __LINE__ << ": " #x "\n"; } } while (0)
static bool near(float a, float b) { return fabsf(a - b) < 0.01f; }

int main() {
  std::string b;
  CHECK(frame("QPI") == "QPI\xBE\xAC\r");
  CHECK(frame("QPIGS") == "QPIGS\xB7\xA9\r");
  CHECK(frame("POP02") == "POP02\xE2\x0B\r");  // the CRC is E20A, LF is raised
  CHECK(unframe("(PI30\x9a\x0b", b) && b == "PI30");
  CHECK(unframe("(ACK\x39\x20", b) && b == "ACK");
  CHECK(unframe("(NAK\x73\x73", b) && b == "NAK");
  CHECK(unframe(std::string("\x00\xff", 2) + "(ACK\x39\x20", b) && b == "ACK");
  CHECK(!unframe("(ACK\x39\x21", b));
  CHECK(!unframe("(", b) && !unframe("", b) && !unframe("garbage", b));

  Live l;
  CHECK(unframe("(227.2 50.0 230.3 50.0 0829 0751 010 447 54.50 020 083 0054 02.7 323.6 00.00 00000 00010110 00 00 00879 010\xf1\x8c", b));
  CHECK(parseLive(b, l));
  CHECK(near(l.gridV, 227.2f) && near(l.loadW, 751) && near(l.battV, 54.5f) && near(l.battPct, 83));
  CHECK(near(l.chargeA, 20) && near(l.dischargeA, 0) && near(l.pv1V, 323.6f) && near(l.pv1W, 879));
  CHECK(!parseLive("227.2 50.0", l));
  CHECK(!parseLive("227.2 50.0 230.3 xx 0829 0751 010 447 54.50 020 083 0054 02.7 323.6 00.00 00000", l));
  CHECK(near(l.loadW, 751));  // a bad reply leaves the old values

  Pv2 p;
  CHECK(unframe("(03.1 327.3 01026 \xc9\x8b", b) && parsePv2(b, p) && near(p.w, 1026));

  Settings s;
  CHECK(unframe("(230.0 21.7 230.0 50.0 21.7 5000 4000 48.0 46.0 42.0 56.4 54.0 0 10 010 1 0 0 6 01 0 0 54.0 0 1\x6F\x7E", b) && parseSettings(b, s));
  CHECK(s.output == 0 && s.charger == 0 && s.maxGridA == 10 && s.maxTotalA == 10 && near(s.ratedW, 4000));
  CHECK(unframe("(230.0 34.7 230.0 50.0 34.7 8000 8000 48.0 48.0 42.0 54.0 52.5 2 010 030 1 2 2 9 01 0 0 50.0 0 1 480 0 070\xd9`", b) && parseSettings(b, s));
  CHECK(s.output == 2 && s.charger == 2 && s.maxGridA == 10 && s.maxTotalA == 30);

  CHECK(unframe("(010 020 030 040 050 060 070 080 090 100 110 120\x0c\xcb", b));
  auto total = parseOptions(b);
  CHECK(unframe("(002 010 020 030 040 050 060 070 080 090 100 110 120\xca#", b));
  auto grid = parseOptions(b);
  CHECK(total.size() == 12 && grid.size() == 13 && grid[0] == 2);

  CHECK(unframe("(00000100000000001000000000000000\x56\xA6", b));
  auto w = parseWarnings(b);
  CHECK(w.size() == 2 && w[0] == "Grid is off" && w[1] == "Overload");

  typedef std::vector<std::string> V;
  CHECK((setCommands("output", 2, total, grid) == V{"POP02"}));
  CHECK((setCommands("charger", 3, total, grid) == V{"PCP03"}));
  CHECK((setCommands("maxTotal", 60, total, grid) == V{"MNCHGC0060", "MCHGC060"}));
  CHECK((setCommands("maxTotal", 120, total, grid) == V{"MNCHGC0120"}));
  CHECK((setCommands("maxGrid", 2, total, grid) == V{"MUCHGC002"}));
  CHECK(setCommands("output", 3, total, grid).empty() && setCommands("output", -1, total, grid).empty());
  CHECK(setCommands("charger", 0, total, grid).empty());
  CHECK(setCommands("maxTotal", 65, total, grid).empty() && setCommands("maxGrid", 30, total, {}).empty());
  CHECK(setCommands("PBT", 2, total, grid).empty());

  std::cout << n - bad << " of " << n << " checks passed\n";
  return bad ? 1 : 0;
}
