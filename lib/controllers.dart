// v2.31 Wireless-first controllers: known pads, mapping profiles (per pad, optionally per console), deadzone and
// stick fixes, a keyboard player, press to join, the mapping wizard, the test-input screen and a pairing helper.
// Everything is stored on this phone only; nothing here is shared.
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'ds.dart';
import 'emu_store.dart';
import 'players.dart';

/// Android key codes used below.
abstract final class KC {
  static const up = 19, down = 20, left = 21, right = 22, a = 96, b = 97, x = 99, y = 100, l1 = 102, r1 = 103, l2 = 104, r2 = 105, thumbL = 106, thumbR = 107, start = 108, select = 109;
  static int button(int n) => 187 + n; // KEYCODE_BUTTON_1 = 188 … BUTTON_16 = 203
}

/// Libretro button ids.
abstract final class RB {
  static const b = 0, y = 1, select = 2, start = 3, up = 4, down = 5, left = 6, right = 7, a = 8, x = 9, l = 10, r = 11, l2 = 12, r2 = 13, l3 = 14, r3 = 15;
}

const retroNames = {RB.b: 'B (bottom)', RB.y: 'Y (left)', RB.select: 'Select', RB.start: 'Start', RB.up: 'Up', RB.down: 'Down', RB.left: 'Left', RB.right: 'Right', RB.a: 'A (right)', RB.x: 'X (top)', RB.l: 'L', RB.r: 'R', RB.l2: 'L2', RB.r2: 'R2', RB.l3: 'L3 (left stick press)', RB.r3: 'R3 (right stick press)'};

/// Position-based standard layout (same as the native default): the bottom face button is always B, whatever it's labelled.
const standardKeys = {KC.a: RB.b, KC.b: RB.a, KC.x: RB.y, KC.y: RB.x, KC.l1: RB.l, KC.r1: RB.r, KC.l2: RB.l2, KC.r2: RB.r2, KC.thumbL: RB.l3, KC.thumbR: RB.r3, KC.start: RB.start, KC.select: RB.select, KC.up: RB.up, KC.down: RB.down, KC.left: RB.left, KC.right: RB.right};

/// Cheap USB PlayStation 2 adapters report BUTTON_1..12: 1 △, 2 ○, 3 ✕, 4 □, 5 L2, 6 R2, 7 L1, 8 R1, 9 Select, 10 Start, 11 L3, 12 R3.
final ps2AdapterKeys = {KC.button(1): RB.x, KC.button(2): RB.a, KC.button(3): RB.b, KC.button(4): RB.y, KC.button(5): RB.l2, KC.button(6): RB.r2, KC.button(7): RB.l, KC.button(8): RB.r, KC.button(9): RB.select, KC.button(10): RB.start, KC.button(11): RB.l3, KC.button(12): RB.r3};

/// Keyboard player defaults: arrows, Z/X/A/S, Q/W, Enter, right Shift.
const keyboardKeys = {KC.up: RB.up, KC.down: RB.down, KC.left: RB.left, KC.right: RB.right, 54: RB.b, 52: RB.a, 29: RB.y, 47: RB.x, 45: RB.l, 51: RB.r, 66: RB.start, 60: RB.select};

class KnownPad {
  final String kind, label, pairing;
  final String? note;
  final Map<int, int> keys;
  final int players;
  final bool wireless;
  const KnownPad(this.kind, this.label, {this.pairing = '', this.note, this.keys = standardKeys, this.players = 1, this.wireless = true});
}

/// DualSense / DualShock 4 on Android: Create/Share = Select, Options = Start, PS = pause menu (KEYCODE_BUTTON_MODE),
/// L3 / R3 = THUMBL / THUMBR; the touch-pad click comes from a separate touch-pad device and is sent as BUTTON_16 (Select).
const sonyKeys = {...standardKeys, 203: RB.select};
const _ds4 = KnownPad('ds4', 'PlayStation DualShock 4', keys: sonyKeys, pairing: 'Hold Share and the PS button until the light bar flashes quickly.');
const _ds5 = KnownPad('ds5', 'PlayStation DualSense', keys: sonyKeys, note: 'Create = Select, Options = Start, touch pad click = Select, PS button = pause menu.', pairing: 'Hold Create and the PS button until the light around the touch pad flashes.');
const _xbox = KnownPad('xbox', 'Xbox controller', pairing: 'Turn it on, then hold the small pair button on top until the Xbox button flashes quickly.');
const _eightBitDo = KnownPad('8bitdo', '8BitDo controller', pairing: 'Switch it to its Android / X-input mode (often Start + B or the switch on the back), then hold the pair button for 3 seconds.');
const _switch = KnownPad('switchpro', 'Nintendo Switch Pro Controller', pairing: 'Hold the small sync button on top, next to the USB-C port, until the lights run.', note: 'Nintendo labels A/B and X/Y the other way round. Black Book goes by position, so the bottom button is always the bottom button.');
const _generic = KnownPad('generic', 'Bluetooth controller', pairing: 'Put it in pairing mode (see its instructions; often hold the power or pair button until a light flashes fast).');
final _ps2 = KnownPad('ps2usb', 'USB PlayStation 2 adapter', keys: ps2AdapterKeys, wireless: false, note: 'Uses the adapter layout (△ ○ ✕ □ on buttons 1-4). If a button is wrong, use Map buttons.');
final _ps2twin = KnownPad('ps2twin', 'Twin USB PlayStation 2 adapter', keys: ps2AdapterKeys, players: 2, wireless: false, note: 'Two controllers on one plug: Android shows it as two controllers, one for each port.');
const _ds3 = KnownPad('ds3', 'PlayStation DualShock 3', keys: sonyKeys, wireless: false, note: 'Works with a USB-C OTG cable. Pairing a DualShock 3 over Bluetooth on Android usually doesn\'t work without root, so use the cable.');

/// Which controller is this? By USB vendor:product first, then by name.
KnownPad identify(int vendor, int product, String name) {
  String h(int v) => v.toRadixString(16).padLeft(4, '0');
  final vp = '${h(vendor)}:${h(product)}', n = name.toLowerCase();
  switch (vp) {
    case '0810:0001' || '0079:0006': return _ps2;
    case '0e8f:0003': return _ps2twin;
    case '054c:0268': return _ds3;
    case '054c:05c4' || '054c:09cc' || '054c:0ba0': return _ds4;
    case '054c:0ce6' || '054c:0df2': return _ds5;
    case '057e:2009': return _switch;
  }
  if (vendor == 0x045e || n.contains('xbox')) return _xbox;
  if (vendor == 0x2dc8 || n.contains('8bitdo')) return _eightBitDo;
  if (n.contains('dualsense')) return _ds5;
  if (n.contains('wireless controller') && vendor == 0x054c) return _ds4;
  if (n.contains('pro controller')) return _switch;
  if (n.contains('twin usb')) return _ps2twin;
  if (n.contains('playstation(r)3')) return _ds3;
  return _generic;
}

class PadProfile {
  Map<int, int> keys;
  double dead;
  bool invLY, invRY, rsRx, stickDpad;
  PadProfile({Map<int, int>? keys, this.dead = .15, this.invLY = false, this.invRY = false, this.rsRx = false, this.stickDpad = true}) : keys = keys ?? {...standardKeys};
  Map<String, Object> toMap() => {'keys': {for (final e in keys.entries) '${e.key}': e.value}, 'dead': dead, 'invLY': invLY, 'invRY': invRY, 'rsRx': rsRx, 'stickDpad': stickDpad};
  static PadProfile of(Map m) => PadProfile(keys: {for (final e in ((m['keys'] as Map?) ?? const {}).entries) int.parse('${e.key}'): (e.value as num).toInt()}, dead: ((m['dead'] as num?) ?? .15).toDouble().clamp(0, .6), invLY: m['invLY'] == true, invRY: m['invRY'] == true, rsRx: m['rsRx'] == true, stickDpad: m['stickDpad'] != false);
  PadProfile copy() => PadProfile.of(jsonDecode(jsonEncode(toMap())) as Map);
}

/// The mapping wizard: asks for each button in turn and records the key that was pressed.
class MapWizard {
  static const steps = [RB.up, RB.down, RB.left, RB.right, RB.b, RB.a, RB.y, RB.x, RB.l, RB.r, RB.l2, RB.r2, RB.select, RB.start, RB.l3, RB.r3];
  final keys = <int, int>{};
  int at = 0;
  bool get done => at >= steps.length;
  int get asking => steps[at];
  /// A press: maps it (one key per button; pressing a key already used moves it). Returns false if ignored.
  bool feed(int code) {
    if (done) return false;
    keys.removeWhere((k, v) => k == code);
    keys[code] = steps[at++];
    return true;
  }
  void skip() { if (!done) at++; }
  /// v2.31.1 Back: one step back; that button is asked again (its old key is forgotten). False at the first step.
  bool back() {
    if (at == 0) return false;
    at--;
    keys.removeWhere((k, v) => v == steps[at]);
    return true;
  }
}

class Controllers extends ChangeNotifier {
  static Controllers i = Controllers();
  static const _k = 'bb_controllers_v231';
  bool persist = true, loaded = false;
  /// Keys: 'pad id|*' for every console, 'pad id|console id' to remap one console.
  final profiles = <String, PadProfile>{};
  int kbPlayer = -1, touchPlayer = 0;
  bool pressToJoin = true;
  /// pad id → (vendor, product, name, bus) seen on this phone.
  final seen = <String, ({int vendor, int product, String name, String bus})>{};

  Future<void> load() async {
    if (loaded) return;
    loaded = true;
    if (!persist) return;
    try {
      final j = jsonDecode((await SharedPreferences.getInstance()).getString(_k) ?? '{}') as Map;
      for (final e in ((j['p'] as Map?) ?? const {}).entries) { profiles['${e.key}'] = PadProfile.of(e.value as Map); }
      kbPlayer = ((j['kb'] as num?) ?? -1).toInt(); touchPlayer = ((j['touch'] as num?) ?? 0).toInt(); pressToJoin = j['join'] != false;
    } catch (_) {}
  }

  Future<void> save() async {
    notifyListeners();
    if (!persist) return;
    try { await (await SharedPreferences.getInstance()).setString(_k, jsonEncode({'p': {for (final e in profiles.entries) e.key: e.value.toMap()}, 'kb': kbPlayer, 'touch': touchPlayer, 'join': pressToJoin})); } catch (_) {}
  }

  KnownPad known(String id) { final s = seen[id]; return s == null ? _generic : identify(s.vendor, s.product, s.name); }

  /// The profile a pad uses for a console: its per-console remap, else its own, else the built-in one for its kind.
  PadProfile profileFor(String id, [String? console]) => profiles['$id|${console ?? '*'}'] ?? profiles['$id|*'] ?? PadProfile(keys: {...known(id).keys});
  void setProfile(String id, PadProfile p, {String? console}) { profiles['$id|${console ?? '*'}'] = p; save(); }
  void clearConsole(String id, String console) { profiles.remove('$id|$console'); save(); }
  bool hasRemap(String id, String console) => profiles.containsKey('$id|$console');

  Future<void> refresh() async {
    await load();
    for (final p in Players.i.demo != null ? const <Map>[] : await EmuHost.pads()) {
      seen['${p['id']}'] = (vendor: ((p['vendor'] as num?) ?? 0).toInt(), product: ((p['product'] as num?) ?? 0).toInt(), name: '${p['name']}', bus: '${p['bus'] ?? ''}');
    }
    notifyListeners();
  }

  /// Hand the native side everything it needs for this console.
  Future<void> push(String console, {bool join = false}) async {
    await EmuHost.padProfiles({for (final id in {...seen.keys, ...Players.i.connected.map((p) => p.id)}) id: profileFor(id, console).toMap()},
        kbPort: kbPlayer, kb: {for (final e in keyboardKeys.entries) '${e.key}': e.value}, join: join && pressToJoin);
  }

  /// First free player for a pad that pressed to join (null if all taken).
  int? freeSlot(int max) {
    final used = {for (final p in Players.i.connected) Players.i.playerOf(p.id), if (kbPlayer >= 0) kbPlayer, if (touchPlayer >= 0) touchPlayer};
    for (var n = 0; n < max; n++) { if (!used.contains(n)) return n; }
    return null;
  }
}

/// v2.31.1 hat D-pad (same rule as the native HatDpad): threshold 0.5, diagonals are two directions.
Set<int> hatDirs(double hx, double hy) => {if (hy <= -.5) RB.up, if (hy >= .5) RB.down, if (hx <= -.5) RB.left, if (hx >= .5) RB.right};

/// Low battery: below 15 % and not charging.
bool lowBattery(Map b) => ((b['level'] as num?) ?? 1) < .15 && b['charging'] != true;

// ---------------------------------------------------------------- panels

/// Pairing helper: steps for the kind of controller, then Android's Bluetooth settings.
Future<void> pairingPanel(BuildContext c, {bool demo = false}) => showPanel(context: c, title: 'Pair a controller', size: PanelSize.half, builder: (d) => ListView(key: const Key('pair_panel'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
      Text('1. Put the controller in pairing mode. 2. Tap Open Bluetooth and choose it under available devices. 3. Come back here.', style: Theme.of(d).textTheme.bodyMedium),
      const SizedBox(height: Space.s),
      for (final k in [_ds4, _ds5, _xbox, _eightBitDo, _switch, _generic])
        Padding(padding: const EdgeInsets.only(bottom: Space.s), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.bluetooth, size: 18), const SizedBox(width: Space.s),
          Expanded(child: Text.rich(TextSpan(children: [TextSpan(text: '${k.label}: ', style: const TextStyle(fontWeight: FontWeight.w700)), TextSpan(text: k.pairing)]), style: Theme.of(d).textTheme.bodySmall)),
        ])),
      Text('Wired: USB PlayStation 2 adapters and the DualShock 3 work with a USB-C OTG cable. Pairing a DualShock 3 over Bluetooth on Android usually doesn\'t work without root, so use the cable.', style: Theme.of(d).textTheme.bodySmall),
      const SizedBox(height: Space.m),
      Align(alignment: Alignment.centerRight, child: OutlinedButton.icon(key: const Key('pair_open_bt'), onPressed: demo ? null : () => EmuHost.btSettings(), icon: const Icon(Icons.bluetooth_searching, size: 18), label: const Text('Open Bluetooth'))),
    ]));

/// Mapping wizard (whole slide-up): press each button as asked.
Future<void> mapWizardPanel(BuildContext c, String id, String name, {String? console, String? consoleName}) async {
  await EmuHost.padRaw(true);
  if (!c.mounted) return;
  await showPanel(context: c, title: 'Map buttons: $name', size: PanelSize.half, builder: (_) => _Wizard(id: id, console: console, consoleName: consoleName));
  await EmuHost.padRaw(false);
}

class _Wizard extends StatefulWidget {
  final String id;
  final String? console, consoleName;
  const _Wizard({required this.id, this.console, this.consoleName});
  @override
  State<_Wizard> createState() => _WizardState();
}

class _WizardState extends State<_Wizard> {
  final w = MapWizard();
  StreamSubscription? sub;
  @override
  void initState() {
    super.initState();
    sub = EmuHost.padEvents.stream.listen((e) {
      if (e.$1 == 'padRawKey' && e.$2['id'] == widget.id && e.$2['down'] == true && mounted) setState(() => w.feed((e.$2['code'] as num).toInt()));
    });
  }
  @override
  void dispose() { sub?.cancel(); super.dispose(); }
  void _cancel(BuildContext c) => Navigator.pop(c);
  // v2.31.1: Android back / gesture steps back one button (leaves only from the first); the on-screen buttons are
  // touch-only (no focus), because every controller press is being captured for the mapping.
  @override
  Widget build(BuildContext c) => PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) { if (didPop) return; if (!w.back()) { _cancel(c); } else { setState(() {}); } },
      child: ExcludeFocus(child: ListView(key: const Key('wizard'), shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
        Text(widget.console == null ? 'For every console.' : 'Only for ${widget.consoleName ?? widget.console}.', style: Theme.of(c).textTheme.bodySmall),
        const SizedBox(height: Space.m),
        LinearProgressIndicator(value: w.at / MapWizard.steps.length),
        const SizedBox(height: Space.m),
        Text(w.done ? 'All done.' : 'Press: ${retroNames[w.asking]}', key: const Key('wizard_ask'), style: Theme.of(c).textTheme.titleLarge),
        Text('Step ${w.done ? MapWizard.steps.length : w.at + 1} of ${MapWizard.steps.length}. Use the screen for these buttons: every controller press is taken as the answer.', style: Theme.of(c).textTheme.bodySmall),
        const SizedBox(height: Space.m),
        Wrap(spacing: Space.s, runSpacing: Space.s, alignment: WrapAlignment.spaceBetween, children: [
          TextButton(key: const Key('wizard_cancel'), onPressed: () => _cancel(c), child: const Text('Cancel')),
          TextButton(key: const Key('wizard_back'), onPressed: w.at == 0 ? null : () => setState(() => w.back()), child: const Text('Back')),
          if (!w.done) TextButton(key: const Key('wizard_skip'), onPressed: () => setState(w.skip), child: const Text('Skip')),
          if (w.done) OutlinedButton(key: const Key('wizard_save'), onPressed: () {
            final p = Controllers.i.profileFor(widget.id, widget.console).copy()..keys = {...w.keys};
            Controllers.i.setProfile(widget.id, p, console: widget.console);
            Navigator.pop(c);
          }, child: const Text('Save')),
        ]),
      ])));
}

/// Test input: what Black Book sees from a controller, buttons and sticks.
Future<void> testInputPanel(BuildContext c, String id, String name) async {
  await EmuHost.padRaw(true);
  if (!c.mounted) return;
  await showPanel(context: c, title: 'Test: $name', size: PanelSize.half, builder: (_) => _TestInput(id: id));
  await EmuHost.padRaw(false);
}

class _TestInput extends StatefulWidget {
  final String id;
  const _TestInput({required this.id});
  @override
  State<_TestInput> createState() => _TestInputState();
}

class _TestInputState extends State<_TestInput> {
  final held = <int>{};
  Map axes = const {};
  StreamSubscription? sub;
  @override
  void initState() {
    super.initState();
    final keys = Controllers.i.profileFor(widget.id).keys;
    sub = EmuHost.padEvents.stream.listen((e) {
      if (!mounted || e.$2['id'] != widget.id) return;
      if (e.$1 == 'padRawKey') { final r = keys[(e.$2['code'] as num).toInt()]; if (r != null) setState(() => e.$2['down'] == true ? held.add(r) : held.remove(r)); }
      if (e.$1 == 'padRawAxes') setState(() => axes = (e.$2['axes'] as Map?) ?? const {});
    });
  }
  @override
  void dispose() { sub?.cancel(); super.dispose(); }
  @override
  Widget build(BuildContext c) {
    final cs = Theme.of(c).colorScheme;
    String ax(String k) => ((axes[k] as num?) ?? 0).toStringAsFixed(2);
    return ListView(key: const Key('test_input'), shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
      Text('Press buttons and move the sticks. Lit buttons are what the game will get.', style: Theme.of(c).textTheme.bodySmall),
      const SizedBox(height: Space.m),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final e in retroNames.entries)
          Container(key: Key('ti_${e.key}'), padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), decoration: BoxDecoration(color: held.contains(e.key) ? AppColors.accent.withValues(alpha: .35) : cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(Radii.m)), child: Text(e.value.split(' ').first)),
      ]),
      const SizedBox(height: Space.m),
      Center(child: _DpadView(held: {...held, ...hatDirs(((axes['HAT_X'] as num?) ?? 0).toDouble(), ((axes['HAT_Y'] as num?) ?? 0).toDouble())})),
      const SizedBox(height: Space.m),
      Text('D-pad hat ${ax('HAT_X')}, ${ax('HAT_Y')}   Left stick ${ax('X')}, ${ax('Y')}   Right stick ${ax('Z')}, ${ax('RZ')}   Triggers ${ax('LTRIGGER')}, ${ax('RTRIGGER')}', key: const Key('ti_axes'), style: Theme.of(c).textTheme.bodySmall),
    ]);
  }
}

/// Sticks: deadzone and fixes, for one pad.
Future<void> stickPanel(BuildContext c, String id, String name) => showPanel(context: c, title: 'Sticks: $name', size: PanelSize.half, builder: (_) => _Sticks(id: id));

class _Sticks extends StatefulWidget {
  final String id;
  const _Sticks({required this.id});
  @override
  State<_Sticks> createState() => _SticksState();
}

class _SticksState extends State<_Sticks> {
  late final p = Controllers.i.profileFor(widget.id).copy();
  void put() { Controllers.i.setProfile(widget.id, p); setState(() {}); }
  @override
  Widget build(BuildContext c) => ListView(key: const Key('sticks'), shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
        Text('Dead zone ${(p.dead * 100).round()} %: raise it if a character drifts on its own.', style: Theme.of(c).textTheme.bodySmall),
        Slider(key: const Key('sticks_dead'), value: p.dead, min: 0, max: .6, divisions: 12, onChanged: (v) { p.dead = v; put(); }),
        SwitchListTile(key: const Key('sticks_ly'), contentPadding: EdgeInsets.zero, title: const Text('Flip left stick up / down'), value: p.invLY, onChanged: (v) { p.invLY = v; put(); }),
        SwitchListTile(key: const Key('sticks_ry'), contentPadding: EdgeInsets.zero, title: const Text('Flip right stick up / down'), value: p.invRY, onChanged: (v) { p.invRY = v; put(); }),
        SwitchListTile(key: const Key('sticks_rz'), contentPadding: EdgeInsets.zero, title: const Text('Right stick goes the wrong way'), subtitle: const Text('Some adapters swap its axes'), value: p.rsRx, onChanged: (v) { p.rsRx = v; put(); }),
        SwitchListTile(key: const Key('sticks_dpad'), contentPadding: EdgeInsets.zero, title: const Text('Left stick also moves like the D-pad'), subtitle: const Text('For consoles without sticks'), value: p.stickDpad, onChanged: (v) { p.stickDpad = v; put(); }),
      ]);
}

/// v2.31 what a running game should do about a controller event (kept apart from the screen so it can be tested).
class PadSession {
  final int maxPlayers;
  /// Pads that dropped mid-game: id → player slot kept for them.
  final waiting = <String, int>{};
  final warned = <String>{};
  PadSession(this.maxPlayers);

  /// Returns ('pause', name, slot), ('back', name, slot), ('join', id/name, slot), ('full', name, -1), ('menu', '', -1) or null.
  (String, String, int)? on(String event, Map a) {
    final pl = Players.i;
    switch (event) {
      case 'padsChanged':
        final id = '${a['id']}';
        if (a['event'] == 'removed') {
          final slot = pl.playerOf(id), known = pl.saved.containsKey(id);
          pl.connected.removeWhere((p) => p.id == id);
          if (!known || slot < 0 || slot >= maxPlayers) return null;
          waiting[id] = slot;
          return ('pause', pl.saved[id]?.name ?? 'Controller', slot);
        }
        if (a['event'] == 'added') {
          if (!pl.connected.any((p) => p.id == id)) pl.connected.add(PadInfo(id, '${a['name'] ?? 'Controller'}'));
          final slot = waiting.remove(id);
          if (slot != null) { pl.set(id, player: slot); return ('back', '${a['name'] ?? 'Controller'}', slot); } // same slot as before
        }
        return null;
      case 'padJoin':
        final slot = Controllers.i.freeSlot(maxPlayers);
        final name = '${a['name'] ?? 'Controller'}';
        if (slot == null) return ('full', name, -1);
        final id = '${a['id']}';
        if (!pl.connected.any((p) => p.id == id)) pl.connected.add(PadInfo(id, name));
        pl.set(id, player: slot);
        return ('join', name, slot);
      case 'padMenu':
        return ('menu', '', -1);
    }
    return null;
  }

  /// Names of pads to warn about (each once per game).
  List<String> lowOnes(List<Map> batteries) => [
        for (final b in batteries)
          if (lowBattery(b) && warned.add('${b['id']}')) Players.i.saved['${b['id']}']?.name ?? 'A controller',
      ];
}

/// v2.31.1: the D-pad in Test input, lit per direction (keys or hat).
class _DpadView extends StatelessWidget {
  final Set<int> held;
  const _DpadView({required this.held});
  @override
  Widget build(BuildContext c) {
    final cs = Theme.of(c).colorScheme;
    Widget b(int id, IconData i) => Container(key: Key('ti_dpad_$id'), width: 44, height: 44, decoration: BoxDecoration(color: held.contains(id) ? AppColors.accent.withValues(alpha: .45) : cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(Radii.m)), child: Icon(i, size: 22));
    return Column(key: const Key('ti_dpad'), mainAxisSize: MainAxisSize.min, children: [
      b(RB.up, Icons.keyboard_arrow_up),
      Row(mainAxisSize: MainAxisSize.min, children: [b(RB.left, Icons.keyboard_arrow_left), const SizedBox(width: 44, height: 44), b(RB.right, Icons.keyboard_arrow_right)]),
      b(RB.down, Icons.keyboard_arrow_down),
    ]);
  }
}
