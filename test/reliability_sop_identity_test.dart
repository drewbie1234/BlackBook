import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/add_content.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/share_bundle.dart';
import 'package:fix_it/sop_migrate.dart';
import 'package:fix_it/store.dart';

Bundle procedure(String instruction, {String machine = '', String? mediaName, List<int> bytes = const [1], int version = 1}) => Bundle({
  'format': 'fixit', 'kind': 'sop', 'title': 'Belt change',
  'sops': {'Belt change': Sop('Belt change', version: version, steps: [sopStep(instruction)]).toJson()},
  'sopLinks': {'Belt change': [if (machine.isNotEmpty) machine]},
  if (mediaName != null) 'sopInfo': {'Belt change': [{'k': 'photo', 'ph': {'m': mediaName, 'l': 'Procedure photo'}}]},
}, {?mediaName: Uint8List.fromList(bytes)});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppDb.i.halt();
    jobs.clear(); assets.clear(); hubs.clear(); sops.clear(); sopLinks.clear();
    deletedSops.clear(); sopsMigrated = true;
  });

  test('revised same-title procedures are kept while identical repeat imports are ignored', () async {
    await applyBundle(procedure('Old instructions'));
    expect(jobs.single.steps.single.text, 'Old instructions');
    await applyBundle(procedure('Revised isolation instructions'));
    expect(jobs.map((j) => j.steps.single.text), containsAll(['Old instructions', 'Revised isolation instructions']));
    await applyBundle(procedure('Old instructions'));
    await applyBundle(procedure('Revised isolation instructions'));
    expect(jobs, hasLength(2));
  });

  test('identity includes attachments, versions and machine links, not ZIP member names', () async {
    await applyBundle(procedure('Isolate', mediaName: 'media/1.jpg'));
    await applyBundle(procedure('Isolate', mediaName: 'media/renamed.jpg'));
    expect(jobs, hasLength(1), reason: 'Repacking the same photo does not create a new procedure');
    await applyBundle(procedure('Isolate', mediaName: 'media/1.jpg', bytes: [2]));
    expect(jobs, hasLength(2), reason: 'A changed attachment must be preserved');
    await applyBundle(procedure('Isolate', mediaName: 'media/1.jpg', machine: 'USR-other'));
    expect(jobs, hasLength(3), reason: 'The procedure for another machine must not disappear');
    await applyBundle(procedure('Isolate', mediaName: 'media/1.jpg', version: 2));
    expect(jobs, hasLength(4));
  });

  test('fingerprints survive database reload, job transfer and failed import rollback', () async {
    await applyBundle(procedure('Isolate'));
    final fingerprint = jobs.single.fromSopFingerprint;
    expect(fingerprint, isNotNull);
    AppDb.i.restore(await AppDb.i.snapshot(), migrateLegacy: false);
    expect(jobs.single.fromSopFingerprint, fingerprint);
    final shared = await buildBundle(ShareTarget.section('jobs'));
    jobs.clear();
    await applyBundle(shared);
    expect(jobs.single.fromSopFingerprint, fingerprint);
    await applyBundle(procedure('Isolate'));
    expect(jobs, hasLength(1));

    final invalid = Bundle({
      'format': 'fixit', 'kind': 'section', 'title': 'Jobs',
      'manifest': {'scope': 'section', 'section': 'jobs'},
      'jobs': [{'id': 'J-bad', 'steps': [{'parts': {'P': 'not-a-number'}}]}],
    }, {});
    await expectLater(applyBundle(invalid, replace: true), throwsA(anything));
    expect(jobs.single.fromSopFingerprint, fingerprint);
    await applyBundle(procedure('Isolate'));
    expect(jobs, hasLength(1));
  });

  test('old title-only provenance cannot discard a new incoming procedure', () async {
    jobs.add(Job('J-old', '', 'Belt change', '', '', [JobStep('Old conversion')])..fromSop = 'Belt change');
    await applyBundle(procedure('New isolation instructions'));
    await applyBundle(procedure('New isolation instructions'));
    expect(jobs, hasLength(2));
    expect(jobs.map((j) => j.steps.single.text), containsAll(['Old conversion', 'New isolation instructions']));
  });

  test('startup migration preserves changed information before removing legacy records', () {
    Sop source(String note) => Sop('Bearing change', steps: [sopStep('Isolate')],
        info: [ContentItem(ContentKind.text, text: note, at: DateTime(2026))]);
    sops['Bearing change'] = source('Original information');
    expect(migrateSopsToJobs(), 1);
    sops['Bearing change'] = source('Changed information');
    expect(migrateSopsToJobs(), 1);
    expect(jobs.map((j) => j.info.single.text), containsAll(['Original information', 'Changed information']));
    sops['Bearing change'] = source('Changed information');
    expect(migrateSopsToJobs(), 0);
    expect(jobs, hasLength(2));
    expect(sops, isEmpty);
  });
}
