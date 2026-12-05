# Arcade: the libretro host (v2.19, link cable v2.21, SNES / Mega Drive + netplay v2.22, PlayStation v2.23)

Black Book's Arcade is a small, generic **libretro** frontend. It is not tied to one console: a *core* (an emulator
built as a libretro shared library) is loaded at runtime, and everything else (library, controls, saves, states,
options, licences) is driven by one registry entry. Cores shipped:

| Core | Systems | Licence | Source / changes |
|---|---|---|---|
| mGBA 0.11-dev | Game Boy Advance, Game Boy, Game Boy Color | MPL-2.0 | github.com/mgba-emu/mgba, link-cable extension in `tool/mgba_link` |
| bsnes 115 (libretro, v2.22) | Super Nintendo | GPL-3.0 (libco/nall ISC, SameBoy parts MIT) | github.com/libretro/bsnes-libretro @ 05439f9, one-line netplay patch in `tool/bsnes_netplay` |
| PCSX ReARMed r25 (v2.23) | PlayStation | GPL-2.0 (lightrec/lightning LGPL, libchdr BSD) | github.com/libretro/pcsx_rearmed @ c881679, unmodified (`tool/pcsx_rearmed`) |
| clownmdemu (v2.22) | Mega Drive / Genesis | AGPL-3.0 (clowncd 0BSD) | github.com/Clownacy/clownmdemu-libretro @ d43c270, unmodified (`tool/clownmdemu`) |

Genesis Plus GX and PicoDrive were not used: their licences forbid commercial use. Snes9x has the same problem.
GPL/AGPL cores are separate shared libraries loaded at runtime; anyone given the APK can get the exact source from
the commits above plus the patches in `tool/`. Licence texts are in `docs/licences/`.

Games are never downloaded, bundled or linked. Users import files they own; the app copies them into private storage.

## How it fits together

| Layer | File | Job |
|---|---|---|
| Core registry | `lib/emu_cores.dart` | `EmuCore` (id, name, licence, notice, systems, save types, default options, link support) and `EmuSystem` (extensions, on-screen layout, aspect, colour). `detect()` picks core + system from the file extension. |
| Library & saves | `lib/emu_store.dart` | Imported games (id = SHA-1 prefix, so a re-import re-links saves), per-core options, controls settings, backup/restore of battery saves and states. `EmuHost` is the Dart side of the `blackbook/emu` channel. |
| UI | `lib/emu_screen.dart` | Arcade library grouped by system, player (Flutter `Texture`), `PadOverlay` built from the system's `ControlLayout`, pause panel, core options panel, licence notices. |
| Native host | `android/app/src/main/cpp/retro_host.{h,cpp}` | Plain C API over any libretro core: `dlopen`, environment callbacks (pixel format, dirs, `SET_VARIABLES` options, log), video frame copy, audio ring buffer, joypad bitmask input, battery RAM save/load (atomic write), serialize/unserialize states, `rh_link_*` link cable (v2.21). No Android code, so it is tested headless on Linux. |
| Android glue | `android/app/src/main/cpp/jni_bridge.cpp`, `.../EmuHost.kt` | Emulation thread paced to the core's fps (×1–8 for fast-forward), blit to an `ANativeWindow` from a Flutter `SurfaceTexture`, `AudioTrack` thread pulling the ring buffer, method channel. |
| Core binaries | `android/app/src/main/jniLibs/<abi>/lib<core id>.so` | Prebuilt cores. Packaged extracted (`useLegacyPackaging = true`) so they can be `dlopen`ed by path. |

Controllers: Android delivers Bluetooth/USB pads to Flutter as `gameButton*` / arrow keys; `padKeys` in
`emu_store.dart` maps them to libretro ids. Mode/Escape opens the pause panel.

## Adding another core (e.g. NES, SNES, Mega Drive)

1. **Build the core for Android arm64.** Most libretro cores have an Android NDK makefile or CMake option:
   ```sh
   # example: a core with a libretro Makefile
   $ANDROID_NDK/ndk-build -C jni APP_ABI=arm64-v8a       # or: make platform=android ANDROID_ABI=arm64-v8a
   ```
   Use a core whose licence allows redistribution in this app (MIT/BSD/MPL/zlib are simplest; GPL cores mean the
   whole APK's distribution must follow GPL terms, so check first). Strip it: `llvm-strip --strip-unneeded`.
2. **Drop it in** as `android/app/src/main/jniLibs/arm64-v8a/lib<id>.so`, e.g. `libfceumm_libretro.so`.
3. **Add a registry entry** in `lib/emu_cores.dart`:
   ```dart
   const sysNes = EmuSystem('nes', 'NES', 'NES', ['nes'], gbLayout, 4 / 3, 0xFFE53935);
   const fceummCore = EmuCore(
     id: 'fceumm_libretro',              // must match lib<id>.so
     name: 'FCEUmm', version: '…', licence: '…', licenceUrl: '…', sourceUrl: '…',
     notice: 'FCEUmm © … Licence … Source: …',   // shown in Arcade › Cores & licences and Settings › About
     systems: [sysNes],
     saves: {SaveType.battery, SaveType.states},
     defaults: {},                       // core option key → value applied before the game loads
   );
   const kCores = <EmuCore>[mgbaCore, fceummCore];
   ```
   For a new pad shape add a `ControlLayout` (see `snesLayout`: four face buttons, shoulders, Start/Select).
   Button ids are libretro joypad ids (`Pad.*`).
4. **Check** with the headless host test (below) using a freely licensed homebrew ROM for that system, then
   `flutter test test/emu_test.dart` (registry/extension tests), and play on a device.

Nothing else changes: the library groups the new system, import accepts its extensions, the player uses its layout
and aspect, the options panel lists whatever the core reports, saves/states go through the same calls, and backups
include its saves.

Limits of this host today: software-rendered cores only (no OpenGL/Vulkan `HW_RENDER`), the simple
`SET_VARIABLES` option form (the host returns no `GET_CORE_OPTIONS_VERSION`, so cores fall back to it), no
BIOS manager (cores that need a BIOS read it from the system dir, `files/emu/system`), joypad only (no
analogue/mouse/light gun).

## Link cable (v2.21)

Two phones play linked GB/GBC or GBA games (Pokémon trades and battles, two-player modes) over **Crew Link**
(Nearby or local Wi-Fi, encrypted with the crew key, see `docs/crewlink.md`). Each phone uses its own game file;
only link-cable signals cross. No ROM data, title, hash or save is sent; the invitation carries only the family
(`gb` = Game Boy and Game Boy Color, which link with each other, or `gba`).

| Layer | Where | What |
|---|---|---|
| Core extension | `tool/mgba_link/bb_link.inc` (compiled into mGBA's `libretro.c`, MPL-2.0; changes listed in `tool/mgba_link/mgba.patch`) | Serial drivers for GB (`GBSIODriver`) and GBA (`GBASIODriver`: multiplayer 16-bit for 2 players, normal 8/32-bit), a message queue, frame lockstep, stats. Exports `bblink_attach/detach/rx/gate/stats`. |
| Native host | `retro_host.{h,cpp}`, `jni_bridge.cpp` | `rh_link_*` wrappers (optional symbols, so any core without the extension just can't link). The emulation loop calls `rh_link_gate()` before each frame, runs at 1× only, and skips the frame wait while behind. Outgoing records go to an outbox that a Kotlin thread (`EmuHost.startLinkPump`) hands to Dart. |
| Dart | `lib/emu_link.dart` (`CableLink`, the Crew Link `cable` channel), `lib/emu_link_screen.dart` (host/join), `lib/emu_screen.dart` (link chip, pause panel) | Invite / accept / ready / `f` (records, base64, batched per event-loop turn) / bye. Results go to the crew leaderboard as kind `link` (one point per win). |

**How a transfer works (per-transfer lockstep).** The side that drives the clock (GB internal clock, GBA
multiplayer parent = the host, GBA normal-mode internal clock) needs the other side's value at the moment it
starts. The other side sends an `ARM` record with its value as soon as it is ready (GB: writes SC with the external
clock; GBA child: its SIOMLT_SEND value, re-sent ~0.5 ms after each transfer so the game's interrupt handler can
load the next word; GBA normal slave: start bit set). The clock owner waits for a fresh `ARM` of the same mode,
sends `XFER` with its own value and carries on; the other side completes its transfer (registers, IRQ) when
`XFER` arrives, mid-frame, from a timing event that polls every ~0.25 ms of emulated time. Each transfer costs
about one round trip, and the clock owner's emulation pauses during that wait, so the game itself never sees a
timeout; it just runs slower on a slow link.

**Frame lockstep.** Each side sends `FRAME n` before each frame and never runs more than 2 frames ahead of the other,
unless the other is blocked inside a transfer (then up to 900 frames, after which the side that fell behind runs
unpaced until it has caught up). Pausing one phone pauses the other. If nothing is heard for 2.5 s, or the other
side unplugs (`BYE`), the cable acts unplugged (transfers read 0xFF/0xFFFF) and the game runs freely.

**Timeouts.** The clock owner waits at most 3 × RTT + 30 ms (60–800 ms; 400 ms before the first RTT measurement).
Two GB games that both try to be the clock owner at the same moment both time out and retry, as on real hardware.

**Mode notes.** FireRed/LeafGreen and Ruby/Sapphire/Emerald use the GBA link cable (multiplayer mode) in the Cable
Club / Colosseum; mGBA doesn't emulate the Wireless Adapter, so the Union Room and wireless menus don't work.
Gen 1/2 Pokémon use the GB cable. 3- and 4-player GBA link isn't supported (two phones). GB Printer, GBA ↔ GameCube
and e-Reader aren't supported.

## PlayStation (v2.23)

- Core: PCSX ReARMed (GPLv2, ARM dynarec, built-in HLE BIOS). Beetle PSX is also GPLv2 but much slower on phones.
- Files: `.chd`, `.pbp`, single-track `.iso` / `.bin` / `.img`, homebrew `.exe`. `.cue` sheets with separate track files aren't
  supported yet (the app copies one file per game): convert them to CHD first.
- **BIOS slot** (Arcade › Cores & licences › PlayStation BIOS): import a BIOS dumped from your own console. It must be
  exactly 512 KB and is copied into the core's system folder (`files/emu/system`), where PCSX looks for `scph5501.bin`,
  `scph1001.bin` and so on, then any other 512 KB BIOS. Without one the built-in replacement is used. The app never
  downloads, bundles or shares a BIOS, and BIOS files aren't put in backups.
- Controls: DualShock (`portDevice` 0x205): △ ○ ✕ □, L1/L2/R1/R2, Select/Start, an on-screen left stick, and both sticks
  from a real controller (`EmuHost.analogMotion`). Analogue values go through `rh_set_analog` and travel in netplay
  (the spare 32 bits of each `IN` record).
- Netplay: worker threads (dynarec, GPU, SPU) are fixed off so both phones run the same steps. The out-of-sync check now
  needs two checks in a row to disagree, because PCSX's first save state after power-on can differ in one internal byte.

## Nintendo 64 (v2.24): not shipped

Mupen64Plus-Next (GPLv2) needs an OpenGL ES context (libretro `HW_RENDER`). The host only does software-rendered cores today: the core draws into
a CPU buffer and `jni_bridge.cpp` copies it to an `ANativeWindow`. N64 would need an EGL context on the game surface, a framebuffer object handed to
the core through `get_current_framebuffer` / `get_proc_address`, and `context_reset` / `context_destroy` around pauses. On top of that, the box has no
GPU, so none of it could be tested here (no Mesa/EGL headless stack, and the Android emulator won't boot). The software alternative (ParaLLEl-RDP
needs Vulkan; Angrylion is far too slow on phones) isn't usable either. Skipped for now, so the 4-player and N64 netplay goals are not done. Netplay
and `rh_set_analog` are already generic, so once a GL path exists N64 is only a core plus a registry entry.

## Two players: netplay (v2.22)

Joypad systems without a link cable (SNES, Mega Drive, and later PS1/N64) play two-player over Crew Link with
**frame-input lockstep** inside `retro_host.cpp`, so it works for every core with save states and no core changes:

- Host = player 1 (port 0), guest = player 2 (port 1). Each phone sends its own pad mask for frame `f + 4`
  (4 frames of input delay, about 67 ms) and only runs frame `f` once it has both players' input for `f`.
  Both phones run exactly the same inputs, so the games stay in step without sending any game data.
- Records are the same 16-byte shape as the link cable: `IN` (frame, mask), `SUM` (CRC-32 of the save state at
  frame 60, 180, … for a desync check), `PING`/`PONG` (round trip), `BYE`.
- Both games start from **power-on** with an empty battery save, so they're identical. The player's real battery save
  is never written after a netplay session (`rh_netplay_used`); quit and reopen the game to carry on with it.
- bsnes randomises RAM at power-on ("entropy"). It is fixed to None (`EmuCore.fixed`, hidden from the options
  panel) and bsnes is patched to use a fixed random seed when entropy is None.
- Save states, fast-forward and reset are off while playing together. If the other phone leaves, play continues alone.
- Out of step (CRC mismatch) shows "Out of sync" in the top bar: usually different game versions.
- **Two players on one phone**: pause panel › *Two players on this phone*. The first controller is player 1 (with
  the touch buttons), the second paired / USB controller is player 2 (`EmuHost.player2Key/Motion`).

Test: `tool/netplay_test/run.sh <bsnes host .so> <clownmdemu host .so>` loads two copies of the host and core in one
process, runs 600 frames with each side mashing random buttons at 0/15/40 ms one-way latency and compares the
whole save state at the end. `make_roms.py` writes two tiny test ROMs from scratch: a SNES program that adds both
pads into RAM every loop (so the state depends on both players) and an idle Mega Drive cartridge. A control run
corrupts one input stream and must be caught as a desync.

### Verified vs untested

| | Status |
|---|---|
| GB serial, 256 bytes each way, two cores in one process, 0 / 15 / 40 ms one-way latency | **Verified** (`tool/link_test`, every byte checked) |
| GBA multiplayer 16-bit (256 transfers) and normal 32-bit (64 transfers), same latencies | **Verified** |
| Cable unplugged / other phone silent: the game keeps running | **Verified** |
| Dart host/join flow, records relayed both ways, unlink, result logging, nothing ROM-related sent | **Verified** (`test/link_cable_test.dart`, two in-process Crew Link peers) |
| Real Pokémon games (trade, battle) | **Untested**: needs real cartridges' ROMs, not available here. Gen 1/2 trades and FR/LG Cable Club are the first things to try on phones. |
| Two real phones over Nearby / Wi-Fi, JNI outbox → Kotlin → Dart → Crew Link path | **Untested on hardware** (builds; the Android emulator wouldn't boot on the box). Expect roughly one transfer per round trip: about 20–40 per second on good Wi-Fi, fewer over Bluetooth. |

| v2.22 SNES netplay (bsnes): identical state after 600 frames, 0/15/40 ms, no stalls; corrupted input caught | **Verified** (`tool/netplay_test`, last run in `last_run.txt`) |
| v2.22 Mega Drive netplay (clownmdemu): identical state, 0/15/40 ms | **Verified** (idle test ROM: proves the lockstep, not input sensitivity) |
| v2.22 other phone leaves → play on alone; battery save untouched after netplay | **Verified** |
| v2.23 PlayStation netplay (PCSX, homebrew EXE): identical state after 900 frames, 0/15/40 ms, no desync | **Verified** (idle test program, HLE BIOS) |
| v2.23 PS1 commercial discs, imported BIOS, DualShock sticks on a real pad, dynarec on a phone | **Untested on phones** |
| v2.22 SNES / Mega Drive commercial games, real two-phone netplay, second controller as player 2 | **Untested on phones** |

Run the native test: build the host core with the patch (below), then `tool/link_test/run.sh build-host/mgba_libretro.so`.

## Testing

- `tool/emu_host_test/run.sh <core.so> <rom> <workdir>`: builds `retro_host.cpp` for Linux with a host build of the
  core and checks core load, info/options, 240×160 video, audio flow, input (A, d-pad), battery save round trip
  (boot counter persists), save state save/load.
- `tool/link_test/run.sh <core.so>`: builds two tiny link test ROMs (`make_gb_rom.py`, `gba_link.c`; MIT, written for this
  project) and runs two linked cores in one process over a simulated network at 0/15/40 ms one-way latency.
- `tool/gba_test_rom/`: Black Book test ROM (MIT, written for this project): key tester, square-wave tone, SRAM
  boot counter. `build.sh` builds `bbtest.gba` with the NDK's clang. It is not shipped in the app.
- `test/emu_test.dart`: registry and detection, a plug-in core, titles, masks, d-pad zones, import/dedupe/remove,
  backup/restore re-linking saves by checksum, the library and player widgets (touch + controller → one mask,
  pause panel).

Build the host mGBA core for the test:
```sh
cmake -S mgba -B build-host -DBUILD_LIBRETRO=ON -DBUILD_QT=OFF -DBUILD_SDL=OFF -DBUILD_SHARED=OFF -DBUILD_STATIC=OFF \
  -DUSE_FFMPEG=OFF -DUSE_ZLIB=OFF -DUSE_PNG=OFF -DUSE_LIBZIP=OFF -DUSE_SQLITE3=OFF -DUSE_ELF=OFF -DUSE_LUA=OFF -DENABLE_SCRIPTING=OFF
cmake --build build-host --target mgba_libretro
```
The Android arm64 core uses the same flags plus `-DCMAKE_TOOLCHAIN_FILE=$NDK/build/cmake/android.toolchain.cmake
-DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-24` (mGBA 0.11-dev, commit 7a12d6d).

## External emulators (v2.26)

GameCube, Wii and PS2 are not emulated inside Black Book. Arcade › Console games launches separate apps the user installs themselves:

| App | Package | How it is started | Licence |
|---|---|---|---|
| Dolphin (and MMJR fork) | `org.dolphinemu.dolphinemu`, `org.dolphinemu.mmjr` | explicit `ui.main.MainActivity`, content URI as data + ClipData, extra `AutoStartFile` | GPLv2+, separate app, not bundled |
| NetherSX2 / AetherSX2 | `xyz.aethersx2.android` | explicit `EmulationActivity`, `ACTION_VIEW`, data + extra `bootPath` = content URI | closed source freeware, separate app, not bundled |

The game is picked with `ACTION_OPEN_DOCUMENT`; the app takes a persistable read grant and stores only the URI, name and size
(SharedPreferences `bb_ext_games`). On launch the read grant is passed with `FLAG_GRANT_READ_URI_PERMISSION`. **Test** checks the package
is installed and the URI still opens. The packages are listed in the manifest `<queries>` (Android 11 package visibility). Code: `ExtEmu.kt`,
`lib/ext_emu.dart`. Not tested on a phone with the apps installed (no device here): the intent shapes come from the apps' own source.

## v2.26.1

No emulator changes. The Steady hand duel (built in, no core) now uses a gentler wire: 14 bends instead of 24, smaller steps, kept to the middle half of the screen.

## v2.27

No emulator changes. Seasons and trophies (Crew) count head-to-head and Link battle wins at 3 season points each and arcade high scores at 1 per score logged. Only the score values already synced are used; no ROM data, titles beyond the score label, hashes or saves are involved.

The roadmap (v2.22 to v2.27) ends here. v2.24 (N64) is still skipped: it needs a GL hardware-render core and a GPU to test on.

## v2.28: one library, Versus, local players

- **One library** (`lib/library.dart`): Arcade shows `EmuStore` games (built-in cores) and `ExtStore` games (Dolphin / NetherSX2 links) as one list grouped by console. Both stores keep their own saved data, so existing libraries carry over as they are; the separate Retro section and Console games screen are gone. **Add game** uses the system picker (`ACTION_OPEN_DOCUMENT`) and `detectConsoles(name, size)`: extension first, then size for shared extensions (`.iso`/`.bin`/`.chd` up to 900 MB = PS1, bigger = GameCube/Wii or PS2, asked when both fit). Built-in games are copied in with the new `copy` call in `ExtEmu.kt` and the read grant is released; external games keep the persistable grant as before.
- **Link up** (`lib/versus.dart`): Game Boy family uses the link cable, SNES / Mega Drive / PS1 use frame-input netplay (`LinkCableScreen(pick:)`). GameCube / Wii and PS2 are local only.
- **Agreed results**: on the cable channel, `res {id, w: me|you}`, then `resok {id}` or `resno {id}`. Both phones write the same score id (`TeamStore.putResult`), so sync merges them into one entry. `ScoreEntry.status`: `pending` and `disputed` are left out of leaderboards and seasons; `unconfirmed` (one phone) counts. Only the id and who won are sent, never the game title.
- **Local players** (Arcade › **Controllers**, called Players before 2.32.1; `lib/players.dart`, `EmuHost.kt`): pads are listed with `InputDevice` (non-virtual gamepads / joysticks) and remembered by `InputDevice.descriptor`. Dart sends descriptor → port 0..3 (`padPorts`). Port 0 keeps the Flutter path; ports 1-3 go straight to `nInput(port)`. `padTest` sends button presses to the panel instead of the game. Players: bsnes up to 4 (second controller port set to `RETRO_DEVICE_JOYPAD_MULTITAP` = 257, players 2-4 on libretro ports 1-3), PCSX ReARMed up to 4 (`pcsx_rearmed_multitap = port 1`), clownmdemu 2, mGBA 1. Netplay stays 2 players.
- Not tested on a phone: controller routing, multitap games, the copy-in import and TV output (no device or pads here). Covered by tests: detection, grouping, the result protocol over the in-memory transport, pad assignment and the panel.

## v2.29: gamer profile, free to play, tournaments

No emulator changes. New Crew Link channels on the shared hub (`registerExtraChannels`): `free` (end time, typed game, audience, shift: nothing else) and `tourney` (tournament and match records). Tournaments and matches sync with the crew scores (`TeamStore.tourneys` / `tmatches`, newest `u` per id). Match ids are derived from the tournament, bracket, round and slot, and the next round is built only from settled results, so two phones with the same results build the same bracket. Agreed match results write `TM<match>` head-to-head wins (with the loser in `vs`) and the winner gets `TB<tournament>` worth 10 season points. Gamer profile fields travel in the crew profile (`Member.g`). Free to play travels in `Member.f` and on the `free` channel. The note is in-app only (no system notification) and reaches crew phones that are connected over Crew Link at the time. Not tested on phones: the free / tourney channels between two real devices (covered with merge tests here).

## v2.29.1: every platform in My games

The Game Boy console is split into Game Boy, Game Boy Color and Game Boy Advance (still the one mGBA core). `platforms()` lists every console in `kConsoles`, empty or not; Nintendo 64 is listed with `later: true` and is never detected or playable. `platformInfo` reads the engine name, licence, local players, link and BIOS from the core (or the external app and its installed state). A tile's **Add game** calls `addGame(only:)`: the system file picker opens as before and a file whose type doesn't match that console is turned away. No new cores.

## v2.29.2: games inside the console box

`PlatformTile` takes the console's game rows (`games`) and lists them inside the tile under the header and features. `_GameRow` is now a compact row tinted with the console colour, with ⋮ and a play button. No engine changes.

## v2.29.3: finding external emulators

Package ids detected (checked October 2026):
- NetherSX2 (official, GitHub `Trixarian/NetherSX2-patch` releases) and AetherSX2: `xyz.aethersx2.android`, launched with `xyz.aethersx2.android.EmulationActivity` + `bootPath`.
- "NetherSX2 Emulator" on Google Play (SR Emulator, listed August 2026): `com.theemulatorapp.nethersx2`. A separate app from the NetherSX2 project; launched with a plain VIEW of the file, and if it won't take one Black Book just opens it.
- Dolphin `org.dolphinemu.dolphinemu` (Google Play, F-Droid, dolphin-emu.org), Dolphin MMJR2 `org.dolphinemu.mmjr`, MMJR2 handheld `org.dolphinemu.handheld`.

All are in the manifest `<queries>` (Android 11+ package visibility), with a MAIN/LAUNCHER intent query so **Choose app** can list launchable apps, and a `market:` query for **Open in Play Store** (`market://details?id=…`, https fallback). The choice is stored per console (`bb_extpick_v2293.<app>`) and wins over detection.

Import (v2.29.3): types are matched on the content resolver's display name, case-insensitively (no MIME types). GC/Wii iso, gcm, rvz, wbfs, wia, ciso, gcz, dol, elf, tgc, wad, m3u; PS2 iso, chd, cso, zso, gz, bin, elf; PS1 cue, bin, img, iso, chd, pbp, m3u, ecm, mdf, ccd, cbn, exe. A console's own Add accepts an unknown type with a warning (`addChoice`). Built-in games are copied by the native `copy` and hashed as a stream (`importFile`), so 700 MB discs don't sit in memory. A PS1 .bin/.img gets `<id>.cue` (single track, MODE2/2352). Files with "(Disc N)" / "[CD N]" of one title are grouped: each disc gets `partOf`, the game is an `.m3u` listing the discs' cues in order, and PCSX ReARMed swaps discs from it. External discs (Dolphin/NetherSX2) stay where they are, as a persistable content URI. **Get app**: Dolphin → `market://details?id=org.dolphinemu.dolphinemu` (https fallback); NetherSX2 → github.com/Trixarian/NetherSX2-patch/releases. Black Book never downloads APKs, games or BIOS files.

Game folders (v2.29.3, `lib/game_folders.dart`): one SAF tree grant (read and write, persistable). `mkdirs` makes BlackBook/Games/{GB,GBC,GBA,SNES,MegaDrive,PS1,PS2,GameCube,Wii}, BlackBook/BIOS and BlackBook/Received. With sorting on, `place` copies a newly added game into its folder (GameCube/Wii by file type). `scan` walks Games (3 levels deep) and the folder name decides the console. Built-in games are copied in; Dolphin and NetherSX2 discs keep their tree URI. Nothing is downloaded, and the BIOS folder is only a place for the user's own dumps.

## v2.29.4: the BlackBook folder

One SAF tree grant for Internal storage/BlackBook (`GameFolders`: `tree`, `base` = '' when the picked folder is BlackBook itself, else 'BlackBook' made inside it, which also reuses an existing one after a reinstall). The picker opens at `primary:` (`EXTRA_INITIAL_URI`); Android doesn't let an app make the folder in the picker for the user, so the panel says how. A lost grant (`treeOk` is false after a reinstall) shows the reminder; choosing BlackBook again keeps the games there, and Scan relinks them.

Layout: Games/{GB,GBC,GBA,SNES,MegaDrive,PS1,PS2,GameCube,Wii}, BIOS/{PS1,PS2,GC}, Received. Multi-disc PS1 games: Games/PS1/<title>/.

Move on import (`importTo`): stream-copy into the folder with SHA-1, read the copy back and compare size and hash (a mismatch deletes the copy and fails), then delete the original only when its provider sets `FLAG_SUPPORTS_DELETE`. Otherwise the user gets "Remove original" (if allowed) or a pointer to their Files app. The SHA-1 is the game id, so saves still follow the game.

Built-in cores read games in the folder through `/proc/self/fd/N` (`fdPath`, closed when the game stops). `playPath` makes `play/<id>.<ext>` symlinks to those so cores still see the extension, a cue for a PS1 .bin/.img, and an .m3u of the discs' cues for multi-disc games. Games added before 2.29.4 stay in app storage until **Move existing games here** (`dataFile` → `importTo` from the file → `movedOut`). An imported PS1 BIOS is also copied to BIOS/PS1; the core reads its own copy in app storage. Not tried on a phone yet: fd paths with each core, especially PCSX ReARMed reading a cue that points at fd links.

## v2.30: Dolphin netplay (GameCube / Wii)

Researched in dolphin-emu/dolphin master (8d2ad1a, 11 Oct 2026): Android NetPlay (PR #14647) lives in `features/netplay` (`NetplaySetupActivity`, `NetplayActivity`). Both are `android:exported="false"` in Dolphin's manifest and are started only from Dolphin's own game grid menu (`menu_netplay` › `NetplaySetupActivity.launch`). They take no intent extras; the setup screen has Connection type (Direct connection / Traversal server), Host / Connect, IP address, Host code, Port (`NETPLAY_HOST_PORT` / `NETPLAY_CONNECT_PORT`, default 2626). So no other app can open netplay or fill it in. Black Book takes the fallback: it opens Dolphin's main screen (launch intent) and shows the exact steps.

Channel `dnp` on Crew Link: `inv {g, h, v, ip, p}` (title, the game file's SHA-1, Dolphin versionName, host's private IPv4, port) and `ans {h, ok, v, why}`. The guest looks for its own copy by hash (same file, worked out once and cached in `ExtGame.sha`). Warnings when either Dolphin is older than 2609 or the versions differ. The host IP is a private Wi-Fi / hotspot address (direct connection, so both must be on the same network; mobile data addresses are skipped). Afterwards the result uses the existing agreed **Who won?** (`CableLink.propose` / claim on the other phone: both agree or it's disputed). Not tried on phones: Dolphin netplay itself between two phones, and the version string format of real builds (`dolphinBuild` accepts 2609, 2609a, 5.0-2609).

## v2.30.1 Find games on my phone

`lib/find_games.dart`, from Arcade › Game folders (renamed from Folders in 2.32.1). Sources: `SafSource` (a picked tree; native `children` lists one folder at a time on a background thread, `readChunk` reads headers, `hash` hashes), `FileSource` (`/storage/emulated/0/Download` with All files access, plain `dart:io`). Dart walks the tree breadth-first so it can report folders / files and stop on Cancel; the scan lives in `FindGames.i`, so closing the panel doesn't stop it. Folders named BlackBook, hidden folders and top-level Android are skipped.

**Picker limits.** Android 11+ greys out *Use this folder* for the storage root and Download in `ACTION_OPEN_DOCUMENT_TREE`; the panel says so and suggests a subfolder or Scan Downloads.

**Scan Downloads** asks for `MANAGE_EXTERNAL_STORAGE` only when tapped: a panel explains it, then `ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION` (package URI) opens the switch; on return (`AppLifecycleListener`) `isExternalStorageManager` is checked again. If it's off, the folder picker opens at Download instead. It's only used for this scan and for moving those files (with it granted, `importTo` can delete the original in Downloads); everything else still goes through SAF. Note: Google Play limits this permission to certain app types, so a Play build may need it removed (the picker path still works).

**Identifying** (`sniff`): type first, header where needed. GB/GBC: Nintendo logo at 0x104, CGB flag 0x143 bit 7. GBA: logo at 0x04. SNES: checksum + complement = 0xFFFF at 0x7FC0 / 0xFFC0 / 0x40FFC0 (+0x200 copier header). Mega Drive: 'SEGA' at 0x100 (.smd taken by type). PS1 / PS2: ISO 9660 PVD at sector 16 (2048 or raw 2352 + 24) with system id 'PLAYSTATION'; SYSTEM.CNF in the root directory with BOOT2 = PS2, else PS1 (DVD-sized also PS2). GameCube 0xC2339F3D at 0x1C, Wii 0x5D1C9EA3 at 0x18; RVZ/WIA (disc type at 0x48), WBFS, GCZ (0xB10BC001), CISO; CSO/ZSO = PS2; CHD ('MComprHD') by size (CD = PS1, DVD = PS2); PBP. Unknown .bin/.iso without a known header are left out. **BIOS** by known names and sizes (PS1 list from the core, 512 KB; PS2 scph*/ps2*/bios* 4 MB; GameCube IPL.bin 2 MB) go to BIOS/PS1, PS2 or GC and aren't added to the library.

**Grouping and skipping.** A .cue takes the files it names; "(Disc N)" PS1 games of one title become one line moved into their own folder (the library groups them as before). Files whose URI is already in the library are skipped; SHA-1 is only worked out for files whose size matches another found file or a library game, then matches with a library game (Rom id / ExtGame.sha) or an earlier find are dropped.

**Move / Copy** goes through `GameFolders.moveIn` (`importTo`: copy, read back, SHA-1 + size check, delete the original only for Move and only when allowed; `importTo` now honours `delete:false` for plain files too), then `addLinked` / `ExtStore`. Local only: no network.

Untested on phones: real SAF trees and providers, All files access flow, big disc headers through `readChunk` (it skips from the start for each read, so a header at sector 16 is quick but a SYSTEM.CNF deep in a DVD is slower), RVZ Wii/GC flag on real files, multi-track cue sheets (all bins move; the first is added).

## v2.30.2 Dolphin launch fix and NKit

**Dolphin launch** (studied at dolphin master 8d2ad1a, 11 Oct 2026). Only `ui.main.MainActivity` (and the TV one, and `AppLinkActivity` for `dolphinemu://app/...` channel links) is exported; `EmulationActivity` is `exported=false` and takes `SelectedGames` (String[]) from Dolphin itself. `StartupHandler.getGamesFromIntent` reads, in order: ClipData URIs, `intent.data`, `AutoStartFiles` (String[] of paths), `AutoStartFile` (path). It then calls `EmulationActivity.launch(..., fromIntent = true)`, whose `performLaunchChecks` **finishes MainActivity** and starts EmulationActivity with a plain intent (no grant flags). Black Book already sent MainActivity with data + ClipData + `FLAG_GRANT_READ_URI_PERMISSION`, but a grant from an intent flag is owned by the receiving activity and is dropped when it finishes, so EmulationActivity's `ContentHandler.openFd` gets a SecurityException and the boot fails. Inside Dolphin the same file works because Dolphin uses its own persisted grant for its game folder.

Fix: before launching, `Context.grantUriPermission(dolphinPkg, uri, READ)`, a grant owned by Black Book that lasts until reboot or revoke (read only, that one file); keep data + ClipData + the flag; add `FLAG_ACTIVITY_CLEAR_TASK` so a running game doesn't swallow the new start. With All files access on, the trouble panel's **Try again** sends only `AutoStartFile` / `AutoStartFiles` = the plain path (`docPath`). Dolphin targets SDK 37 without All files access, so it may not be able to read a raw path in shared storage; the content URI stays the default. If Dolphin can't be started, or you're back within 20 s, `dolphinTrouble` offers Dolphin's game list (`getLaunchIntentForPackage`) and shows BlackBook/Games/GameCube to add in Dolphin › Settings › Paths.

**NKit / small discs.** `detectConsoles` used to drop GameCube for any .iso of 900 MB or less (taken as a PS1 CD), so a 491 MB NKit Mario Kart: Double Dash!! went to PS1 or got the "doesn't recognise" warning; most NKit GameCube games are bigger, which is why Zelda worked. Now `.nkit.iso` / `.nkit.gcz` are GameCube / Wii by name, a CD-sized .iso offers both and `addGame` reads the header (`sniff` through `readChunk`) to decide before asking. `sniff` also accepts 'NKIT' at 0x200 and a 6-character game ID at 0 (`^[GDPURSWH][A-Z0-9]{5}`, disc number < 8) for .iso / .gcm when the magic at 0x1C is missing. A console's own Add still never refuses. Find games no longer drops an .iso with an unknown header: it goes under the console named by its folder (GameCube, Wii, PS2, PS1 …) or **Unsure**, unticked until you tap it and choose.

## v2.30.3 tidy-ups

**Multi-track PS1.** Find games keeps a cue's text (`FoundGame.cueText`); Move / Copy adds one game with `EmuStore.addLinkedCue` (`Rom.cue` + `Rom.tracks`: FILE name → document URI, id from the first track's SHA-1). `playPath` links every track as `id_tN.bin` (fd paths) and writes the cue with its FILE lines pointed at the links, so PCSX ReARMed gets data and audio tracks. Multi-disc games with a cue per disc still use the first track of each disc (m3u).

**Battery.** `CrewLink.nap()` / `wake()` (from an `AppLifecycleListener` made in `CrewLinkService.build`): on pause / hide with no open session, transports stop (Nearby advertising + discovery, LAN beacon and sockets); on resume they start again. LAN beacon: every 2 s for 30 s, then every 10 s. Find games waits while the app is paused or hidden. PlayScreen already paused the core on pause; it now skips the 30 s autosave while paused or away (saving once on the way out). Home's 30 s clock refresh only runs when its tab is on screen and the app is in front.

**Arcade.** A console shows `kRowsShown` = 8 rows, then **Show all N** (built only when opened).

## v2.30.4 hotfix: moved folder

Cause (real phone): the user moved `/Black Book` to `/BlackBook`. The persisted tree grant survives a move, so `granted` stayed true, but `ExtStorageProvider` threw `Missing file for primary:Black Book` and the raw `PlatformException` reached the user.

- `ExtEmu.treeState(tree)` → `ok` / `nogrant` / `missing` / `readonly` (root document exists, is a directory, has `FLAG_DIR_SUPPORTS_CREATE`). `GameFolders.usable(c)` runs it before every folder operation (Scan, Add, move in, move existing games, Find games, BIOS copy); not ok → `folderGonePanel` (slide-up, "Choose it again" opens the picker).
- Paths come from the tree URI's document id (`rootDocId`, `treePath`), never a hard-coded name; spaces fine. "Black Book" / "black_book" count as the BlackBook folder itself.
- `relink(oldRoot)` after choosing a new root: each ROM / external game whose URI is under the old root and no longer exists (`docExists`) is found again by relative path (`findRel`, e.g. `Games/GameCube/x.iso`); still-working links are kept; `lost` counts the rest (snack points to Scan).
- `friendlyError(e)`: plain text for every error; never shows `PlatformException`.
- Dolphin launch path: uses the game's document URI (re-linked) and `docPath`, both derived from the id, so no name assumption.

Untested on phones: the moved-folder detection and re-link on a real provider.

**Nested BlackBook/BlackBook (real phone).** `setUp` lists the picked folder: `pickBase` uses it as the root when its name is BlackBook (`isBlackBookName`: case, spaces, `_`, `-`, `.` ignored) or it already holds Games / BIOS / Received; reuses a BlackBook-named child; only otherwise makes `BlackBook`. `GameFolders.nested()` finds an inner BlackBook holding Games/BIOS/Received; **Tidy up** (`tidy`) walks it: missing in outer → verified `importTo` move; same name + same SHA-1 → duplicate, inner copy deleted; same name, different SHA-1 → left inside (never overwritten). Empty folders are deleted bottom-up; library URIs follow moves (`_swapUri`). Untested on phones.

**Import of a file already in BlackBook (real phone, PS2).** `moveIn` first places the source: `docIdOf` (externalstorage document/tree URI, `file://`, `/sdcard`, `/storage/emulated/0`, SD-card volumes; media/downloads ids → unknown) and `relInRoot` (case-insensitive under `rootDocId`). Right folder → `adopt` (register in place, SHA-1 + size, no copy, no delete). Elsewhere in BlackBook → native `moveWithin` (`DocumentsContract.moveDocument`, a rename on the same volume), copy only if the provider can't. Otherwise the destination is checked for the same name or its `baseCopyName` (" (1)" stripped): same SHA-1 → `already`, nothing copied, deleting the source only offered when it is provably a different document. Native `importTo` also refuses to delete when source and copy are the same document id. `dupCopies` / `cleanDupCopies`: Game folders › **Clean up** removes "X (n).ext" files identical to "X.ext" in Games, re-pointing library links. Untested on phones.

## v2.31 controllers

`lib/controllers.dart`. `identify(vendor, product, name)` → `KnownPad` (DS4 054c:05c4/09cc/0ba0, DS5 054c:0ce6/0df2, Switch Pro 057e:2009, Xbox 045e / name, 8BitDo 2dc8 / name, USB PS2 adapters 0810:0001 and 0079:0006 (BUTTON_1..12: △ ○ ✕ □ L2 R2 L1 R1 Select Start L3 R3), twin 0e8f:0003 = 2 players, DS3 054c:0268 over OTG, generic). Position-based standard layout (bottom face = libretro B).
`PadProfile` (keys keycode→libretro id, dead zone, invert LY / RY, right-stick axis fix, stick-as-D-pad), stored per pad (`id|*`) and per console (`id|<system>`), pushed to `EmuHost.padProfiles` at game start with the keyboard player (`kbPlayer`, arrows / Z X A S / Q W / Enter / right Shift) and press-to-join. Touch and keyboard can be a player or Nobody; pads can be Nobody.
Panels: pairing helper (opens `Settings.ACTION_BLUETOOTH_SETTINGS`), mapping wizard (`MapWizard`, raw key events), test input (raw keys + axes), sticks. In game, `PadSession`: removed pad in use → pause with a note, slot kept; re-added → same slot, panel closes; `padJoin` → first free slot or "all taken"; `padMenu` (Start + Select) → pause; battery polled each minute, warn once below 15 % not charging.
Untested on phones: all of it (real pads, Bluetooth pairing, adapters, battery readings need Android 12+).

## v2.31.1 hat D-pad

Real phone (S24 Ultra, DualSense over Bluetooth): Android's DualSense / DS4 driver reports the D-pad as `AXIS_HAT_X` / `AXIS_HAT_Y` on `SOURCE_JOYSTICK` motion events, not `KEYCODE_DPAD_*`. `MainActivity.dispatchGenericMotionEvent` did reach `EmuHost.padMotion`, but raw mode (Test input, wizard) only sent axes, the in-game hat only reached ports set natively, and player 1 through Flutter never saw it (Flutter ignores hat axes).
Fix: `HatDpad` (pure Kotlin, JUnit `HatDpadTest`): hat → directions with threshold 0.5 (diagonals = two), diff → releases then presses. `EmuHost.hatKeys` turns each change into a synthetic `KeyEvent` (`KEYCODE_DPAD_*`, scan code `SYNTH`) that `MainActivity` sends through `dispatchKeyEvent`, so it goes wherever a real D-pad key goes (native ports, raw / wizard, Flutter for player 1). A shared per-device state drops a real D-pad key that repeats a hat press (no double-firing). Hat no longer feeds `portHat` / `p2Hat` directly; the stick-as-D-pad still does.
DualSense / DS4: Create/Share `BUTTON_SELECT`, Options `BUTTON_START`, PS `BUTTON_MODE` (pause menu), L3/R3 `THUMBL/THUMBR`. The touch-pad click comes from a separate Sony touch-pad input device: `EmuHost.touchpadClick` sends it as `BUTTON_16` from the matching controller; `sonyKeys` maps it to Select.
Wizard: Back (redo previous), Skip, Cancel (no save), `PopScope` back steps back; buttons inside `ExcludeFocus` (touch only).

**Uniform console cards (v2.31.1).** `PlatformTile`: row 1 badge · name · ⚙ (fixed height, scales with text up to 1.6x); row 2 `PlatformTile.summary` (one line, ellipsised); game rows or a one-line empty state; action row (+ Add, Open / Get app). Engine, licence, netplay hint and BIOS note moved to `PlatformTile.about`, shown at the top of the ⚙ panel. N64 keeps the shape, greyed. Test: equal heights and no overflow at 1x and 1.3x.

**Set up controls (v2.31.1).** PS2 / GameCube ⚙: `ExtHost.openControls(pkg)` starts the app's exported, permission-free activity whose name contains "Settings" (preferring control/input/pad), else its launch intent; the tip says controls are set inside that app, once. Dolphin master exports only `ui.main.MainActivity`, so Dolphin opens its main screen. Untested on phones.

> The user-facing guide to the Arcade (consoles, folders, BIOS, controllers, netplay, troubleshooting) is in the [README](../README.md#arcade), generated from `assets/help/guide.md`.

## v2.31.2: starting Dolphin (GameCube / Wii)
Read from Dolphin 2609a source (StartupHandler.kt, EmulationActivity.kt, ContentHandler.kt, Boot.cpp):
- Only `ui.main.MainActivity` (and AppLinkActivity for its own links) is exported; EmulationActivity is not. StartupHandler takes ClipData, then data, then `AutoStartFiles`, then `AutoStartFile`, and passes the strings to EmulationActivity as `SelectedGames`. No NPE path for missing Riivolution / Wii extras (they default to false).
- Native boot calls `File::Exists`, opens the disc by fd through `ContentHandler.openFd(unmangle(uri))`, and reopens and resolves related files by "mangled" child paths that `getChild()` turns into `buildChildDocumentsUriUsingTree` queries on the URI's tree.
- Black Book's links were rooted at Black Book's own tree (`tree/primary%3ABlackBook/document/…`). The one-off grant covers that exact URI, so the first open works (the game starts loading), but later lookups under a tree Dolphin has no grant for fail, giving a black screen or a crash.
- The fix copies ES-DE and Daijishou: `ACTION_MAIN` to MainActivity with only the `AutoStartFile` extra, and the value is the same document re-rooted under the console folder's tree (`tree/primary%3ABlackBook%2FGames%2FGameCube/document/…`). That is the exact form Dolphin's game list builds for a folder added in Dolphin, so Dolphin's own persisted grant covers it. Launch methods (GameCube ⚙): Auto, AutoStartFile (link), File path (All files access), Open Dolphin only.

## v2.31.3: Dolphin still failing with every launch method
- ES-DE's rule (es_find_rules.xml): `org.dolphinemu.dolphinemu/.ui.main.TvMainActivity`; es_systems gc: `ACTION_MAIN`, `CATEGORY_LEANBACK_LAUNCHER`, `AutoStartFile=%ROMSAF%`, and **no** `%ACTIVITY_CLEAR_TASK%` (ES-DE adds it for many other emulators, but not Dolphin).
- Black Book added `FLAG_ACTIVITY_CLEAR_TASK` for Dolphin (since 2.30.2). In Dolphin 2609a, `EmulationActivity.onDestroy()` only closes settings; it does not stop the core. So clearing the task tears down the screen but leaves a core running, and `ignoreLaunchRequests` (static) can stay set. The next boot then lands on a live core (black screen, then a crash), and Dolphin stays broken, even for games started inside it, until it is force-stopped. That would explain why every Launch method failed in a row.
- Now: NEW_TASK only, no CLEAR_TASK, no data or ClipData. MainActivity (Auto) or TvMainActivity (Like ES-DE). The SAF value is rebuilt natively with `DocumentsContract.buildDocumentUriUsingTree(buildTreeDocumentUri(...))`, the same calls Dolphin's folder scan uses (ContentHandler.getChild / doFileSearch), so '!!', '()' and ',' are encoded identically (Uri.encode keeps `_-!.~'()*` and encodes ',' as %2C). File path is sent decoded.
- Launch log (GameCube ⚙) records action, component, categories, flags, data, ClipData and extras of every intent.
- Emulator check: not run. /dev/kvm is not accessible to the build user, so an x86_64 Android emulator would be far too slow to boot Dolphin.

## v2.31.4: the real cause
The user's Dolphin warning showed `…Double Dash!! (USA).nkit.iso (1)" does not exist`. `ExternalStorageProvider.createDocument` with `application/octet-stream` treats the whole name as the base, so a name clash during import or move produced `name.ext (1)`. Black Book stored that document, and the file was later renamed or the copy removed, so every launch method pointed Dolphin at a file that wasn't there. Dolphin then hung on a black screen (ANR). The earlier rotation and CLEAR_TASK theories were not the cause.
Fixes: `resolveDoc` before every launch (the stored link if it opens, else the sibling with the clean name, else the only one with the same size; the entry is repaired); `createUnique` (checks children first, puts "(N)" before the whole extension, and renames back if the provider changed the name); importTo reuses a same-name, same-size file (verified by SHA-1); moveWithin undoes a provider suffix; a one-time `repairNames` pass on startup renames `*.ext (N)` files back when free and re-points ExtStore and EmuStore entries.


## v2.31.5: controller presets and the on-screen overlay

Researched from Dolphin's source (master, matches 2609) and NetherSX2 / AetherSX2 documentation.

**Dolphin**
- User folder: `Android/data/org.dolphinemu.dolphinemu/files` (`getExternalFilesDir(null)`), or the legacy `/sdcard/dolphin-emu` if it already exists and Dolphin has storage access.
- Profiles: `Config/Profiles/GCPad/<name>.ini` and `Config/Profiles/Wiimote/<name>.ini`, saved and loaded in Dolphin under Settings › GameCube / Wii Input › Port › Profile. Per game, `GameSettings/<ID>.ini` `[Controls] PadProfile1 = <name>` loads one automatically (not used by Black Book yet).
- Overlay: `Config/Dolphin.ini` `[Android] ShowInputOverlay` (BooleanSetting `MAIN_SHOW_INPUT_OVERLAY`, default true). There is **no launch intent extra** for it. EmulationActivity only reads SelectedGames, Riivolution, SystemMenu and its own state extras.
- Access: Dolphin ships a DocumentsProvider (`features/DocumentProvider.kt`, authority `org.dolphinemu.dolphinemu.user`, enabled on Android 7+) exposing its user folder with create, write, rename and delete. Black Book opens Android's tree picker at `content://org.dolphinemu.dolphinemu.user/document/root`. The user picks it, and the persisted grant is used to read the profile folders, write a profile, and set ShowInputOverlay = False (after writing a backup). Dolphin re-saves Dolphin.ini from memory, so it must be closed first.

**NetherSX2 / AetherSX2** (closed source)
- Data in `Android/data/xyz.aethersx2.android/files` (inputprofiles, gamesettings, memcards, sstates, …). Input profiles are `.ini` under `inputprofiles`, saved and loaded in Controller Settings. Per game: Game Properties › General › Input Profile.
- Overlay: Settings › Controller Settings › Touchscreen › Touchscreen Controller View = None. No known launch extra or shared config file.
- No DocumentsProvider is documented, and Android 11+ blocks other apps from Android/data. Black Book only saves the file to Downloads and shows the steps (copy with a file manager, or Settings › Transfer Data › Import).

**Sharing**: the preset is sent as a normal Crew Link file (`kind: file`, meta `preset`, `pk`), up to 256 KB, and is also added to the receiver's preset list.

## v2.31.6: getting presets out, Set up Dolphin

- Save writes `Downloads/Black Book/<name>.ini` (MediaStore, no permission on Android 10+). Share uses share_plus, which hands the file to the share sheet through its own FileProvider.
- Set up Dolphin: with the Dolphin user-folder grant, it writes `assets/presets/dolphin_default_gcpad.ini` to `Config/Profiles/GCPad/Black Book default.ini`, then sets `[Android] ShowInputOverlay = False` (with a backup). The bundled file is a **placeholder** (comments only). `isPlaceholderProfile` detects it, and then only the overlay step runs. To fill the slot, replace the asset with the user's real profile .ini; a test checks it is still a placeholder, so update that test at the same time.

## v2.31.7: the bundled default profile

- `assets/presets/dolphin_default_gcpad.ini` is the user's own PS5 DualSense profile, exported from Black Book. It is a plain `[Profile]` section of input bindings: `Device = Android/1/DualSense Wireless Controller`, buttons, sticks, triggers, D-pad, rumble and the Triforce coin. No personal data.
- Set up Dolphin writes it to `Config/Profiles/GCPad/Black Book default.ini`, then makes it active the way Dolphin's Profile › Load does. It copies the `[Profile]` keys into `Config/GCPadNew.ini` `[GCPad1]`, replacing that section only (other ports untouched), after backing up the file to `GCPadNew.ini.blackbook-backup`. Dolphin must be closed, or it re-saves GCPadNew.ini from memory.
- `Device = Android/1/…` is the controller's index on the phone that exported it. Another phone may number it differently, which is why the panel tells the user to Load the profile by hand if the buttons don't respond.
- Dolphin settings file card: Copy reads `Config/Dolphin.ini` through the same grant into a local copy (pref `bb_dolphin_ini_v2317`, at most 256 KB). Save and Share work like the presets. To Dolphin asks first, backs up the current file to `Dolphin.ini.blackbook-backup`, then writes the copy.

## v2.31.8: merging Dolphin defaults, game folders

- Set up Dolphin merges `kDolphinDefaults` into the existing `Config/Dolphin.ini` with `iniSet`, one key at a time, after a backup: `[Analytics] Enabled = False, PermissionAsked = True`; `[General] RecursiveISOPaths = True`; `[Android] ShowInputOverlay = False, EmulationOrientation = 0` (the orientation only when the key is missing, since v2.39.4); `[DSP] DSPThread = True`. These come from the user's working Dolphin.ini. Its `[Analytics] ID`, `WirelessMac`, `LastPlatformTab` and ISOPath entries are not bundled, and a test enforces that.
- Game folders: `ISOPathN` holds a SAF tree URI. Dolphin can only read it if Dolphin itself holds a persisted grant, which it takes in its own folder picker (takePersistableUriPermission) before it writes the entry. Black Book's grant can't be handed on: persistable grants aren't transferable, and a FLAG_GRANT on an intent is temporary and per-URI. There is also no API to read another app's grants. So Black Book never writes ISOPath entries. It reads them: a BlackBook/Games/GameCube or /Wii entry means Dolphin added the folder itself and holds the grant. Missing ones get the Add folder step.

## v2.31.9: Wii Remote profiles

- From Dolphin source: GameCube uses `InputConfig("GCPadNew", "Pad", "GCPad", …)` and Wii uses `InputConfig(WIIMOTE_INI_NAME = "WiimoteNew", "Wii Remote", "Wiimote", …)`. Profiles are in `Config/Profiles/GCPad/` and `Config/Profiles/Wiimote/` (not WiimoteNew). The active settings are in `Config/GCPadNew.ini [GCPad1]` and `Config/WiimoteNew.ini [Wiimote1]`. `Source` is in the same section: 0 none, 1 emulated (the default for Wii Remote 1), 2 real.
- Extensions aren't separate folders. A Wii Remote profile holds `Extension = Nunchuk|Classic|…` plus `Nunchuk/…`, `Classic/…` keys, so a profile is copied and applied whole.
- Copy from Dolphin now lists `Config/Profiles`, matches subfolders case-insensitively (GCPad, Wiimote, and also accepts WiimoteNew), and reads each folder on its own, so one folder failing doesn't stop the others. The message gives the GameCube and Wii counts. In v2.31.8 both folders were read in one loop with no error handling, so a failure reading Wiimote went unreported.
- `assets/presets/dolphin_default_wiimote.ini` is a placeholder (comments only). Once a real profile replaces it, Set up Dolphin writes it to `Profiles/Wiimote/Black Book default.ini` and replaces `WiimoteNew.ini [Wiimote1]` with its keys plus `Source = 1`, after a backup. Update the placeholder test at the same time.

## v2.31.10: the bundled Wii Remote profile

- `assets/presets/dolphin_default_wiimote.ini` is the user's own PS5 DualSense Wii Remote profile. It maps the buttons and D-pad, uses the phone's accelerometer and gyro for motion, puts the Sideways toggle and hold on the triggers, sets `Extension = Nunchuk` and keeps rumble. No personal data and no MAC address (a test checks).
- The profile has `Extension = Nunchuk` but no `Nunchuk/…` bindings, so Nunchuk inputs are unmapped until the user sets them in Dolphin.
- Set up Dolphin writes it to `Config/Profiles/Wiimote/Black Book default.ini`, then replaces `WiimoteNew.ini [Wiimote1]` with its keys plus `Source = 1` (emulated), after a backup to `WiimoteNew.ini.blackbook-backup`.

## v2.31.11: stale Dolphin grant after reinstall; checklist

- Cause: reinstalling Dolphin re-creates its DocumentsProvider. Black Book's persisted tree grant for `content://org.dolphinemu.dolphinemu.user/tree/root` either drops out of `persistedUriPermissions` or the provider refuses it with "Permission Denial … requires that you obtain access using ACTION_OPEN_DOCUMENT". The panel only checked that a tree was stored.
- Native `treeCheck` returns `ok` only if the grant is in `persistedUriPermissions` with read and write AND a query of the tree's root document succeeds. SecurityException or IllegalArgumentException gives `gone`, anything else `error`. `forget` now releases both read and write.
- Every Dolphin folder action goes through `_dolphinTree`. A `gone` grant is released and cleared, the user sees `kReconnectMsg`, and the picker opens at Dolphin's root (`EXTRA_INITIAL_URI`), then the action carries on with the new tree. An access error part-way (`isAccessError`) does the same through `dolphinFail`, and Set up Dolphin re-runs once. All other errors go through `plainError`, which never shows the raw exception.
- The checklist (`DolphinState`, `readDolphinState`) shows: installed, `treeCheck`, and Dolphin.ini read live (ISOPath entries for the folders, ShowInputOverlay for the Set up tick, plus the stored result of the last Set up). It re-checks when Black Book comes back to the front. The next step is install → connect → open once → folders → setup → done. **App info** opens `ACTION_APPLICATION_DETAILS_SETTINGS` for Force stop.

## v2.31.12: guided set-up flows

- `lib/setup_flow.dart`: `setupFlowPanel` ("Set up Dolphin" / "Set up NetherSX2") with the shared `SetupList` (numbered rows, ticks, the next step highlighted, one primary button).
- Dolphin steps: install (ExtLauncher, re-checked on resume), open once, add folders, connect (live `treeCheck`), apply (`setupDolphin`). Until the folder is connected Black Book can't read Dolphin.ini, so steps 2 and 3 go by what the user tapped (`SetupMarks`) and are then checked against Dolphin.ini.
- NetherSX2 steps: install (auto), open once (BIOS from your own console, games folder), controls (Touchscreen Controller View › None). The last two are ticked by the user, since there's no shared folder.
- Auto-open: `maybeAutoSetup` runs once per app and reason ('settings' the first time ⚙ opens, 'play' the first Play while unfinished), and never once the flow was last seen complete (`bb_setup_done_v23112`).
- ⚙ panel order: `SetupRow` ("Dolphin: all set ✓" or "Set up Dolphin"), app status, Launch method, get / choose app, then EXTRA TOOLS (Controller presets, Dolphin settings file, Controls in Dolphin, launch log), then the per-game Test list.

## v2.32: links and saves under the new Crew security

- Link cable, netplay invites, Dolphin netplay invites, duels and game saves all run over Crew Link, which now uses
  Noise XX between v2.32 phones (see docs/crewlink.md). The emulator side hasn't changed.
- Sent game saves are encrypted end to end like any file. The save-only rules (`saveProblem`) and the 8 MB save cap
  are the same. Games, discs and BIOS files are still never accepted as saves.
- Dolphin's own netplay traffic (port 2626) is Dolphin's protocol and is not encrypted by Black Book. Only the invite
  is sent over Crew Link.


## Dolphin netplay settings (v2.33, `lib/netplay_ini.dart`, `lib/dolphin_netplay.dart`)
Written into the user's own `Config/Dolphin.ini` through the folder they connected (SAF tree, the same grant as Controller presets). No other app's private storage is touched.
- Before writing: the user confirms Dolphin is closed (Dolphin saves its in-memory settings over the file when it exits), the current file is copied to `Config/Dolphin.ini.blackbook-backup`.
- Host (`netplayHostIni`): `[NetPlay]` `Nickname`, `NetworkMode` (fixeddelay), `BufferSize` (5), `SyncSaves`, `SyncCodes`, `TraversalChoice` (direct | traversal), `HostPort` (2626).
- Guest (`netplayGuestIni`): `Nickname`, `TraversalChoice`, then `Address` + `ConnectPort` (direct) or `HostCode` (traversal).
- Only `[NetPlay]` keys are written; `[Core] CPUThread` is read for the Dual Core warning. The analytics ID, MAC and folder paths are never read out, copied or sent.
- Pre-flight over Crew Link (`inv` / `ans` on channel `dnp`): SHA-1 of the game (compared, never sent with the file), Dolphin version (`dolphinBuild`), and each side's Dual Core flag (`dc`). The invite also carries `hc` (host code) for internet play.
- WhatsApp / paste invite: `NetplayCode` (`BBNP1:` + base64url JSON: game, hash, version, address/port or host code). The guest's Black Book checks hash and version locally, then fills in Dolphin.
- Dolphin's netplay screens aren't exported, so Black Book opens Dolphin's home screen with the steps (⋮ › Netplay › Host / Connect). Untested on phones in v2.33.
- The link cable, netplay and Dolphin invites use the shared Crew Link (v2.33.1); if it's off they ask to turn it on.
- Shares and backups (v2.33.2) can leave out single items; games and saves are not affected.
- Set up Dolphin (v2.33.3): close Dolphin first; Black Book reads back GCPadNew.ini / WiimoteNew.ini and the profiles and checks the Buttons/ keys are there.
- v2.34: no emulator changes.
- v2.35: no emulator changes.


## v2.35.1: Show contents, Apply to port, Auto-apply (`lib/presets.dart`)
- **Show contents** (every config/controller card): reads the live file when opened (Dolphin.ini and GCPadNew.ini / WiimoteNew.ini through the Dolphin folder you connected; profiles from Black Book's copy). Monospace, grouped by section, key count and read time; missing `Buttons/` keys for a GC pad (A B X Y Z Start) or Wii Remote (A B 1 2 - + Home) are marked in red.
- **Apply to port…**: pick port 1–4 (default 1), the close-Dolphin check runs, the old file is saved as `.blackbook-backup`, the profile goes into `[GCPadN]` / `[WiimoteN]` (Wii gets `Source = 1`), then the file is read back and checked (`applyProfileToPort`).
- **Auto-apply on Dolphin launch**: one profile and port; Black Book re-applies it just before it starts a Dolphin game (quietly; never blocks the launch).
- Nothing here bundles or downloads ROMs or BIOS files; no analytics ID or MAC address is ever written.


## v2.36: Arcade has its own tab
Arcade is now the sixth tab on the bottom bar (it was a Home tile). The hero gets a "Last played…" line so it is the same height as the others. Cores are unchanged and reused from the cache (mgba, bsnes, clownmdemu, pcsx_rearmed).


## v2.36.1: Ref is a tab again; Arcade stays tab 6
The bottom bar is Home · Assets · Jobs · Parts · Team · Arcade · Ref. Arcade is unchanged (tab index 5). Cores still reuse the cache.

## v2.37.1
No emulation changes. All 4 cores are reused from the cache.

## v2.37.2
No emulation changes. All 4 cores are reused from the cache.

## v2.37.3
No emulation changes. All 4 cores are reused from the cache.

## v2.38
No emulation changes. All 4 cores are reused from the cache. Arcade saves still go in a backup; games and BIOS files still do not.

## v2.38.1
No emulation changes. All 4 cores are reused from the cache.

## v2.38.2
No emulation changes. All 4 cores are reused from the cache.

## v2.38.3
No emulation changes. All 4 cores are reused from the cache.

## v2.38.4
No emulation changes. All 4 cores are reused from the cache.

## v2.38.5
No emulation changes. All 4 cores are reused from the cache.

## v2.38.6
No emulation changes. All 4 cores are reused from the cache. Game save states are streamed on restore, and an empty save file no longer breaks a backup.

## v2.39
No emulation changes. All 4 cores are reused from the cache.
- Arcade files now travel in a Full transfer and in the new **Arcade transfer** (`lib/arcade_transfer.dart`): `EmuStore.arcadeInventory()` lists every game file (app storage and, through `ArcadeTransfer.openLinked`, the granted BlackBook folder), save, save state and other per-game file under the Arcade folder. BIOS (`system/`) and scratch (`tmp/`, `play/`) are never listed. Linked PS1 multi-track games are sent as local tracks with a rewritten cue sheet.
- On the receiving phone a merge adds games, saves and states only where nothing exists yet, keeps existing files and records, and calls `refreshPresent` so the games show as present. Cover art does not exist in the app. Dolphin / NetherSX2 ExtGame links are not transferred.
- Policy: the app still never bundles, downloads or links games or BIOS. Only the person's own imported files move, to a team member they choose, over the encrypted Team Link, after Accept.

## v2.39.1
No emulation changes. All 4 cores are reused from the cache.
- Cause of "Permission Denial … ACTION_OPEN_DOCUMENT" on a received game: `EmuStore.restore` kept the sender's `content://` link (`uri`, `cue`, `tracks`) on new records and `mergeArcadeBatch` left an existing record alone, so `playPath` opened a link this phone had no grant for. Now `restore` and the merge drop a link this phone cannot open (`ArcadeTransfer.linkReadable`, native `docExists`), `repairLinks()` (run by `refreshPresent` and before play) points a record at the copy in app storage or marks it needing its file, and `ensureGameFile` / `playErrorText` give plain messages.
- `mergeArcadeBatch` checks a single-file game against its id (first 16 hex of SHA-1), refuses a mismatch and replaces a game file of the wrong size.
- Console games (PS2 NetherSX2, GameCube/Wii Dolphin: `ExtStore`) are listed by `arcadeInventory(consoles: true)` as role `ext` (`ext/<id>/<name>`, read through the link in chunks) and placed by `GameFolders.moveIn` into the receiver's BlackBook folder, then added to `ExtStore`. Not part of a Full transfer.
- `arcadeInventory` closes the file handles it opened (`closeFds`).

## v2.39.4
- GameCube / Wii (Dolphin): ⚙ › **Screen direction** (`dolphin_direction`, `presets.dart` `dolphinScreenDirection`) reads and writes only `[Android] EmulationOrientation` in `Config/Dolphin.ini` through the existing `readRel` / `writeRel` tree, after `confirmDolphinClosed`, with the `.blackbook-backup` copy first. Values: 0 Landscape, 1 Portrait, 8 Reverse landscape, -1 Auto; a missing, blank or unknown value reads as 0. It is one Dolphin setting shared by GameCube and Wii.
- `kDolphinDefaults` still lists `EmulationOrientation = 0`, but `mergeDolphinDefaults` (Set up Dolphin) writes it only when the key is missing or blank (`kDolphinKeepIfSet`). No other default changed. Tests: `test/v2394_direction_test.dart`.

## v2.39.3
- No emulation change. On Import, Arcade is three rows (`arcade_games`, `arcade_saves`, `arcade_states`); games are kept only if ticked or referenced by a ticked save/state. ROMs and BIOS are still never bundled by the app.

## v2.39.2
- No emulation change. Arcade transfer now sends only the items ticked in the picker (`lib/arcade_pick.dart`: `arcadeGroups`, `ArcadePick`, `ArcadePicker`); `ArcadeInventory.subset` keeps game records only for games with a ticked file.
