#pragma once
#include "Arduino.h"
#define HTTP_GET 1
#define HTTP_POST 2
struct WebServer {
  std::map<std::string, String> args; String xpin; int code = 0; std::string body;
  explicit WebServer(int) {}
  String arg(const char* k) { return args.count(k) ? args[k] : String(); }
  String header(const char*) { return xpin; }
  void sendHeader(const char*, const char*) {}
  void send(int c, const char*, const String& b) { code = c; body = b.s; }
  void send_P(int c, const char*, const char* b) { code = c; body = b; }
  void collectHeaders(const char**, size_t) {}
  void on(const char*, int, std::function<void()>) {}
  void onNotFound(std::function<void()>) {}
  void begin() {} void handleClient() {}
};
