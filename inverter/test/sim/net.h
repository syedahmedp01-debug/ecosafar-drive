// A few lines of plain sockets, used only with SIM_LIVE.
#pragma once
#include <arpa/inet.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <sys/socket.h>
#include <unistd.h>
#include <string>
inline int simListen(int port) {
  int s = socket(AF_INET, SOCK_STREAM, 0), one = 1;
  setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
  sockaddr_in a{};
  a.sin_family = AF_INET; a.sin_port = htons(port); a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  if (bind(s, (sockaddr*)&a, sizeof a) || listen(s, 32)) { perror("listen"); exit(1); }
  return s;
}
inline int simConnect(int port) {
  int s = socket(AF_INET, SOCK_STREAM, 0);
  sockaddr_in a{};
  a.sin_family = AF_INET; a.sin_port = htons(port); a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  if (connect(s, (sockaddr*)&a, sizeof a)) { close(s); return -1; }
  return s;
}
inline bool simReadable(int s, int ms) { pollfd p{s, POLLIN, 0}; return poll(&p, 1, ms) > 0; }
// Reads one HTTP message: head up to the empty line, then as many bytes as Content-Length says (or to the end).
inline bool simRead(int s, std::string& head, std::string& body, bool toEnd) {
  std::string in;
  char b[4096];
  size_t end;
  while ((end = in.find("\r\n\r\n")) == std::string::npos) {
    if (!simReadable(s, 5000)) return false;
    ssize_t n = recv(s, b, sizeof b, 0);
    if (n <= 0) return false;
    in.append(b, n);
  }
  head = in.substr(0, end + 2);
  body = in.substr(end + 4);
  std::string low = head;
  for (auto& c : low) c = (char)tolower(c);
  size_t at = low.find("content-length:");
  size_t want = at == std::string::npos ? (toEnd ? (size_t)-1 : 0) : strtoul(low.c_str() + at + 15, nullptr, 10);
  while (body.size() < want) {
    if (!simReadable(s, 15000)) return false;
    ssize_t n = recv(s, b, sizeof b, 0);
    if (n <= 0) return toEnd;
    body.append(b, n);
  }
  return true;
}
inline void simSend(int s, const std::string& d) {
  for (size_t at = 0; at < d.size();) { ssize_t n = send(s, d.data() + at, d.size() - at, MSG_NOSIGNAL); if (n <= 0) return; at += n; }
}
