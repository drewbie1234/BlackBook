import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/trash.dart';
import 'package:fix_it/tree.dart';
import 'package:fix_it/crewlink/link.dart';
import 'package:fix_it/crew_join.dart';
import 'package:fix_it/presets.dart';
import 'package:fix_it/h2h.dart';
import 'package:fix_it/team.dart' show TeamStore;
import 'package:fix_it/share_bundle.dart' show appVersion;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('version is 2.35.1', () => expect(appVersion, '2.39.4'));

  test('SOPs can be deleted, stay deleted (even demo ones) and come back from Recently deleted', () {
    final title = allSopTitles().first;
    sopFor(title);
    final t = trashSop(title);
    expect(allSopTitles(), isNot(contains(title)));
    expect(Trash.i.items, contains(t));
    restoreTrash(t);
    expect(allSopTitles(), contains(title));
    expect(Trash.i.items, isNot(contains(t)));
  });

  test('a machine delete keeps its jobs (unlinked), and undo links them back', () {
    final a = assets.firstWhere((x) => x.id == 'DEMO-A003');
    final j = Job('J-9351', 'DEMO-A003', 'multi', '—', '15/10/2026', [JobStep('a')], status: 'open', machines: ['DEMO-A003', 'DEMO-A101']);
    jobs.insert(0, j);
    final t = trashAsset(a);
    expect(jobs, contains(j));
    expect(j.machines, ['DEMO-A101']);
    restoreTrash(t);
    expect(j.machines, ['DEMO-A003', 'DEMO-A101']);
    jobs.remove(j);
  });

  test('jobs on several machines show in each machine\'s history', () {
    final j = Job('J-9352', 'M1', 'two', '—', '15/10/2026', [], machines: ['M1', 'M2']);
    expect(j.on('M1'), isTrue); expect(j.on('M2'), isTrue); expect(j.on('M3'), isFalse);
    expect(j.onAny({'M3', 'M2'}), isTrue);
    expect(j.assetId, 'M1');
    expect(Job('J-9353', 'M9', 'old', '—', '15/10/2026', []).machines, ['M9'], reason: 'old single-machine jobs migrate');
  });

  test('groups and steps go to Recently deleted and come back', () {
    final g = TreeStore.i.add('Test group 2351', null);
    final tg = trashGroup(g);
    expect(TreeStore.i.groups.any((x) => x.id == g.id), isFalse);
    restoreTrash(tg);
    expect(TreeStore.i.groups.any((x) => x.id == g.id), isTrue);
    final j = Job('J-9354', 'M1', 's', '—', '15/10/2026', [JobStep('one'), JobStep('two')]);
    jobs.insert(0, j);
    final ts = trashJobStep(j, 0);
    expect(j.steps.single.text, 'two');
    expect(canRestore(ts), isTrue);
    restoreTrash(ts);
    expect(j.steps.map((s) => s.text), ['one', 'two']);
    jobs.remove(j);
  });

  test('Team Link: plain fixes for the common failures', () {
    expect(fixFor('MISSING_PERMISSION_BLUETOOTH'), contains('Nearby devices'));
    expect(fixFor('Join refused'), contains('Allow'));
    expect(fixFor('Codes didn\'t match'), contains('4 digits'));
    expect(fixFor('That phone isn\'t on your team'), contains('same team'));
    expect(timeoutText(TeamStore.i), contains('No phone found'));
  });

  test('Dolphin: show contents lists sections and marks missing buttons', () {
    const ini = '[GCPad1]\nDevice = Android/0/Gamepad\nButtons/A = `Button A`\nButtons/B = `Button B`\n[GCPad2]\nDevice = x\n';
    final s = iniSections(ini);
    expect(s.map((e) => e.$1), ['GCPad1', 'GCPad2']);
    expect(s.first.$2.length, 3);
    expect(missingButtons('GCPad1', s.first.$2), ['X', 'Y', 'Z', 'Start']);
    expect(missingButtons('Profile', const [], kind: 'wiimote'), contains('Home'));
  });

  test('Dolphin: Apply to port writes the chosen port, backs up, Source = 1 for Wii, and verifies by reading back', () async {
    final files = <String, String>{'Config/GCPadNew.ini': '[GCPad1]\nDevice = old\n', 'Config/WiimoteNew.ini': '[Wiimote1]\nSource = 0\n'};
    Future<String?> rd(String p) async => files[p];
    Future<void> wr(String p, String t) async => files[p] = t;
    const gc = '[Profile]\nDevice = Android/0/Gamepad\nButtons/A = a\nButtons/B = b\nButtons/X = x\nButtons/Y = y\nButtons/Z = z\nButtons/Start = s\n';
    expect(await applyProfileToPort(rd, wr, 'gcpad', gc, 2), isTrue);
    expect(files['Config/GCPadNew.ini'], contains('[GCPad2]'));
    expect(files['Config/GCPadNew.ini'], contains('Device = old'), reason: 'port 1 untouched');
    expect(files['Config/GCPadNew.ini.blackbook-backup'], '[GCPad1]\nDevice = old\n');
    const wii = '[Profile]\nSource = 0\nButtons/A = a\nButtons/B = b\nButtons/1 = 1\nButtons/2 = 2\nButtons/- = m\nButtons/+ = p\nButtons/Home = h\n';
    expect(await applyProfileToPort(rd, wr, 'wiimote', wii, 1), isTrue);
    expect(iniGet(files['Config/WiimoteNew.ini']!, 'Wiimote1', 'Source'), '1');
    expect(await applyProfileToPort(rd, wr, 'gcpad', '[Profile]\nButtons/A = a\n', 3), isFalse, reason: 'missing buttons fail the read-back check');
  });

  testWidgets('Dolphin: Show contents dropdown reads the file when opened', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: FileContents('x', () async => '[GCPad1]\nButtons/A = a\n'))));
    expect(find.byKey(const Key('fc_body_x')), findsNothing);
    await t.tap(find.byKey(const Key('show_x')));
    await t.pumpAndSettle();
    expect(find.textContaining('Buttons/A = a'), findsOneWidget);
    expect(find.byKey(const Key('fc_missing_x_Start')), findsOneWidget);
    expect(find.textContaining('1 keys'), findsOneWidget);
  });

  test('head-to-head: +1, tally, undo, delete and restore', () {
    final s = H2hStore()..persist = false;
    final h = s.add('Ann', 'Bob', 'Pool');
    s.win(h, 0); s.win(h, 0); s.win(h, 1);
    expect(h.tally, '2 – 1');
    s.undo(h);
    expect(h.tally, '2 – 0');
    s.remove(h); expect(s.list, isEmpty);
    s.restore(h, 0); expect(s.list.single.title, 'Ann vs Bob');
  });

  test('Team Link activity log keeps events with their fix', () {
    final l = CrewLink(transports: const [], identity: () => throw UnimplementedError(), confirmCode: (_, _) async => true);
    l.note('error', 'Nearby could not start', fix: 'Turn on Bluetooth');
    expect(l.lastError?.fix, 'Turn on Bluetooth');
    expect(linkPhase(null).$1, JoinPhase.off);
  });
}
