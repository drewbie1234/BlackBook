// v2.38.6: the app debug log. Import, restore and backup steps and errors (exception type, message, short stack), kept on this
// phone and exported by the user as a .txt (share sheet), like the Team Link log. Nothing is sent automatically.
// No personal or vault data: only step names, counts, sizes, versions and error text (with anything key-like removed).
import 'dart:async';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'bundle_io.dart' show freeSpaceAt, humanBytes;
import 'share_bundle.dart' show appVersion;
import 'team_link.dart' show TeamLinkLog, TlPlatform;
import 'teamlink_test_screen.dart' show shareDebugLog;

class AppLog {
  static const max = 1500;
  static final lines = <String>[];
  static Future<File?> Function() file = () async {
    if (kIsWeb) return null;
    try { return File('${(await getApplicationSupportDirectory()).path}/app_debug.log'); } catch (_) { return null; }
  };
  static String _p2(int n) => n.toString().padLeft(2, '0');
  static String _stamp(DateTime t) => '${t.year}-${_p2(t.month)}-${_p2(t.day)} ${_p2(t.hour)}:${_p2(t.minute)}:${_p2(t.second)}.${t.millisecond.toString().padLeft(3, '0')}';

  /// Keys, codes and long tokens are dropped; so are folder names under the phone's user storage (they can hold a name).
  static String scrub(String s) => TeamLinkLog.scrub(s)
      .replaceAllMapped(RegExp(r'/(storage|sdcard|data/user|data/data|home)/[^\s,;)\]]*'), (m) {
        final p = m.group(0)!;
        final i = p.lastIndexOf('/');
        final name = p.substring(i + 1);
        return '<path>/${name.length > 40 ? '${name.substring(0, 40)}…' : name}';
      });

  /// One line: `[tag] message`.
  static void add(String tag, String msg, {DateTime? at}) {
    lines.add('${_stamp(at ?? DateTime.now())} [$tag] ${scrub(msg.replaceAll('\n', ' '))}');
    if (lines.length > max) lines.removeRange(0, lines.length - max);
  }

  /// An error with its type, text and the first lines of the stack. Written to disk straight away (the app may be about to close).
  static Future<void> error(String tag, Object e, StackTrace? st, {String where = ''}) async {
    add(tag, 'ERROR${where.isEmpty ? '' : ' in "$where"'}: ${e.runtimeType}: $e${st == null ? '' : ' | ${st.toString().split('\n').where((l) => l.trim().isNotEmpty).take(6).join(' / ')}'}');
    await persist();
  }

  static bool _crashOn = false;
  static String _lastCrash = '';
  static DateTime _lastCrashAt = DateTime.fromMillisecondsSinceEpoch(0);
  /// v2.39.2: anything that escapes (a framework error or an exception nobody caught) is written to the debug log at once, with its
  /// stack, so a freeze or crash leaves a trace. The same error repeating in a loop is written once a second, not thousands of times.
  /// Also notes when the app goes to the background and back, and when the screen size changes (folding a Fold).
  static void installCrashLog() {
    if (_crashOn || kIsWeb) return;
    _crashOn = true;
    void note(Object e, StackTrace? st, String where) {
      final key = '${e.runtimeType}:$e';
      final now = DateTime.now();
      if (key == _lastCrash && now.difference(_lastCrashAt).inMilliseconds < 1000) return;
      _lastCrash = key; _lastCrashAt = now;
      unawaited(error('crash', e, st, where: where));
    }
    final prev = FlutterError.onError;
    FlutterError.onError = (d) { note(d.exception, d.stack, d.library ?? 'flutter'); if (prev != null) { prev(d); } else { FlutterError.presentError(d); } };
    PlatformDispatcher.instance.onError = (e, st) { note(e, st, 'uncaught'); return true; };
    WidgetsBinding.instance.addObserver(_LifeLog());
  }

  static Future<void> persist() async {
    final f = await file();
    if (f == null) return;
    try { await f.writeAsString(lines.join('\n')); } catch (_) {}
  }

  static Future<void> load() async {
    final f = await file();
    if (f == null) return;
    try {
      if (await f.exists()) {
        lines..clear()..addAll((await f.readAsString()).split('\n').where((l) => l.isNotEmpty));
        if (lines.length > max) lines.removeRange(0, lines.length - max);
      }
    } catch (_) {}
  }

  static Future<void> clear() async { lines.clear(); await persist(); }

  /// The exported text: version, Android API, free storage, then the lines.
  static Future<String> exportText() async {
    var api = '?', maker = '', free = 'unknown', tmpFree = 'unknown';
    try { final st = await TlPlatform.status(); api = '${st.sdk}'; maker = st.maker; } catch (_) {}
    try {
      final d = await getApplicationDocumentsDirectory();
      final f = await freeSpaceAt(d.path);
      if (f >= 0) free = humanBytes(f);
      final t = await getTemporaryDirectory();
      final g = await freeSpaceAt(t.path);
      if (g >= 0) tmpFree = humanBytes(g);
    } catch (_) {}
    return [
      'Black Book app debug log',
      'app $appVersion · Android API $api · ${maker.isEmpty ? 'unknown maker' : maker}',
      'free storage (app files) $free · (cache) $tmpFree',
      'Times are phone time. No names, jobs, photos, keys or vault data are written; only steps, counts, sizes and error text.',
      '',
      ...lines,
    ].join('\n');
  }
}

/// The user taps Share log: the text goes to the share sheet and they choose where (nothing is sent automatically).
Future<void> exportAppLog(BuildContext? c) async {
  final t = DateTime.now();
  final name = 'blackbook-applog-${t.year}${AppLog._p2(t.month)}${AppLog._p2(t.day)}-${AppLog._p2(t.hour)}${AppLog._p2(t.minute)}.txt';
  await AppLog.persist();
  await shareDebugLog(name, await AppLog.exportText());
}


class _LifeLog with WidgetsBindingObserver {
  Size? _size;
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) { AppLog.add('app', 'lifecycle: ${state.name}'); if (state == AppLifecycleState.paused) unawaited(AppLog.persist()); }
  @override
  void didChangeMetrics() {
    try {
      final v = WidgetsBinding.instance.platformDispatcher.views.first;
      final sz = v.physicalSize / v.devicePixelRatio;
      if (_size == null || (sz.width - _size!.width).abs() > 1 || (sz.height - _size!.height).abs() > 1) { _size = sz; AppLog.add('app', 'screen size ${sz.width.round()}x${sz.height.round()}'); }
    } catch (_) {}
  }
}
