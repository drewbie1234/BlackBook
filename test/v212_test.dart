// v2.12: Fix-it → Fettle. Visible name changes; data, keys and old files keep working.
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/backups.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/me.dart';
import 'package:fix_it/onboarding.dart';
import 'package:fix_it/save_file.dart';
import 'package:fix_it/share_bundle.dart';
import 'package:fix_it/storage_scan.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('settings saved by Fix-it (old fixit_ keys) still load', () async {
    SharedPreferences.setMockInitialValues({'fixit_me_name': 'Drew', 'fixit_last_backup': '2026-10-11T15:23:00.000'});
    await loadMe();
    expect(meName.value, 'Drew');
    expect(lastBackup.value, DateTime(2026, 10, 11, 15, 23));
  });

  test('a real .fixit file written by Fix-it v2.11 still opens (PIN and unprotected)', () {
    final pinned = File('test/fixtures/Fix-it_Old_job-20261011-1523.fixit').readAsBytesSync();
    final open = File('test/fixtures/Fix-it_open-20261011-1524.fixit').readAsBytesSync();
    expect(isFixit(pinned), isTrue);
    expect(() => openBundle(pinned, pin: '0000'), throwsA(anything));
    for (final b in [openBundle(pinned, pin: '1234'), openBundle(open)]) {
      expect(b.json['format'], 'fixit');
      expect(b.json['kind'], 'job');
      expect('${b.json}', contains('Made by Fix-it v2.11'));
    }
  });

  test('new files keep the same format id, so they open in Fix-it-era readers too', () async {
    final b = await buildBundle(ShareTarget('job', 'New job', jobs: [Job('J-NEW', 'DEMO-A101', 'Fettle job', 'E17', '12/10/2026', [JobStep('s')])]));
    expect(b.json['format'], 'fixit');
    expect(b.json['from'], 'Black Book'); // v2.14 name
    final again = openBundle(sealBundle(b, pin: '4321'), pin: '4321');
    expect('${again.json}', contains('Fettle job'));
  });

  test('new files are named .fettle; old and new names read nicely', () {
    expect(datedName('Fettle backup', 'fettle'), matches(RegExp(r'^Fettle_backup-\d{8}-\d{4}\.fettle$')));
    expect(friendlyFileTitle('Fettle_backup-20261012-1200.fettle'), 'Full backup');
    expect(friendlyFileTitle('Fix-it_backup-20261011-1523.fixit'), 'Full backup');
    expect(friendlyFileTitle('Fix-it_Old_job-20261011-1523.fixit'), 'Old job');
    expect(friendlyFileTitle('Fettle_Pump_room-20261012-1200.fettle'), 'Pump room');
  });

  test('Downloads: new Fettle folder first, old Fix-it folder still read; both extensions count as backups', () {
    expect(downloadsFolders, ['Black Book', 'Fettle', 'Fix-it']); // v2.14 first
    expect(catOf('/data/app/backups/a.fettle'), StoreCat.backups);
    expect(catOf('/data/app/backups/a.fixit'), StoreCat.backups);
  });

  test('no "Fix-it" left in onboarding text or the in-app guide', () {
    final texts = [
      for (final w in welcomeCards) ...[w.title, w.body],
      for (final t in tourSteps) ...[t.title, t.body],
      for (final l in sectionTips) for (final (a, b) in l) ...[a, b],
      File('assets/help/guide.md').readAsStringSync(),
    ].join('\n');
    expect(texts, isNot(contains('Fix-it')));
    expect(welcomeCards.first.title, contains('Black Book')); // v2.14 name
  });

  test('no "Fix-it" in user-visible strings in lib/ (internal keys excepted)', () {
    final hits = <String>[];
    for (final f in Directory('lib').listSync().whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      for (final raw in f.readAsLinesSync()) {
        final l = raw.replaceAll(RegExp(r'\s//\s.*$'), ''); // drop trailing comments
        if (l.contains('Fix-it') && !l.contains("'Fix-it']") && !l.trimLeft().startsWith('//') && !l.contains('Fix-?it')) hits.add('${f.path}: $l');
      }
    }
    expect(hits, isEmpty);
  });
}
