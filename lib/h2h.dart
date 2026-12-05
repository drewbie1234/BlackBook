// v2.35.1 Head-to-head: the one simple Play tracker on the Crew page. Who vs who, the game, the tally, +1, history.
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'ds.dart';
import 'hub.dart' show askText, confirm;
import 'team.dart' show TeamStore;

class H2h {
  final String id, a, b, game;
  final List<(int, int)> results; // (time ms, 0 = a won / 1 = b won)
  H2h(this.id, this.a, this.b, this.game, [List<(int, int)>? r]) : results = r ?? [];
  int get winsA => results.where((r) => r.$2 == 0).length;
  int get winsB => results.where((r) => r.$2 == 1).length;
  String get title => '$a vs $b';
  String get tally => '$winsA – $winsB';
  Map<String, dynamic> toJson() => {'id': id, 'a': a, 'b': b, 'g': game, 'r': [for (final r in results) [r.$1, r.$2]]};
  static H2h fromJson(Map j) => H2h('${j['id']}', '${j['a']}', '${j['b']}', '${j['g'] ?? ''}', [for (final r in (j['r'] as List? ?? [])) ((r[0] as num).toInt(), (r[1] as num).toInt())]);
}

class H2hStore extends ChangeNotifier {
  static final i = H2hStore();
  static const _k = 'bb_h2h_v2351';
  bool persist = true, _loaded = false;
  final list = <H2h>[];
  Future<void> load() async {
    if (_loaded) return; _loaded = true;
    if (!persist) return;
    try { final s = (await SharedPreferences.getInstance()).getString(_k); if (s != null) list..clear()..addAll([for (final j in jsonDecode(s) as List) H2h.fromJson(j as Map)]); } catch (_) {}
    notifyListeners();
  }
  Future<void> save() async { notifyListeners(); if (!persist) return; try { await (await SharedPreferences.getInstance()).setString(_k, jsonEncode([for (final x in list) x.toJson()])); } catch (_) {} }
  H2h add(String a, String b, String game) { final h = H2h('H${DateTime.now().microsecondsSinceEpoch}', a, b, game); list.insert(0, h); save(); return h; }
  void win(H2h h, int side) { h.results.add((DateTime.now().millisecondsSinceEpoch, side)); list..remove(h)..insert(0, h); save(); }
  void undo(H2h h) { if (h.results.isNotEmpty) { h.results.removeLast(); save(); } }
  void remove(H2h h) { list.remove(h); save(); }
  void restore(H2h h, int at) { list.insert(at.clamp(0, list.length), h); save(); }
  String get summary => list.isEmpty ? 'Who vs who, the game, and the score' : list.take(2).map((h) => '${h.a} ${h.tally} ${h.b}${h.game.isEmpty ? '' : ' (${h.game})'}').join(' · ');
}

Future<void> newH2h(BuildContext c) async {
  final people = [for (final m in TeamStore.i.active) m.name];
  String? a = people.isNotEmpty ? TeamStore.i.me.name : null, b;
  final game = TextEditingController();
  final other = TextEditingController();
  final ok = await showPanel<bool>(context: c, useRootNavigator: true, title: 'New head-to-head', builder: (d) => StatefulBuilder(builder: (d, ss) => ListView(key: const Key('h2h_new'), shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
        Text('Player 1', style: Theme.of(d).textTheme.labelMedium),
        Wrap(spacing: 6, children: [for (final p in people) ChoiceChip(key: Key('h2h_a_$p'), label: Text(p), selected: a == p, onSelected: (_) => ss(() => a = p))]),
        const SizedBox(height: Space.s),
        Text('Player 2', style: Theme.of(d).textTheme.labelMedium),
        Wrap(spacing: 6, children: [for (final p in people) if (p != a) ChoiceChip(key: Key('h2h_b_$p'), label: Text(p), selected: b == p, onSelected: (_) => ss(() => b = p))]),
        TextField(key: const Key('h2h_other'), controller: other, decoration: const InputDecoration(labelText: 'Or type a name'), onChanged: (_) => ss(() {})),
        TextField(key: const Key('h2h_game'), controller: game, decoration: const InputDecoration(labelText: 'Game (optional)', hintText: 'e.g. Pool, darts, Mario Kart')),
        const SizedBox(height: Space.m),
        FilledButton(key: const Key('h2h_create'), onPressed: () => Navigator.pop(d, true), child: const Text('Start')),
      ])));
  final p2 = other.text.trim().isNotEmpty ? other.text.trim() : b;
  if (ok != true || a == null || p2 == null || p2 == a) return;
  H2hStore.i.add(a!, p2, game.text.trim());
}

/// Long-press / swipe: a slide-up panel with Rename and Delete (with undo).
Future<void> h2hOptions(BuildContext c, H2h h) async {
  final v = await pickOption(c, h.title, [
    const Opt('game', 'Change game', Icons.edit_outlined),
    const Opt('del', 'Delete', Icons.delete_outline, danger: true, key: Key('h2h_del')),
  ]);
  if (!c.mounted) return;
  if (v == 'game') { final g = await askText(c, 'Game', initial: h.game); if (g != null) { final n = H2h(h.id, h.a, h.b, g.trim(), h.results); final i = H2hStore.i.list.indexOf(h); H2hStore.i.list[i] = n; H2hStore.i.save(); } }
  if (v == 'del') {
    if (!c.mounted) return;
    if (!await confirm(c, 'Delete ${h.title}?', 'The tally and its history go. You can undo straight after.', 'Delete')) return;
    final at = H2hStore.i.list.indexOf(h);
    H2hStore.i.remove(h);
    if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('Deleted ${h.title}'), action: SnackBarAction(label: 'Undo', onPressed: () => H2hStore.i.restore(h, at))));
  }
}

class H2hScreen extends StatelessWidget {
  const H2hScreen({super.key});
  @override
  Widget build(BuildContext c) => ListenableBuilder(listenable: H2hStore.i, builder: (c, _) {
        final l = H2hStore.i.list;
        return Scaffold(
            appBar: AppBar(title: const Text('Head-to-head'), actions: [IconButton(key: const Key('h2h_add'), tooltip: 'New head-to-head', icon: const Icon(Icons.add), onPressed: () => newH2h(c))]),
            body: l.isEmpty
                ? const EmptyState('No head-to-heads yet. Tap + to start one.', icon: Icons.sports_kabaddi)
                : ListView(key: const Key('h2h_list'), padding: const EdgeInsets.all(Space.l), children: [for (final h in l) H2hCard(h)]));
      });
}

class H2hCard extends StatelessWidget {
  final H2h h;
  const H2hCard(this.h, {super.key});
  @override
  Widget build(BuildContext c) {
    final tt = Theme.of(c).textTheme;
    String day(int ms) { final d = DateTime.fromMillisecondsSinceEpoch(ms); return '${d.day}/${d.month} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}'; }
    Widget side(String n, int w, int s) => Expanded(child: Column(children: [
          Text(n, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
          Text('$w', style: tt.displaySmall?.copyWith(fontWeight: FontWeight.w900)),
          OutlinedButton.icon(key: Key('h2h_win_${h.id}_$s'), onPressed: () => H2hStore.i.win(h, s), icon: const Icon(Icons.add, size: 18), label: const Text('Win')),
        ]));
    return Card(
        key: Key('h2h_${h.id}'),
        margin: const EdgeInsets.only(bottom: Space.s),
        child: InkWell(
            onLongPress: () => h2hOptions(c, h),
            child: Padding(padding: const EdgeInsets.all(Space.m), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text(h.game.isEmpty ? 'Head-to-head' : h.game, style: tt.labelLarge)),
                IconButton(key: Key('h2h_undo_${h.id}'), tooltip: 'Undo last', visualDensity: VisualDensity.compact, onPressed: h.results.isEmpty ? null : () => H2hStore.i.undo(h), icon: const Icon(Icons.undo, size: 20)),
                IconButton(key: Key('h2h_more_${h.id}'), tooltip: 'Options', visualDensity: VisualDensity.compact, onPressed: () => h2hOptions(c, h), icon: const Icon(Icons.more_horiz, size: 20)),
              ]),
              Row(children: [side(h.a, h.winsA, 0), Text('vs', style: tt.bodySmall), side(h.b, h.winsB, 1)]),
              if (h.results.isNotEmpty) ...[
                const SizedBox(height: Space.s),
                Text('History', style: tt.labelMedium),
                for (final r in h.results.reversed.take(5)) Text('${day(r.$1)} · ${r.$2 == 0 ? h.a : h.b} won', key: Key('h2h_hist_${h.id}_${r.$1}'), style: tt.bodySmall),
                if (h.results.length > 5) Text('+ ${h.results.length - 5} earlier', style: tt.bodySmall),
              ],
            ]))));
  }
}
