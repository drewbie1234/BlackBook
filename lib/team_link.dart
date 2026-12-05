// v2.37 Team Link, one owner. The hub used to be built inside the Duel screen; now it is made and started here and
// every screen (Team, Join, Duel, Arcade, file share) only listens to it.
// Also here: the Android checks (version, switches, battery), the debug log the user can export, and the
// 'diag' channel used by the two-phone test. Nothing here sends anything by itself.
import 'dart:async';
import 'dart:io' show File;
import 'dart:math' as math;
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'ds.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import 'crewlink/link.dart';
import 'crewlink/sync.dart';
import 'crewlink/transport_lan.dart';
import 'crewlink/transport_nearby.dart';
import 'duel.dart' show DuelLink;
import 'emu_link.dart' show CableLink;
import 'free.dart' show registerExtraChannels;
import 'main.dart' show rootNavKey;
import 'crew_join.dart' show crewPermCheck, permsReady;
import 'nearby_fix.dart';
import 'incoming_offers.dart';
import 'share_bundle.dart' show appVersion;
import 'team.dart';
import 'team_screen.dart' show crewConfirm, crewLinkPerms;
import 'crew_link_switch.dart' show crewLinkTick;

// ───────────── Android checks ─────────────
class TlStatus {
  final int sdk;
  final String maker;
  final bool batteryFree, wifiOn, locationOn, powerSave;
  const TlStatus({this.sdk = 34, this.maker = '', this.batteryFree = true, this.wifiOn = true, this.locationOn = true, this.powerSave = false});
  bool get samsung => maker.toLowerCase().contains('samsung');
}

class TlPlatform {
  static const _ch = MethodChannel('fixit/teamlink');
  /// Test seam.
  static Future<TlStatus> Function() status = () async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return const TlStatus();
    try {
      final m = await _ch.invokeMapMethod<String, dynamic>('status') ?? {};
      return TlStatus(sdk: (m['sdk'] as num?)?.toInt() ?? 34, maker: '${m['maker'] ?? ''}', batteryFree: m['batteryFree'] != false, wifiOn: m['wifiOn'] != false, locationOn: m['locationOn'] != false, powerSave: m['powerSave'] == true);
    } catch (_) { return const TlStatus(); }
  };
  /// v2.38.2: each Nearby permission as Android reports it (keys scan, advertise, connect, wifi, coarse, fine). Test seam.
  static Future<Map<String, bool>> Function() perms = () async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return const <String, bool>{};
    try {
      final m = await _ch.invokeMapMethod<String, dynamic>('perms') ?? {};
      return {for (final e in m.entries) e.key: e.value == true};
    } catch (_) { return const <String, bool>{}; }
  };
  /// v2.38.2: keep the app and the Wi-Fi radio awake while a team link is open (an Android foreground service). Test seam.
  static Future<void> Function(bool on, String who) hold = (on, who) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try { await _ch.invokeMethod('hold', {'on': on, 'who': who}); } catch (_) {}
  };
  /// v2.38.3: a notification that opens the app (an incoming offer while Black Book is in the background).
  static Future<void> notify(String title, String text, int id) async { if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) { try { await _ch.invokeMethod('notify', {'title': title, 'text': text, 'id': id}); } catch (_) {} } }
  /// v2.38.4: an ongoing progress notification (a file arriving while Black Book is in the background).
  static Future<void> progress(int id, String title, String text, int max, int value) async { if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) { try { await _ch.invokeMethod('progress', {'id': id, 'title': title, 'text': text, 'max': max, 'value': value}); } catch (_) {} } }
  static Future<void> cancelNotify(int id) async { if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) { try { await _ch.invokeMethod('cancelNotify', {'id': id}); } catch (_) {} } }
  static Future<void> multicast(bool on) async { if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) { try { await _ch.invokeMethod('multicast', {'on': on}); } catch (_) {} } }
  static Future<void> openBattery() async { try { await _ch.invokeMethod('battery'); } catch (_) {} }
  static Future<void> screenOn(bool on) async { if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) { try { await _ch.invokeMethod('screenOn', {'on': on}); } catch (_) {} } }
}

// ───────────── debug log ─────────────
/// Ring of the last 2,000 Team Link lines, kept on this phone. Names are shortened to initials; keys, codes, invite
/// secrets and team data are never written. The user exports it (share sheet); nothing is sent automatically.
class TeamLinkLog {
  static const max = 2000;
  static final lines = <String>[];
  static Timer? _save;
  static Future<File?> Function() file = () async {
    if (kIsWeb) return null;
    try { return File('${(await getApplicationSupportDirectory()).path}/teamlink_debug.log'); } catch (_) { return null; }
  };
  static String _ts(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}.${t.millisecond.toString().padLeft(3, '0')}';
  static String _day(DateTime t) => '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
  /// Anything that looks like a secret is dropped from the line (belt and braces: the link never logs them).
  static String scrub(String s) => s
      .replaceAll(RegExp(r'BBINV2:[A-Za-z0-9_\-=+/]+'), 'BBINV2:<hidden>')
      .replaceAll(RegExp(r'BBTEAM1:[A-Za-z0-9_\-=+/]+'), 'BBTEAM1:<hidden>')
      // v2.38.2: not a status name such as MISSING_PERMISSION_ACCESS_COARSE_LOCATION (v2.38.1 hid it, and with it the cause of 8034)
      .replaceAllMapped(RegExp(r'[A-Za-z0-9+/_\-]{32,}={0,2}'), (m) => RegExp(r'^[A-Z]+(_[A-Z]+)+$').hasMatch(m.group(0)!) ? m.group(0)! : '<hidden>')
      .replaceAll(RegExp(r'\b\d{4}\b(?=\D*code)', caseSensitive: false), '####');
  static void add(String line, {DateTime? at}) {
    final t = at ?? DateTime.now();
    lines.add('${_day(t)} ${_ts(t)} ${scrub(line)}');
    if (lines.length > max) lines.removeRange(0, lines.length - max);
    _save?.cancel();
    _save = Timer(const Duration(seconds: 2), persist);
  }
  static Future<void> persist() async { final f = await file(); if (f == null) return; try { await f.writeAsString(lines.join('\n')); } catch (_) {} }
  static Future<void> load() async {
    final f = await file();
    if (f == null) return;
    try { if (await f.exists()) { lines..clear()..addAll((await f.readAsString()).split('\n').where((l) => l.isNotEmpty)); if (lines.length > max) lines.removeRange(0, lines.length - max); } } catch (_) {}
  }
  static void clear() { lines.clear(); persist(); }
  static FlutterExceptionHandler? _mine;
  /// v2.38.3: write any Flutter build / layout error to this log (the usual cause of a grey screen in a release build),
  /// then hand it to whatever handled errors before.
  static void watchErrors() {
    if (_mine != null && identical(FlutterError.onError, _mine)) return;
    final prev = FlutterError.onError;
    FlutterError.onError = _mine = (d) {
      try { add('error screen: ${d.exceptionAsString().replaceAll('\n', ' ')} in ${d.context?.toDescription() ?? 'unknown'} | ${d.stack.toString().split('\n').take(3).join(' / ')}'); } catch (_) {}
      if (prev != null) { prev(d); } else { FlutterError.presentError(d); }
    };
  }
  /// The text of an export: a header (app version, Android version, switches) and the lines.
  static Future<String> exportText() async {
    final st = await TlPlatform.status();
    final h = CableLink.i.hub;
    return [
      'Black Book Team Link debug log',
      'app $appVersion · Android API ${st.sdk} · ${st.maker.isEmpty ? 'unknown maker' : st.maker}',
      'wifi=${st.wifiOn} location=${st.locationOn} batteryOptimised=${!st.batteryFree} powerSave=${st.powerSave}',
      'permissions: ${permsText(await TlPlatform.perms())}',
      'link running=${h?.running ?? false} napping=${h?.napping ?? false} sessions=${h?.sessions.length ?? 0} peers=${h?.peers.length ?? 0}',
      'Times are Europe/London phone time. Names are initials. No keys, codes or team data.',
      '',
      ...lines,
    ].join('\n');
  }
}

/// "scan=yes advertise=yes … coarse=NO" (or "unknown" off Android), for the debug log.
String permsText(Map<String, bool> m) => m.isEmpty ? 'unknown' : [for (final e in m.entries) '${e.key}=${e.value ? 'yes' : 'NO'}'].join(' ');

// ───────────── two-phone test channel ─────────────
/// 'diag': echoes random bytes so the test can time a round trip. Carries no team data.
class DiagChannel extends LinkChannel {
  static final i = DiagChannel();
  final _wait = <String, Completer<int>>{};
  @override
  String get name => 'diag';
  @override
  Future<void> onMessage(LinkSession s, LinkMessage m) async {
    if (m.type == 'echo') { await s.send(name, 'echoed', {'id': m.body['id'], 'd': m.body['d']}); }
    if (m.type == 'echoed') { final d = '${m.body['d'] ?? ''}'; _wait.remove('${m.body['id']}')?.complete(d.length); }
  }
  /// Round trip of [bytes] random bytes; returns milliseconds. Throws on timeout (the other phone may be older than v2.37).
  Future<int> roundTrip(LinkSession s, int bytes, {Duration timeout = const Duration(seconds: 20)}) async {
    final r = math.Random();
    final data = base64.encode(Uint8List.fromList(List.generate(bytes, (_) => r.nextInt(256))));
    final id = '${DateTime.now().microsecondsSinceEpoch}';
    final c = _wait[id] = Completer<int>();
    final sw = Stopwatch()..start();
    await s.send(name, 'echo', {'id': id, 'd': data});
    final got = await c.future.timeout(timeout, onTimeout: () { _wait.remove(id); throw TimeoutException('no echo'); });
    if (got != data.length) throw StateError('echo damaged');
    return sw.elapsedMilliseconds;
  }
}

// ───────────── the owner ─────────────
bool _wired = false;
void _wire() {
  if (_wired) return;
  _wired = true;
  TeamLinkLog.watchErrors();
  IncomingOffers.install();
  CrewLink.debugSink = (l) => TeamLinkLog.add(l);
  CrewLink.holdHook = (on, who) => unawaited(TlPlatform.hold(on, who));
  lanMulticastLock = TlPlatform.multicast;
  inviteHints = () => CableLink.i.hub?.reach ?? const [];
  unawaited(TeamLinkLog.load());
  // v2.38.2: coming back from Settings (where Nearby was just allowed): start Nearby on the running link.
  try {
    AppLifecycleListener(onResume: () async {
      final h = CableLink.i.hub;
      if (h == null || !h.running || (h.activeTransports.contains('nearby') && !h.failed.containsKey('nearby'))) return;
      try { if (permsReady(await crewPermCheck(ask: false))) await h.ensureTransport(teamLinkNearbyTransport()); } catch (_) {}
    });
  } catch (_) {}
}

/// v2.38.2: Nearby is not running because a permission is missing: show the one-tap fix (never blocks the caller).
void _offerFix(BuildContext context, {String? failure}) {
  if (nearbyFixOpen) return;
  final c = rootNavKey.currentContext ?? (context.mounted ? context : null);
  if (c == null || !c.mounted) return;
  unawaited(showNearbyFix(c, detail: nearbyFailureDetail(failure)).catchError((_) => false));
}

/// Test seam: production uses the Android Nearby transport.
LinkTransport Function() teamLinkNearbyTransport = NearbyTransport.new;
Future<CrewLink?>? _ensuring;

/// Make (once) and start Team Link with every channel on it. Permission prompts
/// can outlive a tap, so simultaneous callers share the same hub setup.
Future<CrewLink?> ensureTeamLink(BuildContext context) =>
    _ensuring ??= _ensureTeamLink(context).whenComplete(() => _ensuring = null);

Future<CrewLink?> _ensureTeamLink(BuildContext context) async {
  _wire();
  final cl = CableLink.i;
  if (cl.hub != null) {
    final hub = cl.hub!;
    if (!hub.channels.containsKey('duel')) DuelLink.i.useHub(hub);
    registerExtraChannels(hub);
    hub.register(DiagChannel.i);
    // A first start with Bluetooth off or Nearby denied may have made a
    // Wi-Fi-only hub. Add/retry Nearby on that same owner after the user fixes
    // permissions; replacing the hub would abandon its channels and sessions.
    if (!hub.activeTransports.contains('nearby') || hub.failed.containsKey('nearby')) {
      if (await crewLinkPerms()) {
        await hub.ensureTransport(teamLinkNearbyTransport());
      } else {
        hub.trace('nearby needs permissions: ${permsText(await TlPlatform.perms())}');
        _offerFix(context); // ignore: use_build_context_synchronously
      }
    }
    if (!hub.running && !hub.napping) await hub.start();
    crewLinkTick.value++;
    return hub;
  }
  if (!CrewLinkService.supported) return null;
  final nearby = await crewLinkPerms();
  final permNote = permsText(await TlPlatform.perms());
  final hub = CrewLinkService.build(transports: [if (nearby) teamLinkNearbyTransport(), LanTransport()], store: TeamStore.i,
      // v2.35.1: ask on the app's root navigator (the page that turned Team Link on may have closed)
      confirm: (s, code) async { final x = rootNavKey.currentContext ?? (context.mounted ? context : null); return x != null && x.mounted && await crewConfirm(x, s.peerName, code, s); });
  hub.autoConnect = true;
  hub.nearbyOnly = await loadNearbyOnly();
  hub.onJoined = showJoinedCard;
  cl.useHub(hub);
  DuelLink.i.useHub(hub);
  registerExtraChannels(hub);
  hub.register(DiagChannel.i);
  hub.trace('permissions at start: $permNote');
  unawaited(IncomingOffers.askNotifyPermission());
  await hub.start();
  crewLinkTick.value++;
  // v2.38.2: Nearby could not start for want of a permission (or was left out): show the one-tap fix.
  final fixNeeded = !nearby || nearbyFailureNeedsFix(hub.failed['nearby']);
  if (!nearby) hub.trace('nearby left out: permissions missing');
  if (fixNeeded && context.mounted) _offerFix(context, failure: hub.failed['nearby']);
  return hub;
}

/// v2.37.1: a clear "joined" card on both phones (joiner: "You joined Team Yellow"; admin: "Sam joined the team").
void showJoinedCard(String text) {
  final c = rootNavKey.currentContext;
  if (c == null || !c.mounted) return;
  showPanel(context: c, useRootNavigator: true, size: PanelSize.mini, title: 'Joined',
      builder: (d) => Padding(key: const Key('joined_card'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.check_circle, size: 64, color: Color(0xFF3FB950)),
            const SizedBox(height: Space.s),
            Text(text, key: const Key('joined_text'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: Space.xs),
            const Text('Team lists, scores and trackers sync when the phones are near each other.', textAlign: TextAlign.center),
            const SizedBox(height: Space.m),
            PrimaryButton('Done', key: const Key('joined_done'), icon: Icons.check, onPressed: () => Navigator.pop(d)),
          ])));
}

/// v2.37.2 "Use Nearby only": no Wi-Fi links at all (joining is always Nearby only).
final tlNearbyOnly = ValueNotifier<bool>(false);
Future<bool> loadNearbyOnly() async { try { tlNearbyOnly.value = (await SharedPreferences.getInstance()).getBool('tl_nearby_only') ?? false; } catch (_) {} return tlNearbyOnly.value; }
Future<void> setNearbyOnly(bool v) async {
  tlNearbyOnly.value = v;
  try { await (await SharedPreferences.getInstance()).setBool('tl_nearby_only', v); } catch (_) {}
  final h = CableLink.i.hub;
  if (h == null) return;
  h.nearbyOnly = v;
  h.note('info', v ? 'Using Nearby only (no Wi-Fi)' : 'Using Nearby and Wi-Fi');
  if (h.running) await h.retryNow();
}
