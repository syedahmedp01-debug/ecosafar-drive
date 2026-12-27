#pragma once
struct SimMdns { bool begin(const char*) { return true; } void addService(const char*, const char*, int) {} };
static SimMdns MDNS;
