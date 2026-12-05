// v2.8 – the standard list filter: a subtle filter icon (in the search field) opens a HALF panel;
// active filters show as removable chips and the list's header count follows the filtered list.
import 'package:flutter/material.dart';
import 'asset_edit.dart' show pickAssets, machineLabel;
import 'ds.dart';
import 'tree.dart';

/// One filter dimension: a label and selectable options (id -> label). 'machine' uses the standard machine picker.
class FilterDim {
  final String key, label;
  final IconData icon;
  final Map<String, String> options; // ignored for machine
  const FilterDim(this.key, this.label, this.icon, [this.options = const {}]);
  bool get isMachine => key == 'machine';
}

class ListFilters {
  /// Screenshot hook only: preset filters for the next list built.
  static ListFilters? shot;
  final Map<String, Set<String>> sel = {};
  bool get isEmpty => sel.values.every((s) => s.isEmpty);
  int get count => sel.values.fold(0, (a, s) => a + s.length);
  Set<String> of(String k) => sel[k] ?? const {};
  /// True when [values] (the item's ids for dimension [k]) meet the filter (any-of within a dimension, all dimensions).
  bool ok(String k, Iterable<String> values) => of(k).isEmpty || values.any(of(k).contains);
  void clear() => sel.clear();
}

/// Groups an asset sits in (its group and all ancestors).
Set<String> groupsOfAsset(String assetId) => {for (final g in TreeStore.i.path(TreeStore.i.assetGroup[assetId])) g.id};

Map<String, String> groupOptions() => {for (final g in TreeStore.i.groups) g.id: TreeStore.i.path(g.id).map((x) => x.name).join(' › ')};

String filterLabel(FilterDim d, String id) => d.isMachine ? machineLabel(id) : d.options[id] ?? id;

/// The subtle filter icon (shows a dot when filters are active).
Widget filterButton(BuildContext c, ListFilters f, List<FilterDim> dims, VoidCallback changed, {Key? key}) => IconButton(
    key: key ?? const Key('filter_btn'),
    tooltip: 'Filter',
    visualDensity: VisualDensity.compact,
    icon: Badge(isLabelVisible: !f.isEmpty, label: Text('${f.count}'), child: Icon(f.isEmpty ? Icons.tune : Icons.filter_alt, size: 22, color: f.isEmpty ? null : AppColors.accent)),
    onPressed: () async { if (await openFilters(c, f, dims)) changed(); });

/// HALF panel: one section per dimension (yellow labels), chips to toggle; footer Clear all | Apply.
Future<bool> openFilters(BuildContext c, ListFilters f, List<FilterDim> dims) async {
  final draft = {for (final d in dims) d.key: {...f.of(d.key)}};
  final ok = await showPanel<bool>(
      context: c,
      title: 'Filter',
      size: PanelSize.half,
      builder: (x) => StatefulBuilder(builder: (x, set) => ListView(key: const Key('filter_panel'), padding: const EdgeInsets.only(bottom: Space.m), children: [
            for (final d in dims) ...[
              SectionLabel(d.label, icon: d.icon, count: draft[d.key]!.length),
              Padding(
                  padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s),
                  child: Wrap(spacing: Space.xs, runSpacing: Space.xs, children: [
                    if (d.isMachine) ...[
                      for (final id in draft[d.key]!) InputChip(label: Text(machineLabel(id)), onDeleted: () => set(() => draft[d.key]!.remove(id))),
                      ActionChip(key: const Key('filter_pick_machines'), avatar: const Icon(Icons.precision_manufacturing, size: 16), label: Text(draft[d.key]!.isEmpty ? 'Choose machines…' : 'Change…'), onPressed: () async {
                        final v = await pickAssets(x, draft[d.key]!, title: 'Filter by machine');
                        if (v != null) set(() => draft[d.key]!..clear()..addAll(v));
                      }),
                    ] else if (d.options.isEmpty)
                      Text('Nothing to filter by yet', style: TextStyle(color: Theme.of(x).colorScheme.outline))
                    else
                      for (final e in d.options.entries)
                        FilterChip(key: Key('fopt_${d.key}_${e.key}'), label: Text(e.value), selected: draft[d.key]!.contains(e.key), onSelected: (v) => set(() => v ? draft[d.key]!.add(e.key) : draft[d.key]!.remove(e.key))),
                  ])),
            ],
          ])),
      footer: (x) => PanelFooter(key: const Key('filter_apply'), ok: 'Apply', icon: Icons.filter_alt, onOk: () => Navigator.pop(x, true)));
  if (ok != true) return false;
  f.sel..clear()..addAll({for (final e in draft.entries) if (e.value.isNotEmpty) e.key: e.value});
  return true;
}

/// Active filters as removable chips (nothing when no filter is set).
Widget activeFilterChips(ListFilters f, List<FilterDim> dims, VoidCallback changed) => f.isEmpty
    ? const SizedBox.shrink()
    : Padding(
        key: const Key('active_filters'),
        padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.xs),
        child: Align(
            alignment: Alignment.centerLeft,
            child: Wrap(spacing: Space.xs, runSpacing: Space.xs, children: [
              for (final d in dims)
                for (final id in f.of(d.key).toList())
                  InputChip(
                      key: Key('active_${d.key}_$id'),
                      avatar: Icon(d.icon, size: 16),
                      label: Text(filterLabel(d, id), style: const TextStyle(fontSize: 12)),
                      visualDensity: VisualDensity.compact,
                      onDeleted: () { f.sel[d.key]?.remove(id); changed(); }),
              ActionChip(key: const Key('filters_clear'), label: const Text('Clear', style: TextStyle(fontSize: 12)), visualDensity: VisualDensity.compact, onPressed: () { f.clear(); changed(); }),
            ])));
