# PCSX ReARMed (PlayStation core) for Black Book

- Licence: GNU GPL v2 (text in `docs/licences/pcsx_rearmed-GPLv2.txt`). Bundled deps: lightrec/GNU lightning (LGPL/GPL), libchdr (BSD-3), zstd/miniz/LZMA (BSD/MIT/public domain).
- Source: https://github.com/libretro/pcsx_rearmed at commit `c8816799b50388e61cfe237fe2cdbb7d8175f20a` (2026-10-02), used unmodified.
- Build (arm64): `cd jni && $NDK/ndk-build APP_ABI=arm64-v8a`, strip `libs/arm64-v8a/libretro.so` to `jniLibs/arm64-v8a/libpcsx_rearmed_libretro.so`.
- Host build for tests: `make -f Makefile.libretro`.
- No BIOS is included. Without one the core uses its built-in HLE BIOS; users can import their own BIOS dump (Arcade › Cores & licences › PlayStation BIOS).
