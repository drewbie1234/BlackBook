import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/ext_emu.dart';
import 'package:fix_it/find_games.dart';
import 'package:fix_it/library.dart';
import 'package:fix_it/emu_store.dart' show titleOf;

Future<(String, String)?> sn(String name, int size, Uint8List b) => sniff(name, size, (o, l) async => o >= b.length ? Uint8List(0) : b.sublist(o, (o + l).clamp(0, b.length)));
Uint8List hdr(void Function(Uint8List) f) { final b = Uint8List(0x10000); f(b); return b; }
void ascii(Uint8List b, int o, String s) { for (var i = 0; i < s.length; i++) { b[o + i] = s.codeUnitAt(i); } }

void main() {
  const mk = 'Mario Kart - Double Dash!! (USA).nkit.iso';
  test('NKit and small GameCube discs are GameCube, not PS1', () async {
    expect(detectConsoles(mk, 491 << 20).map((k) => k.id), ['gcwii']);
    expect(titleOf(mk), 'Mario Kart - Double Dash!!');
    expect(detectConsoles('Zelda.nkit.gcz', 300 << 20).map((k) => k.id), ['gcwii']);
    expect(detectConsoles('Small game.iso', 491 << 20).map((k) => k.id), containsAll(['psx', 'gcwii']), reason: 'CD-sized iso: the header decides, else the user');
    expect(addChoice(mk, 491 << 20, consoleById('gcwii')).$2, isNull, reason: 'no warning from the GameCube Add');
    expect(addChoice('odd.xyz', 10, consoleById('gcwii')).$1.single.id, 'gcwii', reason: 'the GameCube Add never refuses');
    // no 0x1C magic (older or odd dumps) but the NKIT marker, a game ID, or just the name
    expect(await sn(mk, 491 << 20, hdr((b) => ascii(b, 0x200, 'NKIT'))), ('gcwii', 'GameCube'));
    expect(await sn('Mario Kart.iso', 491 << 20, hdr((b) => ascii(b, 0, 'GM4E01'))), ('gcwii', 'GameCube'));
    expect(await sn(mk, 491 << 20, Uint8List(0x10000)), ('gcwii', 'GameCube'));
    expect(await sn('Zelda.nkit.gcz', 1, Uint8List(16)), ('gcwii', 'GameCube'));
    expect(await sn('blank.iso', 491 << 20, Uint8List(0x10000)), isNull);
    expect(await sn('text.iso', 100, hdr((b) => ascii(b, 0, 'hello world'))), isNull);
  });

  test('scan lists unknown .iso under its folder console, else Unsure', () async {
    final dir = await Directory.systemTemp.createTemp('u');
    File('${dir.path}/GameCube/odd.iso')..createSync(recursive: true)..writeAsBytesSync(Uint8List(4096));
    File('${dir.path}/misc/mystery.iso')..createSync(recursive: true)..writeAsBytesSync(Uint8List(5000));
    final f = FindGames();
    await f.run(FileSource(dir.path));
    final got = {for (final g in f.found) g.title: g};
    expect((got['odd']!.console.id, got['odd']!.unsure, targetFolder(got['odd']!)), ('gcwii', false, 'Games/GameCube'));
    expect(got['mystery']!.unsure, isTrue); expect(got['mystery']!.picked, isFalse); expect(got['mystery']!.group, kUnsure);
    expect(f.groups.keys.last, kUnsure);
    dir.deleteSync(recursive: true);
  });

  test('document URI to a plain path, for Dolphin with All files access', () {
    expect(docPath('content://com.android.externalstorage.documents/tree/primary%3ABlackBook/document/primary%3ABlackBook%2FGames%2FGameCube%2FMario%20Kart.nkit.iso'), '/storage/emulated/0/BlackBook/Games/GameCube/Mario Kart.nkit.iso');
    expect(docPath('content://com.android.providers.downloads.documents/document/42'), isNull);
  });
}
