// v2.36.1: in-app camera — strip, quick name/note, collection name, Move to a new job.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/app_camera.dart';
import 'package:fix_it/data.dart';

Future<void> settle(WidgetTester t) async { for (var i = 0; i < 6; i++) { await t.pump(const Duration(milliseconds: 200)); } }

void main() {
  setUp(() { SharedPreferences.setMockInitialValues({}); cameraDemoShots = [demo(demoPhotoNames[0]), demo(demoPhotoNames[1])]; });
  tearDown(() => cameraDemoShots = null);

  testWidgets('shutter grows the strip; tap a thumb to name it; name the set; Done returns all', (t) async {
    await t.binding.setSurfaceSize(const Size(384, 832));
    CamResult? r;
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => TextButton(onPressed: () async => r = await openAppCamera(c), child: const Text('open')))));
    await t.tap(find.text('open')); await settle(t);
    for (final k in ['shutter', 'cam_flash', 'cam_gallery', 'cam_collection', 'cam_preview']) { expect(find.byKey(Key(k)), findsOneWidget, reason: k); }
    await t.tap(find.byKey(const Key('shutter'))); await settle(t);
    await t.tap(find.byKey(const Key('shutter'))); await settle(t);
    expect(find.byKey(const Key('cam_thumb_0')), findsOneWidget);
    expect(find.byKey(const Key('cam_thumb_1')), findsOneWidget);
    await t.tap(find.byKey(const Key('cam_thumb_0'))); await settle(t);
    await t.enterText(find.byKey(const Key('cam_shot_name')), 'Worn bearing');
    await t.enterText(find.byKey(const Key('cam_shot_note')), 'Replace at next stop');
    await t.tap(find.byKey(const Key('cam_shot_save'))); await settle(t);
    await t.tap(find.byKey(const Key('cam_collection'))); await settle(t);
    await t.enterText(find.byKey(const Key('cam_collection_field')), 'Line 3 gearbox');
    await t.tap(find.byKey(const Key('cam_collection_save'))); await settle(t);
    expect(find.text('Line 3 gearbox'), findsOneWidget);
    await t.tap(find.byKey(const Key('cam_done'))); await settle(t);
    expect(r!.shots.length, 2);
    expect(r!.collection, 'Line 3 gearbox');
    expect(r!.shots.first.labelledPhoto.label, 'Worn bearing');
    expect(r!.shots.first.note, 'Replace at next stop');
  });

  testWidgets('Move to a new job: one Not started job with every photo and the notes; Stay clears the strip', (t) async {
    await t.binding.setSurfaceSize(const Size(384, 832));
    final n = jobs.length;
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => TextButton(onPressed: () => openAppCamera(c), child: const Text('open')))));
    await t.tap(find.text('open')); await settle(t);
    expect(find.byKey(const Key('cam_move_job')), findsNothing, reason: 'only once there are photos');
    for (var i = 0; i < 3; i++) { await t.tap(find.byKey(const Key('shutter'))); await settle(t); }
    await t.tap(find.byKey(const Key('cam_thumb_2'))); await settle(t);
    await t.enterText(find.byKey(const Key('cam_shot_note')), 'Oil on floor');
    await t.tap(find.byKey(const Key('cam_shot_save'))); await settle(t);
    await t.tap(find.byKey(const Key('cam_move_job'))); await settle(t);
    expect(jobs.length, n + 1);
    final j = jobs.first;
    expect(j.status, 'new');
    expect(j.steps.single.photos.length, 3);
    expect(j.steps.single.text, contains('Oil on floor'));
    await t.tap(find.byKey(const Key('cam_stay'))); await settle(t);
    expect(find.byKey(const Key('cam_thumb_0')), findsNothing, reason: 'strip cleared');
    expect(find.byKey(const Key('app_camera')), findsOneWidget, reason: 'still on the camera');
  });

  testWidgets('single mode returns at the first shot', (t) async {
    Photo? p;
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => TextButton(onPressed: () async => p = await takeOnePhoto(c), child: const Text('open')))));
    await t.tap(find.text('open')); await settle(t);
    expect(find.byKey(const Key('cam_move_job')), findsNothing);
    await t.tap(find.byKey(const Key('shutter'))); await settle(t);
    expect(p, isNotNull);
    expect(find.byKey(const Key('app_camera')), findsNothing);
  });
}
