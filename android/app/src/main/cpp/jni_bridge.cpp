// Android glue for the generic libretro host: emulation thread with frame pacing, ANativeWindow video,
// audio pulled by a Kotlin AudioTrack thread, and thread-safe commands (states, saves, options).
#include "retro_host.h"
#include <jni.h>
#include <android/native_window_jni.h>
#include <android/log.h>
#include <atomic>
#include <condition_variable>
#include <chrono>
#include <cstring>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, "bbemu", __VA_ARGS__)
namespace {
std::mutex coreMx;               // every core call goes through this lock
std::thread loop;
std::atomic<bool> running{false}, paused{false};
std::atomic<int> speed{1};
ANativeWindow* win = nullptr;
double fps = 60.0;
// Link cable outbox: the core's 16-byte link records, taken by a Kotlin thread and sent over Crew Link.
std::mutex outMx; std::condition_variable outCv; std::vector<uint8_t> outbox;
void linkTx(const uint8_t* d, size_t n, void*) { std::lock_guard<std::mutex> g(outMx); outbox.insert(outbox.end(), d, d + n); outCv.notify_all(); }

void blit() {
  int w, h, pitch, fmt; auto src = (const uint8_t*)rh_frame(&w, &h, &pitch, &fmt);
  if (!src || !win || w <= 0) return;
  ANativeWindow_setBuffersGeometry(win, w, h, WINDOW_FORMAT_RGBA_8888);
  ANativeWindow_Buffer b;
  if (ANativeWindow_lock(win, &b, nullptr) != 0) return;
  for (int y = 0; y < h && y < b.height; y++) {
    auto d = (uint32_t*)b.bits + y * b.stride; auto s = src + y * pitch;
    for (int x = 0; x < w && x < b.width; x++) {
      uint32_t r, g, bl;
      if (fmt == 1) { uint32_t v = ((const uint32_t*)s)[x]; r = (v >> 16) & 255; g = (v >> 8) & 255; bl = v & 255; }
      else { uint16_t v = ((const uint16_t*)s)[x];
        if (fmt == 2) { r = (v >> 11) & 31; g = (v >> 5) & 63; bl = v & 31; r = r << 3 | r >> 2; g = g << 2 | g >> 4; bl = bl << 3 | bl >> 2; }
        else { r = (v >> 10) & 31; g = (v >> 5) & 31; bl = v & 31; r = r << 3 | r >> 2; g = g << 3 | g >> 2; bl = bl << 3 | bl >> 2; } }
      d[x] = 0xFF000000u | bl << 16 | g << 8 | r;   // RGBA_8888 in memory order
    }
  }
  ANativeWindow_unlockAndPost(win);
}

void run() {
  using clk = std::chrono::steady_clock;
  auto next = clk::now();
  while (running) {
    if (paused) { std::this_thread::sleep_for(std::chrono::milliseconds(16)); next = clk::now(); continue; }
    int sp = speed.load();
    bool catchUp = false;
    if (rh_link_active()) { // linked: lockstep with the other phone, normal speed only
      std::unique_lock<std::mutex> g(coreMx);
      if (!rh_link_gate(8)) { g.unlock(); next = clk::now(); continue; }
      rh_run_frame(); blit();
      int st[6]; rh_link_stats(st); catchUp = st[3] < -2; // behind the other phone: skip the frame wait
      sp = 1;
    } else { std::lock_guard<std::mutex> g(coreMx); for (int i = 0; i < sp; i++) rh_run_frame(); blit(); }
    if (catchUp) { next = clk::now(); continue; }
    if (sp > 1) { int16_t junk[2048]; while (rh_audio_available() > 4096) rh_audio_read(junk, 1024); } // keep audio near real time
    next += std::chrono::nanoseconds((long long)(1e9 / fps));
    auto now = clk::now();
    if (next > now) std::this_thread::sleep_until(next); else if (now - next > std::chrono::milliseconds(100)) next = now;
  }
}
std::string str(JNIEnv* e, jstring s) { if (!s) return ""; const char* c = e->GetStringUTFChars(s, nullptr); std::string r(c); e->ReleaseStringUTFChars(s, c); return r; }
}

#define FN(name) Java_uk_demo_fix_1it_EmuHost_##name
extern "C" {
JNIEXPORT jstring JNICALL FN(nLoadCore)(JNIEnv* e, jclass, jstring so) {
  std::lock_guard<std::mutex> g(coreMx);
  int r = rh_load_core(str(e, so).c_str());
  return e->NewStringUTF(r ? "" : rh_core_info_json());
}
JNIEXPORT jstring JNICALL FN(nOptions)(JNIEnv* e, jclass) { std::lock_guard<std::mutex> g(coreMx); return e->NewStringUTF(rh_options_json()); }
JNIEXPORT void JNICALL FN(nSetOption)(JNIEnv* e, jclass, jstring k, jstring v) { std::lock_guard<std::mutex> g(coreMx); rh_set_option(str(e, k).c_str(), str(e, v).c_str()); }
JNIEXPORT jstring JNICALL FN(nStart)(JNIEnv* e, jclass, jstring rom, jstring sys, jstring save, jstring sram, jobject surface) {
  if (running) return e->NewStringUTF("");
  std::string av;
  { std::lock_guard<std::mutex> g(coreMx);
    if (rh_load_game(str(e, rom).c_str(), str(e, sys).c_str(), str(e, save).c_str()) != 0) return e->NewStringUTF("");
    rh_sram_load(str(e, sram).c_str());
    av = rh_av_info_json();
    const char* f = strstr(av.c_str(), "\"fps\":"); if (f) fps = atof(f + 6); if (fps < 1) fps = 60;
    if (win) ANativeWindow_release(win);
    win = ANativeWindow_fromSurface(e, surface); }
  paused = false; speed = 1; running = true;
  loop = std::thread(run);
  return e->NewStringUTF(av.c_str());
}
JNIEXPORT void JNICALL FN(nStop)(JNIEnv* e, jclass, jstring sram) {
  if (running) { running = false; if (loop.joinable()) loop.join(); }
  std::lock_guard<std::mutex> g(coreMx);
  rh_sram_save(str(e, sram).c_str()); // skipped inside the host after a netplay session
  rh_unload();
  if (win) { ANativeWindow_release(win); win = nullptr; }
}
JNIEXPORT void JNICALL FN(nPause)(JNIEnv*, jclass, jboolean p) { paused = p; }
JNIEXPORT void JNICALL FN(nSpeed)(JNIEnv*, jclass, jint s) { speed = s < 1 ? 1 : (s > 8 ? 8 : s); }
JNIEXPORT void JNICALL FN(nInput)(JNIEnv*, jclass, jint port, jint mask) { rh_set_input((unsigned)port, (uint32_t)mask); }
JNIEXPORT void JNICALL FN(nAnalog)(JNIEnv*, jclass, jint port, jint v) { rh_set_analog((unsigned)port, (uint32_t)v); }
JNIEXPORT void JNICALL FN(nPortDevice)(JNIEnv*, jclass, jint port, jint dev) { rh_set_port_device((unsigned)port, (unsigned)dev); }
JNIEXPORT void JNICALL FN(nReset)(JNIEnv*, jclass) { std::lock_guard<std::mutex> g(coreMx); rh_reset(); }
JNIEXPORT jint JNICALL FN(nSaveSram)(JNIEnv* e, jclass, jstring p) { std::lock_guard<std::mutex> g(coreMx); return rh_sram_save(str(e, p).c_str()); }
JNIEXPORT jint JNICALL FN(nSaveState)(JNIEnv* e, jclass, jstring p) { std::lock_guard<std::mutex> g(coreMx); return rh_state_save(str(e, p).c_str()); }
JNIEXPORT jint JNICALL FN(nLoadState)(JNIEnv* e, jclass, jstring p) { std::lock_guard<std::mutex> g(coreMx); return rh_state_load(str(e, p).c_str()); }
JNIEXPORT jint JNICALL FN(nAudio)(JNIEnv* e, jclass, jshortArray buf) {
  jsize n = e->GetArrayLength(buf); std::vector<int16_t> t(n);
  size_t got = rh_audio_read(t.data(), (size_t)n / 2);
  if (got) e->SetShortArrayRegion(buf, 0, (jsize)(got * 2), t.data());
  return (jint)(got * 2);
}
JNIEXPORT jint JNICALL FN(nLinkSupported)(JNIEnv*, jclass) { std::lock_guard<std::mutex> g(coreMx); return rh_link_supported(); }
JNIEXPORT jint JNICALL FN(nLinkAttach)(JNIEnv*, jclass, jint role, jint mode) {
  { std::lock_guard<std::mutex> o(outMx); outbox.clear(); }
  std::lock_guard<std::mutex> g(coreMx); return rh_link_attach_mode(role, mode, linkTx, nullptr);
}
JNIEXPORT void JNICALL FN(nLinkDetach)(JNIEnv*, jclass) { std::lock_guard<std::mutex> g(coreMx); rh_link_detach(); }
JNIEXPORT void JNICALL FN(nLinkRx)(JNIEnv* e, jclass, jbyteArray b) {
  jsize n = e->GetArrayLength(b); std::vector<uint8_t> t(n); e->GetByteArrayRegion(b, 0, n, (jbyte*)t.data());
  rh_link_rx(t.data(), t.size());
}
// Blocks up to waitMs for outgoing link records; returns them (possibly several) or null.
JNIEXPORT jbyteArray JNICALL FN(nLinkTake)(JNIEnv* e, jclass, jint waitMs) {
  std::unique_lock<std::mutex> g(outMx);
  if (outbox.empty()) outCv.wait_for(g, std::chrono::milliseconds(waitMs));
  if (outbox.empty()) return nullptr;
  jbyteArray r = e->NewByteArray((jsize)outbox.size()); e->SetByteArrayRegion(r, 0, (jsize)outbox.size(), (const jbyte*)outbox.data());
  outbox.clear(); return r;
}
JNIEXPORT jintArray JNICALL FN(nLinkStats)(JNIEnv* e, jclass) {
  int st[6]; rh_link_stats(st); jintArray r = e->NewIntArray(6); e->SetIntArrayRegion(r, 0, 6, st); return r;
}
}
