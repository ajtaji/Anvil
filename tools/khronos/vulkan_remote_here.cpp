// SPDX-License-Identifier: MIT
// What vulkanRemote.pi4 does on a board, done on this computer with a Vulkan driver of its own: a test of vulkan_remote.cpp.
// A case that passes this way and not on the board is about the board's driver, not about the way there.
//
//   g++ -O2 -std=c++17 vulkan_remote_here.cpp -o vulkan_remote_here -ldl && ./vulkan_remote_here libvulkan_lvp.so
#include <arpa/inet.h>
#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <dlfcn.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <unistd.h>
#include <unordered_map>
#include <vector>

enum : uint32_t { MAGIC = 0x524B5641, DATA = 1, ACK = 2, HELLO = 3, BYE = 4, PART = 1216 };
struct Head { uint32_t magic, kind, session, seq, index, count, bytes, again; };
typedef uint64_t (*Any)(uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, float, float, float, float);
static uint8_t* room; static uint64_t* table; static const size_t ROOM = 0x05000000; static std::unordered_map<uint64_t, int64_t> known; static std::vector<uint8_t> out;

static int64_t sum(uint64_t p, uint64_t n) { uint64_t h = 0x1F3D5B79; for (uint64_t k = 0; k < n; k += 8) h = (h ^ *(uint64_t*)(p + k)) * 0x1000001B3ull + (uint64_t)((int64_t)h >> 47); return (int64_t)h; }

static bool run() {
  uint64_t* h = (uint64_t*)room; uint8_t* at = room + h[1]; uint8_t* stop = at + h[2]; uint64_t results = h[3], *parts = (uint64_t*)(room + h[4]), n = h[5]; uint64_t head[8] = {MAGIC, 0, 0, 0, 0, 0, 0, 0}, rc = 0, patch[16], patchAt[16]; int patches = 0;
  std::vector<uint64_t> gave(results); std::vector<uint8_t> pages;
  while (at < stop) {
    uint64_t* r = (uint64_t*)at; auto spot = [&](int k) { return table[r[k]] + r[k + 1]; };
    switch (r[0] & 255) {
      case 1: {
        uint64_t a[12] = {0}; float f[4] = {0}; int m = (r[0] >> 8) & 255, q = (r[0] >> 16) & 255; for (int k = 0; k < m; k++) a[k] = r[2 + k]; for (int k = 0; k < q; k++) memcpy(&f[k], &r[2 + m + k], 4); for (int k = 0; k < patches; k++) a[patchAt[k]] = patch[k]; patches = 0;
        rc = ((Any)r[1])(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10], a[11], f[0], f[1], f[2], f[3]); gave[r[0] >> 32] = rc; if ((r[0] >> 24 & 1) && (uint32_t)rc && !head[6]) { head[6] = r[1]; head[7] = rc; } at += 16 + 8 * (m + q); break;
      }
      case 2: memcpy((void*)spot(1), room + r[3], r[4]); at += 40; break;
      case 8: for (uint64_t k = 0; k < r[4]; k++) if (room[r[3] + r[4] + (k >> 3)] >> (k & 7) & 1) ((uint8_t*)spot(1))[k] = room[r[3] + k]; at += 40; break;
      case 3: known[spot(1) >> 12] = (int64_t)r[3]; at += 32; break;
      case 4: if (!(r[0] >> 24 & 1) || !(uint32_t)rc) for (uint64_t k = spot(1), e = k + r[3], begin = k - r[2]; k < e;) {
          uint64_t z = std::min(e, ((k >> 12) + 1) << 12); int64_t s = sum(k, z - k); auto old = known.find(k >> 12);
          if (old == known.end() || old->second != s) { known[k >> 12] = s; uint64_t p[3] = {r[1], k - begin, z - k}; pages.insert(pages.end(), (uint8_t*)p, (uint8_t*)(p + 3)); pages.insert(pages.end(), (uint8_t*)k, (uint8_t*)z); head[1]++; } k = z;
        }
        at += 32; break;
      case 5: for (uint64_t k = spot(1), e = k + ((r[3] + 7) & ~7ull); k < e;) { uint64_t z = std::min(e, k + 4096); known.erase(k >> 12); if (r[0] >> 24 & 1) { memset((void*)k, 0, z - k); known[k >> 12] = sum(k, z - k); } k = z; } at += 32; break;
      case 6: *(uint64_t*)(room + r[1]) = table[r[2]]; at += 24; break;
      case 7: patchAt[patches] = r[0] >> 8 & 255; patch[patches++] = table[r[1]]; at += 16; break;
      default: return false;
    }
  }
  out.assign(64, 0); out.insert(out.end(), (uint8_t*)gave.data(), (uint8_t*)(gave.data() + results));
  for (uint64_t k = 0; k < n; k++) { out.insert(out.end(), room + parts[2 * k], room + parts[2 * k] + parts[2 * k + 1]); out.resize((out.size() + 7) & ~(size_t)7); }
  head[2] = out.size(); out.insert(out.end(), pages.begin(), pages.end()); memcpy(out.data(), head, 64); return true;
}

int main(int argc, char** argv) {
  void* lib = dlopen(argc > 1 ? argv[1] : "libvulkan.so.1", RTLD_NOW); if (!lib) { fprintf(stderr, "%s\n", dlerror()); return 1; }
  void* resolver = dlsym(lib, "vk_icdGetInstanceProcAddr"); if (!resolver) resolver = dlsym(lib, "vkGetInstanceProcAddr"); if (!resolver) return 2;
  room = (uint8_t*)mmap(nullptr, ROOM, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0); table = (uint64_t*)mmap(nullptr, 1 << 24, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
  int fd = socket(AF_INET, SOCK_DGRAM, 0), big = 8 << 20; setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &big, sizeof big); setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &big, sizeof big); sockaddr_in a{}, peer{}; a.sin_family = AF_INET; a.sin_port = htons(argc > 2 ? atoi(argv[2]) : 55190); a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  if (bind(fd, (sockaddr*)&a, sizeof a)) { perror("bind"); return 3; }
  uint32_t session = 0, seq = 0, done = 0, count = 0, bytes = 0, first = 0, have = 0, window = 64, outCount = 0, outFirst = 0, outNext = 0; std::vector<bool> got; uint8_t raw[2048];
  auto send = [&](uint32_t kind, uint32_t s, uint32_t index, uint32_t c, uint32_t b, const void* data, size_t n) { uint8_t m[2048]; Head h{MAGIC, kind, session, s, index, c, b, 0}; memcpy(m, &h, 32); if (n) memcpy(m + 32, data, n); sendto(fd, m, 32 + n, 0, (sockaddr*)&peer, sizeof peer); };
  auto part = [&](uint32_t k) { size_t n = std::min<size_t>(PART, out.size() - (size_t)k * PART); send(DATA, done, k, outCount, (uint32_t)out.size(), out.data() + (size_t)k * PART, n); };
  auto on = [&] { while (outNext < outCount && outNext < outFirst + window) part(outNext++); };
  for (;;) {
    sockaddr_in from{}; socklen_t fl = sizeof from; int n = (int)recvfrom(fd, raw, sizeof raw, 0, (sockaddr*)&from, &fl); if (n < 32) continue;
    Head* h = (Head*)raw; if (h->magic != MAGIC) continue;
    if (h->kind == HELLO) { peer = from; session = h->session; seq = done = outCount = 0; window = h->index; uint64_t v[6] = {(uint64_t)resolver, (uint64_t)room, ROOM, 0, 0, (uint64_t)table}; send(HELLO, 0, 0, 0, 0, v, 48); continue; }
    if (h->session != session) continue;
    if (h->kind == BYE) return 0;
    if (h->kind == ACK) { if (h->seq != done || !outCount) continue; outFirst = std::max(outFirst, h->index); if (h->count && h->index < outCount) part(h->index); on(); continue; }
    if (h->kind != DATA) continue;
    if (h->seq == done) { if (!h->index) { outNext = outFirst; on(); } continue; }
    if (h->seq != done + 1) continue;
    if (h->seq != seq) { seq = h->seq; count = h->count; bytes = h->bytes; first = have = 0; if (bytes > ROOM) return 4; got.assign(count, false); }
    if (h->index >= count) continue;
    if (!got[h->index]) { memcpy(room + (size_t)h->index * PART, raw + 32, n - 32); got[h->index] = true; have++; while (first < count && got[first]) first++; }
    if (have < count) { if ((h->index & 3) == 3 || h->index > first || h->again) send(ACK, seq, first, h->index > first, 0, nullptr, 0); continue; }
    if (count > 1) send(ACK, seq, count, 0, 0, nullptr, 0);
    if (!run()) { out.assign(64, 0); }
    done = seq; outCount = (uint32_t)((out.size() + PART - 1) / PART); outFirst = outNext = 0; on();
  }
}
