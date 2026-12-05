// v2.2 – Backups: one verified "Create backup" flow (also used by Reset › Back up first and Full transfer),
// a list of backups kept on the phone (Restore / Save / Share / Delete) and the transfer chooser.
import 'dart:async' show unawaited;
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'selection.dart';
import 'ds.dart';
import 'hub.dart' show confirm;
import 'main.dart' show bar, rootNavKey;
import 'me.dart' show markBackup;
import 'save_file.dart';
import 'share_bundle.dart';
import 'bundle_io.dart';
import 'app_log.dart';
import 'backup_job.dart';
import 'package:share_plus/share_plus.dart' show ShareResultStatus;
import 'package:file_picker/file_picker.dart';
import 'share_ui.dart' show ScopeBadge, askPin, askProtection, openAsync, fmtSizeShare, countLabel, NearbySendScreen, PreviewScreen;
import 'vault.dart';
import 'file_share.dart' show FileShare, ReceivedFile;
import 'transfer_progress.dart' show restoreReceived, saveOrShareReceived;
import 'app_stats.dart';
import 'storage_scan.dart' show fmtBytes;
import 'backups_io.dart' if (dart.library.js_interop) 'backups_io_web.dart' as io;

class BackupRec {
  final String id;
  final DateTime date;
  final int size;
  final Map<String, int> counts;
  final bool vault;
  /// v2.8: false = saved without a PIN.
  final bool locked;
  /// app | section | group | item (older records = app), the section and a title for non-app scopes.
  final String scope, section, title;
  BackupRec(this.id, this.date, this.size, this.counts, {this.vault = false, this.locked = true, this.scope = 'app', this.section = 'all', this.title = ''});
  Map<String, dynamic> toJson() => {'id': id, 'date': date.toIso8601String(), 'size': size, 'counts': counts, 'vault': vault, 'locked': locked, 'scope': scope, 'section': section, 'title': title};
  factory BackupRec.fromJson(Map j) => BackupRec(j['id'], DateTime.parse(j['date']), j['size'], Map<String, int>.from(j['counts'] ?? {}), vault: j['vault'] == true, locked: j['locked'] != false, scope: j['scope'] ?? 'app', section: j['section'] ?? 'all', title: j['title'] ?? '');
  String get name => datedNameAt(scope == 'app' ? 'Black Book backup' : 'Black Book ${title.isEmpty ? scope : title}', 'blackbook', date);
  /// Friendly title, e.g. 'Full backup · 11 Oct 15:23' or 'Parts · 11 Oct 15:23'.
  String get label => '${scope == 'app' ? 'Full backup' : title.isEmpty ? (sectionLabel[section] ?? section) : title} · ${shortDate(date)}';
  String get summary => counts.entries.take(5).map((e) => '${e.value} ${countLabel(e.value, e.key)}').join(' · ');
}

String datedNameAt(String base, String ext, DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${safeName(base)}-${d.year}${two(d.month)}${two(d.day)}-${two(d.hour)}${two(d.minute)}.$ext';
}

class BackupStore extends ChangeNotifier {
  static final i = BackupStore._();
  BackupStore._();
  final list = <BackupRec>[];
  bool loaded = false;

  Future<void> load() async {
    try {
      list..clear()..addAll([for (final m in await io.listMeta()) BackupRec.fromJson(jsonDecode(m.$2))]..sort((a, b) => b.date.compareTo(a.date)));
    } catch (_) {}
    loaded = true;
    notifyListeners();
  }

  Future<BackupRec> keep(Uint8List sealed, Map<String, int> counts, {bool vault = false, bool locked = true, String scope = 'app', String section = 'all', String title = '', DateTime? date}) async {
    final r = BackupRec('b${DateTime.now().millisecondsSinceEpoch}', date ?? DateTime.now(), sealed.length, counts, vault: vault, locked: locked, scope: scope, section: section, title: title);
    await io.writeBackup(r.id, sealed, jsonEncode(r.toJson()));
    list.insert(0, r);
    notifyListeners();
    return r;
  }

  Future<Uint8List?> bytes(BackupRec r) => io.readBackup(r.id);
  Future<File?> fileOf(BackupRec r) => io.backupFile(r.id);

  Future<BackupRec> keepFile(File sealed, Map<String, int> counts, {bool vault = false, bool locked = true, String scope = 'app', String section = 'all', String title = '', DateTime? date}) async {
    final r = BackupRec('b${DateTime.now().millisecondsSinceEpoch}', date ?? DateTime.now(), await sealed.length(), counts, vault: vault, locked: locked, scope: scope, section: section, title: title);
    await io.writeBackupFile(r.id, sealed, jsonEncode(r.toJson()));
    list.insert(0, r);
    notifyListeners();
    return r;
  }

  /// v2.39 bulk delete: hidden at once, the files are only removed when the undo window closes.
  ({void Function() undo, Future<void> Function() finalize}) removeMany(List<BackupRec> rs) {
    for (final r in rs) { list.remove(r); }
    notifyListeners();
    return (
      undo: () { list..addAll(rs)..sort((a, b) => b.date.compareTo(a.date)); notifyListeners(); },
      finalize: () async { for (final r in rs) { await io.deleteBackup(r.id); } },
    );
  }

  Future<void> delete(BackupRec r) async {
    await io.deleteBackup(r.id);
    list.remove(r);
    notifyListeners();
  }
}


/// Validates content (not the extension), asks the PIN and opens the bundle.
Future<(Bundle, String?)?> openFixitBytes(BuildContext c, Uint8List? bytes) async {
  if (bytes == null) return null;
  if (isRawZipHeader(bytes)) {
    // v2.38.5: a bundle that was sent to the team is a plain zip (no PIN)
    final tmp = File('${Directory.systemTemp.path}/bb_open_${DateTime.now().millisecondsSinceEpoch}.blackbook');
    await tmp.writeAsBytes(bytes, flush: true);
    try { return (await openBundleFile(tmp), null); } on FormatException catch (e) { if (c.mounted) snack(c, backupError(e, action: 'open the backup')); return null; } finally { try { await tmp.delete(); } catch (_) {} }
  }
  if (!isFixit(bytes)) { snack(c, 'That file isn\'t a Black Book backup or share file'); return null; }
  final pin = needsPin(bytes) ? await askPin(c, 'Backup PIN', passphrase: isPassphrase(bytes)) : null;
  if (needsPin(bytes) && pin == null) return null;
  try {
    if (const {6, 7, 8}.contains(bytes[6])) {
      final tmp = File('${Directory.systemTemp.path}/bb_open_${DateTime.now().millisecondsSinceEpoch}.blackbook');
      await tmp.writeAsBytes(bytes, flush: true);
      try { return (await openBundleFile(tmp, pin: pin), pin); } finally { try { await tmp.delete(); } catch (_) {} }
    }
    // ignore: undefined_identifier
    return (await openBundleAny(bytes, pin: pin), pin);
  } on FormatException catch (e) {
    if (c.mounted) snack(c, backupError(e, action: 'open the backup'));
    return null;
  }
}

Future<(Bundle, String?)?> openFixitFile(BuildContext c, File? file) async {
  if (file == null || !await file.exists()) return null;
  try {
    AppLog.add('restore', 'opening a backup file (${humanBytes(await file.length())})');
    final peek = await peekProtection(file);
    AppLog.add('restore', 'format ok: ${peek.$1 == 0 ? 'plain bundle' : 'sealed mode ${peek.$1}'}${peek.$2 ? ' (PIN)' : ''}');
    final pin = peek.$2 ? await askPin(c, 'Backup PIN', passphrase: peek.$3) : null;
    if (peek.$2 && pin == null) return null;
    final b = await openBundleFile(file, pin: pin);
    AppLog.add('restore', 'opened: kind=${b.kind} jobs=${b.jobs.length} machines=${b.assetsJ.length} attachments=${b.mediaCount} (${humanBytes(b.mediaBytes)})');
    return (b, pin);
  } on FormatException catch (e, st) {
    unawaited(AppLog.error('restore', e, st, where: 'open the backup file'));
    if (c.mounted) snack(c, backupError(e, action: 'open the backup'));
    return null;
  } catch (e, st) {
    unawaited(AppLog.error('restore', e, st, where: 'open the backup file'));
    if (c.mounted) snack(c, backupError(e, action: 'open the backup'));
    return null;
  }
}

Future<void> restoreBytes(BuildContext c, Uint8List? bytes, {String? here}) async {
  final o = await openFixitBytes(c, bytes);
  if (o != null && c.mounted) await Navigator.push(c, MaterialPageRoute(builder: (_) => PreviewScreen(bundle: o.$1, here: here)));
}

Future<void> restoreFile(BuildContext c, File? file, {String? here}) async {
  final o = await openFixitFile(c, file);
  if (o != null && c.mounted) await Navigator.push(c, MaterialPageRoute(builder: (_) => PreviewScreen(bundle: o.$1, here: here)));
}

/// System picker with FileType.any: Android often doesn't know the .blackbook type, so a filter would hide files.
Future<File?> pickFixitFile() async {
  try {
    final r = await FilePicker.pickFiles(dialogTitle: 'Choose a .blackbook backup', type: FileType.any);
    if (r.isEmpty) return null;
    final f = r.first;
    if (f.path != null && f.path!.isNotEmpty) return File(f.path!);
    final tmp = File('${Directory.systemTemp.path}/bb_pick_${DateTime.now().millisecondsSinceEpoch}.blackbook');
    final out = await tmp.open(mode: FileMode.write);
    try {
      await for (final c in f.readAsByteStream()) { await out.writeFrom(c); }
    } finally { await out.close(); }
    return tmp;
  } catch (e) {
    return null;
  }
}

Future<void> restoreFromFile(BuildContext c, {String? here}) async {
  final b = await pickFixitFile();
  if (c.mounted) await restoreFile(c, b, here: here);
}

/// Copies a found/picked file into the app's backups list (after checking it opens).
Future<void> importToList(BuildContext c, Uint8List? bytes) async {
  final o = await openFixitBytes(c, bytes);
  if (o == null || !c.mounted) return;
  await BackupStore.i.keep(bytes!, previewOf(o.$1).counts, vault: o.$1.vault.isNotEmpty, scope: o.$1.scope, section: o.$1.section, title: o.$1.scope == 'app' ? '' : o.$1.title, date: DateTime.tryParse(o.$1.manifest['created'] ?? o.$1.json['created'] ?? ''));
  if (c.mounted) snack(c, 'Kept in app · see Backups');
}

Future<void> importFileToList(BuildContext c, File file) async {
  final o = await openFixitFile(c, file);
  if (o == null || !c.mounted) return;
  await BackupStore.i.keepFile(file, previewOf(o.$1).counts, vault: o.$1.vault.isNotEmpty, scope: o.$1.scope, section: o.$1.section, title: o.$1.scope == 'app' ? '' : o.$1.title, date: DateTime.tryParse(o.$1.manifest['created'] ?? o.$1.json['created'] ?? ''));
  if (c.mounted) snack(c, 'Kept in app · see Backups');
}

/// True if the sealed file reopens with [pin] and carries the same items and media as [b].
Future<Map<String, int>?> verifyBackup(Bundle b, Uint8List sealed, String? pin) async {
  try {
    final back = await openAsync(sealed, pin: pin);
    if (pin == null) b = withoutVault(b);
    final want = previewOf(b).counts, got = previewOf(back).counts;
    final same = want.length == got.length && want.entries.every((e) => got[e.key] == e.value) && back.media.length == b.media.length && back.mediaBytes == b.mediaBytes;
    return same ? got : null;
  } catch (_) {
    return null;
  }
}

class CreatedBackup {
  final BackupRec? rec;
  final Bundle bundle;
  final File file;
  final int size;
  CreatedBackup(this.rec, this.bundle, this.file, {int? size}) : size = size ?? 0;
}

/// Size estimate, leave-videos-out, and a free-space warning. Used by Create backup.
Future<ShareOpts?> askBackupPlan(BuildContext c, {required bool withVault}) async {
  var videos = true;
  PackEstimate? est;
  int free = -1;
  Future<void> refresh() async {
    est = await estimateBundle(ShareTarget.full(withVault: withVault), opts: ShareOpts(videos: videos));
    try {
      free = await freeSpaceAt((await workDir()).path);
    } catch (_) { free = -1; }
  }
  await refresh();
  if (!c.mounted) return null;
  return showAppSheet<ShareOpts>(
      context: c,
      title: 'Create full backup',
      builder: (x) => StatefulBuilder(builder: (x, set) => backupPlanSheet(
            est: est,
            free: free,
            videos: videos,
            onLeaveVideos: (leave) async {
              videos = !leave;
              set(() {});
              await refresh();
              if (x.mounted) set(() {});
            },
            onContinue: () => Navigator.pop(x, ShareOpts(videos: videos)),
          )));
}

/// Size line, leave-videos-out switch and free-space warning (the Create backup first sheet).
Widget backupPlanSheet({required PackEstimate? est, required int free, required bool videos, required Future<void> Function(bool leave) onLeaveVideos, required VoidCallback onContinue}) {
  final need = est?.diskNeed ?? 0;
  final short = free >= 0 && need > 0 && free < need;
  return SingleChildScrollView(
      key: const Key('backup_plan'),
      padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Builder(builder: (x) => Text('About ${fmtSizeShare(est?.mediaBytes ?? 0)} of photos, videos, documents and app data will be packed.', style: Theme.of(x).textTheme.bodyMedium)),
        const SizedBox(height: Space.s),
        Builder(builder: (x) => Text(est?.summary ?? '', style: Theme.of(x).textTheme.bodySmall)),
        const SizedBox(height: Space.s),
        SwitchListTile(
            key: const Key('backup_leave_videos'),
            contentPadding: EdgeInsets.zero,
            value: !videos,
            onChanged: (v) => onLeaveVideos(v),
            title: const Text('Leave videos out'),
            subtitle: Text(videos ? 'Videos are included. Leave them out to make a smaller backup.' : 'Videos will be left out of this backup.')),
        if (short) Banner2('This phone may not have enough free space (needs about ${fmtSizeShare(need)}, ${fmtSizeShare(free)} free). Free some space, or leave videos out.', key: const Key('backup_space_warn'), icon: Icons.sd_card_alert, color: AppColors.danger),
        if (free >= 0 && !short) Builder(builder: (x) => Text('Free space on this phone: ${fmtSizeShare(free)}.', style: Theme.of(x).textTheme.bodySmall)),
        const SizedBox(height: Space.m),
        PrimaryButton('Continue', key: const Key('backup_plan_ok'), icon: Icons.arrow_forward, onPressed: onContinue),
      ]));
}

/// A context that is still on screen: [c] if it is, otherwise the app's root navigator (the screen that started the
/// backup may have gone, for example after folding or unfolding the phone).
BuildContext _live(BuildContext c) => c.mounted ? c : (rootNavKey.currentContext ?? c);

/// The progress sheet. It is a view of [BackupJob]: it stays until the job finishes (no X, no swipe, no tap-away),
/// closes itself, and can be opened again from Backups while a backup is still running.
Future<void> showBackupProgress(BuildContext c) => showPanel<void>(
    context: c,
    useRootNavigator: true,
    dismissible: false,
    title: 'Creating backup',
    builder: (x) => PopScope(canPop: false, child: BackupProgressView(key: const Key('backup_progress'), host: x)));

class BackupProgressView extends StatefulWidget {
  final BuildContext host;
  const BackupProgressView({super.key, required this.host});
  @override
  State<BackupProgressView> createState() => _ProgressState();
}

class _ProgressState extends State<BackupProgressView> {
  bool _closing = false;
  void _maybeClose() {
    if (_closing || BackupJob.i.running) return;
    _closing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route != null && route.isActive) Navigator.of(context, rootNavigator: true).removeRoute(route);
    });
  }

  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: BackupJob.i,
      builder: (c, _) {
        final j = BackupJob.i;
        _maybeClose();
        return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 3)),
                const SizedBox(width: Space.m),
                Expanded(child: Text(j.stage, key: const Key('backup_stage'), style: Theme.of(c).textTheme.bodyMedium)),
              ]),
              const SizedBox(height: Space.m),
              LinearProgressIndicator(key: const Key('backup_bar'), value: j.frac, minHeight: 6),
              const SizedBox(height: Space.m),
              Text('Keep going: the backup carries on if you lock the screen or switch apps (see the notification). You will see the result here and under Backups.', style: Theme.of(c).textTheme.bodySmall),
              const SizedBox(height: Space.m),
              SecondaryButton(j.cancelRequested ? 'Cancelling…' : 'Cancel backup', key: const Key('backup_cancel'), icon: Icons.close, onPressed: j.cancelRequested || !j.running ? null : j.cancel),
            ]));
      });
}

/// The result card. It stays until the user taps OK, whether the backup worked or not.
Future<void> showBackupResult(BuildContext c, BackupResult r) => showPanel<void>(
    context: c,
    useRootNavigator: true,
    dismissible: false,
    title: r.ok ? 'Backup saved' : 'Backup didn\'t finish',
    builder: (x) => SingleChildScrollView(
        key: Key(r.ok ? 'backup_result_ok_card' : 'backup_result_error_card'),
        padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(r.ok ? Icons.check_circle : Icons.error, color: r.ok ? AppColors.ok : AppColors.danger, size: 28),
            const SizedBox(width: Space.m),
            Expanded(
                child: r.ok
                    ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(r.name, key: const Key('backup_result_name'), style: const TextStyle(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 4),
                        Text('Where: ${r.where}', key: const Key('backup_result_where')),
                        Text('Size: ${fmtSizeShare(r.size)}'),
                        if (r.summary.isNotEmpty) Text(r.summary, style: Theme.of(x).textTheme.bodySmall),
                      ])
                    : Text(r.error ?? 'Something went wrong.', key: const Key('backup_result_error'))),
          ]),
        ])),
    // The OK button is pinned under the text, so a long error never pushes it off the Fold cover screen.
    footer: (x) => Padding(padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.l), child: PrimaryButton('OK', key: const Key('backup_result_dismiss'), icon: Icons.check, onPressed: () => Navigator.pop(x))));

/// One delivery attempt. [retry] = the user backed out of the picker: ask again, the file is still here.
typedef _Delivery = ({String? where, String? error, bool retry, BackupRec? rec});

Future<_Delivery> _deliver(String pick, CreatedBackup out, String name, Map<String, int> counts, bool hasVault, bool locked, bool protectedFile) async {
  final path = out.file.path;
  const mime = 'application/octet-stream';
  Future<void> dropTemp() async { try { await out.file.delete(); } catch (_) {} }
  try {
    switch (pick) {
      case 'keep':
        final rec = await BackupStore.i.keepFile(out.file, counts, vault: hasVault, locked: locked);
        await dropTemp(); // keepFile moves it; this only matters when it had to copy
        return (where: 'Kept on this phone: Me › Backups (inside the app)', error: null, retry: false, rec: rec);
      case 'dl':
        await ensureSpace((await workDir()).path, out.size + (8 << 20));
        final p = await saveToDownloadsFile(path, name, mime);
        await dropTemp();
        return (where: p, error: null, retry: false, rec: null);
      case 'as':
        final p = await saveAsFile(path, name, mime);
        if (p == null) return (where: null, error: null, retry: true, rec: null);
        await dropTemp();
        return (where: p, error: null, retry: false, rec: null);
      default:
        final r = await shareFile(path, name, mime, text: protectedFile ? 'Black Book backup. PIN sent separately.' : 'Black Book backup.');
        if (r.status == ShareResultStatus.dismissed) return (where: null, error: null, retry: true, rec: null);
        // The receiving app reads the file after the sheet closes, so the temporary copy is swept later (never while sharing).
        return (where: 'Shared with another app (you chose where). Name: $name', error: null, retry: false, rec: null);
    }
  } catch (e) {
    return (where: null, error: backupError(e, action: pick == 'dl' ? 'save the backup to Downloads' : pick == 'as' ? 'save the backup' : pick == 'share' ? 'share the backup' : 'keep the backup'), retry: false, rec: null);
  }
}

/// The one Create backup flow: plan → PIN → stream pack and verify → choose where it goes → a result that stays.
/// The work is owned by [BackupJob], not by [c], so it finishes (and cleans up) even if the screen goes away.
/// [keepOnly] (used by Full transfer) skips the destination step and keeps it on this phone.
Future<CreatedBackup?> createBackupFlow(BuildContext c, {bool keepOnly = false}) async {
  final job = BackupJob.i;
  if (job.running) { await showBackupProgress(c); return null; } // already running: show it, don't start a second one
  await sweepBackupTemp(olderThan: const Duration(minutes: 5)); // leftovers from earlier attempts, before measuring free space
  var vault = VaultStore.i.unlocked;
  if (VaultStore.i.isSetUp && !vault) {
    // ignore: use_build_context_synchronously
    final inc = await showPanelDialog<bool>(context: c, builder: (d) => PanelDialog(title: const Text('Include vault logins?'), content: const Text('Unlock the vault to include your logins (kept encrypted in the backup).'), actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Without vault')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Unlock and include'))]));
    if (inc == null || !c.mounted) return null;
    if (inc) vault = await ensureVault(c);
  }
  if (!c.mounted) return null;
  final opts = await askBackupPlan(c, withVault: vault && VaultStore.i.unlocked);
  if (opts == null || !c.mounted) return null;
  final pr = await askProtection(c, 'Protect the backup', logins: vault && VaultStore.i.unlocked ? VaultStore.i.entries.length : 0);
  if (pr == null || !c.mounted) return null;
  final pin = pr.pin;
  if (pin == null) vault = false;

  await job.begin();
  AppLog.add('backup', 'begin full backup (pin=${pin != null} vault=$vault videos=${opts.videos})');
  // ignore: use_build_context_synchronously
  final progressClosed = showBackupProgress(c);
  CreatedBackup? out;
  File? sealed;
  String? err;
  var cancelled = false;
  try {
    final packed = await packAndSeal(ShareTarget.full(withVault: vault && VaultStore.i.unlocked), opts: opts, pin: pin, strong: pr.strong, progress: job.report);
    sealed = packed.file;
    job.report('Checking the backup opens…');
    final counts = await verifyBackupFile(packed.preview, packed.file, pin, progress: job.report);
    if (counts == null) {
      err = 'The backup didn\'t pass the check (it did not reopen with the same contents), so it wasn\'t saved. Try again.';
    } else {
      out = CreatedBackup(null, packed.preview, packed.file, size: packed.size);
      AppLog.add('backup', 'created and verified (${humanBytes(packed.size)})');
    }
  } on BackupCancelled {
    cancelled = true;
  } catch (e, st) {
    err = backupError(e);
    unawaited(AppLog.error('backup', e, st, where: 'create the backup'));
  } finally {
    if (out == null && sealed != null) { try { await sealed.delete(); } catch (_) {} } // failure or cancel: nothing is left behind
    await job.end();
  }
  await progressClosed;

  if (out == null) {
    final r = BackupResult(ok: false, at: DateTime.now(), error: cancelled ? backupError(const BackupCancelled()) : err);
    await job.record(r);
    // ignore: use_build_context_synchronously
    final ctx = _live(c);
    if (ctx.mounted) await (cancelled ? Future.sync(() => snack(ctx, 'Backup cancelled. Nothing was saved.')) : showBackupResult(ctx, r));
    return null;
  }

  final done = out;
  final counts = previewOf(done.bundle).counts;
  final hasVault = done.bundle.vault.isNotEmpty;
  final summary = counts.entries.map((e) => '${e.value} ${countLabel(e.value, e.key)}').join(' · ');
  final name = datedName('Black Book backup', 'blackbook');
  Future<CreatedBackup?> finish(String where, BackupRec? rec, {bool card = true}) async {
    final r = BackupResult(ok: true, at: DateTime.now(), size: done.size, name: name, where: where, summary: summary);
    await job.record(r);
    await markBackup();
    // ignore: use_build_context_synchronously
    final ctx = _live(c);
    if (card && ctx.mounted) await showBackupResult(ctx, r);
    return CreatedBackup(rec, done.bundle, done.file, size: done.size);
  }

  if (keepOnly) {
    final d = await _deliver('keep', done, name, counts, hasVault, pin != null, pin != null);
    if (d.error != null) {
      final r = BackupResult(ok: false, at: DateTime.now(), error: d.error);
      await job.record(r);
      // ignore: use_build_context_synchronously
      final ctx = _live(c);
      if (ctx.mounted) await showBackupResult(ctx, r);
      return null;
    }
    final kept = await BackupStore.i.fileOf(d.rec!);
    await job.record(BackupResult(ok: true, at: DateTime.now(), size: d.rec!.size, name: name, where: d.where!, summary: summary));
    await markBackup();
    return CreatedBackup(d.rec, done.bundle, kept ?? done.file, size: d.rec!.size);
  }

  while (true) {
    // ignore: use_build_context_synchronously
    final ctx = _live(c);
    if (!ctx.mounted) {
      // No screen to ask on: never lose a finished backup. Keep it in the app.
      final d = await _deliver('keep', done, name, counts, hasVault, pin != null, pin != null);
      if (d.error != null) { await job.record(BackupResult(ok: false, at: DateTime.now(), error: d.error)); return null; }
      return finish(d.where!, d.rec, card: false);
    }
    final pick = await showAppSheet<String>(
        // ignore: use_build_context_synchronously
        context: ctx,
        title: 'Backup verified · ${fmtSizeShare(done.size == 0 ? await done.file.length() : done.size)}',
        builder: (x) => ListView(shrinkWrap: true, children: [
              Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s), child: Row(children: [const Icon(Icons.verified, color: AppColors.ok, size: 18), const SizedBox(width: 6), Expanded(child: Text(summary, style: const TextStyle(fontSize: 13)))])),
              ListCard(key: const Key('dest_keep'), icon: Icons.phone_android, color: AppColors.health, title: 'Keep on phone', subtitle: 'In Backups, ready to restore or transfer', onTap: () => Navigator.pop(x, 'keep')),
              ListCard(key: const Key('dest_dl'), icon: Icons.download, color: AppColors.parts, title: 'Save to Downloads', subtitle: 'Downloads/Black Book/$name', onTap: () => Navigator.pop(x, 'dl')),
              ListCard(key: const Key('dest_as'), icon: Icons.save_as, color: AppColors.ref, title: 'Save as…', subtitle: 'Choose a folder (SD card, Drive…)', onTap: () => Navigator.pop(x, 'as')),
              ListCard(key: const Key('dest_share'), icon: Icons.share, color: AppColors.me, title: 'Share', subtitle: 'Email, messages, Drive…', onTap: () => Navigator.pop(x, 'share')),
              const SizedBox(height: Space.l),
            ]));
    if (pick == null) {
      // Closing the sheet must not throw away a backup that took minutes to make.
      if (!ctx.mounted) continue;
      final discard = await showPanelDialog<bool>(context: ctx, builder: (d) => PanelDialog(title: const Text('Discard this backup?'), content: const Text('It is verified but not saved anywhere yet. If you discard it, it is deleted.'), actions: [TextButton(key: const Key('discard_no'), onPressed: () => Navigator.pop(d, false), child: const Text('Choose where to save')), FilledButton(key: const Key('discard_yes'), onPressed: () => Navigator.pop(d, true), child: const Text('Discard'))]));
      if (discard == true) {
        try { await done.file.delete(); } catch (_) {}
        await job.record(BackupResult(ok: false, at: DateTime.now(), error: 'You discarded the finished backup, so nothing was saved.'));
        return null;
      }
      continue;
    }
    final d = await _deliver(pick, done, name, counts, hasVault, pin != null, pin != null);
    if (d.retry) continue;
    if (d.error != null) {
      final r = BackupResult(ok: false, at: DateTime.now(), error: d.error);
      await job.record(r);
      // ignore: use_build_context_synchronously
      final c2 = _live(c);
      if (c2.mounted) await showBackupResult(c2, r); // stays until OK, then the destinations come back (the file is still here)
      continue;
    }
    return finish(d.where!, d.rec);
  }
}

Future<Bundle?> _openRec(BuildContext c, BackupRec r) async {
  final f = await BackupStore.i.fileOf(r);
  if (f == null) { if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('Backup file is missing'))); return null; }
  if (!c.mounted) return null;
  final o = await openFixitFile(c, f);
  return o?.$1;
}

String shortDate(DateTime d) {
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.day} ${m[d.month - 1]} ${two(d.hour)}:${two(d.minute)}';
}

String fmtDate(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.day} ${['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1]} ${d.year} · ${two(d.hour)}:${two(d.minute)}';
}

Future<File?> _foundToFile(FoundFile x) async {
  if (x.path.isNotEmpty) {
    final f = File(x.path);
    if (await f.exists()) return f;
  }
  final dest = File('${(await workDir()).path}/found_${DateTime.now().millisecondsSinceEpoch}.blackbook');
  final p = await readFoundInto(x, dest.path);
  if (p != null && p.isNotEmpty) return File(p);
  return (await dest.exists()) ? dest : null;
}

class BackupsScreen extends StatefulWidget {
  const BackupsScreen({super.key});
  @override
  State<BackupsScreen> createState() => _BackupsState();
}

class _BackupsState extends State<BackupsScreen> {
  List<FoundFile>? found;
  String scope = 'all';
  @override
  void initState() { super.initState(); if (!BackupStore.i.loaded) BackupStore.i.load(); _scan(); }
  AppStats? st = AppStats.current.value;
  /// v2.38.4: backups a team mate sent (kept inside Black Book), and older received files still named .part.
  List<ReceivedFile> recv = const [];
  Future<void> _scan() async {
    final l = await listDownloadsFixit();
    if (mounted) setState(() => found = l);
    final rf = await FileShare.i.receivedFiles();
    if (mounted) setState(() => recv = rf);
    final x = await computeStats();
    if (mounted) setState(() => st = x);
  }

  Future<void> _menu(BuildContext c, BackupRec r, String k) async {
    switch (k) {
      case 'restore':
        final b = await _openRec(c, r);
        if (b != null && c.mounted) await Navigator.push(c, MaterialPageRoute(builder: (_) => PreviewScreen(bundle: b)));
      case 'save':
        final f = await BackupStore.i.fileOf(r);
        if (f != null && c.mounted) await exportFile(c, f.path, r.name, 'application/octet-stream', title: 'Save or share backup');
      case 'delete':
        if (await confirm(c, 'Delete this backup?', '${r.label} · ${fmtSizeShare(r.size)}. Copies saved to Downloads or shared aren\'t affected.', 'Delete')) await BackupStore.i.delete(r);
    }
  }

  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: BackupStore.i,
      builder: (c, _) {
        final kept = BackupStore.i.list;
        final f = found ?? const <FoundFile>[];
        final l = kept.where((r) => scope == 'all' || r.scope == scope).toList();
        return SelectionHost<String>(builder: (c, sel) {
        sel.prune([...kept.map((r) => 'b:${r.id}'), ...recv.map((x) => 'r:${x.file.path}')]);
        List<BackupRec> pickedB() => [for (final r in kept) if (sel.has('b:${r.id}')) r];
        List<ReceivedFile> pickedR() => [for (final x in recv) if (sel.has('r:${x.file.path}')) x];
        final actions = <SelAction>[
          if (sel.count == 1) SelAction('save', 'Save / Share', Icons.save_alt, () async {
            final b = pickedB(), r = pickedR();
            sel.exit();
            if (b.isNotEmpty) { await _menu(c, b.first, 'save'); } else if (r.isNotEmpty) { await saveOrShareReceived(c, r.first.file, r.first.orphan ? 'Received backup.blackbook' : r.first.name); }
          }),
          SelAction('delete', 'Delete', Icons.delete_outline, () {
            final b = pickedB(), r = pickedR();
            final n = b.length + r.length;
            final fins = <Future<void> Function()>[];
            bulkDelete<String>(c, sel, noun: 'backup file', count: n,
                detail: 'Removed from this phone. Copies saved to Downloads or shared aren\'t affected, and the sender of a received file still has theirs. You can undo for a few seconds after.',
                run: () async {
                  final rb = BackupStore.i.removeMany(b);
                  final gone = {for (final x in r) x.file.path};
                  final keepR = [for (final x in r) x];
                  setState(() => recv = [for (final x in recv) if (!gone.contains(x.file.path)) x]);
                  fins..add(rb.finalize)..add(() async { for (final x in keepR) { try { await x.file.delete(); } catch (_) {} } });
                  return () { rb.undo(); if (mounted) { setState(() => recv = [...recv, ...keepR]..sort((a, b) => b.modified.compareTo(a.modified))); } };
                },
                finalize: () async { for (final f in fins) { await f(); } });
          }, danger: true),
        ];
        return Scaffold(
            appBar: sel.active ? selectionAppBar<String>(c, sel, all: () => [...l.map((r) => 'b:${r.id}'), ...recv.map((x) => 'r:${x.file.path}')]) : bar('Backups'),
            bottomNavigationBar: sel.active ? SelectionActionBar(actions: actions) : SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.m), child: PrimaryButton('Create full backup', key: const Key('create_backup'), icon: Icons.add, onPressed: () => createBackupFlow(c)))),
            body: RefreshIndicator(
                onRefresh: () async { await BackupStore.i.load(); await _scan(); },
                child: ListView(padding: const EdgeInsets.only(bottom: Space.xl), children: [
              // Same figures as Me and Storage (AppStats): kept-in-app and Downloads are separate, never added together.
              HeroHeader(eyebrow: 'Me · Storage & backups', title: 'Backups', subtitle: '.blackbook copies (PIN-protected by default): full app, a section, a group or one item', icon: Icons.backup, color: AppColors.health, stats: [
                HeroStat('kept in app', value: st?.kept.$1 ?? kept.length),
                HeroStat('in-app size', text: fmtBytes(st?.kept.$2 ?? kept.fold<int>(0, (a, r) => a + r.size))),
                HeroStat('in Downloads', value: st?.downloads.$1 ?? f.length),
              ]),
              const BackupStatusCard(),
              Padding(
                  padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.s),
                  child: SecondaryButton('Restore from file…', key: const Key('restore_file'), icon: Icons.folder_open, onPressed: () => restoreFromFile(c))),
              const Padding(padding: EdgeInsets.symmetric(horizontal: Space.l), child: Text('Browse Downloads, Downloads/Black Book, Drive or any folder. Any file type is shown; Black Book checks the content.', style: TextStyle(fontSize: 12))),
              SizedBox(
                  height: 52,
                  child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s), children: [
                    for (final s in const ['all', 'app', 'section', 'group', 'item'])
                      Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(key: Key('scope_$s'), label: Text(s == 'all' ? 'All (${kept.length})' : '${_scopeName[s]} (${kept.where((r) => r.scope == s).length})'), selected: scope == s, onSelected: (_) => setState(() => scope = s))),
                  ])),
              SectionLabel('Kept in app · ${l.length}', icon: Icons.inventory_2),
              if (l.isEmpty) EmptyState(kept.isEmpty ? 'No backups kept in the app yet. Create one before reinstalling, resetting or changing phone.' : 'No ${_scopeName[scope]?.toLowerCase()} backups kept in the app.', icon: Icons.backup),
              for (final r in l)
                ListCard(
                    selection: sel, selectionId: 'b:${r.id}',
                    key: Key('backup_${r.id}'),
                    // v2.8: lock / open-lock badge on the scope icon.
                    leading: Stack(clipBehavior: Clip.none, children: [
                      IconBadge(r.vault ? Icons.enhanced_encryption : _scopeIcon[r.scope]!, ScopeBadge.colorOf(r.scope), size: 44),
                      Positioned(right: -4, bottom: -4, child: Container(padding: const EdgeInsets.all(3), decoration: BoxDecoration(color: Theme.of(c).colorScheme.surface, shape: BoxShape.circle, border: Border.all(color: r.locked ? AppColors.ok : AppColors.danger)), child: Icon(r.locked ? Icons.lock : Icons.lock_open, key: Key('lock_${r.id}'), size: 13, color: r.locked ? AppColors.ok : AppColors.danger))),
                    ]),
                    color: ScopeBadge.colorOf(r.scope),
                    title: r.label,
                    subtitle: '${(_scopeName[r.scope] ?? r.scope).toUpperCase()}${r.scope == 'app' ? '' : ' · ${sectionLabel[r.section] ?? r.section}'} · ${fmtSizeShare(r.size)} · ${r.summary}${r.vault ? ' · vault' : ''}${r.locked ? '' : ' · NO PIN'}\n${nb(r.name)}',
                    onTap: () => _menu(c, r, 'restore'),
                    trailing: PopupMenuButton<String>(
                        onSelected: (k) => _menu(c, r, k),
                        itemBuilder: (_) => const [
                              PopupMenuItem(value: 'restore', child: ListTile(leading: Icon(Icons.restore), title: Text('Restore'))),
                              PopupMenuItem(value: 'save', child: ListTile(leading: Icon(Icons.save_alt), title: Text('Save / Share'))),
                              PopupMenuItem(value: 'delete', child: ListTile(leading: Icon(Icons.delete_outline, color: AppColors.danger), title: Text('Delete'))),
                            ])),
              if (recv.isNotEmpty) ...[
                SectionLabel('Received from team · ${recv.length}', icon: Icons.move_to_inbox),
                for (final x in recv)
                  ListCard(
                      selection: sel, selectionId: 'r:${x.file.path}',
                      key: Key('recv_${x.file.path.split('/').last}'),
                      icon: Icons.move_to_inbox,
                      color: AppColors.section['Photos']!,
                      title: x.orphan ? x.name : '${friendlyFileTitle(x.name)} · ${shortDate(x.modified)}',
                      subtitle: '${fmtSizeShare(x.size)}\n${nb(x.name)}${x.orphan ? '\nSent by a team mate before 2.38.4' : ''}',
                      onTap: () async { await restoreReceived(c, x.file); },
                      trailing: PopupMenuButton<String>(
                          onSelected: (k) async {
                            switch (k) {
                              case 'restore': await restoreReceived(c, x.file);
                              case 'keep': await importFileToList(c, x.file);
                              case 'save': await saveOrShareReceived(c, x.file, x.orphan ? 'Received backup.blackbook' : x.name);
                              case 'delete':
                                if (await confirm(c, 'Delete this received file?', '${x.name} · ${fmtSizeShare(x.size)}. The sender still has their copy.', 'Delete')) { try { await x.file.delete(); } catch (_) {} await _scan(); }
                            }
                          },
                          itemBuilder: (_) => const [
                                PopupMenuItem(value: 'restore', child: ListTile(leading: Icon(Icons.restore), title: Text('Restore'))),
                                PopupMenuItem(value: 'keep', child: ListTile(leading: Icon(Icons.playlist_add), title: Text('Keep in app'), subtitle: Text('Copy into the list above'))),
                                PopupMenuItem(value: 'save', child: ListTile(leading: Icon(Icons.save_alt), title: Text('Save / Share'))),
                                PopupMenuItem(value: 'delete', child: ListTile(leading: Icon(Icons.delete_outline, color: AppColors.danger), title: Text('Delete'))),
                              ])),
              ],
              SectionLabel('In Downloads/Black Book · ${f.length}', icon: Icons.download),
              if (found == null) const Padding(padding: EdgeInsets.all(Space.l), child: LinearProgressIndicator())
              else if (f.isEmpty) const EmptyState('No .blackbook files found in Downloads/Black Book. Use Restore from file… to browse anywhere else.', icon: Icons.search_off)
              else for (final x in f)
                ListCard(
                    key: Key('found_${x.name}'),
                    icon: Icons.insert_drive_file,
                    color: AppColors.section['Photos']!,
                    title: '${friendlyFileTitle(x.name)} · ${shortDate(x.modified)}',
                    subtitle: '${fmtSizeShare(x.size)}\n${nb(x.name)}',
                    onTap: () async { final f = await _foundToFile(x); if (c.mounted) await restoreFile(c, f); },
                    trailing: PopupMenuButton<String>(
                        onSelected: (k) async { final f = await _foundToFile(x); if (!c.mounted) return; if (f == null) { snack(c, 'Couldn\'t read that file'); return; } k == 'restore' ? await restoreFile(c, f) : await importFileToList(c, f); },
                        itemBuilder: (_) => const [
                              PopupMenuItem(value: 'restore', child: ListTile(leading: Icon(Icons.restore), title: Text('Restore'))),
                              PopupMenuItem(value: 'import', child: ListTile(leading: Icon(Icons.playlist_add), title: Text('Keep in app'), subtitle: Text('Copy into the list above'))),
                            ])),
              const Padding(padding: EdgeInsets.all(Space.l), child: Text('"Kept in app" copies are deleted by Reset app or uninstalling. Files in Downloads stay. Android 11+ only lists Downloads files this app saved; use Restore from file… for others.', style: TextStyle(fontSize: 12))),
            ])));
        });
      });
}

const _scopeName = {'app': 'Full', 'section': 'Section', 'group': 'Group', 'item': 'Item'};
const _scopeIcon = {'app': Icons.inventory_2, 'section': Icons.view_list, 'group': Icons.folder, 'item': Icons.description};

/// Filenames don't break at hyphens (non-breaking hyphen); long ones end in an ellipsis.
String nb(String s) => s.replaceAll('-', '\u2011');

/// 'Black_Book_backup-20261014-1200.blackbook' (or older Fettle_ / Fix-it_ .fettle / .fixit) → 'Full backup'; other dated names → their words.
String friendlyFileTitle(String name) {
  final base = name.replaceAll(RegExp(r'\.(blackbook|fettle|fixit)$', caseSensitive: false), '').replaceAll(RegExp(r'-\d{8}-\d{4}( \(\d+\))?$'), '');
  if (RegExp(r'^(Black[_ ]Book|Fettle|Fix-?it)[_ ]backup$', caseSensitive: false).hasMatch(base)) return 'Full backup';
  final t = base.replaceAll(RegExp(r'^(Black[_ ]Book|Fettle|Fix-?it)[_ ]', caseSensitive: false), '').replaceAll('_', ' ').trim();
  return t.isEmpty ? 'Black Book file' : t;
}

class FullTransferScreen extends StatefulWidget {
  const FullTransferScreen({super.key});
  @override
  State<FullTransferScreen> createState() => _FullState();
}

class _FullState extends State<FullTransferScreen> {
  @override
  void initState() { super.initState(); if (!BackupStore.i.loaded) BackupStore.i.load(); }

  Future<void> _existing(BuildContext c) async {
    final l = BackupStore.i.list;
    if (l.isEmpty) { ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('No backups on this phone yet. Create a new one.'))); return; }
    final r = await showAppSheet<BackupRec>(context: c, size: PanelSize.full, title: 'Pick a backup', builder: (x) => ListView(key: const Key('panel_list'), children: [
          for (final r in l) ListCard(icon: Icons.inventory_2, color: AppColors.health, title: fmtDate(r.date), subtitle: '${fmtSizeShare(r.size)} · ${r.summary}', onTap: () => Navigator.pop(x, r)),
          const SizedBox(height: Space.l),
        ]));
    if (r == null || !c.mounted) return;
    final b = await _openRec(c, r);
    final f = await BackupStore.i.fileOf(r);
    if (b != null && c.mounted) await Navigator.push(c, MaterialPageRoute(builder: (_) => NearbySendScreen(bundle: b, file: f)));
  }

  Future<void> _create(BuildContext c) async {
    final r = await createBackupFlow(c, keepOnly: true);
    if (r != null && c.mounted) await Navigator.push(c, MaterialPageRoute(builder: (_) => NearbySendScreen(bundle: r.bundle, file: r.file)));
  }

  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: BackupStore.i,
      builder: (c, _) {
        final l = BackupStore.i.list;
        return Scaffold(
            appBar: bar('Full transfer'),
            body: ListView(children: [
              const HeroHeader(eyebrow: 'Share & transfer', title: 'Full transfer to new phone', subtitle: 'Sends a complete backup over Bluetooth / Wi-Fi Direct. No internet.', icon: Icons.send_to_mobile, color: AppColors.sops),
              const SectionLabel('What to send', icon: Icons.inventory_2),
              ListCard(key: const Key('transfer_existing'), icon: Icons.history, color: AppColors.health, title: 'Use an existing backup', subtitle: l.isEmpty ? 'None on this phone yet' : 'Latest: ${fmtDate(l.first.date)} · ${fmtSizeShare(l.first.size)}', onTap: () => _existing(c)),
              ListCard(key: const Key('transfer_create'), icon: Icons.add_circle, color: AppColors.parts, title: 'Create a new backup', subtitle: 'Verified, kept on this phone, then sent', onTap: () => _create(c)),
              const Padding(padding: EdgeInsets.all(Space.l), child: Text('1. On the new phone open Me › Receive from a phone.\n2. Choose a backup here and pair (same 4-digit code on both).\n3. On the new phone check the preview and tap Accept. Its records are replaced.\n\nNo second phone nearby? Me › Backups › Save to Downloads, then Import .blackbook file on the new phone.')),
            ]));
      });
}

/// Backups page link used from Me and Settings.


/// "Last backup" line (time, size, OK or the error), the running state, and the leftover temporary files with a Clear button.
class BackupStatusCard extends StatefulWidget {
  const BackupStatusCard({super.key});
  @override
  State<BackupStatusCard> createState() => _StatusState();
}

class _StatusState extends State<BackupStatusCard> {
  int? temp;
  @override
  void initState() { super.initState(); _size(); BackupJob.i.addListener(_onJob); }
  @override
  void dispose() { BackupJob.i.removeListener(_onJob); super.dispose(); }
  bool _was = false;
  void _onJob() { if (_was && !BackupJob.i.running) _size(); _was = BackupJob.i.running; }
  Future<void> _size() async { final n = await backupTempBytes(); if (mounted) setState(() => temp = n); }

  Future<void> _clear() async {
    final n = await sweepBackupTemp();
    if (!mounted) return;
    snack(context, n == 0 ? 'No temporary backup files' : 'Cleared ${fmtBytes(n)} of temporary backup files');
    _size();
  }

  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: BackupJob.i,
      builder: (c, _) {
        final j = BackupJob.i, r = j.last;
        final t = Theme.of(c).textTheme;
        return Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, 0),
            child: Card(
                key: const Key('backup_status'),
                margin: EdgeInsets.zero,
                child: Padding(
                    padding: const EdgeInsets.all(Space.m),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (j.running) ...[
                        Row(children: [
                          const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.5)),
                          const SizedBox(width: Space.s),
                          Expanded(child: Text('Backup running · ${j.stage}', key: const Key('backup_running'))),
                        ]),
                        const SizedBox(height: Space.s),
                        SecondaryButton('Show progress', key: const Key('backup_show_progress'), icon: Icons.visibility, onPressed: () => showBackupProgress(c)),
                      ] else if (r == null)
                        Text('Last backup: none yet', key: const Key('last_backup'), style: t.bodyMedium)
                      else ...[
                        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Icon(r.ok ? Icons.check_circle : Icons.error, size: 18, color: r.ok ? AppColors.ok : AppColors.danger),
                          const SizedBox(width: Space.s),
                          Expanded(child: Text(r.ok ? 'Last backup: ${fmtDate(r.at)} · ${fmtSizeShare(r.size)} · OK' : 'Last backup: ${fmtDate(r.at)} · failed', key: const Key('last_backup'), style: const TextStyle(fontWeight: FontWeight.w600))),
                        ]),
                        const SizedBox(height: 4),
                        Text(r.ok ? '${r.name}\n${r.where}' : (r.error ?? ''), key: const Key('last_backup_detail'), style: t.bodySmall),
                      ],
                      if (!j.running && (temp ?? 0) > 0) ...[
                        const SizedBox(height: Space.s),
                        Text('Temporary backup files: ${fmtBytes(temp!)}. Leftovers from backups that were cut off; safe to clear.', style: t.bodySmall),
                        Align(alignment: Alignment.centerLeft, child: TextButton(key: const Key('clear_backup_temp'), onPressed: _clear, child: const Text('Clear backup temp files'))),
                      ],
                    ]))));
      });
}
