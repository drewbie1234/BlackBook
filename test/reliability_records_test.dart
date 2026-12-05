import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/add_content.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/gallery.dart';
import 'package:fix_it/jobs.dart';
import 'package:fix_it/safety.dart';
import 'package:fix_it/trash.dart';
import 'package:fix_it/tree.dart';

Future<void> host(WidgetTester t, Widget child) async {
  await t.binding.setSurfaceSize(const Size(600, 1000));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(MaterialApp(home: Scaffold(body: child)));
  await t.pumpAndSettle();
}

File mediaFile(String ext) {
  final dir = Directory.systemTemp.createTempSync('blackbook-records-');
  addTearDown(() => dir.deleteSync(recursive: true));
  return File('${dir.path}/recording.$ext')..writeAsBytesSync([1, 2, 3]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    assets.clear();
    jobs.clear();
    Trash.i.items.clear();
    quickGroups.clear();
    final tree = TreeStore.i;
    tree.groups.clear();
    tree.userAssets.clear();
    tree.assetGroup.clear();
    tree.edits.clear();
    tree.deleted.clear();
    SafetyStore.i..persist = false..fromJson({});
  });

  test('new assets stay distinct after deleting an earlier asset and reloading', () async {
    final tree = TreeStore.i;
    final first = tree.newAsset('First machine', '', null);
    final second = tree.newAsset('Second machine', '', null);
    trashAsset(first);
    final third = tree.newAsset('Third machine', '', null);

    expect(third.id, isNot(second.id));
    expect(third.id, isNot(first.id), reason: 'The first machine is restorable');
    await tree.save();
    assets.clear();
    tree.userAssets.clear();
    await tree.load();
    expect(assets.map((a) => a.name), ['Second machine', 'Third machine']);
  });

  test('new and duplicated assets reserve IDs kept in Recently deleted', () {
    final tree = TreeStore.i;
    final first = tree.newAsset('First machine', '', null);
    final removed = tree.newAsset('Removed machine', '', null);
    final trashed = trashAsset(removed);
    final duplicate = duplicateAsset(first, 'Duplicate', save: false);
    final next = tree.newAsset('Next machine', '', null);

    expect({first.id, removed.id, duplicate.id, next.id}, hasLength(4));
    restoreTrash(trashed);
    expect(assets.map((a) => a.name), contains('Removed machine'));
    expect(assets.map((a) => a.id).toSet(), hasLength(4));
  });

  test('Repeat edits leave original transcripts, notes, groups and safety intact', () {
    final source = Job('J-0200', '', 'Service', '', '16/10/2026', [
      JobStep('Fit',
          audio: [VoiceNote(path: '/media/step.m4a', transcript: 'Original transcript')],
          photos: [Photo(path: '/media/photo.jpg')],
          clips: [VideoClip(path: '/media/clip.mp4')],
          parts: {'part': 2},
          info: [ContentItem.group([Photo(path: '/media/group.jpg')], notes: ['Original caption'], text: 'Original group')],
          safety: StepSafety(de: ['Electrical'], deDone: true, loto: ['Q1'], lotoDone: ['Q1']),
          done: true),
    ], info: [ContentItem(ContentKind.voice, text: 'Original note', audio: VoiceNote(path: '/media/note.m4a', transcript: 'Original note'))]);
    jobs.add(source);
    final copy = repeatJob(source);
    copy.steps.single.audio.single.transcript = 'New transcript';
    copy.steps.single.info.single.notes[0] = 'New caption';
    copy.steps.single.info.single.photos.clear();
    copy.steps.single.parts['part'] = 5;
    copy.info.single.text = 'New note';
    copy.info.single.audio!.transcript = 'New note';

    expect(source.steps.single.audio.single.transcript, 'Original transcript');
    expect(source.steps.single.info.single.notes, ['Original caption']);
    expect(source.steps.single.info.single.photos, hasLength(1));
    expect(source.steps.single.parts['part'], 2);
    expect(source.info.single.text, 'Original note');
    expect(source.info.single.audio!.transcript, 'Original note');
    expect(copy.steps.single.safety.deDone, isFalse);
    expect(copy.steps.single.safety.lotoDone, isEmpty);
    expect(copy.steps.single.done, isFalse);
    expect(source.steps.single.safety.ticked, isTrue);
    expect(identical(copy.steps.single.clips.single, source.steps.single.clips.single), isFalse,
        reason: 'Gallery selection must distinguish each record');
    expect(identical(copy.steps.single.photos.single, source.steps.single.photos.single), isFalse);
    expect(copy.steps.single.clips.single.path, source.steps.single.clips.single.path);
  });

  for (final kind in [ContentKind.voice, ContentKind.video]) {
    testWidgets('removing repeated Information ${kind.name} preserves original media', (t) async {
      final file = mediaFile(kind == ContentKind.voice ? 'm4a' : 'mp4');
      final source = Job('J-0201', '', 'Service', '', '16/10/2026', [], info: [
        ContentItem(kind,
            audio: kind == ContentKind.voice ? VoiceNote(path: file.path) : null,
            clip: kind == ContentKind.video ? VideoClip(path: file.path) : null),
      ]);
      jobs.add(source);
      final copy = repeatJob(source);
      await host(t, AddContentSection(items: copy.info));
      await t.tap(find.byTooltip('More'));
      await t.pumpAndSettle();
      await t.tap(find.text('Remove'));
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();

      expect(copy.info, isEmpty);
      expect(source.info, hasLength(1));
      expect(await t.runAsync(() => file.readAsBytes()), [1, 2, 3]);
    });
  }

  testWidgets('Gallery deletes only the selected repeated clip and preserves its file', (t) async {
    final file = mediaFile('mp4');
    final source = Job('J-0202', '', 'Service', '', '16/10/2026', [JobStep('Fit', clips: [VideoClip(path: file.path)])]);
    jobs.add(source);
    final copy = repeatJob(source);
    await host(t, const GalleryScreen(initialFilter: 'Jobs'));
    await t.tap(find.byKey(const Key('gallery_select')));
    await t.pump();
    // The caption opens the owning job even in selection mode; select the
    // first thumbnail (the repeated job is inserted before the original).
    await t.tap(find.byIcon(Icons.play_circle_fill).first);
    await t.pump();
    expect(find.text('1 selected'), findsOneWidget);
    await t.tap(find.byKey(const Key('gact_Delete')));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Delete'));
    await t.pumpAndSettle();

    expect(copy.steps.single.clips, isEmpty);
    expect(source.steps.single.clips, hasLength(1));
    expect(await t.runAsync(() => file.readAsBytes()), [1, 2, 3]);
  });

  testWidgets('adding an energy source requires a fresh de-energise confirmation', (t) async {
    final safety = StepSafety(de: ['Electrical'], deDone: true);
    await host(t, SafetyRow(safety, changed: () {}));
    await t.tap(find.byKey(const Key('safety_de')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('de_Hydraulic')));
    await t.pump();
    await t.tap(find.byKey(const Key('safety_ok')));
    await t.pumpAndSettle();

    expect(safety.de, containsAll(['Electrical', 'Hydraulic']));
    expect(safety.deDone, isFalse);
    expect(safety.ticked, isFalse);
  });

  testWidgets('saving unchanged energy requirements keeps an existing confirmation', (t) async {
    final safety = StepSafety(de: ['Electrical'], deDone: true);
    await host(t, SafetyRow(safety, changed: () {}));
    await t.tap(find.byKey(const Key('safety_de')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('safety_ok')));
    await t.pumpAndSettle();

    expect(safety.deDone, isTrue);
  });

  testWidgets('removing then re-adding an isolation point does not reuse its old tick', (t) async {
    final safety = StepSafety(loto: ['Q1', 'Q2'], lotoDone: ['Q1', 'Q2']);
    SafetyStore.i.addPoint('machine', 'Q1');
    await host(t, SafetyRow(safety, asset: 'machine', changed: () {}));
    await t.tap(find.byKey(const Key('safety_loto')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('loto_Q1')));
    await t.pump();
    await t.tap(find.byKey(const Key('safety_ok')));
    await t.pumpAndSettle();
    expect(safety.lotoDone, ['Q2']);

    await t.tap(find.byKey(const Key('safety_loto')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('loto_Q1')));
    await t.pump();
    await t.tap(find.byKey(const Key('safety_ok')));
    await t.pumpAndSettle();
    expect(safety.loto, containsAll(['Q1', 'Q2']));
    expect(safety.ticked, isFalse);
  });
}
