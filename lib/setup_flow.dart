// v2.31.12 Set up flows for the apps that play GameCube / Wii (Dolphin) and PS2 (NetherSX2 / AetherSX2).
// The GameCube / Wii ⚙ panel opens with "Set up Dolphin": five numbered steps that tick themselves where Black Book
// can check (installed, Dolphin.ini, the folder grant) and one main button for the next step. NetherSX2 has no shared
// folder, so its flow ticks "installed" itself and the user ticks the manual steps.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'ds.dart';
import 'ext_emu.dart';
import 'library.dart' show ExtLauncher, getOrOpenApp;
import 'presets.dart';

const _kTaps = 'bb_setup_taps_v23112', _kSeen = 'bb_setup_seen_v23112', _kDone = 'bb_setup_done_v23112';

/// Steps the user said they did (Black Book can't check them until later, or at all).
class SetupMarks {
  static final i = SetupMarks();
  final taps = <String>{};
  final done = <String>{}; // app ids whose flow was last seen complete
  bool _loaded = false;
  Future<void> load() async {
    if (_loaded) return; _loaded = true;
    try { final p = await SharedPreferences.getInstance(); taps.addAll(p.getStringList(_kTaps) ?? const []); done.addAll(p.getStringList(_kDone) ?? const []); } catch (_) {}
  }
  Future<void> tap(String k) async { taps.add(k); try { await (await SharedPreferences.getInstance()).setStringList(_kTaps, taps.toList()); } catch (_) {} }
  Future<void> untap(String k) async { taps.remove(k); try { await (await SharedPreferences.getInstance()).setStringList(_kTaps, taps.toList()); } catch (_) {} }
  Future<void> setDone(String app, bool v) async { v ? done.add(app) : done.remove(app); try { await (await SharedPreferences.getInstance()).setStringList(_kDone, done.toList()); } catch (_) {} }
}

/// What the Dolphin checklist knows. [tree]: 'ok' live, 'none' not connected, 'gone' stale. [ini]: Dolphin.ini, null if unread.
class DolphinState {
  final bool installed, openTapped, foldersTapped;
  final String tree;
  final String? ini, setup;
  const DolphinState({required this.installed, required this.tree, this.ini, this.setup, this.openTapped = false, this.foldersTapped = false});
  bool get connected => tree == 'ok';
  bool get openedOnce => ini != null && ini!.trim().isNotEmpty;
  List<String>? get missingFolders => ini == null ? null : dolphinMissingFolders(ini!);
  bool get foldersOk => missingFolders != null && missingFolders!.isEmpty;
  bool get setUp => setup != null && ini != null && (iniGet(ini!, 'Android', 'ShowInputOverlay') ?? '').toLowerCase() == 'false';
  /// Next step: install, open, folders, connect, setup or done. Until the folder is connected Black Book can't see
  /// inside Dolphin, so steps 2 and 3 go by what the user did, then they're checked for real.
  String get next {
    if (!installed) return 'install';
    if (connected) return !openedOnce ? 'open' : !foldersOk ? 'folders' : !setUp ? 'setup' : 'done';
    return !openTapped ? 'open' : !foldersTapped ? 'folders' : 'connect';
  }
  int get doneCount => [installed, connected ? openedOnce : openTapped, connected && foldersOk, connected, setUp].where((x) => x).length;
}

Future<bool> Function(ExtApp a) isAppInstalled = (a) async { await ExtLauncher.refresh(); return ExtLauncher.pkgFor(a) != null; };

Future<DolphinState> readDolphinState(String pkg, {ExtApp? app}) async {
  bool inst = false;
  try { inst = await isAppInstalled(app ?? extApp('dolphin')); } catch (_) {}
  await PresetStore.i.load();
  await SetupMarks.i.load();
  final t = PresetStore.i.dolphinTree;
  var st = t == null ? 'none' : await checkDolphinTree(t);
  if (st == 'gone') await forgetDolphinTree();
  String? ini;
  if (st == 'ok') {
    try { ini = await ExtHost.ch.invokeMethod<String>('readRel', {'tree': t, 'path': kDolphinIni}) ?? ''; }
    catch (e) { if (isAccessError(e)) { await forgetDolphinTree(); st = 'gone'; } }
  }
  final s = DolphinState(installed: inst, tree: st == 'error' ? 'ok' : st, ini: ini, setup: PresetStore.i.setupDone, openTapped: SetupMarks.i.taps.contains('d_open'), foldersTapped: SetupMarks.i.taps.contains('d_folders'));
  await SetupMarks.i.setDone('dolphin', s.next == 'done');
  return s;
}

/// One row of a checklist.
class SetupStep {
  final String key, title, status;
  final bool done, unknown;
  final Widget? extra;
  const SetupStep(this.key, this.title, this.status, {this.done = false, this.unknown = false, this.extra});
}

/// The uniform checklist: numbered rows with ticks, the next one highlighted, one main button.
class SetupList extends StatelessWidget {
  final String intro, next;
  final List<SetupStep> steps;
  final (String, IconData) primary;
  final VoidCallback? onPrimary, onAgain;
  final bool busy;
  const SetupList({super.key, required this.intro, required this.steps, required this.next, required this.primary, this.onPrimary, this.onAgain, this.busy = false});
  @override
  Widget build(BuildContext c) {
    final tt = Theme.of(c).textTheme, sc = Theme.of(c).colorScheme;
    return Column(key: const Key('setup_list'), crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(intro, style: tt.bodySmall),
      const SizedBox(height: Space.xs),
      for (var n = 0; n < steps.length; n++)
        Padding(key: Key('dstep_${steps[n].key}'), padding: const EdgeInsets.symmetric(vertical: 6), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox.square(dimension: 26, child: steps[n].done
              ? Icon(Icons.check_circle, key: Key('dtick_${steps[n].key}'), color: AppColors.parts, size: 24)
              : CircleAvatar(radius: 12, backgroundColor: next == steps[n].key ? sc.primary : sc.surfaceContainerHighest, child: Text('${n + 1}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: next == steps[n].key ? sc.onPrimary : sc.onSurfaceVariant)))),
          const SizedBox(width: Space.m),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(steps[n].title, style: TextStyle(fontWeight: FontWeight.w700, color: steps[n].done ? sc.onSurfaceVariant : null)),
            Text(steps[n].status, key: Key('dstatus_${steps[n].key}'), style: tt.bodySmall?.copyWith(color: steps[n].unknown ? sc.onSurfaceVariant : null)),
            ?steps[n].extra,
          ])),
        ])),
      const SizedBox(height: Space.s),
      Row(children: [
        Expanded(child: FilledButton.icon(key: const Key('dolphin_next'), icon: busy ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Icon(primary.$2, size: 18), label: Text(primary.$1), onPressed: busy || next == 'done' ? null : onPrimary)),
        if (next == 'done' && onAgain != null) ...[const SizedBox(width: Space.s), TextButton(key: const Key('dolphin_again'), onPressed: busy ? null : onAgain, child: const Text('Apply again'))],
      ]),
    ]);
  }
}

// ───── Dolphin ─────
class DolphinChecklist extends StatefulWidget {
  final String pkg;
  final DolphinState? demo;
  const DolphinChecklist({super.key, required this.pkg, this.demo});
  @override
  State<DolphinChecklist> createState() => _DolphinChecklistState();
}

class _DolphinChecklistState extends State<DolphinChecklist> with WidgetsBindingObserver {
  DolphinState? s;
  bool busy = false;
  @override
  void initState() { super.initState(); WidgetsBinding.instance.addObserver(this); _load(); }
  @override
  void dispose() { WidgetsBinding.instance.removeObserver(this); super.dispose(); }
  @override
  void didChangeAppLifecycleState(AppLifecycleState st) { if (st == AppLifecycleState.resumed) _load(); } // back from Dolphin, the store or the picker
  Future<void> _load() async {
    if (widget.demo != null) { setState(() => s = widget.demo); return; }
    final x = await readDolphinState(widget.pkg);
    if (mounted) setState(() => s = x);
  }
  Future<void> _run(Future<void> Function() f) async { setState(() => busy = true); try { await f(); } finally { if (mounted) { setState(() => busy = false); await _load(); } } }

  Future<void> _do(String step) => _run(() async {
        final c = context, p = ExtLauncher.pkgFor(extApp('dolphin')) ?? widget.pkg;
        switch (step) {
          case 'install': await getOrOpenApp(c, extApp('dolphin'));
          case 'open': await SetupMarks.i.tap('d_open'); await ExtHost.open(p);
          case 'folders':
            await showSteps(c, 'Add your game folders in Dolphin', ['In Dolphin\'s game list, tap + (Add folder).', 'Open BlackBook › Games › GameCube, then Use this folder.', 'Do the same for BlackBook › Games › Wii.', 'Come back here. Black Book checks them after step 4.']);
            await SetupMarks.i.tap('d_folders');
            await ExtHost.open(p);
          case 'connect': await connectDolphinFolder(c, p);
          case 'setup': await setupDolphin(c, p);
        }
      });

  @override
  Widget build(BuildContext c) {
    final x = s, tt = Theme.of(c).textTheme;
    if (x == null) return const Padding(padding: EdgeInsets.all(Space.l), child: Center(child: SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2))));
    final mf = x.missingFolders;
    final steps = [
      SetupStep('install', 'Install Dolphin', x.installed ? 'Installed' : 'Not on this phone yet. Get it free from the Play Store', done: x.installed),
      SetupStep('open', 'Open Dolphin once', x.connected ? (x.openedOnce ? 'Done' : 'Open it once so it makes its settings, then come back') : x.openTapped ? 'Opened. Checked after step 4' : 'So it makes its settings. Then come back here',
          done: x.connected ? x.openedOnce : x.openTapped, unknown: !x.connected && x.openTapped),
      SetupStep('folders', 'Add your game folders in Dolphin', mf == null ? (x.foldersTapped ? 'Checked after step 4' : 'BlackBook › Games › GameCube and Wii') : 'GameCube ${mf.contains('GameCube') ? '✗' : '✓'}  Wii ${mf.contains('Wii') ? '✗' : '✓'}',
          done: x.foldersOk, unknown: mf == null),
      SetupStep('connect', 'Connect Dolphin\'s folder', x.connected ? 'Connected and working' : x.tree == 'gone' ? 'Needs connecting again (Dolphin was reinstalled)' : 'Android asks once. Pick "Dolphin", then Use this folder', done: x.connected),
      SetupStep('setup', 'Apply settings and controls', x.setUp ? 'Done: ${x.setup}' : 'PS5 DualSense controls for GameCube and Wii, no on-screen buttons', done: x.setUp,
          extra: x.next == 'setup' || x.setUp ? Padding(padding: const EdgeInsets.only(top: 2), child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text('Close Dolphin first.', key: const Key('dclose_note'), style: tt.bodySmall),
            TextButton(key: const Key('dappinfo'), style: TextButton.styleFrom(visualDensity: VisualDensity.compact), onPressed: () => ExtHost.ch.invokeMethod('appInfo', {'pkg': widget.pkg}), child: const Text('App info (Force stop)')),
          ])) : null),
    ];
    final primary = switch (x.next) {
      'install' => ('Get Dolphin', Icons.shop_outlined),
      'open' => ('Open Dolphin', Icons.open_in_new),
      'folders' => ('Add game folders in Dolphin', Icons.create_new_folder_outlined),
      'connect' => ('Connect Dolphin\'s folder', Icons.folder_open),
      'setup' => ('Apply settings and controls', Icons.auto_fix_high),
      _ => ('All set', Icons.check),
    };
    return Column(key: const Key('dolphin_checklist'), children: [
      SetupList(intro: 'Five steps to play GameCube and Wii. The ticks check themselves.', steps: steps, next: x.next, primary: primary, busy: busy, onPrimary: () => _do(x.next), onAgain: () => _do('setup')),
    ]);
  }
}

// ───── NetherSX2 / AetherSX2 ─────
class Ps2State {
  final bool installed, opened, controls;
  const Ps2State({required this.installed, this.opened = false, this.controls = false});
  String get next => !installed ? 'install' : !opened ? 'open' : !controls ? 'controls' : 'done';
}

class Ps2Checklist extends StatefulWidget {
  final Ps2State? demo;
  const Ps2Checklist({super.key, this.demo});
  @override
  State<Ps2Checklist> createState() => _Ps2ChecklistState();
}

class _Ps2ChecklistState extends State<Ps2Checklist> with WidgetsBindingObserver {
  Ps2State? s;
  bool busy = false;
  @override
  void initState() { super.initState(); WidgetsBinding.instance.addObserver(this); _load(); }
  @override
  void dispose() { WidgetsBinding.instance.removeObserver(this); super.dispose(); }
  @override
  void didChangeAppLifecycleState(AppLifecycleState st) { if (st == AppLifecycleState.resumed) _load(); }
  Future<void> _load() async {
    if (widget.demo != null) { setState(() => s = widget.demo); return; }
    var inst = false;
    try { inst = await isAppInstalled(extApp('nethersx2')); } catch (_) {}
    await SetupMarks.i.load();
    final x = Ps2State(installed: inst, opened: SetupMarks.i.taps.contains('p_open'), controls: SetupMarks.i.taps.contains('p_controls'));
    await SetupMarks.i.setDone('nethersx2', x.next == 'done');
    if (mounted) setState(() => s = x);
  }
  Future<void> _do(String step) async {
    setState(() => busy = true);
    final c = context, a = extApp('nethersx2');
    try {
      switch (step) {
        case 'install': await getOrOpenApp(c, a);
        case 'open':
          await showSteps(c, 'Open NetherSX2 once', ['Open it and follow its own set-up. It asks for a PS2 BIOS: use one copied from your own console (Black Book never supplies one).', 'When it asks for a games folder, pick BlackBook › Games › PS2.', 'Come back here.']);
          await SetupMarks.i.tap('p_open');
          final p = ExtLauncher.pkgFor(a); if (p != null) await ExtHost.open(p);
        case 'controls':
          await showSteps(c, 'Controls in NetherSX2', ['Settings › Controller Settings: map your controller (Automatic mapping usually works).', 'Touchscreen › Touchscreen Controller View › None, so the on-screen buttons go away.', 'Optional: Save Profile, then add it in Extra tools › Controller presets to keep and share it.', 'NetherSX2 has no shared folder, so Black Book can\'t check this. You tick it.']);
          await SetupMarks.i.tap('p_controls');
      }
    } finally { if (mounted) { setState(() => busy = false); await _load(); } }
  }
  @override
  Widget build(BuildContext c) {
    final x = s;
    if (x == null) return const Padding(padding: EdgeInsets.all(Space.l), child: Center(child: SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2))));
    return Column(key: const Key('ps2_checklist'), children: [
      SetupList(intro: 'Three steps to play PS2. Black Book ticks the first; you tick the others (it can\'t look inside NetherSX2).', next: x.next, busy: busy,
          steps: [
            SetupStep('install', 'Install NetherSX2', x.installed ? 'Installed' : 'Not on this phone yet', done: x.installed),
            SetupStep('open', 'Open it once: BIOS and games folder', x.opened ? 'Done (you ticked this)' : 'Your own console\'s BIOS, and BlackBook › Games › PS2', done: x.opened, unknown: x.opened),
            SetupStep('controls', 'Controls and no on-screen buttons', x.controls ? 'Done (you ticked this)' : 'Set in NetherSX2\'s Controller Settings', done: x.controls, unknown: x.controls),
          ],
          primary: switch (x.next) { 'install' => ('Get NetherSX2', Icons.shop_outlined), 'open' => ('Open NetherSX2', Icons.open_in_new), 'controls' => ('Show the controls steps', Icons.sports_esports_outlined), _ => ('All set', Icons.check) },
          onPrimary: () => _do(x.next),
          onAgain: () async { await SetupMarks.i.untap('p_open'); await SetupMarks.i.untap('p_controls'); await _load(); }),
    ]);
  }
}

/// The set-up flow panel: "Set up Dolphin" / "Set up NetherSX2".
Future<void> setupFlowPanel(BuildContext c, ExtApp a, {DolphinState? demoDolphin, Ps2State? demoPs2}) => showPanel(
    context: c,
    title: a.id == 'dolphin' ? 'Set up Dolphin' : 'Set up NetherSX2',
    size: PanelSize.half,
    builder: (d) => ListView(key: const Key('setup_flow'), shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
          if (a.id == 'dolphin') DolphinChecklist(pkg: ExtLauncher.pkgFor(a) ?? a.pkgs.first, demo: demoDolphin) else Ps2Checklist(demo: demoPs2),
        ]));

bool setupKnownDone(ExtApp a) => SetupMarks.i.done.contains(a.id);

/// Open the flow automatically: the first time the ⚙ panel opens ([reason] 'settings'), or on Play while set-up isn't
/// finished (once). Returns true if it opened.
Future<bool> maybeAutoSetup(BuildContext c, ExtApp a, String reason) async {
  if (a.id != 'dolphin' && a.id != 'nethersx2') return false;
  await SetupMarks.i.load();
  if (setupKnownDone(a)) return false;
  final k = '${a.id}_$reason';
  final p = await SharedPreferences.getInstance();
  final seen = p.getStringList(_kSeen) ?? const <String>[];
  if (seen.contains(k)) return false;
  await p.setStringList(_kSeen, [...seen, k]);
  if (!c.mounted) return false;
  await setupFlowPanel(c, a);
  return true;
}

/// The row at the top of the ⚙ panel: "Dolphin: all set ✓" or "Set up Dolphin · not finished".
class SetupRow extends StatelessWidget {
  final ExtApp a;
  const SetupRow(this.a, {super.key});
  @override
  Widget build(BuildContext c) {
    final ok = setupKnownDone(a), name = a.id == 'dolphin' ? 'Dolphin' : 'NetherSX2';
    final sc = Theme.of(c).colorScheme;
    return Material(key: Key(ok ? 'setup_row_done' : 'setup_row_todo'), color: ok ? sc.surfaceContainerHigh : sc.primaryContainer, borderRadius: BorderRadius.circular(Radii.m),
        child: InkWell(borderRadius: BorderRadius.circular(Radii.m), onTap: () => setupFlowPanel(c, a), child: Padding(padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.s), child: Row(children: [
          Icon(ok ? Icons.check_circle : Icons.playlist_add_check, color: ok ? AppColors.parts : sc.onPrimaryContainer),
          const SizedBox(width: Space.m),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(ok ? '$name: all set ✓' : 'Set up $name', style: TextStyle(fontWeight: FontWeight.w700, color: ok ? null : sc.onPrimaryContainer)),
            Text(ok ? 'Tap to check or apply again' : 'A few steps, once. Tap to carry on', style: Theme.of(c).textTheme.bodySmall?.copyWith(color: ok ? null : sc.onPrimaryContainer)),
          ])),
          Icon(Icons.chevron_right, color: ok ? null : sc.onPrimaryContainer),
        ]))));
  }
}
