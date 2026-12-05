import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/find_games.dart';

void main() {
  late Directory dir;
  File put(String rel, int size, void Function(Uint8List b) fill) {
    final b = Uint8List(size); fill(b);
    final f = File('${dir.path}/$rel')..createSync(recursive: true); f.writeAsBytesSync(b); return f;
  }
  void ascii(Uint8List b, int o, String s) { for (var i = 0; i < s.length; i++) { b[o + i] = s.codeUnitAt(i); } }
  void be(Uint8List b, int o, int v) { b[o] = v >> 24 & 255; b[o + 1] = v >> 16 & 255; b[o + 2] = v >> 8 & 255; b[o + 3] = v & 255; }
  void le(Uint8List b, int o, int v) { b[o] = v & 255; b[o + 1] = v >> 8 & 255; b[o + 2] = v >> 16 & 255; b[o + 3] = v >> 24 & 255; }
  // An ISO 9660 disc with 'PLAYSTATION' and a SYSTEM.CNF saying [boot]
  void disc(Uint8List b, int ss, int skip, String boot) {
    final p = 16 * ss + skip;
    b[p] = 1; ascii(b, p + 1, 'CD001'); ascii(b, p + 8, 'PLAYSTATION');
    le(b, p + 156 + 2, 22); le(b, p + 156 + 10, 2048);
    final r = 22 * ss + skip; b[r] = 44; le(b, r + 2, 23); b[r + 32] = 12; ascii(b, r + 33, 'SYSTEM.CNF;1');
    ascii(b, 23 * ss + skip, '$boot = cdrom:\\SLUS_000.01;1');
  }
  void gb(Uint8List b, int cgb) { b.setAll(0x104, [0xCE, 0xED, 0x66, 0x66, 0xCC, 0x0D, 0x00, 0x0B]); b[0x143] = cgb; }
  void gba(Uint8List b, int seed) { b.setAll(4, [0x24, 0xFF, 0xAE, 0x51, 0x69, 0x9A, 0xA2, 0x21]); b[200] = seed; }

  setUp(() async => dir = await Directory.systemTemp.createTemp('find'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('consoles by type and header; cue/bin and discs grouped; BIOS; BlackBook, duplicates and owned games skipped', () async {
    put('Tetris.gb', 0x8000, (b) => gb(b, 0));
    put('Zelda DX.gb', 0x8000, (b) => gb(b, 0x80));           // CGB flag: Game Boy Color
    put('roms/Golden Sun.gba', 4096, (b) => gba(b, 1));
    put('roms/copy/Golden Sun (1).gba', 4096, (b) => gba(b, 1)); // same file twice
    put('Owned.gba', 4096, (b) => gba(b, 9));                    // already in the library
    put('Mario.sfc', 0x10000, (b) { b[0x7FDC] = 0x34; b[0x7FDD] = 0x12; b[0x7FDE] = 0xCB; b[0x7FDF] = 0xED; });
    put('Sonic.bin', 4096, (b) => ascii(b, 0x100, 'SEGA MEGA DRIVE'));
    put('ps1/Crash.bin', 24 * 2352, (b) => disc(b, 2352, 24, 'BOOT'));
    File('${dir.path}/ps1/Crash.cue').writeAsStringSync('FILE "Crash.bin" BINARY\r\n  TRACK 01 MODE2/2352\r\n    INDEX 01 00:00:00\r\n');
    put('ps1/FF7 (Disc 1).bin', 24 * 2352 + 1, (b) => disc(b, 2352, 24, 'BOOT'));
    put('ps1/FF7 (Disc 2).bin', 24 * 2352 + 2, (b) => disc(b, 2352, 24, 'BOOT'));
    put('GT4.iso', 24 * 2048, (b) => disc(b, 2048, 0, 'BOOT2'));
    put('Melee.iso', 4096, (b) => be(b, 0x1C, 0xC2339F3D));
    put('Wii Sports.iso', 4096, (b) => be(b, 0x18, 0x5D1C9EA3));
    put('Kart.rvz', 4096, (b) { ascii(b, 0, 'RVZ\x01'); be(b, 0x48, 1); });
    put('Party.wbfs', 4096, (b) => ascii(b, 0, 'WBFS'));
    put('scph1001.bin', 512 * 1024, (_) {});
    put('junk.bin', 4096, (_) {});                               // no header: not a game
    put('notes.txt', 10, (_) {});
    put('BlackBook/Games/GBA/In already.gba', 4096, (b) => gba(b, 5));
    final owned = sha1.convert(File('${dir.path}/Owned.gba').readAsBytesSync()).toString();

    final f = FindGames();
    await f.run(FileSource(dir.path), haveIds: {owned.substring(0, 16)}, haveSizes: {4096});
    final got = {for (final g in f.found) g.title: g};
    expect(f.state, FindState.done);
    expect(got['Tetris']!.console.id, 'gb');
    expect(got['Zelda DX']!.console.id, 'gbc');
    expect(got['Golden Sun']!.console.id, 'gba');
    expect(got['Mario']!.console.id, 'snes');
    expect(got['Sonic']!.console.id, 'md');
    expect(got['Crash']!.console.id, 'psx'); expect(got['Crash']!.files.length, 2); expect(got['Crash']!.play.single.name, 'Crash.bin');
    expect(got['FF7']!.play.length, 2); expect(got['FF7']!.discTitle, 'FF7'); expect(targetFolder(got['FF7']!), 'Games/PS1/FF7');
    expect(got['GT4']!.console.id, 'ps2');
    expect((got['Melee']!.console.id, targetFolder(got['Melee']!)), ('gcwii', 'Games/GameCube'));
    expect(targetFolder(got['Wii Sports']!), 'Games/Wii');
    expect(targetFolder(got['Kart']!), 'Games/GameCube');
    expect(targetFolder(got['Party']!), 'Games/Wii');
    expect(got['scph1001.bin']!.bios, isTrue); expect(targetFolder(got['scph1001.bin']!), 'BIOS/PS1');
    expect(got.keys, isNot(contains('junk'))); expect(got.keys, isNot(contains('In already')));
    expect(got.keys, isNot(contains('Owned'))); expect(f.skippedHave, 1);
    expect(f.found.where((g) => g.title.startsWith('Golden Sun')).length, 1); expect(f.skippedDup, 1);
    expect(f.groups.keys.last, 'BIOS');
    expect(f.groups.keys.first, 'Game Boy');
  });

  test('cancel stops the search; cue parsing; BIOS by name and size only', () async {
    for (var i = 0; i < 30; i++) { put('d$i/g$i.gb', 0x200, (b) => gb(b, 0)); }
    final f = FindGames();
    f.addListener(() { if (f.dirs == 3) f.cancel(); });
    await f.run(FileSource(dir.path));
    expect(f.now, 'Stopped'); expect(f.found.length, lessThan(30));
    expect(cueFiles('FILE "A (Track 1).bin" BINARY\nFILE "A (Track 2).bin" BINARY\n'), ['A (Track 1).bin', 'A (Track 2).bin']);
    expect(biosKind('SCPH1001.BIN', 512 * 1024), 'BIOS/PS1');
    expect(biosKind('scph1001.bin', 1000), isNull);
    expect(biosKind('scph39001.bin', 4 << 20), 'BIOS/PS2');
    expect(biosKind('IPL.bin', 2 << 20), 'BIOS/GC');
  });
}
