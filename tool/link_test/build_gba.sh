#!/bin/sh
# Builds gba_link.gba with the NDK clang, reusing the crt0/linker script of tool/gba_test_rom.
set -e
cd "$(dirname "$0")"; G=../gba_test_rom
T=$(ls -d "${ANDROID_HOME:-$HOME/sdk/android}"/ndk/*/toolchains/llvm/prebuilt/linux-x86_64/bin | tail -1)
$T/clang --target=armv4t-none-eabi -mcpu=arm7tdmi -marm -O2 -ffreestanding -nostdlib -fno-builtin -c gba_link.c -o /tmp/bl_main.o
$T/clang --target=armv4t-none-eabi -mcpu=arm7tdmi -c $G/crt0.s -o /tmp/bl_crt0.o
$T/ld.lld -T $G/gba.ld /tmp/bl_crt0.o /tmp/bl_main.o -o /tmp/bl.elf
$T/llvm-objcopy -O binary /tmp/bl.elf gba_link.gba
python3 -c "
b=bytearray(open('gba_link.gba','rb').read());c=0
for i in range(0xA0,0xBD):c=(c-b[i])&0xFF
b[0xBD]=(c-0x19)&0xFF
while len(b)%256:b.append(0)
open('gba_link.gba','wb').write(b)"
echo built gba_link.gba
