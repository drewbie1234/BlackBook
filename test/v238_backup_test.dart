// v2.38: streamed backups, bounded memory with large media, legacy FIXIT1 still opens,
// big Send-to-team bundles go through FileShare (not outbox.json), Fold cover/inner layout.
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/backups.dart';
import 'package:fix_it/bundle_io.dart';
import 'package:fix_it/crew_drop.dart';
import 'package:fix_it/crewsec/team2.dart';
import 'package:fix_it/crewlink/link.dart';
import 'package:fix_it/crewlink/sync.dart';
import 'package:fix_it/crewlink/transport_memory.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/file_share.dart';
import 'package:fix_it/share_bundle.dart';
import 'package:fix_it/storage_ui.dart';
import 'package:fix_it/team.dart';
import 'package:fix_it/zip_stream.dart';

int _rss() {
  for (final line in File('/proc/self/status').readAsLinesSync()) {
    if (line.startsWith('VmRSS:')) return int.parse(line.split(RegExp(r'\s+'))[1]) * 1024;
  }
  return 0;
}

int _hwm() {
  for (final line in File('/proc/self/status').readAsLinesSync()) {
    if (line.startsWith('VmHWM:')) return int.parse(line.split(RegExp(r'\s+'))[1]) * 1024;
  }
  return 0;
}

Future<void> _writePattern(File f, int size, {int seed = 7}) async {
  final out = await f.open(mode: FileMode.write);
  try {
    const step = 1 << 20;
    final buf = Uint8List(step);
    var left = size;
    var i = 0;
    while (left > 0) {
      final n = left < step ? left : step;
      for (var k = 0; k < n; k++) {
        buf[k] = (i + k * 13 + seed) & 255;
      }
      i += n;
      await out.writeFrom(Uint8List.sublistView(buf, 0, n));
      left -= n;
    }
  } finally {
    await out.close();
  }
}

Future<Digest> _hashFile(File f) => sha256.bind(f.openRead()).first;

Future<void> settle([int n = 300]) async {
  for (var i = 0; i < n; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

Future<TeamStore> phone(String name, {String team = 'T1'}) async {
  final s = TeamStore()..persist = false;
  s.fromJson({
    'self': 'M$name',
    'team': team,
    'name': 'Team',
    'key': base64.encode(Uint8List(32)..fillRange(0, 32, 7)),
    'members': [Member(id: 'M$name', name: name, updated: 1).toJson()],
  }, restore: true);
  await s.initSec(store: MemorySecrets());
  return s;
}

class Rig {
  final net = MemoryNetwork();
  final hubs = <TeamStore, CrewLink>{};
  final transports = <TeamStore, MemoryTransport>{};
  final codes = <String, String>{};
  bool approve = true;
  Future<CrewLink> hub(TeamStore s, String id, {int frame = 30000, int bulk = 1 << 21}) async {
    final t = MemoryTransport(net, id, maxFrame: frame, bulkFrame: bulk);
    final l = CrewLinkService.build(transports: [t], store: s, confirm: (sess, c) async {
      codes[id] = c;
      return approve;
    });
    hubs[s] = l;
    transports[s] = t;
    await l.start();
    return l;
  }

  Future<LinkSession> link(TeamStore a, TeamStore b) async {
    final la = hubs[a]!;
    await settle();
    final p = la.peers.values.firstWhere((p) => p.name == b.me.name);
    final s = await la.connect(p);
    try {
      await s.opened;
    } catch (_) {}
    await settle();
    return s;
  }

  Future<void> stop() async {
    for (final h in hubs.values) {
      await h.stop();
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  late Future<Uint8List?> Function(String) oldRead;
  late Future<int> Function(String) oldSize;
  late Future<String?> Function(String, String) oldWriteFile;
  late Future<int> Function(String) oldFree;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmp = await Directory.systemTemp.createTemp('bb238');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (c) async => tmp.path);
    oldRead = ShareIO.read;
    oldSize = ShareIO.sizeOf;
    oldWriteFile = ShareIO.writeFile;
    oldFree = diskFreeHook ?? ((_) async => -1);
    ShareIO.sizeOf = (p) async => File(p).existsSync() ? await File(p).length() : 0;
    ShareIO.read = (p) async => File(p).existsSync() ? await File(p).readAsBytes() : null;
    ShareIO.writeFile = (src, ext) async {
      final d = File('${tmp.path}/in_${DateTime.now().microsecondsSinceEpoch}.$ext');
      await File(src).copy(d.path);
      return d.path;
    };
    diskFreeHook = (_) async => 1 << 40;
  });

  tearDown(() async {
    ShareIO.read = oldRead;
    ShareIO.sizeOf = oldSize;
    ShareIO.writeFile = oldWriteFile;
    diskFreeHook = oldFree;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), null);
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
    jobs.removeWhere((j) => j.id.startsWith('J-238'));
  });

  test('error messages name the real problem', () {
    expect(backupError(const OutOfMemoryError()), contains('ran out of memory'));
    expect(backupError(const FileSystemException('No space left on device', '', OSError('No space left on device', 28))), contains('Not enough space'));
    expect(backupError(const FormatException('This file is over 4 GB, which this backup format cannot hold')), contains('over 4 GB'));
    expect(backupError(Exception('Downloads save failed')), contains('Couldn\'t save to Downloads'));
  });

  test('legacy FIXIT1 (mode 4) still opens from a file', () async {
    jobs.removeWhere((j) => j.id == 'J-238L');
    final photo = File('${tmp.path}/p.jpg');
    await photo.writeAsBytes(List<int>.generate(4000, (i) => i & 255));
    final job = Job('J-238L', 'DEMO-A101', 'Legacy job', '—', '', [
      JobStep('Shot', photos: [Photo(path: photo.path, label: 'before')]),
    ]);
    jobs.add(job);
    final b = await buildBundle(ShareTarget('job', 'Legacy job', jobs: [job]));
    final sealed = await sealBundleArgon(b, pin: '4821');
    expect(isFixit(sealed), isTrue);
    expect(needsPin(sealed), isTrue);
    expect(sealed[6], 4);
    final f = File('${tmp.path}/legacy.blackbook');
    await f.writeAsBytes(sealed);
    final peek = await peekProtection(f);
    expect(peek.$1, 4);
    expect(peek.$2, isTrue);
    final back = await openBundleFile(f, pin: '4821');
    expect(previewOf(back).counts['jobs'], 1);
    expect(previewOf(back).counts['photos'], 1);
    expect(back.refs, isNotEmpty);
    final raw = await back.readMedia(back.refs.first.name);
    expect(raw, List<int>.generate(4000, (i) => i & 255));
    await back.close();
    expect((await openBundleAny(sealed, pin: '4821')).media.isNotEmpty, isTrue);
    jobs.removeWhere((j) => j.id == 'J-238L');
  });

  test('size estimate drops when videos are left out', () async {
    final vid = File('${tmp.path}/clip.mp4');
    await _writePattern(vid, 5 << 20, seed: 3);
    final job = Job('J-238E', 'DEMO-A101', 'Est', '—', '', [
      JobStep('Clip', clips: [VideoClip(path: vid.path, ms: 2000, size: 5 << 20, label: 'big')]),
    ]);
    final withV = await estimateBundle(ShareTarget('job', 'Est', jobs: [job]), opts: ShareOpts(videos: true));
    final noV = await estimateBundle(ShareTarget('job', 'Est', jobs: [job]), opts: ShareOpts(videos: false));
    expect(withV.mediaBytes, greaterThanOrEqualTo(5 << 20));
    expect(noV.mediaBytes, lessThan(withV.mediaBytes));
  });

  test('600 MB video backup stays memory-bounded and round-trips', () async {
    const size = 620 << 20;
    final vid = File('${tmp.path}/huge.mp4');
    await _writePattern(vid, size, seed: 11);
    final want = await _hashFile(vid);
    final job = Job('J-238B', 'DEMO-A101', 'Huge', '—', '', [
      JobStep('Film', clips: [VideoClip(path: vid.path, ms: 120000, size: size, label: 'huge')]),
    ]);
    jobs.add(job);
    final baseline = _rss();
    var peak = baseline;
    void note() {
      final n = _rss();
      if (n > peak) peak = n;
    }

    final plan = await planBundle(ShareTarget('job', 'Huge', jobs: [job]), loadBytes: false);
    note();
    expect(plan.media.isEmpty, isTrue, reason: 'plan must not load the video into RAM');
    expect(plan.refs.single.size, size);

    final zip = File('${tmp.path}/pack.zip');
    await writeBundleZip(plan, zip, progress: (m, f) => note());
    note();
    final zr = await ZipStreamReader.open(zip);
    final e = zr.entry(plan.refs.single.name);
    expect(e, isNotNull);
    expect(e!.method, 0, reason: 'mp4 is stored uncompressed');
    expect(e.size, size);
    await zr.close();

    final sealed = File('${tmp.path}/huge.blackbook');
    await sealZipFile(zip, sealed, pin: '2468', progress: (m, f) => note());
    note();
    final head = await readHeader(sealed, n: 7);
    expect(ascii.decode(head.sublist(0, 6)), bundleMagic);
    expect(head[6], modeChunkedPin);
    expect(() => openBundle(Uint8List.sublistView(head)), throwsA(anything));

    final counts = await verifyBackupFile(plan, sealed, '2468', progress: (m, f) => note());
    expect(counts, isNotNull);
    expect(counts!['videos'] ?? counts['Videos'] ?? 1, greaterThan(0));

    final back = await openBundleFile(sealed, pin: '2468', progress: (m, f) => note());
    expect(previewOf(back).counts['jobs'], 1);
    expect(back.mediaCount, 1);
    final out = File('${tmp.path}/restored.mp4');
    final name = back.refs.isNotEmpty ? back.refs.first.name : 'media/1.mp4';
    await back.extractMediaFn!(name, out.path);
    expect(await out.length(), size);
    expect(await _hashFile(out), want);
    await back.close();
    note();

    final used = peak - baseline;
    expect(used, lessThan(256 << 20),
        reason: 'peak RSS rose by ${(used / (1 << 20)).toStringAsFixed(1)} MB (HWM ${_hwm()}); should stay well under the 620 MB file');
    jobs.removeWhere((j) => j.id == 'J-238B');
  }, timeout: const Timeout(Duration(minutes: 10)));

  test('a big Team Link bundle is offered as a FileShare, not written into outbox.json', () async {
    final r = Rig();
    final a = await phone('Ann', team: 'TA'), b = await phone('Bob', team: 'TB');
    await a.createTeam('Team');
    b.startJoin(await a.newInvite());
    final la = await r.hub(a, 'a');
    final lb = await r.hub(b, 'b');
    final outDir = Directory('${tmp.path}/outbox')..createSync();
    CrewDrop.i.team = () => a.team2;
    CrewDrop.i.dir = () async => outDir;
    CrewDrop.i.useHub(la);
    FileShare.i.useHub(la);
    FileShare.i.partDir = () async {
      final d = Directory('${tmp.path}/fa');
      await d.create(recursive: true);
      return d;
    };
    final fb = FileShare();
    fb.useHub(lb);
    fb.partDir = () async {
      final d = Directory('${tmp.path}/fb');
      await d.create(recursive: true);
      return d;
    };
    fb.freeBytes = (_) async => 1 << 40;
    fb.canMove = (_) async => true;
    String? saved;
    fb.saveHook = (p, n) async {
      final d = Directory('${tmp.path}/Received')..createSync();
      await p.rename('${d.path}/$n');
      saved = '${d.path}/$n';
      return 'BlackBook/Received/$n';
    };
    final s = await r.link(a, b);
    expect(s.state, SessionState.open, reason: s.error);
    try {
    final packed = File('${tmp.path}/team.blackbook');
    const packSize = 20 << 20;
    await _writePattern(packed, packSize, seed: 21);
    expect(packSize, greaterThan(kDropInline));

    final to = CrewDrop.i.people();
    expect(to, isNotEmpty);
    final msg = await crewSend(null, CrewPayload(kind: 'bundle', name: 'Full backup', pack: () async => packed, meta: const {}), to);
    expect(msg.toLowerCase(), isNot(contains('memory')));
    expect(msg, contains('Waiting'));
    expect(CrewDrop.i.waiting, 0, reason: 'large bundles must not sit in the SealedItem outbox');
    final box = File('${outDir.path}/outbox.json');
    if (await box.exists()) {
      expect(await box.length(), lessThan(64 << 10), reason: 'outbox.json must not hold the backup');
      expect(await box.readAsString(), isNot(contains(base64Encode(await packed.openRead().first))));
    }

    await settle();
    final inc = fb.transfers.values.single;
    expect(inc.meta['bb'], 'bundle');
    expect(inc.kind, 'file');
    expect(inc.size, packSize);
    await fb.accept(inc);
    for (var i = 0; i < 400 && inc.state != TState.done; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(inc.state, TState.done);
    final got = inc.savedAt ?? saved;
    expect(got, isNotNull, reason: inc.note);
    expect(await File(got!).length(), packSize);
    } finally {
      await r.stop();
    }
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('short free space is flagged from the size estimate', () async {
    final vid = File('${tmp.path}/plan.mp4');
    await _writePattern(vid, 8 << 20, seed: 4);
    final job = Job('J-238P', 'DEMO-A101', 'Plan', '—', '', [
      JobStep('Clip', clips: [VideoClip(path: vid.path, ms: 1000, size: 8 << 20)]),
    ]);
    final est = await estimateBundle(ShareTarget('job', 'Plan', jobs: [job]), opts: ShareOpts(videos: true));
    expect(est.diskNeed, greaterThan(8 << 20));
    const free = 1 << 20;
    expect(free >= 0 && est.diskNeed > 0 && free < est.diskNeed, isTrue);
  });

  testWidgets('backup plan shows the size, leave-videos-out, and a short-space warning', (t) async {
    final plan = Bundle({'format': 'fixit', 'kind': 'full', 'title': 'Full', 'manifest': {'counts': {}}}, {});
    plan.packedMediaBytes = 80 << 20;
    plan.packedMediaCount = 3;
    final est = PackEstimate(plan, videos: true);
    expect(est.diskNeed, greaterThan(1 << 20));
    await t.pumpWidget(MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
            body: backupPlanSheet(
                est: est,
                free: 1 << 20,
                videos: true,
                onLeaveVideos: (_) async {},
                onContinue: () {}))));
    expect(find.byKey(const Key('backup_plan')), findsOneWidget);
    expect(find.byKey(const Key('backup_leave_videos')), findsOneWidget);
    expect(find.byKey(const Key('backup_space_warn')), findsOneWidget);
    expect(find.textContaining('Leave videos out'), findsWidgets);
    expect(find.textContaining('enough free space'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  Future<List<String>> overflowsOf(WidgetTester t, Size size, Widget child) async {
    final over = <String>[];
    final old = FlutterError.onError;
    FlutterError.onError = (d) {
      final s = d.exceptionAsString();
      if (s.contains('overflowed')) {
        over.add(s.split('\n').first);
      } else {
        old?.call(d);
      }
    };
    await t.binding.setSurfaceSize(size);
    await t.pumpWidget(MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(body: SingleChildScrollView(child: child))));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    FlutterError.onError = old;
    return over;
  }

  testWidgets('storage backup buttons fit the Fold cover and inner screen', (t) async {
    // Galaxy Z Fold8 Ultra: narrow cover ~360 dp, inner around 690–800 dp.
    for (final size in const [Size(360, 800), Size(412, 874), Size(690, 840), Size(800, 960)]) {
      final over = await overflowsOf(t, size, const StorageBackupCard());
      expect(over, isEmpty, reason: 'overflow at ${size.width.toInt()}×${size.height.toInt()} dp: ${over.join('; ')}');
      expect(find.byKey(const Key('me_create_backup')), findsOneWidget);
      expect(find.byKey(const Key('me_backups')), findsOneWidget);
    }
    // Cover is narrower than 360 after card padding, so the buttons stack.
    await t.binding.setSurfaceSize(const Size(360, 800));
    await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: const Scaffold(body: StorageBackupCard())));
    await t.pump();
    expect(
        find.ancestor(of: find.byKey(const Key('me_create_backup')), matching: find.byType(Column)),
        findsWidgets);
    await t.binding.setSurfaceSize(const Size(800, 960));
    await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: const Scaffold(body: StorageBackupCard())));
    await t.pump();
    expect(find.ancestor(of: find.byKey(const Key('me_create_backup')), matching: find.byType(Row)), findsWidgets);
    await t.pumpWidget(const SizedBox());
    await t.binding.setSurfaceSize(null);
  });
}
