// v2.26 One-tap (v2.28: shown inside the one Arcade library, lib/library.dart) launch of external emulator apps (Dolphin for GameCube / Wii, NetherSX2 / AetherSX2 for PS2) with games
// the user owns and picks. Black Book keeps only a link (content URI) to the file; nothing is copied, downloaded or shared.
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'ds.dart';
import 'team.dart';

/// Where to get an external emulator. [play] = Google Play package id ('' = not on Play).
class ExtSource {
  final String label, play, url, note;
  const ExtSource(this.label, {this.play = '', this.url = '', this.note = ''});
}

class ExtApp {
  final String id, name, system, mode;
  final List<String> pkgs; // detected in this order; a "Choose app" pick wins
  final List<String> exts;
  final String licence;
  final List<ExtSource> sources;
  const ExtApp(this.id, this.name, this.system, this.mode, this.pkgs, this.exts, this.licence, this.sources);
  /// The one place the tile's Get app button goes: an official Play listing, else the project's releases page.
  ExtSource get getApp => id == 'dolphin' ? sources.firstWhere((s) => s.play == 'org.dolphinemu.dolphinemu') : sources.firstWhere((s) => s.url.isNotEmpty);
  String get getIt => sources.isEmpty ? 'Install it, then come back' : 'Get it: ${sources.map((x) => x.label).join(' or ')}';
}

/// Package ids checked v2.29.3 (see docs/emulation.md for sources).
const kExtApps = [
  ExtApp('dolphin', 'Dolphin', 'GameCube / Wii', 'dolphin', ['org.dolphinemu.dolphinemu', 'org.dolphinemu.mmjr', 'org.dolphinemu.handheld'], ['iso', 'gcm', 'rvz', 'wbfs', 'wia', 'ciso', 'gcz', 'dol', 'elf', 'tgc', 'wad', 'm3u'],
      'GPLv2+ (separate app)', [ExtSource('Google Play', play: 'org.dolphinemu.dolphinemu'), ExtSource('dolphin-emu.org', url: 'https://dolphin-emu.org/download/')]),
  ExtApp('nethersx2', 'NetherSX2 / AetherSX2', 'PlayStation 2', 'aether', ['xyz.aethersx2.android', 'com.theemulatorapp.nethersx2'], ['iso', 'chd', 'cso', 'zso', 'gz', 'bin', 'elf'],
      'Closed source, free (separate app)', [
        ExtSource('GitHub (NetherSX2-patch)', url: 'https://github.com/Trixarian/NetherSX2-patch/releases', note: 'The NetherSX2 project\'s own releases'),
        ExtSource('Google Play', play: 'com.theemulatorapp.nethersx2', note: '"NetherSX2 Emulator" by SR Emulator, a separate listing'),
      ]),
];
/// Which launch style a package takes; other packages are opened with a plain "view" of the file.
String modeForPkg(String pkg, ExtApp a) => pkg.startsWith('org.dolphinemu.') ? 'dolphin' : pkg == 'xyz.aethersx2.android' ? 'aether' : 'view';
ExtApp extApp(String id) => kExtApps.firstWhere((a) => a.id == id, orElse: () => kExtApps.first);

class ExtGame {
  final String id, app, name, uri;
  final int size;
  int plays;
  DateTime? played;
  /// v2.30: SHA-1 of the file, worked out once for Dolphin netplay (compared with a crew mate's; never sent with the file).
  String? sha;
  ExtGame({required this.id, required this.app, required this.name, required this.uri, this.size = -1, this.plays = 0, this.played, this.sha});
  ExtGame copyWith({String? uri, String? name}) => ExtGame(id: id, app: app, name: name ?? this.name, uri: uri ?? this.uri, size: size, plays: plays, played: played, sha: sha);
  Map<String, dynamic> toJson() => {'id': id, 'app': app, 'name': name, 'uri': uri, 'size': size, 'plays': plays, 'played': played?.toIso8601String(), if (sha != null) 'sha': sha};
  factory ExtGame.fromJson(Map j) => ExtGame(id: j['id'], app: j['app'], name: j['name'], uri: j['uri'], size: j['size'] ?? -1, plays: j['plays'] ?? 0, played: DateTime.tryParse('${j['played']}'), sha: j['sha']);
}

/// Native side: android/app/src/main/kotlin/uk/demo/fix_it/ExtEmu.kt
class ExtHost {
  static const ch = MethodChannel('bb/extemu');
  static Future<List<String>> installed(List<String> pkgs) async => [for (final p in await ch.invokeMethod<List>('installed', {'pkgs': pkgs}) ?? const []) '$p'];
  static Future<Map?> pick() => ch.invokeMethod<Map>('pick');
  static Future<Map?> test(String pkg, String uri) => ch.invokeMethod<Map>('test', {'pkg': pkg, 'uri': uri});
  static Future<String?> launch(String pkg, String mode, String uri, {String? path, String? orig}) async {
    final r = await ch.invokeMethod<String>('launch', {'pkg': pkg, 'mode': mode, 'uri': uri, 'path': ?path, 'orig': ?orig});
    if (r == null || !r.contains('\u0000')) return r;
    final i = r.indexOf('\u0000');
    LaunchLog.add(pkg, mode, r.substring(0, i), r.substring(i + 1));
    return r.substring(0, i);
  }
  static Future<List<(String, String)>> apps() async => [for (final m in await ch.invokeMethod<List>('apps') ?? const []) ('${(m as Map)['pkg']}', '${m['label']}')];
  /// v2.31.1: the app's exported settings screen, else its main screen. 'settings', 'main' or 'missing'.
  static Future<String?> openControls(String pkg) => ch.invokeMethod<String>('openControls', {'pkg': pkg});
  static Future<String?> open(String pkg) => ch.invokeMethod<String>('open', {'pkg': pkg});
  static Future<void> store(String id) => ch.invokeMethod('store', {'id': id});
  static Future<void> forget(String uri) => ch.invokeMethod('forget', {'uri': uri});
}

class ExtStore extends ChangeNotifier {
  static final i = ExtStore();
  final games = <ExtGame>[];
  bool persist = true;
  static const _k = 'bb_ext_games';
  Future<void> load() async {
    if (!persist) return;
    final p = await SharedPreferences.getInstance();
    games..clear()..addAll([for (final j in jsonDecode(p.getString(_k) ?? '[]')) ExtGame.fromJson(j)]);
    notifyListeners();
  }
  Future<void> save() async {
    notifyListeners();
    if (!persist) return;
    final p = await SharedPreferences.getInstance();
    await p.setString(_k, jsonEncode([for (final g in games) g.toJson()]));
  }
}

/// Plain-language result of the Test button.
String testMessage(ExtApp a, Map? r) {
  if (r == null) return 'Could not check';
  if (r['installed'] != true) return '${a.name} isn\'t installed. ${a.getIt}.';
  if (r['readable'] != true) return 'Can\'t open the game file any more. It may have been moved: remove it and add it again.';
  final mb = ((r['size'] as num? ?? -1) / (1 << 20));
  return 'Ready: ${a.name} is installed and the game file opens${mb > 0 ? ' (${mb.toStringAsFixed(0)} MB)' : ''}.';
}

/// Win/loss after playing a console game with a crew mate in the other app: logged as a head-to-head win.
String logExtResult(TeamStore st, {required String winner, required String game}) {
  if (winner.isEmpty) return 'No one to credit';
  st.addScore(winner, 'duel', 1, note: game, status: 'unconfirmed'); // v2.28: one phone only
  return winner == st.selfId ? 'Win logged for you' : 'Win logged for ${st.members[winner]?.name ?? 'crew mate'}';
}

Future<bool> confirmPanel(BuildContext c, String title, String body, String action) async =>
    await showPanel<bool>(context: c, title: title, builder: (d) => Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(body), const SizedBox(height: Space.m),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(action)),
        ]))) ?? false;


/// v2.30.2: the plain file path of a shared-storage document ("…/document/primary%3ABlackBook%2FGames%2FGameCube%2Fx.iso"
/// → "/storage/emulated/0/BlackBook/Games/GameCube/x.iso"). null for other providers.
String? docPath(String uri) {
  if (!uri.startsWith('content://com.android.externalstorage.documents/')) return null;
  final seg = uri.contains('/document/') ? uri.split('/document/').last : uri.split('/tree/').last;
  final id = Uri.decodeComponent(seg.split('/').first);
  if (!id.contains(':')) return null;
  final vol = id.split(':').first, rel = id.substring(vol.length + 1);
  return '${vol == 'primary' ? '/storage/emulated/0' : '/storage/$vol'}/$rel';
}

/// v2.31.2 Dolphin launch recipe (ES-DE / Daijishou): MainActivity, ACTION_MAIN, and only the "AutoStartFile" extra.
/// Dolphin's StartupHandler takes ClipData, then data, then AutoStartFile, and EmulationActivity (not exported) opens the
/// string with ContentHandler. Dolphin can only open a SAF URI under a folder tree *it* was granted (Dolphin › Add folder).
/// Black Book's links are rooted at Black Book's own tree (tree/primary%3ABlackBook/document/…), which Dolphin has no
/// grant for, so File::Exists fails in Dolphin's boot. Re-root the same document under the console folder
/// (tree/primary%3ABlackBook%2FGames%2FGameCube/document/…), which is the folder the guide asks you to add in Dolphin.
const kDolphinMethods = {'auto': 'Auto', 'esde': 'Like ES-DE (TV screen)', 'saf': 'AutoStartFile (link)', 'path': 'File path', 'open': 'Open Dolphin only'};

/// The same document under its console folder's tree (Games/GameCube or Games/Wii, else its own folder). null if not SAF.
String? dolphinTreeUri(String uri) {
  const auth = 'content://com.android.externalstorage.documents/';
  if (!uri.startsWith(auth)) return null;
  final seg = uri.contains('/document/') ? uri.split('/document/').last : null;
  if (seg == null) return null;
  final id = Uri.decodeComponent(seg.split('/').first);
  String? root;
  for (final f in const ['/Games/GameCube', '/Games/Wii']) {
    final i = id.indexOf('$f/');
    if (i >= 0) { root = id.substring(0, i + f.length); break; }
  }
  root ??= id.contains('/') ? id.substring(0, id.lastIndexOf('/')) : null;
  if (root == null) return null;
  String enc(String s) => Uri.encodeComponent(s);
  return '${auth}tree/${enc(root)}/document/${enc(id)}';
}

/// What to hand Dolphin for a method: (kind, value). kind 'saf' | 'esde' | 'path' | 'open'.
(String, String?) dolphinLaunchArgs(String method, String uri, {bool allFiles = false}) {
  switch (method) {
    case 'open': return ('open', null);
    case 'path': final p = docPath(uri); return p == null ? ('saf', dolphinTreeUri(uri) ?? uri) : ('path', p);
    case 'saf': return ('saf', dolphinTreeUri(uri) ?? uri);
    case 'esde': return ('esde', dolphinTreeUri(uri) ?? uri);
    default: return ('esde', dolphinTreeUri(uri) ?? uri); // v2.31.4 auto = Like ES-DE (confirmed on an S24 Ultra)
  }
}

/// v2.31.3: the exact intents sent to other apps, newest first, so they can be copied from GameCube ⚙ › Launch log.
class LaunchLog {
  static final entries = <String>[];
  static void add(String pkg, String mode, String result, String intent) {
    final t = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    entries.insert(0, '${two(t.hour)}:${two(t.minute)}:${two(t.second)} $pkg mode=$mode result=$result\n${intent.trim()}');
    if (entries.length > 10) entries.removeLast();
  }
  static String get text => entries.isEmpty ? 'Nothing sent yet. Start a GameCube game, then come back here.' : entries.join('\n\n');
}
