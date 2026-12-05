import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/crewlink/link.dart';
import 'package:fix_it/crewlink/sync.dart';
import 'package:fix_it/crewlink/transport_memory.dart';
import 'package:fix_it/team.dart';
import 'package:fix_it/vault_crypto.dart' as vc;

TeamStore phone(String name) {
  final s = TeamStore()..persist = false;
  s.fromJson({'self': 'M$name', 'team': 'T1', 'name': 'Team', 'key': base64.encode(Uint8List(32)..fillRange(0, 32, 7)), 'members': [Member(id: 'M$name', name: name, updated: 1).toJson()]}, restore: true);
  return s;
}

Future<void> settle() async { for (var i = 0; i < 50; i++) { await Future<void>.delayed(Duration.zero); } }

void main() {
  test('chunking: split and reassemble any size, any order, under the frame cap', () {
    final data = Uint8List.fromList(List.generate(100000, (i) => i * 31 & 255));
    final frames = Chunker.split(7, data, 1024);
    expect(frames.every((f) => f.length <= 1024), isTrue);
    expect(frames.length, greaterThan(90));
    final r = Reassembler();
    Uint8List? out;
    for (final f in frames.reversed) { out = r.add(f) ?? out; }
    expect(out, data);
    expect(r.add(Uint8List.fromList([1, 2, 3])), isNull); // junk ignored
    expect(Chunker.split(1, Uint8List(0), 64).length, 1);
  });

  test('crypto round trip and tamper detection', () {
    final k = vc.randomBytes(32);
    final m = Uint8List.fromList(utf8.encode('hello team'));
    final sealed = vc.sealBytes(k, m);
    expect(vc.openBytes(k, sealed), m);
    sealed[sealed.length - 1] ^= 1;
    expect(() => vc.openBytes(k, sealed), throwsA(anything));
    expect(() => vc.openBytes(vc.randomBytes(32), vc.sealBytes(k, m)), throwsA(anything));
  });

  test('pairing: same team key → same 4-digit code on both phones, session opens, sync merges both ways', () async {
    final a = phone('Ann'), b = phone('Bob');
    a.addScore(a.selfId, 'reaction', 210);
    b.addTracker(TrackerType.kitty, 'Kitty');
    final net = MemoryNetwork();
    final codes = <String>[];
    final ta = MemoryTransport(net, 'a', maxFrame: 512), tb = MemoryTransport(net, 'b', maxFrame: 512);
    final la = CrewLinkService.build(transports: [ta], store: a, confirm: (s, c) async { codes.add(c); return true; });
    final lb = CrewLinkService.build(transports: [tb], store: b, confirm: (s, c) async { codes.add(c); return true; });
    await la.start(); await lb.start();
    await settle();
    expect(la.peers.values.single.name, 'Bob');
    final s = await la.connect(la.peers.values.single);
    await s.opened;
    await settle();
    expect(codes.length, 2);
    expect(codes[0], codes[1]);
    expect(b.members.containsKey('MAnn'), isTrue);
    expect(a.members.containsKey('MBob'), isTrue);
    expect(b.scores.values.any((e) => e.member == 'MAnn' && e.value == 210), isTrue);
    expect(a.trackers.values.single.name, 'Kitty');
    // nothing readable on the wire after the hello
    final wire = ta.sent.map((f) => latin1.decode(f, allowInvalid: true)).join();
    expect(wire.contains('210'), isFalse);
    expect(wire.contains('Kitty'), isFalse);
    await la.stop(); await lb.stop();
  });

  test('pairing: a different team key is refused', () async {
    final a = phone('Ann'), b = phone('Bob');
    b.key = vc.randomBytes(32); // same crew id, wrong key (e.g. after a key reset)
    final net = MemoryNetwork();
    final la = CrewLinkService.build(transports: [MemoryTransport(net, 'a')], store: a, confirm: (_, _) async => true);
    final lb = CrewLinkService.build(transports: [MemoryTransport(net, 'b')], store: b, confirm: (_, _) async => true);
    await la.start(); await lb.start(); await settle();
    final s = await la.connect(la.peers.values.single);
    await expectLater(s.opened, throwsA(anything));
    expect(a.members.containsKey('MBob'), isFalse);
  });

  test('pairing: other teams are not even listed; a user saying "codes differ" stops the sync', () async {
    final a = phone('Ann'), b = phone('Bob'), c = phone('Cat');
    c.teamId = 'OTHER';
    final net = MemoryNetwork();
    final la = CrewLinkService.build(transports: [MemoryTransport(net, 'a')], store: a, confirm: (_, _) async => false);
    final lb = CrewLinkService.build(transports: [MemoryTransport(net, 'b')], store: b, confirm: (_, _) async => true);
    final lc = CrewLinkService.build(transports: [MemoryTransport(net, 'c')], store: c, confirm: (_, _) async => true);
    await la.start(); await lb.start(); await lc.start(); await settle();
    expect(la.peers.values.map((p) => p.name), ['Bob']);
    final s = await la.connect(la.peers.values.single);
    await expectLater(s.opened, throwsA(anything));
    await settle();
    expect(b.members.containsKey('MAnn'), isFalse);
  });

  test('sync is chunked: a big team goes over a 32 KB-capped transport', () async {
    final a = phone('Ann'), b = phone('Bob');
    for (var i = 0; i < 3000; i++) { a.addScore(a.selfId, 'points', i % 5 + 1, note: 'Board $i'); }
    expect(utf8.encode(jsonEncode(a.shareable())).length, greaterThan(100000));
    final net = MemoryNetwork();
    final la = CrewLinkService.build(transports: [MemoryTransport(net, 'a', maxFrame: 30000)], store: a, confirm: (_, _) async => true);
    final lb = CrewLinkService.build(transports: [MemoryTransport(net, 'b', maxFrame: 30000)], store: b, confirm: (_, _) async => true);
    await la.start(); await lb.start(); await settle();
    final s = await la.connect(la.peers.values.single);
    await s.opened;
    for (var i = 0; i < 20 && b.scores.length < 3000; i++) { await settle(); }
    expect(b.scores.length, 3000);
  });
}
