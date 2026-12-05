import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/parts.dart';
import 'package:fix_it/store.dart';

Future<Map<String, dynamic>> roundTrip() async => jsonDecode(jsonEncode(await AppDb.i.snapshot())) as Map<String, dynamic>;

void main() {
  final inbox = <Photo>[];
  final dark = ValueNotifier<bool>(true);
  setUpAll(() {
    inboxRef = () => inbox;
    StoredSettings.values['dark'] = dark;
  });

  test('jobs: steps, media, part allocations and project links survive save/load', () async {
    final j = Job('J-T1', 'DEMO-A101', 'Round trip job', 'A1', '11/10/2026', [
      JobStep('Step with everything', photos: [demo('robot_arm'), Photo(bytes: Uint8List.fromList([1, 2, 3]), label: 'markup copy')], videos: 2, voice: ['Transcript'], docs: ['FANUC alarm list (DEMO) p.2'], parts: {'P001': 2, 'proj:PR1:I1': 5}),
    ], notes: 'note', projectId: 'PR1');
    jobs.insert(0, j);
    final m = await roundTrip();
    jobs.clear();
    AppDb.i.restore(m);
    final b = jobs.firstWhere((x) => x.id == 'J-T1');
    expect([b.title, b.alarm, b.notes, b.projectId], ['Round trip job', 'A1', 'note', 'PR1']);
    final s = b.steps.single;
    expect(s.videos, 2);
    expect(s.voice, ['Transcript']);
    expect(s.docs, ['FANUC alarm list (DEMO) p.2']);
    expect(s.parts, {'P001': 2, 'proj:PR1:I1': 5});
    expect(s.photos.first.asset, 'assets/demo/robot_arm.jpg');
    expect(s.photos.last.bytes, [1, 2, 3]);
    expect(s.photos.last.label, 'markup copy');
  });

  test('asset hubs, asset photos, parts and links', () async {
    hubFor('DEMO-A101').notes.insert(0, 'Saved note');
    hubFor('DEMO-A101').links.add(['OEM portal', 'https://example.com']);
    assets.firstWhere((a) => a.id == 'DEMO-A102').photo = demo('cnc_machine', 'My photo');
    PartsStore.i.parts.insert(0, PartRec('PX', 'X-1', 'Test part', 'Maker', 'RS-1', 'Bay 3', 'Seals', source: 'Manual', assets: {'DEMO-A101'}, notes: ['n1']));
    final m = await roundTrip();
    hubs.clear();
    PartsStore.i.parts.clear();
    assets.firstWhere((a) => a.id == 'DEMO-A102').photo = null;
    AppDb.i.restore(m);
    expect(hubFor('DEMO-A101').notes.first, 'Saved note');
    expect(hubFor('DEMO-A101').links.last, ['OEM portal', 'https://example.com']);
    expect(assets.firstWhere((a) => a.id == 'DEMO-A102').photo?.label, 'My photo');
    final p = PartsStore.i.parts.firstWhere((p) => p.id == 'PX');
    expect([p.partNo, p.location, p.category], ['X-1', 'Bay 3', 'Seals']);
    expect(p.assetIds, {'DEMO-A101'});
    expect(p.notes, ['n1']);
  });

  test('v2.36: old SOPs convert to jobs on restore; inbox and settings', () async {
    final s = sopFor('Test SOP')..steps.add(sopStep('Extra', 'detail'))..version = 4;
    s.revisions.add(SopRev(3, '01/10/2026', 'tidy', [sopStep('Old')]));
    sopLinks['Test SOP'] = {'DEMO-A101', 'DEMO-A102'};
    inbox.add(Photo(bytes: Uint8List.fromList([9]), label: 'quick'));
    dark.value = false;
    final m = await roundTrip();
    sops.clear();
    sopLinks.clear();
    inbox.clear();
    dark.value = true;
    AppDb.i.restore(m);
    // v2.36: an old save's SOP comes back as a regular job, Not started, on its machines
    final b = jobs.firstWhere((j) => j.title == 'Test SOP');
    expect(b.status, 'new');
    expect(b.steps.last.text, 'Extra\ndetail');
    expect(b.machines.toSet(), {'DEMO-A101', 'DEMO-A102'});
    expect(sops, isEmpty);
    expect(inbox.single.bytes, [9]);
    expect(dark.value, isFalse);
  });

  test('schema migration from an unversioned document', () {
    final m = AppDb.migrate({'jobs': []});
    expect(m['schema'], 1);
    expect(AppDb.schema, 1);
  });
}
