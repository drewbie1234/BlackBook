import 'package:flutter/material.dart';
import 'trash.dart' show deleteAssetFlow;
import 'jobs.dart' show lastJobOn, newJob, repeatJob, JobScreen;
import 'share_bundle.dart';
import 'share_ui.dart';
import 'photos.dart';
import 'main.dart';
import 'ds.dart';
import 'data.dart';
import 'tree.dart';
import 'ocr.dart';
import 'hub.dart' show askText;

/// ⋯ menu for an asset card or the asset page header.
/// Screenshot hook only: lets a demo open the page menu.

Widget assetMenu(BuildContext c, Asset a, {bool overlay = false, bool onPage = false, VoidCallback? changed}) =>
    optionsButton(key: Key(onPage ? 'asset_menu' : 'asset_menu_${a.id}'), tooltip: 'Asset options', overlay: overlay, size: onPage ? 24 : 20, onPressed: () => assetOptions(c, a, onPage: onPage, changed: changed));

/// v2.35: the one asset options panel (⋯ and long-press). Move lives here now (long-press used to move straight away).
Future<void> assetOptions(BuildContext c, Asset a, {bool onPage = false, VoidCallback? changed}) async {
  final last = lastJobOn(a.id);
  final v = await pickOption(c, a.name, [
    const Opt('job', 'Start job here', Icons.build),
    if (last != null) Opt('repeat', 'Repeat last job', Icons.repeat, sub: '${last.id} ${last.title}'),
    const Opt('edit', 'Edit details', Icons.edit),
    const Opt('photo', 'Change photo', Icons.add_a_photo),
    const Opt('duplicate', 'Duplicate', Icons.copy_all),
    const Opt('move', 'Move to group', Icons.drive_file_move),
    const Opt('share', 'Share', Icons.share),
    const Opt('backup', 'Back up item', Icons.save_alt),
    const Opt('delete', 'Delete', Icons.delete_outline, danger: true),
  ], color: AppColors.assets);
  if (v == null || !c.mounted) return;
  switch (v) {
    case 'job': await newJob(c, machine: a.id, askMachine: false);
    case 'repeat':
      final j = repeatJob(last!);
      if (c.mounted) await Navigator.push(c, MaterialPageRoute(builder: (_) => JobScreen(job: j)));
    case 'edit': await editAsset(c, a);
    case 'photo': await changeAssetPhoto(c, a);
    case 'duplicate':
      final n = await askText(c, 'Duplicate asset', initial: '${a.name} (copy)', ok: 'Duplicate', label: 'Name of the copy');
      if (n != null && n.trim().isNotEmpty) { duplicateAsset(a, n.trim()); if (c.mounted) snack(c, 'Duplicated as "${n.trim()}"'); }
    case 'move':
      final to = await pickGroup(c, title: 'Move ${a.name} to…');
      if (to != null) TreeStore.i.putAsset(a.id, to.isEmpty ? null : to);
    case 'share': await shareItem(c, ShareTarget.ofAssets('asset', a.name, [a]));
    case 'backup': await shareItem(c, ShareTarget.ofAssets('asset', a.name, [a]), backup: true);
    case 'delete': if (await deleteAsset(c, a) && onPage && c.mounted) Navigator.pop(c);
  }
  changed?.call();
}

/// Edit sheet: name, make, model, area, control, serial and custom fields.
Future<void> editAsset(BuildContext c, Asset a) async {
  final f = {
    'Name': TextEditingController(text: a.name), 'Asset ID / tag': TextEditingController(text: a.tag), 'Make': TextEditingController(text: a.make), 'Model': TextEditingController(text: a.model),
    'Area': TextEditingController(text: a.area), 'Control': TextEditingController(text: a.control), 'Serial no': TextEditingController(text: a.serial),
  };
  final scanKind = {'Model': 'model', 'Serial no': 'serial', 'Area': 'location'};
  final custom = [for (final e in a.custom.entries) (TextEditingController(text: e.key), TextEditingController(text: e.value))];
  final ok = await showAppSheet<bool>(
      context: c,
      size: PanelSize.half, title: 'Edit ${a.name}',
      builder: (ctx) => StatefulBuilder(
          builder: (ctx, set) => Padding(
              padding: EdgeInsets.zero,
              child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
                for (final e in f.entries)
                  Padding(
                      padding: const EdgeInsets.only(bottom: Space.m),
                      child: TextField(
                          key: Key('edit_${e.key}'),
                          controller: e.value,
                          decoration: InputDecoration(labelText: e.key, suffixIcon: scanKind[e.key] == null ? null : scanButton(ctx, e.value, kind: scanKind[e.key]!)))),
                SectionLabel('Custom fields', icon: Icons.dashboard_customize, color: AppColors.section['Custom links']!),
                for (final (k, v) in custom)
                  Padding(
                      padding: const EdgeInsets.only(bottom: Space.s),
                      child: Row(children: [
                        Expanded(flex: 2, child: TextField(controller: k, decoration: const InputDecoration(labelText: 'Field', isDense: true))),
                        const SizedBox(width: Space.s),
                        Expanded(flex: 3, child: TextField(controller: v, decoration: InputDecoration(labelText: 'Value', isDense: true, suffixIcon: scanButton(ctx, v)))),
                        IconButton(tooltip: 'Remove field', icon: const Icon(Icons.close), onPressed: () => set(() => custom.removeWhere((x) => x.$1 == k))),
                      ])),
                Align(alignment: Alignment.centerLeft, child: AddButton('custom field', text: 'Add field', color: AppColors.section['Custom links'], onPressed: () => set(() => custom.add((TextEditingController(), TextEditingController()))))),
                const SizedBox(height: Space.m),
                PrimaryButton('Save changes', icon: Icons.check, onPressed: () => Navigator.pop(ctx, true)),
              ]))));
  if (ok != true) return;
  a.name = f['Name']!.text.trim().isEmpty ? a.name : f['Name']!.text.trim();
  a.tag = f['Asset ID / tag']!.text.trim(); // may be cleared: the ID line is then hidden
  a.make = f['Make']!.text.trim();
  a.model = f['Model']!.text.trim();
  a.area = f['Area']!.text.trim();
  a.control = f['Control']!.text.trim();
  a.serial = f['Serial no']!.text.trim();
  a.custom..clear()..addEntries([for (final (k, v) in custom) if (k.text.trim().isNotEmpty) MapEntry(k.text.trim(), v.text.trim())]);
  TreeStore.i.editAsset(a);
}

Future<void> changeAssetPhoto(BuildContext c, Asset a) async {
  final p = await pickPhoto(c, title: 'Photo for ${a.name}', allowRemove: a.photo != null);
  if (p == null) return;
  a.photo = p.label == 'none' ? null : p;
  TreeStore.i.editAsset(a);
}

/// v2.35.1: deletes after confirming; jobs keep their record (just without this machine). Undo + Recently deleted.
Future<bool> deleteAsset(BuildContext c, Asset a) => deleteAssetFlow(c, a);

/// Multi-select machines, grouped by area, with search. Returns the new selection or null.
Future<Set<String>?> pickAssets(BuildContext c, Set<String> initial, {String title = 'Linked machines'}) =>
    showPanel<Set<String>>(context: c, size: PanelSize.full, title: title, builder: (_) => AssetPicker(initial: initial, title: title, inPanel: true));

/// Single-select machine for a job. Returns the asset id, '' for "No machine", null if cancelled.
Future<String?> pickMachine(BuildContext c, {String? initial, String title = 'Which machine?'}) async {
  final v = await showPanel<Set<String>>(context: c, size: PanelSize.full, title: title, builder: (_) => AssetPicker(initial: {if (initial != null && initial.isNotEmpty) initial}, title: title, single: true, inPanel: true));
  return v == null ? null : (v.isEmpty ? '' : v.first);
}

class AssetPicker extends StatefulWidget {
  final Set<String> initial;
  final String title;
  final bool single;
  final bool inPanel;
  const AssetPicker({super.key, required this.initial, required this.title, this.single = false, this.inPanel = false});
  @override
  State<AssetPicker> createState() => _APState();
}

class _APState extends State<AssetPicker> {
  late final sel = {...widget.initial};
  final q = TextEditingController();
  @override
  Widget build(BuildContext c) {
    final t = TreeStore.i;
    final query = q.text.trim().toLowerCase();
    final by = <String, List<Asset>>{};
    for (final a in assets) {
      if (query.isNotEmpty && !'${a.name} ${a.make} ${a.id} ${a.area}'.toLowerCase().contains(query)) continue;
      final g = t.assetGroup[a.id];
      by.putIfAbsent(g == null ? 'Ungrouped' : t.pathText(g), () => []).add(a);
    }
    // v2.7: same style as the Add manuals & docs panel: padded search, option tiles and rows as ListCards, standard footer.
    Widget mark(bool on) => Icon(widget.single ? (on ? Icons.radio_button_checked : Icons.radio_button_off) : (on ? Icons.check_circle : Icons.circle_outlined), color: on ? AppColors.accent : Theme.of(c).colorScheme.outline);
    final okLabel = widget.single
        ? (sel.isEmpty ? 'Continue without machine' : 'Use ${machineLabel(sel.first)}')
        : (sel.isEmpty ? (widget.initial.isEmpty ? 'Skip' : 'Unlink all') : 'Link ${sel.length} machine${sel.length == 1 ? '' : 's'}');
    final list = ListView(key: const Key('panel_list'), padding: const EdgeInsets.only(bottom: Space.l), children: [
      Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s), child: AppSearchField(key: const Key('picker_search'), controller: q, hint: 'Search machines', onChanged: (_) => setState(() {}))),
      // v2.7.2: the selection, in both modes, under the standard yellow header with a count.
      if (sel.isNotEmpty) ...[
        SectionLabel('Current selection', key: const Key('current_selection'), icon: Icons.check_circle, count: sel.length),
        Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s),
            child: Align(
                alignment: Alignment.centerLeft,
                child: Wrap(spacing: Space.xs, runSpacing: Space.xs, children: [
                  for (final id in sel)
                    InputChip(key: Key('sel_$id'), label: Text(machineLabel(id)), onDeleted: () => setState(() => sel.remove(id)), avatar: const Icon(Icons.precision_manufacturing, size: 16)),
                ]))),
      ],
      for (final e in by.entries) ...[
        SectionLabel(e.key, icon: Icons.folder_open, trailing: widget.single ? null : TextButton(
            onPressed: () => setState(() {
                  final ids = e.value.map((a) => a.id);
                  ids.every(sel.contains) ? sel.removeAll(ids) : sel.addAll(ids);
                }),
            child: Text(e.value.every((a) => sel.contains(a.id)) ? 'None' : 'All'))),
        for (final a in e.value)
          ListCard(
              key: Key('pick_${a.id}'),
              leading: thumbOr(assetPhoto(a)?.thumb, assetType(a).$2, AppColors.assets, size: 44),
              color: AppColors.assets,
              title: a.name,
              subtitle: [a.make, a.tag].where((x) => x.isNotEmpty).join(' · '),
              trailing: mark(sel.contains(a.id)),
              onTap: () => setState(() => sel.contains(a.id) ? sel.remove(a.id) : widget.single ? (sel..clear()..add(a.id)) : sel.add(a.id))),
      ],
      if (by.isEmpty) const EmptyState('No matching machines', icon: Icons.search_off),
    ]);
    final footer = PanelFooter(key: const Key('picker_ok'), ok: okLabel, icon: sel.isEmpty ? Icons.arrow_forward : Icons.link, onOk: () => Navigator.pop(c, sel));
    if (widget.inPanel) return Column(children: [Expanded(child: list), footer]);
    return Scaffold(appBar: bar(widget.title), body: list, bottomNavigationBar: SafeArea(child: footer));
  }
}

/// 'Wash station #1 · Cell 2': machine name plus its parent group, so same-named machines are clear.
String machineLabel(String id) {
  final a = assets.where((a) => a.id == id).firstOrNull;
  if (a == null) return id;
  final g = TreeStore.i.assetGroup[a.id];
  final gn = g == null ? null : TreeStore.i.groups.where((x) => x.id == g).map((x) => x.name).firstOrNull;
  return gn == null ? a.name : '${a.name} · $gn';
}

/// Machine chips for a set of asset ids.
Widget machineChips(BuildContext c, Iterable<String> ids, {int max = 99, Color color = AppColors.assets}) {
  final list = ids.toList();
  return Wrap(spacing: Space.xs, runSpacing: Space.xs, children: [
    for (final id in list.take(max))
      AppChip(machineLabel(id), icon: Icons.precision_manufacturing, color: color),
    if (list.length > max) AppChip('+${list.length - max}', color: color),
  ]);
}
