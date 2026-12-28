#pragma once
#include "Arduino.h"
#ifdef SIM_NET
#include "net.h"
#endif
#define HTTP_GET 1
#define HTTP_POST 2
#define CONTENT_LENGTH_UNKNOWN ((size_t)-1)
enum { UPLOAD_FILE_START, UPLOAD_FILE_WRITE, UPLOAD_FILE_END, UPLOAD_FILE_ABORTED };
struct HTTPUpload { int status; size_t currentSize; uint8_t buf[1436]; };

struct WebServer {
  struct Route { std::string path; int method; std::function<void()> fn, data; };
  std::vector<Route> routes;
  std::function<void()> missing;
  std::map<std::string, std::string> args, heads, out;
  std::string path, body;
  int code = 0, port, asked = 0;  // asked: requests to the box, without those to the simulation
  HTTPUpload up;

  explicit WebServer(int p) : port(p) {}
  void on(const char* p, int m, std::function<void()> f, std::function<void()> d = nullptr) { routes.push_back({p, m, f, d}); }
  void onNotFound(std::function<void()> f) { missing = f; }
  void collectHeaders(const char**, size_t) {}
  String arg(const char* k) { return args.count(k) ? args[k] : ""; }
  bool hasArg(const char* k) { return args.count(k); }
  String header(const char* k) { std::string l = k; for (auto& c : l) c = (char)tolower(c); return heads.count(l) ? heads[l] : ""; }
  String uri() { return path; }
  HTTPUpload& upload() { return up; }
  void sendHeader(const char* k, const String& v) { out[k] = v.s; }
  void setContentLength(size_t) {}
  void send(int c, const char* type = "", const char* b = "") { code = c; if (*type) out["Content-Type"] = type; body = b; }
  void send_P(int c, const char* type, const char* b, size_t n) { code = c; out["Content-Type"] = type; body.assign(b, n); }
  void sendContent(const char* b) { body += b; }
  void sendContent(const char* b, size_t n) { body.append(b, n); }

  static std::string plain(const std::string& s) {
    std::string o;
    for (size_t i = 0; i < s.size(); i++) {
      if (s[i] == '+') o += ' ';
      else if (s[i] == '%' && i + 2 < s.size()) { o += (char)strtol(s.substr(i + 1, 2).c_str(), nullptr, 16); i += 2; }
      else o += s[i];
    }
    return o;
  }
  void form(const std::string& q) {
    size_t at = 0;
    while (at < q.size()) {
      size_t e = std::min(q.find('&', at), q.size()), k = q.find('=', at);
      if (k < e) args[plain(q.substr(at, k - at))] = plain(q.substr(k + 1, e - k - 1));
      at = e + 1;
    }
  }

  // One request, from a test or from a socket.
  void request(int method, const std::string& target, const std::map<std::string, std::string>& h, const std::string& data) {
    args.clear(); out.clear(); body.clear();
    heads = h;
    code = 0;
    size_t q = target.find('?');
    path = target.substr(0, q);
    asked += path.rfind("/api/", 0) == 0;
    if (q != std::string::npos) form(target.substr(q + 1));
    std::string type = heads.count("content-type") ? heads["content-type"] : "";
    if (type.find("urlencoded") != std::string::npos) form(data);
    for (auto& r : routes) {
      if (r.path != path || r.method != method) continue;
      size_t b = type.find("boundary=");
      if (r.data && b != std::string::npos) {
        std::string mark = "\r\n--" + type.substr(b + 9);
        size_t from = data.find("\r\n\r\n"), to = data.find(mark, from);
        if (from != std::string::npos && to != std::string::npos) {
          std::string file = data.substr(from + 4, to - from - 4);
          up.status = UPLOAD_FILE_START; r.data();
          for (size_t i = 0; i < file.size(); i += sizeof up.buf) {
            up.status = UPLOAD_FILE_WRITE;
            up.currentSize = std::min(sizeof up.buf, file.size() - i);
            memcpy(up.buf, file.data() + i, up.currentSize);
            r.data();
          }
          up.status = UPLOAD_FILE_END; r.data();
        }
      }
      r.fn();
      return;
    }
    missing();
  }
  std::string post(const std::string& p, const std::string& data, const std::string& pin) {
    request(HTTP_POST, p, {{"content-type", "application/x-www-form-urlencoded"}, {"x-pin", pin}}, data);
    return body;
  }
  std::string get(const std::string& p) { request(HTTP_GET, p, {}, ""); return body; }

#ifdef SIM_NET
  int sock = -1;
  void begin() { sock = simListen(getenv("SIM_PORT") ? atoi(getenv("SIM_PORT")) : 8080); fprintf(stderr, "app on http://127.0.0.1:%s\n", getenv("SIM_PORT")); }
  void handleClient() {
    if (!simReadable(sock, 1)) return;
    int c = accept(sock, nullptr, nullptr);
    std::string head, data;
    if (simRead(c, head, data, false)) {
      std::map<std::string, std::string> h;
      size_t at = head.find("\r\n") + 2, e;
      while ((e = head.find("\r\n", at)) != std::string::npos) {
        size_t k = head.find(':', at);
        if (k < e) { std::string n = head.substr(at, k - at); for (auto& ch : n) ch = (char)tolower(ch); h[n] = head.substr(k + 2, e - k - 2); }
        at = e + 2;
      }
      size_t s1 = head.find(' '), s2 = head.find(' ', s1 + 1);
      request(head.substr(0, s1) == "POST" ? HTTP_POST : HTTP_GET, head.substr(s1 + 1, s2 - s1 - 1), h, data);
      std::string r = "HTTP/1.1 " + std::to_string(code) + " X\r\nConnection: close\r\nContent-Length: " + std::to_string(body.size()) + "\r\n";
      for (auto& o : out) r += o.first + ": " + o.second + "\r\n";
      simSend(c, r + "\r\n" + body);
    }
    shutdown(c, SHUT_WR);
    close(c);
  }
#else
  void begin() {}
  void handleClient() {}
#endif
};
