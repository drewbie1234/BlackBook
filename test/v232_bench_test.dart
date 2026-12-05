// v2.32 throughput: old Send file path (v2.29: base64 chunks in JSON, AES-GCM per message) vs the new one
// (v2.32: 1 MB chunks, end-to-end AES-GCM, binary frames, a window of chunks in flight).
// Runs only with BB_BENCH=1 (flutter test test/v232_bench_test.dart --dart-define=BB_BENCH=1, or the env var).
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/crewlink/link.dart';
import 'package:fix_it/crewlink/sync.dart';
import 'package:fix_it/crewlink/transport_lan.dart';
import 'package:fix_it/crewlink/transport_memory.dart';
import 'package:fix_it/crewsec/sec.dart';
import 'package:fix_it/crewsec/team2.dart';
import 'package:fix_it/file_share.dart';
import 'package:fix_it/team.dart';
import 'package:fix_it/vault_crypto.dart' as vc;

final on = Platform.environment['BB_BENCH'] == '1' || const bool.fromEnvironment('BB_BENCH');
Future<void> settle([int n = 300]) async { for (var i = 0; i < n; i++) { await Future<void>.delayed(Duration.zero); } }

Future<TeamStore> phone(String name, {required bool v2}) async {
  final s = TeamStore()..persist = false;
  s.fromJson({'self': 'M$name', 'team': 'T1', 'name': 'Team', 'key': base64.encode(Uint8List(32)..fillRange(0, 32, 7)), 'members': [Member(id: 'M$name', name: name, updated: 1).toJson()]}, restore: true);
  if (v2) await s.initSec(store: MemorySecrets());
  return s;
}

Future<double> run({required bool v2, required String via, required int mb}) async {
  final a = await phone('Ann', v2: v2), b = await phone('Bob', v2: v2);
  if (v2) { await a.upgrade(); }
  LinkTransport ta, tb;
  if (via == 'memory') { final net = MemoryNetwork(); ta = MemoryTransport(net, 'a', maxFrame: 64 * 1024, bulkFrame: (1 << 20) + 4096); tb = MemoryTransport(net, 'b', maxFrame: 64 * 1024, bulkFrame: (1 << 20) + 4096); }
  else { ta = LanTransport(); tb = LanTransport(); }
  final la = CrewLinkService.build(transports: [ta], store: a, confirm: (_, _) async => true);
  final lb = CrewLinkService.build(transports: [tb], store: b, confirm: (_, _) async => true);
  await la.start(); await lb.start();
  for (var i = 0; i < 100 && la.peers.isEmpty; i++) { await Future<void>.delayed(const Duration(milliseconds: 50)); }
  final s = await la.connect(la.peers.values.first);
  await s.opened; await settle();
  if (v2) { for (var i = 0; i < 100 && b.upgraded != true; i++) { await Future<void>.delayed(const Duration(milliseconds: 20)); } }
  final tmp = await Directory.systemTemp.createTemp('bbbench');
  final fa = FileShare()..useHub(la)..partDir = () async => Directory('${tmp.path}/a');
  final fb = FileShare()..useHub(lb)..partDir = (() async => Directory('${tmp.path}/b'))..freeBytes = ((_) async => 1 << 40)..canMove = ((_) async => true);
  fb.saveHook = (p, n) async => p.path;
  final data = vc.randomBytes(mb << 20);
  final t = await fa.offer(s, kind: 'file', name: 'bench.bin', src: BytesSource(data));
  await settle();
  final inc = fb.transfers.values.single;
  final sw = Stopwatch()..start();
  await fb.accept(inc);
  while (inc.state != TState.done && sw.elapsed.inSeconds < 600) { await Future<void>.delayed(const Duration(milliseconds: 5)); }
  sw.stop();
  expect(inc.state, TState.done); expect(t.v2, v2);
  final ok = File('${tmp.path}/b/${inc.id}.part').existsSync() ? File('${tmp.path}/b/${inc.id}.part').readAsBytesSync() : Uint8List(0);
  expect(ok.length == data.length || ok.isEmpty, isTrue);
  await la.stop(); await lb.stop();
  await tmp.delete(recursive: true);
  return mb / (sw.elapsedMicroseconds / 1e6);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('crypto alone (this machine, Dart implementations)', () async {
    final k = rnd(32), d = rnd(16 << 20);
    var sw = Stopwatch()..start(); vc.sealBytes(k, d); final old = 16 / (sw.elapsedMicroseconds / 1e6);
    sw = Stopwatch()..start(); await gcmSeal(k, rnd(12), d); final nw = 16 / (sw.elapsedMicroseconds / 1e6);
    sw = Stopwatch()..start(); base64Encode(d); final b64 = 16 / (sw.elapsedMicroseconds / 1e6);
    print('BENCH crypto: old AES-GCM (encrypt pkg) ${old.toStringAsFixed(1)} MB/s · new AES-GCM (cryptography, Dart) ${nw.toStringAsFixed(1)} MB/s · base64 alone ${b64.toStringAsFixed(1)} MB/s');
  }, skip: !on);
  for (final via in ['memory', 'wifi-loopback']) {
    test('Send file throughput over $via', () async {
      const mb = 32;
      final old = await run(v2: false, via: via == 'memory' ? 'memory' : 'lan', mb: mb);
      final nw = await run(v2: true, via: via == 'memory' ? 'memory' : 'lan', mb: mb);
      print('BENCH $via $mb MB: old ${old.toStringAsFixed(1)} MB/s · new ${nw.toStringAsFixed(1)} MB/s · ${(nw / old).toStringAsFixed(1)}×');
    }, timeout: const Timeout(Duration(minutes: 20)), skip: !on);
  }
}
