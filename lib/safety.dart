// v2.34 Step safety: PPE (symbols, multi-select, custom, recents), De-energise, LOTO (per-machine isolation points)
// and Torque (Nm, tool, pattern, bolts, recorded actuals). One structured record per step, for jobs and SOPs.
// Old SOP text fields (ppe / loto / tq) are read into it and kept written for older versions and exports.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ds.dart';
import 'hub.dart' show askText;

// ───────────────────────── catalogue ─────────────────────────
class PpeItem {
  final String id, label;
  final IconData icon;
  const PpeItem(this.id, this.label, this.icon);
}

const kPpe = <PpeItem>[
  PpeItem('gloves', 'Gloves', Icons.back_hand),
  PpeItem('glasses', 'Safety glasses', Icons.remove_red_eye),
  PpeItem('ears', 'Ear defenders', Icons.headphones),
  PpeItem('hivis', 'Hi-vis', Icons.checkroom),
  PpeItem('face', 'Face shield', Icons.face),
  PpeItem('boots', 'Safety boots', Icons.directions_walk),
  PpeItem('mask', 'Respirator / mask', Icons.masks),
  PpeItem('hardhat', 'Hard hat', Icons.engineering),
  PpeItem('harness', 'Harness', Icons.paragliding),
  PpeItem('apron', 'Apron', Icons.dry_cleaning),
  PpeItem('arc', 'Arc flash kit', Icons.local_fire_department),
];

/// Symbols a custom PPE item can use (const, so release builds keep them).
const kPpeIcons = <IconData>[Icons.shield, Icons.health_and_safety, Icons.warning_amber, Icons.science, Icons.local_fire_department, Icons.bolt, Icons.ac_unit, Icons.water_drop, Icons.construction, Icons.clean_hands, Icons.sanitizer, Icons.visibility];

/// Energy sources for De-energise.
const kEnergy = <(String, IconData)>[('Electrical', Icons.bolt), ('Pneumatic', Icons.air), ('Hydraulic', Icons.opacity), ('Stored energy', Icons.compress), ('Gravity / raised parts', Icons.vertical_align_bottom), ('Thermal', Icons.thermostat), ('Chemical', Icons.science)];
const kLotoSuggest = ['Main isolator', 'Air supply valve', 'Hydraulic power unit', 'Coolant pump', 'Control power', 'Personal lock'];
const kTorqueNm = [2, 5, 10, 15, 25, 40, 50, 80, 100, 150, 200];
const kTorquePatterns = ['Star', 'Cross', 'Sequential', 'Spiral', 'Single'];
const kTorqueTools = ['Torque wrench', 'Torque screwdriver', 'Pneumatic torque tool'];

const colPpe = Color(0xFFFFB300), colDe = Color(0xFFFDD835), colLoto = Color(0xFFE53935), colTq = Color(0xFF26C6DA);

// ───────────────────────── data ─────────────────────────
class Torque {
  double nm;
  String tool, pattern, note;
  int bolts;
  Torque({this.nm = 25, this.tool = '', this.pattern = 'Star', this.bolts = 4, this.note = ''});
  Torque copy() => Torque(nm: nm, tool: tool, pattern: pattern, bolts: bolts, note: note);
  Map<String, dynamic> toJson() => {'nm': nm, 'tool': tool, 'pat': pattern, 'n': bolts, if (note.isNotEmpty) 'note': note};
  factory Torque.fromJson(Map j) => Torque(nm: (j['nm'] as num?)?.toDouble() ?? 0, tool: '${j['tool'] ?? ''}', pattern: '${j['pat'] ?? ''}', bolts: (j['n'] as num?)?.toInt() ?? 1, note: '${j['note'] ?? ''}');
  String get nmText => nm == nm.roundToDouble() ? nm.toInt().toString() : nm.toStringAsFixed(1);
  String get text => ['$nmText Nm', if (bolts > 1) '$bolts bolts', if (pattern.isNotEmpty && bolts > 1) '$pattern pattern', if (tool.isNotEmpty) tool, if (note.isNotEmpty) note].join(' · ');
}

class StepSafety {
  final List<String> ppe; // catalogue ids, custom ids ('c:…') or plain labels ('x:…')
  final List<String> de; // energy sources to isolate
  final List<String> loto; // isolation points
  Torque? torque;

  /// Recorded in run mode / on the job: actual Nm per bolt, the isolation points ticked, de-energise confirmed.
  final List<double?> actual;
  final List<String> lotoDone;
  bool deDone;
  StepSafety({List<String>? ppe, List<String>? de, List<String>? loto, this.torque, List<double?>? actual, List<String>? lotoDone, this.deDone = false}) : ppe = ppe ?? [], de = de ?? [], loto = loto ?? [], actual = actual ?? [], lotoDone = lotoDone ?? [];
  bool get isEmpty => ppe.isEmpty && de.isEmpty && loto.isEmpty && torque == null;
  bool get needsTicks => de.isNotEmpty || loto.isNotEmpty;
  bool get ticked => (de.isEmpty || deDone) && loto.every(lotoDone.contains);

  /// A confirmation applies to the requirements that were actually checked.
  void setEnergy(Iterable<String> sources) {
    final next = sources.toSet();
    if (next.length != de.toSet().length || !next.containsAll(de)) deDone = false;
    de..clear()..addAll(next);
  }

  void setIsolation(Iterable<String> points) {
    final next = points.toSet();
    lotoDone.removeWhere((point) => !next.contains(point));
    loto..clear()..addAll(next);
  }

  /// The plan only (no recorded values): carried from SOP to job and back.
  StepSafety plan() => StepSafety(ppe: [...ppe], de: [...de], loto: [...loto], torque: torque?.copy());
  StepSafety copy() => StepSafety(ppe: [...ppe], de: [...de], loto: [...loto], torque: torque?.copy(), actual: [...actual], lotoDone: [...lotoDone], deDone: deDone);
  Map<String, dynamic> toJson() => {if (ppe.isNotEmpty) 'ppe': ppe, if (de.isNotEmpty) 'de': de, if (loto.isNotEmpty) 'loto': loto, if (torque != null) 'tq': torque!.toJson(), if (actual.any((x) => x != null)) 'act': actual, if (lotoDone.isNotEmpty) 'lotoDone': lotoDone, if (deDone) 'deDone': true};
  factory StepSafety.fromJson(Map? j) => j == null
      ? StepSafety()
      : StepSafety(
          ppe: [for (final x in (j['ppe'] as List? ?? [])) '$x'],
          de: [for (final x in (j['de'] as List? ?? [])) '$x'],
          loto: [for (final x in (j['loto'] as List? ?? [])) '$x'],
          torque: j['tq'] is Map ? Torque.fromJson(j['tq']) : null,
          actual: [for (final x in (j['act'] as List? ?? [])) (x as num?)?.toDouble()],
          lotoDone: [for (final x in (j['lotoDone'] as List? ?? [])) '$x'],
          deDone: j['deDone'] == true,
        );

  /// Old free-text fields → structured. Unknown PPE words stay as plain-label items; nothing is lost.
  factory StepSafety.fromLegacy(String ppe, String loto, String tq) {
    final p = <String>[];
    for (final w in ppe.split(RegExp(r',|/|;|\band\b|&')).map((x) => x.trim()).where((x) => x.isNotEmpty)) {
      final id = ppeIdFor(w);
      if (!p.contains(id)) p.add(id);
    }
    final l = [for (final x in loto.split(RegExp(r',|;')).map((x) => x.trim()).where((x) => x.isNotEmpty)) x];
    Torque? t;
    if (tq.trim().isNotEmpty) {
      final m = RegExp(r'(\d+(?:[.,]\d+)?)\s*N\s*·?\s*m', caseSensitive: false).firstMatch(tq);
      t = Torque(nm: m == null ? 0 : double.parse(m.group(1)!.replaceAll(',', '.')), pattern: '', bolts: 1, note: (m == null ? tq : tq.replaceFirst(m.group(0)!, '')).replaceAll(RegExp(r'^[\s,;·-]+|[\s,;·-]+$'), '').trim());
      final pat = kTorquePatterns.where((x) => tq.toLowerCase().contains(x.toLowerCase())).firstOrNull;
      if (pat != null) t.pattern = pat;
    }
    return StepSafety(ppe: p, loto: l, torque: t);
  }

  String get ppeText => ppe.map(ppeLabel).join(', ');
  String get lotoText => loto.join(', ');
  String get tqText => torque?.text ?? '';
  String get deText => de.join(', ');

  /// e.g. 'Actual: 25, 25, 24.5, 25 Nm'
  String get actualText => actual.any((x) => x != null) ? 'Actual: ${[for (final a in actual) a == null ? '–' : (a == a.roundToDouble() ? a.toInt().toString() : a.toStringAsFixed(1))].join(', ')} Nm' : '';

  /// Lines for exports and plain text.
  List<String> get lines => [if (ppe.isNotEmpty) 'PPE: $ppeText', if (de.isNotEmpty) 'De-energise: $deText${deDone ? ' (confirmed)' : ''}', if (loto.isNotEmpty) 'Isolation: $lotoText${lotoDone.isNotEmpty ? ' (ticked: ${lotoDone.length}/${loto.length})' : ''}', if (torque != null) 'Torque: ${torque!.text}', if (actualText.isNotEmpty) actualText];
}

String ppeIdFor(String w) {
  final l = w.toLowerCase();
  for (final (k, id) in const [('glove', 'gloves'), ('glass', 'glasses'), ('goggle', 'glasses'), ('ear', 'ears'), ('hearing', 'ears'), ('vis', 'hivis'), ('face', 'face'), ('visor', 'face'), ('boot', 'boots'), ('shoe', 'boots'), ('mask', 'mask'), ('resp', 'mask'), ('hat', 'hardhat'), ('helmet', 'hardhat'), ('harness', 'harness'), ('apron', 'apron'), ('arc', 'arc')]) {
    if (l.contains(k)) return id;
  }
  final c = SafetyStore.i.custom.where((x) => x.label.toLowerCase() == l).firstOrNull;
  return c?.id ?? 'x:${w.trim()}';
}

PpeItem ppeItem(String id) => kPpe.where((x) => x.id == id).firstOrNull ?? SafetyStore.i.custom.where((x) => x.id == id).firstOrNull ?? PpeItem(id, id.startsWith('x:') ? id.substring(2) : id, Icons.shield);
String ppeLabel(String id) => ppeItem(id).label;

/// SOP steps keep a map of strings: the structured record is stored as JSON under 'safety', and the old text
/// fields are written alongside so older versions, CSV and exports still read them.
StepSafety sopSafety(Map<String, String> s) {
  final j = s['safety'];
  if (j != null && j.isNotEmpty) {
    try {
      return StepSafety.fromJson(jsonDecode(j) as Map);
    } catch (_) {}
  }
  return StepSafety.fromLegacy(s['ppe'] ?? '', s['loto'] ?? '', s['tq'] ?? '');
}

void setSopSafety(Map<String, String> s, StepSafety v) {
  final plan = v.plan();
  if (plan.isEmpty) {
    s.remove('safety');
  } else {
    s['safety'] = jsonEncode(plan.toJson());
  }
  s['ppe'] = plan.ppeText;
  s['loto'] = plan.lotoText;
  s['tq'] = plan.tqText;
  if (plan.de.isEmpty) {
    s.remove('de');
  } else {
    s['de'] = plan.deText;
  }
}

// ───────────────────────── store: custom PPE, recents, isolation points, tools ─────────────────────────
class SafetyStore extends ChangeNotifier {
  static final i = SafetyStore();
  final custom = <PpeItem>[];
  final recents = <String>[];
  final points = <String, List<String>>{}; // machine id → isolation points
  final tools = <String>[];
  bool persist = true;
  static const _k = 'bb_safety_v234';
  Future<void> load() async {
    try {
      fromJson(jsonDecode((await SharedPreferences.getInstance()).getString(_k) ?? '{}'));
    } catch (_) {}
  }

  Map<String, dynamic> toJson() => {
    'custom': [
      for (final c in custom) {'id': c.id, 'l': c.label, 'i': kPpeIcons.indexOf(c.icon)},
    ],
    'recents': recents,
    'points': points,
    'tools': tools,
  };
  void fromJson(Map j) {
    custom
      ..clear()
      ..addAll([for (final c in (j['custom'] as List? ?? [])) PpeItem('${c['id']}', '${c['l']}', kPpeIcons[((c['i'] as num?)?.toInt() ?? 0).clamp(0, kPpeIcons.length - 1)])]);
    recents
      ..clear()
      ..addAll([for (final x in (j['recents'] as List? ?? [])) '$x']);
    points
      ..clear()
      ..addAll({
        for (final e in (j['points'] as Map? ?? {}).entries) '${e.key}': [for (final x in e.value as List) '$x'],
      });
    tools
      ..clear()
      ..addAll([for (final x in (j['tools'] as List? ?? [])) '$x']);
  }

  Future<void> save({bool strict = false}) async {
    notifyListeners();
    if (!persist) return;
    try {
      if (!await (await SharedPreferences.getInstance()).setString(_k, jsonEncode(toJson())) && strict) throw StateError('Could not save safety settings');
    } catch (_) { if (strict) rethrow; }
  }

  void used(Iterable<String> ppe) {
    for (final p in ppe) {
      recents
        ..remove(p)
        ..insert(0, p);
    }
    if (recents.length > 8) recents.removeRange(8, recents.length);
    save();
  }

  void usedTool(String t) {
    if (t.isEmpty) return;
    tools
      ..remove(t)
      ..insert(0, t);
    if (tools.length > 6) tools.removeRange(6, tools.length);
    save();
  }

  List<String> pointsFor(String? asset) => asset == null ? const [] : points[asset] ?? const [];
  void addPoint(String? asset, String p) {
    if (asset == null || p.trim().isEmpty) return;
    final l = points.putIfAbsent(asset, () => []);
    if (!l.contains(p.trim())) l.add(p.trim());
    save();
  }

  PpeItem addCustom(String label, IconData icon) {
    final p = PpeItem('c:${DateTime.now().microsecondsSinceEpoch}', label.trim(), icon);
    custom.add(p);
    save();
    return p;
  }
}

// ───────────────────────── widgets ─────────────────────────
Widget _badge(String text, Color col, {IconData? icon, List<IconData> icons = const [], Key? key}) => Container(
  key: key,
  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
  decoration: BoxDecoration(color: col.withValues(alpha: .16), borderRadius: BorderRadius.circular(8)),
  child: Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final i in icons)
        Padding(
          padding: const EdgeInsets.only(right: 2),
          child: Icon(i, size: 13, color: col),
        ),
      if (icon != null)
        Padding(
          padding: const EdgeInsets.only(right: 3),
          child: Icon(icon, size: 13, color: col),
        ),
      Text(
        text,
        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: col),
      ),
    ],
  ),
);

/// The little symbols on a step: PPE ×n, De-energise, LOTO ×n, Nm. Empty when the step has none.
Widget safetyBadges(StepSafety s, {Key? key, bool run = false}) {
  if (s.isEmpty) return const SizedBox.shrink();
  return Wrap(
    key: key ?? const Key('safety_badges'),
    spacing: 5,
    runSpacing: 4,
    children: [
      if (s.ppe.isNotEmpty) _badge('PPE ×${s.ppe.length}', colPpe, icons: [for (final p in s.ppe.take(3)) ppeItem(p).icon], key: const Key('badge_ppe')),
      if (s.de.isNotEmpty) _badge(run && s.deDone ? 'De-energised ✓' : 'De-energise', colDe, icon: Icons.bolt, key: const Key('badge_de')),
      if (s.loto.isNotEmpty) _badge('LOTO ×${s.loto.length}${run && s.ticked ? ' ✓' : ''}', colLoto, icon: Icons.lock, key: const Key('badge_loto')),
      if (s.torque != null) _badge('${s.torque!.nmText} Nm', colTq, icon: Icons.build, key: const Key('badge_tq')),
    ],
  );
}

Widget _tile(BuildContext c, Key k, IconData i, String label, Color col, bool on, VoidCallback f) => Expanded(
  child: Padding(
    padding: const EdgeInsets.symmetric(horizontal: 3),
    child: Material(
      color: on ? col.withValues(alpha: .14) : Theme.of(c).colorScheme.surfaceContainerHighest.withValues(alpha: .5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.m),
        side: BorderSide(color: on ? col : Colors.transparent, width: 1.5),
      ),
      child: InkWell(
        key: k,
        borderRadius: BorderRadius.circular(Radii.m),
        onTap: f,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(i, color: col, size: 24),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    ),
  ),
);

/// One-tap Safety & torque row (job step capture and SOP step editor). New steps start blank.
/// [asset] = the machine whose isolation points LOTO offers.
class SafetyRow extends StatelessWidget {
  final StepSafety s;
  final String? asset;
  final VoidCallback changed;
  const SafetyRow(this.s, {super.key, this.asset, required this.changed});
  @override
  Widget build(BuildContext c) => Column(
    key: const Key('safety_row'),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          _tile(c, const Key('safety_ppe'), Icons.masks, s.ppe.isEmpty ? 'PPE' : 'PPE · ${s.ppe.length}', colPpe, s.ppe.isNotEmpty, () async {
            if (await pickPpe(c, s)) changed();
          }),
          _tile(c, const Key('safety_de'), Icons.bolt, 'De-energise', colDe, s.de.isNotEmpty, () async {
            if (await pickEnergy(c, s)) changed();
          }),
          _tile(c, const Key('safety_loto'), Icons.lock, s.loto.isEmpty ? 'LOTO' : 'LOTO · ${s.loto.length}', colLoto, s.loto.isNotEmpty, () async {
            if (await pickLoto(c, s, asset: asset)) changed();
          }),
          _tile(c, const Key('safety_tq'), Icons.build, s.torque == null ? 'Torque' : '${s.torque!.nmText} Nm', colTq, s.torque != null, () async {
            if (await pickTorque(c, s)) changed();
          }),
        ],
      ),
      if (!s.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: Space.s),
          child: Wrap(
            spacing: 5,
            runSpacing: 4,
            children: [
              for (final p in s.ppe) _badge(ppeLabel(p), colPpe, icon: ppeItem(p).icon),
              for (final d in s.de) _badge(d, colDe, icon: Icons.bolt),
              for (final l in s.loto) _badge(l, colLoto, icon: Icons.lock),
              if (s.torque != null) _badge(s.torque!.text, colTq, icon: Icons.build),
            ],
          ),
        ),
    ],
  );
}

Widget _footer(BuildContext x, String label, VoidCallback ok, {Widget? left}) => Padding(
  padding: const EdgeInsets.fromLTRB(Space.l, Space.xs, Space.l, Space.m),
  child: Row(
    children: [
      if (left != null) ...[Expanded(child: left), const SizedBox(width: Space.s)],
      Expanded(
        flex: 2,
        child: FilledButton.icon(key: const Key('safety_ok'), icon: const Icon(Icons.check), label: Text(label), onPressed: ok),
      ),
    ],
  ),
);

Widget _check(Key k, bool on, Widget leading, String title, VoidCallback f, {String? sub, Color col = colPpe}) => ListTile(
  key: k,
  dense: true,
  onTap: f,
  leading: leading,
  title: Text(title),
  subtitle: sub == null ? null : Text(sub),
  trailing: Icon(on ? Icons.check_box : Icons.check_box_outline_blank, color: on ? col : null),
);

/// PPE: recents first, then the common list, then your own. Multi-select; All / None; custom with a symbol.
Future<bool> pickPpe(BuildContext c, StepSafety s) async {
  final sel = {...s.ppe};
  final st = SafetyStore.i;
  final r = await showPanel<bool>(
    context: c,
    useRootNavigator: true,
    size: PanelSize.full,
    title: 'PPE for this step',
    builder: (x) => StatefulBuilder(
      builder: (x, set) {
        final rec = [
          for (final id in st.recents)
            if (kPpe.any((p) => p.id == id) || st.custom.any((p) => p.id == id)) id,
        ];
        final common = [
          for (final p in kPpe)
            if (!rec.contains(p.id)) p.id,
        ];
        final mine = [
          for (final p in st.custom)
            if (!rec.contains(p.id)) p.id,
        ];
        final extra = [
          for (final id in sel)
            if (!rec.contains(id) && !common.contains(id) && !mine.contains(id)) id,
        ];
        Widget row(String id) {
          final p = ppeItem(id);
          return _check(Key('ppe_$id'), sel.contains(id), Icon(p.icon, color: colPpe), p.label, () => set(() => sel.contains(id) ? sel.remove(id) : sel.add(id)));
        }

        Widget head(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, 0),
          child: Text(t, style: AppText.section),
        );
        return ListView(
          key: const Key('ppe_panel'),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.l),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${sel.length} picked',
                      key: const Key('ppe_count'),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  TextButton(key: const Key('ppe_all'), onPressed: () => set(() => sel.addAll([...rec, ...common, ...mine])), child: const Text('All')),
                  TextButton(key: const Key('ppe_none'), onPressed: () => set(sel.clear), child: const Text('None')),
                ],
              ),
            ),
            if (rec.isNotEmpty) ...[head('RECENT'), for (final id in rec) row(id)],
            head('COMMON'),
            for (final id in common) row(id),
            if (mine.isNotEmpty) ...[head('YOUR ITEMS'), for (final id in mine) row(id)],
            if (extra.isNotEmpty) ...[head('FROM OLD TEXT'), for (final id in extra) row(id)],
            ListTile(
              key: const Key('ppe_custom'),
              leading: const Icon(Icons.add, color: colPpe),
              title: const Text('Custom item…'),
              subtitle: const Text('Name it and pick a symbol'),
              onTap: () async {
                final p = await _customPpe(x);
                if (p != null) set(() => sel.add(p.id));
              },
            ),
          ],
        );
      },
    ),
    footer: (x) => _footer(x, 'Use these', () => Navigator.pop(x, true)),
  );
  if (r != true) return false;
  final order = <String>{
    for (final p in kPpe)
      if (sel.contains(p.id)) p.id,
    for (final p in st.custom)
      if (sel.contains(p.id)) p.id,
    ...sel,
  };
  s.ppe
    ..clear()
    ..addAll(order);
  st.used(s.ppe);
  return true;
}

Future<PpeItem?> _customPpe(BuildContext c) async {
  final t = TextEditingController();
  var icon = kPpeIcons.first;
  final ok = await showPanel<bool>(
    context: c,
    useRootNavigator: true,
    title: 'Custom PPE item',
    builder: (x) => StatefulBuilder(
      builder: (x, set) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('ppe_custom_name'),
              controller: t,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Name, e.g. Cut-resistant sleeves'),
              onChanged: (_) => set(() {}),
            ),
            const SizedBox(height: Space.s),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (var n = 0; n < kPpeIcons.length; n++) ChoiceChip(key: Key('ppe_icon_$n'), label: Icon(kPpeIcons[n], size: 20), selected: icon == kPpeIcons[n], onSelected: (_) => set(() => icon = kPpeIcons[n]))],
            ),
            const SizedBox(height: Space.m),
            FilledButton(key: const Key('ppe_custom_ok'), onPressed: t.text.trim().isEmpty ? null : () => Navigator.pop(x, true), child: const Text('Add')),
          ],
        ),
      ),
    ),
  );
  return ok == true ? SafetyStore.i.addCustom(t.text, icon) : null;
}

/// De-energise: tap the energy sources to isolate. Starts on Electrical; tap to change.
Future<bool> pickEnergy(BuildContext c, StepSafety s) async {
  final sel = {
    ...(s.de.isNotEmpty ? s.de : const ['Electrical']),
  };
  final r = await showPanel<bool>(
    context: c,
    useRootNavigator: true,
    title: 'De-energise',
    builder: (x) => StatefulBuilder(
      builder: (x, set) => SingleChildScrollView(
        key: const Key('de_panel'),
        padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('What must be switched off and made safe before this step?'),
            const SizedBox(height: Space.s),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final (l, i) in kEnergy) FilterChip(key: Key('de_$l'), avatar: Icon(i, size: 18), label: Text(l), selected: sel.contains(l), selectedColor: colDe.withValues(alpha: .3), onSelected: (v) => set(() => v ? sel.add(l) : sel.remove(l)))],
            ),
          ],
        ),
      ),
    ),
    footer: (x) => _footer(
      x,
      sel.isEmpty ? 'No de-energise' : 'Use ${sel.length}',
      () => Navigator.pop(x, true),
      left: s.de.isNotEmpty
          ? OutlinedButton(
              key: const Key('de_off'),
              onPressed: () {
                sel.clear();
                Navigator.pop(x, true);
              },
              child: const Text('Remove'),
            )
          : null,
    ),
  );
  if (r != true) return false;
  s.setEnergy([
    for (final (l, _) in kEnergy)
      if (sel.contains(l)) l,
    for (final l in sel)
      if (!kEnergy.any((e) => e.$1 == l)) l,
  ]);
  return true;
}

/// LOTO: tick the machine's isolation points (saved per machine), add new ones once.
Future<bool> pickLoto(BuildContext c, StepSafety s, {String? asset}) async {
  final st = SafetyStore.i;
  final sel = {...s.loto};
  final r = await showPanel<bool>(
    context: c,
    useRootNavigator: true,
    size: PanelSize.half,
    title: 'Isolation points (LOTO)',
    builder: (x) => StatefulBuilder(
      builder: (x, set) {
        final known = [
          ...st.pointsFor(asset),
          for (final p in sel)
            if (!st.pointsFor(asset).contains(p)) p,
        ];
        final sugg = [
          for (final p in kLotoSuggest)
            if (!known.contains(p)) p,
        ];
        return ListView(
          key: const Key('loto_panel'),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.l),
              child: Text(asset == null ? 'Points for this step.' : 'This machine\'s isolation points. Tick the ones this step needs.', style: Theme.of(x).textTheme.bodySmall),
            ),
            for (final p in known) _check(Key('loto_$p'), sel.contains(p), const Icon(Icons.lock, color: colLoto), p, () => set(() => sel.contains(p) ? sel.remove(p) : sel.add(p)), col: colLoto),
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, 0),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final p in sugg)
                    ActionChip(
                      key: Key('loto_add_$p'),
                      avatar: const Icon(Icons.add, size: 16),
                      label: Text(p),
                      onPressed: () => set(() {
                        st.addPoint(asset, p);
                        sel.add(p);
                      }),
                    ),
                  ActionChip(
                    key: const Key('loto_new'),
                    avatar: const Icon(Icons.edit, size: 16),
                    label: const Text('Other point…'),
                    onPressed: () async {
                      final n = await askText(x, 'Isolation point', hint: 'e.g. Q1 main isolator', ok: 'Add');
                      if (n != null && n.trim().isNotEmpty) {
                        set(() {
                          st.addPoint(asset, n.trim());
                          sel.add(n.trim());
                        });
                      }
                    },
                  ),
                ],
              ),
            ),
          ],
        );
      },
    ),
    footer: (x) => _footer(x, sel.isEmpty ? 'No LOTO' : 'Use ${sel.length} point${sel.length == 1 ? '' : 's'}', () => Navigator.pop(x, true)),
  );
  if (r != true) return false;
  for (final p in sel) {
    st.addPoint(asset, p);
  }
  s.setIsolation(sel);
  return true;
}

/// Torque: Nm, bolts, pattern and tool, all by tapping. Starts at 25 Nm × 4, star; tap to change.
Future<bool> pickTorque(BuildContext c, StepSafety s) async {
  final t = (s.torque ?? Torque()).copy();
  final st = SafetyStore.i;
  final r = await showPanel<String>(
    context: c,
    useRootNavigator: true,
    size: PanelSize.full,
    title: 'Torque',
    builder: (x) => StatefulBuilder(
      builder: (x, set) {
        final tools = [
          ...st.tools,
          for (final k in kTorqueTools)
            if (!st.tools.contains(k)) k,
        ];
        Widget step(String k, IconData i, VoidCallback f) => IconButton.filledTonal(key: Key(k), onPressed: f, icon: Icon(i));
        return ListView(
          key: const Key('tq_panel'),
          padding: const EdgeInsets.symmetric(horizontal: Space.l),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                step('tq_minus', Icons.remove, () => set(() => t.nm = (t.nm - (t.nm > 20 ? 5 : 1)).clamp(0, 5000))),
                SizedBox(
                  width: 150,
                  child: Text(
                    '${t.nmText} Nm',
                    key: const Key('tq_value'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900, fontFeatures: AppText.tabular),
                  ),
                ),
                step('tq_plus', Icons.add, () => set(() => t.nm = t.nm + (t.nm >= 20 ? 5 : 1))),
              ],
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              alignment: WrapAlignment.center,
              children: [for (final n in kTorqueNm) ChoiceChip(key: Key('tq_nm_$n'), label: Text('$n'), selected: t.nm == n, onSelected: (_) => set(() => t.nm = n.toDouble()))],
            ),
            const Padding(
              padding: EdgeInsets.only(top: Space.m),
              child: Text('BOLTS', style: AppText.section),
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final n in const [1, 2, 3, 4, 5, 6, 8, 10, 12, 16]) ChoiceChip(key: Key('tq_bolts_$n'), label: Text('$n'), selected: t.bolts == n, onSelected: (_) => set(() => t.bolts = n)),
              ],
            ),
            const Padding(
              padding: EdgeInsets.only(top: Space.m),
              child: Text('PATTERN', style: AppText.section),
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final p in kTorquePatterns) ChoiceChip(key: Key('tq_pat_$p'), label: Text(p), selected: t.pattern == p, onSelected: (_) => set(() => t.pattern = p))],
            ),
            const Padding(
              padding: EdgeInsets.only(top: Space.m),
              child: Text('TOOL', style: AppText.section),
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final k in tools) ChoiceChip(key: Key('tq_tool_$k'), label: Text(k), selected: t.tool == k, onSelected: (v) => set(() => t.tool = v ? k : '')),
                ActionChip(
                  key: const Key('tq_tool_new'),
                  avatar: const Icon(Icons.edit, size: 16),
                  label: const Text('Other tool…'),
                  onPressed: () async {
                    final n = await askText(x, 'Tool', hint: 'e.g. Norbar TTi 60', ok: 'Use');
                    if (n != null && n.trim().isNotEmpty) set(() => t.tool = n.trim());
                  },
                ),
              ],
            ),
            if (t.note.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: Space.s),
                child: Text('Note: ${t.note}', style: Theme.of(x).textTheme.bodySmall),
              ),
            const SizedBox(height: Space.l),
          ],
        );
      },
    ),
    footer: (x) => _footer(
      x,
      'Use ${t.nmText} Nm',
      () => Navigator.pop(x, 'ok'),
      left: s.torque != null ? OutlinedButton(key: const Key('tq_remove'), onPressed: () => Navigator.pop(x, 'rm'), child: const Text('Remove')) : null,
    ),
  );
  if (r == null) return false;
  if (r == 'rm') {
    s.torque = null;
    s.actual.clear();
    return true;
  }
  s.torque = t;
  if (s.actual.length > t.bolts) s.actual.removeRange(t.bolts, s.actual.length);
  st.usedTool(t.tool);
  return true;
}

/// Record the actual torque for one bolt: starts at the spec, one tap = "at spec".
Future<double?> askActual(BuildContext c, Torque t, int bolt, double? now) async {
  var v = now ?? t.nm;
  final r = await showPanel<double>(
    context: c,
    useRootNavigator: true,
    title: 'Bolt ${bolt + 1} · actual torque',
    builder: (x) => StatefulBuilder(
      builder: (x, set) => Padding(
        padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Spec ${t.nmText} Nm${t.tool.isEmpty ? '' : ' · ${t.tool}'}', style: Theme.of(x).textTheme.bodySmall),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton.filledTonal(key: const Key('act_minus'), onPressed: () => set(() => v = (v - .5).clamp(0, 5000)), icon: const Icon(Icons.remove)),
                SizedBox(
                  width: 150,
                  child: Text(
                    '${v == v.roundToDouble() ? v.toInt() : v.toStringAsFixed(1)} Nm',
                    key: const Key('act_value'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900),
                  ),
                ),
                IconButton.filledTonal(key: const Key('act_plus'), onPressed: () => set(() => v += .5), icon: const Icon(Icons.add)),
              ],
            ),
            const SizedBox(height: Space.s),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(key: const Key('act_spec'), onPressed: () => Navigator.pop(x, t.nm), child: Text('At spec (${t.nmText})')),
                ),
                const SizedBox(width: Space.s),
                Expanded(
                  child: FilledButton(key: const Key('act_ok'), onPressed: () => Navigator.pop(x, v), child: const Text('Save')),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  return r;
}

/// Torque card with one chip per bolt (tap = record actual). Used in run mode and on job steps.
class TorqueActuals extends StatelessWidget {
  final StepSafety s;
  final VoidCallback changed;
  const TorqueActuals(this.s, {super.key, required this.changed});
  @override
  Widget build(BuildContext c) {
    final t = s.torque!;
    while (s.actual.length < t.bolts) {
      s.actual.add(null);
    }
    String f(double a) => a == a.roundToDouble() ? '${a.toInt()}' : a.toStringAsFixed(1);
    return Card(
      key: const Key('tq_card'),
      margin: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.xs),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.l),
        side: const BorderSide(color: colTq, width: 1),
      ),
      child: Padding(
        padding: const EdgeInsets.all(Space.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.build, color: colTq, size: 20),
                const SizedBox(width: Space.s),
                Expanded(
                  child: Text('Torque · ${t.text}', style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              ],
            ),
            const SizedBox(height: Space.s),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var b = 0; b < t.bolts; b++)
                  ActionChip(
                    key: Key('tq_bolt_$b'),
                    side: BorderSide(color: colTq.withValues(alpha: s.actual[b] == null ? .4 : 1)),
                    label: Text(s.actual[b] == null ? '${b + 1} · __' : '${b + 1} · ${f(s.actual[b]!)} ${(s.actual[b]! - t.nm).abs() <= t.nm * .05 ? '✓' : '!'}'),
                    onPressed: () async {
                      final v = await askActual(c, t, b, s.actual[b]);
                      if (v != null) {
                        s.actual[b] = v;
                        changed();
                      }
                    },
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: Space.xs),
              child: Text('Tap a bolt to record the actual torque. Saved to the job and its export.', style: Theme.of(c).textTheme.bodySmall),
            ),
          ],
        ),
      ),
    );
  }
}


/// v2.35: the Safety & torque tiles on every 'Add to step' panel (job and SOP steps).
const safetyAddOptions = <(IconData, String, Color)>[(Icons.health_and_safety, 'PPE', colPpe), (Icons.power_off, 'De-energise', colDe), (Icons.lock, 'LOTO', colLoto), (Icons.build_circle, 'Torque', colTq)];

/// Opens the matching picker for a Safety & torque tile. Returns true if anything changed.
Future<bool> runSafetyAction(BuildContext c, String v, StepSafety s, {String? asset}) => switch (v) {
      'PPE' => pickPpe(c, s),
      'De-energise' => pickEnergy(c, s),
      'LOTO' => pickLoto(c, s, asset: asset),
      'Torque' => pickTorque(c, s),
      _ => Future.value(false),
    };

/// The 'Add to step' panel body: media/part tiles, then the Safety & torque tiles.
Widget addToStepGrid(List<(IconData, String, Color)> media, void Function(String) pick) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      AddActionGrid(options: media, onPick: pick),
      const Padding(padding: EdgeInsets.fromLTRB(2, Space.m, 0, Space.s), child: Text('SAFETY & TORQUE', style: AppText.section)),
      AddActionGrid(key: const Key('add_safety_grid'), options: safetyAddOptions, onPick: pick, columns: 4),
    ]);

/// v2.35.1: remove single safety items from a step (each PPE item, energy, isolation point, the torque).
/// Changes apply when you tap Done; an Undo bar follows. Returns true if anything was removed.
Future<bool> removeSafetyItems(BuildContext c, StepSafety s, {VoidCallback? onUndo}) async {
  final w = s.copy();
  final ok = await showPanel<bool>(
      context: c,
      useRootNavigator: true,
      size: PanelSize.half,
      title: 'Remove safety items',
      builder: (x) => StatefulBuilder(builder: (x, set) {
            Widget row(Key k, IconData i, Color col, String l, VoidCallback rm) => ListTile(key: k, leading: Icon(i, color: col), title: Text(l), trailing: IconButton(key: Key('rm_${(k as ValueKey).value}'), tooltip: 'Remove $l', icon: const Icon(Icons.close), onPressed: () => set(rm)));
            final rows = [
              for (final p in [...w.ppe]) row(Key('si_ppe_$p'), ppeItem(p).icon, colPpe, 'PPE · ${ppeLabel(p)}', () => w.ppe.remove(p)),
              for (final e in [...w.de]) row(Key('si_de_$e'), Icons.power_off, colDe, 'De-energise · $e', () => w.setEnergy(w.de.where((source) => source != e))),
              for (final p in [...w.loto]) row(Key('si_loto_$p'), Icons.lock, colLoto, 'LOTO · $p', () { w.loto.remove(p); w.lotoDone.remove(p); }),
              if (w.torque != null) row(const Key('si_tq'), Icons.build_circle, colTq, 'Torque · ${w.torque!.text}', () { w.torque = null; w.actual.clear(); }),
            ];
            return rows.isEmpty ? const EmptyState('No safety items on this step', icon: Icons.health_and_safety) : ListView(key: const Key('si_list'), children: rows);
          }),
      footer: (x) => PanelFooter(ok: 'Done', onOk: () => Navigator.pop(x, true)));
  if (ok != true || jsonEncode(w.toJson()) == jsonEncode(s.toJson())) return false;
  final before = s.copy();
  void put(StepSafety v) { s.ppe..clear()..addAll(v.ppe); s.de..clear()..addAll(v.de); s.loto..clear()..addAll(v.loto); s.torque = v.torque?.copy(); s.actual..clear()..addAll(v.actual); s.lotoDone..clear()..addAll(v.lotoDone); s.deDone = v.deDone; }
  put(w);
  if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: const Text('Safety items removed'), action: SnackBarAction(label: 'Undo', onPressed: () { put(before); onUndo?.call(); _undone.value++; })));
  return true;
}

/// Bumped when an undo restores safety items, so open screens can redraw.
final _undone = ValueNotifier<int>(0);
ValueNotifier<int> get safetyUndone => _undone;
