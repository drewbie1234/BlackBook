#!/bin/sh
# Builds bbtest.gba (Black Book homebrew test ROM, MIT) with the Android NDK's clang. Not shipped in the app.
set -e
cd "$(dirname "$0")"
T=$(ls -d "${ANDROID_HOME:-$HOME/sdk/android}"/ndk/*/toolchains/llvm/prebuilt/linux-x86_64/bin | tail -1)
$T/clang --target=armv4t-none-eabi -mcpu=arm7tdmi -marm -O2 -ffreestanding -nostdlib -fno-builtin -c main.c -o /tmp/bb_main.o
$T/clang --target=armv4t-none-eabi -mcpu=arm7tdmi -c crt0.s -o /tmp/bb_crt0.o
$T/ld.lld -T gba.ld /tmp/bb_crt0.o /tmp/bb_main.o -o /tmp/bb_rom.elf
$T/llvm-objcopy -O binary /tmp/bb_rom.elf bbtest.gba
python3 - <<'PY'
b = bytearray(open('bbtest.gba', 'rb').read())
c = 0
for i in range(0xA0, 0xBD): c = (c - b[i]) & 0xFF
b[0xBD] = (c - 0x19) & 0xFF   # header complement check
while len(b) % 256: b.append(0)
open('bbtest.gba', 'wb').write(b)
PY
echo built bbtest.gba
