#!/usr/bin/env python3
"""Builds bblink.gb: a tiny Game Boy serial test ROM (Black Book, MIT). Hold A at boot = clock owner.
The clock owner sends 0..255 with the internal clock; the other side answers (i + 0x40) & 0xFF with the external
clock. Every received byte is stored at WRAM C100+i, and C0FF = 0xAA when all 256 are done."""
import sys
code, labels, fix = bytearray(), {}, []
def emit(*b): code.extend(b)
def L(n): labels[n] = 0x150 + len(code)
def jr(op, n): emit(op, 0); fix.append((len(code) - 1, n))
emit(0xF3); emit(0x31, 0xFF, 0xDF)                 # di; ld sp,$DFFF
emit(0x3E, 0x10, 0xE0, 0x00)                       # ld a,$10; ldh ($00),a (select buttons)
emit(0xF0, 0x00, 0xF0, 0x00, 0xF0, 0x00, 0xF0, 0x00)
emit(0xE6, 0x01, 0x47)                             # and 1; ld b,a  (0 = A held = clock owner)
emit(0x21, 0x00, 0xC1, 0x0E, 0x00)                 # ld hl,$C100; ld c,0
L('loop'); emit(0x78, 0xB7); jr(0x20, 'slave')     # ld a,b; or a; jr nz,slave
emit(0x79, 0xE0, 0x01, 0x3E, 0x81, 0xE0, 0x02); jr(0x18, 'wait')
L('slave'); emit(0x79, 0xC6, 0x40, 0xE0, 0x01, 0x3E, 0x80, 0xE0, 0x02)
L('wait'); emit(0xF0, 0x02, 0xCB, 0x7F); jr(0x20, 'wait')
emit(0xF0, 0x01, 0x22, 0x0C); jr(0x20, 'loop')     # ldh a,(SB); ld (hl+),a; inc c; jr nz,loop
emit(0x3E, 0xAA, 0xEA, 0xFF, 0xC0)                 # ld a,$AA; ld ($C0FF),a
L('done'); jr(0x18, 'done')
for at, n in fix:
    off = labels[n] - (0x150 + at + 1)
    code[at] = off & 0xFF
rom = bytearray(32768)
rom[0x100:0x104] = bytes([0x00, 0xC3, 0x50, 0x01])
rom[0x104:0x108] = bytes([0xCE, 0xED, 0x66, 0x66])  # first logo bytes: mGBA's 'is this a GB ROM' check
rom[0x134:0x13C] = b'BBLINK\0\0'
rom[0x150:0x150 + len(code)] = code
c = 0
for i in range(0x134, 0x14D): c = (c - rom[i] - 1) & 0xFF
rom[0x14D] = c
open(sys.argv[1] if len(sys.argv) > 1 else 'bblink.gb', 'wb').write(rom)
