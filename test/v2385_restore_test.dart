// v2.38.5 (helpers shared with v2.38.4): a received backup is checked (size + SHA-256), renamed from <id>.part to its real .blackbook name, kept once,
// logged once, listed in Backups, and restorable in one tap; the receiver sees percent / MB / speed while it arrives.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/bundle_io.dart';
import 'package:fix_it/crewlink/link.dart';
import 'package:fix_it/crewlink/sync.dart';
import 'package:fix_it/crewlink/transport_memory.dart';
import 'package:fix_it/crewsec/team2.dart' show MemorySecrets;
import 'package:fix_it/data.dart';
import 'package:fix_it/file_share.dart';
import 'package:fix_it/share_bundle.dart';
import 'package:fix_it/team.dart';
import 'package:fix_it/team_link.dart';
import 'package:fix_it/share_ui.dart' show PreviewScreen;
import 'package:fix_it/transfer_progress.dart';

Future<void> settle([int n = 200]) async { for (var i = 0; i < n; i++) { await Future<void>.delayed(Duration.zero); } }
Future<void> until(bool Function() ok, [int ms = 15000]) async {
  final end = DateTime.now().add(Duration(milliseconds: ms));
  while (!ok() && DateTime.now().isBefore(end)) { await Future<void>.delayed(const Duration(milliseconds: 10)); }
  if (!ok()) throw TestFailure('condition not met in $ms ms');
}
Future<void> down(CrewLink l) => l.stop().timeout(const Duration(seconds: 2), onTimeout: () {});

Future<TeamStore> phone(String name) async {
  final st = TeamStore()..persist = false;
  st.fromJson({'self': 'M$name', 'team': 'T$name', 'name': 'Team', 'key': base64.encode(Uint8List(32)..fillRange(0, 32, 7)), 'members': [Member(id: 'M$name', name: name, updated: 1).toJson()]}, restore: true);
  await st.initSec(store: MemorySecrets());
  return st;
}

/// Two phones in one team with secured (v2) links, like the real thing: offers are signed and chunks are sealed.
class Rig {
  late final CrewLink la, lb;
  late final FileShare fa, fb;
  late final Directory tmp;
  Future<void> init() async {
    final a = await phone('Ann'), b = await phone('Bob');
    await a.createTeam('Line 3');
    b.startJoin(await a.newInvite());
    final net = MemoryNetwork();
    la = CrewLinkService.build(transports: [MemoryTransport(net, 'a', maxFrame: 30000, bulkFrame: 1 << 21)], store: a, confirm: (s, c) async => true);
    lb = CrewLinkService.build(transports: [MemoryTransport(net, 'b', maxFrame: 30000, bulkFrame: 1 << 21)], store: b, confirm: (s, c) async => true);
    tmp = await Directory.systemTemp.createTemp('bb2384');
    fa = FileShare()..useHub(la)..partDir = () async => Directory('${tmp.path}/a');
    fb = FileShare()..useHub(lb)..partDir = () async => Directory('${tmp.path}/b');
    fb.freeBytes = (_) async => 1 << 40;
    await la.start(); await lb.start(); await settle();
    // the first link makes Bob a member; the next one is the normal secured link
    var s = await la.connect(la.peers.values.single); try { await s.opened; } catch (_) {}
    await settle(600);
    await s.close().timeout(const Duration(seconds: 2), onTimeout: () {}); await settle();
  }
  Future<LinkSession> link() async { final s = await la.connect(la.peers.values.single); try { await s.opened; } catch (_) {} await settle(600); expect(s.v2, isTrue, reason: 'secured link'); return s; }
  Future<void> stop() async { await down(la); await down(lb); try { await tmp.delete(recursive: true); } catch (_) {} }
  static List<String> texts(CrewLink h) => [for (final e in h.log) e.text];
  static int count(CrewLink h, String part) => texts(h).where((t) => t.contains(part)).length;
}

Uint8List data(int n, [int seed = 3]) => Uint8List.fromList(List.generate(n, (i) => (i * 7 + seed) & 255));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory pp;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    TeamLinkLog.file = () async => null;
    pp = Directory.systemTemp.createTempSync('bb2385pp');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (c) async => pp.path);
  });

  Future<(File, Rig)> sendPacked() async {
    // exactly what Send to team does with a full backup: packBundleZip(...) -> FileShare offer with meta bb=bundle
    final job = Job('J-2385', 'DEMO-A101', 'Recv job', '—', '', [JobStep('Shot')]);
    jobs.add(job);
    final packed = await packBundleZip(ShareTarget('job', 'Full transfer', jobs: [job]));
    final r = Rig(); await r.init();
    final s = await r.link();
    final t = await r.fa.offer(s, kind: 'file', name: 'Full transfer.blackbook', src: PathSource(packed), meta: const {'bb': 'bundle'});
    await r.fa.awaitDelivery(t);
    final inc = r.fb.transfers.values.single;
    await r.fb.accept(inc);
    await until(() => inc.state == TState.done);
    return (File(inc.finalPath!), r);
  }
  tearDown(() => jobs.removeWhere((j) => j.id == 'J-2385'));

  test('the file Send to team produces is a plain ZIP bundle (that is what arrives), and it opens as a backup with no PIN', () async {
    final (f, r) = await sendPacked();
    final head = await readHeader(f, n: 4);
    expect(String.fromCharCodes(head.sublist(0, 2)), 'PK', reason: 'a team-sent bundle is a zip, not a FIXIT1 file');
    final peek = await peekProtection(f); // v2.38.4 threw "That file isn't a Black Book backup or share file" here
    expect(peek, (0, false, false));
    final back = await openBundleFile(f);
    expect(previewOf(back).counts['jobs'], 1);
    await back.close();
    await r.stop();
  });

  test('a sealed FIXIT1 backup and a garbage file behave as before', () async {
    final job = Job('J-2385', 'DEMO-A101', 'Recv job', '—', '', [JobStep('Shot')]);
    jobs.add(job);
    final b = await buildBundle(ShareTarget('job', 'Recv job', jobs: [job]));
    final f = File('${pp.path}/sealed.blackbook')..writeAsBytesSync(await sealBundleArgon(b, pin: '4821'));
    expect((await peekProtection(f)).$2, isTrue);
    final junk = File('${pp.path}/junk.blackbook')..writeAsBytesSync(List.filled(100, 7));
    await expectLater(peekProtection(junk), throwsA(isA<FormatException>()));
    await expectLater(openBundleFile(junk), throwsA(isA<FormatException>()));
    final notBundle = File('${pp.path}/other.zip')..writeAsBytesSync([0x50, 0x4B, 0x03, 0x04, ...List.filled(60, 0)]);
    await expectLater(openBundleFile(notBundle), throwsA(isA<FormatException>()), reason: 'a zip that is not a Black Book bundle is still refused');
  });

  testWidgets('Restore (the entry Drew used) on a received team-sent backup opens the preview, no error', (tester) async {
    late File f; late Rig r;
    await tester.runAsync(() async { final x = await sendPacked(); f = x.$1; r = x.$2; });
    await tester.binding.setSurfaceSize(const Size(412, 874));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) => Scaffold(body: TextButton(key: const Key('go'), onPressed: () => restoreReceived(c, f), child: const Text('go'))))));
    await tester.tap(find.byKey(const Key('go')));
    for (var i = 0; i < 60 && find.byType(PreviewScreen).evaluate().isEmpty; i++) { await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50))); await tester.pump(const Duration(milliseconds: 50)); }
    expect(find.textContaining("isn't a Black Book"), findsNothing);
    expect(find.textContaining("Couldn't open"), findsNothing);
    expect(find.byType(PreviewScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => r.stop());
  });

  test('the old v2.38.3/4 leftover "<id>.part" that is a whole zip bundle is listed under Received from team; half a zip is not', () async {
    final (f, r) = await sendPacked();
    final base = Directory('${r.tmp.path}/b');
    final bytes = f.readAsBytesSync();
    File('${base.path}/Fold1.part').writeAsBytesSync(bytes);
    File('${base.path}/Fhalf.part').writeAsBytesSync(bytes.sublist(0, bytes.length - 30));
    final l = await r.fb.receivedFiles();
    expect(l.where((x) => x.orphan).map((x) => x.file.path.split('/').last), ['Fold1.part']);
    final bad = await openBundleFile(l.firstWhere((x) => x.orphan).file);
    expect(previewOf(bad).counts['jobs'], 1, reason: 'the old entry restores too');
    await bad.close();
    await r.stop();
  });
}
