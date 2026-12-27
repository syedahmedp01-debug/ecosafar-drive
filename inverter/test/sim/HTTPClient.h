#pragma once
#include "Arduino.h"
#include "WiFiClientSecure.h"
#ifdef SIM_LIVE
#include "net.h"
#endif
// Every https address leads to the pretend server: a function in the tests, or with SIM_LIVE the port in SIM_SERVER.
struct SimReply { int code; std::string location, body; };
extern std::function<SimReply(const std::string& method, const std::string& url, const std::string& body)> simServer;
struct HTTPClient {
  std::string url;
  SimReply r;
  void setReuse(bool) {}
  void setTimeout(int) {}
  bool begin(WiFiClientSecure&, const char* u) { url = u; return url.rfind("https://", 0) == 0; }
  void addHeader(const char*, const char*) {}
  int POST(uint8_t* d, size_t n) { return go("POST", std::string((char*)d, n)); }
  int GET() { return go("GET", ""); }
  String getLocation() { return r.location; }
  String getString() { return r.body; }
  void end() {}
  int go(const char* m, const std::string& b) {
#ifdef SIM_LIVE
    r = {-1, "", ""};
    int s = getenv("SIM_SERVER") ? simConnect(atoi(getenv("SIM_SERVER"))) : -1;
    if (s < 0) return -1;
    size_t p = url.find('/', 8);
    simSend(s, std::string(m) + " " + url.substr(p) + " HTTP/1.1\r\nHost: " + url.substr(8, p - 8) + "\r\nConnection: close\r\nContent-Length: " + std::to_string(b.size()) + "\r\n\r\n" + b);
    std::string head;
    if (simRead(s, head, r.body, true)) {
      r.code = atoi(head.c_str() + head.find(' '));
      size_t l = head.find("Location: ");
      if (l == std::string::npos) l = head.find("location: ");
      if (l != std::string::npos) r.location = head.substr(l + 10, head.find("\r\n", l) - l - 10);
    }
    close(s);
#else
    r = simServer ? simServer(m, url, b) : SimReply{-1, "", ""};
#endif
    return r.code;
  }
};
