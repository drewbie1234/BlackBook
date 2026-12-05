# bsnes (SNES core) for Black Book

- Licence: GNU GPL v3 (bsnes), ISC (libco/nall), MIT (SameBoy parts). Texts in `docs/licences/bsnes-*`.
- Source: https://github.com/libretro/bsnes-libretro at commit `05439f96121d2b9d7ad7a5fc1f29d7eebdcc8c43` (2026-09-19).
- Change: `bsnes.patch` (one line): with entropy set to None the random generator gets a fixed seed instead of the clock,
  so two phones in netplay start with identical emulator state. Nothing else is changed.
- Build (arm64): `cd bsnes/target-libretro/jni && $NDK/ndk-build APP_ABI=arm64-v8a`, then
  `llvm-strip --strip-unneeded libs/arm64-v8a/libretro.so -o .../jniLibs/arm64-v8a/libbsnes_libretro.so`.
- Host build for the tests: `make target=libretro binary=library` (gives `bsnes_libretro.so`).
