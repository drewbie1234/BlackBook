// v2.35.1 Join a team, step by step: permissions up front, scan the invite, then link with plain status
// (Looking for phones… Found X… Connecting… Waiting for Allow… Secured… Synced), visible errors with the fix,
// a timeout message and the Crew Link activity log.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'crewlink/link.dart';
import 'crew_link_switch.dart';
import 'ds.dart';
import 'emu_link.dart' show CableLink;
import 'hub.dart' show askText;
import 'team.dart';
import 'team_screen.dart' show joinFromCode, CrewScanScreen, teamColor;
import 'team_link.dart' show TlStatus, TlPlatform, TeamLinkLog, tlNearbyOnly, setNearbyOnly, ensureTeamLink;
import 'teamlink_test_screen.dart' show TeamLinkTestScreen, exportTeamLinkLog;

// ───────────── permissions ─────────────
class PermLine {
  final String key, label, why;
  final bool ok;
  final String fix;
  /// v2.37: false = a warning (Team Link works, less reliably).
  final bool required;
  /// v2.37: 'settings' (app permissions) or 'battery' (battery settings page); null = a switch in quick settings.
  final String? action;
  const PermLine(this.key, this.label, this.why, this.ok, this.fix, {this.required = true, this.action});
}

/// Test hook: replace to fake permission answers.
Future<List<PermLine>> Function({bool ask}) crewPermCheck = _realPerms;

/// v2.37: what Nearby needs on each Android version.
///  ≤ 11 (API 30): Location permission and Location switched on.
///  12 (API 31–32): Nearby devices (Bluetooth scan/advertise/connect) and Location, Location on.
///  13+ (API 33+): Nearby devices and Nearby Wi-Fi devices, and (v2.38.2) Location too.
/// v2.38.2: Location is needed on EVERY Android version. v2.37 left it out from Android 13 up, so it was never asked
/// for, and Google's Nearby service then refused to start discovery with status 8034
/// (MISSING_PERMISSION_ACCESS_COARSE_LOCATION) on every start, on Android 16 and 17 alike. Approximate is enough.
/// Plus Bluetooth on, Wi-Fi on (warning) and battery optimisation (warning, with a link to the battery page).
List<PermLine> permLinesFor(TlStatus st, {required bool scan, required bool adv, required bool con, required bool wifiPerm, required bool fineLoc, required bool btOn}) {
  final api = st.sdk;
  final bt12 = scan && adv && con;
  final old = api <= 30 ? 'Android 11 and older' : api <= 32 ? 'Android 12' : 'Android 13 and newer';
  return [
    if (api >= 31) PermLine('perm_nearby', 'Nearby devices', 'Finds and connects to team phones over Bluetooth', bt12, 'Allow "Nearby devices" for Black Book (Settings › Apps › Black Book › Permissions › Nearby devices › Allow)', action: 'settings'),
    if (api >= 33) PermLine('perm_wifi', 'Nearby Wi-Fi devices', 'Fast transfer between the two phones', wifiPerm, 'Allow "Nearby devices" for Black Book', action: 'settings'),
    PermLine('perm_location', 'Location', '$old: Google\'s Nearby service will not look for phones without it (approximate is enough; nothing is tracked)', fineLoc,
        'Settings › Apps › Black Book › Permissions › Location › Allow (Approximate is fine)', action: 'settings'),
    PermLine('perm_loc_on', 'Location is on', 'Nearby only finds phones with the Location switch on', st.locationOn, 'Turn on Location in quick settings', required: api <= 32),
    PermLine('perm_bt_on', 'Bluetooth is on', 'Nearby uses Bluetooth to find phones', btOn, 'Turn on Bluetooth in quick settings'),
    PermLine('perm_battery', 'Battery not restricted', st.samsung ? 'Samsung can put Black Book to sleep and stop Team Link' : 'Battery saving can stop Team Link in the background', st.batteryFree && !st.powerSave,
        st.samsung ? 'Battery › Black Book › Unrestricted, and take it off "Sleeping apps"' : 'Battery › Black Book › Unrestricted (or Don\'t optimise)', required: false, action: 'battery'),
  ];
}

/// v2.38.2: permission states straight from Android (`checkSelfPermission`), one by one, for the fix and the debug log.
/// permission_handler reports Location as granted only when BOTH precise and approximate are, so an "Approximate" grant
/// looked like a refusal.
Future<Map<String, bool>> nativePerms() async {
  final m = await TlPlatform.perms();
  return m;
}

Future<List<PermLine>> _realPerms({bool ask = true}) async {
  bool good(PermissionStatus s) => s.isGranted || s.isLimited;
  Future<PermissionStatus> st(Permission p) async { try { return ask ? await p.request() : await p.status; } catch (_) { return PermissionStatus.granted; } }
  final status = await TlPlatform.status();
  final api = status.sdk;
  final scan = api >= 31 ? await st(Permission.bluetoothScan) : PermissionStatus.granted, adv = api >= 31 ? await st(Permission.bluetoothAdvertise) : PermissionStatus.granted, con = api >= 31 ? await st(Permission.bluetoothConnect) : PermissionStatus.granted;
  final wifi = api >= 33 ? await st(Permission.nearbyWifiDevices) : PermissionStatus.granted;
  final loc = await st(Permission.locationWhenInUse);
  bool bt = true;
  try { bt = await Permission.bluetooth.serviceStatus.isEnabled; } catch (_) {}
  // The answer Android itself gives wins (approximate counts); permission_handler is the fallback when it is not there.
  final n = await nativePerms();
  bool pick(String k, PermissionStatus fallback) => n.containsKey(k) ? n[k]! : good(fallback);
  final locOk = n.containsKey('coarse') || n.containsKey('fine') ? (n['coarse'] == true || n['fine'] == true) : good(loc);
  return permLinesFor(status, scan: pick('scan', scan), adv: pick('advertise', adv), con: pick('connect', con), wifiPerm: pick('wifi', wifi), fineLoc: locOk, btOn: bt);
}

/// v2.37: Nearby can be used when every required line is fine.
bool permsReady(List<PermLine> l) => l.where((p) => p.required && p.key != 'perm_wifi_on').every((p) => p.ok);

// ───────────── live status ─────────────
enum JoinPhase { off, looking, found, connecting, waitingAllow, secured, synced, failed }

/// Plain status from the live link: what's happening now, and the fix if something went wrong.
(JoinPhase, String, String?) linkPhase(CrewLink? h, {DateTime? since}) {
  if (h == null || (!h.running && !h.napping)) return (JoinPhase.off, 'Team Link is off', null);
  final log = since == null ? h.log : h.log.where((e) => !e.at.isBefore(since)).toList();
  final last = log.isEmpty ? null : log.last;
  if (log.any((e) => e.kind == 'synced')) return (JoinPhase.synced, log.lastWhere((e) => e.kind == 'synced').text, null);
  if (h.sessions.any((s) => s.state == SessionState.open)) return (JoinPhase.secured, 'Secured. Syncing…', null);
  // v2.37.2: the one live link decides. An older error (e.g. a Wi-Fi timeout) never hides a handshake still running.
  final live = h.sessions.where((s) => s.state != SessionState.closed).toList();
  if (live.any((s) => s.state == SessionState.confirm)) return (JoinPhase.waitingAllow, 'Check the code on both phones', null);
  if (live.isNotEmpty) return (JoinPhase.connecting, 'Connecting with ${live.first.peerName.isEmpty ? 'phone' : live.first.peerName}…', null);
  if (h.joinBusy) return (JoinPhase.connecting, 'Connecting…', null);
  if (last?.kind == 'error') return (JoinPhase.failed, last!.text, last.fix);
  if (h.peers.isNotEmpty) return (JoinPhase.found, 'Found ${h.peers.values.map((p) => p.name).toSet().join(', ')}', null);
  return (JoinPhase.looking, 'Looking for phones…', null);
}

/// After [after] with no phone found, a plain timeout message with what to check.
const kLinkTimeout = Duration(seconds: 45);
String timeoutText(TeamStore s) => s.joining != null
    ? "No phone found yet. Check: the admin has Team Link on with Black Book open; both phones are close with Bluetooth on (or on the same Wi-Fi); the invite isn't older than 15 minutes."
    : "No phone found yet. Check: the other phone has Team Link on with Black Book open, you are both in the same team (scan their invite first), Bluetooth is on (or the same Wi-Fi).";

// ───────────── activity log ─────────────
Future<void> crewLinkLogPanel(BuildContext c) {
  TeamLinkLog.watchErrors();
  return showPanel(
    context: c,
    useRootNavigator: true,
    size: PanelSize.full,
    title: 'Team Link activity',
    // v2.37: the two-phone test and the debug log export (the user picks where it goes)
    footer: (x) => Row(children: [
          Expanded(child: SecondaryButton('Export debug log', key: const Key('tl_export'), icon: Icons.ios_share, onPressed: () => exportTeamLinkLog(x))),
          const SizedBox(width: Space.s),
          Expanded(child: PrimaryButton('Test with a phone', key: const Key('tl_open_test'), icon: Icons.network_check, onPressed: () { Navigator.pop(x); Navigator.of(c, rootNavigator: true).push(MaterialPageRoute(builder: (_) => const TeamLinkTestScreen())); })),
        ]),
    builder: (x) => const TeamLinkLogView());
}

/// v2.38.3: the activity list. Every row has its own key and is built defensively, so one odd entry (or a burst of new
/// events) can never blank the page; anything that does go wrong is written to the debug log.
class TeamLinkLogView extends StatelessWidget {
  const TeamLinkLogView({super.key});
  static String _hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';
  static String _clip(Object? v, int n) { final t = '${v ?? ''}'.replaceAll(RegExp(r'[\u0000-\u0008\u000B\u000C\u000E-\u001F]'), ' '); return t.length > n ? '${t.substring(0, n)}…' : t; }
  static IconData icon(String k) => switch (k) { 'error' => Icons.error_outline, 'found' => Icons.radar, 'secured' => Icons.lock, 'synced' => Icons.sync, 'transfer' => Icons.swap_horiz, 'joined' => Icons.how_to_reg, _ => Icons.info_outline };
  static Color color(BuildContext c, String k) => switch (k) { 'error' => AppColors.danger, 'secured' || 'synced' || 'joined' => const Color(0xFF81C784), 'found' || 'transfer' => teamColor, _ => Theme.of(c).colorScheme.onSurfaceVariant };

  /// One row. Never throws: a bad entry becomes a plain "unreadable entry" line.
  static Widget row(BuildContext c, LinkEvent? e, int index) {
    try {
      if (e == null) return ListTile(key: ValueKey('cl_log_bad_$index'), dense: true, leading: const Icon(Icons.help_outline), title: const Text('(unreadable entry)'));
      final kind = _clip(e.kind, 20), fix = e.fix == null || e.fix!.isEmpty ? null : _clip(e.fix, 400);
      return ListTile(key: ValueKey('cl_log_${e.id}'), dense: true, leading: Icon(icon(kind), color: color(c, kind)),
          title: Text(_clip(e.text, 400)), subtitle: Text([_hm(e.at), ?fix].join(' · ')));
    } catch (err, st) {
      TeamLinkLog.add('error activity row $index: $err ${'$st'.split('\n').first}');
      return ListTile(key: ValueKey('cl_log_bad_$index'), dense: true, leading: const Icon(Icons.help_outline), title: const Text('(unreadable entry)'));
    }
  }

  @override
  Widget build(BuildContext x) => ListenableBuilder(
      listenable: crewLinkListenable(),
      builder: (x, _) {
        List<LinkEvent?> l;
        try { l = [...(CableLink.i.hub?.log.reversed ?? const <LinkEvent>[])]; } catch (err) { TeamLinkLog.add('error activity list: $err'); l = const []; }
        if (l.isEmpty) return const EmptyState('Nothing yet. Turn on Team Link to start.', icon: Icons.history);
        return ListView.builder(
            key: const Key('cl_log'),
            itemCount: l.length,
            findChildIndexCallback: (k) {
              if (k is ValueKey<String>) { final i = l.indexWhere((e) => e != null && k.value == 'cl_log_${e.id}'); return i < 0 ? null : i; }
              return null;
            },
            itemBuilder: (c, i) => row(c, i < l.length ? l[i] : null, i));
      });
}

// ───────────── wizard ─────────────
Future<void> joinWizard(BuildContext c) => Navigator.of(c).push(MaterialPageRoute(builder: (_) => const JoinWizard()));

class JoinWizard extends StatefulWidget {
  /// Tests: start at this step.
  final int step;
  const JoinWizard({super.key, this.step = 0});
  @override
  State<JoinWizard> createState() => _JWState();
}

class _JWState extends State<JoinWizard> {
  late int step = widget.step;
  List<PermLine>? perms;
  DateTime? linkStart;
  Timer? _tick;
  bool timedOut = false;

  @override
  void initState() {
    super.initState();
    TeamStore.i.addListener(_ch);
    crewLinkListenable().addListener(_ch);
    if (TeamStore.i.joining != null && step == 0) step = 1;
    // v2.37: keep searching and keep the screen on while this screen is open
    CableLink.i.hub?.keepAwake++;
    _awake = CableLink.i.hub;
    TlPlatform.screenOn(true);
  }
  CrewLink? _awake;
  final _at = <JoinPhase, DateTime>{};
  @override
  void dispose() { _tick?.cancel(); TeamStore.i.removeListener(_ch); crewLinkListenable().removeListener(_ch); if (_awake != null) _awake!.keepAwake--; TlPlatform.screenOn(false); super.dispose(); }
  void _ch() {
    if (_awake == null && CableLink.i.hub != null) { _awake = CableLink.i.hub; _awake!.keepAwake++; }
    if (mounted) setState(() {});
  }

  Future<void> _perms() async { final p = await crewPermCheck(ask: true); if (mounted) setState(() => perms = p); }

  Future<void> _scan() async {
    final r = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const CrewScanScreen()));
    if (r != null && mounted) await joinFromCode(context, r);
  }
  Future<void> _paste() async {
    final r = await askText(context, 'Paste an invite', hint: 'BBINV2:…', ok: 'Use');
    if (r != null && mounted) await joinFromCode(context, r);
  }

  Future<void> _link() async {
    setState(() { linkStart = DateTime.now(); timedOut = false; });
    if (crewLinkState() == LinkState.off) await turnOnCrewLink(context);
    _tick?.cancel();
    _tick = Timer(kLinkTimeout, () { if (mounted && (CableLink.i.hub?.peers.isEmpty ?? true)) setState(() => timedOut = true); });
  }

  Widget _stepHead(int i, String t, String sub) {
    final done = step > i, now = step == i;
    return ListTile(
        key: Key('jw_head_$i'),
        leading: CircleAvatar(backgroundColor: done ? const Color(0xFF81C784) : now ? teamColor : Theme.of(context).colorScheme.surfaceContainerHighest, child: done ? const Icon(Icons.check, color: Colors.white) : Text('${i + 1}', style: const TextStyle(fontWeight: FontWeight.w800))),
        title: Text(t, style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text(sub),
        onTap: done ? () => setState(() => step = i) : null);
  }

  @override
  Widget build(BuildContext c) {
    final s = TeamStore.i;
    final inv = s.joining;
    final (phase, text, fix) = linkPhase(CableLink.i.hub, since: linkStart);
    final allOk = perms != null && permsReady(perms!);
    if (linkStart != null) { for (final p in JoinPhase.values) { if (p != JoinPhase.failed && phase.index >= p.index) _at.putIfAbsent(p, DateTime.now); } }
    final done = phase == JoinPhase.synced && inv == null;
    return Scaffold(
        appBar: AppBar(title: const Text('Join a team'), actions: [IconButton(key: const Key('jw_log'), tooltip: 'Team Link activity', icon: const Icon(Icons.history), onPressed: () => crewLinkLogPanel(c))]),
        body: ListView(key: const Key('join_wizard'), padding: const EdgeInsets.only(bottom: Space.xl), children: [
          _stepHead(0, 'Get your phone ready', 'Allow Nearby devices and Location, and turn on Bluetooth'),
          if (step == 0) Padding(padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.l, Space.m), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (perms == null) const Text('Black Book asks for these once. They are only used to find and talk to phones next to you; nothing goes online.'),
                for (final p in perms ?? const <PermLine>[])
                  ListTile(key: Key(p.key), contentPadding: EdgeInsets.zero, dense: true, leading: Icon(p.ok ? Icons.check_circle : Icons.error, color: p.ok ? const Color(0xFF81C784) : AppColors.danger), title: Text(p.label), subtitle: Text(p.ok ? p.why : p.fix)),
                const SizedBox(height: Space.s),
                if (perms != null && perms!.any((p) => p.action == 'battery' && !p.ok)) SecondaryButton('Open battery settings', key: const Key('jw_battery'), icon: Icons.battery_alert, onPressed: () => TlPlatform.openBattery()),
                if (perms != null && !allOk) SecondaryButton('Open app settings', key: const Key('jw_settings'), icon: Icons.settings, onPressed: () => openAppSettings()),
                const SizedBox(height: Space.s),
                PrimaryButton(perms == null ? 'Allow permissions' : allOk ? 'Next' : 'Check again', key: const Key('jw_perms'), icon: perms == null ? Icons.verified_user : allOk ? Icons.arrow_forward : Icons.refresh, onPressed: () async {
                  if (allOk) { setState(() => step = 1); } else { await _perms(); }
                }),
                ValueListenableBuilder<bool>(valueListenable: tlNearbyOnly, builder: (c, v, _) => SwitchListTile(key: const Key('jw_nearby_only'), contentPadding: EdgeInsets.zero, dense: true,
                    title: const Text('Use Nearby only'), subtitle: const Text('Joining always uses Nearby (Bluetooth), so Wi-Fi can be off. Turn this on to keep Wi-Fi out of later syncing too.'),
                    value: v, onChanged: (x) => setNearbyOnly(x))),
              ])),
          _stepHead(1, 'Scan the invite', inv == null ? "Ask a team admin for an invite QR (Team tab › Team › Invite someone)" : 'Invite for ${inv.teamName} ✓'),
          if (step == 1) Padding(padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.l, Space.m), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (inv != null) Text('Ready to join ${inv.teamName}. Invites last 15 minutes.', key: const Key('jw_invite_ok')) else ...[
                  PrimaryButton('Scan invite QR', key: const Key('jw_scan'), icon: Icons.qr_code_scanner, onPressed: _scan),
                  const SizedBox(height: Space.s),
                  SecondaryButton('Paste an invite', key: const Key('jw_paste'), icon: Icons.content_paste, onPressed: _paste),
                ],
                const SizedBox(height: Space.s),
                if (inv != null) PrimaryButton('Next', key: const Key('jw_next1'), icon: Icons.arrow_forward, onPressed: () => setState(() => step = 2)),
              ])),
          _stepHead(2, 'Link the two phones', 'Keep them close. The admin taps Allow on their phone'),
          if (step == 2) Padding(padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.l, Space.m), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Card(
                    key: const Key('jw_status'),
                    child: ListTile(
                        leading: phase == JoinPhase.failed ? const Icon(Icons.error, color: AppColors.danger) : phase == JoinPhase.synced ? const Icon(Icons.check_circle, color: Color(0xFF81C784)) : phase == JoinPhase.off ? const Icon(Icons.link_off) : const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3)),
                        title: Text(done ? "You're in ${s.teamName}" : timedOut && phase == JoinPhase.looking ? 'No phone found yet' : text, key: const Key('jw_status_text')),
                        subtitle: fix != null ? Text(fix, key: const Key('jw_fix')) : timedOut && phase == JoinPhase.looking ? Text(timeoutText(s), key: const Key('jw_timeout')) : null)),
                const SizedBox(height: Space.s),
                for (final (p, l) in const [(JoinPhase.looking, 'Looking for phones'), (JoinPhase.found, 'Found the admin\'s phone'), (JoinPhase.connecting, 'Connecting'), (JoinPhase.waitingAllow, 'Admin taps Allow'), (JoinPhase.secured, 'Secured'), (JoinPhase.synced, 'Synced')])
                  Row(key: Key('jw_step_${p.name}'), children: [Icon(phase.index >= p.index && phase != JoinPhase.failed ? Icons.check : Icons.radio_button_unchecked, size: 16, color: phase.index >= p.index && phase != JoinPhase.failed ? const Color(0xFF81C784) : null), const SizedBox(width: 8), Expanded(child: Text(l)),
                    if (_at[p] != null && linkStart != null) Text('${_at[p]!.difference(linkStart!).inSeconds} s', style: const TextStyle(fontSize: 12))]),
                const SizedBox(height: Space.m),
                if (done) PrimaryButton('Done', key: const Key('jw_done'), icon: Icons.check, onPressed: () => Navigator.pop(c))
                // v2.37: one Retry. It forgets the backoff and searches again; no off/on dance.
                else PrimaryButton(phase == JoinPhase.off ? 'Turn on Team Link' : 'Retry', key: const Key('jw_link'), icon: phase == JoinPhase.off ? Icons.link : Icons.refresh, onPressed: () async {
                  final h = CableLink.i.hub;
                  _at.clear();
                  if (phase != JoinPhase.off && h != null) {
                    setState(() { linkStart = DateTime.now(); timedOut = false; });
                    // Retry also recovers a Nearby transport omitted by an
                    // earlier permission denial or disabled Bluetooth switch.
                    final ready = await ensureTeamLink(c);
                    await ready?.retryNow();
                    return;
                  }
                  if (mounted) await _link();
                }),
                TextButton.icon(key: const Key('jw_log2'), onPressed: () => crewLinkLogPanel(c), icon: const Icon(Icons.history, size: 18), label: const Text('Show Team Link activity')),
              ])),
        ]));
  }
}
