import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/add_content.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/store.dart';
import 'package:fix_it/vault_crypto.dart' as vc;

void main() {
  test('VideoClip JSON keeps path, thumbnail, duration, size and encryption flag', () {
    final k = VideoClip(path: '/m/a.enc', thumb: Uint8List.fromList([7, 8]), ms: 61500, size: 2048, label: 'Recording', enc: true);
    final b = VideoClip.fromJson(jsonDecode(jsonEncode(k.toJson())));
    expect([b.path, b.ms, b.size, b.label, b.enc], ['/m/a.enc', 61500, 2048, 'Recording', true]);
    expect(b.thumb, [7, 8]);
    expect(b.duration, '1:01');
  });

  test('job step clips survive a store round trip; legacy video counts become demo clips', () async {
    jobs.insert(0, Job('J-V1', '', 'Video job', '—', '11/10/2026', [JobStep('s', clips: [VideoClip(path: '/m/x.mp4', ms: 5000, size: 99)])]));
    final m = jsonDecode(jsonEncode(await AppDb.i.snapshot())) as Map<String, dynamic>;
    jobs.clear();
    AppDb.i.restore(m);
    final s = jobs.firstWhere((j) => j.id == 'J-V1').steps.single;
    expect([s.clips.single.path, s.clips.single.ms, s.videos], ['/m/x.mp4', 5000, 1]);
    expect(JobStep('legacy', videos: 2).clips.map((c) => c.asset), ['assets/demo/clip.mp4', 'assets/demo/clip.mp4']);
  });

  test('content item carries a clip', () {
    final it = ContentItem.fromJson(ContentItem(ContentKind.video, clip: VideoClip(path: 'p', ms: 1000)).toJson());
    expect(it.clip?.path, 'p');
  });

  test('vault blob encryption round trip and tamper check', () {
    final key = vc.randomBytes(32);
    final plain = Uint8List.fromList(List.generate(100000, (i) => i % 251));
    final sealed = vc.sealBytes(key, plain);
    expect(vc.openBytes(key, sealed), plain);
    sealed[sealed.length - 1] ^= 1;
    expect(() => vc.openBytes(key, sealed), throwsA(anything));
  });
}

