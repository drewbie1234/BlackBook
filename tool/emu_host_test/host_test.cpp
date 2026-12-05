// Headless test of the generic libretro host (android/app/src/main/cpp/retro_host.cpp) against a real core
// and the Black Book homebrew test ROM. Proves: core load, video, audio, input, battery save round trip,
// save states, core options. Run: ./run.sh <core.so> <rom.gba> <workdir>
#include "retro_host.h"
#include <cstdio>
#include <cstring>
#include <string>
static int fails = 0;
#define CHECK(c, m) do { if (c) printf("PASS %s\n", m); else { printf("FAIL %s\n", m); fails++; } } while (0)
static unsigned px(int x, int y) {
  int w, h, p, f; auto d = (const unsigned char*)rh_frame(&w, &h, &p, &f);
  if (!d) return 0;
  if (f == 1) return *(const unsigned*)(d + y * p + x * 4) & 0xFFFFFF;
  unsigned short v = *(const unsigned short*)(d + y * p + x * 2);
  return f == 2 ? (((v >> 11) & 31) << 19) | (((v >> 5) & 63) << 10) | ((v & 31) << 3) : (((v >> 10) & 31) << 19) | (((v >> 5) & 31) << 11) | ((v & 31) << 3);
}
static void dump(const char* path) {
  int w, h, p, f; rh_frame(&w, &h, &p, &f); FILE* o = fopen(path, "wb"); fprintf(o, "P6 %d %d 255\n", w, h);
  for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { unsigned c = px(x, y); fputc(c >> 16, o); fputc((c >> 8) & 255, o); fputc(c & 255, o); }
  fclose(o);
}
static void run(int n) { for (int i = 0; i < n; i++) rh_run_frame(); }
static int boots() { int n = 0; for (int i = 0; i < 20; i++) if ((px(12 + i * 11, 15) >> 16) > 200) n++; return n; }
int main(int argc, char** argv) {
  std::string wd = argv[3], sav = wd + "/bbtest.sav", st = wd + "/bbtest.st1";
  remove(sav.c_str()); remove(st.c_str());
  CHECK(rh_load_core(argv[1]) == 0, "core loads via dlopen");
  printf("  info %s\n", rh_core_info_json());
  CHECK(strstr(rh_core_info_json(), "gba") != nullptr, "core reports gba extension");
  printf("  options %.160s...\n", rh_options_json());
  CHECK(strlen(rh_options_json()) > 20, "core options exposed");
  rh_set_option("mgba_skip_bios", "ON");
  CHECK(rh_load_game(argv[2], wd.c_str(), wd.c_str()) == 0, "game loads");
  printf("  av %s\n", rh_av_info_json());
  CHECK(rh_sram_load(sav.c_str()) == 1, "no save yet");
  int16_t buf[4096]; size_t got = 0, nz = 0;
  for (int i = 0; i < 120; i++) { rh_run_frame(); while (size_t n = rh_audio_read(buf, 2048)) { got += n; for (size_t j = 0; j < n * 2; j++) if (buf[j]) nz++; } }
  int w, h, p, f; CHECK(rh_frame(&w, &h, &p, &f) && w == 240 && h == 160, "video frame 240x160");
  CHECK(boots() == 1, "boot counter shows 1");
  printf("  audio frames %zu nonzero samples %zu\n", got, nz);
  CHECK(got > 120000 && nz > 1000, "audio flows (square wave)");
  unsigned before = px(200, 80);
  rh_set_input(0, 1u << 8); run(3); unsigned aOn = px(200, 80);
  rh_set_input(0, 1u << 4); run(3); unsigned upOn = px(50, 70), aOff = px(200, 80);
  rh_set_input(0, 0); run(2);
  printf("  A px before %06x on %06x off %06x up %06x\n", before, aOn, aOff, upOn);
  CHECK(((aOn >> 8) & 255) > 200 && ((before >> 8) & 255) < 120, "A button lights A box");
  CHECK((upOn >> 16) > 200 && ((aOff >> 8) & 255) < 120, "Up lights d-pad, A released");
  dump((wd + "/frame_idle.ppm").c_str());
  rh_set_input(0, (1u << 8) | (1u << 7) | (1u << 11)); run(2); dump((wd + "/frame_keys.ppm").c_str()); rh_set_input(0, 0);
  CHECK(rh_sram_size() > 0, "battery RAM present");
  CHECK(rh_sram_save(sav.c_str()) == 0, "battery save written");
  CHECK(rh_state_save(st.c_str()) == 0, "save state written");
  rh_set_input(0, 1u << 8); run(3); CHECK(((px(200, 80) >> 8) & 255) > 200, "A held before state load");
  rh_set_input(0, 0); CHECK(rh_state_load(st.c_str()) == 0, "save state loads");
  run(1);  // frame after load reflects restored state (A not pressed)
  CHECK(((px(200, 80) >> 8) & 255) < 120, "state restored");
  rh_unload();
  CHECK(rh_load_game(argv[2], wd.c_str(), wd.c_str()) == 0, "game reloads");
  CHECK(rh_sram_load(sav.c_str()) == 0, "battery save loads");
  rh_reset(); run(60);
  CHECK(boots() == 2, "boot counter persisted via .sav (shows 2)");
  rh_unload();
  printf(fails ? "%d FAILED\n" : "ALL PASS\n", fails);
  return fails ? 1 : 0;
}
