// v2.31.5 Controller presets for Dolphin and NetherSX2 / AetherSX2.
// A preset is a small controller profile .ini the user exported from the emulator themselves. Black Book keeps a copy on
// this phone, sends it to a crew mate over Crew Link (Send file, only when the user taps Send and the other person
// accepts) and, for Dolphin, writes it into Dolphin's user folder through Dolphin's own document provider after the user
// grants that folder in Android's picker. NetherSX2 has no such provider, so for it Black Book saves the file to
// Downloads and shows the steps. Nothing is read from or written to another app's private storage any other way.
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle, PlatformException;
import 'package:shared_preferences/shared_preferences.dart';
import 'ds.dart';
import 'ext_emu.dart';
import 'crew_drop.dart' show sendToCrew, CrewPayload;
import 'file_share.dart';
import 'save_file.dart';

/// Dolphin's user folder, as its own DocumentsProvider exposes it (authority applicationId + ".user", root id "root").
String dolphinUserRoot(String pkg) => 'content://$pkg.user/document/root';
const kDolphinIni = 'Config/Dolphin.ini';

class PadPreset {
  final String id, name, emu, kind, text;
  const PadPreset({required this.id, required this.name, required this.emu, required this.kind, required this.text});
  Map<String, dynamic> toJson() => {'id': id, 'n': name, 'e': emu, 'k': kind, 't': text};
  factory PadPreset.fromJson(Map j) => PadPreset(id: '${j['id']}', name: '${j['n']}', emu: '${j['e']}', kind: '${j['k']}', text: '${j['t']}');
  String get fileName => '${safePresetName(name)}.ini';
  /// Where Dolphin looks for it, relative to its user folder.
  String? get dolphinPath => emu != 'dolphin' ? null : 'Config/Profiles/${kDolphinProfileDirs[kind] ?? 'GCPad'}/$fileName';
}

const kPresetKinds = {'gcpad': 'GameCube controller', 'wiimote': 'Wii Remote', 'aether': 'PS2 input profile'};
const kPresetMax = 256 * 1024;

String safePresetName(String s) {
  final t = s.replaceAll(RegExp(r'\.ini$', caseSensitive: false), '').replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
  return t.isEmpty ? 'PadPreset' : t;
}

/// Which emulator and kind a profile file is for, from its contents (and name as a tie-breaker).
(String emu, String kind) guessPreset(String text, String name) {
  final t = text.toLowerCase();
  if (RegExp(r'^\s*\[pad\d\]', multiLine: true).hasMatch(t) || t.contains('[hotkeys]') || t.contains('touchscreen')) return ('nethersx2', 'aether');
  if (t.contains('ir/') || t.contains('extension') || t.contains('tilt/') || t.contains('shake/') || name.toLowerCase().contains('wii')) return ('dolphin', 'wiimote');
  return ('dolphin', 'gcpad');
}

/// Reason a file can't be a preset, or null.
String? presetProblem(String name, int size, String? text) {
  if (!name.toLowerCase().endsWith('.ini')) return 'Pick the .ini profile file you exported';
  if (size > kPresetMax) return 'That file is too big to be a controller profile';
  if (text == null || text.contains('\u0000')) return 'That isn\'t a text profile file';
  return null;
}

/// Set key = value in [section] of an ini text, keeping everything else as it was.
String iniSet(String text, String section, String key, String value) {
  final nl = text.contains('\r\n') ? '\r\n' : '\n';
  final lines = text.isEmpty ? <String>[] : text.split(RegExp(r'\r?\n'));
  if (lines.isNotEmpty && lines.last.isEmpty) lines.removeLast();
  var start = -1;
  for (var i = 0; i < lines.length; i++) { if (lines[i].trim().toLowerCase() == '[${section.toLowerCase()}]') { start = i; break; } }
  if (start < 0) return [...lines, if (lines.isNotEmpty) '', '[$section]', '$key = $value', ''].join(nl);
  var end = lines.length;
  for (var i = start + 1; i < lines.length; i++) { if (lines[i].trim().startsWith('[')) { end = i; break; } }
  for (var i = start + 1; i < end; i++) {
    final m = RegExp(r'^\s*([^=]+?)\s*=').firstMatch(lines[i]);
    if (m != null && m.group(1)!.toLowerCase() == key.toLowerCase()) { lines[i] = '$key = $value'; return [...lines, ''].join(nl); }
  }
  var at = end; while (at > start + 1 && lines[at - 1].trim().isEmpty) { at--; }
  lines.insert(at, '$key = $value');
  return [...lines, ''].join(nl);
}

String? iniGet(String text, String section, String key) {
  String? sec;
  for (final l in text.split(RegExp(r'\r?\n'))) {
    final s = l.trim();
    if (s.startsWith('[') && s.endsWith(']')) { sec = s.substring(1, s.length - 1).toLowerCase(); continue; }
    final m = RegExp(r'^([^=]+?)\s*=\s*(.*)$').firstMatch(s);
    if (sec == section.toLowerCase() && m != null && m.group(1)!.toLowerCase() == key.toLowerCase()) return m.group(2);
  }
  return null;
}

/// Replace the whole [section] of an ini with [body] lines (adds the section if missing); other sections untouched.
String iniReplaceSection(String text, String section, List<String> body) {
  final nl = text.contains('\r\n') ? '\r\n' : '\n';
  final lines = text.isEmpty ? <String>[] : text.split(RegExp(r'\r?\n'));
  while (lines.isNotEmpty && lines.last.trim().isEmpty) { lines.removeLast(); }
  final start = lines.indexWhere((l) => l.trim().toLowerCase() == '[${section.toLowerCase()}]');
  if (start < 0) return [...lines, if (lines.isNotEmpty) '', '[$section]', ...body, ''].join(nl);
  var end = lines.length;
  for (var i = start + 1; i < lines.length; i++) { if (lines[i].trim().startsWith('[')) { end = i; break; } }
  return [...lines.sublist(0, start + 1), ...body, if (end < lines.length) '', ...lines.sublist(end), ''].join(nl);
}

/// The key = value lines of a Dolphin profile's [Profile] section.
List<String> profileBody(String profile) {
  final out = <String>[]; var inP = false;
  for (final l in profile.split(RegExp(r'\r?\n'))) {
    final t = l.trim();
    if (t.startsWith('[')) { inP = t.toLowerCase() == '[profile]'; continue; }
    if (inP && t.contains('=') && !t.startsWith(';') && !t.startsWith('#')) out.add(t);
  }
  return out;
}

/// GCPadNew.ini with port 1 set to [profile] (what Dolphin's Profile › Load does).
String gcpadWithProfile(String gcpadNew, String profile) => iniReplaceSection(gcpadNew, 'GCPad1', profileBody(profile));

/// Dolphin.ini with the on-screen controls turned off ([Android] ShowInputOverlay = False).
String dolphinOverlayOff(String ini) => iniSet(ini, 'Android', 'ShowInputOverlay', 'False');

class PresetStore extends ChangeNotifier {
  static final i = PresetStore();
  static const _kSetup = 'bb_dolphin_setup_v23111';
  /// v2.31.11: what the last Set up Dolphin did, and when (for the checklist).
  String? setupDone;
  Future<void> setSetupDone(String what) async { setupDone = '$what · ${DateTime.now().toIso8601String().substring(0, 16).replaceFirst('T', ' ')}'; try { await (await SharedPreferences.getInstance()).setString(_kSetup, setupDone!); } catch (_) {} notifyListeners(); }
  static const _k = 'bb_presets_v2315', _kTree = 'bb_dolphin_user_tree', _kIni = 'bb_dolphin_ini_v2317';
  final presets = <PadPreset>[];
  /// v2.31.7: a copy of Dolphin's Config/Dolphin.ini, taken by the user with Copy from Dolphin.
  String? dolphinIni;
  String? dolphinTree;
  bool _loaded = false;
  Future<void> load() async {
    if (_loaded) return; _loaded = true;
    try {
      final p = await SharedPreferences.getInstance();
      presets..clear()..addAll([for (final j in jsonDecode(p.getString(_k) ?? '[]') as List) PadPreset.fromJson(j as Map)]);
      dolphinTree = p.getString(_kTree);
      dolphinIni = p.getString(_kIni);
      setupDone = p.getString(_kSetup);
    } catch (_) {}
    notifyListeners();
  }
  Future<void> _save() async { try { final p = await SharedPreferences.getInstance(); await p.setString(_k, jsonEncode([for (final x in presets) x.toJson()])); if (dolphinTree != null) await p.setString(_kTree, dolphinTree!); if (dolphinIni != null) await p.setString(_kIni, dolphinIni!); } catch (_) {} notifyListeners(); }
  Future<PadPreset> add(String name, String text, {String? emu, String? kind}) async {
    final g = guessPreset(text, name);
    final p = PadPreset(id: 'P${DateTime.now().microsecondsSinceEpoch}', name: safePresetName(name), emu: emu ?? g.$1, kind: kind ?? g.$2, text: text);
    presets.removeWhere((x) => x.name == p.name && x.emu == p.emu && x.kind == p.kind);
    presets.add(p); await _save(); return p;
  }
  Future<void> remove(PadPreset p) async { presets.removeWhere((x) => x.id == p.id); await _save(); }
  Future<void> clearDolphinTree() async { dolphinTree = null; try { (await SharedPreferences.getInstance()).remove(_kTree); } catch (_) {} notifyListeners(); }
  Future<void> setDolphinIni(String t) async { dolphinIni = t; await _save(); }
  Future<void> setDolphinTree(String t) async { dolphinTree = t; await _save(); }
  void ping() => notifyListeners();
}

/// A received Crew Link file marked as a preset goes straight into the list (still also saved where the user chose).
void installPresetHook() {
  FileShare.i.presetHook = (name, text, meta) async { await PresetStore.i.load(); await PresetStore.i.add(name, text, emu: meta['preset'] as String?, kind: meta['pk'] as String?); };
}

/// Ask Android's folder picker for Dolphin's user folder (shown as "Dolphin" in the picker). Returns the tree or null.
Future<String?> connectDolphinFolder(BuildContext c, String pkg) async {
  final t = await ExtHost.ch.invokeMethod<String>('tree', {'initial': dolphinUserRoot(pkg)});
  if (t == null) return null;
  if (!t.contains(Uri.encodeComponent('$pkg.user')) && !t.contains('$pkg.user')) { if (c.mounted) snack(c, 'That isn\'t Dolphin\'s folder. Pick "Dolphin" in the list on the left.'); return null; }
  await PresetStore.i.setDolphinTree(t);
  return t;
}

/// v2.31.11: the Dolphin folder grant, checked live. A stale one (Dolphin reinstalled, access removed) is dropped and
/// released, the user is told in plain words, and the picker opens at Dolphin's folder so the action carries on.
Future<String?> dolphinTreeFor(BuildContext c, String pkg) => _dolphinTree(c, pkg);
Future<String?> _dolphinTree(BuildContext c, String pkg) async {
  final t = PresetStore.i.dolphinTree;
  if (t != null) {
    final st = await checkDolphinTree(t);
    if (st != 'gone') return t; // 'ok', or an unknown problem the action itself will report
    await forgetDolphinTree();
    if (!c.mounted) return null;
    snack(c, kReconnectMsg);
  }
  if (!c.mounted) return null;
  return connectDolphinFolder(c, pkg);
}

const kReconnectMsg = 'Dolphin was reinstalled (or its folder access was removed), so Black Book needs to connect to its folder again. Pick "Dolphin", then Use this folder.';
Future<String> Function(String tree) checkDolphinTree = (t) async { try { return await ExtHost.ch.invokeMethod<String>('treeCheck', {'tree': t}) ?? 'error'; } catch (_) { return 'error'; } };
Future<void> forgetDolphinTree() async {
  final t = PresetStore.i.dolphinTree;
  if (t != null) { try { await ExtHost.forget(t); } catch (_) {} }
  await PresetStore.i.clearDolphinTree();
}

/// Lost access to a provider: Permission Denial / SecurityException / "obtain access using ACTION_OPEN_DOCUMENT".
bool isAccessError(Object e) {
  final s = (e is PlatformException ? '${e.code} ${e.message} ${e.details}' : '$e').toLowerCase();
  return s.contains('permission denial') || s.contains('securityexception') || s.contains('action_open_document') || s.contains('requires that you obtain access');
}

/// Any error as a short plain sentence. Never the raw exception.
String plainError(Object e, {String what = 'do that'}) {
  final s = (e is PlatformException ? '${e.message}' : '$e').toLowerCase();
  if (isAccessError(e)) return 'Black Book can\'t reach Dolphin\'s folder any more. Connect it again.';
  if (s.contains('enospc') || s.contains('no space')) return 'Couldn\'t $what: the phone\'s storage is full.';
  if (s.contains('filenotfound') || s.contains('no such file') || s.contains('enoent')) return 'Couldn\'t $what: the file isn\'t there. Open Dolphin once, close it, then try again.';
  if (s.contains('link with a team mate')) return 'Link with a team mate first (Team Link).';
  return 'Couldn\'t $what. Try again in a moment.';
}

/// A Dolphin folder action failed: on lost access, drop the grant, say why, reconnect and (if given) run [retry] once.
Future<void> dolphinFail(BuildContext c, Object e, String pkg, {String what = 'do that', Future<void> Function()? retry}) async {
  if (!isAccessError(e)) { snack(c, plainError(e, what: what)); return; }
  await forgetDolphinTree();
  if (!c.mounted) return;
  snack(c, kReconnectMsg);
  final t = await connectDolphinFolder(c, pkg);
  if (t != null && retry != null) await retry();
}

Future<void> _putInDolphin(BuildContext c, PadPreset p, String pkg) async {
  final t = await _dolphinTree(c, pkg); if (t == null || !c.mounted) return;
  try {
    await ExtHost.ch.invokeMethod('writeRel', {'tree': t, 'path': p.dolphinPath, 'text': p.text});
    if (c.mounted) await _steps(c, 'In Dolphin', ['Open Dolphin › Settings › ${p.kind == 'wiimote' ? 'Wii Remote' : 'GameCube'} Input.', 'Tap Port 1 (or the player you want), then Profile.', 'Pick "${p.name}" and tap Load.']);
  } catch (e) { if (c.mounted) await dolphinFail(c, e, pkg, what: 'put the profile in Dolphin'); }
}

Future<void> dolphinOverlayOffNow(BuildContext c, String pkg) async {
  final t = await _dolphinTree(c, pkg); if (t == null || !c.mounted) return;
  try {
    final ini = await ExtHost.ch.invokeMethod<String>('readRel', {'tree': t, 'path': kDolphinIni}) ?? '';
    if (ini.isNotEmpty) await ExtHost.ch.invokeMethod('writeRel', {'tree': t, 'path': 'Config/Dolphin.ini.blackbook-backup', 'text': ini});
    await ExtHost.ch.invokeMethod('writeRel', {'tree': t, 'path': kDolphinIni, 'text': dolphinOverlayOff(ini)});
    if (c.mounted) snack(c, 'On-screen controls set to off in Dolphin. A copy of the old settings is in Config/Dolphin.ini.blackbook-backup.');
  } catch (e) { if (c.mounted) await dolphinFail(c, e, pkg, what: 'change Dolphin\'s settings'); }
}

/// Dolphin's profile folders (Source/Core: GCPad.cpp InputConfig "GCPadNew"/"GCPad", Wiimote.cpp "WiimoteNew"/"Wiimote").
const kDolphinProfileDirs = {'gcpad': 'GCPad', 'wiimote': 'Wiimote'};
/// Kind for a folder under Config/Profiles (case-insensitive), or null for one Black Book doesn't handle.
String? kindForProfileDir(String d) { final l = d.toLowerCase(); return l == 'gcpad' ? 'gcpad' : (l == 'wiimote' || l == 'wiimotenew') ? 'wiimote' : null; }

Future<void> _importFromDolphin(BuildContext c, String pkg) async {
  final t = await _dolphinTree(c, pkg); if (t == null || !c.mounted) return;
  final got = {'gcpad': 0, 'wiimote': 0};
  final errs = <String>[];
  List<String> dirs;
  try { dirs = [for (final x in await ExtHost.ch.invokeMethod<List>('listRel', {'tree': t, 'path': 'Config/Profiles'}) ?? const []) '$x']; }
  catch (e) { if (c.mounted) await dolphinFail(c, e, pkg, what: 'read Dolphin\'s profiles'); return; }
  for (final dir in dirs) {
    final kind = kindForProfileDir(dir); if (kind == null) continue;
    try {
      final names = [for (final x in await ExtHost.ch.invokeMethod<List>('listRel', {'tree': t, 'path': 'Config/Profiles/$dir'}) ?? const []) '$x'].where((x) => x.toLowerCase().endsWith('.ini'));
      for (final f in names) {
        final s = await ExtHost.ch.invokeMethod<String>('readRel', {'tree': t, 'path': 'Config/Profiles/$dir/$f'});
        if (s != null && s.length <= kPresetMax) { await PresetStore.i.add(f, s, emu: 'dolphin', kind: kind); got[kind] = got[kind]! + 1; }
      }
    } catch (e) { errs.add(dir); }
  }
  if (!c.mounted) return;
  final n = got.values.fold(0, (a, b) => a + b);
  snack(c, n == 0 ? 'No saved profiles in Dolphin yet${errs.isEmpty ? '' : ' (couldn\'t read ${errs.join(', ')})'}. In Dolphin, set up the controller and tap Profile › Save first.' : 'Copied ${got['gcpad']} GameCube and ${got['wiimote']} Wii Remote profile${n == 1 ? '' : 's'} from Dolphin${errs.isEmpty ? '' : '. Couldn\'t read ${errs.join(', ')}'}');
}

Future<void> _addFromFile(BuildContext c, String app) async {
  final r = await ExtHost.pick(); if (r == null || !c.mounted) return;
  final name = '${r['name']}', size = (r['size'] as num?)?.toInt() ?? -1;
  String? text;
  if (size >= 0 && size <= kPresetMax) {
    try { final b = await ExtHost.ch.invokeMethod<Uint8List>('readChunk', {'uri': '${r['uri']}', 'off': 0, 'len': size}); text = b == null ? null : utf8.decode(b, allowMalformed: false); } catch (_) {}
  }
  final bad = presetProblem(name, size, text);
  if (bad != null) { if (c.mounted) snack(c, bad); return; }
  final g = guessPreset(text!, name);
  final p = await PresetStore.i.add(name, text, emu: app == 'nethersx2' ? 'nethersx2' : g.$1 == 'nethersx2' ? 'dolphin' : g.$1, kind: app == 'nethersx2' ? 'aether' : g.$2 == 'aether' ? 'gcpad' : g.$2);
  if (c.mounted) snack(c, 'Added ${p.name} (${kPresetKinds[p.kind]})');
}

Future<void> _send(BuildContext c, PadPreset p) async {
  // v2.33: the one Send to crew panel (streams with FileShare; lands in their Controller presets)
  await sendToCrew(c, CrewPayload(kind: 'file', name: p.fileName, detail: 'Controller preset', src: BytesSource(Uint8List.fromList(utf8.encode(p.text))), meta: {'preset': p.emu, 'pk': p.kind}));
}

Future<void> _aetherSteps(BuildContext c, PadPreset p) async {
  String where = 'Downloads/Black Book';
  try { where = await saveToDownloads(Uint8List.fromList(utf8.encode(p.text)), p.fileName, 'text/plain'); } catch (_) {}
  if (!c.mounted) return;
  await _steps(c, 'Use ${p.name} in NetherSX2', [
    'Saved as ${p.fileName} in $where.',
    'With a file manager, copy it into Android/data/xyz.aethersx2.android/files/inputprofiles (NetherSX2 keeps its profiles there). Some phones hide that folder; then use NetherSX2\'s Settings › Transfer Data › Import from a folder with the file in an inputprofiles subfolder, or set the controls by hand.',
    'In NetherSX2: Settings › Controller Settings › Load Profile, pick "${p.name}".',
    'For one game only: long-press the game › Game Properties › General › Input Profile.',
  ]);
}

Future<void> _steps(BuildContext c, String title, List<String> s) => showPanel(context: c, title: title, builder: (d) => ListView(key: const Key('preset_steps'), shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
      for (var i = 0; i < s.length; i++) ListTile(contentPadding: EdgeInsets.zero, leading: CircleAvatar(radius: 13, child: Text('${i + 1}', style: const TextStyle(fontSize: 13))), title: Text(s[i])),
      Align(alignment: Alignment.centerRight, child: FilledButton(onPressed: () => Navigator.pop(d), child: const Text('Done'))),
    ]));

/// The on-screen controls steps, for when Black Book can't change the setting itself.
Future<void> overlaySteps(BuildContext c, String app) => _steps(c, 'Turn off on-screen controls', app == 'dolphin'
    ? ['In a game: tap Back (or swipe) to open Dolphin\'s menu › Overlay Controls › Toggle Controls › Toggle All. Dolphin remembers it for every game.', 'Or let Black Book do it: Turn off on-screen controls (Dolphin must be closed).']
    : ['In NetherSX2: Settings › Controller Settings › Touchscreen.', 'Set Touchscreen Controller View to None.', 'Optional: Settings › Controller Settings › Load Profile to use your preset.']);

/// GameCube / PS2 ⚙ › Controller presets: one slide-up panel per app.
Future<void> presetsPanel(BuildContext c, ExtApp a, {String? pkg, bool demo = false}) async {
  if (!demo) await PresetStore.i.load();
  if (!c.mounted) return;
  final dol = a.id == 'dolphin', p = pkg ?? a.pkgs.first;
  // v2.33.3: after Set up, check Dolphin didn't put empty controls back (it does if it was open at the time)
  var blank = false;
  final builtIn = <PadPreset>[];
  if (dol && !demo) {
    final t = PresetStore.i.dolphinTree;
    if (t != null && PresetStore.i.setupDone != null) {
      try { blank = !hasButtonKeys(await ExtHost.ch.invokeMethod<String>('readRel', {'tree': t, 'path': 'Config/GCPadNew.ini'}) ?? '', 'GCPad1'); } catch (_) {}
    }
    final g = await loadDefaultGcpad(), w = await loadDefaultWii();
    if (g != null && !isPlaceholderProfile(g)) builtIn.add(PadPreset(id: 'bb_def_gc', name: kDefaultGcpadName, emu: 'dolphin', kind: 'gcpad', text: g.replaceFirst('\uFEFF', '')));
    if (w != null && !isPlaceholderProfile(w)) builtIn.add(PadPreset(id: 'bb_def_wii', name: '$kDefaultGcpadName Wii', emu: 'dolphin', kind: 'wiimote', text: w.replaceFirst('\uFEFF', '')));
  }
  if (!c.mounted) return;
  await showPanel(context: c, title: 'Controller presets', size: PanelSize.half, builder: (d) => ListenableBuilder(listenable: PresetStore.i, builder: (d, _) {
        final l = PresetStore.i.presets.where((x) => x.emu == a.id).toList();
        final tt = Theme.of(d).textTheme;
        return ListView(key: const Key('presets_panel'), shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
          Text(dol ? 'Keep your controller profiles here, share them, and put them back in Dolphin. In Dolphin, save a profile with Input › Port 1 › Profile › Save.' : 'Save your set-up in NetherSX2 (Controller Settings › Save Profile), then add the file here to keep it and share it with your team.', style: tt.bodySmall),
          if (!dol) ...[
            Align(alignment: Alignment.centerLeft, child: TextButton.icon(key: const Key('preset_overlay'), icon: const Icon(Icons.touch_app_outlined, size: 18), label: const Text('Turn off on-screen controls'), onPressed: () => overlaySteps(d, a.id))),
          ],
          if (blank) Padding(padding: const EdgeInsets.only(top: Space.s), child: Card(key: const Key('dolphin_controls_blank'), child: ListTile(leading: const Icon(Icons.warning_amber), title: const Text('Dolphin\'s port 1 controls are empty'), subtitle: const Text('Dolphin was probably open during Set up and put its old controls back. Close Dolphin, then tap Apply again.'), trailing: TextButton(key: const Key('dolphin_reapply'), onPressed: () { Navigator.pop(d); setupDolphin(c, p); }, child: const Text('Apply again'))))),
          if (dol) ...[
            const Padding(padding: EdgeInsets.only(top: Space.m, bottom: Space.xs), child: Text('DOLPHIN\'S CONTROLLER FILES', key: Key('presets_live'), style: AppText.section)),
            for (final (f, kind) in const [('GCPadNew.ini', 'gcpad'), ('WiimoteNew.ini', 'wiimote')])
              Card(key: Key('live_$f'), margin: const EdgeInsets.only(bottom: Space.s), child: Padding(padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.s, Space.xs), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(f, style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text('Config/$f · what Dolphin uses now', style: tt.bodySmall),
                    FileContents('live_$kind', () async { final t = demo ? null : PresetStore.i.dolphinTree; if (t == null) return null; return _readRel(t, 'Config/$f'); }, kind: kind),
                  ]))),
          ],
          if (builtIn.isNotEmpty) ...[
            const Padding(padding: EdgeInsets.only(top: Space.m, bottom: Space.xs), child: Text('BUILT IN (PS5 DUALSENSE)', key: Key('presets_builtin'), style: AppText.section)),
            for (final x in builtIn) _presetCard(d, x, dol, p, builtIn: true),
          ],
          // v2.31.11: Your presets
          const Padding(padding: EdgeInsets.only(top: Space.m), child: Text('YOUR PRESETS', key: Key('presets_head'), style: AppText.section)),
          Padding(padding: EdgeInsets.zero, child: Wrap(spacing: Space.xs, children: [
            TextButton.icon(key: const Key('preset_add'), icon: const Icon(Icons.file_open_outlined, size: 18), label: const Text('Add file'), onPressed: () => _addFromFile(d, a.id)),
            if (dol) TextButton.icon(key: const Key('preset_from_dolphin'), icon: const Icon(Icons.download_outlined, size: 18), label: const Text('From Dolphin'), onPressed: () => _importFromDolphin(d, p)),
          ])),
          if (l.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: Space.m), child: Text('No presets yet.', style: tt.bodyMedium)),
          // v2.31.9: grouped by console
          for (final (head, kinds) in dol ? const [('GameCube', {'gcpad'}), ('Wii', {'wiimote'})] : const [('PlayStation 2', {'aether'})])
            if (l.any((x) => kinds.contains(x.kind))) ...[
              Padding(padding: const EdgeInsets.fromLTRB(0, Space.s, 0, Space.xs), child: Text(head.toUpperCase(), key: Key('preset_head_$head'), style: AppText.section)),
              for (final x in l.where((x) => kinds.contains(x.kind))) _presetCard(d, x, dol, p),
            ],
          Text('Presets stay on this phone. Send only sends the one file you pick, after they accept.', style: tt.bodySmall),
        ]);
      }));
}

Widget _act(BuildContext c, Key k, IconData i, String label, VoidCallback f) {
  final col = Theme.of(c).colorScheme.onSurfaceVariant;
  return Expanded(child: InkWell(key: k, borderRadius: BorderRadius.circular(Radii.m), onTap: f, child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(i, size: 20, color: col),
        const SizedBox(height: 2),
        Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: col, fontWeight: FontWeight.w600)),
      ]))));
}

/// v2.31.6: Save to Downloads/Black Book.
Future<void> savePresetToDownloads(BuildContext c, PadPreset p) async {
  try {
    final w = await saveToDownloads(Uint8List.fromList(utf8.encode(p.text)), p.fileName, 'text/plain');
    if (c.mounted) snack(c, 'Saved to $w');
  } catch (e) { if (c.mounted) snack(c, plainError(e, what: 'save it')); }
}

/// v2.31.6: Android share sheet (email, Drive, …). share_plus hands the file over through its FileProvider.
Future<void> sharePreset(PadPreset p) => shareBytes(Uint8List.fromList(utf8.encode(p.text)), p.fileName, 'text/plain', text: '${kPresetKinds[p.kind]} profile: ${p.name}');

// ───── v2.31.6 Set up Dolphin: the bundled default profile + on-screen controls off ─────
const kDefaultGcpadAsset = 'assets/presets/dolphin_default_gcpad.ini';
const kDefaultGcpadName = 'Black Book default';
const kDefaultWiiAsset = 'assets/presets/dolphin_default_wiimote.ini';
Future<String?> Function() loadDefaultWii = () async { try { return await rootBundle.loadString(kDefaultWiiAsset); } catch (_) { return null; } };

/// WiimoteNew.ini with Wii Remote 1 set to [profile] and Source = 1 (emulated), like Profile › Load plus the source switch.
String wiimoteWithProfile(String wiimoteNew, String profile) => iniReplaceSection(wiimoteNew, 'Wiimote1', [...profileBody(profile).where((l) => !l.toLowerCase().startsWith('source')), 'Source = 1']);

/// True while the bundled file is still the placeholder (only comments / blank lines, no key = value mappings).
bool isPlaceholderProfile(String text) => !text.split(RegExp(r'\r?\n')).any((l) { final t = l.trim(); return t.isNotEmpty && !t.startsWith(';') && !t.startsWith('#') && t.contains('='); });

Future<String?> Function() loadDefaultGcpad = () async { try { return await rootBundle.loadString(kDefaultGcpadAsset); } catch (_) { return null; } };

/// v2.33.3: true when [section] of a Dolphin input file has real key assignments (Buttons/… lines).
bool hasButtonKeys(String ini, String section) {
  var inS = false;
  for (final l in ini.replaceFirst('\uFEFF', '').split(RegExp(r'\r?\n'))) {
    final t = l.trim();
    if (t.startsWith('[')) { inS = t.toLowerCase() == '[${section.toLowerCase()}]'; continue; }
    if (inS && RegExp(r'^Buttons/\S+\s*=\s*\S').hasMatch(t)) return true;
  }
  return false;
}

/// What [writeDolphinControls] managed: profile files written and port 1 / Wii Remote 1 made active, each read back and checked.
class ControlsResult { bool gcProfile = false, gcActive = false, wiiProfile = false, wiiActive = false; }

/// v2.33.3: writes the bundled GC and Wii profiles and makes them active, then READS EACH FILE BACK and checks it
/// still has its Buttons/ keys (so a blank file is caught here, not found later in Dolphin). UI-free for tests.
Future<ControlsResult> writeDolphinControls(Future<String?> Function(String path) read, Future<void> Function(String path, String text) write, {String? gc, String? wii}) async {
  final r = ControlsResult();
  String clean(String x) => x.replaceFirst('\uFEFF', '');
  if (gc != null && !isPlaceholderProfile(gc)) {
    final g0 = clean(gc);
    const path = 'Config/Profiles/GCPad/$kDefaultGcpadName.ini';
    await write(path, g0);
    r.gcProfile = hasButtonKeys(await read(path) ?? '', 'Profile');
    try {
      final g = await read('Config/GCPadNew.ini') ?? '';
      if (g.isNotEmpty) await write('Config/GCPadNew.ini.blackbook-backup', g);
      await write('Config/GCPadNew.ini', gcpadWithProfile(clean(g), g0));
      r.gcActive = hasButtonKeys(await read('Config/GCPadNew.ini') ?? '', 'GCPad1');
    } catch (_) {}
  }
  if (wii != null && !isPlaceholderProfile(wii)) {
    final w0 = clean(wii);
    try {
      const path = 'Config/Profiles/Wiimote/$kDefaultGcpadName.ini';
      await write(path, w0);
      r.wiiProfile = hasButtonKeys(await read(path) ?? '', 'Profile');
      final w = await read('Config/WiimoteNew.ini') ?? '';
      if (w.isNotEmpty) await write('Config/WiimoteNew.ini.blackbook-backup', w);
      await write('Config/WiimoteNew.ini', wiimoteWithProfile(clean(w), w0));
      r.wiiActive = hasButtonKeys(await read('Config/WiimoteNew.ini') ?? '', 'Wiimote1');
    } catch (_) {}
  }
  return r;
}

/// v2.33.3: Dolphin keeps its controls in memory and writes them back to GCPadNew.ini / WiimoteNew.ini when you leave
/// its settings or close it. If it is still open while Black Book writes, it puts its old (empty) controls back.
/// So ask first. Tests replace this.
Future<bool> Function(BuildContext c) confirmDolphinClosed = (c) async => await showPanel<bool>(context: c, useRootNavigator: true, title: 'Close Dolphin first', builder: (d) => Padding(key: const Key('dolphin_close_first'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('If Dolphin is open in the background it puts its old, empty controls back when it closes. Open Recent apps and swipe Dolphin away, then come back here.'),
      const SizedBox(height: Space.m),
      Row(children: [
        Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(d, false), child: const Text('Not now'))),
        const SizedBox(width: Space.s),
        Expanded(child: FilledButton(key: const Key('dolphin_closed_ok'), onPressed: () => Navigator.pop(d, true), child: const Text('Dolphin is closed'))),
      ]),
    ]))) == true;

Future<void> setupDolphin(BuildContext c, String pkg, {bool retried = false}) async {
  final t = await _dolphinTree(c, pkg); if (t == null || !c.mounted) return;
  if (!retried && !await confirmDolphinClosed(c)) return;
  if (!c.mounted) return;
  final def = await loadDefaultGcpad();
  final real = def != null && !isPlaceholderProfile(def);
  final wdef = await loadDefaultWii();
  final wreal = wdef != null && !isPlaceholderProfile(wdef);
  late ControlsResult cr;
  try {
    cr = await writeDolphinControls((path) => ExtHost.ch.invokeMethod<String>('readRel', {'tree': t, 'path': path}), (path, text) => ExtHost.ch.invokeMethod('writeRel', {'tree': t, 'path': path, 'text': text}), gc: def, wii: wdef);
  } catch (e) { if (c.mounted) await dolphinFail(c, e, pkg, what: 'put the profile in Dolphin', retry: retried ? null : () => setupDolphin(c, pkg, retried: true)); return; }
  final active = cr.gcActive, wactive = cr.wiiActive;
  // v2.31.8: merge Black Book's Dolphin defaults key by key into the existing Dolphin.ini (backup first)
  String? missing;
  try {
    final ini = await ExtHost.ch.invokeMethod<String>('readRel', {'tree': t, 'path': kDolphinIni}) ?? '';
    if (ini.isNotEmpty) await ExtHost.ch.invokeMethod('writeRel', {'tree': t, 'path': 'Config/Dolphin.ini.blackbook-backup', 'text': ini});
    await ExtHost.ch.invokeMethod('writeRel', {'tree': t, 'path': kDolphinIni, 'text': mergeDolphinDefaults(ini)});
    final m = dolphinMissingFolders(ini);
    missing = m.isEmpty ? null : m.join(' and ');
  } catch (e) { if (c.mounted) await dolphinFail(c, e, pkg, what: 'change Dolphin\'s settings', retry: retried ? null : () => setupDolphin(c, pkg, retried: true)); return; }
  await PresetStore.i.setSetupDone([if (active) 'GameCube controls', if (wactive) 'Wii Remote controls', 'no on-screen buttons'].join(', '));
  if (!c.mounted) return;
  await _steps(c, 'Dolphin set up', [
    'Settings merged into Dolphin.ini: on-screen controls off, landscape (unless you chose another screen direction), analytics off (and not asked again), DSP on its own thread, games found in subfolders. Everything else was left as it was; the old file is in Config/Dolphin.ini.blackbook-backup. Close Dolphin first if it was open, then open it again.',
    if (real && !cr.gcProfile) 'Black Book wrote the GameCube profile but it read back without its key assignments. Close Dolphin fully and tap Set up Dolphin again.',
    if (real && cr.gcProfile && !active) 'Port 1 wasn\'t switched over (the controls file read back empty). Close Dolphin fully and run Set up again, or load the profile in Dolphin as below.',
    if (wreal && !wactive) 'Wii Remote 1 wasn\'t switched over (the file read back empty). Close Dolphin fully and run Set up again.',
    real ? (active ? 'Port 1 now uses the "$kDefaultGcpadName" controller profile (a PS5 DualSense layout). Your old controls are kept in Config/GCPadNew.ini.blackbook-backup.' : 'The "$kDefaultGcpadName" profile is in Dolphin. In Dolphin: Settings › GameCube Input › Port 1 › Profile › pick it › Load.') : 'There\'s no built-in default profile yet, so your controls were left as they are. Use one of your own presets with To Dolphin.',
    if (wreal) wactive ? 'Wii Remote 1 now uses the "$kDefaultGcpadName" Wii profile (emulated). Your old Wii settings are kept in Config/WiimoteNew.ini.blackbook-backup.' : 'The "$kDefaultGcpadName" Wii profile is in Dolphin: Settings › Wii Input › Wii Remote 1 › Profile › Load.',
    if (missing != null) 'Dolphin can\'t see your $missing folder yet, and only Dolphin can ask Android for that. In Dolphin\'s game list tap + (Add folder), open BlackBook › Games, pick the folder and tap Use this folder. Do it for each: $missing.'
    else 'Dolphin already has your BlackBook GameCube and Wii folders.',
  ]);
}

/// Black Book's Dolphin defaults (from the user's own working Dolphin.ini). Never the analytics ID, MAC or folder paths.
const kDolphinDefaults = [
  ('Analytics', 'Enabled', 'False'), ('Analytics', 'PermissionAsked', 'True'),
  ('General', 'RecursiveISOPaths', 'True'),
  ('Android', 'ShowInputOverlay', 'False'), ('Android', 'EmulationOrientation', '0'),
  ('DSP', 'DSPThread', 'True'),
];
/// v2.39.4: keys Set up Dolphin only writes when Dolphin.ini doesn't have them yet (the user's own choice stays).
const kDolphinKeepIfSet = {('Android', 'EmulationOrientation')};
String mergeDolphinDefaults(String ini) {
  var s = ini;
  for (final (sec, k, v) in kDolphinDefaults) {
    if (kDolphinKeepIfSet.contains((sec, k)) && (iniGet(s, sec, k) ?? '').trim().isNotEmpty) continue;
    s = iniSet(s, sec, k, v);
  }
  return s;
}

/// v2.39.4: Dolphin's [Android] EmulationOrientation values (Config/Dolphin.ini): Android's screen-orientation codes.
const kDolphinDirections = [
  (0, 'Landscape', 'The default'),
  (1, 'Portrait (turned 90°)', 'Hold the phone upright'),
  (8, 'Reverse landscape', 'Landscape, the other way up'),
  (-1, 'Auto', 'Follows how you hold the phone'),
];
/// The direction Dolphin has now: the file's value, or 0 (Landscape) when the key is missing, blank or not one of the four.
int dolphinDirectionOf(String ini) {
  final v = int.tryParse((iniGet(ini, 'Android', 'EmulationOrientation') ?? '').trim());
  return kDolphinDirections.any((d) => d.$1 == v) ? v! : 0;
}
String dolphinDirectionLabel(int v) => kDolphinDirections.firstWhere((d) => d.$1 == v, orElse: () => kDolphinDirections.first).$2;

/// Screen direction row on the GameCube / Wii settings panel: read Dolphin.ini, pick, then write only that key (backup first).
Future<void> dolphinScreenDirection(BuildContext c, String pkg) async {
  final t = await _dolphinTree(c, pkg); if (t == null || !c.mounted) return;
  int now;
  try { now = dolphinDirectionOf(await ExtHost.ch.invokeMethod<String>('readRel', {'tree': t, 'path': kDolphinIni}) ?? ''); }
  catch (e) { if (c.mounted) await dolphinFail(c, e, pkg, what: 'read Dolphin\'s settings'); return; }
  if (!c.mounted) return;
  final v = await showPanel<int>(context: c, title: 'Screen direction', builder: (d) => ListView(key: const Key('dolphin_directions'), shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
        for (final e in kDolphinDirections)
          ListTile(key: Key('dir_${e.$1}'), contentPadding: EdgeInsets.zero, leading: Icon(e.$1 == now ? Icons.radio_button_checked : Icons.radio_button_off, size: 20), title: Text(e.$2), subtitle: Text(e.$3), onTap: () => Navigator.pop(d, e.$1)),
        const SizedBox(height: Space.s),
        Text('This is a Dolphin setting, so it applies to GameCube and Wii. After changing it, fully close Dolphin and open it again.', key: const Key('dir_note'), style: Theme.of(d).textTheme.bodySmall),
      ]));
  if (v == null || !c.mounted) return;
  if (!await confirmDolphinClosed(c) || !c.mounted) return;
  try {
    final ini = await ExtHost.ch.invokeMethod<String>('readRel', {'tree': t, 'path': kDolphinIni}) ?? '';
    if (ini.isNotEmpty) await ExtHost.ch.invokeMethod('writeRel', {'tree': t, 'path': 'Config/Dolphin.ini.blackbook-backup', 'text': ini});
    await ExtHost.ch.invokeMethod('writeRel', {'tree': t, 'path': kDolphinIni, 'text': iniSet(ini, 'Android', 'EmulationOrientation', '$v')});
    if (c.mounted) snack(c, 'Screen direction: ${dolphinDirectionLabel(v)}. Fully close Dolphin and open it again. A copy of the old settings is in Config/Dolphin.ini.blackbook-backup.');
  } catch (e) { if (c.mounted) await dolphinFail(c, e, pkg, what: 'change Dolphin\'s settings'); }
}

/// The BlackBook game folders Dolphin hasn't added itself. Dolphin only lists an ISOPathN after it has taken
/// Android's permission for that folder in its own picker, so a matching entry means it can read it. Black Book
/// never writes ISOPath entries: its own folder grant can't be handed on to Dolphin.
List<String> dolphinMissingFolders(String ini) {
  final n = int.tryParse(iniGet(ini, 'General', 'ISOPaths') ?? '') ?? 0;
  final have = [for (var i = 0; i < n + 4; i++) Uri.decodeComponent(iniGet(ini, 'General', 'ISOPath$i') ?? '').toLowerCase()];
  bool has(String f) => have.any((p) => p.endsWith('/games/$f') || p.endsWith(':games/$f') || p.contains('blackbook/games/$f'));
  return [for (final f in ['GameCube', 'Wii']) if (!has(f.toLowerCase())) f];
}

// ───── v2.31.7 Dolphin settings file card (Config/Dolphin.ini) ─────
const kDolphinIniFile = 'Dolphin.ini';

Widget _iniCard(BuildContext d, String pkg) {
  final tt = Theme.of(d).textTheme, ini = PresetStore.i.dolphinIni;
  final ov = ini == null ? null : iniGet(ini, 'Android', 'ShowInputOverlay');
  return Card(key: const Key('dolphin_ini_card'), margin: const EdgeInsets.only(bottom: Space.s), child: Padding(padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.s, Space.xs), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Dolphin settings file', style: TextStyle(fontWeight: FontWeight.w700)),
        Text(ini == null ? 'Config/Dolphin.ini · no copy yet, tap Copy' : 'Config/Dolphin.ini · ${(ini.length / 1024).toStringAsFixed(1)} KB · on-screen controls ${ov == null ? 'default (on)' : ov.toLowerCase() == 'false' ? 'off' : 'on'}', style: tt.bodySmall),
        const SizedBox(height: Space.xs),
        Row(key: const Key('dolphin_ini_actions'), children: [
          _act(d, const Key('ini_copy'), Icons.download_for_offline_outlined, 'Copy', () => _iniFromDolphin(d, pkg)),
          _act(d, const Key('ini_save'), Icons.download_outlined, 'Save', () => _iniDo(d, (t) async { final w = await saveToDownloads(Uint8List.fromList(utf8.encode(t)), kDolphinIniFile, 'text/plain'); if (d.mounted) snack(d, 'Saved to $w'); })),
          _act(d, const Key('ini_share'), Icons.share_outlined, 'Share', () => _iniDo(d, (t) => shareBytes(Uint8List.fromList(utf8.encode(t)), kDolphinIniFile, 'text/plain', text: 'Dolphin settings (Dolphin.ini)'))),
          _act(d, const Key('ini_put'), Icons.input, 'To Dolphin', () => _iniDo(d, (t) => _iniToDolphin(d, pkg, t))),
        ]),
        FileContents('dolphin_ini', () async { final t = PresetStore.i.dolphinTree; if (t == null) return PresetStore.i.dolphinIni; return await _readRel(t, kDolphinIni) ?? PresetStore.i.dolphinIni; }),
      ])));
}

Future<void> _iniDo(BuildContext c, Future<void> Function(String) f) async {
  final t = PresetStore.i.dolphinIni;
  if (t == null) { snack(c, 'Tap Copy first to take a copy from Dolphin'); return; }
  try { await f(t); } catch (e) { if (c.mounted) snack(c, plainError(e)); }
}

Future<void> _iniFromDolphin(BuildContext c, String pkg) async {
  final t = await _dolphinTree(c, pkg); if (t == null || !c.mounted) return;
  try {
    final s = await ExtHost.ch.invokeMethod<String>('readRel', {'tree': t, 'path': kDolphinIni});
    if (!c.mounted) return;
    if (s == null || s.isEmpty) { snack(c, 'Dolphin hasn\'t saved its settings yet. Open Dolphin once, then try again.'); return; }
    if (s.length > kPresetMax) { snack(c, 'That settings file is unexpectedly big'); return; }
    await PresetStore.i.setDolphinIni(s);
    if (c.mounted) snack(c, 'Copied Dolphin.ini from Dolphin');
  } catch (e) { if (c.mounted) await dolphinFail(c, e, pkg, what: 'read Dolphin\'s settings'); }
}

Future<void> _iniToDolphin(BuildContext c, String pkg, String text) async {
  final ok = await showPanel<bool>(context: c, title: 'Put Dolphin.ini back?', builder: (d) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
        const Text('Close Dolphin first (swipe it away from recent apps), or it may put its own settings back. The current file is saved as Config/Dolphin.ini.blackbook-backup first.'),
        const SizedBox(height: Space.s),
        Row(children: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')), const Spacer(), FilledButton(key: const Key('ini_put_ok'), onPressed: () => Navigator.pop(d, true), child: const Text('Put in Dolphin'))]),
      ]));
  if (ok != true || !c.mounted) return;
  final t = await _dolphinTree(c, pkg); if (t == null || !c.mounted) return;
  try {
    final cur = await ExtHost.ch.invokeMethod<String>('readRel', {'tree': t, 'path': kDolphinIni}) ?? '';
    if (cur.isNotEmpty) await ExtHost.ch.invokeMethod('writeRel', {'tree': t, 'path': 'Config/Dolphin.ini.blackbook-backup', 'text': cur});
    await ExtHost.ch.invokeMethod('writeRel', {'tree': t, 'path': kDolphinIni, 'text': text});
    if (c.mounted) snack(c, 'Dolphin.ini put back. The old one is in Config/Dolphin.ini.blackbook-backup.');
  } catch (e) { if (c.mounted) await dolphinFail(c, e, pkg, what: 'write Dolphin\'s settings'); }
}

/// Card key: the name, plus _wii for a Wii Remote profile so a GameCube and a Wii profile can share a name.
String presetKey(PadPreset x) => x.kind == 'wiimote' ? '${x.name}_wii' : x.name;

Widget _presetCard(BuildContext d, PadPreset x, bool dol, String p, {bool builtIn = false}) {
  final tt = Theme.of(d).textTheme, k = presetKey(x);
  return Card(key: Key('preset_$k'), margin: const EdgeInsets.only(bottom: Space.s), child: Padding(padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.s, Space.xs), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(x.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                Text('${kPresetKinds[x.kind]} · ${x.fileName}', style: tt.bodySmall),
                const SizedBox(height: Space.xs),
                // v2.31.6: five equal slots, same order on every card, quiet colours
                Row(key: Key('preset_actions_$k'), children: [
                  _act(d, Key('preset_put_$k'), Icons.input, dol ? 'To Dolphin' : 'Steps', () => dol ? _putInDolphin(d, x, p) : _aetherSteps(d, x)),
                  _act(d, Key('preset_save_$k'), Icons.download_outlined, 'Save', () => savePresetToDownloads(d, x)),
                  _act(d, Key('preset_share_$k'), Icons.share_outlined, 'Share', () => sharePreset(x)),
                  _act(d, Key('preset_send_$k'), Icons.send_outlined, 'Send', () => _send(d, x)),
                  if (!builtIn) _act(d, Key('preset_del_$k'), Icons.delete_outline, 'Remove', () => PresetStore.i.remove(x)),
                ]),
                if (dol && x.kind != 'aether') ...[
                  // v2.35.1 one-tap Apply to port
                  Align(alignment: Alignment.centerLeft, child: TextButton.icon(key: Key('preset_port_$k'), icon: const Icon(Icons.gamepad_outlined, size: 18), label: Text(x.kind == 'wiimote' ? 'Apply to Wii Remote…' : 'Apply to port…'), onPressed: () => applyToPortFlow(d, x, p))),
                  _autoApplyRow(d, x),
                ],
                FileContents('preset_$k', () async => x.text, kind: x.kind),
              ])));
}


/// v2.31.12: the Dolphin settings file card on its own slide-up panel (Extra tools).
Future<void> dolphinIniPanel(BuildContext c, String pkg, {bool demo = false}) async {
  if (!demo) await PresetStore.i.load();
  if (!c.mounted) return;
  await showPanel(context: c, title: 'Dolphin settings file', builder: (d) => ListenableBuilder(listenable: PresetStore.i, builder: (d, _) => ListView(key: const Key('dolphin_ini_panel'), shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
        Text('Dolphin.ini holds Dolphin\'s own settings, including the on-screen controls. Keep a copy, share it, or put it back.', style: Theme.of(d).textTheme.bodySmall),
        const SizedBox(height: Space.s),
        _iniCard(d, pkg),
      ])));
}

/// A numbered steps panel (shared with the set-up flows).
Future<void> showSteps(BuildContext c, String title, List<String> s) => _steps(c, title, s);

// ───── v2.35.1 Show contents / Apply to port / Auto-apply on launch ─────

/// The keys of an ini file, grouped by section, in file order ('' = keys before any section).
List<(String, List<(String, String)>)> iniSections(String text) {
  final out = <(String, List<(String, String)>)>[];
  List<(String, String)>? cur;
  for (final l in text.replaceFirst('\uFEFF', '').split(RegExp(r'\r?\n'))) {
    final t = l.trim();
    if (t.isEmpty || t.startsWith(';') || t.startsWith('#')) continue;
    if (t.startsWith('[') && t.endsWith(']')) { cur = []; out.add((t.substring(1, t.length - 1), cur)); continue; }
    final e = t.indexOf('=');
    if (e < 0) continue;
    if (cur == null) { cur = []; out.add(('', cur)); }
    cur.add((t.substring(0, e).trim(), t.substring(e + 1).trim()));
  }
  return out;
}

/// The Buttons/ keys Dolphin expects for a GameCube pad or a Wii Remote.
const kGcButtons = ['A', 'B', 'X', 'Y', 'Z', 'Start'];
const kWiiButtons = ['A', 'B', '1', '2', '-', '+', 'Home'];

/// Missing Buttons/ keys in a section (kind from the section name: GCPadN / WiimoteN / a profile's [Profile]).
List<String> missingButtons(String section, List<(String, String)> keys, {String? kind}) {
  final s = section.toLowerCase();
  final k = kind ?? (s.startsWith('gcpad') ? 'gcpad' : s.startsWith('wiimote') ? 'wiimote' : null);
  if (k == null) return const [];
  final have = {for (final (a, v) in keys) if (v.isNotEmpty) a.toLowerCase()};
  return [for (final b in k == 'gcpad' ? kGcButtons : kWiiButtons) if (!have.contains('buttons/${b.toLowerCase()}')) b];
}

/// A small "Show contents" dropdown: reads the live file when opened (and on Refresh) and lists its keys.
class FileContents extends StatefulWidget {
  final String id;
  final Future<String?> Function() read;
  final String? kind;
  const FileContents(this.id, this.read, {super.key, this.kind});
  @override
  State<FileContents> createState() => _FCState();
}

class _FCState extends State<FileContents> {
  bool open = false, busy = false;
  String? text, err;
  DateTime? at;
  Future<void> _load() async {
    setState(() => busy = true);
    try { text = await widget.read(); err = null; } catch (e) { err = plainError(e, what: 'read the file'); }
    at = DateTime.now();
    if (mounted) setState(() => busy = false);
  }
  @override
  Widget build(BuildContext c) {
    final tt = Theme.of(c).textTheme, muted = Theme.of(c).colorScheme.onSurfaceVariant;
    const mono = TextStyle(fontFamily: 'monospace', fontSize: 11.5, height: 1.35);
    final secs = text == null ? const <(String, List<(String, String)>)>[] : iniSections(text!);
    final n = secs.fold<int>(0, (a, s) => a + s.$2.length);
    String hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      InkWell(
          key: Key('show_${widget.id}'),
          onTap: () { setState(() => open = !open); if (open && text == null) _load(); },
          child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [
            Icon(open ? Icons.expand_less : Icons.expand_more, size: 18, color: muted),
            const SizedBox(width: 4),
            Text(open ? 'Hide contents' : 'Show contents', style: tt.labelMedium?.copyWith(color: muted)),
            const Spacer(),
            if (open && at != null) Text('$n keys · read ${hm(at!)}', key: Key('fc_meta_${widget.id}'), style: tt.labelSmall?.copyWith(color: muted)),
            if (open) IconButton(key: Key('fc_refresh_${widget.id}'), visualDensity: VisualDensity.compact, iconSize: 18, tooltip: 'Read again', onPressed: busy ? null : _load, icon: const Icon(Icons.refresh)),
          ]))),
      if (open)
        Container(
            key: Key('fc_body_${widget.id}'),
            width: double.infinity,
            constraints: const BoxConstraints(maxHeight: 320),
            padding: const EdgeInsets.all(Space.s),
            decoration: BoxDecoration(color: Theme.of(c).colorScheme.surfaceContainerHighest.withValues(alpha: .5), borderRadius: BorderRadius.circular(Radii.m)),
            child: busy
                ? const Center(child: Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator(strokeWidth: 2)))
                : err != null
                    ? Text(err!, style: mono.copyWith(color: AppColors.danger))
                    : (text == null || text!.trim().isEmpty)
                        ? Text('The file is empty or not there yet.', style: mono.copyWith(color: muted))
                        : SingleChildScrollView(child: SelectionArea(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            for (final (s, keys) in secs) ...[
                              Text(s.isEmpty ? '(no section)' : '[$s] · ${keys.length}', style: mono.copyWith(fontWeight: FontWeight.w800)),
                              for (final (k, v) in keys) Text('  $k = $v', style: mono),
                              for (final b in missingButtons(s, keys, kind: s.toLowerCase() == 'profile' ? widget.kind : null))
                                Text('  Buttons/$b  — missing', key: Key('fc_missing_${widget.id}_$b'), style: mono.copyWith(color: AppColors.danger, fontWeight: FontWeight.w700)),
                              const SizedBox(height: 4),
                            ],
                          ])))),
    ]);
  }
}

/// Writes [profile] into GCPadNew.ini [GCPadN] or WiimoteNew.ini [WiimoteN] (Source = 1 for Wii), backup first,
/// then READS IT BACK and checks the Buttons/ keys are there. UI-free for tests. Returns true when verified.
Future<bool> applyProfileToPort(Future<String?> Function(String path) read, Future<void> Function(String path, String text) write, String kind, String profile, int port) async {
  final wii = kind == 'wiimote', file = wii ? 'Config/WiimoteNew.ini' : 'Config/GCPadNew.ini', sec = wii ? 'Wiimote$port' : 'GCPad$port';
  final cur = await read(file) ?? '';
  if (cur.isNotEmpty) await write('$file.blackbook-backup', cur);
  final body = profileBody(profile.replaceFirst('\uFEFF', ''));
  await write(file, iniReplaceSection(cur, sec, wii ? [...body.where((l) => !l.toLowerCase().startsWith('source')), 'Source = 1'] : body));
  final back = await read(file) ?? '';
  final keys = iniSections(back).where((s) => s.$1.toLowerCase() == sec.toLowerCase()).map((s) => s.$2).firstOrNull ?? const [];
  return hasButtonKeys(back, sec) && missingButtons(sec, keys).isEmpty && (!wii || keys.any((k) => k.$1.toLowerCase() == 'source' && k.$2 == '1'));
}

Future<String?> _readRel(String t, String path) => ExtHost.ch.invokeMethod<String>('readRel', {'tree': t, 'path': path});
Future<void> _writeRel(String t, String path, String text) async => ExtHost.ch.invokeMethod('writeRel', {'tree': t, 'path': path, 'text': text});

/// One tap: pick the port (1 by default), close-Dolphin check, write, read back.
Future<void> applyToPortFlow(BuildContext c, PadPreset x, String pkg) async {
  final wii = x.kind == 'wiimote';
  final ps = await pickOption(c, wii ? 'Apply to which Wii Remote?' : 'Apply to which port?', [
    for (var i = 1; i <= 4; i++) Opt('$i', wii ? 'Wii Remote $i' : 'Port $i', wii ? Icons.sports_esports_outlined : Icons.gamepad_outlined, sub: i == 1 ? 'Player 1 (usual)' : null, key: Key('port_$i')),
  ]);
  final port = int.tryParse(ps ?? '');
  if (port == null || !c.mounted) return;
  if (!await confirmDolphinClosed(c) || !c.mounted) return;
  final t = await _dolphinTree(c, pkg); if (t == null || !c.mounted) return;
  try {
    final ok = await applyProfileToPort((p) => _readRel(t, p), (p, s) => _writeRel(t, p, s), x.kind, x.text, port);
    if (c.mounted) snack(c, ok ? '"${x.name}" is on ${wii ? 'Wii Remote' : 'port'} $port. Checked: the file has all its buttons. Old file kept as .blackbook-backup.' : 'Written, but the read-back is missing buttons. Close Dolphin fully and try again.');
  } catch (e) { if (c.mounted) await dolphinFail(c, e, pkg, what: 'write the controller file'); }
}

/// Optional: re-apply a chosen profile to its port right before Black Book launches a Dolphin game.
class DolphinAutoApply {
  static const _k = 'bb_dolphin_autoapply_v2351';
  static Future<(String, int)?> get() async {
    try { final s = (await SharedPreferences.getInstance()).getString(_k); if (s == null) return null; final j = jsonDecode(s) as Map; return ('${j['id']}', (j['port'] as num).toInt()); } catch (_) { return null; }
  }
  static Future<void> set(String? id, int port) async {
    final p = await SharedPreferences.getInstance();
    if (id == null) { await p.remove(_k); } else { await p.setString(_k, jsonEncode({'id': id, 'port': port})); }
    PresetStore.i.ping();
  }
}

/// Called by the launcher before a Dolphin game starts. Quiet: never blocks the launch. Returns what it did.
Future<String?> autoApplyBeforeLaunch() async {
  final a = await DolphinAutoApply.get(); if (a == null) return null;
  await PresetStore.i.load();
  PadPreset? x = PresetStore.i.presets.where((p) => p.id == a.$1).firstOrNull;
  if (x == null && a.$1.startsWith('bb_def_')) {
    final t = a.$1 == 'bb_def_wii' ? await loadDefaultWii() : await loadDefaultGcpad();
    if (t != null) x = PadPreset(id: a.$1, name: kDefaultGcpadName, emu: 'dolphin', kind: a.$1 == 'bb_def_wii' ? 'wiimote' : 'gcpad', text: t);
  }
  final tree = PresetStore.i.dolphinTree;
  if (x == null || tree == null) return null;
  try { return await applyProfileToPort((p) => _readRel(tree, p), (p, s) => _writeRel(tree, p, s), x.kind, x.text, a.$2) ? x.name : null; } catch (_) { return null; }
}

Widget _autoApplyRow(BuildContext d, PadPreset x) => FutureBuilder<(String, int)?>(
    future: DolphinAutoApply.get(),
    builder: (d, snap) {
      final on = snap.data?.$1 == x.id;
      return SwitchListTile(
          key: Key('auto_apply_${presetKey(x)}'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Auto-apply on Dolphin launch'),
          subtitle: Text(on ? 'Put back on ${x.kind == 'wiimote' ? 'Wii Remote' : 'port'} ${snap.data!.$2} before each game' : 'Re-apply this profile before Black Book starts a game'),
          value: on,
          onChanged: (v) async {
            if (!v) { await DolphinAutoApply.set(null, 1); return; }
            final ps = await pickOption(d, 'Auto-apply to which ${x.kind == 'wiimote' ? 'Wii Remote' : 'port'}?', [for (var i = 1; i <= 4; i++) Opt('$i', '${x.kind == 'wiimote' ? 'Wii Remote' : 'Port'} $i', Icons.gamepad_outlined, key: Key('aport_$i'))]);
            final port = int.tryParse(ps ?? '');
            if (port != null) await DolphinAutoApply.set(x.id, port);
          });
    });
