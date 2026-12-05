import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/emu_cores.dart' show mgbaCore;
import 'package:fix_it/emu_store.dart';
import 'package:fix_it/ext_emu.dart';
import 'package:fix_it/game_folders.dart';

const ext = 'content://com.android.externalstorage.documents';
String doc(String tree, String id) => '$ext/tree/${Uri.encodeComponent(tree)}/document/${Uri.encodeComponent(id)}';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() { GameFolders.stateHook = null; GameFolders.findHook = null; GameFolders.existsHook = null; });

  test('paths come from the tree id, spaces and all', () {
    final g = GameFolders()..tree = '$ext/tree/primary%3ABlack%20Book'..base = '';
    expect(g.root, '/storage/emulated/0/Black Book');
    expect(g.rootDocId, 'primary:Black Book');
    expect(baseFor(g.tree), '', reason: '"Black Book" is taken as the BlackBook folder itself');
    expect(docPath(doc('primary:Black Book', 'primary:Black Book/Games/GameCube/Mario Kart.nkit.iso')), '/storage/emulated/0/Black Book/Games/GameCube/Mario Kart.nkit.iso');
    g..tree = '$ext/tree/primary%3AGames%20and%20stuff'..base = 'BlackBook';
    expect((g.root, g.rootDocId), ('/storage/emulated/0/Games and stuff/BlackBook', 'primary:Games and stuff/BlackBook'));
  });

  test('a moved folder: noticed, and games re-linked by their path inside it; working links kept', () async {
    SharedPreferences.setMockInitialValues({'bb_folders_v2294.tree': '$ext/tree/primary%3ABlack%20Book', 'bb_folders_v2294.base': ''});
    final g = GameFolders.i;
    GameFolders.stateHook = (_) async => 'missing';
    await g.load();
    expect((g.state, g.granted, g.ready), ('missing', false, false));
    final old = g.rootDocId;
    final mk = ExtGame(id: 'X1', app: 'dolphin', name: 'Mario Kart.nkit.iso', uri: doc('primary:Black Book', 'primary:Black Book/Games/GameCube/Mario Kart.nkit.iso'), size: 491 << 20);
    final kept = ExtGame(id: 'X2', app: 'dolphin', name: 'Elsewhere.iso', uri: doc('primary:Black Book', 'primary:Black Book/Games/GameCube/Elsewhere.iso'));
    final gone = ExtGame(id: 'X3', app: 'dolphin', name: 'Gone.iso', uri: doc('primary:Black Book', 'primary:Black Book/Games/GameCube/Gone.iso'));
    ExtStore.i.games..clear()..addAll([mk, kept, gone]);
    EmuStore.i.roms..clear()..add(Rom(id: 'r1', name: 'Sonic', core: mgbaCore.id, system: 'gba', ext: 'gba', bytes: 1, added: DateTime.now(), uri: doc('primary:Black Book', 'primary:Black Book/Games/GBA/Golden Sun.gba')));
    // the user moved everything to /BlackBook and chose it again
    g..tree = '$ext/tree/primary%3ABlackBook'..base = '';
    final there = {'Games/GameCube/Mario Kart.nkit.iso', 'Games/GBA/Golden Sun.gba'};
    GameFolders.findHook = (tree, p) async => there.contains(p) ? doc('primary:BlackBook', 'primary:BlackBook/$p') : null;
    GameFolders.existsHook = (u) async => u == kept.uri;
    final n = await g.relink(old);
    expect((n, g.lost), (2, 1));
    expect(ExtStore.i.games[0].uri, doc('primary:BlackBook', 'primary:BlackBook/Games/GameCube/Mario Kart.nkit.iso'));
    expect(ExtStore.i.games[1].uri, kept.uri, reason: 'a link that still works is left alone');
    expect(ExtStore.i.games[2].uri, gone.uri);
    expect(EmuStore.i.roms.single.uri, contains('primary%3ABlackBook%2FGames%2FGBA'));
    ExtStore.i.games.clear(); EmuStore.i.roms.clear();
  });

  test('root detection: no BlackBook inside BlackBook', () {
    const t = '$ext/tree/primary%3ABlack%20Book', parent = '$ext/tree/primary%3AStuff';
    expect(pickBase(t, const []), '');
    expect(pickBase('$ext/tree/primary%3Ablackbook', const []), '');
    expect(pickBase(parent, const ['Games', 'Music']), '', reason: 'already holds Games');
    expect(pickBase(parent, const ['bios']), '');
    expect(pickBase(parent, const ['Received']), '');
    expect(pickBase(parent, const ['Black Book', 'Music']), 'Black Book', reason: 'reuse the BlackBook already there');
    expect(pickBase(parent, const ['Music']), 'BlackBook', reason: 'only a plain parent gets a new one');
  });

  test('Tidy up merges BlackBook/BlackBook into the outer folder', () async {
    final fs = FakeFs(); const r = 'primary:BlackBook', inn = '$r/BlackBook';
    fs..add('$r/Games', dir: true)..add('$r/Games/GBA', dir: true)..add('$r/Games/GBA/Same.gba', body: 'A')..add('$r/Games/GBA/Clash.gba', body: 'OLD')
      ..add(inn, dir: true)..add('$inn/Games', dir: true)..add('$inn/Games/GBA', dir: true)..add('$inn/Games/GBA/Same.gba', body: 'A')
      ..add('$inn/Games/GBA/Clash.gba', body: 'NEW')..add('$inn/Games/GBA/New.gba', body: 'N')..add('$inn/BIOS', dir: true)..add('$inn/BIOS/PS1', dir: true)..add('$inn/BIOS/PS1/scph5501.bin', body: 'B')
      ..add('$inn/Received', dir: true);
    GameFolders.tidyHook = fs;
    final g = GameFolders.i..tree = '$ext/tree/primary%3ABlackBook'..base = '';
    EmuStore.i.roms..clear()..add(Rom(id: 'n', name: 'New', core: mgbaCore.id, system: 'gba', ext: 'gba', bytes: 1, added: DateTime.now(), uri: fs.u('$inn/Games/GBA/New.gba')));
    final n = await g.nested();
    expect(n?['doc'], inn);
    final res = await g.tidy(n!);
    expect((res.moved, res.dupes, res.kept), (2, 1, 1));
    expect(fs.nodes['$r/Games/GBA/New.gba']?.body, 'N');
    expect(fs.nodes['$r/BIOS/PS1/scph5501.bin']?.body, 'B');
    expect(fs.nodes['$r/Games/GBA/Clash.gba']?.body, 'OLD', reason: 'never overwritten');
    expect(fs.nodes['$inn/Games/GBA/Clash.gba']?.body, 'NEW', reason: 'the different file is left inside, not lost');
    expect(fs.nodes.containsKey('$inn/Received'), false, reason: 'empty folders removed');
    expect(res.removedInner, false, reason: 'inner kept while it still holds the clash');
    expect(EmuStore.i.roms.single.uri, fs.u('$r/Games/GBA/New.gba'), reason: 'library follows the move');
    // without the clash, everything goes and the inner folder is removed
    fs.nodes.remove('$inn/Games/GBA/Clash.gba');
    final res2 = await g.tidy((await g.nested()) ?? {'doc': inn, 'uri': fs.u(inn)});
    expect(res2.removedInner, true); expect(fs.nodes.keys.where((k) => k.startsWith(inn)), isEmpty);
    expect(await g.nested(), isNull);
    GameFolders.tidyHook = null; EmuStore.i.roms.clear();
  });

  group('adding a game that is already in BlackBook', () {
    const r = 'primary:BlackBook';
    late FakeFs fs; late GameFolders g;
    setUp(() {
      fs = FakeFs()..add('$r/Games', dir: true)..add('$r/Games/PS2', dir: true)..add('$r/Games/PS2/GT4.iso', body: 'G')
        ..add('$r/Games/PS1', dir: true)..add('$r/Games/PS1/Wrong.iso', body: 'W')..add('$r/Received', dir: true)..add('$r/Received/Okami.iso', body: 'O');
      GameFolders.tidyHook = fs; g = GameFolders.i..tree = '$ext/tree/primary%3ABlackBook'..base = '';
    });
    tearDown(() => GameFolders.tidyHook = null);

    test('every address form finds the same file', () {
      for (final s in ['/storage/emulated/0/BlackBook/Games/PS2/GT4.iso', '/sdcard/BlackBook/Games/PS2/GT4.iso', 'file:///storage/emulated/0/BlackBook/Games/PS2/GT4.iso',
          '$ext/document/primary%3ABlackBook%2FGames%2FPS2%2FGT4.iso', fs.u('$r/Games/PS2/GT4.iso'), '/storage/emulated/0/blackbook/games/ps2/GT4.iso']) {
        expect(relInRoot(s, r)?.toLowerCase(), 'games/ps2/gt4.iso', reason: s);
      }
      expect(relInRoot('/storage/emulated/0/Download/GT4.iso', r), isNull);
      expect(relInRoot('content://com.android.providers.media.documents/document/msf%3A42', r), isNull);
      expect(docIdOf('/storage/1A2B-3C4D/Games/x.iso'), '1A2B-3C4D:Games/x.iso');
      expect(baseCopyName('GT4 (1).iso'), 'GT4.iso'); expect(baseCopyName('Disc (USA) (2).bin'), 'Disc (USA).bin'); expect(baseCopyName('GT4.iso'), 'GT4.iso');
    });

    test('in its own console folder: registered in place, no copy, no delete', () async {
      final m = await g.moveIn('/storage/emulated/0/BlackBook/Games/PS2/GT4.iso', 'Games/PS2', 'GT4.iso');
      expect((m['how'], fs.copies, fs.renames), ('inPlace', 0, 0));
      expect(fs.nodes['$r/Games/PS2/GT4.iso']?.body, 'G');
    });

    test('in the wrong console folder or Received: moved on disk, not copied', () async {
      final a = await g.moveIn(fs.u('$r/Games/PS1/Wrong.iso'), 'Games/PS2', 'Wrong.iso');
      final b = await g.moveIn('/sdcard/BlackBook/Received/Okami.iso', 'Games/PS2', 'Okami.iso');
      expect((a['how'], b['how'], fs.copies, fs.renames), ('moved', 'moved', 0, 2));
      expect(fs.nodes.containsKey('$r/Games/PS2/Wrong.iso') && fs.nodes.containsKey('$r/Games/PS2/Okami.iso'), true);
      expect(fs.nodes.containsKey('$r/Games/PS1/Wrong.iso'), false);
    });

    test('same file already at the destination (by hash, also as "(1)"): nothing copied, destination never deleted', () async {
      fs..add('primary:Download', dir: true)..add('primary:Download/GT4 (1).iso', body: 'G');
      final m = await g.moveIn('$ext/document/primary%3ADownload%2FGT4%20(1).iso', 'Games/PS2', 'GT4 (1).iso');
      expect((m['how'], fs.copies), ('already', 0));
      expect(m['uri'], fs.u('$r/Games/PS2/GT4.iso'));
      expect(m['canDelete'], true, reason: 'the outside copy may go; it is a different document');
      // a media id we can't place: never offered for deletion, it might be the very same file
      final m2 = await g.moveIn('content://com.android.providers.media.documents/document/msf%3A42', 'Games/PS2', 'GT4.iso');
      expect((m2['how'], m2['canDelete']), ('already', false));
      expect(fs.nodes['$r/Games/PS2/GT4.iso']?.body, 'G');
    });

    test('same name, different file: copied normally', () async {
      fs..add('primary:Download', dir: true)..add('primary:Download/GT4.iso', body: 'other');
      final m = await g.moveIn('/storage/emulated/0/Download/GT4.iso', 'Games/PS2', 'GT4.iso');
      expect((m['how'], fs.copies), ('copied', 1));
    });

    test('finds and cleans "(1)" copies left by the old bug', () async {
      fs..add('$r/Games/PS2/GT4 (1).iso', body: 'G')..add('$r/Games/PS2/Other (1).iso', body: 'X')..add('$r/Games/PS2/Jak (1).iso', body: 'J')..add('$r/Games/PS2/Jak.iso', body: 'j2');
      EmuStore.i.roms..clear()..add(Rom(id: 'c', name: 'GT4', core: mgbaCore.id, system: 'gba', ext: 'iso', bytes: 1, added: DateTime.now(), uri: fs.u('$r/Games/PS2/GT4 (1).iso')));
      final d = await g.dupCopies();
      expect([for (final x in d) x.copy['name']], ['GT4 (1).iso'], reason: 'no original for Other, Jak differs');
      expect(await g.cleanDupCopies(d), 1);
      expect(fs.nodes.containsKey('$r/Games/PS2/GT4 (1).iso'), false);
      expect(fs.nodes.containsKey('$r/Games/PS2/GT4.iso'), true);
      expect(EmuStore.i.roms.single.uri, fs.u('$r/Games/PS2/GT4.iso'));
      EmuStore.i.roms.clear();
    });
  });

  test('never a raw PlatformException', () {
    final e = PlatformException(code: 'extemu', message: 'Missing file for primary:Black Book at /storage/emulated/0/Black Book');
    final m = friendlyError(e);
    expect(m, isNot(contains('PlatformException'))); expect(m, contains('choose it again'));
    expect(friendlyError(PlatformException(code: 'x', message: 'weird')), 'Something went wrong with that file, so nothing was changed. Try again.');
  });
}

class FakeFs extends TidyOps {
  // doc id -> (name, dir, parent); files carry content for hashing
  final nodes = <String, ({String name, bool dir, String? parent, String body})>{};
  final root = 'primary:BlackBook';
  int copies = 0, renames = 0;
  @override Future<Map> adopt(String uri) async => {'uri': uri, 'size': 1, 'sha': nodes[idOf(uri)]?.body, 'deleted': true, 'canDelete': false};
  @override Future<String?> moveWithin(String d, String parent, String folder) async {
    renames++; final s = nodes.remove(d)!; var t = root;
    for (final part in folder.split('/')) { t = '$t/$part'; nodes.putIfAbsent(t, () => (name: part, dir: true, parent: t.substring(0, t.lastIndexOf('/')), body: '')); }
    add('$t/${s.name}', body: s.body); return u('$t/${s.name}');
  }
  void add(String id, {String body = '', bool dir = false}) { final i = id.contains('/') ? id.lastIndexOf('/') : id.length; nodes[id] = (name: i < id.length ? id.substring(i + 1) : id, dir: dir, parent: id.substring(0, i), body: body); }
  String u(String id) => doc('primary:BlackBook', id);
  String idOf(String uri) => Uri.decodeComponent(uri.split('/document/').last);
  @override Future<List<Map>> kids(String d) async => [for (final e in nodes.entries) if (e.value.parent == d) {'doc': e.key, 'uri': u(e.key), 'name': e.value.name, 'dir': e.value.dir}];
  @override Future<String?> find(String p) async => nodes.containsKey('$root/$p') ? u('$root/$p') : null;
  @override Future<String?> hash(String uri) async => uri.contains('msf') ? 'G' : nodes[uri.startsWith('/') ? docIdOf(uri) : idOf(uri)]?.body;
  @override Future<Map> copy(String src, String folder, String name, bool delete) async {
    copies++;
    final sid = src.startsWith('/') ? docIdOf(src)! : idOf(src); final s = nodes[sid]!; var d = root;
    for (final part in folder.split('/').where((x) => x.isNotEmpty)) { d = '$d/$part'; nodes.putIfAbsent(d, () => (name: part, dir: true, parent: d.substring(0, d.lastIndexOf('/')), body: '')); }
    add('$d/$name', body: s.body); if (delete) nodes.remove(sid);
    return {'uri': u('$d/$name'), 'deleted': true};
  }
  @override Future<bool> del(String uri) async { final id = idOf(uri); if (nodes.values.any((n) => n.parent == id)) return false; return nodes.remove(id) != null; }
}
