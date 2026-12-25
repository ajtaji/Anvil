// SPDX-License-Identifier: MIT
// A Vulkan driver for a program on this computer whose calls are made on a board, by
// RaspberryPi4/Examples/Diagnostics/vulkanRemote.pi4. Made for the Khronos tests:
//
//   python3 vulkan_remote_gen.py vk.xml vk_dispatch.pbi vulkan_remote_gen.inc
//   g++ -O2 -std=c++17 -shared -fPIC -I. vulkan_remote.cpp -o libvulkan_remote.so
//   AVKR_HOST=address deqp-vk --deqp-vk-library-path=./libvulkan_remote.so ...
//
// Calls that give nothing back are gathered and go with the next one that does. So do calls that hardly ever fail: their
// handles are numbers of this side, and the board puts its own in their place. If one fails all the same, the program ends
// with exit code 87, and the runner repeats the case with AVKR_STRICT=1, where every call waits for its answer.
// Mapped memory has a copy here: what the program changed goes over before the device can need it, and after every wait
// the board sends the pages that are no longer what this side knows.
#include <algorithm>
#include <arpa/inet.h>
#include <chrono>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <mutex>
#include <string>
#include <thread>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>
#include <unordered_map>
#include <vector>
#define VK_NO_PROTOTYPES
#include <vulkan/vulkan_core.h>

enum : uint32_t { MAGIC = 0x524B5641, DATA = 1, ACK = 2, HELLO = 3, PART = 1216 };
static std::vector<int> calls;                                               // of the message being written or answered
static std::string names(size_t most);
struct Head { uint32_t magic, kind, session, seq, index, count, bytes, again; };   // again: the board has to say what it has
static_assert(sizeof(Head) == 32, "a datagram's head");

[[noreturn]] static void quit(const char* why) { fprintf(stderr, "vulkan_remote: %s\n", why); fflush(stderr); _exit(86); }
static void strange(unsigned type) { fprintf(stderr, "vulkan_remote: a structure of type %u is left out\n", type); }
static double now() { return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count(); }

// --- messages over datagrams: one there, one back ---------------------------------------------------------------------------------
struct Link {
  int fd = -1; sockaddr_in to{}; uint32_t lanes = 1, turn = 0; uint32_t session = 0, seq = 0, window = 6; uint64_t resolver = 0, room = 0, roomBytes = 0, heap = 0, table = 0; double slow = 0.06; uint8_t raw[2048];
  uint64_t messages = 0, sent = 0, got = 0, again = 0;
  int receive(double wait) {
    timeval t{(time_t)wait, (suseconds_t)((wait - (time_t)wait) * 1e6)}; if (!t.tv_sec && t.tv_usec < 100) t.tv_usec = 100;
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &t, sizeof t); sockaddr_in from{}; socklen_t l = sizeof from; int n = (int)recvfrom(fd, raw, sizeof raw, 0, (sockaddr*)&from, &l);
    return n >= 0 && from.sin_addr.s_addr != to.sin_addr.s_addr ? 0 : n;
  }
  // The board has four sockets, each of which keeps eight datagrams: they take turns.
  void send(const Head& h, const void* data, size_t n, int lane = -1) {
    uint8_t b[2048]; memcpy(b, &h, 32); if (n) memcpy(b + 32, data, n); sockaddr_in a = to; a.sin_port = htons(55190 + (lane >= 0 ? lane : turn++ % lanes)); if (sendto(fd, b, 32 + n, 0, (sockaddr*)&a, sizeof a) < 0) usleep(200);
  }
  void open() {
    const char* host = getenv("AVKR_HOST"); if (!host) quit("AVKR_HOST has to name the board's address");
    to.sin_family = AF_INET; if (inet_pton(AF_INET, host, &to.sin_addr) != 1) quit("AVKR_HOST is no address");
    fd = socket(AF_INET, SOCK_DGRAM, 0); int big = 8 << 20; setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &big, sizeof big); setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &big, sizeof big);
    session = (uint32_t)(now() * 1e6) ^ (uint32_t)getpid() << 16; const char* w = getenv("AVKR_WINDOW"); window = w ? atoi(w) : 6;
    uint32_t each = window, there = 0; double end = 0;
    for (int k = 0; k < 40 && (!end || now() < end); k++) {
      for (int l = 0; l < 4; l++) if (!(there >> l & 1)) send(Head{MAGIC, HELLO, session, 0, window, 0, 0, 0}, nullptr, 0, l);
      for (double t = now() + (end ? 0.05 : 0.25); now() < t && there != 15;) {
        int n = receive(0.05); Head* h = (Head*)raw; if (n < 80 || h->magic != MAGIC || h->kind != HELLO || h->session != session || h->index > 3) continue;
        uint64_t* v = (uint64_t*)(raw + 32); resolver = v[0]; room = v[1]; roomBytes = v[2]; heap = v[3]; table = v[5]; there |= 1u << h->index; if (!end) end = now() + 0.3;
      }
      if (there == 15) break;
    }
    lanes = 1; while (lanes < 4 && there >> lanes & 1) lanes++;
    window = each * lanes; if (there & 1) return;
    quit("the board does not answer");
  }
  std::vector<uint8_t> ask(const std::vector<uint8_t>& m) {
    if (fd < 0) quit("no connection");
    if (m.size() > roomBytes) quit("a message larger than the board's room for it");
    messages++; sent += m.size(); seq++; uint32_t count = (uint32_t)((m.size() + PART - 1) / PART), first = 0, next = 0; bool all = count == 1; std::vector<uint8_t> back; std::vector<bool> have; uint32_t total = 0, backFirst = 0, haveN = 0;
    auto part = [&](uint32_t k, uint32_t once_more = 0) { size_t n = std::min<size_t>(PART, m.size() - (size_t)k * PART); send(Head{MAGIC, DATA, session, seq, k, count, (uint32_t)m.size(), once_more}, m.data() + (size_t)k * PART, n); };
    auto ack = [&](uint32_t f, uint32_t hole) { send(Head{MAGIC, ACK, session, seq, f, hole, 0, 0}, nullptr, 0); };
    double begun = now(), rest = slow, last = begun;
    for (;;) {
      while (next < count && next < first + window) part(next++);
      int n = receive(rest); double t = now();
      if (n < 32) {
        if (t - last > 25) quit(("the board is silent since " + names(10)).c_str());          // its watchdog waits 14 s
        if (total) ack(backFirst, 1); else if (!all) part(first, 1); else part(0, 1);
        if (getenv("AVKR_TRACE") && t - begun > 1) fprintf(stderr, "      waiting %.1f s: message %u of %u parts, %u there; answer of %u parts, %u here\n", t - begun, seq, count, first, total, haveN);
        again++; rest = std::min(rest * 1.6, 1.5); continue;
      }
      Head* h = (Head*)raw; if (h->magic != MAGIC || h->session != session || h->seq != seq) continue;
      last = t;
      if (h->kind == ACK) { if (h->index > first) { first = h->index; rest = slow; } if (h->count && h->index < count) part(h->index, 1); all = first >= count; continue; }
      if (h->kind != DATA) continue;
      if (!total) { total = h->count; back.resize(h->bytes); have.assign(total, false); first = next = count; all = true; }
      if (h->index >= total || (size_t)h->index * PART + (n - 32) > back.size()) continue;
      if (!have[h->index]) { have[h->index] = true; haveN++; memcpy(back.data() + (size_t)h->index * PART, raw + 32, n - 32); rest = slow; while (backFirst < total && have[backFirst]) backFirst++; }
      if (haveN == total) { got += back.size(); return back; }
      if ((h->index & 7) == 7 || h->index > backFirst + 12) ack(backFirst, h->index > backFirst + 12);
    }
  }
};
static Link board;

// --- the message being written ----------------------------------------------------------------------------------------------------
enum : uint64_t { OURS = 0x5AFE };                                           // the top of a handle made on this side
static const bool strict = getenv("AVKR_STRICT") != nullptr;
static uint64_t number() { static uint64_t next = 0; next = next % 0x1FFFFF + 1; return next; }      // of a handle or a mapping: a place in the board's table
struct Filled { void* to; uint64_t at; size_t size, count; const std::vector<unsigned>* keep; };
struct Writer {
  std::vector<uint8_t> block = std::vector<uint8_t>(64); std::vector<uint64_t> records; std::vector<Filled> filled; uint64_t results = 0; bool secondary = false;
  void handle(uint64_t at, uint64_t v) { if (v >> 48 == OURS) records.insert(records.end(), {6, at, v & 0xFFFFFFFF}); }
  uint64_t space(size_t bytes) { uint64_t at = (block.size() + 7) & ~(size_t)7; block.resize(at + std::max<size_t>(bytes, 8)); return at; }
  void set(uint64_t at, uint64_t v) { memcpy(&block[at], &v, 8); }
};
static Writer writer;
static std::recursive_mutex guard;
struct Lock { std::lock_guard<std::recursive_mutex> l{guard}; };

template<class T> struct Info { static const std::vector<unsigned> keep; static void fix(Writer&, uint64_t, const T*, int) {} };
template<class T> const std::vector<unsigned> Info<T>::keep;
template<class T> static uint64_t items(Writer& w, const T* p, size_t n, int back) {
  if (!p) return 0;
  uint64_t at = w.space(sizeof(T) * n); if (n) memcpy(&w.block[at], p, sizeof(T) * n);
  for (size_t k = 0; k < n; k++) Info<T>::fix(w, at + k * sizeof(T), p + k, back);
  if (back && n) w.filled.push_back({(void*)p, at, sizeof(T), n, &Info<T>::keep});
  return board.room + at;
}
static uint64_t bytes(Writer& w, const void* p, size_t n, int back) { return items(w, (const uint8_t*)p, n, back); }
static uint64_t text(Writer& w, const char* p) { return p ? bytes(w, p, strlen(p) + 1, 0) : 0; }
static uint64_t texts(Writer& w, const char* const* p, size_t n) {
  if (!p) return 0;
  uint64_t at = w.space(8 * n); for (size_t k = 0; k < n; k++) { uint64_t t = text(w, p[k]); w.set(at + 8 * k, t); } return board.room + at;
}

// Which of a structure's pointers mean something.
static bool isImage(VkDescriptorType t) { return t == VK_DESCRIPTOR_TYPE_SAMPLER || t == VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER || t == VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE || t == VK_DESCRIPTOR_TYPE_STORAGE_IMAGE || t == VK_DESCRIPTOR_TYPE_INPUT_ATTACHMENT; }
static bool isTexel(VkDescriptorType t) { return t == VK_DESCRIPTOR_TYPE_UNIFORM_TEXEL_BUFFER || t == VK_DESCRIPTOR_TYPE_STORAGE_TEXEL_BUFFER; }
static bool isBuffer(VkDescriptorType t) { return t >= VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER && t <= VK_DESCRIPTOR_TYPE_STORAGE_BUFFER_DYNAMIC; }
static bool hasTessellation(const VkGraphicsPipelineCreateInfo* s) { for (uint32_t k = 0; k < s->stageCount; k++) if (s->pStages[k].stage & (VK_SHADER_STAGE_TESSELLATION_CONTROL_BIT | VK_SHADER_STAGE_TESSELLATION_EVALUATION_BIT)) return true; return false; }
static bool rasterizes(const VkGraphicsPipelineCreateInfo* s) {
  if (!s->pRasterizationState || !s->pRasterizationState->rasterizerDiscardEnable) return true;
  if (s->pDynamicState) for (uint32_t k = 0; k < s->pDynamicState->dynamicStateCount; k++) if (s->pDynamicState->pDynamicStates[k] == VK_DYNAMIC_STATE_RASTERIZER_DISCARD_ENABLE) return true;
  return false;
}

// --- mapped memory ------------------------------------------------------------------------------------------------------------------
struct Memory { uint64_t size = 0, slot = 0, from = 0, to = 0; int64_t base = 0; uint8_t *mine = nullptr, *known = nullptr; bool mapped = false, written = false, hidden = false, shown = false; uint64_t seen = 0; };
static uint64_t submissions = 0;                                            // Memory::seen: how many of them were over when its bytes were last fetched
static std::map<uint64_t, Memory> memories;
enum Use { READ, WRITTEN, HIDDEN };                                          // of a buffer or image: by the device, or in an order of its own
static std::unordered_map<uint64_t, Use> uses;
static int64_t sum(const uint8_t* p, size_t n) {
  uint64_t h = 0x1F3D5B79; for (size_t k = 0; k < n; k += 8) { uint64_t v; memcpy(&v, p + k, 8); h = (h ^ v) * 0x1000001B3ull + (uint64_t)((int64_t)h >> 47); } return (int64_t)h;
}
static uint64_t whole(uint64_t v) { return (v + 7) & ~7ull; }
// What the program changed since the two sides agreed, exactly: a byte beside it may just have been written by the device.
// A stretch costs 48 bytes and what is in it. A picture in which every fourth byte is as it was would be thirteen times its
// size that way: such a page goes over whole, with a bit for each byte that says whether it was changed.
static void push() {
  Writer& w = writer;
  for (auto& [handle, m] : memories) {
    if (!m.mapped) continue;
    for (uint64_t a = m.from; a < m.to;) {
      uint64_t end = std::min(m.to, a + (4096 - a % 4096));
      if (memcmp(m.mine + a, m.known + a, end - a)) {
        uint64_t cost = 0, size = end - a; uint8_t bits[512] = {};
        for (uint64_t k = a; k < end;) {
          if (m.mine[k] == m.known[k]) { k++; continue; }
          uint64_t e = k; while (e < end && m.mine[e] != m.known[e]) { bits[(e - a) >> 3] |= 1 << ((e - a) & 7); e++; }
          cost += 40 + whole(e - k); k = e;
        }
        if (cost > 40 + whole(size) + whole(whole(size) / 8)) {
          uint64_t at = w.space(whole(size) + whole(size) / 8); memcpy(&w.block[at], m.mine + a, size); memcpy(&w.block[at + whole(size)], bits, whole(size) / 8);
          memcpy(m.known + a, m.mine + a, size); w.records.insert(w.records.end(), {8, m.slot, (uint64_t)m.base + a, at, whole(size)});
        } else for (uint64_t k = a; k < end;) {
          if (m.mine[k] == m.known[k]) { k++; continue; }
          uint64_t e = k + 1; while (e < end && m.mine[e] != m.known[e]) e++;
          uint64_t at = w.space(e - k); memcpy(&w.block[at], m.mine + k, e - k); memcpy(m.known + k, m.mine + k, e - k); w.records.insert(w.records.end(), {2, m.slot, (uint64_t)m.base + k, at, e - k}); k = e;
        }
        w.records.insert(w.records.end(), {3, m.slot, (uint64_t)m.base + a, (uint64_t)sum(m.known + a, whole(end) - a)});
      }
      a = end;
    }
  }
}
static void pull(Memory& m, bool ifZero) { writer.records.insert(writer.records.end(), {4 | (uint64_t)ifZero << 24, m.slot, (uint64_t)m.base + m.from, whole(m.to) - m.from}); }
static bool touched(const Memory& m) { return m.written && m.seen < submissions; }
static bool news(const Memory& m) { return touched(m) || (strict && (m.shown || !m.hidden)); }
static void pullAll(bool ifZero) { for (auto& [handle, m] : memories) if (m.mapped && news(m)) pull(m, ifZero); }
static void over(uint64_t n) { for (auto& [handle, m] : memories) if (m.mapped) m.seen = std::max(m.seen, n); }
static void page(uint64_t slot, int64_t at, const uint8_t* data, uint64_t n) {
  for (auto& [handle, m] : memories) if (m.mapped && m.slot == slot) { uint64_t k = at - m.base; memcpy(m.known + k, data, n); memcpy(m.mine + k, data, n); return; }
}

// --- calls ----------------------------------------------------------------------------------------------------------------------------
static const bool trace = getenv("AVKR_TRACE") != nullptr;                    // every call by name
static bool loud = getenv("AVKR_LOUD") != nullptr;
static const uint64_t upper = getenv("AVKR_CLEAN") ? 0 : 0xA5C3E1F0ull << 32;    // what is left in the unused half of a register
static uint64_t functions[512]; static const char* named(int k); static const int known = 512;
static std::vector<uint8_t> flush() {
  Writer& w = writer; std::vector<uint8_t> m = std::move(w.block); m.resize((m.size() + 7) & ~(size_t)7); uint64_t at = m.size(), n = w.records.size() * 8, h[8] = {MAGIC, at, n, w.results, at + n, w.filled.size(), 0, 0};
  m.resize(at + n + w.filled.size() * 16); if (n) memcpy(&m[at], w.records.data(), n);
  for (size_t k = 0; k < w.filled.size(); k++) { uint64_t e[2] = {w.filled[k].at, w.filled[k].size * w.filled[k].count}; memcpy(&m[at + n + k * 16], e, 16); }
  memcpy(m.data(), h, 64); std::vector<uint8_t> back = board.ask(m); uint64_t head[8];
  if (back.size() < 64) quit("half an answer");
  memcpy(head, back.data(), 64); if ((uint32_t)head[0] != MAGIC) {
    const char* const why[] = {"it does not say why", "a stretch to fetch lies outside its memory", "more changed than an answer holds", "a new stretch lies outside its memory", "a record nobody knows"}; char t[300];
    snprintf(t, sizeof t, "the board could not carry out a message: %s (%#llx, %#llx, %#llx)", why[head[1] < 5 ? head[1] : 0], (unsigned long long)head[2], (unsigned long long)head[3], (unsigned long long)head[4]); quit(t);
  }
  if (head[6]) {
    const char* who = "a call"; for (int k = 0; k < known; k++) if (functions[k] == head[6]) who = named(k);
    fprintf(stderr, "vulkan_remote: %s was taken for granted and gave %d: %s\n", who, (int)head[7], head[3] ? (const char*)&back[head[3]] : ""); fflush(stderr); _exit(87);
  }
  if (head[3] && loud) fprintf(stderr, "vulkan_remote: the driver says %d: %s\n", (int)head[5], (const char*)&back[head[3]]);
  uint64_t p = 64 + w.results * 8;
  for (Filled& f : w.filled) {
    size_t total = f.size * f.count; uint8_t* to = (uint8_t*)f.to; const uint8_t* from = &back[p];
    if (f.keep->empty()) memcpy(to, from, total);
    else for (size_t k = 0; k < f.count; k++, to += f.size, from += f.size) {
      std::vector<uint64_t> old; for (unsigned o : *f.keep) { uint64_t v; memcpy(&v, to + o, 8); old.push_back(v); }
      memcpy(to, from, f.size); size_t i = 0; for (unsigned o : *f.keep) memcpy(to + o, &old[i++], 8);
    }
    p += (total + 7) & ~(size_t)7;
  }
  p = head[2]; for (uint64_t k = 0; k < head[1]; k++) { uint64_t e[3]; memcpy(e, &back[p], 24); page(e[0], (int64_t)e[1], &back[p + 24], e[2]); p += 24 + e[2]; }
  calls.clear(); w.block.assign(64, 0); w.records.clear(); w.filled.clear(); w.results = 0; back.resize(64 + ((size_t)h[3]) * 8); return back;
}
static bool looking = false; struct Ahead { VkDevice d; VkObjectType t; uint64_t o; VkPrivateDataSlot s; uint64_t v; };
static std::vector<Ahead> ahead;                                             // private data read before it is asked for
struct Call {
  int f; bool same, swapped = false; size_t filled; std::vector<uint64_t> args, reals; std::vector<std::pair<int, uint64_t>> ours; Writer before;
  Call(int f, bool same) : f(f), same(same && !strict), filled(writer.filled.size()) { if (!looking) ahead.clear(); if (this->same) { std::swap(before, writer); swapped = true; filled = 0; } }
  ~Call() { if (swapped) std::swap(before, writer); }
  void arg(uint64_t v) { args.push_back(v); }
  // A C compiler leaves anything in the upper half of a register that carries 32 bits, and so does this.
  template<class T> void plain(T v) { args.push_back(sizeof(T) == 4 ? (uint32_t)v | upper : (uint64_t)v); }
  void handle(uint64_t v) { if (v >> 48 == OURS) ours.push_back({(int)args.size(), v & 0xFFFFFFFF}); args.push_back(v); }
  // Handles the call makes: this side's numbers, whose places in the board's table the call fills in.
  template<class T> void made(T* p, size_t n) {
    if (strict || !p || !n) { arg(items(writer, p, n, 1)); return; }
    uint64_t first = number(); for (size_t k = 1; k < n; k++) if (number() != first + k) quit("out of handles");
    for (size_t k = 0; k < n; k++) p[k] = (T)(OURS << 48 | (first + k)); arg(board.table + first * 8);
  }
  void real(float v) { uint64_t b = 0; memcpy(&b, &v, 4); reals.push_back(b); }
  uint64_t put(bool sure = false) {
    calls.push_back(f);
    Writer& w = writer; if (trace) fprintf(stderr, "%5zu %s%s\n", std::hash<std::thread::id>()(std::this_thread::get_id()) % 100000, named(f), sure ? ", granted" : "");
    if (!functions[f]) quit("a function was called that the driver does not have");
    for (auto& [k, v] : ours) { w.records.insert(w.records.end(), {7 | (uint64_t)k << 8, v}); }
    w.records.push_back(1 | args.size() << 8 | reals.size() << 16 | (uint64_t)sure << 24 | w.results << 32); w.records.push_back(functions[f]); w.records.insert(w.records.end(), args.begin(), args.end()); w.records.insert(w.records.end(), reals.begin(), reals.end());
    return w.results++;
  }
  void later() { put(); if (writer.block.size() > 4 << 20 || writer.records.size() > 200000) flush(); }
  int granted() { if (strict || writer.filled.size() > filled) return (int)now(0); put(true); if (writer.block.size() > 4 << 20) flush(); return 0; }
  uint64_t now(int then) {
    if (same) return again();
    uint64_t k = put(); if (then) pullAll(then == 1); std::vector<uint8_t> b = flush(); uint64_t v; memcpy(&v, &b[64 + k * 8], 8); return v;
  }
  // A question that was asked before gets the answer it got then.
  uint64_t again() {
    static std::map<std::string, std::pair<uint64_t, std::string>> answers; Writer& w = writer; std::string key((const char*)w.block.data(), w.block.size()); key.append((const char*)args.data(), args.size() * 8); key += (char)f; key += (char)(f >> 8);
    auto k = answers.find(key);
    if (k == answers.end()) {
      std::vector<Filled> parts = w.filled; same = false; std::swap(before, writer); swapped = false; if (writer.results || !writer.records.empty()) flush(); std::swap(before, writer);
      uint64_t v = now(0); std::string all; for (Filled& p : parts) all.append((const char*)p.to, p.size * p.count); before = Writer(); answers[key] = {v, all}; return v;
    }
    size_t at = 0; for (Filled& p : w.filled) for (size_t n = 0; n < p.count; n++, at += p.size) {
      uint8_t* to = (uint8_t*)p.to + n * p.size; std::vector<uint64_t> old; for (unsigned o : *p.keep) { uint64_t v; memcpy(&v, to + o, 8); old.push_back(v); }
      memcpy(to, k->second.second.data() + at, p.size); size_t i = 0; for (unsigned o : *p.keep) memcpy(to + o, &old[i++], 8);
    }
    return k->second.first;
  }
};
static VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL hand_vkGetInstanceProcAddr(VkInstance, const char*);
static VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL hand_vkGetDeviceProcAddr(VkDevice, const char*);
#include "vulkan_remote_gen.inc"
static const char* named(int k) { return k < F_COUNT ? NAMES[k] : "a call"; }
static std::string names(size_t most) { std::string s; for (size_t k = calls.size() > most ? calls.size() - most : 0; k < calls.size(); k++) s += std::string(s.empty() ? "" : ", ") + named(calls[k]); return s; }

// --- the functions that need more than that --------------------------------------------------------------------------------------------
static uint64_t resolve(uint64_t function, uint64_t object, const char* name) {
  Writer& w = writer; uint64_t t = text(w, name), k = w.results++; w.records.insert(w.records.end(), {1 | 2 << 8 | k << 32, function, object, t}); std::vector<uint8_t> b = flush(); uint64_t v; memcpy(&v, &b[64 + k * 8], 8); return v;
}
static PFN_vkVoidFunction find(uint64_t function, uint64_t object, const char* name) {
  for (int k = 0; k < F_COUNT; k++) if (!strcmp(HERE[k].name, name)) { uint64_t a = resolve(function, object, name); if (a) functions[k] = a; return a ? HERE[k].here : nullptr; }
  for (auto& o : OLD) if (!strcmp(o.old, name)) { uint64_t a = resolve(function, object, name); if (a) functions[o.now] = a; return a ? HERE[o.now].here : nullptr; }
  return nullptr;
}
static VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL hand_vkGetInstanceProcAddr(VkInstance i, const char* name) { Lock l; if (board.fd < 0) board.open(); return find(board.resolver, (uint64_t)i, name); }
static VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL hand_vkGetDeviceProcAddr(VkDevice d, const char* name) {
  Lock l; int k = F_vkGetDeviceProcAddr; if (!functions[k]) quit("vkGetDeviceProcAddr was never asked for"); return find(functions[k], (uint64_t)d, name);
}
extern "C" __attribute__((visibility("default"))) PFN_vkVoidFunction vkGetInstanceProcAddr(VkInstance i, const char* name) { return hand_vkGetInstanceProcAddr(i, name); }

static VkResult hand_vkCreateInstance(const VkInstanceCreateInfo* i, const VkAllocationCallbacks* c, VkInstance* o) {
  Lock l; if (loud) for (uint32_t k = 0; k < i->enabledExtensionCount; k++) fprintf(stderr, "vulkan_remote: the instance asks for %s\n", i->ppEnabledExtensionNames[k]);
  return make_vkCreateInstance(i, c, o);
}
// With AVKR_PLAIN a driver that has more than this library passes on, such as Mesa's, says it has Vulkan 1.3 and no extensions.
static const bool plain = getenv("AVKR_PLAIN") != nullptr;
static void modest(uint32_t* version) { if (plain) *version = std::min<uint32_t>(*version, VK_API_VERSION_1_3); }
static VkResult hand_vkEnumerateDeviceExtensionProperties(VkPhysicalDevice d, const char* layer, uint32_t* n, VkExtensionProperties* p) { if (plain) { *n = 0; return VK_SUCCESS; } return make_vkEnumerateDeviceExtensionProperties(d, layer, n, p); }
static VkResult hand_vkEnumerateInstanceExtensionProperties(const char* layer, uint32_t* n, VkExtensionProperties* p) { if (plain) { *n = 0; return VK_SUCCESS; } return make_vkEnumerateInstanceExtensionProperties(layer, n, p); }
static VkResult hand_vkEnumerateInstanceVersion(uint32_t* v) { VkResult r = make_vkEnumerateInstanceVersion(v); modest(v); return r; }
static void hand_vkGetPhysicalDeviceProperties(VkPhysicalDevice d, VkPhysicalDeviceProperties* p) { make_vkGetPhysicalDeviceProperties(d, p); modest(&p->apiVersion); }
static void hand_vkGetPhysicalDeviceProperties2(VkPhysicalDevice d, VkPhysicalDeviceProperties2* p) { make_vkGetPhysicalDeviceProperties2(d, p); modest(&p->properties.apiVersion); }

static VkResult hand_vkAllocateMemory(VkDevice d, const VkMemoryAllocateInfo* a, const VkAllocationCallbacks* c, VkDeviceMemory* m) {
  Lock l; VkResult r = make_vkAllocateMemory(d, a, c, m); if (r == VK_SUCCESS) { Memory n; n.size = a->allocationSize; memories[(uint64_t)*m] = n; } return r;
}
static void drop(Memory& m) { uint64_t n = (m.size + 8191) & ~4095ull; if (m.mine) { munmap(m.mine, n); munmap(m.known, n); } }
static void hand_vkFreeMemory(VkDevice d, VkDeviceMemory m, const VkAllocationCallbacks* c) {
  Lock l; auto k = memories.find((uint64_t)m); if (k != memories.end()) { drop(k->second); memories.erase(k); } make_vkFreeMemory(d, m, c);
}
static VkResult hand_vkMapMemory(VkDevice d, VkDeviceMemory memory, VkDeviceSize offset, VkDeviceSize size, VkMemoryMapFlags flags, void** data) {
  Lock l; Writer& w = writer; uint64_t slot = number(); Call c(F_vkMapMemory, false); c.handle((uint64_t)d); c.handle((uint64_t)memory); c.arg(offset); c.arg(size); c.plain(flags); c.arg(board.table + slot * 8);
  VkResult r = (VkResult)c.granted(); if (r != VK_SUCCESS) return r;
  Memory& m = memories[(uint64_t)memory]; bool fresh = !m.mine, wrote = fresh ? touched(m) : news(m); uint64_t n = (m.size + 8191) & ~4095ull, end = size == VK_WHOLE_SIZE ? m.size : std::min<uint64_t>(m.size, offset + size);
  if (fresh) for (uint8_t** p : {&m.mine, &m.known}) { *p = (uint8_t*)mmap(nullptr, n, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0); if (*p == MAP_FAILED) quit("no memory for a mapping"); }
  // Whole pages, so that a page's sum is the same wherever a mapping begins.
  m.slot = slot; m.base = -(int64_t)offset; m.mapped = true; m.from = offset & ~4095ull; m.to = std::min<uint64_t>(m.size, (end + 4095) & ~4095ull);
  // Memory nobody has written holds anything: zeros, on both sides.
  if (fresh) w.records.insert(w.records.end(), {5 | (uint64_t)!wrote << 24, slot, (uint64_t)m.base, m.size});
  if (wrote) { pull(m, false); flush(); }
  *data = m.mine + offset; return r;
}
static void hand_vkUnmapMemory(VkDevice d, VkDeviceMemory memory) { Lock l; push(); memories[(uint64_t)memory].mapped = false; make_vkUnmapMemory(d, memory); }

// What a buffer or an image needs follows from what it was made of.
static std::unordered_map<uint64_t, std::string> made; static std::map<std::string, VkMemoryRequirements> needs;
template<class T> static std::string recipe(const T* i) { if (i->pNext) return {}; T c = *i; c.queueFamilyIndexCount = 0; c.pQueueFamilyIndices = nullptr; return std::string((const char*)&c, sizeof c); }
template<class F> static void need(uint64_t what, VkMemoryRequirements* out, F ask) {
  std::string& key = made[what]; if (strict || key.empty()) { ask(); return; }
  auto k = needs.find(key); if (k == needs.end()) { ask(); needs[key] = *out; } else *out = k->second;
}
static void hand_vkGetBufferMemoryRequirements(VkDevice d, VkBuffer b, VkMemoryRequirements* r) { Lock l; need((uint64_t)b, r, [&] { make_vkGetBufferMemoryRequirements(d, b, r); }); }
static void hand_vkGetImageMemoryRequirements(VkDevice d, VkImage i, VkMemoryRequirements* r) { Lock l; need((uint64_t)i, r, [&] { make_vkGetImageMemoryRequirements(d, i, r); }); }

// Only what was made to be written by the device has to be looked at after a wait.
static VkResult hand_vkCreateBuffer(VkDevice d, const VkBufferCreateInfo* i, const VkAllocationCallbacks* c, VkBuffer* b) {
  Lock l; VkResult r = make_vkCreateBuffer(d, i, c, b); if (r == VK_SUCCESS) made[(uint64_t)*b] = recipe(i); if (r == VK_SUCCESS) uses[(uint64_t)*b] = i->usage & ~(VkBufferUsageFlags)(VK_BUFFER_USAGE_TRANSFER_SRC_BIT | VK_BUFFER_USAGE_VERTEX_BUFFER_BIT | VK_BUFFER_USAGE_INDEX_BUFFER_BIT | VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT | VK_BUFFER_USAGE_UNIFORM_TEXEL_BUFFER_BIT | VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT) ? WRITTEN : READ; return r;
}
// Where the texels of an optimal image lie is the driver's affair: no program reads them out of its memory.
static VkResult hand_vkCreateImage(VkDevice d, const VkImageCreateInfo* i, const VkAllocationCallbacks* c, VkImage* m) {
  Lock l; VkResult r = make_vkCreateImage(d, i, c, m); if (r == VK_SUCCESS) { made[(uint64_t)*m] = recipe(i); uses[(uint64_t)*m] = i->tiling == VK_IMAGE_TILING_OPTIMAL ? HIDDEN : WRITTEN; } return r;
}
static void bound(uint64_t what, VkDeviceMemory m) {
  auto k = memories.find((uint64_t)m); auto o = uses.find(what); Use u = o == uses.end() ? WRITTEN : o->second; if (k == memories.end()) return;
  if (u == WRITTEN) k->second.written = true;
  if (u == HIDDEN) k->second.hidden = true; else k->second.shown = true;
}
static VkResult hand_vkBindBufferMemory(VkDevice d, VkBuffer b, VkDeviceMemory m, VkDeviceSize o) { Lock l; bound((uint64_t)b, m); return make_vkBindBufferMemory(d, b, m, o); }
static VkResult hand_vkBindImageMemory(VkDevice d, VkImage i, VkDeviceMemory m, VkDeviceSize o) { Lock l; bound((uint64_t)i, m); return make_vkBindImageMemory(d, i, m, o); }
static VkResult hand_vkBindBufferMemory2(VkDevice d, uint32_t n, const VkBindBufferMemoryInfo* p) { Lock l; for (uint32_t k = 0; k < n; k++) bound((uint64_t)p[k].buffer, p[k].memory); return make_vkBindBufferMemory2(d, n, p); }
static VkResult hand_vkBindImageMemory2(VkDevice d, uint32_t n, const VkBindImageMemoryInfo* p) { Lock l; for (uint32_t k = 0; k < n; k++) bound((uint64_t)p[k].image, p[k].memory); return make_vkBindImageMemory2(d, n, p); }

// Which submissions are over when a fence says so: its own and all before it.
static std::unordered_map<uint64_t, uint64_t> fences;
static VkResult hand_vkQueueSubmit(VkQueue q, uint32_t n, const VkSubmitInfo* s, VkFence f) { Lock l; submissions++; if (f) fences[(uint64_t)f] = submissions; return make_vkQueueSubmit(q, n, s, f); }
static VkResult hand_vkQueueSubmit2(VkQueue q, uint32_t n, const VkSubmitInfo2* s, VkFence f) { Lock l; submissions++; if (f) fences[(uint64_t)f] = submissions; return make_vkQueueSubmit2(q, n, s, f); }
// A wait in short ones: another thread may have to say first what this one waits for.
template<class F> static VkResult slices(uint64_t time, F wait) {
  double end = now() + time * 1e-9; uint64_t some = 2000000;
  for (;;) {
    double left = end - now(); uint64_t one = std::min<uint64_t>(time, left > some * 1e-9 ? some : left > 0 ? (uint64_t)(left * 1e9) : 0); VkResult r = wait(one);
    if (r != VK_TIMEOUT || now() >= end) return r;
    std::this_thread::sleep_for(std::chrono::microseconds(300)); some = std::min<uint64_t>(some * 2, 50000000);
  }
}
static VkResult hand_vkWaitSemaphores(VkDevice d, const VkSemaphoreWaitInfo* i, uint64_t t) { return slices(t, [&](uint64_t some) { return make_vkWaitSemaphores(d, i, some); }); }
static VkResult hand_vkWaitForFences(VkDevice d, uint32_t n, const VkFence* f, VkBool32 all, uint64_t t) {
  VkResult r = slices(t, [&](uint64_t some) { return make_vkWaitForFences(d, n, f, all, some); }); Lock l; if (r == VK_SUCCESS && (all || n == 1)) for (uint32_t k = 0; k < n; k++) over(fences[(uint64_t)f[k]]); return r;
}
static VkResult hand_vkGetFenceStatus(VkDevice d, VkFence f) { Lock l; VkResult r = make_vkGetFenceStatus(d, f); if (r == VK_SUCCESS) over(fences[(uint64_t)f]); return r; }
// A queue may stand until this program signals a semaphore, which another thread does: then waiting for the whole queue is
// waiting in slices for a fence behind everything in it, and only then the call itself.
static std::vector<std::pair<uint64_t, VkQueue>> queues; static bool timelines = false;
static void queueOf(VkDevice d, VkQueue q) { for (auto& p : queues) if (p.first == (uint64_t)d && p.second == q) return; queues.push_back({(uint64_t)d, q}); }
// Private data is mostly read slot after slot, and every read waits for its answer. So the driver is asked for the object's
// next slots in the same message, each with a call of its own; any other call made here forgets what they gave.
static std::vector<std::pair<VkDevice, VkPrivateDataSlot>> slots;
static VkResult hand_vkCreatePrivateDataSlot(VkDevice d, const VkPrivateDataSlotCreateInfo* i, const VkAllocationCallbacks* c, VkPrivateDataSlot* s) {
  Lock l; VkResult r = make_vkCreatePrivateDataSlot(d, i, c, s); if (r == VK_SUCCESS) slots.push_back({d, *s}); return r;
}
static void hand_vkDestroyPrivateDataSlot(VkDevice d, VkPrivateDataSlot s, const VkAllocationCallbacks* c) {
  Lock l; make_vkDestroyPrivateDataSlot(d, s, c); auto k = std::find(slots.begin(), slots.end(), std::make_pair(d, s)); if (k != slots.end()) slots.erase(k);
}
static void hand_vkGetPrivateData(VkDevice d, VkObjectType t, uint64_t o, VkPrivateDataSlot s, uint64_t* data) {
  Lock l; if (strict) { make_vkGetPrivateData(d, t, o, s, data); return; }
  for (Ahead& a : ahead) if (a.d == d && a.t == t && a.o == o && a.s == s) { *data = a.v; return; }
  ahead.assign(1, {d, t, o, s, *data}); auto k = std::find(slots.begin(), slots.end(), std::make_pair(d, s));
  for (size_t n = 1; k != slots.end() && ++k != slots.end() && k->first == d && n < 64; n++) ahead.push_back({d, t, o, k->second, *data});
  looking = true; for (Ahead& a : ahead) { Call c(F_vkGetPrivateData, false); c.handle((uint64_t)d); c.plain(t); c.handle(o); c.handle((uint64_t)a.s); c.arg(items(writer, &a.v, 1, 1)); c.put(); }
  flush(); looking = false; *data = ahead[0].v;
}
static void hand_vkGetDeviceQueue(VkDevice d, uint32_t f, uint32_t i, VkQueue* q) { Lock l; make_vkGetDeviceQueue(d, f, i, q); queueOf(d, *q); }
static void hand_vkGetDeviceQueue2(VkDevice d, const VkDeviceQueueInfo2* i, VkQueue* q) { Lock l; make_vkGetDeviceQueue2(d, i, q); if (*q) queueOf(d, *q); }
static VkResult hand_vkCreateSemaphore(VkDevice d, const VkSemaphoreCreateInfo* i, const VkAllocationCallbacks* c, VkSemaphore* s) {
  for (auto* p = (const VkBaseInStructure*)i->pNext; p; p = p->pNext) if (p->sType == VK_STRUCTURE_TYPE_SEMAPHORE_TYPE_CREATE_INFO && ((const VkSemaphoreTypeCreateInfo*)p)->semaphoreType == VK_SEMAPHORE_TYPE_TIMELINE) timelines = true;
  return make_vkCreateSemaphore(d, i, c, s);
}
static void drain(VkDevice d, VkQueue q) {
  VkFenceCreateInfo i{VK_STRUCTURE_TYPE_FENCE_CREATE_INFO, nullptr, 0}; VkFence f; if (!timelines || make_vkCreateFence(d, &i, nullptr, &f) != VK_SUCCESS) return;
  if (make_vkQueueSubmit(q, 0, nullptr, f) == VK_SUCCESS) slices(~0ull, [&](uint64_t some) { return make_vkWaitForFences(d, 1, &f, VK_TRUE, some); }); make_vkDestroyFence(d, f, nullptr);
}
static VkResult hand_vkQueueWaitIdle(VkQueue q) { std::vector<std::pair<uint64_t, VkQueue>> v; { Lock l; v = queues; } for (auto& p : v) if (p.second == q) drain((VkDevice)p.first, q); Lock l; VkResult r = make_vkQueueWaitIdle(q); if (r == VK_SUCCESS) over(submissions); return r; }
static VkResult hand_vkDeviceWaitIdle(VkDevice d) { std::vector<std::pair<uint64_t, VkQueue>> v; { Lock l; v = queues; } for (auto& p : v) if (p.first == (uint64_t)d) drain(d, p.second); Lock l; VkResult r = make_vkDeviceWaitIdle(d); if (r == VK_SUCCESS) over(submissions); return r; }

// The size of what an update template reads is in the template, a command buffer's level in its allocation.
struct Template { size_t size = 0; std::vector<VkDescriptorUpdateTemplateEntry> entries; };
static std::unordered_map<uint64_t, Template> templates;
static std::unordered_map<uint64_t, bool> secondaries;
static VkResult hand_vkCreateDescriptorUpdateTemplate(VkDevice d, const VkDescriptorUpdateTemplateCreateInfo* i, const VkAllocationCallbacks* c, VkDescriptorUpdateTemplate* t) {
  Lock l; VkResult r = make_vkCreateDescriptorUpdateTemplate(d, i, c, t); if (r != VK_SUCCESS) return r;
  size_t n = 0; for (uint32_t k = 0; k < i->descriptorUpdateEntryCount; k++) {
    const VkDescriptorUpdateTemplateEntry& e = i->pDescriptorUpdateEntries[k]; size_t one = e.descriptorType == VK_DESCRIPTOR_TYPE_INLINE_UNIFORM_BLOCK ? e.descriptorCount : isTexel(e.descriptorType) ? 8 : 24;
    if (e.descriptorCount) n = std::max(n, e.offset + (e.descriptorType == VK_DESCRIPTOR_TYPE_INLINE_UNIFORM_BLOCK ? 0 : (e.descriptorCount - 1) * e.stride) + one);
  }
  templates[(uint64_t)*t] = {n, {i->pDescriptorUpdateEntries, i->pDescriptorUpdateEntries + i->descriptorUpdateEntryCount}}; return r;
}
static void hand_vkUpdateDescriptorSetWithTemplate(VkDevice d, VkDescriptorSet s, VkDescriptorUpdateTemplate t, const void* data) {
  Lock l; Call c(F_vkUpdateDescriptorSetWithTemplate, false); c.handle((uint64_t)d); c.handle((uint64_t)s); c.handle((uint64_t)t); const Template& p = templates[(uint64_t)t]; uint64_t at = bytes(writer, data, p.size, 0); c.arg(at); at -= board.room;
  for (const VkDescriptorUpdateTemplateEntry& e : p.entries) if (e.descriptorType != VK_DESCRIPTOR_TYPE_INLINE_UNIFORM_BLOCK) for (uint32_t k = 0; k < e.descriptorCount; k++) {
    uint64_t v[2], o = e.offset + k * e.stride; memcpy(v, (const uint8_t*)data + o, isImage(e.descriptorType) ? 16 : 8); writer.handle(at + o, v[0]); if (isImage(e.descriptorType)) writer.handle(at + o + 8, v[1]);
  }
  c.later();
}
static VkResult hand_vkAllocateCommandBuffers(VkDevice d, const VkCommandBufferAllocateInfo* a, VkCommandBuffer* b) {
  Lock l; VkResult r = make_vkAllocateCommandBuffers(d, a, b); if (r == VK_SUCCESS) for (uint32_t k = 0; k < a->commandBufferCount; k++) secondaries[(uint64_t)b[k]] = a->level == VK_COMMAND_BUFFER_LEVEL_SECONDARY; return r;
}
static VkResult hand_vkBeginCommandBuffer(VkCommandBuffer b, const VkCommandBufferBeginInfo* i) { Lock l; writer.secondary = secondaries[(uint64_t)b]; return make_vkBeginCommandBuffer(b, i); }
struct Report { ~Report() { if (board.fd >= 0 && !writer.records.empty()) flush(); if (loud) fprintf(stderr, "vulkan_remote: %llu messages, %llu bytes there, %llu back, %llu asked again\n", (unsigned long long)board.messages, (unsigned long long)board.sent, (unsigned long long)board.got, (unsigned long long)board.again); } } report;
