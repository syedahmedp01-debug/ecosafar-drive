#pragma once
#include "WiFi.h"
#ifdef SIM_NET
#include "net.h"
struct WiFiUDP {
  int s = -1;
  sockaddr_in from{};
  std::string in;
  void begin(int port) {
    if (s >= 0) return;
    int one = 1;
    s = socket(AF_INET, SOCK_DGRAM, 0);
    setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
    sockaddr_in a{};
    a.sin_family = AF_INET; a.sin_port = htons(port); a.sin_addr.s_addr = htonl(INADDR_ANY);
    if (bind(s, (sockaddr*)&a, sizeof a)) perror("udp");
  }
  int parsePacket() {
    char b[600];
    socklen_t n = sizeof from;
    if (s < 0 || !simReadable(s, 0)) return 0;
    ssize_t k = recvfrom(s, b, sizeof b, 0, (sockaddr*)&from, &n);
    in.assign(b, k > 0 ? k : 0);
    return (int)in.size();
  }
  int read(char* to, size_t n) { n = std::min(n, in.size()); memcpy(to, in.data(), n); return (int)n; }
  IPAddress remoteIP() { return {inet_ntoa(from.sin_addr)}; }
  int remotePort() { return ntohs(from.sin_port); }
  void beginPacket(IPAddress, int) { in.clear(); }
  void write(const uint8_t* d, size_t n) { in.append((const char*)d, n); }
  void endPacket() { sendto(s, in.data(), in.size(), 0, (sockaddr*)&from, sizeof from); }
};
#else
struct WiFiUDP {
  void begin(int) {} int parsePacket() { return 0; } int read(char*, size_t) { return 0; }
  IPAddress remoteIP() { return {""}; } int remotePort() { return 0; }
  void beginPacket(IPAddress, int) {} void write(const uint8_t*, size_t) {} void endPacket() {}
};
#endif
