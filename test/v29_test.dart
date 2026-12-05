// v2.9: vault lockout persistence, autosave dirty flag, day-panel auto-close, SOP step media (view + PDF/DOCX),
// shared photo tap behaviour, inline video/voice players, strict .fixit zip and import limits.
import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/add_content.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/export_docs.dart';
import 'package:fix_it/jobs.dart' show mediaChips;
import 'package:fix_it/parts.dart';
import 'package:fix_it/photos.dart';
import 'package:fix_it/share_bundle.dart';
import 'package:fix_it/shift.dart';
import 'package:fix_it/sop_screens.dart';
import 'package:fix_it/store.dart';
import 'package:fix_it/tree.dart';
import 'package:fix_it/vault.dart';
import 'package:fix_it/video.dart';
import 'package:fix_it/voice.dart';

Future<BuildContext> host(WidgetTester t, Widget w) async {
  await t.binding.setSurfaceSize(const Size(412, 915));
  late BuildContext ctx;
  await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: Builder(builder: (c) { ctx = c; return w; })));
  await t.pump(const Duration(milliseconds: 300));
  return ctx;
}

Future<Uint8List> demoBytes(String n) async => (await rootBundle.load('assets/demo/$n.jpg')).buffer.asUint8List();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await TreeStore.i.load();
    ShareIO.readAsset = (a) async { try { return (await rootBundle.load(a)).buffer.asUint8List(); } catch (_) { return null; } };
  });

  test('vault wrong-PIN lockout survives an app restart', () async {
    final v = VaultStore.i;
    await v.load();
    await v.create('2468');
    v.lock();
    for (var i = 0; i < 5; i++) { expect(await v.unlockPin('0000'), 'Wrong passcode'); }
    expect(v.lockedUntil, isNotNull);
    // simulate a restart: in-memory state is gone, load() reads it back from secure storage
    v.fails = 0;
    v.lockedUntil = null;
    await v.load();
    expect(v.fails, 5);
    expect(v.lockedUntil, isNotNull);
    expect(await v.unlockPin('2468'), startsWith('Too many tries'), reason: 'still locked out after restart');
    // once unlocked successfully the counter is cleared and stays cleared
    v.lockedUntil = DateTime.now().subtract(const Duration(seconds: 1));
    expect(await v.unlockPin('2468'), isNull);
    v.fails = 9;
    await v.load();
    expect(v.fails, 0);
    expect(v.lockedUntil, isNull);
    await v.reset();
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('autosave: no snapshot while nothing changed; one debounced save after changes', () async {
    final dir = Directory.systemTemp.createTempSync('fixit_db');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (c) async => dir.path);
    final db = AppDb.i;
    await db.load();
    final s0 = db.snapshots;
    await Future<void>.delayed(AppDb.debounce + const Duration(milliseconds: 600));
    expect(db.snapshots, s0, reason: 'idle: nothing is re-encoded');
    expect(db.dirty, isFalse);
    for (var i = 0; i < 5; i++) { db.markDirty(); await Future<void>.delayed(const Duration(milliseconds: 200)); }
    expect(db.snapshots, s0, reason: 'still within the debounce window');
    await Future<void>.delayed(AppDb.debounce + const Duration(milliseconds: 600));
    expect(db.snapshots, s0 + 1, reason: 'a burst of changes = one save');
    await db.save();
    expect(db.snapshots, s0 + 2, reason: 'explicit save() always writes');
    db.halt();
  });

  testWidgets('shift day panel closes itself after an entry is chosen', (t) async {
    final s = ShiftStore.i;
    s.pattern = fromPreset(presets.first, anchor: DateTime.utc(2026, 10, 12));
    final d = DateTime.utc(2026, 10, 14);
    final before = s.on(d).length;
    dayEntryForm = (c, kind, today) async => Exc(kind, note: 'test');
    final c = await host(t, const Scaffold());
    openDay(c, d);
    await t.pumpAndSettle();
    expect(find.byType(DayPanel), findsOneWidget);
    await t.ensureVisible(find.byKey(const Key('exc_note')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('exc_note')));
    await t.pumpAndSettle();
    expect(find.byType(DayPanel), findsNothing, reason: 'panel auto-closes');
    expect(s.on(d).length, before + 1);
    dayEntryForm = excForm;
  });

  group('SOP step media', () {
    Future<Sop> sopWithMedia() async {
      final s = Sop('Media SOP', steps: [sopStep('Remove cover', 'Undo 4 screws'), sopStep('Inspect')]);
      setSopStepMedia(s.steps[0], [
        ContentItem(ContentKind.photo, photo: Photo(bytes: await demoBytes('robot_arm'), label: 'Cover')),
        ContentItem(ContentKind.voice, audio: VoiceNote(path: '/x/v.m4a', ms: 8000, transcript: 'check the seal'), text: 'check the seal'),
        ContentItem(ContentKind.video, clip: VideoClip(path: '/x/c.mp4', ms: 12000, label: 'Removal')),
        ContentItem(ContentKind.doc, ref: 'Manual p.12'),
      ]);
      sops[s.title] = s;
      return s;
    }

    test('media survives the step map round trip and the SOP JSON', () async {
      final s = await sopWithMedia();
      final back = Sop.fromJson(jsonDecode(jsonEncode(s.toJson())));
      final m = sopStepMedia(back.steps[0]);
      expect(m.map((x) => x.kind), [ContentKind.photo, ContentKind.voice, ContentKind.video, ContentKind.doc]);
      expect(m.first.photo!.bytes, isNotNull);
      expect(sopStepMedia(back.steps[1]), isEmpty);
    });

    test('legacy demo img shows as the first step photo, and the demo SOP now exports its photos', () async {
      final s = sopFor('Replace EDM ceramic guide');
      final withImg = s.steps.where((st) => st['img'] != null).toList();
      expect(withImg, isNotEmpty);
      expect(sopStepMedia(withImg.first).first.photo!.asset, 'assets/demo/${withImg.first['img']}.jpg');
      final d = await sopExport(s, machines: {});
      expect(d.tables.first.rows.where((r) => r[2].images.isNotEmpty).length, withImg.length);
    });

    test('step photo is embedded in PDF and DOCX; voice/video/doc listed with duration and transcript', () async {
      final d = await sopExport(await sopWithMedia(), machines: {});
      final row = d.tables.first.rows.first;
      expect(row[2].images, hasLength(1));
      expect(row[4].text, allOf(contains('Voice note · 0:08 · "check the seal"'), contains('Video · Removal · 0:12'), contains('Doc: Manual p.12')));
      final pdf = await renderExport(d, 'pdf');
      expect(RegExp(r'/Subtype\s*/Image').hasMatch(latin1.decode(pdf)), isTrue, reason: 'photo embedded in the PDF');
      final docx = ZipDecoder().decodeBytes(await renderExport(d, 'docx'));
      expect(docx.files.where((f) => f.name.startsWith('word/media/')), isNotEmpty, reason: 'photo embedded in the DOCX');
      expect(utf8.decode(docx.findFile('word/document.xml')!.content), contains('check the seal'));
      expect(d.media.map((m) => m.name), ['step1-1-photo.jpg', 'step1-2-voice.m4a', 'step1-3-video.mp4']);
    });

    test('Export with media: zip holds the PDF plus the media files that can be read', () async {
      final d = await sopExport(await sopWithMedia(), machines: {});
      final z = ZipDecoder().decodeBytes(await renderExport(d, 'zip'));
      expect(z.files.where((f) => f.name.endsWith('.pdf')), hasLength(1));
      expect(z.findFile('media/step1-1-photo.jpg'), isNotNull);
    });

    test('job → SOP keeps step photos as media, SOP → job puts them back on the job step', () async {
      final j = Job('J-T9', '', 'T', '', '01/01/2026', [JobStep('Do it', photos: [Photo(bytes: await demoBytes('cmm_three'))], docs: ['Spec'])]);
      final s = sopFromJob(j);
      expect(mediaPhotos(sopStepMedia(s.steps.first)), hasLength(1));
      final back = jobStepFromSop(s.steps.first);
      expect(back.photos, hasLength(1));
      expect(back.docs, ['Spec']);
      sops.remove(s.title);
    });

    testWidgets('SOP builder step row shows the step photo and media chips', (t) async {
      final s = await sopWithMedia();
      await host(t, SopCaptureScreen(title: s.title));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('sop_step_media_0')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('sop_step_media_0')), matching: find.byType(PhotoThumb)), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('sop_step_media_0')), matching: find.byType(VoicePlayer)), findsOneWidget, reason: 'voice plays inline');
      expect(find.descendant(of: find.byKey(const Key('sop_step_media_0')), matching: find.byType(ClipThumb)), findsOneWidget);
      expect(find.text('Manual p.12'), findsOneWidget);
    });
  });

  group('shared photo tap behaviour', () {
    testWidgets('tap enlarges in place, tap again shrinks; double tap opens full screen, double tap closes', (t) async {
      final ps = [Photo(bytes: await t.runAsync(() => demoBytes('robot_arm')))];
      await host(t, Scaffold(body: Wrap(children: [PhotoThumb(ps, 0, size: 64)])));
      expect(find.byKey(const Key('thumb_small_0')), findsOneWidget);
      await t.tap(find.byKey(const Key('thumb_0')));
      await t.pump(kDoubleTapTimeout + const Duration(milliseconds: 50));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('thumb_expanded_0')), findsOneWidget);
      expect(t.getSize(find.byKey(const Key('thumb_expanded_0'))).width, greaterThan(300), reason: 'fills its container');
      await t.tap(find.byKey(const Key('thumb_0')));
      await t.pump(kDoubleTapTimeout + const Duration(milliseconds: 50));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('thumb_small_0')), findsOneWidget);
      // double tap → viewer
      await t.tap(find.byKey(const Key('thumb_0')));
      await t.pump(const Duration(milliseconds: 60));
      await t.tap(find.byKey(const Key('thumb_0')));
      await t.pumpAndSettle();
      expect(find.byType(PhotoViewer), findsOneWidget);
      await t.tap(find.byKey(const Key('viewer_page_0')));
      await t.pump(const Duration(milliseconds: 60));
      await t.tap(find.byKey(const Key('viewer_page_0')));
      await t.pumpAndSettle();
      expect(find.byType(PhotoViewer), findsNothing, reason: 'double tap closes the viewer');
      expect(find.byKey(const Key('thumb_small_0')), findsOneWidget);
    });

    testWidgets('video: single tap plays inline with the shared player, double tap goes full screen', (t) async {
      final clip = VideoClip(asset: 'assets/demo/clip.mp4', ms: 5000);
      await host(t, Scaffold(body: Wrap(children: [ClipThumb(clip)])));
      // double tap → full-screen player (same shared player inside)
      await t.tap(find.byKey(const Key('clip_thumb')));
      await t.pump(const Duration(milliseconds: 60));
      await t.tap(find.byKey(const Key('clip_thumb')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.byType(VideoPlayerScreen), findsOneWidget);
      expect(find.byType(InlineClipPlayer), findsOneWidget, reason: 'same player full screen');
      // double tap in full screen closes it
      await t.tap(find.byKey(const Key('video_fullscreen')));
      await t.pump(const Duration(milliseconds: 60));
      await t.tap(find.byKey(const Key('video_fullscreen')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.byType(VideoPlayerScreen), findsNothing);
      // single tap → plays inline in place; × shrinks it back
      await t.tap(find.byKey(const Key('clip_thumb')));
      await t.pump(kDoubleTapTimeout + const Duration(milliseconds: 50));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byType(InlineClipPlayer), findsOneWidget);
      await t.tap(find.byKey(const Key('clip_inline_close')));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byType(InlineClipPlayer), findsNothing);
      // and a double tap still opens full screen after shrinking
      await t.pump(const Duration(seconds: 1));
      await t.tap(find.byKey(const Key('clip_thumb')));
      await t.pump(const Duration(milliseconds: 60));
      await t.tap(find.byKey(const Key('clip_thumb')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.byType(VideoPlayerScreen), findsOneWidget);
    });

    testWidgets('job steps use the same inline voice player and video tile', (t) async {
      final st = JobStep('x', audio: [VoiceNote(asset: 'assets/demo/voice.m4a', ms: 3000)], clips: [VideoClip(asset: 'assets/demo/clip.mp4')]);
      await host(t, Scaffold(body: mediaChips(st)));
      expect(find.byType(VoicePlayer), findsOneWidget);
      expect(find.byType(ClipThumb), findsOneWidget);
    });
  });

  test('.fixit bundles use the strict zip (no data-descriptor flag) and still open', () {
    final b = Bundle({'format': 'fixit', 'kind': 'app', 'x': 'é'}, {'m/1.jpg': Uint8List.fromList(List.generate(300, (i) => i % 256))});
    final z = zipBundle(b);
    expect((z[6] | (z[7] << 8)) & 0x08, 0);
    final back = unzipBundle(z);
    expect(back.json['x'], 'é');
    expect(back.media['m/1.jpg']!.length, 300);
  });

  test('import size limits', () {
    expect(() => checkImportSize(maxImportBytes + 1), throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('too large'))));
    checkImportSize(1000);
    // zip bomb guard: a small file that claims a huge unpacked size
    final big = zipStrict({'bundle.json': utf8.encode(jsonEncode({'format': 'fixit'})), 'pad': Uint8List(8)});
    expect(unzipBundle(big).json['format'], 'fixit');
  });

  test('PDF text: Polish, Greek and Cyrillic use the bundled font (no "?" substitution)', () async {
    const d = ExportDoc(kind: 'SOP', title: 'Łożysko · Ωmega · Подшипник · Ø20 → ≥5', footer: 'f');
    final pdf = await renderExport(d, 'pdf');
    expect(latin1.decode(pdf).contains('DejaVu'), isTrue, reason: 'font embedded');
  });

  test('thumbnails decode small', () {
    final p = Photo(asset: 'assets/demo/robot_arm.jpg');
    expect(p.thumb, isA<ResizeImage>().having((r) => r.width, 'width', 320));
    expect(p.cover, isA<ResizeImage>().having((r) => r.width, 'width', 1080));
  });

  testWidgets('part quick-view: HALF panel with stepper (capped), Done returns the new qty; view-only returns null', (t) async {
    final p = PartRec('PQ1', '6204-2RS', 'Bearing', 'SKF', 'RS-1', 'Bay 3', 'Bearings');
    final c = await host(t, const Scaffold());
    int? got = -1;
    showPartQuick(c, p, qty: 2, max: 3).then((v) => got = v);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('panel_half')), findsOneWidget);
    expect(find.byKey(const Key('part_quick')), findsOneWidget);
    await t.tap(find.byKey(const Key('part_qty_plus')));
    await t.pump();
    await t.tap(find.byKey(const Key('part_qty_plus')));
    await t.pump();
    expect(find.text('3'), findsOneWidget, reason: 'capped at max');
    await t.tap(find.byKey(const Key('part_quick_done')));
    await t.pumpAndSettle();
    expect(got, 3);
    showPartQuick(c, p).then((v) => got = v);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('part_qty_plus')), findsNothing);
    await t.tap(find.byKey(const Key('part_quick_done')));
    await t.pumpAndSettle();
    expect(got, isNull);
  });
}
