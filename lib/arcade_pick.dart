// v2.39.2: choose what an Arcade transfer sends. A checklist grouped by console, each game with its size and its saves and save
// states as sub-items, Select all / none for the whole list and for each console, and a running count and total size.
// Everything is ticked to start with; only what stays ticked goes into the batch (one Accept on the other phone).
import 'package:flutter/material.dart';
import 'ds.dart';
import 'emu_store.dart';
import 'ext_emu.dart' show ExtStore;
import 'library.dart' show consoleOfApp, consoleOfSystem;
import 'selection.dart' show SelectTick, selectedTint;
import 'storage_scan.dart' show fmtBytes;

/// One game (or one other file) with what belongs to it.
class ArcadeEntry {
  final String id, title;
  final List<ArcadeItem> files, saves, states;
  ArcadeEntry(this.id, this.title, {List<ArcadeItem>? files, List<ArcadeItem>? saves, List<ArcadeItem>? states}) : files = files ?? [], saves = saves ?? [], states = states ?? [];
  List<ArcadeItem> get all => [...files, ...saves, ...states];
  int get gameBytes => files.fold(0, (a, i) => a + i.size);
}

class ArcadeGroup {
  final String id, name;
  final int color;
  final List<ArcadeEntry> entries = [];
  ArcadeGroup(this.id, this.name, this.color);
  List<ArcadeItem> get items => [for (final e in entries) ...e.all];
}

/// Groups the inventory by console (games with their saves and states beneath them). Files that belong to no game go last, under
/// "Other Arcade files".
List<ArcadeGroup> arcadeGroups(ArcadeInventory inv, {Rom? Function(String id)? romOf, String? Function(String id)? extAppOf}) {
  final byRom = romOf ?? (id) { for (final r in EmuStore.i.roms) { if (r.id == id) return r; } return null; };
  final byExt = extAppOf ?? (id) { for (final g in ExtStore.i.games) { if (g.id == id) return g.app; } return null; };
  final groups = <String, ArcadeGroup>{};
  final entries = <String, ArcadeEntry>{};
  ArcadeGroup grp(String id, String name, int color) => groups.putIfAbsent(id, () => ArcadeGroup(id, name, color));
  ArcadeGroup other() => grp('other', 'Other Arcade files', 0xFF90A4AE);
  for (final i in inv.items) {
    if (i.role == 'ext') {
      final id = i.rel.split('/').length > 1 ? i.rel.split('/')[1] : i.rel;
      final app = byExt(id);
      final c = app == null ? null : consoleOfApp(app);
      final g = c == null ? other() : grp(c.id, c.name, c.color);
      String title = i.rel.split('/').last;
      for (final x in ExtStore.i.games) { if (x.id == id) title = x.name; }
      final e = entries.putIfAbsent('e:$id', () { final e = ArcadeEntry('e:$id', title); g.entries.add(e); return e; });
      e.files.add(i);
      continue;
    }
    final r = i.rom == null ? null : byRom(i.rom!);
    if (r == null) {
      final e = ArcadeEntry('x:${i.rel}', i.rel.split('/').last)..files.add(i);
      other().entries.add(e);
      continue;
    }
    final c = consoleOfSystem(r.system);
    final e = entries.putIfAbsent('r:${r.id}', () { final e = ArcadeEntry('r:${r.id}', r.name); grp(c.id, c.name, c.color).entries.add(e); return e; });
    switch (i.role) { case 'save': e.saves.add(i); case 'state': e.states.add(i); default: e.files.add(i); }
  }
  final order = [for (final c in ['gb', 'gbc', 'gba', 'snes', 'md', 'psx', 'ps2', 'gcwii']) if (groups.containsKey(c)) groups[c]!, for (final g in groups.values) if (!const ['gb', 'gbc', 'gba', 'snes', 'md', 'psx', 'ps2', 'gcwii', 'other'].contains(g.id)) g, if (groups.containsKey('other')) groups['other']!];
  for (final g in order) { g.entries.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase())); }
  return order;
}

/// What is ticked (by [ArcadeItem.rel]). Starts with everything ticked.
class ArcadePick extends ChangeNotifier {
  final ArcadeInventory inv;
  final List<ArcadeGroup> groups;
  final Set<String> chosen;
  ArcadePick(this.inv, {List<ArcadeGroup>? groups}) : groups = groups ?? arcadeGroups(inv), chosen = {for (final i in inv.items) i.rel};
  int get count => chosen.length;
  int get total => inv.items.length;
  int get bytes => inv.items.fold(0, (a, i) => chosen.contains(i.rel) ? a + i.size : a);
  bool on(ArcadeItem i) => chosen.contains(i.rel);
  void toggle(ArcadeItem i) { if (!chosen.remove(i.rel)) chosen.add(i.rel); notifyListeners(); }
  void setAll(Iterable<ArcadeItem> items, bool v) { for (final i in items) { if (v) { chosen.add(i.rel); } else { chosen.remove(i.rel); } } notifyListeners(); }
  void toggleAll(Iterable<ArcadeItem> items) => setAll(items, !items.every(on));
  /// true all, false none, null some.
  bool? stateOf(Iterable<ArcadeItem> items) { final l = items.toList(); if (l.isEmpty) return false; final n = l.where(on).length; return n == l.length ? true : n == 0 ? false : null; }
  ArcadeInventory get selected => inv.subset(chosen);
}

class ArcadePicker extends StatelessWidget {
  final ArcadePick pick;
  const ArcadePicker({super.key, required this.pick});

  static Widget _check(bool? v) => v == null
      ? const Padding(padding: EdgeInsets.only(right: Space.s), child: Icon(Icons.remove_circle, key: Key('tick_some'), color: AppColors.accent, size: 26))
      : SelectTick(v);

  @override
  Widget build(BuildContext c) {
    final tt = Theme.of(c).textTheme;
    return ListenableBuilder(listenable: pick, builder: (c, _) {
      final all = pick.stateOf(pick.inv.items);
      return Column(key: const Key('arcade_picker'), crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text(pick.count == 0 ? 'Nothing ticked' : '${pick.count} of ${pick.total} file${pick.total == 1 ? '' : 's'} · ${fmtBytes(pick.bytes)}', key: const Key('arcade_pick_total'), style: tt.titleSmall),
        Wrap(children: [
          TextButton(key: const Key('arcade_pick_all'), onPressed: all == true ? null : () => pick.setAll(pick.inv.items, true), child: const Text('Select all')),
          TextButton(key: const Key('arcade_pick_none'), onPressed: pick.count == 0 ? null : () => pick.setAll(pick.inv.items, false), child: const Text('Select none')),
        ]),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: (MediaQuery.sizeOf(c).height * .36).clamp(160.0, 480.0)),
          child: SingleChildScrollView(key: const Key('arcade_pick_list'), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final g in pick.groups) ...[
              InkWell(
                key: Key('pick_group_${g.id}'),
                onTap: () => pick.toggleAll(g.items),
                child: Container(
                  color: Color(g.color).withValues(alpha: .12),
                  padding: const EdgeInsets.symmetric(horizontal: Space.xs, vertical: 6),
                  child: Row(children: [
                    _check(pick.stateOf(g.items)),
                    Expanded(child: Text('${g.name} · ${g.items.where(pick.on).length}/${g.items.length} · ${fmtBytes(g.items.fold(0, (a, i) => pick.on(i) ? a + i.size : a))}', maxLines: 2, overflow: TextOverflow.ellipsis, style: tt.titleSmall)),
                    TextButton(key: Key('pick_group_all_${g.id}'), style: TextButton.styleFrom(visualDensity: VisualDensity.compact, minimumSize: const Size(40, 40), padding: const EdgeInsets.symmetric(horizontal: 6)), onPressed: () => pick.setAll(g.items, true), child: const Text('All')),
                    TextButton(key: Key('pick_group_none_${g.id}'), style: TextButton.styleFrom(visualDensity: VisualDensity.compact, minimumSize: const Size(40, 40), padding: const EdgeInsets.symmetric(horizontal: 6)), onPressed: () => pick.setAll(g.items, false), child: const Text('None')),
                  ]),
                ),
              ),
              for (final e in g.entries) ...[
                if (e.files.isNotEmpty || e.saves.isEmpty && e.states.isEmpty)
                  _row(c, Key('pick_${e.id}'), e.files, e.title, e.gameBytes, 0, tt.bodyMedium!)
                else
                  Padding(padding: const EdgeInsets.fromLTRB(Space.xs, 6, 0, 0), child: Text(e.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: tt.bodyMedium)),
                for (final s in e.saves) _row(c, Key('pick_${e.id}_s_${s.rel}'), [s], 'Save', s.size, 1, tt.bodySmall!),
                for (final s in e.states) _row(c, Key('pick_${e.id}_t_${s.rel}'), [s], 'Save state ${RegExp(r'st(\d)$').firstMatch(s.rel)?.group(1) ?? ''}'.trim(), s.size, 1, tt.bodySmall!),
              ],
            ],
          ])),
        ),
      ]);
    });
  }

  Widget _row(BuildContext c, Key k, List<ArcadeItem> items, String label, int size, int depth, TextStyle st) {
    final v = pick.stateOf(items);
    return InkWell(
      key: k,
      onTap: () => pick.toggleAll(items),
      child: Container(
        color: v == true ? selectedTint(c) : null,
        padding: EdgeInsets.fromLTRB(Space.xs + depth * 28, 4, Space.xs, 4),
        child: Row(children: [
          _check(v),
          Expanded(child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: st)),
          const SizedBox(width: Space.s),
          Text(fmtBytes(size), style: Theme.of(c).textTheme.bodySmall),
        ]),
      ),
    );
  }
}
