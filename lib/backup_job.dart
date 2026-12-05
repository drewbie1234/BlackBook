// v2.38.1: one backup at a time, owned by this object (not by a screen), so the work, its progress and its result
// outlive any widget. It keeps Android's foreground service running while a backup is packing (so locking the screen
// or switching apps doesn't stop it), and it stores the last result so Backups can always show what happened.
// Offline only: the service and notification never touch the network.
import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'bundle_io.dart';

/// What the last backup did. Saved on this phone.
class BackupResult {
  final bool ok;
  final DateTime at;
  final int size;
  final String name, where, summary;
  final String? error;
  const BackupResult({required this.ok, required this.at, this.size = 0, this.name = '', this.where = '', this.summary = '', this.error});

  Map<String, dynamic> toJson() => {'ok': ok, 'at': at.toIso8601String(), 'size': size, 'name': name, 'where': where, 'summary': summary, if (error != null) 'error': error};
  factory BackupResult.fromJson(Map j) => BackupResult(ok: j['ok'] == true, at: DateTime.tryParse('${j['at']}') ?? DateTime.now(), size: (j['size'] as num?)?.toInt() ?? 0, name: '${j['name'] ?? ''}', where: '${j['where'] ?? ''}', summary: '${j['summary'] ?? ''}', error: j['error'] as String?);
}

/// Android foreground service (ongoing "Backing up…" notification with progress). Safe no-op elsewhere and in tests.
/// Nothing here is ever awaited by the backup itself: a slow or missing service must not hold the backup (or its
/// result screen) up. Calls run in order on a chain, and every failure is swallowed.
class BackupService {
  static const _ch = MethodChannel('fixit/downloads');
  static bool get _on => !kIsWeb && defaultTargetPlatform == TargetPlatform.android && !Platform.environment.containsKey('FLUTTER_TEST');
  static Future<void> _chain = Future.value();
  static bool _live = false;

  static void start(String text) {
    if (!_on) return;
    _live = true;
    _chain = _chain.then((_) async {
      try {
        final st = await Permission.notification.status;
        // The service runs without it; the notification just stays hidden. Asked once, never blocks the backup.
        if (st.isDenied) await Permission.notification.request().timeout(const Duration(seconds: 60));
      } catch (_) {}
      if (_live) { try { await _ch.invokeMethod('bgStart', {'text': text, 'pct': -1}); } catch (_) {} }
    });
  }

  static void update(String text, double? frac) {
    if (!_on || !_live) return;
    final pct = frac == null ? -1 : (frac.clamp(0, 1) * 100).round();
    _chain = _chain.then((_) async {
      if (!_live) return;
      try { await _ch.invokeMethod('bgStart', {'text': text, 'pct': pct}); } catch (_) {}
    });
  }

  static void stop() {
    if (!_on) return;
    _live = false;
    _chain = _chain.then((_) async { try { await _ch.invokeMethod('bgStop'); } catch (_) {} });
  }
}

class BackupJob extends ChangeNotifier {
  static final i = BackupJob._();
  BackupJob._();
  static const _kLast = 'bb_last_backup', _kRun = 'bb_backup_running';

  bool running = false, cancelRequested = false, interrupted = false;
  String stage = '';
  double? frac;
  DateTime? startedAt;
  BackupResult? last;

  final _tick = Stopwatch()..start();
  var _svcAt = -1000, _svcPct = -1;
  String _svcText = '';

  /// Read the saved result. If the app was stopped in the middle of a backup last time, say so.
  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_kLast);
      if (raw != null) last = BackupResult.fromJson(jsonDecode(raw) as Map);
      final run = p.getString(_kRun);
      if (run != null && !running) {
        interrupted = true;
        last = BackupResult(ok: false, at: DateTime.tryParse(run) ?? DateTime.now(), error: 'The last backup was interrupted: Black Book was closed or stopped by the phone before it finished. The unfinished temporary files were removed. Try again and leave the progress screen open until it says it is done.');
        await p.setString(_kLast, jsonEncode(last!.toJson()));
        await p.remove(_kRun);
      }
    } catch (_) {}
    notifyListeners();
  }

  /// Mark the start. The caller must call [end] in a finally block.
  Future<void> begin() async {
    running = true;
    cancelRequested = false;
    stage = 'Starting…';
    frac = null;
    startedAt = DateTime.now();
    tempBusy++;
    try { await (await SharedPreferences.getInstance()).setString(_kRun, startedAt!.toIso8601String()); } catch (_) {}
    notifyListeners();
    BackupService.start('Starting…');
  }

  /// Progress callback for the pack, seal and verify steps. Throws [BackupCancelled] after Cancel.
  void report(String msg, [double? f]) {
    if (cancelRequested) throw const BackupCancelled();
    final changed = msg != stage;
    stage = msg;
    frac = f;
    final now = _tick.elapsedMilliseconds;
    if (changed || now - _lastNotify > 150) {
      _lastNotify = now;
      notifyListeners();
    }
    final pct = f == null ? -1 : (f.clamp(0, 1) * 100).round();
    if (msg != _svcText || (pct != _svcPct && now - _svcAt > 1000)) {
      _svcText = msg;
      _svcPct = pct;
      _svcAt = now;
      BackupService.update(msg, f);
    }
  }

  int _lastNotify = 0;

  void cancel() {
    if (!running) return;
    cancelRequested = true;
    stage = 'Cancelling…';
    notifyListeners();
  }

  /// The work is over (success or not): stop the service, clear the "running" marker.
  Future<void> end() async {
    if (!running) return;
    running = false;
    if (tempBusy > 0) tempBusy--;
    try { await (await SharedPreferences.getInstance()).remove(_kRun); } catch (_) {}
    BackupService.stop();
    notifyListeners();
  }

  /// Save the outcome so Backups can show it later.
  Future<void> record(BackupResult r) async {
    last = r;
    try { await (await SharedPreferences.getInstance()).setString(_kLast, jsonEncode(r.toJson())); } catch (_) {}
    notifyListeners();
  }
}
