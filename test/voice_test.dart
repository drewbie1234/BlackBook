import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/add_content.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/store.dart';

void main() {
  test('VoiceNote JSON keeps file, duration, size, transcript and encryption', () {
    final v = VoiceNote(path: '/m/v.enc', ms: 95000, size: 512, transcript: 'Check preload', enc: true);
    final b = VoiceNote.fromJson(jsonDecode(jsonEncode(v.toJson())));
    expect([b.path, b.ms, b.size, b.transcript, b.enc], ['/m/v.enc', 95000, 512, 'Check preload', true]);
    expect(b.duration, '1:35');
  });

  test('step voice notes persist through the store', () async {
    jobs.insert(0, Job('J-A1', '', 'Audio job', '—', '11/10/2026', [JobStep('s', audio: [VoiceNote(path: '/m/a.m4a', ms: 3000, transcript: 'noisy bearing')])]));
    final m = jsonDecode(jsonEncode(await AppDb.i.snapshot())) as Map<String, dynamic>;
    jobs.clear();
    AppDb.i.restore(m);
    final a = jobs.firstWhere((j) => j.id == 'J-A1').steps.single.audio.single;
    expect([a.path, a.ms, a.transcript], ['/m/a.m4a', 3000, 'noisy bearing']);
  });

  test('content voice item carries audio and a searchable transcript', () {
    final it = ContentItem.fromJson(ContentItem(ContentKind.voice, audio: VoiceNote(path: 'p', transcript: 'hello'), text: 'hello').toJson());
    expect([it.audio?.path, it.audio?.transcript, it.text], ['p', 'hello', 'hello']);
  });
}
