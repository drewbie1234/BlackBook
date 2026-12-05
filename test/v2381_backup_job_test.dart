// v2.38.1: a backup that keeps running and ends in a result that stays on screen, with no temp files left behind.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/backup_job.dart';
import 'package:fix_it/backups.dart';
import 'package:fix_it/bundle_io.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/share_bundle.dart';

Future<void> pumpN(WidgetTester t, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 120));
  }
}

/// Widget tests: real file IO only finishes between pumps, so alternate.
Future<void> ioSettle(WidgetTester t, [int rounds = 25]) async {
  for (var i = 0; i < rounds; i++) {
    await t.pump(const Duration(milliseconds: 20));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  late Future<int> Function(String) oldFree;

  Directory pack() => Directory('${tmp.path}/bb_pack')..createSync(recursive: true);
  List<String> left() => [
        for (final f in Directory('${tmp.path}/bb_pack').existsSync() ? Directory('${tmp.path}/bb_pack').listSync(recursive: true) : <FileSystemEntity>[])
          if (f is File) f.path
      ];

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmp = await Directory.systemTemp.createTemp('bb2381');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (c) async => tmp.path);
    oldFree = diskFreeHook ?? ((_) async => -1);
    diskFreeHook = (_) async => 1 << 40;
    tempBusy = 0;
    final j = BackupJob.i;
    j.running = false;
    j.last = null;
    j.interrupted = false;
  });

  tearDown(() async {
    diskFreeHook = oldFree;
    tempBusy = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), null);
    try { await tmp.delete(recursive: true); } catch (_) {}
    jobs.removeWhere((j) => j.id.startsWith('J-2381'));
  });

  Job smallJob(String id) {
    final vid = File('${tmp.path}/$id.mp4')..writeAsBytesSync(List.filled(3 << 20, 5));
    final j = Job(id, 'DEMO-A101', 'Small', '—', '', [JobStep('Film', clips: [VideoClip(path: vid.path, ms: 1000, size: 3 << 20)])]);
    jobs.add(j);
    return j;
  }

  test('low-space precheck covers the temporary zip plus the finished file', () {
    for (final media in [0, 50 << 20, 600 << 20, 3 << 30]) {
      final plan = Bundle({'format': 'fixit', 'kind': 'full', 'title': 'Full', 'manifest': {'counts': {}}}, {});
      plan.packedMediaBytes = media;
      final need = PackEstimate(plan, videos: true).diskNeed;
      expect(need, greaterThanOrEqualTo(2 * media), reason: 'zip + sealed copy at the same time');
      expect(need, lessThan(2 * media + (64 << 20)), reason: 'not more than two copies and a small margin');
    }
  });

  test('packing stops with a clear message when space is short, and leaves nothing behind', () async {
    final job = smallJob('J-2381A');
    diskFreeHook = (_) async => 1 << 20; // 1 MB free
    Object? err;
    try {
      await packAndSeal(ShareTarget('job', 'Small', jobs: [job]), opts: ShareOpts(videos: true), pin: '123456');
    } catch (e) { err = e; }
    expect(err, isA<LowSpace>());
    final msg = backupError(err!);
    expect(msg, contains('Not enough free space'));
    expect(msg, contains('1 MB'));
    expect(left(), isEmpty);
  });

  test('cancel mid-pack removes the zip and the partial file', () async {
    final job = smallJob('J-2381B');
    var seenZip = false;
    Object? err;
    try {
      await packAndSeal(ShareTarget('job', 'Small', jobs: [job]), opts: ShareOpts(videos: true), pin: '123456', progress: (m, f) {
        if (left().any((p) => p.endsWith('.zip'))) seenZip = true;
        if (seenZip) throw const BackupCancelled();
      });
    } catch (e) { err = e; }
    expect(err, isA<BackupCancelled>());
    expect(seenZip, isTrue, reason: 'the pack really had started writing');
    expect(left(), isEmpty);
    expect(backupError(err!), contains('Nothing was saved'));
  });

  test('a successful pack leaves only the sealed file, and verify keeps no open_ zip', () async {
    final job = smallJob('J-2381C');
    final packed = await packAndSeal(ShareTarget('job', 'Small', jobs: [job]), opts: ShareOpts(videos: true), pin: '123456');
    expect(left(), [packed.file.path]);
    final counts = await verifyBackupFile(packed.preview, packed.file, '123456');
    expect(counts, isNotNull);
    expect(left(), [packed.file.path]);
    await packed.file.delete();
    expect(left(), isEmpty);
  });

  test('verify reports a wrong PIN as not-passed but surfaces no-space and cancel', () async {
    final job = smallJob('J-2381D');
    final packed = await packAndSeal(ShareTarget('job', 'Small', jobs: [job]), opts: ShareOpts(videos: true), pin: '123456');
    expect(await verifyBackupFile(packed.preview, packed.file, '000000'), isNull);
    expect(left(), [packed.file.path]);
    diskFreeHook = (_) async => 1 << 10;
    await expectLater(verifyBackupFile(packed.preview, packed.file, '123456'), throwsA(isA<LowSpace>()));
    diskFreeHook = (_) async => 1 << 40;
    await expectLater(verifyBackupFile(packed.preview, packed.file, '123456', progress: (m, f) { throw const BackupCancelled(); }), throwsA(isA<BackupCancelled>()));
    expect(left(), [packed.file.path], reason: 'the decrypted zip is removed after a cancelled verify');
  });

  test('sweep removes old leftovers only, never while a backup runs, and leaves real data alone', () async {
    final dir = pack();
    final old = DateTime.now().subtract(const Duration(hours: 2));
    File f(String path, int n, {bool aged = false}) {
      final x = File(path)..writeAsBytesSync(List.filled(n, 1));
      if (aged) x.setLastModifiedSync(old);
      return x;
    }
    final a = f('${dir.path}/z_1.zip', 1000, aged: true);
    final b = f('${dir.path}/s_2.blackbook', 2000, aged: true);
    final fresh = f('${dir.path}/z_3.zip', 4000);
    final d1 = f('${tmp.path}/drop_9.bin', 500, aged: true);
    final r1 = f('${tmp.path}/recv_8.blackbook', 700, aged: true);
    final other = f('${tmp.path}/thumbs.cache', 300, aged: true);
    final keptDir = Directory('${tmp.path}/backups')..createSync();
    final kept = f('${keptDir.path}/b1.fixit', 900, aged: true);

    expect(await backupTempBytes(), 1000 + 2000 + 4000 + 500 + 700);
    tempBusy = 1;
    expect(await sweepBackupTemp(), 0);
    expect(a.existsSync(), isTrue);
    tempBusy = 0;
    expect(await sweepBackupTemp(olderThan: const Duration(minutes: 5)), 1000 + 2000 + 500 + 700);
    expect([a, b, d1, r1].any((x) => x.existsSync()), isFalse);
    expect(fresh.existsSync(), isTrue);
    expect(other.existsSync(), isTrue);
    expect(kept.existsSync(), isTrue);
    expect(await sweepBackupTemp(), 4000);
    expect(fresh.existsSync(), isFalse);
    expect(kept.existsSync(), isTrue, reason: 'kept backups live outside the cache and are never swept');
    expect(await backupTempBytes(), 0);
  });

  test('the last result is saved, shown after a restart, and a cut-off backup is reported', () async {
    final j = BackupJob.i;
    await j.record(BackupResult(ok: true, at: DateTime(2026, 11, 28, 9, 30), size: 123456, name: 'Black Book backup.blackbook', where: 'Downloads/Black Book/x', summary: '3 jobs'));
    j.last = null;
    await j.load();
    expect(j.last!.ok, isTrue);
    expect(j.last!.size, 123456);
    expect(j.last!.where, 'Downloads/Black Book/x');

    await j.begin(); // process "dies" here: the marker stays in preferences
    expect(tempBusy, 1);
    j.running = false; // simulate the new process (no end() was ever called)
    tempBusy = 0;
    j.last = null;
    await j.load();
    expect(j.interrupted, isTrue);
    expect(j.last!.ok, isFalse);
    expect(j.last!.error, contains('interrupted'));
    final p = await SharedPreferences.getInstance();
    expect(p.getString('bb_backup_running'), isNull);
    j.interrupted = false;
    await j.load();
    expect(j.interrupted, isFalse, reason: 'reported once');
    expect(j.last!.error, contains('interrupted'));
  });

  test('begin / report / cancel / end drive the job and release the temp lock', () async {
    final j = BackupJob.i;
    await j.begin();
    expect(j.running, isTrue);
    expect(tempBusy, 1);
    j.report('Packing…', 0.4);
    expect(j.stage, 'Packing…');
    expect(j.frac, 0.4);
    j.cancel();
    expect(() => j.report('more'), throwsA(isA<BackupCancelled>()));
    await j.end();
    expect(j.running, isFalse);
    expect(tempBusy, 0);
    await j.end(); // calling twice never drives the lock below zero
    expect(tempBusy, 0);
  });

  Widget nested(GlobalKey<NavigatorState> rootKey, GlobalKey<NavigatorState> innerKey, void Function(BuildContext) onTap) => MaterialApp(
        navigatorKey: rootKey,
        theme: ThemeData.dark(),
        home: Scaffold(
            body: Builder(
                builder: (c) => Center(
                    child: ElevatedButton(
                        key: const Key('open_me'),
                        onPressed: () => rootKey.currentState!.push(MaterialPageRoute(
                            builder: (_) => Scaffold(
                                body: Navigator(
                                    key: innerKey,
                                    onGenerateRoute: (_) => MaterialPageRoute(
                                        builder: (ic) => Scaffold(
                                            appBar: AppBar(title: const Text('Backups screen')),
                                            body: Center(child: ElevatedButton(key: const Key('go_backup'), onPressed: () => onTap(ic), child: const Text('go')))))))))
                        ,
                        child: const Text('me'))))),
      );

  testWidgets('REGRESSION: the progress sheet closing does not take the Backups screen with it', (t) async {
    final root = GlobalKey<NavigatorState>(), inner = GlobalKey<NavigatorState>();
    await t.pumpWidget(nested(root, inner, (ic) => showBackupProgress(ic)));
    await t.runAsync(BackupJob.i.begin);
    await t.tap(find.byKey(const Key('open_me')));
    await pumpN(t);
    expect(find.text('Backups screen'), findsOneWidget);
    await t.tap(find.byKey(const Key('go_backup')));
    await pumpN(t);
    expect(find.byKey(const Key('backup_progress')), findsOneWidget);
    expect(find.byKey(const Key('sheet_close')), findsNothing, reason: 'no X while a backup runs');
    // tapping outside, dragging down and Android back cannot dismiss it
    await t.tapAt(const Offset(10, 10));
    await pumpN(t);
    expect(find.byKey(const Key('backup_progress')), findsOneWidget);
    await t.drag(find.byKey(const Key('backup_progress')), const Offset(0, 500));
    await pumpN(t);
    expect(find.byKey(const Key('backup_progress')), findsOneWidget);
    await t.binding.handlePopRoute();
    await pumpN(t);
    expect(find.byKey(const Key('backup_progress')), findsOneWidget);
    BackupJob.i.report('Encrypting the backup…', 0.5);
    await pumpN(t);
    expect(find.text('Encrypting the backup…'), findsOneWidget);
    // the job ends: only the sheet goes
    await t.runAsync(BackupJob.i.end);
    await pumpN(t);
    expect(find.byKey(const Key('backup_progress')), findsNothing);
    expect(find.text('Backups screen'), findsOneWidget, reason: 'the screen under the sheet is still there');
    expect(find.byKey(const Key('go_backup')), findsOneWidget);
  });

  testWidgets('a success card and an error card stay until OK is tapped', (t) async {
    final root = GlobalKey<NavigatorState>(), inner = GlobalKey<NavigatorState>();
    BackupResult? show;
    await t.binding.setSurfaceSize(const Size(360, 800));
    await t.pumpWidget(nested(root, inner, (ic) => showBackupResult(ic, show!)));
    await t.tap(find.byKey(const Key('open_me')));
    await pumpN(t);
    for (final ok in [true, false]) {
      show = ok
          ? BackupResult(ok: true, at: DateTime.now(), size: 5 << 20, name: 'Black Book backup 28-11-2026.blackbook', where: 'Downloads/Black Book/Black Book backup 28-11-2026.blackbook', summary: '12 jobs')
          : BackupResult(ok: false, at: DateTime.now(), error: 'Not enough free space to create the backup. It needs about 2.0 GB free.');
      await t.tap(find.byKey(const Key('go_backup')));
      await pumpN(t);
      expect(find.byKey(Key(ok ? 'backup_result_ok_card' : 'backup_result_error_card')), findsOneWidget);
      if (ok) {
        expect(find.byKey(const Key('backup_result_name')), findsOneWidget);
        expect(find.textContaining('Downloads/Black Book'), findsWidgets);
      } else {
        expect(find.textContaining('Not enough free space'), findsOneWidget);
      }
      await t.pump(const Duration(seconds: 30));
      expect(t.getRect(find.byKey(const Key('backup_result_dismiss'))).bottom, lessThanOrEqualTo(800), reason: 'OK is on screen on the Fold cover');
      await t.tapAt(const Offset(10, 10));
      await t.pump(const Duration(seconds: 5));
      expect(find.byKey(Key(ok ? 'backup_result_ok_card' : 'backup_result_error_card')), findsOneWidget, reason: 'still there after 35 s and a tap outside');
      await t.tap(find.byKey(const Key('backup_result_dismiss')));
      await pumpN(t);
      expect(find.byKey(Key(ok ? 'backup_result_ok_card' : 'backup_result_error_card')), findsNothing);
      expect(find.text('Backups screen'), findsOneWidget);
    }
  });

  testWidgets('Backups shows the Last backup line, a running state, and temp files with Clear — on Fold cover and inner', (t) async {
    final dir = pack();
    File('${dir.path}/z_1.zip').writeAsBytesSync(List.filled(3 << 20, 1));
    const long = 'The backup didn\'t pass the check (it did not reopen with the same contents), so it wasn\'t saved. Try again, and keep the progress screen open until it says it is done.';
    for (final size in const [Size(360, 800), Size(412, 874), Size(690, 840), Size(800, 960)]) {
      final over = <String>[];
      final old = FlutterError.onError;
      FlutterError.onError = (d) { if (d.exceptionAsString().contains('overflowed')) { over.add(d.exceptionAsString().split('\n').first); } else { old?.call(d); } };
      await t.binding.setSurfaceSize(size);
      final j = BackupJob.i;
      for (final state in ['none', 'ok', 'err', 'run']) {
        await t.runAsync(() async {
          if (j.running) await j.end();
          if (state == 'run') await j.begin();
        });
        if (state == 'none') j.last = null;
        j.report('Packing machines, jobs, parts, photos, videos, voice notes and documents…');
        if (state == 'ok') {
          await t.runAsync(() => j.record(BackupResult(ok: true, at: DateTime(2026, 11, 28, 9, 30), size: 612 << 20, name: 'Black Book backup 28-11-2026 09-30.blackbook', where: 'Downloads/Black Book/Black Book backup 28-11-2026 09-30.blackbook')));
        } else if (state == 'err') {
          await t.runAsync(() => j.record(BackupResult(ok: false, at: DateTime(2026, 11, 28, 9, 30), error: long)));
        }
        await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: Scaffold(body: SingleChildScrollView(child: BackupStatusCard(key: UniqueKey())))));
        await ioSettle(t);
        expect(find.byKey(const Key('backup_status')), findsOneWidget);
        if (state == 'none') expect(find.textContaining('none yet'), findsOneWidget);
        if (state == 'ok') expect(find.textContaining('· OK'), findsOneWidget);
        if (state == 'err') expect(find.textContaining('failed'), findsOneWidget);
        if (state == 'run') {
          expect(find.byKey(const Key('backup_show_progress')), findsOneWidget);
          expect(find.byKey(const Key('clear_backup_temp')), findsNothing, reason: 'never offered while a backup is running');
        } else {
          expect(find.byKey(const Key('clear_backup_temp')), findsOneWidget, reason: 'state $state at ${size.width}');
        }
      }
      await t.runAsync(() async { if (j.running) await j.end(); });
      FlutterError.onError = old;
      expect(over, isEmpty, reason: 'overflow at ${size.width.toInt()}×${size.height.toInt()}: ${over.join('; ')}');
    }
    // Clear removes the leftovers
    await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: Scaffold(body: SingleChildScrollView(child: BackupStatusCard(key: UniqueKey())))));
    await ioSettle(t);
    await t.tap(find.byKey(const Key('clear_backup_temp')));
    await ioSettle(t);
    expect(left(), isEmpty);
    expect(find.byKey(const Key('clear_backup_temp')), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.binding.setSurfaceSize(null);
  });

  Future<void> until(WidgetTester t, Finder f, {int rounds = 1500}) async {
    for (var i = 0; i < rounds && f.evaluate().isEmpty; i++) {
      await t.pump(const Duration(milliseconds: 30));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    }
    if (f.evaluate().isEmpty) { // say what was on screen instead of just timing out
      final texts = find.byType(Text).evaluate().map((e) => (e.widget as Text).data).whereType<String>().take(25).toList();
      fail('never saw ${f.describeMatch(Plurality.one)}; on screen: $texts; job: ${BackupJob.i.stage} running=${BackupJob.i.running} last=${BackupJob.i.last?.error}');
    }
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
  }

  testWidgets('END TO END in the nested Me navigator: progress, destination, success card that stays, no temp left', (t) async {
    final root = GlobalKey<NavigatorState>(), inner = GlobalKey<NavigatorState>();
    await t.binding.setSurfaceSize(const Size(412, 874));
    await t.pumpWidget(nested(root, inner, (ic) => createBackupFlow(ic)));
    await t.tap(find.byKey(const Key('open_me')));
    await pumpN(t);
    await t.tap(find.byKey(const Key('go_backup')));
    await until(t, find.byKey(const Key('backup_plan_ok')));
    await t.ensureVisible(find.byKey(const Key('backup_plan_ok')));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.byKey(const Key('backup_plan_ok')));
    await until(t, find.byKey(const Key('protect_ok')));
    await t.enterText(find.byKey(const Key('pin1')), '123456');
    await t.enterText(find.byKey(const Key('pin2')), '123456');
    await t.pump();
    await t.ensureVisible(find.byKey(const Key('protect_ok')));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.byKey(const Key('protect_ok')));
    await until(t, find.byKey(const Key('backup_progress')));
    expect(find.byKey(const Key('sheet_close')), findsNothing);
    await until(t, find.byKey(const Key('dest_keep')));
    expect(find.byKey(const Key('backup_progress')), findsNothing);
    expect(find.text('Backups screen'), findsOneWidget, reason: 'the Backups screen is still under the destination sheet');
    await t.ensureVisible(find.byKey(const Key('dest_keep')));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.byKey(const Key('dest_keep')));
    await until(t, find.byKey(const Key('backup_result_ok_card')));
    expect(find.textContaining('Kept on this phone'), findsWidgets);
    await t.pump(const Duration(seconds: 20));
    expect(find.byKey(const Key('backup_result_ok_card')), findsOneWidget);
    await t.tap(find.byKey(const Key('backup_result_dismiss')));
    await pumpN(t);
    expect(find.byKey(const Key('backup_result_ok_card')), findsNothing);
    expect(find.text('Backups screen'), findsOneWidget);
    expect(BackupJob.i.last!.ok, isTrue);
    expect(BackupJob.i.running, isFalse);
    expect(tempBusy, 0);
    expect(left(), isEmpty, reason: 'nothing left in the cache after a kept backup');
    await t.pumpWidget(const SizedBox());
    await t.binding.setSurfaceSize(null);
  });

  testWidgets('END TO END: a failed backup ends in an error card that stays, and leaves no temp files', (t) async {
    final root = GlobalKey<NavigatorState>(), inner = GlobalKey<NavigatorState>();
    await t.binding.setSurfaceSize(const Size(360, 800));
    diskFreeHook = (_) async => 1 << 10; // nothing free
    await t.pumpWidget(nested(root, inner, (ic) => createBackupFlow(ic)));
    await t.tap(find.byKey(const Key('open_me')));
    await pumpN(t);
    await t.tap(find.byKey(const Key('go_backup')));
    await until(t, find.byKey(const Key('backup_plan_ok')));
    await t.ensureVisible(find.byKey(const Key('backup_plan_ok')));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.byKey(const Key('backup_plan_ok')));
    await until(t, find.byKey(const Key('protect_ok')));
    await t.enterText(find.byKey(const Key('pin1')), '123456');
    await t.enterText(find.byKey(const Key('pin2')), '123456');
    await t.pump();
    await t.ensureVisible(find.byKey(const Key('protect_ok')));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.byKey(const Key('protect_ok')));
    await until(t, find.byKey(const Key('backup_result_error_card')));
    expect(find.textContaining('Not enough free space'), findsOneWidget);
    await t.pump(const Duration(seconds: 20));
    expect(find.byKey(const Key('backup_result_error_card')), findsOneWidget);
    expect(find.byKey(const Key('backup_progress')), findsNothing);
    final btn = t.getRect(find.byKey(const Key('backup_result_dismiss')));
    expect(btn.bottom, lessThanOrEqualTo(800), reason: 'OK is visible without scrolling on the Fold cover: $btn, card ${t.getRect(find.byKey(const Key('backup_result_error_card')))}');
    await t.tap(find.byKey(const Key('backup_result_dismiss')));
    await pumpN(t);
    expect(find.text('Backups screen'), findsOneWidget);
    expect(BackupJob.i.last!.ok, isFalse);
    expect(BackupJob.i.last!.error, contains('Not enough free space'));
    expect(left(), isEmpty);
    await t.pumpWidget(const SizedBox());
    await t.binding.setSurfaceSize(null);
  });
}
