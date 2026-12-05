# Builds two tiny homebrew test ROMs (written here from scratch, no game data):
#  np_snes.sfc: reads both SNES joypads every loop and adds them into WRAM $0000/$0002, so the
#               emulator state depends on both players' inputs (netplay desync test).
#  np_md.bin:   a Mega Drive cartridge that idles in a loop (load/run smoke test).
import struct, sys
out = sys.argv[1] if len(sys.argv) > 1 else '.'
r = bytearray(b'\xff' * 0x8000)
code = bytes([0x78, 0x18, 0xFB, 0xE2, 0x20, 0xA9, 0x01, 0x8D, 0x00, 0x42, 0xC2, 0x20,
  0xAD, 0x18, 0x42, 0x18, 0x6D, 0x00, 0x00, 0x8D, 0x00, 0x00,
  0xAD, 0x1A, 0x42, 0x0A, 0x6D, 0x02, 0x00, 0x8D, 0x02, 0x00])
loop = 12
code += bytes([0x80, (loop - (len(code) + 2)) & 0xFF])
r[0:len(code)] = code
r[0x7FC0:0x7FD5] = b'BLACK BOOK NETPLAY   '
r[0x7FD5] = 0x20; r[0x7FD6] = 0; r[0x7FD7] = 0x05; r[0x7FD8] = 0; r[0x7FD9] = 1; r[0x7FDA] = 0; r[0x7FDB] = 0
for v in range(0x7FE0, 0x8000, 2): r[v:v+2] = struct.pack('<H', 0x8000)
r[0x7FDC:0x7FE0] = b'\xff\xff\x00\x00'
s = sum(r) & 0xFFFF
r[0x7FDC:0x7FE0] = struct.pack('<HH', s ^ 0xFFFF, s)
open(f'{out}/np_snes.sfc', 'wb').write(r)
m = bytearray(0x10000)
m[0:8] = struct.pack('>II', 0x00FFFE00, 0x200)
for v in range(8, 0x100, 4): m[v:v+4] = struct.pack('>I', 0x200)
m[0x100:0x110] = b'SEGA MEGA DRIVE '
m[0x120:0x150] = b'BLACK BOOK NETPLAY TEST'.ljust(48)
m[0x1A0:0x1A8] = struct.pack('>II', 0, len(m) - 1)
m[0x1F0:0x1F3] = b'JUE'
m[0x200:0x202] = b'\x60\xFE'
open(f'{out}/np_md.bin', 'wb').write(m)
# np_psx.exe: a PlayStation executable (PS-X EXE) that idles in a loop (load/run smoke test, no BIOS needed: HLE).
e = bytearray(4096)
e[0:8] = b'PS-X EXE'
e[0x10:0x14] = struct.pack('<I', 0x80010000)   # pc
e[0x18:0x20] = struct.pack('<II', 0x80010000, 2048)
e[0x30:0x34] = struct.pack('<I', 0x801FFF00)   # sp
e[0x4C:0x4C+55] = b'Sony Computer Entertainment Inc. for North America area'
e[2048:2056] = struct.pack('<II', 0x08004000, 0)  # j 0x80010000; nop
open(f'{out}/np_psx.exe', 'wb').write(e)
