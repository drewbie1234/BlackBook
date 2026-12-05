// v2.28 Players & controllers: up to four Bluetooth / USB game controllers on one phone. Each pad is remembered by its
// stable Android device id and given a player number (1-4) and, if you like, a crew member (for "Who won?").
// Saved on this phone only; nothing here is shared.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'ds.dart';
import 'emu_cores.dart';
import 'emu_store.dart';
import 'team.dart';
import 'controllers.dart';

class PadInfo {
  final String id, name;
  const PadInfo(this.id, this.name);
}

/// How many players a core takes on one phone (SNES and PS1 through a multitap).
int maxLocalPlayers(EmuCore c) => c.id == bsnesCore.id || c.id == pcsxCore.id ? 4 : c.id == clownCore.id ? 2 : 1;
String multitapNote(EmuCore c) => c.id == bsnesCore.id ? 'Players 3 and 4 use the Super Multitap: the game must support it.'
    : c.id == pcsxCore.id ? 'Players 3 and 4 use the PlayStation Multitap: the game must support it.' : '';

const tvTip = 'Play on a TV: plug in a USB-C to HDMI cable, cast with Smart View (Samsung) or Screen mirroring, or use Samsung DeX. '
    'Turn the phone sideways: the game fills the screen, and the on-screen buttons hide while controllers are connected.';

class Players extends ChangeNotifier {
  static Players i = Players();
  static const _k = 'bb_pads_v228';
  /// pad id → (player 0..3, crew member id or '')
  final saved = <String, ({int player, String member, String name})>{};
  List<PadInfo> connected = [];
  bool persist = true, loaded = false;
  /// Test hook / screenshots.
  List<PadInfo>? demo;

  Future<void> load() async {
    if (loaded) return;
    loaded = true;
    if (!persist) return;
    try {
      final j = jsonDecode((await SharedPreferences.getInstance()).getString(_k) ?? '{}') as Map;
      for (final e in j.entries) { final v = e.value as Map; saved['${e.key}'] = (player: ((v['p'] as num?) ?? 0).toInt().clamp(-1, 3), member: '${v['m'] ?? ''}', name: '${v['n'] ?? ''}'); }
    } catch (_) {}
  }

  Future<void> save() async {
    notifyListeners();
    if (!persist) return;
    try { await (await SharedPreferences.getInstance()).setString(_k, jsonEncode({for (final e in saved.entries) e.key: {'p': e.value.player, 'm': e.value.member, 'n': e.value.name}})); } catch (_) {}
  }

  Future<List<PadInfo>> refresh() async {
    await load();
    connected = demo ?? [for (final p in await EmuHost.pads()) PadInfo('${p['id']}', '${p['name']}')].take(4).toList();
    // new pads get the first free player number
    for (final p in connected) {
      if (saved.containsKey(p.id)) continue;
      final used = {for (final q in connected) if (saved[q.id] != null) saved[q.id]!.player};
      final free = [0, 1, 2, 3].firstWhere((n) => !used.contains(n), orElse: () => 0);
      saved[p.id] = (player: free, member: '', name: p.name);
    }
    notifyListeners();
    return connected;
  }

  int playerOf(String pad) => saved[pad]?.player ?? 0;
  String memberOf(String pad) => saved[pad]?.member ?? '';
  void set(String pad, {int? player, String? member}) {
    final o = saved[pad] ?? (player: 0, member: '', name: connected.where((p) => p.id == pad).firstOrNull?.name ?? 'Controller');
    saved[pad] = (player: player ?? o.player, member: member ?? o.member, name: o.name);
    save();
  }

  /// Players in use with the connected pads, capped to what the core takes.
  int activePlayers(EmuCore c) => connected.isEmpty ? 1 : math.min(maxLocalPlayers(c), {for (final p in connected) if (playerOf(p.id) >= 0) playerOf(p.id)}.fold<int>(0, (a, b) => math.max(a, b + 1)));

  /// Crew members picked for the connected pads (for "Who won?").
  List<String> members() => {for (final p in connected) if (memberOf(p.id).isNotEmpty) memberOf(p.id)}.toList();

  /// Before a game starts: options the core needs for players 3-4.
  Map<String, String> startOptions(EmuCore c) => activePlayers(c) > 2 && c.id == pcsxCore.id ? const {'pcsx_rearmed_multitap': 'port 1'} : const {};

  /// After it starts: route pads to ports, plug in the SNES multitap if needed.
  Future<void> apply(EmuCore c) async {
    final max = maxLocalPlayers(c);
    await EmuHost.padPorts({for (final p in connected) if (playerOf(p.id) >= 0 && playerOf(p.id) < max) p.id: playerOf(p.id)});
    if (activePlayers(c) > 2 && c.id == bsnesCore.id) await EmuHost.portDevice(1, 257); // RETRO_DEVICE_JOYPAD_MULTITAP
  }
}

Widget _who(BuildContext c, String what, Key key, int v, int max, void Function(int) set) => Padding(padding: const EdgeInsets.only(bottom: 4), child: Row(key: key, children: [
      SizedBox(width: 110, child: Text(what, style: Theme.of(c).textTheme.bodyMedium)),
      Expanded(child: Wrap(spacing: 6, children: [
        for (var n = 0; n < max; n++) ChoiceChip(label: Text('P${n + 1}'), selected: v == n, visualDensity: VisualDensity.compact, onSelected: (_) => set(n)),
        ChoiceChip(label: const Text('Nobody'), selected: v < 0, visualDensity: VisualDensity.compact, onSelected: (_) => set(-1)),
      ])),
    ]));

const _btnNames = {0: 'B', 1: 'Y', 2: 'Select', 3: 'Start', 4: 'Up', 5: 'Down', 6: 'Left', 7: 'Right', 8: 'A', 9: 'X', 10: 'L', 11: 'R', 12: 'L2', 13: 'R2'};

/// The slide-up panel (Arcade hero and the game's pause panel).
Future<void> showPlayersPanel(BuildContext c, {EmuCore? core, String? console, String? consoleName}) async {
  await Players.i.refresh();
  await Controllers.i.refresh();
  if (!c.mounted) return;
  await showPanel(context: c, title: 'Players & controllers', size: PanelSize.half, builder: (_) => _PlayersPanel(core: core, console: console, consoleName: consoleName));
  await EmuHost.padTest(false);
  if (core != null) { await Players.i.apply(core); if (console != null) await Controllers.i.push(console, join: true); }
}

class _PlayersPanel extends StatefulWidget {
  final EmuCore? core;
  final String? console, consoleName;
  const _PlayersPanel({this.core, this.console, this.consoleName});
  @override
  State<_PlayersPanel> createState() => _PlayersPanelState();
}

class _PlayersPanelState extends State<_PlayersPanel> {
  final pl = Players.i;
  String? testing;
  final last = <String, String>{};
  @override
  void initState() {
    super.initState();
    EmuHost.padHandler = (id, k, down) { if (mounted && down) setState(() => last[id] = _btnNames[k] ?? 'button'); };
  }
  @override
  void dispose() { EmuHost.padHandler = null; super.dispose(); }

  @override
  Widget build(BuildContext c) {
    final ts = TeamStore.i, ctl = Controllers.i;
    final cs = Theme.of(c).colorScheme;
    final max = widget.core == null ? 4 : maxLocalPlayers(widget.core!);
    return ListView(key: const Key('players_panel'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
      Text(widget.core == null ? 'Up to 4 controllers. Super Nintendo and PlayStation take 4 players, Mega Drive 2, Game Boy 1.' : '${widget.core!.name}: up to $max player${max == 1 ? '' : 's'} on this phone. ${multitapNote(widget.core!)}',
          style: Theme.of(c).textTheme.bodySmall),
      const SizedBox(height: Space.s),
      Wrap(spacing: Space.s, children: [
        OutlinedButton.icon(key: const Key('pads_pair'), onPressed: () => pairingPanel(c), icon: const Icon(Icons.bluetooth, size: 18), label: const Text('Pair a controller')),
      ]),
      const SizedBox(height: Space.s),
      _who(c, 'Touch screen', const Key('who_touch'), ctl.touchPlayer, max, (v) => setState(() { ctl.touchPlayer = v; ctl.save(); })),
      _who(c, 'Keyboard', const Key('who_kb'), ctl.kbPlayer, max, (v) => setState(() { ctl.kbPlayer = v; ctl.save(); })),
      SwitchListTile(key: const Key('pads_join'), contentPadding: EdgeInsets.zero, dense: true, title: const Text('Press a button to join'), subtitle: const Text('A controller without a player asks to join when you press a button'), value: ctl.pressToJoin, onChanged: (v) => setState(() { ctl.pressToJoin = v; ctl.save(); })),
      if (pl.connected.isEmpty)
        const Padding(padding: EdgeInsets.symmetric(vertical: Space.m), child: Text('No controllers connected. Pair a Bluetooth controller in Android Settings, or plug one in with USB-C, then reopen this panel.')),
      for (final p in pl.connected)
        Container(
            key: Key('pad_${p.id}'),
            margin: const EdgeInsets.only(bottom: Space.s),
            padding: const EdgeInsets.all(Space.m),
            decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(Radii.l)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.sports_esports, size: 20),
                const SizedBox(width: Space.s),
                Expanded(child: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
                Text(ctl.seen[p.id]?.bus == 'bluetooth' ? 'Bluetooth' : ctl.seen[p.id]?.bus == 'usb' ? 'USB' : '', style: Theme.of(c).textTheme.bodySmall),
              ]),
              Text(ctl.known(p.id).label + (ctl.known(p.id).note == null ? '' : '. ${ctl.known(p.id).note}'), key: Key('pad_kind_${p.id}'), style: Theme.of(c).textTheme.bodySmall),
              Wrap(spacing: 0, children: [
                TextButton(key: Key('pad_test_${p.id}'), onPressed: () => testInputPanel(c, p.id, p.name), child: const Text('Test input')),
                TextButton(key: Key('pad_map_${p.id}'), onPressed: () async { await mapWizardPanel(c, p.id, p.name); if (mounted) setState(() {}); }, child: const Text('Map buttons')),
                if (widget.console != null) TextButton(key: Key('pad_mapc_${p.id}'), onPressed: () async { await mapWizardPanel(c, p.id, p.name, console: widget.console, consoleName: widget.consoleName); if (mounted) setState(() {}); }, child: Text('Map for ${widget.consoleName ?? 'this console'}')),
                if (widget.console != null && ctl.hasRemap(p.id, widget.console!)) TextButton(key: Key('pad_mapc_clear_${p.id}'), onPressed: () => setState(() => ctl.clearConsole(p.id, widget.console!)), child: const Text('Use usual buttons')),
                TextButton(key: Key('pad_sticks_${p.id}'), onPressed: () => stickPanel(c, p.id, p.name), child: const Text('Sticks')),
              ]),
              if (testing == p.id) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(last[p.id] == null ? 'Press any button on this controller…' : 'Pressed: ${last[p.id]}', key: Key('pad_last_${p.id}'), style: const TextStyle(color: AppColors.accent, fontWeight: FontWeight.w700))),
              Wrap(spacing: 6, children: [
                for (var n = 0; n < 4; n++)
                  ChoiceChip(key: Key('pad_p${n + 1}_${p.id}'), label: Text('P${n + 1}'), selected: pl.playerOf(p.id) == n, visualDensity: VisualDensity.compact, onSelected: n >= max ? null : (_) => setState(() => pl.set(p.id, player: n))),
                ChoiceChip(key: Key('pad_none_${p.id}'), label: const Text('Nobody'), selected: pl.playerOf(p.id) < 0, visualDensity: VisualDensity.compact, onSelected: (_) => setState(() => pl.set(p.id, player: -1))),
              ]),
              const SizedBox(height: 4),
              DropdownButton<String>(
                  key: Key('pad_member_${p.id}'),
                  isExpanded: true,
                  value: ts.members[pl.memberOf(p.id)] == null ? '' : pl.memberOf(p.id),
                  items: [const DropdownMenuItem(value: '', child: Text('No team member')), for (final m in ts.active) DropdownMenuItem(value: m.id, child: Text(m.id == ts.selfId ? '${m.name} (you)' : m.name))],
                  onChanged: (v) => setState(() => pl.set(p.id, member: v ?? ''))),
            ])),
      const SizedBox(height: Space.s),
      Row(key: const Key('tv_tip'), crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.tv, size: 18, color: cs.onSurfaceVariant),
        const SizedBox(width: Space.s),
        Expanded(child: Text(tvTip, style: Theme.of(c).textTheme.bodySmall)),
      ]),
    ]);
  }
}
