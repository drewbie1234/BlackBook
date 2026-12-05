import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/emu_store.dart';
import 'package:fix_it/file_share.dart';
import 'package:fix_it/game_folders.dart';
import 'package:fix_it/library.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('BlackBook layout; picked folder reused if it is BlackBook, else BlackBook made inside', () {
    expect(folderPaths(), ['Games/GB', 'Games/GBC', 'Games/GBA', 'Games/SNES', 'Games/MegaDrive', 'Games/PS1', 'Games/PS2', 'Games/GameCube', 'Games/Wii', 'BIOS/PS1', 'BIOS/PS2', 'BIOS/GC', 'Received']);
    expect(baseFor('content://com.android.externalstorage.documents/tree/primary%3ABlackBook'), '');
    expect(baseFor('content://com.android.externalstorage.documents/tree/primary%3Ablackbook'), '');
    expect(baseFor('content://com.android.externalstorage.documents/tree/primary%3ADownload'), 'BlackBook');
    final g = GameFolders()..tree = 'content://com.android.externalstorage.documents/tree/primary%3ABlackBook';
    expect(g.ready, isTrue); expect(g.root, '/storage/emulated/0/BlackBook'); expect(g.rel('Games/PS2'), 'Games/PS2');
    g..tree = 'content://com.android.externalstorage.documents/tree/primary%3ADownload'..base = 'BlackBook';
    expect(g.root, '/storage/emulated/0/Download/BlackBook'); expect(g.rel('Received'), 'BlackBook/Received');
    g.granted = false;
    expect(g.ready, isFalse, reason: 'after a reinstall the grant is gone: the reminder shows');
  });

  test('multi-disc goes in its own subfolder', () {
    expect(folderFor(consoleById('psx'), 'Metal Gear Solid (Disc 1).bin', discTitle: 'Metal Gear Solid'), 'Games/PS1/Metal Gear Solid');
    expect(folderFor(consoleById('ps2'), 'Game.iso'), 'Games/PS2');
    expect(folderFor(consoleById('md'), 'Sonic.md'), 'Games/MegaDrive');
  });

  test('games in the BlackBook folder: linked, played through fd links with cue / m3u, moved out of app storage', () async {
    final dir = await Directory.systemTemp.createTemp('bb2294');
    EmuStore.root = () async => Directory('${dir.path}/emu');
    final s = EmuStore();
    // stand-ins for the shared files and their file descriptors
    final shared = <String, File>{};
    File mk(String n, int seed) => File('${dir.path}/$n')..writeAsBytesSync(Uint8List.fromList(List.generate(3000, (i) => (i * seed) & 255)));
    Future<String> fd(String uri) async => shared[uri]!.path;
    String sha(File f) => sha1.convert(f.readAsBytesSync()).toString();
    final d1 = mk('d1.bin', 3), d2 = mk('d2.bin', 5), kart = mk('kart.gba', 7);
    shared.addAll({'u:d1': d1, 'u:d2': d2, 'u:kart': kart});
    final k = await s.addLinked('Kart.gba', 'u:kart', 3000, sha(kart), coreFor(consoleById('gba')));
    expect(k.uri, 'u:kart'); expect(k.ext, 'gba');
    final p = await s.playPath(k, fd);
    expect(p, endsWith('${k.id}.gba'), reason: 'the core still sees the extension');
    expect(File(p).readAsBytesSync(), kart.readAsBytesSync());
    final a = await s.addLinked('MGS (Disc 1).bin', 'u:d1', 3000, sha(d1), coreFor(consoleById('psx')));
    final b = await s.addLinked('MGS (Disc 2).bin', 'u:d2', 3000, sha(d2), coreFor(consoleById('psx')));
    final cue = await s.playPath(a, fd);
    expect(cue, endsWith('.cue')); expect(File(cue).readAsStringSync(), contains('${a.id}.bin" BINARY'));
    final g = s.roms.firstWhere((r) => r.ext == 'm3u');
    expect(g.discs, [a.id, b.id]);
    final m3u = await s.playPath(g, fd);
    expect(File(m3u).readAsLinesSync().map((l) => l.split('/').last), ['${a.id}.cue', '${b.id}.cue']);
    expect(EmuStore.i.roms, isEmpty);
    // a game still in app storage moves out
    final old = await s.importBytes('Pong.sfc', Uint8List.fromList(List.generate(2048, (i) => i & 255)));
    final df = await s.dataFile(old);
    expect(df!.$2, 'sfc');
    await s.movedOut(old, 'u:pong', 'sfc');
    expect(File('${dir.path}/emu/roms/${old.id}.sfc').existsSync(), isFalse);
    expect(s.roms.firstWhere((r) => r.id == old.id).uri, 'u:pong');
    final again = EmuStore()..fromJson(s.toJson());
    expect(again.roms.firstWhere((r) => r.id == old.id).uri, 'u:pong', reason: 'kept across restarts');
  });

  test('Send file: receiver destination defaults to BlackBook/Received and remembers a chosen folder', () async {
    GameFolders.i..tree = ''..base = '';
    expect(await defaultReceiveDest(), isNull, reason: 'no folder yet: they choose one');
    GameFolders.i..tree = 'content://com.android.externalstorage.documents/tree/primary%3ABlackBook'..base = ''..granted = true;
    expect((await defaultReceiveDest())!.label, 'BlackBook/Received');
    expect((await defaultReceiveDest())!.path, 'Received');
    await rememberReceiveDest((tree: 'content://x/tree/primary%3ADocuments', path: '', label: 'Internal storage/Documents'));
    expect((await defaultReceiveDest())!.label, 'Internal storage/Documents');
    GameFolders.i.tree = '';
  });
}
