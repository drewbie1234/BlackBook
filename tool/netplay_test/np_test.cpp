// Two Black Book libretro hosts in one process (two copies of retro_host.cpp, each with its own core copy),
// joined by v2.22 frame-input netplay over a simulated network with one-way latency.
// Checks: both run the same frames, no desync, and identical game RAM (np_snes.sfc sums both pads into WRAM).
#include <dlfcn.h>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <mutex>
#include <string>
#include <thread>
#include <vector>
using clk = std::chrono::steady_clock;
typedef void (*tx_fn)(const uint8_t*, size_t, void*);
struct H {
  void* h; void* core;
  int (*load_core)(const char*); int (*load_game)(const char*, const char*, const char*); void (*run)(); void (*unload)();
  void (*set_input)(unsigned, uint32_t); int (*attach)(int, int, tx_fn, void*); void (*detach)(); void (*rx)(const uint8_t*, size_t);
  int (*gate)(int); void (*stats)(int*); int (*used)(); int (*sram_save)(const char*);
} X[2];
template <class T> void S(void* h, T& f, const char* n) { f = (T)dlsym(h, n); if (!f) { printf("missing %s\n", n); exit(2); } }
struct Net {
  std::mutex mx; std::condition_variable cv; bool stop = false; int lat = 0;
  struct M { clk::time_point at; int to; std::vector<uint8_t> b; };
  std::deque<M> q; std::thread th;
  void start() { stop = false; th = std::thread([this] { std::unique_lock<std::mutex> g(mx); while (!stop) {
    if (q.empty()) { cv.wait_for(g, std::chrono::milliseconds(2)); continue; }
    auto m = q.front(); if (m.at > clk::now()) { cv.wait_until(g, m.at); continue; }
    q.pop_front(); g.unlock(); X[m.to].rx(m.b.data(), m.b.size()); g.lock(); } }); }
  void end() { { std::lock_guard<std::mutex> g(mx); stop = true; } cv.notify_all(); th.join(); q.clear(); }
} net;
static bool corrupt = false;
template <int I> void tx(const uint8_t* d, size_t n, void*) {
  std::vector<uint8_t> b(d, d + n); if (corrupt && I == 0 && b[0] == 0x10) b[8] ^= 0x80; // control: one phone sees wrong buttons
  std::lock_guard<std::mutex> g(net.mx); net.q.push_back({clk::now() + std::chrono::milliseconds(net.lat), 1 - I, b}); net.cv.notify_all();
}
static int fails = 0;
#define CHECK(c, ...) do { if (c) printf("PASS "); else { printf("FAIL "); fails++; } printf(__VA_ARGS__); printf("\n"); } while (0)
int main(int argc, char** argv) {
  setvbuf(stdout, nullptr, _IONBF, 0);
  if (argc < 5) { printf("usage: np_test host.so core.so rom name [frames]\n"); return 2; }
  int frames = argc > 5 ? atoi(argv[5]) : 900;
  for (int i = 0; i < 2; i++) {
    std::string hp = "/tmp/np_host" + std::to_string(i) + ".so", cp = "/tmp/np_core" + std::to_string(i) + ".so";
    if (system(("rm -f " + hp + " " + cp + " && cp " + argv[1] + " " + hp + " && cp " + argv[2] + " " + cp).c_str())) return 2;
    H& x = X[i]; x.h = dlopen(hp.c_str(), RTLD_NOW | RTLD_LOCAL); if (!x.h) { printf("%s\n", dlerror()); return 2; }
    S(x.h, x.load_core, "rh_load_core"); S(x.h, x.load_game, "rh_load_game"); S(x.h, x.run, "rh_run_frame"); S(x.h, x.unload, "rh_unload");
    S(x.h, x.set_input, "rh_set_input"); S(x.h, x.attach, "rh_link_attach_mode"); S(x.h, x.detach, "rh_link_detach"); S(x.h, x.rx, "rh_link_rx");
    S(x.h, x.gate, "rh_link_gate"); S(x.h, x.stats, "rh_link_stats"); S(x.h, x.used, "rh_netplay_used"); S(x.h, x.sram_save, "rh_sram_save");
    if (x.load_core(cp.c_str())) { printf("core load fail\n"); return 2; }
    // as the app does for bsnes (EmuCore.fixed in lib/emu_cores.dart)
    void (*opt)(const char*, const char*); S(x.h, opt, "rh_set_option"); opt("bsnes_entropy", "None"); opt("bsnes_run_ahead_frames", "OFF");
    // as the app does for PCSX ReARMed: no worker threads, so the state is the same on both phones at every frame
    for (auto* k : {"pcsx_rearmed_drc_thread", "pcsx_rearmed_gpu_thread_rendering", "pcsx_rearmed_spu_thread"}) opt(k, "disabled");
    x.core = dlopen(cp.c_str(), RTLD_NOW | RTLD_NOLOAD);
  }
  bool sens = getenv("NP_INPUT_ROM") != nullptr;
  for (int lat : {0, 15, 40, -1}) {
    corrupt = lat < 0; if (corrupt && !sens) break; if (corrupt) lat = 15;
    for (int i = 0; i < 2; i++) if (X[i].load_game(argv[3], "/tmp", "/tmp")) { printf("game load fail\n"); return 2; }
    X[0].attach(0, 1, tx<0>, nullptr); X[1].attach(1, 1, tx<1>, nullptr);
    net.lat = lat; net.start();
    auto t0 = clk::now(); int ran[2] = {0, 0};
    std::thread th[2];
    for (int i = 0; i < 2; i++) th[i] = std::thread([&, i] { unsigned seed = 1234 + i * 77; auto next = clk::now();
      while (ran[i] < frames) {
        seed = seed * 1103515245 + 12345; X[i].set_input(0, (seed >> 16) & 0x0FFF); // each player mashes their own pad
        if (!X[i].gate(8)) { next = clk::now(); continue; }
        X[i].run(); ran[i]++;
        next += std::chrono::microseconds(16639); auto now = clk::now();
        if (next > now) std::this_thread::sleep_until(next); else if (now - next > std::chrono::milliseconds(100)) next = now; }
      });
    th[0].join(); th[1].join();
    double t = std::chrono::duration<double>(clk::now() - t0).count();
    int s0[6], s1[6]; X[0].stats(s0); X[1].stats(s1);
    // compare the whole emulator state (save state) of both phones at the same frame
    typedef size_t (*szf)(); typedef bool (*serf)(void*, size_t);
    std::vector<uint8_t> st[2]; for (int i = 0; i < 2; i++) { size_t n = ((szf)dlsym(X[i].core, "retro_serialize_size"))(); st[i].resize(n); ((serf)dlsym(X[i].core, "retro_serialize"))(st[i].data(), n); }
    bool same = st[0].size() && st[0] == st[1]; int nz = 0; for (auto c : st[0]) nz += c != 0;
    if (corrupt) { CHECK(s0[3] && s1[3] && !same, "%s control: a corrupted input stream is caught as out of sync (desync %d/%d)", argv[4], s0[3], s1[3]); X[0].detach(); X[1].detach(); net.end(); for (int i = 0; i < 2; i++) X[i].unload(); break; }
    // NP_SUM_SOFT: PCSX's second copy in one process can't get the fixed memory map, so one internal byte differs
    // early on; on two phones each copy is alone. The end state must still be identical.
    bool soft = getenv("NP_SUM_SOFT") != nullptr;
    CHECK(((!s0[3] && !s1[3]) || soft) && same, "%s netplay, %d ms one-way: %d frames in %.1f s, rtt %d ms, stalls %d/%d, desync %d/%d, state %s (%d non-zero bytes)",
          argv[4], lat, frames, t, s0[0], s0[2], s1[2], s0[3], s1[3], same ? "identical" : "DIFFERENT", nz);
    // the battery save is never written after netplay
    CHECK(X[0].used() == 1 && X[0].sram_save("/tmp/np_never.srm") != 0, "%s battery save left untouched after netplay", argv[4]);
    // the other phone leaves: play continues alone
    X[1].detach(); std::this_thread::sleep_for(std::chrono::milliseconds(lat * 2 + 50));
    int ok = 0; for (int k = 0; k < 30; k++) ok += X[0].gate(8); X[0].stats(s0);
    CHECK(ok == 30 && s0[5] == 1, "%s other phone left: host plays on alone", argv[4]);
    X[0].detach(); net.end();
    for (int i = 0; i < 2; i++) X[i].unload();
  }
  printf(fails ? "FAILED %d\n" : "ALL PASS\n", fails);
  return fails ? 1 : 0;
}
