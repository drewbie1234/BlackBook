# clownmdemu (Mega Drive / Genesis core) for Black Book

- Licence: GNU AGPL v3 (core and libretro frontend), 0BSD (clowncd). Texts in `docs/licences/clown*`.
  Chosen over Genesis Plus GX and PicoDrive, whose licences forbid commercial use.
- Source: https://github.com/Clownacy/clownmdemu-libretro at commit `d43c2708b0a31c285ce16724b6c4a2e92af07346` (2026-10-02),
  with submodules `common` 347ea31 and `libretro-common` e9a4ccc. Used unmodified.
- Build (arm64): `cmake -G Ninja -B build-a64 -DCMAKE_TOOLCHAIN_FILE=$NDK/build/cmake/android.toolchain.cmake -DANDROID_ABI=arm64-v8a -DCMAKE_BUILD_TYPE=Release && ninja -C build-a64`,
  then strip `clownmdemu_libretro.so` to `jniLibs/arm64-v8a/libclownmdemu_libretro.so`.
