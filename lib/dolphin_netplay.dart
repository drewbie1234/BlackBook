// v2.30 Challenge via Dolphin netplay (GameCube / Wii). Dolphin 2609 (24 Sep 2026) added Android NetPlay
// (dolphin-emu/dolphin PR #14647: NetplaySetupActivity, NetplayActivity). Those activities aren't exported, so no
// other app can start them or fill them in. Black Book does the rest over Crew Link: the invite, a check that both
// phones have the same game (SHA-1 compared; the file never goes) and a recent enough Dolphin, the host's local IP
// and port, then opens Dolphin on both phones with the exact steps on screen, and "Who won?" (both agree) after.
import 'dart:typed_data';
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'crewlink/link.dart';
import 'ds.dart';
import 'emu_link.dart' show CableLink;
import 'emu_store.dart' show titleOf;
import 'ext_emu.dart';
import 'file_share.dart' show pickLinked;
import 'library.dart';
import 'versus.dart' show linkedWhoWon;
import 'hub.dart' show askText, confirm;
import 'netplay_ini.dart';
import 'crew_link_switch.dart' show needCrewLink;
import 'presets.dart' show dolphinTreeFor, kDolphinIni, dolphinFail;
import 'team.dart' show TeamStore;
import 'whatsapp.dart' show openWhatsApp;

const kDolphinNetplayMin = 2609;
const kDolphinPort = 2626; // Dolphin's default NetPlay HostPort / ConnectPort

/// "2609", "2609a", "5.0-2609", "2609-12-gabc" → 2609. Null if it doesn't look like a Dolphin release number.
int? dolphinBuild(String? v) {
  if (v == null) return null;
  final m = RegExp(r'(?:^|[^0-9])(2[0-9]{3})(?:[a-z]|[^0-9]|$)').firstMatch(v);
  return m == null ? null : int.parse(m.group(1)!);
}

/// Plain warnings about the two Dolphins (empty = fine).
List<String> versionWarnings(String? mine, String? theirs, String peer) {
  final a = dolphinBuild(mine), b = dolphinBuild(theirs);
  return [
    if (a == null) 'Your Dolphin version couldn\'t be read (${mine ?? 'not found'}). Netplay needs Dolphin $kDolphinNetplayMin or newer.'
    else if (a < kDolphinNetplayMin) 'Your Dolphin is $mine. Netplay needs $kDolphinNetplayMin or newer: update it from Get app.',
    if (b != null && b < kDolphinNetplayMin) '$peer\'s Dolphin is $theirs. They need $kDolphinNetplayMin or newer.',
    if (a != null && b != null && mine != theirs) 'Different Dolphin versions ($mine and $theirs). Netplay usually needs the same version on both.',
  ];
}

/// Pick the local IPv4 address the other phone can reach (Wi-Fi or hotspot), not mobile data.
String? pickLocalIp(List<String> ips) {
  bool private(String ip) => ip.startsWith('192.168.') || ip.startsWith('10.') || RegExp(r'^172\.(1[6-9]|2[0-9]|3[01])\.').hasMatch(ip);
  return ips.where(private).where((ip) => !ip.startsWith('10.0.2.')).firstOrNull ?? ips.where(private).firstOrNull;
}
Future<String?> localIp() async {
  try { return pickLocalIp([for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) for (final a in i.addresses) a.address]); } catch (_) { return null; }
}

/// Steps shown on each phone (Dolphin's own labels).
List<String> hostSteps(String game, String ip, int port, {bool internet = false}) => [
  'In Dolphin, tap ⋮ (top right) › Netplay › Host. Black Book has already filled in your name and settings.',
  internet ? 'Connection type: Traversal server. Copy the host code Dolphin shows and send it from Black Book (Game night › Send host code).' : 'Connection type: Direct connection (already set).',
  'Port $port. Game: $game.',
  'When your team mate is in the player list, tap Start.',
  'Come back to Black Book when you\'ve finished to say who won. (Your address: $ip)',
];
List<String> joinSteps(String ip, int port, {String hostCode = ''}) => [
  'In Dolphin, tap ⋮ (top right) › Netplay › Connect.',
  hostCode.isNotEmpty ? 'Black Book has filled in the host code ($hostCode).' : 'Black Book has filled in the address ($ip, port $port).',
  'Tap Connect and wait for the host to start.',
  'Come back to Black Book when you\'ve finished to say who won.',
];

class NetplayInvite {
  final LinkSession s;
  final String game, sha, ver, ip;
  final int port;
  /// v2.33: host code (internet / traversal) and the host's Dual Core setting.
  final String hostCode;
  final bool hostDualCore;
  NetplayInvite(this.s, this.game, this.sha, this.ver, this.ip, this.port, {this.hostCode = '', this.hostDualCore = false});
}

class DolphinNetplay extends ChangeNotifier implements LinkChannel {
  @override
  Future<void> onBulk(LinkSession s, Uint8List data) async {}
  static final i = DolphinNetplay();
  @override
  String get name => 'dnp';
  CrewLink? hub;
  final invites = <NetplayInvite>[];
  final _answers = <String, Completer<Map>>{};
  /// The match in progress: who, which game. Set when Dolphin is opened; "Who won?" when Black Book comes back.
  ({LinkSession s, String game})? active;
  /// v2.33: hosting over the internet, waiting for the host code.
  ({ExtGame game, String pkg, bool dualCore})? hosting;
  void setHosting(({ExtGame game, String pkg, bool dualCore})? h) { hosting = h; notifyListeners(); }
  /// Test hooks.
  Future<String?> Function(String pkg) version = (p) => ExtHost.ch.invokeMethod<String>('version', {'pkg': p});
  Future<String?> Function(String uri) hash = (u) => ExtHost.ch.invokeMethod<String>('hash', {'uri': u});
  Future<String?> Function() ip = localIp;
  void useHub(CrewLink h) { if (h.channels.containsKey(name)) return; hub = h; h.register(this); }

  Future<String?> shaOf(ExtGame g) async {
    if (g.sha != null) return g.sha;
    g.sha = await hash(g.uri);
    if (g.sha != null) await ExtStore.i.save();
    return g.sha;
  }

  /// Find my copy of the game by hash: same size first, so only likely candidates are read.
  Future<ExtGame?> mine(String sha, {List<ExtGame>? games}) async {
    final l = (games ?? ExtStore.i.games).where((g) => g.app == 'dolphin').toList();
    for (final g in l.where((g) => g.sha == sha)) { return g; }
    for (final g in l.where((g) => g.sha == null)) { if (await shaOf(g) == sha) return g; }
    return null;
  }

  /// Host: send the invite and wait for the answer: {ok, ver, why}.
  Future<Map> invite(LinkSession s, ExtGame g, String pkg, {Duration wait = const Duration(minutes: 2), String hostCode = '', bool dualCore = false}) async {
    final sha = await shaOf(g);
    if (sha == null) return {'ok': false, 'why': 'Couldn\'t read the game file'};
    final c = _answers[sha] = Completer<Map>();
    await s.send(name, 'inv', {'g': titleOf(g.name), 'h': sha, 'v': await version(pkg) ?? '', 'ip': await ip() ?? '', 'p': kDolphinPort, if (hostCode.isNotEmpty) 'hc': hostCode, 'dc': dualCore});
    return c.future.timeout(wait, onTimeout: () { _answers.remove(sha); return {'ok': false, 'why': 'No answer'}; });
  }

  /// Guest: yes (if I have the game) or no.
  Future<void> answer(NetplayInvite v, bool ok, {String ver = '', String why = '', bool dualCore = false}) async {
    invites.remove(v); notifyListeners();
    await v.s.send(name, 'ans', {'h': v.sha, 'ok': ok, 'v': ver, 'why': why, 'dc': dualCore});
  }

  @override
  Future<void> onOpen(LinkSession s) async {}
  @override
  Future<void> onMessage(LinkSession s, LinkMessage m) async {
    if (m.type == 'inv') {
      invites.add(NetplayInvite(s, '${m.body['g']}', '${m.body['h']}', '${m.body['v']}', '${m.body['ip']}', (m.body['p'] as num? ?? kDolphinPort).toInt(), hostCode: '${m.body['hc'] ?? ''}', hostDualCore: m.body['dc'] == true));
      notifyListeners();
    } else if (m.type == 'ans') {
      _answers.remove('${m.body['h']}')?.complete(Map<String, dynamic>.from(m.body));
    }
  }
}

/// Opens Dolphin (its home screen: the netplay screens can't be opened from another app), then shows the steps.
Future<void> _openDolphinWithSteps(BuildContext c, String pkg, String title, List<String> steps, LinkSession? s, String game, {bool demo = false, bool openAnyway = false}) async {
  final go = await showPanel<bool>(context: c, title: title, builder: (d) => ListView(key: const Key('netplay_steps'), shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
        for (final (n, t) in steps.indexed) Padding(padding: const EdgeInsets.only(bottom: Space.s), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CircleAvatar(radius: 11, backgroundColor: AppColors.accent.withValues(alpha: .2), child: Text('${n + 1}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
          const SizedBox(width: Space.s),
          Expanded(child: SelectableText(t)),
        ])),
        const SizedBox(height: Space.s),
        FilledButton.icon(key: const Key('netplay_open'), onPressed: () => Navigator.pop(d, true), icon: const Icon(Icons.open_in_new, size: 18), label: const Text('Open Dolphin')),
      ]));
  if (go != true || demo || (s == null && !openAnyway)) return;
  if (s != null) {
    DolphinNetplay.i.active = (s: s, game: game);
    CableLink.i.session = s; // "Who won?" goes to this crew mate
  }
  final r = await ExtHost.open(pkg);
  if (r != 'ok' && c.mounted) snack(c, 'Couldn\'t open Dolphin');
}

/// Dev screenshots: the join steps.
Future<void> netplayStepsDemo(BuildContext c) => _openDolphinWithSteps(c, '', 'Join in Dolphin', joinSteps('192.168.1.40', kDolphinPort), null, 'Melee', demo: true);

/// Called by ExtLauncher when Black Book comes back to the front.
Future<bool> netplayResumed(BuildContext c) async {
  final a = DolphinNetplay.i.active;
  if (a == null) return false;
  DolphinNetplay.i.active = null;
  await linkedWhoWon(c, peer: a.s.peerName, game: '${a.game} (Dolphin netplay)');
  return true;
}

/// Host side: GameCube/Wii game ⋮ › Challenge via Dolphin netplay.
Future<void> challengeNetplay(BuildContext c, ExtGame g) async {
  final dn = DolphinNetplay.i;
  await ExtLauncher.refresh();
  final pkg = ExtLauncher.pkgFor(extApp('dolphin'));
  if (!c.mounted) return;
  if (pkg == null) { snack(c, 'Install Dolphin $kDolphinNetplayMin or newer first (Get app on the GameCube / Wii tile)'); return; }
  final s = await pickLinked(c);
  if (s == null || !c.mounted) return;
  final ip = await dn.ip();
  if (!c.mounted) return;
  if (ip == null) { snack(c, 'Join the same Wi-Fi or hotspot as ${s.peerName} first'); return; }
  final ini = await writeNetplayIni(c, pkg, (t) => netplayHostIni(t, NetplaySetup(nick: TeamStore.i.me.name)));
  if (ini == null || !c.mounted) return;
  snack(c, 'Checking ${titleOf(g.name)} and asking ${s.peerName}…');
  final r = await dn.invite(s, g, pkg, dualCore: dualCoreOn(ini));
  if (!c.mounted) return;
  if (r['ok'] != true) { snack(c, '${s.peerName}: ${r['why'] ?? 'said no'}'); return; }
  final warn = [...versionWarnings(await dn.version(pkg), '${r['v']}', s.peerName), if (dualCoreOn(ini) || r['dc'] == true) 'Dual Core is on${r['dc'] == true ? ' on ${s.peerName}\'s phone' : ''}. Turn it off in Dolphin › Settings › Config › General on both phones for smoother netplay.'];
  if (!c.mounted) return;
  if (warn.isNotEmpty) snack(c, warn.join(' '));
  await _openDolphinWithSteps(c, pkg, 'Host in Dolphin', hostSteps(titleOf(g.name), ip, kDolphinPort), s, titleOf(g.name));
}

/// Guest side: the invite panel (from the Arcade banner).
Future<void> netplayInvitePanel(BuildContext c, NetplayInvite v, {bool demo = false, String? demoMine}) async {
  final dn = DolphinNetplay.i;
  final pkg = demo ? 'org.dolphinemu.dolphinemu' : ExtLauncher.pkgFor(extApp('dolphin'));
  final myVer = demo ? demoMine : (pkg == null ? null : await dn.version(pkg));
  final have = demo ? null : await dn.mine(v.sha);
  final warn = [if (pkg == null) 'Dolphin isn\'t on this phone. Get it from the GameCube / Wii tile.', if (pkg != null) ...versionWarnings(myVer, v.ver, v.s.peerName)];
  final same = demo || have != null;
  if (!c.mounted) return;
  final ok = await showPanel<bool>(context: c, title: '${v.s.peerName} challenges you', builder: (d) => ListView(key: const Key('netplay_invite'), shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
        Text('${v.game} · Dolphin netplay', style: Theme.of(d).textTheme.titleMedium),
        const SizedBox(height: Space.xs),
        Row(children: [Icon(same ? Icons.check_circle : Icons.error_outline, size: 18, color: same ? AppColors.parts : AppColors.accent), const SizedBox(width: Space.s),
          Expanded(child: Text(same ? 'You have the same game (checked by its fingerprint; no files are sent)' : 'You don\'t have this exact game. Add your own copy first.', style: Theme.of(d).textTheme.bodySmall))]),
        for (final w in warn) Padding(padding: const EdgeInsets.only(top: Space.xs), child: Row(children: [const Icon(Icons.warning_amber, size: 18, color: AppColors.accent), const SizedBox(width: Space.s), Expanded(child: Text(w, style: Theme.of(d).textTheme.bodySmall))])),
        const SizedBox(height: Space.m),
        Row(children: [
          TextButton(key: const Key('netplay_no'), onPressed: () => Navigator.pop(d, false), child: const Text('Not now')),
          const Spacer(),
          FilledButton(key: const Key('netplay_yes'), onPressed: same && pkg != null ? () => Navigator.pop(d, true) : null, child: const Text('Join')),
        ]),
      ]));
  if (demo) return;
  if (ok != true) { await dn.answer(v, false, ver: myVer ?? '', why: !same ? 'doesn\'t have that game' : 'said not now'); return; }
  if (!c.mounted) return;
  final ini = await writeNetplayIni(c, pkg!, (t) => netplayGuestIni(t, TeamStore.i.me.name, address: v.ip, port: v.port, hostCode: v.hostCode));
  await dn.answer(v, ini != null, ver: myVer ?? '', why: ini == null ? 'couldn\'t set up Dolphin' : '', dualCore: ini != null && dualCoreOn(ini));
  if (ini != null && c.mounted) {
    if (dualCoreOn(ini) || v.hostDualCore) snack(c, 'Dual Core is on. Turn it off in Dolphin › Settings › Config › General for smoother netplay.');
    await _openDolphinWithSteps(c, pkg, 'Join in Dolphin', joinSteps(v.ip, v.port, hostCode: v.hostCode), v.s, v.game);
  }
}

/// Shown at the top of Arcade while a netplay invite waits.
class NetplayBanner extends StatelessWidget {
  const NetplayBanner({super.key});
  @override
  Widget build(BuildContext c) => ListenableBuilder(listenable: DolphinNetplay.i, builder: (_, _) {
        final l = DolphinNetplay.i.invites;
        if (l.isEmpty) return const SizedBox.shrink();
        final v = l.last;
        return Padding(padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, 0), child: Material(
            key: const Key('netplay_banner'), color: const Color(0xFF29B6F6).withValues(alpha: .14), borderRadius: BorderRadius.circular(Radii.l),
            child: ListTile(leading: const Icon(Icons.wifi_tethering, color: Color(0xFF29B6F6)), title: Text('${v.s.peerName}: ${v.game}'), subtitle: const Text('Dolphin netplay challenge'),
                trailing: TextButton(onPressed: () => netplayInvitePanel(c, v), child: const Text('See')))));
      });
}


// ───────────── v2.33 netplay settings, host by WhatsApp, paste an invite ─────────────
/// Test hooks for the Dolphin settings file (the real ones go through the folder the user connected).
Future<String?> Function(BuildContext c, String pkg) npTree = dolphinTreeFor;
Future<String> Function(String tree) npRead = (t) async => await ExtHost.ch.invokeMethod<String>('readRel', {'tree': t, 'path': kDolphinIni}) ?? '';
Future<void> Function(String tree, String path, String text) npWrite = (t, p, x) async { await ExtHost.ch.invokeMethod('writeRel', {'tree': t, 'path': p, 'text': x}); };
Future<bool> Function(BuildContext c) npClosed = (c) => confirm(c, 'Is Dolphin closed?', 'Dolphin keeps its settings in memory and saves over them when it closes. Close it first: open recent apps and swipe Dolphin away. Black Book then fills in Netplay for you (your old settings are kept as Dolphin.ini.blackbook-backup).', 'It\'s closed');

/// Dolphin closed → backup → write the changed Dolphin.ini. Returns the new text, or null if not done.
Future<String?> writeNetplayIni(BuildContext c, String pkg, String Function(String ini) change) async {
  if (!await npClosed(c) || !c.mounted) return null;
  final t = await npTree(c, pkg); if (t == null || !c.mounted) return null;
  try {
    final ini = await npRead(t);
    if (ini.isNotEmpty) await npWrite(t, 'Config/Dolphin.ini.blackbook-backup', ini);
    final out = change(ini);
    await npWrite(t, kDolphinIni, out);
    return out;
  } catch (e) { if (c.mounted) await dolphinFail(c, e, pkg, what: 'fill in Dolphin\'s netplay settings'); return null; }
}

/// One-tap Host: pick Same Wi-Fi (Crew Link invite) or Over the internet (host code, invite by Crew Link or WhatsApp).
Future<void> hostNetplay(BuildContext c, ExtGame g) async {
  final how = await showPanel<String>(context: c, title: 'Host ${titleOf(g.name)}', builder: (d) => SingleChildScrollView(key: const Key('np_host_panel'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ListTile(key: const Key('np_wifi'), contentPadding: EdgeInsets.zero, leading: const Icon(Icons.wifi), title: const Text('Same Wi-Fi or hotspot'), subtitle: const Text('Invite a linked team mate. Black Book checks the game and Dolphin version first.'), onTap: () => Navigator.pop(d, 'wifi')),
        ListTile(key: const Key('np_net'), contentPadding: EdgeInsets.zero, leading: const Icon(Icons.public), title: const Text('Over the internet'), subtitle: const Text('Dolphin gives you a host code; send it by Team Link or WhatsApp.'), onTap: () => Navigator.pop(d, 'net')),
      ])));
  if (how == null || !c.mounted) return;
  if (how == 'wifi') { if (await needCrewLink(c, 'A same Wi-Fi netplay invite') && c.mounted) await challengeNetplay(c, g); return; }
  await ExtLauncher.refresh();
  final pkg = ExtLauncher.pkgFor(extApp('dolphin'));
  if (!c.mounted) return;
  if (pkg == null) { snack(c, 'Install Dolphin $kDolphinNetplayMin or newer first (Get app on the GameCube / Wii tile)'); return; }
  final ini = await writeNetplayIni(c, pkg, (t) => netplayHostIni(t, NetplaySetup(nick: TeamStore.i.me.name, traversal: 'traversal')));
  if (ini == null || !c.mounted) return;
  DolphinNetplay.i.setHosting((game: g, pkg: pkg, dualCore: dualCoreOn(ini)));
  await _openDolphinWithSteps(c, pkg, 'Host in Dolphin', hostSteps(titleOf(g.name), '', kDolphinPort, internet: true), null, titleOf(g.name), demo: false, openAnyway: true);
}

/// Host came back with Dolphin's host code: send it by Crew Link (with the pre-flight check) or WhatsApp.
Future<void> sendHostCode(BuildContext c) async {
  final h = DolphinNetplay.i.hosting; if (h == null) return;
  final code = await askText(c, 'Dolphin host code', hint: 'From Dolphin\'s Netplay screen', ok: 'Next');
  if (code == null || code.trim().isEmpty || !c.mounted) return;
  final sha = await DolphinNetplay.i.shaOf(h.game) ?? '';
  final ver = await DolphinNetplay.i.version(h.pkg) ?? '';
  if (!c.mounted) return;
  final via = await showPanel<String>(context: c, title: 'Send the invite', builder: (d) => Column(key: const Key('np_send_panel'), mainAxisSize: MainAxisSize.min, children: [
        ListTile(key: const Key('np_via_link'), leading: const Icon(Icons.sync), title: const Text('By Team Link'), subtitle: const Text('Checks their game and Dolphin first'), onTap: () => Navigator.pop(d, 'link')),
        ListTile(key: const Key('np_via_wa'), leading: const Icon(Icons.chat, color: Color(0xFF25D366)), title: const Text('By WhatsApp'), subtitle: const Text('Opens WhatsApp with the invite typed; you tap Send'), onTap: () => Navigator.pop(d, 'wa')),
      ]));
  if (via == null || !c.mounted) return;
  if (via == 'wa') { await openWhatsApp(c, NetplayCode(game: titleOf(h.game.name), sha: sha, ver: ver, hostCode: code.trim()).message()); return; }
  if (!await needCrewLink(c, 'Sending the invite by Team Link') || !c.mounted) return;
  final s = await pickLinked(c); if (s == null || !c.mounted) return;
  final r = await DolphinNetplay.i.invite(s, h.game, h.pkg, hostCode: code.trim(), dualCore: h.dualCore);
  if (c.mounted) snack(c, r['ok'] == true ? '${s.peerName} is joining' : '${s.peerName}: ${r['why'] ?? 'said no'}');
}

/// Guest: paste a WhatsApp invite (BBNP1:…). Checks the game and version here, fills in Dolphin, opens it.
Future<void> pasteNetplayInvite(BuildContext c, {String? text}) async {
  final t = text ?? await askText(c, 'Paste a netplay invite', hint: 'The whole WhatsApp message is fine', ok: 'Next');
  if (t == null || !c.mounted) return;
  final v = NetplayCode.parse(t);
  if (v == null) { snack(c, 'That isn\'t a Black Book netplay invite'); return; }
  await ExtLauncher.refresh();
  final pkg = ExtLauncher.pkgFor(extApp('dolphin'));
  if (!c.mounted) return;
  if (pkg == null) { snack(c, 'Dolphin isn\'t on this phone. Get it from the GameCube / Wii tile.'); return; }
  final have = await DolphinNetplay.i.mine(v.sha);
  final myVer = await DolphinNetplay.i.version(pkg);
  if (!c.mounted) return;
  final warn = preflight(mySha: have?.sha, theirSha: v.sha, myVer: myVer, theirVer: v.ver, myDualCore: false);
  if (have == null) { snack(c, warn.first); return; }
  if (warn.isNotEmpty) snack(c, warn.join(' '));
  final ini = await writeNetplayIni(c, pkg, (x) => netplayGuestIni(x, TeamStore.i.me.name, address: v.address, port: v.port, hostCode: v.hostCode));
  if (ini == null || !c.mounted) return;
  if (dualCoreOn(ini)) snack(c, 'Dual Core is on. Turn it off in Dolphin › Settings › Config › General for smoother netplay.');
  await _openDolphinWithSteps(c, pkg, 'Join in Dolphin', joinSteps(v.address, v.port, hostCode: v.hostCode), null, v.game, openAnyway: true);
}
