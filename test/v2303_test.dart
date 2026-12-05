import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/crewlink/link.dart';
import 'package:fix_it/crewlink/transport_memory.dart';
import 'package:fix_it/emu_cores.dart' show pcsxCore, systemById;
import 'package:fix_it/emu_store.dart';
import 'package:fix_it/library.dart' show naturalCompare;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('multi-track PS1 cue: one game, started through a cue pointing at every track', () async {
    final dir = await Directory.systemTemp.createTemp('mt');
    EmuStore.root = () async => Directory('${dir.path}/emu');
    final s = EmuStore();
    final files = {for (final n in ['t1', 't2', 't3']) 'content://x/$n': File('${dir.path}/$n.bin')..writeAsBytesSync(Uint8List(3000))};
    const cue = 'FILE "Wipeout (Track 1).bin" BINARY\r\n  TRACK 01 MODE2/2352\r\n    INDEX 01 00:00:00\r\nFILE "Wipeout (Track 2).bin" BINARY\r\n  TRACK 02 AUDIO\r\n    INDEX 01 00:00:00\r\nFILE "Wipeout (Track 3).bin" BINARY\r\n  TRACK 03 AUDIO\r\n    INDEX 01 00:00:00\r\n';
    final r = await s.addLinkedCue('Wipeout.cue', cue, {'Wipeout (Track 1).bin': 'content://x/t1', 'Wipeout (Track 2).bin': 'content://x/t2', 'Wipeout (Track 3).bin': 'content://x/t3'}, 9000, 'a' * 40, (pcsxCore, systemById('psx')!), cueUri: 'content://x/cue');
    expect((s.roms.length, r.name, r.ext), (1, 'Wipeout', 'cue'));
    final p = await s.playPath(r, (u) async => files[u]!.path);
    expect(p.endsWith('.cue'), isTrue);
    final text = File(p).readAsStringSync();
    expect(text.contains('Track'), isFalse, reason: 'every FILE line now names a track link');
    final links = RegExp(r'FILE "([^"]+)"').allMatches(text).map((m) => m.group(1)!).toList();
    expect(links.length, 3);
    for (final l in links) { expect(Link('${File(p).parent.path}/$l').targetSync(), endsWith('.bin')); }
    expect(text.contains('TRACK 02 AUDIO'), isTrue);
    // saved and loaded back
    final j = Rom.fromJson(r.toJson());
    expect((j.cue, j.tracks.length), (cue, 3));
    dir.deleteSync(recursive: true);
  });

  test('games sort naturally', () {
    expect((['Game 10', 'game 2', 'Game 1', 'Alpha']..sort(naturalCompare)), ['Alpha', 'Game 1', 'game 2', 'Game 10']);
  });

  test('Team Link naps in the background with nobody connected and wakes on return', () async {
    final net = MemoryNetwork();
    final l = CrewLink(transports: [MemoryTransport(net, 'a')], identity: () => CrewIdentity(crewId: 'C', key: Uint8List(32), me: 'MAnn', myName: 'Ann'), confirmCode: (_, _) async => true);
    await l.start();
    expect(l.running, isTrue);
    CrewLink.napDelay = Duration.zero; // v2.37: the app waits 2 minutes first
    await l.nap();
    expect((l.running, l.napping), (false, true));
    await l.wake();
    expect((l.running, l.napping), (true, false));
    await l.stop();
  });
}
