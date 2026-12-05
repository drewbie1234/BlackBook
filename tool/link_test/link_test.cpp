// Two mGBA libretro cores in one process, joined by the Black Book link extension over a simulated network
// with configurable one-way latency. Runs the link test ROMs and checks every transferred value.
// Build/run: tool/link_test/run.sh <mgba_libretro.so>
#include "libretro.h"
#include <dlfcn.h>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdio>
#include <cstring>
#include <deque>
#include <mutex>
#include <string>
#include <thread>
#include <vector>
static std::initializer_list<int> LATS = {0, 15, 40};
static int ONLY = getenv("BBL_ONLY") ? atoi(getenv("BBL_ONLY")) : -1;
using clk = std::chrono::steady_clock;
typedef void (*tx_fn)(const uint8_t*, size_t, void*);
struct Core {
  void* h;
  void (*init)(); void (*deinit)(); bool (*load)(const retro_game_info*); void (*unload)(); void (*run)();
  void* (*mem)(unsigned); void (*set_env)(retro_environment_t); void (*set_video)(retro_video_refresh_t);
  void (*set_audio)(retro_audio_sample_t); void (*set_audio_b)(retro_audio_sample_batch_t); void (*set_poll)(retro_input_poll_t); void (*set_state)(retro_input_state_t);
  int (*attach)(int, tx_fn, void*); void (*detach)(); void (*rx)(const uint8_t*, size_t); int (*gate)(int); void (*stats)(int*);
  uint16_t keys = 0;
};
static Core C[2];
template <int I> int16_t inState(unsigned port, unsigned dev, unsigned, unsigned id) {
  if (port || dev != RETRO_DEVICE_JOYPAD) return 0;
  if (id == RETRO_DEVICE_ID_JOYPAD_MASK) return C[I].keys;
  return (C[I].keys >> id) & 1;
}
static bool env(unsigned cmd, void* data) {
  if (cmd == RETRO_ENVIRONMENT_SET_PIXEL_FORMAT) return true;
  if (cmd == RETRO_ENVIRONMENT_GET_VARIABLE) { auto v = (retro_variable*)data; if (!strcmp(v->key, "mgba_skip_bios")) { v->value = "ON"; return true; } return false; }
  if (cmd == RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY || cmd == RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY) { *(const char**)data = "/tmp"; return true; }
  return false;
}
static void vid(const void*, unsigned, unsigned, size_t) {}
static void aud(int16_t, int16_t) {}
static size_t audb(const int16_t*, size_t n) { return n; }
static void poll() {}
template <class T> void S(Core& c, T& f, const char* n) { f = (T)dlsym(c.h, n); if (!f) { printf("missing %s\n", n); exit(2); } }
static void open(int i, const char* so) {
  std::string p = "/tmp/bblink_core" + std::to_string(i) + ".so";
  std::string cmd = "rm -f " + p + " && cp " + std::string(so) + " " + p; if (system(cmd.c_str())) exit(2);
  Core& c = C[i]; c.h = dlopen(p.c_str(), RTLD_NOW | RTLD_LOCAL); if (!c.h) { printf("%s\n", dlerror()); exit(2); }
  S(c, c.init, "retro_init"); S(c, c.deinit, "retro_deinit"); S(c, c.load, "retro_load_game"); S(c, c.unload, "retro_unload_game");
  S(c, c.run, "retro_run"); S(c, c.mem, "retro_get_memory_data"); S(c, c.set_env, "retro_set_environment"); S(c, c.set_video, "retro_set_video_refresh");
  S(c, c.set_audio, "retro_set_audio_sample"); S(c, c.set_audio_b, "retro_set_audio_sample_batch"); S(c, c.set_poll, "retro_set_input_poll"); S(c, c.set_state, "retro_set_input_state");
  S(c, c.attach, "bblink_attach"); S(c, c.detach, "bblink_detach"); S(c, c.rx, "bblink_rx"); S(c, c.gate, "bblink_gate"); S(c, c.stats, "bblink_stats");
  c.set_env(env); c.set_video(vid); c.set_audio(aud); c.set_audio_b(audb); c.set_poll(poll); c.set_state(i ? inState<1> : inState<0>);
  c.init();
}
// Simulated network: each message is delivered to the other core after `lat` ms.
struct Net {
  std::mutex mx; std::condition_variable cv; bool stop = false; int lat = 0; std::atomic<long> sent{0};
  struct M { clk::time_point at; int to; std::vector<uint8_t> b; };
  std::deque<M> q; std::thread th;
  void start() { th = std::thread([this] { std::unique_lock<std::mutex> g(mx); while (!stop) {
    if (q.empty()) { cv.wait_for(g, std::chrono::milliseconds(2)); continue; }
    auto m = q.front(); if (m.at > clk::now()) { cv.wait_until(g, m.at); continue; }
    q.pop_front(); g.unlock(); C[m.to].rx(m.b.data(), m.b.size()); g.lock(); } }); }
  void end() { { std::lock_guard<std::mutex> g(mx); stop = true; } cv.notify_all(); th.join(); }
} net;
static bool silent = false;
template <int I> void tx(const uint8_t* d, size_t n, void*) {
  net.sent++; if (silent) return;
  std::lock_guard<std::mutex> g(net.mx); net.q.push_back({clk::now() + std::chrono::milliseconds(net.lat), 1 - I, std::vector<uint8_t>(d, d + n)}); net.cv.notify_all();
}
static int fails = 0;
#define CHECK(c, ...) do { if (c) { printf("PASS "); } else { printf("FAIL "); fails++; } printf(__VA_ARGS__); printf("\n"); } while (0)
static std::vector<uint8_t> rom(const char* p) { FILE* f = fopen(p, "rb"); std::vector<uint8_t> b; if (!f) { printf("no %s\n", p); exit(2); } int ch; while ((ch = fgetc(f)) != EOF) b.push_back(ch); fclose(f); return b; }
static bool done(int i, bool gba) { auto m = (uint8_t*)C[i].mem(RETRO_MEMORY_SYSTEM_RAM); if (!m) return false; return gba ? (m[0x800] == 0x55 && m[0x801] == 0xAA) : m[0xFF] == 0xAA; }
// Runs both cores on their own threads until both ROMs report done or `secs` pass.
static double session(const char* path, bool gba, int lat, int secs, int* frames) {
  auto b = rom(path); net.lat = lat; net.q.clear();
  for (int i = 0; i < 2; i++) { retro_game_info gi{path, b.data(), b.size(), nullptr}; C[i].keys = i == 0 ? (1 << RETRO_DEVICE_ID_JOYPAD_A) : 0; if (!C[i].load(&gi)) { printf("load fail\n"); exit(2); } }
  C[0].attach(0, tx<0>, nullptr); C[1].attach(1, tx<1>, nullptr);
  net.start();
  auto t0 = clk::now(); std::atomic<bool> stop{false};
  std::thread th[2];
  // Same loop as the app (android/app/src/main/cpp/jni_bridge.cpp): 60 fps pacing, link gate before each frame,
  // no frame wait while behind the other phone.
  for (int i = 0; i < 2; i++) th[i] = std::thread([&, i] { int n = 0; auto next = clk::now();
    while (!stop) {
      if (!C[i].gate(8)) { next = clk::now(); continue; }
      C[i].run(); n++; if (n == 30) C[i].keys = 0;
      if (std::chrono::duration<double>(clk::now() - t0).count() > secs) break;
      int st[6]; C[i].stats(st); if (st[3] < -2) { next = clk::now(); continue; }
      next += std::chrono::microseconds(16743); auto now = clk::now();
      if (next > now) std::this_thread::sleep_until(next); else if (now - next > std::chrono::milliseconds(100)) next = now; }
    frames[i] = n; });
  int last = -1;
  while (!(done(0, gba) && done(1, gba)) && std::chrono::duration<double>(clk::now() - t0).count() < secs) {
    std::this_thread::sleep_for(std::chrono::milliseconds(20));
    int sec = (int)std::chrono::duration<double>(clk::now() - t0).count();
    if (sec != last && getenv("BBL_TRACE")) { last = sec; int a[6], b2[6]; C[0].stats(a); C[1].stats(b2);
      printf("  t=%ds xfers %d/%d timeouts %d/%d ahead %d/%d\n", sec, a[1], b2[1], a[2], b2[2], a[3], b2[3]); }
  }
  double t = std::chrono::duration<double>(clk::now() - t0).count();
  stop = true; th[0].join(); th[1].join(); net.end(); net.stop = false;
  return t;
}
static void stats(const char* tag) { for (int i = 0; i < 2; i++) { int s[6]; C[i].stats(s); printf("  %s core%d: rtt %d ms, transfers %d, timeouts %d, ahead %d\n", tag, i, s[0], s[1], s[2], s[3]); } }
int main(int argc, char** argv) {
  setvbuf(stdout, nullptr, _IONBF, 0);
  if (argc < 4) { printf("usage: link_test core.so bblink.gb gba_link.gba\n"); return 2; }
  open(0, argv[1]); open(1, argv[1]);
  for (int lat : LATS) {
    if (ONLY >= 0 && lat != ONLY) continue;
    int f[2]; double t = session(argv[2], false, lat, getenv("BBL_SECS") ? atoi(getenv("BBL_SECS")) : 120, f);
    auto a = (uint8_t*)C[0].mem(RETRO_MEMORY_SYSTEM_RAM), b = (uint8_t*)C[1].mem(RETRO_MEMORY_SYSTEM_RAM);
    int bad = 0; for (int i = 0; i < 256; i++) { if (a[0x100 + i] != ((i + 0x40) & 0xFF)) bad++; if (b[0x100 + i] != i) bad++; }
    CHECK(done(0, false) && done(1, false) && !bad, "GB serial, 256 bytes each way, %d ms one-way latency: %.1f s, %d bad, frames %d/%d", lat, t, bad, f[0], f[1]);
    stats("GB");
    for (int i = 0; i < 2; i++) { C[i].detach(); C[i].unload(); }
  }
  for (int lat : LATS) {
    if (ONLY >= 0 && lat != ONLY) continue;
    int f[2]; double t = session(argv[3], true, lat, getenv("BBL_SECS") ? atoi(getenv("BBL_SECS")) : 180, f);
    auto a = (uint8_t*)C[0].mem(RETRO_MEMORY_SYSTEM_RAM), b = (uint8_t*)C[1].mem(RETRO_MEMORY_SYSTEM_RAM);
    int bad1 = 0, bad2 = 0;
    for (int i = 0; i < 256; i++) { uint16_t pa, pb; memcpy(&pa, a + 2 * i, 2); memcpy(&pb, b + 2 * i, 2); if (pa != 0x2000 + i) bad1++; if (pb != 0x1000 + i) bad1++; }
    for (int i = 0; i < 64; i++) { uint32_t pa, pb; memcpy(&pa, a + 0x400 + 4 * i, 4); memcpy(&pb, b + 0x400 + 4 * i, 4); if (pa != 0x5EE00000u + i) bad2++; if (pb != 0xABC00000u + i) bad2++; }
    CHECK(done(0, true) && done(1, true) && !bad1, "GBA multiplayer, 256 x 16-bit each way, %d ms latency: %.1f s, %d bad, frames %d/%d", lat, t, bad1, f[0], f[1]);
    CHECK(done(0, true) && done(1, true) && !bad2, "GBA normal 32-bit, 64 words each way, %d ms latency: %d bad", lat, bad2);
    stats("GBA");
    for (int i = 0; i < 2; i++) { C[i].detach(); C[i].unload(); }
  }
  { // other phone gone: the clock owner must not hang
    auto b = rom(argv[2]); retro_game_info gi{argv[2], b.data(), b.size(), nullptr}; C[0].keys = 1 << RETRO_DEVICE_ID_JOYPAD_A; C[0].load(&gi);
    silent = true; C[0].attach(0, tx<0>, nullptr); auto t0 = clk::now(); int n = 0;
    while (std::chrono::duration<double>(clk::now() - t0).count() < 8 && n < 400) { if (C[0].gate(5)) { C[0].run(); n++; } else { uint8_t bye[16] = {7}; C[0].rx(bye, 16); } }
    int s[6]; C[0].stats(s);
    CHECK(n >= 400, "no partner: game keeps running (%d frames, %d timeouts)", n, s[2]);
    C[0].detach(); C[0].unload(); silent = false;
  }
  printf(fails ? "%d FAILED\n" : "ALL PASS\n", fails);
  _Exit(fails ? 1 : 0);
}
