#include "retro_host.h"
#include "libretro.h"
#include <dlfcn.h>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cstdarg>
#include <string>
#include <vector>
#include <map>
#include <mutex>
#include <chrono>
#include <condition_variable>

namespace {
struct Core {
  void* h = nullptr;
  void (*init)(); void (*deinit)(); void (*get_system_info)(retro_system_info*); void (*get_system_av_info)(retro_system_av_info*);
  void (*set_environment)(retro_environment_t); void (*set_video_refresh)(retro_video_refresh_t); void (*set_audio_sample)(retro_audio_sample_t);
  void (*set_audio_sample_batch)(retro_audio_sample_batch_t); void (*set_input_poll)(retro_input_poll_t); void (*set_input_state)(retro_input_state_t);
  void (*set_controller_port_device)(unsigned, unsigned); void (*reset)(); void (*run)(); size_t (*serialize_size)(); bool (*serialize)(void*, size_t);
  bool (*unserialize)(const void*, size_t); bool (*load_game)(const retro_game_info*); void (*unload_game)(); void* (*get_memory_data)(unsigned); size_t (*get_memory_size)(unsigned);
} C;

struct Opt { std::string key, desc, value; std::vector<std::string> values; };
std::vector<Opt> opts;
bool optsDirty = false;
std::string sysDir, saveDir, infoJson, avJson, optsJson;
retro_pixel_format pixfmt = RETRO_PIXEL_FORMAT_0RGB1555;
std::vector<uint8_t> frame; int fw = 0, fh = 0, fpitch = 0;
uint32_t input[4] = {0, 0, 0, 0};
// v2.23 analogue sticks per port, packed lx | ly << 8 | rx << 16 | ry << 24 (0..255, 128 = centre)
uint32_t analog[4] = {0x80808080u, 0x80808080u, 0x80808080u, 0x80808080u};
unsigned portDev[4] = {1, 1, 1, 1}; // RETRO_DEVICE_JOYPAD
bool gameLoaded = false;
std::vector<uint8_t> romData;

// audio ring (stereo frames)
constexpr size_t RING = 32768;
int16_t ring[RING * 2];
size_t rd = 0, wr = 0;
std::mutex amx;

int (*bl_attach)(int, rh_link_tx, void*) = nullptr; void (*bl_detach)() = nullptr; void (*bl_rx)(const uint8_t*, size_t) = nullptr;
int (*bl_gate)(int) = nullptr; void (*bl_stats)(int*) = nullptr; bool linkOn = false;

// ---- v2.22 frame-input netplay (any deterministic core). Delay-based lockstep: each phone sends its joypad mask
// for frame f + delay; frame f runs only when both masks for f are known. Host = player 1 (port 0), guest = player 2.
// Records are 16 bytes like the link cable: [type][0][0][0][u32 frame][u32 value][u32 extra].
enum { NP_IN = 0x10, NP_SUM = 0x11, NP_PING = 0x12, NP_PONG = 0x13, NP_BYE = 0x14 };
struct NetPlay {
  bool on = false; int role = 0, delay = 4; uint32_t frame = 0;
  std::map<uint32_t, uint64_t> remote, local; // buttons | analogue << 32
  std::map<uint32_t, uint32_t> mySum, theirSum;
  std::mutex mx; std::condition_variable cv;
  rh_link_tx tx = nullptr; void* user = nullptr;
  int rtt = 0, stalls = 0, desync = 0, bye = 0; long long lastIn = 0;
  int bad = 0;
  bool fresh = false, prime = false; // re-power before the first netplay frame
  bool used = false; // this game session ran netplay: never write its battery save
  uint64_t run[4] = {0, 0, 0, 0};
} NP;
// out of sync = two state checks in a row disagree (one odd check can be a core settling after power-on)
void npCheck(bool same) { NP.bad = same ? 0 : NP.bad + 1; if (NP.bad >= 2) NP.desync = 1; }
long long nowMs() { return std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now().time_since_epoch()).count(); }
void npSend(int t, uint32_t f, uint32_t v, uint32_t x = 0) {
  if (!NP.tx) return; uint8_t b[16] = {(uint8_t)t, 0, 0, 0}; memcpy(b + 4, &f, 4); memcpy(b + 8, &v, 4); memcpy(b + 12, &x, 4); NP.tx(b, 16, NP.user);
}
uint32_t crc32(const uint8_t* d, size_t n) { uint32_t c = 0xFFFFFFFF; for (size_t i = 0; i < n; i++) { c ^= d[i]; for (int k = 0; k < 8; k++) c = (c >> 1) ^ (0xEDB88320 & (0 - (c & 1))); } return ~c; }

std::string esc(const std::string& s) { std::string o; for (char c : s) { if (c == '"' || c == '\\') { o += '\\'; o += c; } else if ((unsigned char)c < 0x20) { o += ' '; } else o += c; } return o; }

void logcb(enum retro_log_level, const char* fmt, ...) { va_list a; va_start(a, fmt); vfprintf(stderr, fmt, a); va_end(a); }

bool env(unsigned cmd, void* data) {
  switch (cmd) {
    case RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY: *(const char**)data = sysDir.c_str(); return true;
    case RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY: *(const char**)data = saveDir.c_str(); return true;
    case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT: { auto f = *(retro_pixel_format*)data; if (f > RETRO_PIXEL_FORMAT_RGB565) return false; pixfmt = f; return true; }
    case RETRO_ENVIRONMENT_GET_CAN_DUPE: *(bool*)data = true; return true;
    case RETRO_ENVIRONMENT_GET_INPUT_BITMASKS: return true;
    case RETRO_ENVIRONMENT_GET_LOG_INTERFACE: ((retro_log_callback*)data)->log = logcb; return true;
    case RETRO_ENVIRONMENT_GET_CORE_OPTIONS_VERSION: return false; // use the simple SET_VARIABLES form
    case RETRO_ENVIRONMENT_SET_VARIABLES: {
      opts.clear();
      for (auto v = (const retro_variable*)data; v && v->key; v++) {
        Opt o; o.key = v->key; std::string s = v->value ? v->value : "";
        auto semi = s.find("; "); o.desc = semi == std::string::npos ? s : s.substr(0, semi);
        std::string rest = semi == std::string::npos ? "" : s.substr(semi + 2);
        size_t p = 0; while (p <= rest.size()) { auto q = rest.find('|', p); o.values.push_back(rest.substr(p, q == std::string::npos ? std::string::npos : q - p)); if (q == std::string::npos) break; p = q + 1; }
        o.value = o.values.empty() ? "" : o.values[0];
        opts.push_back(o);
      }
      return true;
    }
    case RETRO_ENVIRONMENT_GET_VARIABLE: {
      auto v = (retro_variable*)data;
      for (auto& o : opts) if (o.key == v->key) { v->value = o.value.c_str(); return true; }
      v->value = nullptr; return false;
    }
    case RETRO_ENVIRONMENT_GET_VARIABLE_UPDATE: *(bool*)data = optsDirty; optsDirty = false; return true;
    case RETRO_ENVIRONMENT_SET_SYSTEM_AV_INFO: case RETRO_ENVIRONMENT_SET_GEOMETRY: return true;
    case RETRO_ENVIRONMENT_SET_INPUT_DESCRIPTORS: case RETRO_ENVIRONMENT_SET_MEMORY_MAPS: case RETRO_ENVIRONMENT_SET_SUPPORT_ACHIEVEMENTS:
    case RETRO_ENVIRONMENT_SET_CONTROLLER_INFO: case RETRO_ENVIRONMENT_SET_SUBSYSTEM_INFO: return true;
    default: return false;
  }
}

void video(const void* d, unsigned w, unsigned h, size_t pitch) {
  if (!d) return; // dupe: keep last frame
  fw = (int)w; fh = (int)h; fpitch = (int)pitch;
  frame.resize(pitch * h);
  memcpy(frame.data(), d, pitch * h);
}

size_t pushAudio(const int16_t* d, size_t frames) {
  std::lock_guard<std::mutex> g(amx);
  for (size_t i = 0; i < frames; i++) {
    size_t n = (wr + 1) % RING; if (n == rd) rd = (rd + 1) % RING; // overwrite oldest when full
    ring[wr * 2] = d[i * 2]; ring[wr * 2 + 1] = d[i * 2 + 1]; wr = n;
  }
  return frames;
}
void audio1(int16_t l, int16_t r) { int16_t s[2] = {l, r}; pushAudio(s, 1); }
size_t audioBatch(const int16_t* d, size_t frames) { return pushAudio(d, frames); }
void inPoll() {}
int16_t inState(unsigned port, unsigned dev, unsigned index, unsigned id) {
  if (port > 3) return 0;
  if (dev == RETRO_DEVICE_ANALOG) {
    if (index > 1 || id > 1) return 0;
    uint32_t a = NP.on ? (uint32_t)(NP.run[port] >> 32) : analog[port];
    int v = ((a >> (index * 16 + id * 8)) & 255) - 128; return (int16_t)(v < -127 ? -32768 : v * 258);
  }
  if (dev != RETRO_DEVICE_JOYPAD) return 0;
  uint32_t m = NP.on ? (uint32_t)NP.run[port] : input[port];
  if (id == RETRO_DEVICE_ID_JOYPAD_MASK) return (int16_t)m;
  return (m >> id) & 1;
}

template <class T> bool sym(T& f, const char* n) { f = (T)dlsym(C.h, n); return f != nullptr; }

bool readFile(const char* p, std::vector<uint8_t>& out) {
  FILE* f = fopen(p, "rb"); if (!f) return false;
  fseek(f, 0, SEEK_END); long n = ftell(f); fseek(f, 0, SEEK_SET);
  out.resize(n > 0 ? (size_t)n : 0); bool ok = n <= 0 || fread(out.data(), 1, (size_t)n, f) == (size_t)n; fclose(f); return ok;
}
bool writeFile(const char* p, const void* d, size_t n) {
  std::string tmp = std::string(p) + ".tmp";
  FILE* f = fopen(tmp.c_str(), "wb"); if (!f) return false;
  bool ok = fwrite(d, 1, n, f) == n; ok = fclose(f) == 0 && ok;
  return ok && rename(tmp.c_str(), p) == 0; // atomic replace: a crash never leaves a half-written save
}
}  // namespace

extern "C" {
static std::string corePath;
int rh_load_core(const char* path) {
  if (C.h && corePath == path) return 0;
  if (C.h) { rh_unload(); C.deinit(); dlclose(C.h); C = Core(); opts.clear(); } // switching cores
  corePath = path;
  C.h = dlopen(path, RTLD_NOW | RTLD_LOCAL);
  if (!C.h) { fprintf(stderr, "dlopen: %s\n", dlerror()); return 1; }
  bool ok = sym(C.init, "retro_init") && sym(C.deinit, "retro_deinit") && sym(C.get_system_info, "retro_get_system_info") && sym(C.get_system_av_info, "retro_get_system_av_info") &&
            sym(C.set_environment, "retro_set_environment") && sym(C.set_video_refresh, "retro_set_video_refresh") && sym(C.set_audio_sample, "retro_set_audio_sample") &&
            sym(C.set_audio_sample_batch, "retro_set_audio_sample_batch") && sym(C.set_input_poll, "retro_set_input_poll") && sym(C.set_input_state, "retro_set_input_state") &&
            sym(C.set_controller_port_device, "retro_set_controller_port_device") && sym(C.reset, "retro_reset") && sym(C.run, "retro_run") &&
            sym(C.serialize_size, "retro_serialize_size") && sym(C.serialize, "retro_serialize") && sym(C.unserialize, "retro_unserialize") &&
            sym(C.load_game, "retro_load_game") && sym(C.unload_game, "retro_unload_game") && sym(C.get_memory_data, "retro_get_memory_data") && sym(C.get_memory_size, "retro_get_memory_size");
  if (!ok) { dlclose(C.h); C = Core(); corePath.clear(); return 2; }
  bl_attach = (int (*)(int, rh_link_tx, void*))dlsym(C.h, "bblink_attach"); bl_detach = (void (*)())dlsym(C.h, "bblink_detach");
  bl_rx = (void (*)(const uint8_t*, size_t))dlsym(C.h, "bblink_rx"); bl_gate = (int (*)(int))dlsym(C.h, "bblink_gate"); bl_stats = (void (*)(int*))dlsym(C.h, "bblink_stats");
  if (!(bl_attach && bl_detach && bl_rx && bl_gate && bl_stats)) bl_attach = nullptr;
  C.set_environment(env);
  C.init();
  C.set_video_refresh(video); C.set_audio_sample(audio1); C.set_audio_sample_batch(audioBatch); C.set_input_poll(inPoll); C.set_input_state(inState);
  retro_system_info si{}; C.get_system_info(&si);
  infoJson = std::string("{\"name\":\"") + esc(si.library_name ? si.library_name : "") + "\",\"version\":\"" + esc(si.library_version ? si.library_version : "") +
             "\",\"extensions\":\"" + esc(si.valid_extensions ? si.valid_extensions : "") + "\",\"needFullpath\":" + (si.need_fullpath ? "true" : "false") + "}";
  return 0;
}

const char* rh_core_info_json() { return infoJson.c_str(); }

int rh_load_game(const char* rom, const char* sys, const char* save) {
  if (!C.h) return 1;
  sysDir = sys ? sys : ""; saveDir = save ? save : "";
  retro_system_info si{}; C.get_system_info(&si);
  retro_game_info gi{}; gi.path = rom;
  if (!si.need_fullpath) { if (!readFile(rom, romData)) return 2; gi.data = romData.data(); gi.size = romData.size(); }
  if (!C.load_game(&gi)) return 3;
  gameLoaded = true; NP.used = false;
  for (unsigned p = 0; p < 2; p++) C.set_controller_port_device(p, portDev[p]);
  retro_system_av_info av{}; C.get_system_av_info(&av);
  float aspect = av.geometry.aspect_ratio > 0 ? av.geometry.aspect_ratio : (float)av.geometry.base_width / (float)av.geometry.base_height;
  char b[256]; snprintf(b, sizeof b, "{\"width\":%u,\"height\":%u,\"aspect\":%.5f,\"fps\":%.4f,\"sampleRate\":%.1f}", av.geometry.base_width, av.geometry.base_height, aspect, av.timing.fps, av.timing.sample_rate);
  avJson = b;
  { std::lock_guard<std::mutex> g(amx); rd = wr = 0; }
  return 0;
}

const char* rh_av_info_json() { return avJson.c_str(); }
void rh_unload() { rh_link_detach(); if (gameLoaded) { C.unload_game(); gameLoaded = false; } romData.clear(); frame.clear(); fw = fh = 0; }
void rh_reset() { if (gameLoaded) C.reset(); }
void rh_run_frame() { if (gameLoaded) C.run(); }
const void* rh_frame(int* w, int* h, int* pitch, int* fmt) { *w = fw; *h = fh; *pitch = fpitch; *fmt = (int)pixfmt; return frame.empty() ? nullptr : frame.data(); }

size_t rh_audio_available() { std::lock_guard<std::mutex> g(amx); return (wr + RING - rd) % RING; }
size_t rh_audio_read(int16_t* dst, size_t max) {
  std::lock_guard<std::mutex> g(amx);
  size_t n = 0;
  while (n < max && rd != wr) { dst[n * 2] = ring[rd * 2]; dst[n * 2 + 1] = ring[rd * 2 + 1]; rd = (rd + 1) % RING; n++; }
  return n;
}

void rh_set_input(unsigned port, uint32_t mask) { if (port < 4) input[port] = mask; }
void rh_set_analog(unsigned port, uint32_t packed) { if (port < 4) analog[port] = packed; }
void rh_set_port_device(unsigned port, unsigned dev) { if (port < 4) { portDev[port] = dev; if (gameLoaded && port < 2) C.set_controller_port_device(port, dev); } }

size_t rh_sram_size() { return gameLoaded ? C.get_memory_size(RETRO_MEMORY_SAVE_RAM) : 0; }
int rh_sram_save(const char* path) {
  if (NP.used) return 1; // a netplay session started from an empty save: keep the player's real save untouched
  size_t n = rh_sram_size(); void* d = n ? C.get_memory_data(RETRO_MEMORY_SAVE_RAM) : nullptr;
  if (!d) return 1;
  return writeFile(path, d, n) ? 0 : 2;
}
int rh_sram_load(const char* path) {
  size_t n = rh_sram_size(); void* d = n ? C.get_memory_data(RETRO_MEMORY_SAVE_RAM) : nullptr;
  if (!d) return 2;
  std::vector<uint8_t> b; if (!readFile(path, b)) return 1;
  memcpy(d, b.data(), b.size() < n ? b.size() : n);
  return 0;
}
int rh_state_save(const char* path) {
  if (!gameLoaded) return 1;
  size_t n = C.serialize_size(); std::vector<uint8_t> b(n);
  if (!n || !C.serialize(b.data(), n)) return 2;
  return writeFile(path, b.data(), n) ? 0 : 3;
}
int rh_state_load(const char* path) {
  if (!gameLoaded) return 1;
  std::vector<uint8_t> b; if (!readFile(path, b)) return 2;
  return C.unserialize(b.data(), b.size()) ? 0 : 3;
}

const char* rh_options_json() {
  optsJson = "[";
  for (size_t i = 0; i < opts.size(); i++) {
    auto& o = opts[i];
    optsJson += std::string(i ? "," : "") + "{\"key\":\"" + esc(o.key) + "\",\"desc\":\"" + esc(o.desc) + "\",\"value\":\"" + esc(o.value) + "\",\"values\":[";
    for (size_t j = 0; j < o.values.size(); j++) optsJson += std::string(j ? "," : "") + "\"" + esc(o.values[j]) + "\"";
    optsJson += "]}";
  }
  optsJson += "]";
  return optsJson.c_str();
}
void rh_set_option(const char* key, const char* value) { for (auto& o : opts) if (o.key == key) { o.value = value; optsDirty = true; } }
int rh_link_supported() { return (bl_attach ? 1 : 0) | (C.serialize_size ? 2 : 0); }
int rh_link_attach(int role, rh_link_tx tx, void* user) { return rh_link_attach_mode(role, 0, tx, user); }
int rh_link_attach_mode(int role, int mode, rh_link_tx tx, void* user) {
  if (!gameLoaded) return 1;
  if (mode == 0) { if (!bl_attach) return 1; int r = bl_attach(role, tx, user); linkOn = r == 0; return r; }
  std::lock_guard<std::mutex> g(NP.mx);
  NP.remote.clear(); NP.local.clear(); NP.mySum.clear(); NP.theirSum.clear();
  NP.role = role ? 1 : 0; NP.frame = 0; NP.tx = tx; NP.user = user; NP.rtt = NP.stalls = NP.desync = NP.bye = NP.bad = 0; NP.lastIn = nowMs();
  // both phones start from power-on with an empty battery save, so the two games are identical
  // the core is re-powered on the emulation thread before the first netplay frame (see rh_link_gate)
  for (auto& o : opts) for (auto* k : {"bsnes_entropy"}) if (o.key == k && o.value != "None") { o.value = "None"; optsDirty = true; NP.prime = true; }
  NP.fresh = true;
  for (int f = 0; f < NP.delay; f++) { NP.local[f] = NP.remote[f] = 0x80808080ull << 32; }
  NP.used = true; NP.on = true;
  return 0;
}
void rh_link_detach() {
  if (linkOn && bl_detach) bl_detach(); linkOn = false;
  if (NP.on) { npSend(NP_BYE, 0, 0); std::lock_guard<std::mutex> g(NP.mx); NP.on = false; NP.tx = nullptr; }
}
void rh_link_rx(const uint8_t* d, size_t n) {
  if (linkOn) { for (size_t i = 0; i + 16 <= n; i += 16) bl_rx(d + i, 16); return; }
  if (!NP.on) return;
  std::lock_guard<std::mutex> g(NP.mx);
  for (size_t i = 0; i + 16 <= n; i += 16) {
    uint32_t f, v, x; memcpy(&f, d + i + 4, 4); memcpy(&v, d + i + 8, 4); memcpy(&x, d + i + 12, 4);
    switch (d[i]) {
      case NP_IN: NP.remote[f] = (uint64_t)v | (uint64_t)x << 32; break;
      case NP_SUM: NP.theirSum[f] = v; if (NP.mySum.count(f)) npCheck(NP.mySum[f] == v); break;
      case NP_PING: npSend(NP_PONG, f, v, x); break;
      case NP_PONG: { long long t0 = ((long long)x << 32) | v; int r = (int)(nowMs() - t0); if (r >= 0 && r < 10000) NP.rtt = NP.rtt ? (NP.rtt * 3 + r) / 4 : r; } break;
      case NP_BYE: NP.bye = 1; break;
    }
  }
  NP.lastIn = nowMs(); NP.cv.notify_all();
}
int rh_link_gate(int ms) {
  if (linkOn) return bl_gate(ms);
  if (!NP.on) return 1;
  std::unique_lock<std::mutex> g(NP.mx);
  if (NP.fresh) {
    // both phones start from power-on with an empty battery save, so the two games are identical.
    // Options that make power-on random (bsnes entropy) are off; one hidden frame lets the core read them.
    NP.fresh = false; g.unlock();
    if (NP.prime) { C.run(); NP.prime = false; }
    size_t n = C.get_memory_size(RETRO_MEMORY_SAVE_RAM); void* sr = n ? C.get_memory_data(RETRO_MEMORY_SAVE_RAM) : nullptr; if (sr) memset(sr, 0, n);
    C.reset(); { std::lock_guard<std::mutex> a(amx); rd = wr = 0; }
    // one throwaway save state: some cores (PCSX ReARMed) fill parts of their first state lazily
    if (C.serialize_size) { size_t n = C.serialize_size(); std::vector<uint8_t> b(n); if (n) C.serialize(b.data(), n); }
    g.lock();
  }
  uint32_t f = NP.frame;
  if (NP.bye) { NP.run[0] = NP.run[1] = NP.run[2] = NP.run[3] = 0x80808080ull << 32; NP.run[NP.role] = (uint64_t)input[0] | (uint64_t)analog[0] << 32; NP.frame++; return 1; } // other phone left: play on alone
  if (!NP.remote.count(f)) {
    NP.stalls++;
    NP.cv.wait_for(g, std::chrono::milliseconds(ms), [&] { return NP.remote.count(f) > 0 || NP.bye; });
    if (!NP.remote.count(f)) return 0;
  }
  // my input for f + delay: the live mask of player 1's controls on this phone
  uint64_t mine = (uint64_t)input[0] | (uint64_t)analog[0] << 32; NP.local[f + NP.delay] = mine; npSend(NP_IN, f + NP.delay, (uint32_t)mine, (uint32_t)(mine >> 32));
  if (f % 30 == 0) { long long t = nowMs(); npSend(NP_PING, f, (uint32_t)t, (uint32_t)(t >> 32)); }
  uint64_t me = NP.local[f], them = NP.remote[f];
  NP.run[NP.role] = me; NP.run[1 - NP.role] = them; NP.run[2] = NP.run[3] = 0x80808080ull << 32;
  NP.local.erase(f); NP.remote.erase(f);
  if (f % 120 == 60 && f > 240 && C.serialize_size) { // from 5 s in: some cores (PCSX) settle a few internal timers after power-on // desync check on the emulator state (not the game file)
    g.unlock(); size_t n = C.serialize_size(); std::vector<uint8_t> b(n); uint32_t c = n && C.serialize(b.data(), n) ? crc32(b.data(), n) : 0; g.lock();
    NP.mySum[f] = c; npSend(NP_SUM, f, c); if (NP.theirSum.count(f)) npCheck(NP.theirSum[f] == c);
    while (NP.mySum.size() > 8) NP.mySum.erase(NP.mySum.begin()); while (NP.theirSum.size() > 8) NP.theirSum.erase(NP.theirSum.begin());
  }
  NP.frame++;
  return 1;
}
void rh_link_stats(int out[6]) {
  for (int i = 0; i < 6; i++) out[i] = 0;
  if (linkOn) { bl_stats(out); return; }
  if (!NP.on) return;
  std::lock_guard<std::mutex> g(NP.mx);
  out[0] = NP.rtt; out[1] = (int)NP.frame; out[2] = NP.stalls; out[3] = NP.desync; out[4] = (int)(nowMs() - NP.lastIn); out[5] = NP.bye;
}
int rh_link_active() { return linkOn ? 1 : (NP.on ? 2 : 0); }
int rh_netplay_used() { return NP.used ? 1 : 0; }
}
