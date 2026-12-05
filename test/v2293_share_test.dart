import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/crewlink/sync.dart';
import 'package:fix_it/crewlink/transport_memory.dart';
import 'package:fix_it/emu_cores.dart';
import 'package:fix_it/emu_store.dart';
import 'package:fix_it/file_share.dart';
import 'package:fix_it/game_folders.dart';
import 'package:fix_it/library.dart';
import 'package:fix_it/team.dart';

Future<void> settle([int n = 200]) async { for (var i = 0; i < n; i++) { await Future<void>.delayed(Duration.zero); } }

/// Receiving writes and renames real files. Event-loop turns do not indicate
/// that disk I/O has finished, especially on Windows or a busy CI worker.
Future<void> waitForTransfer(FileShare share, Transfer transfer) async {
  const terminal = {TState.done, TState.declined, TState.blocked, TState.failed, TState.paused};
  final finished = Completer<void>();
  void changed() {
    if (terminal.contains(transfer.state) && !finished.isCompleted) finished.complete();
  }
  share.addListener(changed);
  try {
    changed();
    await finished.future.timeout(const Duration(seconds: 10), onTimeout: () {
      throw TestFailure('Transfer ${transfer.name} did not finish: ${transfer.state}, ${transfer.done}/${transfer.size} bytes, ${transfer.note}');
    });
  } finally {
    share.removeListener(changed);
  }
}
TeamStore phone(String name, [List<String> others = const []]) {
  final s = TeamStore()..persist = false;
  s.fromJson({'self': 'M$name', 'team': 'T1', 'name': 'Team', 'key': base64.encode(Uint8List(32)..fillRange(0, 32, 7)),
    'members': [Member(id: 'M$name', name: name, updated: 1).toJson(), for (final o in others) Member(id: 'M$o', name: o, updated: 1).toJson()]}, restore: true);
  return s;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<(FileShare, FileShare, dynamic, Directory, Future<void> Function())> pair() async {
    final a = phone('Ann', ['Bob']), b = phone('Bob', ['Ann']);
    final net = MemoryNetwork();
    final la = CrewLinkService.build(transports: [MemoryTransport(net, 'a', maxFrame: 600)], store: a, confirm: (s, c) async => true);
    final lb = CrewLinkService.build(transports: [MemoryTransport(net, 'b', maxFrame: 600)], store: b, confirm: (s, c) async => true);
    final tmp = await Directory.systemTemp.createTemp('bbshare');
    final fa = FileShare()..useHub(la)..chunk = 1000..partDir = () async => Directory('${tmp.path}/a');
    final fb = FileShare()..useHub(lb)..chunk = 1000..partDir = () async => Directory('${tmp.path}/b');
    fb.saveHook = (p, n) async { final d = Directory('${tmp.path}/Received')..createSync(); await p.rename('${d.path}/$n'); return 'BlackBook/Received/$n'; };
    await la.start(); await lb.start(); await settle();
    final s = await la.connect(la.peers.values.single); await s.opened; await settle();
    return (fa, fb, s, tmp, () async { await la.stop(); await lb.stop(); });
  }

  Uint8List data(int n) => Uint8List.fromList(List.generate(n, (i) => (i * 7 + 3) & 255));

  test('Send file: receiver must accept, chunks arrive with progress, saved to BlackBook/Received', () async {
    final (fa, fb, s, tmp, stop) = await pair();
    final bytes = data(5500);
    final t = await fa.offer(s, kind: 'file', name: 'shift rota.pdf', src: BytesSource(bytes));
    await settle();
    final inc = fb.transfers.values.single;
    expect(inc.state, TState.offered); expect(inc.size, 5500);
    expect(File('${tmp.path}/Received/shift rota.pdf').existsSync(), isFalse, reason: 'nothing before accept');
    final seen = <double>[];
    fb.addListener(() => seen.add(inc.progress));
    await fb.accept(inc);
    await waitForTransfer(fb, inc);
    await waitForTransfer(fa, t);
    expect(inc.state, TState.done); expect(t.state, TState.done);
    expect(inc.savedAt, 'BlackBook/Received/shift rota.pdf');
    expect(File('${tmp.path}/Received/shift rota.pdf').readAsBytesSync(), bytes);
    expect(seen.where((p) => p > 0 && p < 1), isNotEmpty, reason: 'progress in steps');
    await stop();
  });

  test('resumes from what already arrived; decline is respected', () async {
    final (fa, fb, s, tmp, stop) = await pair();
    final bytes = data(4200);
    final id = fileId('photo.jpg', 4200, s.peerId, 'file');
    final part = File('${tmp.path}/b/$id.part')..createSync(recursive: true)..writeAsBytesSync(bytes.sublist(0, 3000));
    expect(part.lengthSync(), 3000);
    final t = await fa.offer(s, kind: 'file', name: 'photo.jpg', src: BytesSource(bytes));
    await waitForTransfer(fa, t);
    await waitForTransfer(fb, fb.transfers[t.id]!);
    expect(t.state, TState.done);
    expect(File('${tmp.path}/Received/photo.jpg').readAsBytesSync(), bytes);
    final t2 = await fa.offer(s, kind: 'file', name: 'other.txt', src: BytesSource(data(10)));
    await settle();
    await fb.decline(fb.transfers.values.firstWhere((x) => x.name == 'other.txt'));
    await waitForTransfer(fa, t2);
    expect(t2.state, TState.declined);
    await stop();
  });

  test('saves only: games, discs and BIOS blocked on both ends; size capped', () async {
    expect(saveProblem('Kart.sav', 128 << 10), isNull);
    expect(saveProblem('Kart.st2', 300 << 10), isNull);
    for (final n in ['Kart.gba', 'MGS.bin', 'scph1001.bin', 'Game.iso', 'x.chd', 'x.zip', 'x.rvz']) { expect(saveProblem(n, 1000), isNotNull, reason: n); }
    expect(saveProblem('Big.sav', kSaveMax + 1), contains('too big'));
    final (fa, fb, s, tmp, stop) = await pair();
    expect(() => fa.offer(s, kind: 'save', name: 'Kart.gba', src: BytesSource(data(300))), throwsA(isA<String>()));
    // a sender that skips the check is still refused by the receiver
    await s.send('files', 'offer', {'id': 'Fx', 'k': 'save', 'n': 'MGS.bin', 'z': 1000, 'm': {}});
    await settle();
    expect(fb.transfers, isEmpty);
    await stop();
  });

  test('a received save is applied to the chosen game after backing up the current one', () async {
    final (fa, fb, s, tmp, stop) = await pair();
    final emu = EmuStore();
    EmuStore.root = () async => Directory('${tmp.path}/emu');
    final r = await emu.importBytes('Kart.gba', data(4096));
    File(await emu.sramPath(r)).writeAsBytesSync(Uint8List.fromList([1, 2, 3]));
    await fa.offer(s, kind: 'save', name: 'Kart.sav', src: BytesSource(data(2000)), meta: {'sys': 'gba', 'title': 'Kart'});
    await settle();
    final inc = fb.transfers.values.single;
    expect(inc.kind, 'save'); expect(inc.meta['title'], 'Kart');
    await fb.accept(inc); await waitForTransfer(fb, inc);
    expect(inc.state, TState.done);
    final backup = await fb.applySave(inc, r, store: emu);
    expect(File(backup).readAsBytesSync(), [1, 2, 3]);
    expect(File(await emu.sramPath(r)).readAsBytesSync(), data(2000));
    await stop();
  });

  test('tournament / game night invite: receiver accepts, sender sees it', () async {
    final (fa, fb, s, tmp, stop) = await pair();
    final t = await fa.invite(s, what: 'night', title: 'Game night');
    await settle();
    final inc = fb.transfers.values.single;
    expect(inc.kind, 'invite'); expect(inc.meta['what'], 'night');
    await fb.accept(inc);
    await waitForTransfer(fa, t);
    expect(t.state, TState.done); expect(inc.state, TState.done);
    await stop();
  });

  test('game folders: layout, sorting and scan routing', () {
    expect(folderPaths(), containsAll(['Games/GB', 'Games/GBC', 'Games/GBA', 'Games/SNES', 'Games/MegaDrive', 'Games/PS1', 'Games/PS2', 'Games/GameCube', 'Games/Wii', 'BIOS/PS1', 'BIOS/PS2', 'BIOS/GC', 'Received']));
    expect(folderFor(consoleById('psx'), 'MGS.bin'), 'Games/PS1');
    expect(folderFor(consoleById('gcwii'), 'Mario.wbfs'), 'Games/Wii');
    expect(folderFor(consoleById('gcwii'), 'Melee.iso'), 'Games/GameCube');
    expect(consoleForScan('PS2', 'Game.iso', 10)!.id, 'ps2', reason: 'the folder decides, even for a small iso');
    expect(consoleForScan('Wii/sub', 'x.iso', 10)!.id, 'gcwii');
    expect(consoleForScan('', 'Kart.gba', 10)!.id, 'gba');
    expect(treePath('content://com.android.externalstorage.documents/tree/primary%3AGames'), '/storage/emulated/0/Games');
    expect(treePath('content://com.android.externalstorage.documents/tree/1234-ABCD%3A'), '/storage/1234-ABCD');
    expect(extOf('a.SAV'), 'sav');
    expect(allExtensions, isNotEmpty);
  });
}
