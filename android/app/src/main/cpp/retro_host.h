// Black Book libretro host (v2.19). A small, generic, core-agnostic libretro frontend:
// loads any libretro core (.so) at runtime, runs frames, and exposes video/audio/input/saves/states/options
// through a plain C API. The Android layer (jni_bridge.cpp) adds the window, audio thread and timing;
// the desktop test harness (tool/emu_host_test) uses the same API headless.
#pragma once
#include <cstdint>
#include <cstddef>

extern "C" {
// Lifecycle
int  rh_load_core(const char* so_path);                 // 0 ok
const char* rh_core_info_json();                         // {"name","version","extensions","needFullpath"}
int  rh_load_game(const char* rom_path, const char* system_dir, const char* save_dir); // 0 ok
const char* rh_av_info_json();                           // {"width","height","aspect","fps","sampleRate"}
void rh_unload();
void rh_reset();

// Per frame
void rh_run_frame();
const void* rh_frame(int* w, int* h, int* pitch, int* fmt); // fmt: 0 XRGB1555, 1 XRGB8888, 2 RGB565
size_t rh_audio_read(int16_t* dst, size_t max_frames);  // interleaved stereo frames; ring buffer
size_t rh_audio_available();

// Input: libretro RETRO_DEVICE_ID_JOYPAD_* bits (B=0,Y=1,SELECT=2,START=3,UP=4,DOWN=5,LEFT=6,RIGHT=7,A=8,X=9,L=10,R=11,L2,R2,L3,R3)
void rh_set_input(unsigned port, uint32_t mask);
// v2.23 analogue sticks: lx | ly << 8 | rx << 16 | ry << 24, each 0..255 with 128 centre. Carried in netplay too.
void rh_set_analog(unsigned port, uint32_t packed);
// libretro controller type per port (e.g. PlayStation DualShock = RETRO_DEVICE_ANALOG | 2 << 8 in PCSX ReARMed)
void rh_set_port_device(unsigned port, unsigned dev);

// Battery saves (RETRO_MEMORY_SAVE_RAM) and save states
size_t rh_sram_size();
int  rh_sram_save(const char* path);                    // 0 ok, 1 nothing to save
int  rh_sram_load(const char* path);                    // 0 ok, 1 missing
int  rh_state_save(const char* path);
int  rh_state_load(const char* path);

// Core options: definitions as JSON [{key,desc,values[],value}], set a value
const char* rh_options_json();
void rh_set_option(const char* key, const char* value);

// Link cable (v2.21). Uses the core's optional Black Book link extension (bblink_* symbols, see
// tool/mgba_link/bb_link.inc). Messages are opaque 16-byte records; the app carries them over Crew Link.
typedef void (*rh_link_tx)(const uint8_t* data, size_t len, void* user);
int  rh_link_supported();                               // bit 0: link cable extension; bit 1: frame-input netplay
int  rh_link_attach_mode(int role, int mode, rh_link_tx tx, void* user); // mode 0 link cable, 1 netplay (v2.22)
int  rh_netplay_used();                                 // 1 if this game session ran netplay (battery save is not written)
int  rh_link_attach(int role, rh_link_tx tx, void* user); // role 0 host (GBA parent), 1 guest. 0 ok. Core idle.
void rh_link_detach();
void rh_link_rx(const uint8_t* data, size_t len);      // any thread; len may hold several 16-byte records
int  rh_link_gate(int max_wait_ms);                     // emulation thread, before each frame: 1 = run it
void rh_link_stats(int out[6]);                         // rtt ms, transfers, timeouts, frames ahead, ms since heard, peer left
int  rh_link_active();                                  // 0 off, 1 link cable, 2 netplay
}
