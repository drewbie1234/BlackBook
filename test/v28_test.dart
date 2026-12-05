// v2.8: Information section migration, SOP parts, list filters, unprotected bundles, panel safe area.
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/add_content.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/docs.dart';
import 'package:fix_it/ds.dart';
import 'package:fix_it/list_filter.dart';
import 'package:fix_it/parts.dart';
import 'package:fix_it/projects.dart';
import 'package:fix_it/screens.dart' show sopFromJob;
import 'package:fix_it/share_bundle.dart';
import 'package:fix_it/shift.dart';
import 'package:fix_it/store.dart';
import 'package:fix_it/tree.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Future.wait([TreeStore.i.load(), DocStore.i.load(), ProjectStore.i.load(), ShiftStore.i.load()]);
  });

  group('Information section', () {
    test('existing notes and photos appear in it and write back with no loss', () {
      final h = hubFor('DEMO-A001');
      final notes = List.of(h.notes), photos = List.of(h.photos);
      final slots = InfoSlots(notes: h.notes, photos: h.photos, extra: h.info);
      final items = infoItems(slots);
      expect(items.where((i) => i.kind == ContentKind.text).map((i) => i.text), notes);
      expect(items.where((i) => i.kind == ContentKind.photo).map((i) => i.photo), photos);
      // add a voice-only-style text + a doc link, write back
      items.add(ContentItem(ContentKind.doc, ref: 'Some manual'));
      items.add(ContentItem(ContentKind.text, text: 'New note'));
      infoWriteBack(slots, items);
      expect(h.notes, [...notes, 'New note']);
      expect(h.photos, photos, reason: 'same photo objects, same order');
      expect(h.info.single.ref, 'Some manual', reason: 'kinds with no native field go to info');
      expect(infoItems(slots).length, notes.length + photos.length + 2);
    });

    test('single-note items: first note stays in the field, extra notes go to info', () {
      final j = Job('J-T1', '', 'T', '—', '01/01/2026', [], notes: 'old note');
      final slots = InfoSlots(getNote: () => j.notes, setNote: (v) => j.notes = v, extra: j.info);
      final items = infoItems(slots)..add(ContentItem(ContentKind.text, text: 'second'));
      infoWriteBack(slots, items);
      expect(j.notes, 'old note');
      expect(j.info.single.text, 'second');
      expect(infoItems(slots).map((i) => i.text), ['old note', 'second']);
    });

    test('info survives a save/load round trip (jobs, hubs, parts, SOPs, projects)', () async {
      final j = Job('J-T2', 'DEMO-A001', 'T', '—', '01/01/2026', [JobStep('s')], notes: 'n')..info.add(ContentItem(ContentKind.text, text: 'job extra'));
      jobs.add(j);
      hubFor('DEMO-A002').info.add(ContentItem(ContentKind.doc, ref: 'hub doc'));
      PartsStore.i.parts.first.info.add(ContentItem(ContentKind.text, text: 'part extra'));
      sopFor('Dress grinding wheel').info.add(ContentItem(ContentKind.text, text: 'sop info'));
      final snap = jsonDecode(jsonEncode(await AppDb.i.snapshot())) as Map<String, dynamic>;
      jobs.remove(j);
      hubs.remove('DEMO-A002');
      AppDb.i.restore(AppDb.migrate(snap));
      final back = jobs.firstWhere((x) => x.id == 'J-T2');
      expect(back.notes, 'n');
      expect(back.info.single.text, 'job extra');
      expect(hubFor('DEMO-A002').info.single.ref, 'hub doc');
      expect(PartsStore.i.parts.first.info.single.text, 'part extra');
      expect(jobs.firstWhere((j) => j.title == 'Dress grinding wheel').info.single.text, 'sop info'); // v2.36: SOP info moves onto the job
      final p = Project(id: 'PRT', name: 'x')..info.add(ContentItem(ContentKind.text, text: 'proj'));
      p.items.add(ProjItem(id: 'i', name: 'n', notes: 'item note')..info.add(ContentItem(ContentKind.text, text: 'item extra')));
      final p2 = Project.fromJson(jsonDecode(jsonEncode(p.toJson())));
      expect(p2.info.single.text, 'proj');
      expect(p2.items.single.notes, 'item note');
      expect(p2.items.single.info.single.text, 'item extra');
    });
  });

  group('SOP parts', () {
    test('step parts encode/decode, SOP total, part page lists the SOP', () {
      final s = sopFor('Dress grinding wheel');
      setSopStepParts(s.steps.first, {'P006': 2, 'P011': 1});
      expect(sopStepParts(s.steps.first), {'P006': 2, 'P011': 1});
      expect(s.parts['P006'], 2);
      // v2.36: parts on procedures now live on jobs (see v236_test)
      setSopStepParts(s.steps.first, {});
      expect(s.steps.first.containsKey('parts'), isFalse);
    });
    test('Make SOP from a job carries its parts', () {
      final j = jobs.firstWhere((j) => j.id == 'J-0142');
      final s = sopFromJob(j);
      expect(s.parts, {'P030': 2, 'P031': 1});
    });
  });

  test('list filters: any-of within a dimension, all dimensions', () {
    final f = ListFilters();
    expect(f.ok('machine', ['A']), isTrue);
    f.sel['machine'] = {'A', 'B'};
    expect(f.ok('machine', ['B']), isTrue);
    expect(f.ok('machine', ['C']), isFalse);
    expect(f.ok('group', ['x']), isTrue);
    final g = TreeStore.i.groups.first;
    final a = TreeStore.i.assetGroup.entries.firstWhere((e) => e.value == g.id).key;
    expect(groupsOfAsset(a), contains(g.id));
  });

  group('unprotected .fixit', () {
    Bundle sample() => Bundle({
          'format': 'fixit', 'v': 1, 'kind': 'full', 'title': 't',
          'jobs': [{'id': 'J1', 'steps': [{'photos': [{'m': 'media/1.jpg'}], 'clips': [], 'audio': []}]}],
          'vault': [{'id': 'V1', 'title': 'PLC login', 'pass': 'secret', 'content': [{'k': 'photo', 'ph': {'m': 'media/2.jpg'}}]}],
        }, {'media/1.jpg': Uint8List.fromList([1, 2, 3]), 'media/2.jpg': Uint8List.fromList([9, 9, 9])});

    test('no PIN: detected as unprotected, opens without a PIN, readable', () {
      final f = sealBundle(sample());
      expect(isFixit(f), isTrue);
      expect(isProtected(f), isFalse);
      expect(needsPin(f), isFalse);
      final back = openBundle(f);
      expect(back.jobs.single['id'], 'J1');
      expect(back.media['media/1.jpg'], [1, 2, 3]);
    });
    test('vault logins and their media are always left out of an unprotected file', () {
      final f = sealBundle(sample());
      final back = openBundle(f);
      expect(back.vault, isEmpty);
      expect(back.json['vaultOmitted'], 1);
      expect(back.media.containsKey('media/2.jpg'), isFalse);
      expect(utf8.decode(f, allowMalformed: true).contains('secret'), isFalse);
    });
    test('PIN-protected files still need the PIN and keep the vault', () {
      final f = sealBundle(sample(), pin: '1357');
      expect(isProtected(f), isTrue);
      expect(needsPin(f), isTrue);
      expect(() => openBundle(f, pin: '0000'), throwsFormatException);
      expect(openBundle(f, pin: '1357').vault.single['id'], 'V1');
    });
  });

  testWidgets('FULL / HALF / MINI panels stay below the status bar', (t) async {
    await t.binding.setSurfaceSize(const Size(412, 915));
    late BuildContext ctx;
    await t.pumpWidget(MaterialApp(home: MediaQuery(data: const MediaQueryData(size: Size(412, 915), padding: EdgeInsets.only(top: 40)), child: Builder(builder: (c) { ctx = c; return const Scaffold(); }))));
    for (final s in PanelSize.values) {
      showPanel(context: ctx, title: 'Panel', size: s, builder: (_) => ListView(children: [for (var i = 0; i < 60; i++) Text('row $i')]));
      await t.pumpAndSettle();
      final top = t.getTopLeft(find.byKey(Key('panel_${s.name}'))).dy;
      expect(top, greaterThanOrEqualTo(40 + 20), reason: '${s.name} leaves a clear gap below the status bar');
      expect(t.getTopLeft(find.byIcon(Icons.close)).dy, greaterThan(40));
      Navigator.pop(ctx);
      await t.pumpAndSettle();
    }
  });
}
