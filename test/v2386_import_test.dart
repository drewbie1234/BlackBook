// v2.38.6: a full restore of a team-sent bundle (plain zip, large, with game saves incl. an empty one): streamed, no merge screen,
// the real exception and the steps go to the app debug log, and Share log is on the failure message.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/app_log.dart';
import 'package:fix_it/bundle_io.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/docs.dart';
import 'package:fix_it/emu_store.dart';
import 'package:fix_it/main.dart' show quickInbox;
import 'package:fix_it/me.dart';
import 'package:fix_it/projects.dart';
import 'package:fix_it/share_bundle.dart';
import 'package:fix_it/share_ui.dart';
import 'package:fix_it/shift.dart';
import 'package:fix_it/store.dart';
import 'package:fix_it/teamlink_test_screen.dart' show shareDebugLog;
import 'package:fix_it/tree.dart';
import 'package:fix_it/video_io.dart' as vio;

int _rss() {
  for (final line in File('/proc/self/status').readAsLinesSync()) {
    if (line.startsWith('VmRSS:')) return int.parse(line.split(RegExp(r'\s+'))[1]) * 1024;
  }
  return 0;
}

Future<void> _bigFile(File f, int mb) async {
  final raf = await f.open(mode: FileMode.write);
  final buf = Uint8List(1 << 20);
  for (var i = 0; i < mb; i++) {
    for (var k = 0; k < buf.length; k += 997) { buf[k] = (k + i) & 255; }
    await raf.writeFrom(buf);
  }
  await raf.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Rom rom;
  setUp(() async {
    dir = Directory.systemTemp.createTempSync('bb2386');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => dir.path);
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    ShareIO.read = (p) async { try { return await vio.readBytes(p); } catch (_) { return null; } };
    ShareIO.sizeOf = (p) async { try { return await vio.sizeOf(p); } catch (_) { return 0; } };
    ShareIO.write = (b, ext) async => vio.writeBytes(b, ext);
    ShareIO.writeFile = (src, ext) async => vio.writeFromFile(src, ext);
    diskFreeHook = null;
    AppLog.file = () async => File('${dir.path}/app_debug.log');
    AppLog.lines.clear();
    inboxRef = () => quickInbox;
    await Future.wait([TreeStore.i.load(), DocStore.i.load(), ProjectStore.i.load(), ShiftStore.i.load(), loadMe()]);
    EmuStore.root = () async => Directory('${dir.path}/emu')..createSync(recursive: true);
    rom = Rom(id: 'abcd1234abcd1234', name: 'Game', core: 'mgba', system: 'gba', ext: 'gba', bytes: 100, added: DateTime.now());
    EmuStore.i.roms..clear()..add(rom);
  });
  tearDown(() {
    diskFreeHook = null;
    jobs.removeWhere((j) => j.id == 'J-2386');
    EmuStore.i.roms.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), null);
  });

  /// What Send to team makes from a populated phone: packBundleZip(ShareTarget.full()) with a video, a photo, a voice note,
  /// an empty battery save (0 bytes, which a game can leave behind) and a save state.
  Future<(File, int)> populatedFullZip(int videoMb) async {
    final vid = File('${dir.path}/v.mp4');
    await _bigFile(vid, videoMb);
    final ph = File('${dir.path}/p.jpg')..writeAsBytesSync(List.generate(5000, (i) => i % 256));
    final au = File('${dir.path}/a.m4a')..writeAsBytesSync(List.generate(5000, (i) => i % 200));
    jobs.add(Job('J-2386', 'DEMO-A101', 'Populated', '—', '', [
      JobStep('Film', photos: [Photo(path: ph.path, label: 'p')], clips: [VideoClip(path: vid.path, ms: 1000, size: videoMb << 20, label: 'v')], audio: [VoiceNote(path: au.path, ms: 1000, size: 5000)]),
    ]));
    File(await EmuStore.i.sramPath(rom)).writeAsBytesSync(const <int>[]);
    File(await EmuStore.i.statePath(rom, 1)).writeAsBytesSync(List.filled(3 << 20, 5));
    final zip = await packBundleZip(ShareTarget.full());
    return (zip, videoMb << 20);
  }

  test('a 330 MB team-sent full transfer restores: streamed, game saves survive, an empty save is skipped, memory stays bounded', () async {
    final (zip, vsize) = await populatedFullZip(330);
    expect(zip.lengthSync(), greaterThan(300 << 20));
    expect(String.fromCharCodes((await readHeader(zip, n: 2))), 'PK');
    final b = await openBundleFile(zip);
    expect(b.full, isTrue);
    expect(previewOf(b).counts['jobs'], greaterThan(0));
    // the receiving phone: no job of that title, no saves
    jobs.removeWhere((j) => j.id == 'J-2386');
    final st = File(await EmuStore.i.statePath(rom, 1));
    st.deleteSync();
    final base = _rss();
    var peak = base;
    final phases = <String>[];
    final r = await applyBundleSafely(b, replace: true, onPhase: (p, f) { phases.add(p); final n = _rss(); if (n > peak) peak = n; });
    await b.close();
    expect(jobs.any((j) => j.id == 'J-2386'), isTrue);
    final clip = jobs.firstWhere((j) => j.id == 'J-2386').steps.single.clips.single;
    expect(File(clip.path!).lengthSync(), vsize, reason: 'the video was copied from the zip to the app folder');
    expect(st.existsSync(), isTrue, reason: 'the game save state came back');
    expect(st.lengthSync(), 3 << 20);
    expect(r.counts['game saves'], 1, reason: 'the empty battery save has nothing to restore');
    expect(phases.any((p) => p.startsWith('Copying attachments')), isTrue);
    expect(peak - base, lessThan(200 << 20), reason: 'a 330 MB restore must stream (rose ${(peak - base) >> 20} MB)');
    final log = AppLog.lines.join('\n');
    expect(log, contains('[import] begin kind=full'));
    expect(log, contains('[import] done'));
  }, timeout: const Timeout(Duration(minutes: 8)));

  test('a backup made with an empty game save no longer leaves a dangling entry (and an old one with it still restores)', () async {
    File(await EmuStore.i.sramPath(rom)).writeAsBytesSync(const <int>[]);
    File(await EmuStore.i.statePath(rom, 2)).writeAsBytesSync(List.filled(1000, 9));
    final j = await EmuStore.i.backup((bytes, ext) async => bytes.isEmpty ? '' : 'media/7.$ext');
    expect((j['saves'] as List).map((s) => s['kind']), ['st2'], reason: 'the empty .sav is not listed');
    // an older file that lists it with an empty name
    final stage = await EmuRestoreStage.prepare({'roms': [rom.toJson()], 'saves': [{'rom': rom.id, 'kind': 'sav', 'file': ''}]}, (_) => null);
    expect(stage.skipped, 1);
    await stage.rollback();
  });

  test('a failed import writes the real exception (type, text, step, short stack) to the app debug log, and exportText has version, API, storage', () async {
    final (zip, _) = await populatedFullZip(2);
    final b = await openBundleFile(zip);
    ShareIO.writeFile = (src, ext) async => throw StateError('disk went away at secret-token-abcdefghijklmnopqrstuvwxyz0123456789');
    Object? err;
    try { await applyBundleSafely(b, replace: true); } catch (e) { err = e; }
    await b.close();
    expect(err, isA<StateError>());
    final log = AppLog.lines.join('\n');
    expect(log, contains('ERROR in "Copying attachments'));
    expect(log, contains('StateError'));
    expect(log, contains('disk went away'));
    expect(log, isNot(contains('abcdefghijklmnopqrstuvwxyz0123456789')), reason: 'key-like strings are removed');
    expect(File('${dir.path}/app_debug.log').readAsStringSync(), contains('StateError'), reason: 'written to disk straight away');
    final text = await AppLog.exportText();
    expect(text, contains('Black Book app debug log'));
    expect(text, contains('app $appVersion'));
    expect(text, contains('Android API'));
    expect(text, contains('free storage'));
  });

  test('not enough free space stops the import before anything is written, with a plain reason', () async {
    final (zip, _) = await populatedFullZip(2);
    final b = await openBundleFile(zip);
    diskFreeHook = (p) async => 1 << 20;
    Object? err;
    try { await applyBundleSafely(b, replace: true); } catch (e) { err = e; }
    await b.close();
    expect(err, isA<LowSpace>());
    expect(importFailureReason(err!), startsWith('Not enough free space'));
    expect(AppLog.lines.join('\n'), contains('LowSpace'));
  });

  testWidgets('Replace on a full restore goes straight to the import (no merge screen), then the summary', (tester) async {
    late Bundle b;
    await tester.runAsync(() async { final (zip, _) = await populatedFullZip(2); b = await openBundleFile(zip); jobs.removeWhere((j) => j.id == 'J-2386'); });
    await tester.binding.setSurfaceSize(const Size(412, 874));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: PreviewScreen(bundle: b)));
    await tester.pump();
    await tester.tap(find.byKey(const Key('accept_share')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    // confirm "Replace everything on this phone?"
    final confirm = find.widgetWithText(FilledButton, 'Replace');
    if (confirm.evaluate().isNotEmpty) { await tester.tap(confirm.last); }
    for (var i = 0; i < 200 && find.byType(RestoreSummaryScreen).evaluate().isEmpty; i++) { await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30))); await tester.pump(const Duration(milliseconds: 30)); }
    expect(find.byType(MergeScreen), findsNothing);
    expect(find.byType(RestoreSummaryScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Merge in on a streamed single-job bundle: Preview hands the open file on (it used to close it: "File closed" at Import now)', (tester) async {
    late Bundle b;
    await tester.runAsync(() async {
      final (_, _) = await populatedFullZip(1);
      final job = jobs.firstWhere((j) => j.id == 'J-2386');
      final zip = await packBundleZip(ShareTarget('job', 'Populated', jobs: [job]));
      b = await openBundleFile(zip);
      jobs.removeWhere((j) => j.id == 'J-2386');
    });
    await tester.binding.setSurfaceSize(const Size(412, 874));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: PreviewScreen(bundle: b)));
    await tester.pump();
    await tester.tap(find.byKey(const Key('mode_merge')).hitTestable().evaluate().isEmpty ? find.byKey(const Key('accept_share')) : find.byKey(const Key('mode_merge')));
    await tester.pump();
    if (find.byType(MergeScreen).evaluate().isEmpty) { await tester.tap(find.byKey(const Key('accept_share'))); }
    for (var i = 0; i < 20 && find.byKey(const Key('merge_import')).evaluate().isEmpty; i++) { await tester.pump(const Duration(milliseconds: 100)); }
    expect(find.byKey(const Key('merge_import')), findsOneWidget);
    await tester.tap(find.byKey(const Key('merge_import')));
    for (var i = 0; i < 200 && find.byType(RestoreSummaryScreen).evaluate().isEmpty; i++) { await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30))); await tester.pump(const Duration(milliseconds: 30)); }
    expect(find.textContaining('Import failed'), findsNothing);
    expect(find.byType(RestoreSummaryScreen), findsOneWidget);
    expect(jobs.any((j) => j.title == 'Populated'), isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  for (final size in const [Size(360, 800), Size(412, 874), Size(690, 840), Size(800, 960)]) {
    testWidgets('a failed full restore says why, offers Share log / Try again / Close, and fits ${size.width.toInt()}x${size.height.toInt()}', (tester) async {
      late Bundle b;
      await tester.runAsync(() async { final (zip, _) = await populatedFullZip(1); b = await openBundleFile(zip); });
      diskFreeHook = (p) async => 1 << 20;
      String? shared; String? sharedName;
      final prev = shareDebugLog;
      shareDebugLog = (n, t) async { sharedName = n; shared = t; };
      addTearDown(() => shareDebugLog = prev);
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(home: ImportRunScreen(bundle: b)));
      for (var i = 0; i < 100 && find.byKey(const Key('import_run_error')).evaluate().isEmpty; i++) { await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30))); await tester.pump(const Duration(milliseconds: 30)); }
      expect(find.byKey(const Key('import_run_error')), findsOneWidget);
      expect(find.textContaining('Import failed. Your previous records were kept.'), findsOneWidget);
      expect(find.textContaining('Not enough free space'), findsOneWidget);
      expect(find.byKey(const Key('import_try_again')), findsOneWidget);
      expect(find.byKey(const Key('import_close')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('import_share_log')));
      for (var i = 0; i < 60 && shared == null; i++) { await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30))); await tester.pump(const Duration(milliseconds: 30)); }
      expect(sharedName, matches(RegExp(r'^blackbook-applog-\d{8}-\d{4}\.txt$')));
      expect(shared, contains('LowSpace'));
      await tester.runAsync(() => b.close());
      await tester.pumpWidget(const SizedBox());
    });
  }
}
