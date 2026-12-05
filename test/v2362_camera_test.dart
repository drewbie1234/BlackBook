// v2.36.2: dual always-visible photo + video shutters; video badges on the strip; Move to a new job keeps clips.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/app_camera.dart';
import 'package:fix_it/data.dart';

Future<void> settle(WidgetTester t) async { for (var i = 0; i < 6; i++) { await t.pump(const Duration(milliseconds: 200)); } }

void main() {
  setUp(() { SharedPreferences.setMockInitialValues({}); cameraDemoShots = [demo(demoPhotoNames[0]), demo(demoPhotoNames[1])]; });
  tearDown(() => cameraDemoShots = null);

  testWidgets('photo and video shutters are both always visible; no Photo|Video toggle', (t) async {
    await t.binding.setSurfaceSize(const Size(384, 832));
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => TextButton(onPressed: () => openAppCamera(c), child: const Text('open')))));
    await t.tap(find.text('open')); await settle(t);
    expect(find.byKey(const Key('shutter')), findsOneWidget);
    expect(find.byKey(const Key('cam_video')), findsOneWidget);
    expect(find.text('Photo'), findsNothing);
    expect(find.text('Video'), findsNothing);
    expect(find.textContaining('mode'), findsNothing);
  });

  testWidgets('video shutter adds a badged clip to the strip; Move to a new job keeps photos and clips', (t) async {
    await t.binding.setSurfaceSize(const Size(384, 832));
    final n = jobs.length;
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => TextButton(onPressed: () => openAppCamera(c), child: const Text('open')))));
    await t.tap(find.text('open')); await settle(t);
    await t.tap(find.byKey(const Key('shutter'))); await settle(t);
    await t.tap(find.byKey(const Key('cam_video'))); await settle(t); // demo: instant clip
    expect(find.byKey(const Key('cam_thumb_0')), findsOneWidget);
    expect(find.byKey(const Key('cam_thumb_1')), findsOneWidget);
    expect(find.byKey(const Key('cam_vid_badge_1')), findsOneWidget);
    await t.tap(find.byKey(const Key('cam_move_job'))); await settle(t);
    expect(jobs.length, n + 1);
    final j = jobs.first;
    expect(j.status, 'new');
    expect(j.steps.single.photos.length, 1);
    expect(j.steps.single.clips.length, 1);
    await t.tap(find.byKey(const Key('cam_stay'))); await settle(t);
    expect(find.byKey(const Key('app_camera')), findsOneWidget);
  });

  testWidgets('single mode: photo shutter returns one photo', (t) async {
    Photo? p;
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => TextButton(onPressed: () async => p = await takeOnePhoto(c), child: const Text('open')))));
    await t.tap(find.text('open')); await settle(t);
    await t.tap(find.byKey(const Key('shutter'))); await settle(t);
    expect(p, isNotNull);
  });
}
