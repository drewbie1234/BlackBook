// v2.10: passphrase-protected files (old files still open), Quick photo (single / multiple, optional comments,
// ONE inbox entry, filed as ONE Information item), and persistence of the new photo groups.
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/add_content.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/docs.dart';
import 'package:fix_it/parts.dart';
import 'package:fix_it/quick_photo.dart';
import 'package:fix_it/share_bundle.dart';
import 'package:fix_it/share_ui.dart' show askProtection, Protection;
import 'package:fix_it/store.dart';
import 'package:fix_it/tree.dart';
import 'package:fix_it/vault_crypto.dart' as vc;

Future<BuildContext> host(WidgetTester t, Widget w) async {
  await t.binding.setSurfaceSize(const Size(412, 915));
  late BuildContext ctx;
  await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: Builder(builder: (c) { ctx = c; return w; })));
  await t.pump(const Duration(milliseconds: 300));
  return ctx;
}

Bundle sample() => Bundle({'format': 'fixit', 'kind': 'job', 'title': 'Test', 'jobs': [], 'vault': []}, {});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await TreeStore.i.load();
    await DocStore.i.load();
    quickGroups.clear();
    var n = 0;
    quickShoot = (_) async => demo(['cnc_handwheel', 'cmm_room', 'cnc_mill_old'][n++ % 3], 'Quick photo');
  });

  group('passphrase files', () {
    test('passphrase file is mode 3 (600k rounds); wrong passphrase fails; right one opens', () {
      final f = sealBundle(sample(), pin: 'correct horse battery', strong: true);
      expect(f[6], 3);
      expect(needsPin(f), isTrue);
      expect(isPassphrase(f), isTrue);
      expect(() => openBundle(f, pin: 'wrong horse battery'), throwsFormatException);
      expect(openBundle(f, pin: 'correct horse battery').json['title'], 'Test');
      expect(passphraseIterations, greaterThanOrEqualTo(600000));
    });

    test('old files still open: PIN (mode 1, 60k), unprotected (mode 0), session key (mode 2)', () {
      final pin = sealBundle(sample(), pin: '4821');
      expect(pin[6], 1);
      expect(isPassphrase(pin), isFalse);
      expect(openBundle(pin, pin: '4821').json['title'], 'Test');
      expect(openBundle(sealBundle(sample())).json['title'], 'Test');
      final k = vc.randomBytes(32);
      expect(openBundle(sealBundle(sample(), sessionKey: k), sessionKey: k).json['title'], 'Test');
      // a file written by v2.9 (built here byte-for-byte with the old 60k PIN derivation) opens unchanged
      final salt = Uint8List(16);
      final old = Uint8List.fromList([...ascii.encode(bundleMagic), 1, ...salt, ...vc.sealBytes(vc.pbkdf2('1234', salt, 60000), zipBundle(sample()))]);
      expect(openBundle(old, pin: '1234').json['title'], 'Test');
    });

    testWidgets('protection sheet offers PIN or Passphrase; passphrase needs 10+ chars and returns strong', (t) async {
      final c = await host(t, const Scaffold());
      Protection? out;
      askProtection(c, 'Protect the file').then((v) => out = v);
      await t.pumpAndSettle();
      await t.tap(find.text('Passphrase'));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('pass1')), 'short');
      await t.enterText(find.byKey(const Key('pass2')), 'short');
      await t.pump();
      expect(t.widget<ButtonStyleButton>(find.descendant(of: find.byKey(const Key('protect_ok')), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton))).onPressed, isNull);
      await t.enterText(find.byKey(const Key('pass1')), 'four random words here');
      await t.enterText(find.byKey(const Key('pass2')), 'four random words here');
      await t.pump();
      await t.ensureVisible(find.byKey(const Key('protect_ok')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('protect_ok')));
      await t.pumpAndSettle();
      expect(out?.pin, 'four random words here');
      expect(out?.strong, isTrue);
    });
  });

  group('Quick photo', () {
    testWidgets('Single: camera opens at once, optional comment, Done saves ONE inbox entry', (t) async {
      final c = await host(t, const Scaffold());
      quickPhoto(c);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('quick_single')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('quick_comment')), 'Coolant leak at the pump');
      await t.tap(find.byKey(const Key('quick_done')));
      await t.pumpAndSettle();
      expect(quickGroups, hasLength(1));
      expect(quickGroups.single.kind, ContentKind.group);
      expect(quickGroups.single.photos, hasLength(1));
      expect(quickGroups.single.text, 'Coolant leak at the pump');
    });

    testWidgets('Single: Skip saves with no comment (comments never required)', (t) async {
      final c = await host(t, const Scaffold());
      quickPhoto(c);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('quick_single')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('quick_skip')));
      await t.pumpAndSettle();
      expect(quickGroups.single.text, '');
    });

    testWidgets('Multiple: shoot 3, per-photo comment on one, group comment, Done → ONE entry', (t) async {
      final c = await host(t, const Scaffold());
      quickPhoto(c);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('quick_multi')));
      await t.pumpAndSettle(); // camera opens straight away: 1 shot
      await t.tap(find.byKey(const Key('quick_shutter')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('quick_shutter')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('quick_shot_2')), findsOneWidget);
      await t.tap(find.byKey(const Key('quick_shot_1')));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).last, 'Cracked housing');
      await t.tap(find.text('Save').last);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('quick_done')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('quick_group_comment')), 'Spindle bearing, Grinder A');
      await t.tap(find.byKey(const Key('quick_save')));
      await t.pumpAndSettle();
      expect(quickGroups, hasLength(1));
      final g = quickGroups.single;
      expect(g.photos, hasLength(3));
      expect(g.notes, ['', 'Cracked housing', '']);
      expect(g.text, 'Spindle bearing, Grinder A');
    });

    testWidgets('remembers the last mode (shown first / highlighted)', (t) async {
      SharedPreferences.setMockInitialValues({'fixit_quick_mode': 'multi'});
      final c = await host(t, const Scaffold());
      quickPhoto(c);
      await t.pumpAndSettle();
      expect(find.descendant(of: find.byKey(const Key('quick_multi')), matching: find.text('Multiple')), findsOneWidget);
      expect(t.widget(find.byKey(const Key('quick_multi'))), isA<FilledButton>());
    });

    testWidgets('filing into a job step adds exactly ONE Information item and empties the inbox entry', (t) async {
      final j = jobs.first;
      final before = j.steps.first.info.length;
      final g = ContentItem.group([demo('cmm_room'), demo('cnc_handwheel')], notes: ['', 'see wear'], text: 'Before repair');
      quickGroups.add(g);
      final c = await host(t, const Scaffold());
      fileGroup(c, g);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('file_to_job')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(Key('file_job_${j.id}')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('file_step_0')));
      await t.pumpAndSettle();
      expect(j.steps.first.info.length, before + 1);
      expect(j.steps.first.info.last.photos, hasLength(2));
      expect(quickGroups, isEmpty);
      j.steps.first.info.remove(g);
    });

    testWidgets('filing into a part adds ONE item; the Information section shows it as one card', (t) async {
      final p = PartsStore.i.parts.first;
      final g = ContentItem.group([demo('cmm_room'), demo('cnc_handwheel'), demo('cnc_mill_old')], text: 'Old stock');
      quickGroups.add(g);
      final c = await host(t, const Scaffold());
      final before = p.info.length;
      fileGroup(c, g);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('file_to_part')));
      await t.pumpAndSettle();
      await t.tap(find.text(p.desc).last);
      await t.pumpAndSettle();
      expect(p.info.length, before + 1);
      await host(t, Scaffold(body: SingleChildScrollView(child: InformationSection(slots: InfoSlots(photos: p.photos, extra: p.info), onChanged: () async {}))));
      expect(find.byKey(const Key('photo_group')), findsOneWidget);
      expect(find.textContaining('3 photos · Old stock'), findsOneWidget);
      p.info.remove(g);
    });

    test('photo groups survive save/load (inbox + job step info) and export as one line', () async {
      quickGroups.add(ContentItem.group([demo('cmm_room')], notes: ['probe tip'], text: 'CMM'));
      jobs.first.steps.first.info.add(ContentItem.group([demo('cnc_handwheel'), demo('cmm_room')], text: 'filed'));
      final snap = jsonDecode(jsonEncode(await AppDb.i.snapshot())) as Map<String, dynamic>;
      quickGroups.clear();
      jobs.first.steps.first.info.clear();
      AppDb.i.restore(AppDb.migrate(snap));
      expect(quickGroups.single.notes, ['probe tip']);
      expect(jobs.first.steps.first.info.single.photos, hasLength(2));
      expect(mediaExportLines(jobStepMedia(jobs.first.steps.first)).last, startsWith('Photo group · 2 photos: filed'));
      expect(mediaPhotos(jobStepMedia(jobs.first.steps.first)).length, greaterThanOrEqualTo(2), reason: 'group photos are embedded in exports');
      jobs.first.steps.first.info.clear();
    });
  });
}
