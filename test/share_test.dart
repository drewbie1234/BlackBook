import 'dart:math';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/parts.dart';
import 'package:fix_it/share_bundle.dart';

final _r = Random(7);

Job _job(String id) => Job(id, 'DEMO-A101', 'Shared job', 'E17', '11/10/2026', [
      JobStep('Swap sensor', photos: [Photo(bytes: Uint8List.fromList([1, 2, 3]), label: 'before'), demo('robot_arm')], clips: [demoClip()], audio: [VoiceNote(asset: 'assets/demo/voice.m4a', ms: 4000, transcript: 'all good')], parts: {'P001': 2}),
    ]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('every media file is packed: bundle > sum of media, round trip restores bytes exactly', () async {
    final fs = <String, Uint8List>{
      '/m/p1.jpg': Uint8List.fromList(List.generate(5000, (_) => _r.nextInt(256))),
      '/m/v1.mp4': Uint8List.fromList(List.generate(20000, (_) => _r.nextInt(256))),
      '/m/a1.m4a': Uint8List.fromList(List.generate(8000, (_) => _r.nextInt(256))),
    };
    final demoBytes = Uint8List.fromList(List.generate(3000, (_) => _r.nextInt(256)));
    var n = 0;
    final origAsset = ShareIO.readAsset;
    ShareIO.read = (p) async => fs[p];
    ShareIO.readAsset = (a) async => a == 'assets/demo/x_only_sender.jpg' ? demoBytes : null;
    ShareIO.write = (b, ext) async { final p = '/in/${n++}.$ext'; fs[p] = b; return p; };
    final job = Job('J-MEDIA', 'DEMO-A101', 'Media job', '—', '', [
      JobStep('All media', photos: [Photo(path: '/m/p1.jpg'), Photo(asset: 'assets/demo/x_only_sender.jpg')], clips: [VideoClip(path: '/m/v1.mp4', ms: 2000, size: 20000)], audio: [VoiceNote(path: '/m/a1.m4a', ms: 3000, transcript: 'hi')]),
    ]);
    final b = await buildBundle(ShareTarget('job', 'Media job', jobs: [job]));
    final sum = fs.values.fold<int>(0, (a, x) => a + x.length) + demoBytes.length;
    expect(b.mediaBytes, sum);
    expect(b.stats['Photos'], (2, 8000));
    expect(b.stats['Videos'], (1, 20000));
    expect(b.stats['Voice notes'], (1, 8000));
    final file = sealBundle(b, pin: '1234');
    expect(file.length, greaterThan(sum), reason: 'carries every media byte (was ~8 KB before the fix)');

    ShareIO.readAsset = (_) async => null; // receiver doesn't have the sender's asset
    jobs.removeWhere((j) => j.id == 'J-MEDIA');
    await applyBundle(openBundle(file, pin: '1234'));
    final s = jobs.firstWhere((j) => j.id == 'J-MEDIA').steps.single;
    expect(fs[s.photos[0].path], fs['/m/p1.jpg']);
    expect(fs[s.photos[1].path], demoBytes);
    expect(fs[s.clips.single.path], fs['/m/v1.mp4']);
    expect(fs[s.audio.single.path], fs['/m/a1.m4a']);
    ShareIO.read = (_) async => null;
    ShareIO.write = (_, _) async => null;
    ShareIO.readAsset = origAsset;
  });

  test('PIN-protected .fixit round trip keeps the job, media and links; wrong PIN fails', () async {
    jobs.removeWhere((j) => j.id == 'J-SH1');
    final b = await buildBundle(ShareTarget('job', 'Shared job', jobs: [_job('J-SH1')]));
    final file = sealBundle(b, pin: '4821');
    expect(isFixit(file), isTrue);
    expect(needsPin(file), isTrue);
    expect(() => openBundle(file, pin: '0000'), throwsFormatException);
    final back = openBundle(file, pin: '4821');
    final p = previewOf(back);
    expect([p.counts['jobs'], p.counts['steps'], p.counts['photos'], p.counts['videos'], p.counts['voice notes']], [1, 1, 2, 1, 1]);
    expect(p.linked, anyElement(startsWith('CNC grinder #1')), reason: 'v2.33.2: the job machine is linked, not in the file');
    expect(back.media.values.any((m) => m.length == 3 && m[0] == 1 && m[2] == 3), isTrue);
    expect(back.media.length, greaterThan(1), reason: 'the demo asset photo and clip are packed too');

    final r = await applyBundle(back, machineMap: matchMachines(back).map((k, v) => MapEntry(k, v ?? '')));
    expect(r.counts['jobs'], 1);
    final j = jobs.firstWhere((x) => x.id == 'J-SH1');
    final s = j.steps.single;
    expect(j.assetId, 'DEMO-A101');
    expect(s.photos.first.bytes, [1, 2, 3]);
    expect(s.photos.last.asset, 'assets/demo/robot_arm.jpg');
    expect(s.clips.single.asset, 'assets/demo/clip.mp4');
    expect(s.audio.single.transcript, 'all good');
    expect(s.parts, {'P001': 2});
  });

  test('session-key bundle (nearby transfer) opens only with that key', () async {
    final key = Uint8List.fromList(List.generate(32, (i) => i));
    final f = sealBundle(await buildBundle(ShareTarget('job', 'x', jobs: [_job('J-SK')])), sessionKey: key);
    expect(needsPin(f), isFalse);
    expect(openBundle(f, sessionKey: key).jobs.single['id'], 'J-SK');
    expect(() => openBundle(f, sessionKey: Uint8List(32)), throwsFormatException);
  });

  test('untick attachments: no photos, videos or voice audio in the bundle', () async {
    final b = await buildBundle(ShareTarget('job', 'x', jobs: [_job('J-NA')]), opts: ShareOpts(photos: false, videos: false, voice: false));
    final p = previewOf(b);
    expect(p.counts['photos'], isNull);
    expect(p.counts['videos'], isNull);
    expect(b.media, isEmpty);
    expect(b.jobs.single['steps'][0]['audio'][0]['t'], 'all good'); // transcript still travels
  });

  test('duplicates: Keep both, Replace and Merge', () async {
    jobs.removeWhere((j) => j.id.startsWith('J-DUP'));
    jobs.insert(0, Job('J-DUP', 'DEMO-A101', 'Local', '—', '', [JobStep('Local step')]));
    final part = PartsStore.i.parts.first;
    final b = await buildBundle(ShareTarget('job', 'x', jobs: [Job('J-DUP', 'DEMO-A101', 'Incoming', '—', '', [JobStep('Incoming step')])], parts: [part]));
    final cs = conflictsOf(b);
    expect(cs.map((c) => c.id), containsAll(['job:J-DUP', 'part:${part.id}']));

    final n = jobs.length;
    await applyBundle(b, decisions: {'job:J-DUP': Dup.keepBoth, 'part:${part.id}': Dup.merge});
    expect(jobs.length, n + 1);
    expect(jobs.firstWhere((j) => j.id == 'J-DUP').title, 'Local');
    expect(jobs.any((j) => j.id == 'J-DUP-S' && j.title == 'Incoming'), isTrue);
    expect(PartsStore.i.parts.where((p) => p.partNo == part.partNo).length, 1, reason: 'merge keeps one part');

    await applyBundle(b, decisions: {'job:J-DUP': Dup.merge, 'part:${part.id}': Dup.merge});
    expect(jobs.firstWhere((j) => j.id == 'J-DUP').steps.map((s) => s.text), ['Local step', 'Incoming step']);

    await applyBundle(b, decisions: {'job:J-DUP': Dup.replace, 'part:${part.id}': Dup.merge});
    final rep = jobs.firstWhere((j) => j.id == 'J-DUP');
    expect([rep.title, rep.steps.map((s) => s.text).toList()], ['Incoming', ['Incoming step']]);
  });

  test('v2.36: an old file with SOPs imports them as Not started jobs', () async {
    sops['Shared SOP'] = Sop('Shared SOP', steps: [sopStep('A'), sopStep('B')]);
    final b = await buildBundle(ShareTarget('sop', 'Shared SOP', sops: [sops['Shared SOP']!]));
    sops.clear();
    final n = jobs.length;
    await applyBundle(b);
    expect(jobs.length, n + 1);
    final j = jobs.firstWhere((j) => j.title == 'Shared SOP');
    expect(j.status, 'new');
    expect(j.steps.length, 2);
    expect(sops, isEmpty);
  });

  test('unknown machines are matched by name, else left for the user', () async {
    final b = Bundle({'format': 'fixit', 'kind': 'job', 'refAssets': {'OTHER-1': 'CNC grinder #1', 'OTHER-2': 'Nowhere machine'}}, {});
    final m = matchMachines(b);
    expect(m['OTHER-1'], 'DEMO-A101');
    expect(m['OTHER-2'], isNull);
  });
}

// v2.0.2 regression: media must really be packed (files, vault files and app-bundled demo assets).
void mediaTests() {}
