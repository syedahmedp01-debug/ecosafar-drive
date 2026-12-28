// The pretend inverter on a TCP port, answering at the speed of a real 2400 baud line.
#include "Arduino.h"
#include "net.h"
#include "inverters.h"
uint64_t simMs, startMs = realMs();
int64_t simClock = -1;
int main(int n, char** arg) {
  Pretend* i = n > 2 && !strcmp(arg[2], "infini") ? (Pretend*)new Infini : n > 2 && !strcmp(arg[2], "twin") ? new Axpert(Axpert::Twin) : new Axpert(Axpert::Max2);
  int s = simListen(atoi(arg[1])), c = accept(s, nullptr, nullptr);
  std::string in;
  char b[256];
  for (ssize_t k; (k = recv(c, b, sizeof b, 0)) > 0;) {
    in.append(b, k);
    for (size_t e; (e = in.find('\r')) != std::string::npos; in.erase(0, e + 1)) {
      std::string a = i->answer(in.substr(0, e + 1), 2400);
      delay(30);
      for (char x : a) { simSend(c, std::string(1, x)); std::this_thread::sleep_for(std::chrono::microseconds(4167)); }
    }
  }
}
