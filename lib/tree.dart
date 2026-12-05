// Black Book equipment hierarchy: groups of unlimited depth (Site > Area > Cell > ...),
// persisted with shared_preferences. Asset pages stay in hub.dart.
import 'share_bundle.dart';
import 'share_menu.dart';
import 'backups.dart' show restoreFromFile;
import 'share_ui.dart';
import 'dart:convert';
import 'store.dart' show AppDb;
import 'parts.dart' show PartsStore;
import 'add_content.dart' show infoToJson, infoFromJson;
import 'package:flutter/material.dart';
import 'trash.dart';
import 'selection.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'main.dart';
import 'ds.dart';
import 'quick_photo.dart' show QuickInboxScreen;
import 'gallery.dart' show GalleryScreen;
import 'data.dart';
import 'docs.dart';
import 'hub.dart';
import 'asset_edit.dart';

class Group {
  final String id;
  String name;
  String? parent;
  final List<String> notes, docs;
  Group(this.id, this.name, this.parent, {List<String>? notes, List<String>? docs}) : notes = notes ?? [], docs = docs ?? [];
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'parent': parent, 'notes': notes, 'docs': docs};
  factory Group.fromJson(Map j) => Group(j['id'], j['name'], j['parent'], notes: List<String>.from(j['notes'] ?? []), docs: List<String>.from(j['docs'] ?? []));
}

class TreeStore extends ChangeNotifier {
  static final i = TreeStore();
  final groups = <Group>[];
  final assetGroup = <String, String>{}; // assetId -> groupId
  final userAssets = <Asset>[];
  final edits = <String, Map>{}; // assetId -> edited fields (demo assets too)
  final deleted = <String>{};
  static const _k = 'fixit_tree_v2';

  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_k);
      if (raw != null) {
        final j = jsonDecode(raw) as Map;
        groups..clear()..addAll([for (final g in j['groups']) Group.fromJson(g)]);
        assetGroup..clear()..addAll(Map<String, String>.from(j['assetGroup']));
        for (final a in j['userAssets'] ?? []) {
          final x = Asset(a['id'], a['name'], a['make'], a['control'], a['area'], a['rs'])..apply(a);
          userAssets.add(x);
          if (!assets.any((y) => y.id == x.id)) assets.add(x);
        }
        for (final e in Map<String, dynamic>.from(j['edits'] ?? {}).entries) {
          edits[e.key] = e.value as Map;
          for (final a in assets.where((a) => a.id == e.key)) { a.apply(e.value as Map); }
        }
        deleted.addAll([for (final d in j['deleted'] ?? []) d as String]);
        assets.removeWhere((a) => deleted.contains(a.id));
      } else {
        _seed();
      }
    } catch (_) {
      _seed();
    }
    notifyListeners();
  }

  Future<void> save({bool strict = false}) async {
    notifyListeners();
    try {
      final p = await SharedPreferences.getInstance();
      final saved = await p.setString(_k, jsonEncode({
        'groups': [for (final g in groups) g.toJson()],
        'assetGroup': assetGroup,
        'userAssets': [for (final a in userAssets) a.toJson()],
        'edits': edits,
        'deleted': deleted.toList(),
      }));
      if (!saved) throw StateError('Could not save equipment hierarchy');
    } catch (_) {
      if (strict) rethrow;
    }
  }

  /// Seven areas at the top level (no site wrapper). The key was bumped to v2 so
  /// v0.6/v0.7 saved trees reset cleanly to this layout. User-created assets are kept.
  void _seed() {
    groups
      ..clear()
      ..addAll([
        Group('g_c1', 'Cell 1', null, notes: ['Cell master PC restarts after the FMS update (DEMO)'], docs: ['Cell overview (DEMO)']),
        Group('g_c2', 'Cell 2', null),
        Group('g_c3', 'Cell 3', null),
        Group('g_c4', 'Cell 4', null),
        Group('g_cg', 'Conventional Grind', null),
        Group('g_edm', 'EDM', null),
        Group('g_laser', 'Laser Bay', null, notes: ['Laser controlled area: authorised persons only (DEMO)']),
      ]);
    final byName = {for (final g in groups) g.name: g.id};
    assetGroup.clear();
    for (final a in assets) {
      final g = byName[a.area];
      if (g != null) assetGroup[a.id] = g;
    }
  }

  Group? byId(String? id) => id == null ? null : groups.where((g) => g.id == id).firstOrNull;
  List<Group> children(String? id) => groups.where((g) => g.parent == id).toList()..sort((a, b) => a.name.compareTo(b.name));
  List<Asset> assetsIn(String? id) => assets.where((a) => assetGroup[a.id] == id).toList();
  List<Group> path(String? id) {
    final out = <Group>[];
    var g = byId(id);
    while (g != null) {
      out.insert(0, g);
      g = byId(g.parent);
    }
    return out;
  }
  bool isUnder(String id, String ancestor) => path(id).any((g) => g.id == ancestor);
  List<Asset> allAssets(String id) => assets.where((a) => assetGroup[a.id] != null && isUnder(assetGroup[a.id]!, id)).toList();
  int allGroups(String id) => groups.where((g) => g.id != id && isUnder(g.id, id)).length;
  String pathText(String? id) => path(id).map((g) => g.name).join(' › ');

  Group add(String name, String? parent) {
    final g = Group('g${DateTime.now().microsecondsSinceEpoch}', name, parent);
    groups.add(g);
    save();
    return g;
  }
  void rename(Group g, String name) { g.name = name; save(); }
  void move(Group g, String? parent) { g.parent = parent; save(); }
  /// Deleting a group never deletes assets: its sub-groups and assets move up one level.
  void delete(Group g) {
    for (final ch in children(g.id)) {
      ch.parent = g.parent;
    }
    for (final a in assetsIn(g.id)) {
      if (g.parent == null) { assetGroup.remove(a.id); } else { assetGroup[a.id] = g.parent!; }
    }
    groups.remove(g);
    save();
  }
  void editAsset(Asset a) {
    edits[a.id] = a.toJson();
    save();
  }
  void deleteAsset(Asset a) {
    assets.remove(a);
    userAssets.remove(a);
    assetGroup.remove(a.id);
    edits.remove(a.id);
    if (!a.id.startsWith('USR')) deleted.add(a.id);
    save();
  }
  void putAsset(String assetId, String? group) {
    if (group == null) { assetGroup.remove(assetId); } else { assetGroup[assetId] = group; }
    save();
  }
  Asset newAsset(String name, String make, String? group) {
    final a = Asset(_freeAssetId(), name, make.isEmpty ? '—' : make, '—', group == null ? '' : byId(group)!.name, '');
    assets.add(a);
    userAssets.add(a);
    putAsset(a.id, group);
    return a;
  }
}

/// Group picker. Returns '' for top level, a group id, or null if cancelled.
Future<String?> pickGroup(BuildContext c, {String? exclude, String title = 'Move to…'}) {
  final t = TreeStore.i;
  List<Widget> rows(String? parent, int depth) => [
        for (final g in t.children(parent))
          if (exclude == null || (g.id != exclude && !t.isUnder(g.id, exclude))) ...[
            Padding(padding: EdgeInsets.only(left: depth * 20.0), child: ListCard(icon: Icons.folder, color: AppColors.assets, title: g.name, subtitle: TreeStore.i.pathText(g.id), onTap: () => Navigator.pop(c, g.id))),
            ...rows(g.id, depth + 1),
          ],
      ];
  return showAppSheet<String>(
      context: c,
      size: PanelSize.full, title: title,
      builder: (_) => ListView(key: const Key('panel_list'), children: [
            ListCard(icon: Icons.vertical_align_top, color: AppColors.accent, title: 'Top level (no group)', subtitle: 'Shown directly on the Assets tab', onTap: () => Navigator.pop(c, '')),
            const SectionLabel('Groups', icon: Icons.folder_open),
            ...rows(null, 0),
            const SizedBox(height: Space.l),
          ]));
}

Widget _counts(String id) {
  final t = TreeStore.i;
  final ng = t.allGroups(id), na = t.allAssets(id).length;
  return Text('${ng > 0 ? '$ng group${ng == 1 ? '' : 's'} · ' : ''}$na asset${na == 1 ? '' : 's'}', style: const TextStyle(fontSize: 12));
}

// ---------------- Assets tab: drill-down cards ----------------
const ungrouped = '__ungrouped';

/// Rough machine type from the asset name/make, for the summary icons on a box.
(String, IconData) assetType(Asset a) {
  final n = '${a.name} ${a.make}'.toLowerCase();
  if (n.contains('grind')) return ('grinder', Icons.album);
  if (n.contains('cmm')) return ('CMM', Icons.straighten);
  if (n.contains('wash')) return ('wash', Icons.water_drop);
  if (n.contains('robot') || n.contains('fanuc')) return ('robot', Icons.precision_manufacturing);
  if (n.contains('edm')) return ('EDM', Icons.bolt);
  if (n.contains('laser')) return ('laser', Icons.flare);
  return ('machine', Icons.settings);
}

String? _lastJob(Iterable<Asset> as_) {
  final ids = as_.map((a) => a.id).toSet();
  int? best;
  String? out;
  for (final j in jobs.where((j) => j.onAny(ids))) {
    final p = j.date.split('/');
    if (p.length != 3) continue;
    final k = int.parse(p[2]) * 10000 + int.parse(p[1]) * 100 + int.parse(p[0]);
    if (best == null || k > best) { best = k; out = j.date.substring(0, 5); }
  }
  return out;
}

/// The asset's own photo, else its first hub photo.
Photo? assetPhoto(Asset a) => a.photo ?? (hubFor(a.id).photos.isEmpty ? null : hubFor(a.id).photos.first);

Photo? _cover(Iterable<Asset> as_) {
  for (final a in as_) {
    final p = assetPhoto(a);
    if (p != null) return p;
  }
  return null;
}

Future<void> _groupMenu(BuildContext c, Group g, String action) async {
  final t = TreeStore.i;
  switch (action) {
    case 'share':
      await shareItem(c, ShareTarget.group(g));
    case 'backup':
      await shareItem(c, ShareTarget.group(g), backup: true);
    case 'import':
      await restoreFromFile(c, here: 'assets');
    case 'overview':
      go(c, GroupScreen(groupId: g.id));
    case 'rename':
      final n = await askText(c, 'Rename group', hint: g.name);
      if (n != null) t.rename(g, n);
    case 'duplicate':
      final n = await askText(c, 'Duplicate group', initial: '${g.name} (copy)', ok: 'Duplicate', label: 'Name of the copy');
      if (n != null && n.trim().isNotEmpty) { duplicateGroup(g, n.trim()); if (c.mounted) snack(c, 'Group duplicated with its assets'); }
    case 'move':
      final to = await pickGroup(c, exclude: g.id, title: 'Move "${g.name}" to…');
      if (to != null) t.move(g, to.isEmpty ? null : to);
    case 'delete':
      final ok = await showPanelDialog<bool>(
          context: c,
          useRootNavigator: false,
          builder: (d) => PanelDialog(title: Text('Delete "${g.name}"?'), content: const Text('Its sub-groups and assets move up one level. Nothing else is deleted. You can restore it from Settings › Recently deleted for 7 days.'), actions: [
                TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
                FilledButton(style: FilledButton.styleFrom(backgroundColor: AppColors.danger), onPressed: () => Navigator.pop(d, true), child: const Text('Delete')),
              ]));
      if (ok == true) { final tr = trashGroup(g); if (c.mounted) _groupUndo(c, g, tr); }
  }
}

void _groupUndo(BuildContext c, Group g, TrashItem t) => ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('Deleted group "${g.name}"'), duration: const Duration(seconds: 6), action: SnackBarAction(label: 'Undo', onPressed: () => restoreTrash(t))));

Widget _menu(BuildContext c, Group g) => optionsButton(
    key: Key('menu_${g.id}'),
    tooltip: 'Group options',
    onPressed: () async {
      final v = await pickOption(c, g.name, const [
        Opt('overview', 'Overview', Icons.insights), Opt('share', 'Share group', Icons.share), Opt('backup', 'Back up group', Icons.save_alt), Opt('import', 'Import into group', Icons.file_open),
        Opt('rename', 'Rename', Icons.edit), Opt('duplicate', 'Duplicate', Icons.copy_all), Opt('move', 'Move', Icons.drive_file_move), Opt('delete', 'Delete', Icons.delete_outline, danger: true),
      ], color: AppColors.assets);
      if (v != null && c.mounted) _groupMenu(c, g, v);
    });

/// One large box: cover, name, summary chips, type icons and recent activity.
class GroupBox extends StatelessWidget {
  final Group? group; // null = Ungrouped box
  const GroupBox({super.key, this.group});
  @override
  Widget build(BuildContext c) {
    final t = TreeStore.i;
    final g = group;
    final as_ = g == null ? t.assetsIn(null) : t.allAssets(g.id);
    final subs = g == null ? 0 : t.children(g.id).length;
    final types = <String, (IconData, int)>{};
    for (final a in as_) {
      final (n, i) = assetType(a);
      types[n] = (i, (types[n]?.$2 ?? 0) + 1);
    }
    final cover = _cover(as_);
    final last = _lastJob(as_);
    final njobs = jobs.where((j) => j.onAny({for (final x in as_) x.id})).length;
    final scheme = Theme.of(c).colorScheme;
    return Card(
        key: Key('box_${g?.id ?? ungrouped}'),
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
            onTap: () => go(c, LevelScreen(groupId: g?.id ?? ungrouped)),
            onLongPress: g == null ? null : () => _groupMenu(c, g, 'move'),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(
                  height: 84,
                  child: Stack(fit: StackFit.expand, children: [
                    cover != null
                        ? Image(image: cover.cover, fit: BoxFit.cover, color: Colors.black26, colorBlendMode: BlendMode.darken)
                        : ColoredBox(color: scheme.surfaceContainerHighest, child: Icon(g == null ? Icons.inbox : Icons.folder, size: 40, color: AppColors.accent)),
                    if (g != null) Positioned(right: 0, top: 0, child: Container(decoration: const BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.only(bottomLeft: Radius.circular(12))), child: _menu(c, g))),
                  ])),
              Expanded(child: SingleChildScrollView(physics: const NeverScrollableScrollPhysics(), child: Padding(
                  padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.s),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(g?.name ?? 'Ungrouped', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text('${as_.length} machine${as_.length == 1 ? '' : 's'}${subs > 0 ? ' · $subs sub-group${subs == 1 ? '' : 's'}' : ''}', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                    const SizedBox(height: 6),
                    Wrap(spacing: 8, runSpacing: 2, children: [
                      for (final e in types.entries.take(4))
                        Row(mainAxisSize: MainAxisSize.min, children: [Icon(e.value.$1, size: 14, color: AppColors.accent), const SizedBox(width: 2), Flexible(child: Text('${e.value.$2} ${e.key}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)))]),
                    ]),
                    const SizedBox(height: 4),
                    Text(last != null ? 'Last job $last · $njobs jobs' : '$njobs jobs', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: scheme.outline)),
                  ])))),
            ])));
  }
}

/// Asset card for a level: photo, name, make and a one-line activity summary.
class AssetCard extends StatelessWidget {
  final Asset asset;
  final SelectionController<String>? sel;
  const AssetCard(this.asset, {super.key, this.sel});
  @override
  Widget build(BuildContext c) {
    final a = asset;
    final (tn, ti) = assetType(a);
    final last = _lastJob([a]);
    // v2.5: the same list card as Jobs, Parts and SOPs (photo thumb, title, meta line, subtle ⋯).
    final lj = lastJobOn(a.id);
    return (ListCard(
            fixed: true,
            selection: sel,
            selectionId: a.id,
            key: Key('asset_${a.id}'),
            leading: thumbOr(assetPhoto(a)?.thumb, ti, AppColors.assets, size: 48),
            color: AppColors.assets,
            title: a.name,
            subtitle: [if (a.make.isNotEmpty) a.make, tn].join(' · '),
            tags: [
              if (lj != null) RowTag('Last job ${last ?? lj.date}', AppColors.jobs, key: Key('asset_last_${a.id}'), icon: Icons.build, onTap: () => go(c, JobScreen(job: lj))),
              if (jobs.where((j) => j.on(a.id) && j.isOpen).length case final n when n > 0) RowTag('$n open', jobStatusColour('open'), icon: Icons.circle),
            ],
            onLongPress: () => assetOptions(c, a),
            trailing: assetMenu(c, a),
            onTap: () => go(c, AssetScreen(asset: a))));
  }
}

class AssetsTab extends StatelessWidget {
  const AssetsTab({super.key});
  @override
  Widget build(BuildContext c) => const LevelScreen(groupId: null);
}

/// One level of the hierarchy: sub-group boxes first, then asset cards. Top level when groupId is null.
class LevelScreen extends StatelessWidget {
  final String? groupId;
  const LevelScreen({super.key, required this.groupId});
  static final _qs = <String, ValueNotifier<String>>{};
  ValueNotifier<String> get _q => _qs.putIfAbsent(groupId ?? '_top', () => ValueNotifier(''));
  static final _fs = <String, ValueNotifier<String>>{};
  ValueNotifier<String> get _f => _fs.putIfAbsent(groupId ?? '_top', () => ValueNotifier('all'));

  Widget _grid(List<Widget> kids) => GridView.count(
      crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: Space.m), mainAxisSpacing: Space.m, crossAxisSpacing: Space.m, childAspectRatio: 0.92, children: kids);

  @override
  Widget build(BuildContext c) {
    final t = TreeStore.i;
    return ListenableBuilder(
        listenable: t,
        builder: (_, _) {
          final top = groupId == null, loose = groupId == ungrouped;
          final g = (top || loose) ? null : t.byId(groupId);
          if (!top && !loose && g == null) return Scaffold(appBar: bar('Group'), body: const EmptyState('This group was deleted'));
          final subs = (top || !loose) ? t.children(g?.id) : <Group>[];
          final as_ = loose ? t.assetsIn(null) : top ? <Asset>[] : t.assetsIn(g!.id);
          final title = top ? 'Assets' : loose ? 'Ungrouped' : g!.name;
          final add = IconButton(key: const Key('level_add'), tooltip: 'Add', icon: const Icon(Icons.add), onPressed: () => _add(c, g));
          final path = g == null ? <Group>[] : t.path(g.id);
          return SelectionHost<String>(builder: (c, sel) {
          sel.prune(assets.map((a) => a.id));
          List<Asset> picked() => [for (final a in assets) if (sel.has(a.id)) a];
          Iterable<String> visible() {
            final q = _q.value, f = _f.value;
            final pool = top ? assets : loose ? t.assetsIn(null) : t.assetsIn(g!.id);
            if (q.isNotEmpty) {
              final all = top ? assets : loose ? t.assetsIn(null) : t.allAssets(g!.id);
              return [for (final a in all) if ('${a.name} ${a.make} ${a.model} ${a.control} ${a.area} ${a.serial} ${a.id} ${a.custom.values.join(' ')}'.toLowerCase().contains(q)) a.id];
            }
            if (f == 'groups') return const [];
            if (top) return f == 'machines' ? [for (final a in assets) a.id] : const [];
            return [for (final a in pool) a.id];
          }
          final actions = <SelAction>[
            SelAction('share', 'Share', Icons.share, () async {
              final l = picked();
              final v = await pickOption(c, 'Share ${l.length} machines', const [Opt('share', 'Share', Icons.share), Opt('backup', 'Back up items', Icons.save_alt)], color: AppColors.assets);
              if (v == null || !c.mounted) return;
              await shareItem(c, ShareTarget.ofAssets('asset', l.length == 1 ? l.first.name : '${l.length} machines', l), backup: v == 'backup');
            }),
            SelAction('move', 'Move', Icons.drive_file_move, () async {
              final l = picked();
              final to = await pickGroup(c, title: 'Move ${l.length} machines to…');
              if (to == null) return;
              for (final a in l) { TreeStore.i.putAsset(a.id, to.isEmpty ? null : to); }
              sel.exit();
              if (c.mounted) snack(c, 'Moved ${l.length} machine${l.length == 1 ? '' : 's'}');
            }),
            SelAction('duplicate', 'Duplicate', Icons.copy_all, () {
              final l = picked();
              for (final a in l) { duplicateAsset(a, '${a.name} (copy)'); }
              sel.exit();
              snack(c, 'Duplicated ${l.length} machine${l.length == 1 ? '' : 's'}');
            }),
            SelAction('delete', 'Delete', Icons.delete_outline, () {
              final l = picked();
              final js = jobs.where((j) => l.any((a) => j.on(a.id))).length;
              bulkDelete<String>(c, sel, noun: 'machine', count: l.length,
                  detail: '${js > 0 ? '$js job${js == 1 ? ' is' : 's are'} kept, just without these machines. ' : ''}Their notes and photos go too. Linked parts and SOPs are kept but unlinked. You can undo straight after, or restore from Settings › Recently deleted for 7 days.',
                  run: () async {
                    final ts = [for (final a in l) trashAsset(a)];
                    return () { for (final x in ts.reversed) { restoreTrash(x); } };
                  });
            }, danger: true),
          ];
          final extras = <SelAction>[
            if (sel.count == 1) SelAction('options', 'Options for this machine', Icons.more_horiz, () { final a = picked().first; sel.exit(); assetOptions(c, a); }),
          ];
          return Scaffold(
              bottomNavigationBar: sel.active ? SelectionActionBar(actions: actions) : null,
              appBar: sel.active ? selectionAppBar<String>(c, sel, all: visible, extras: extras) : top ? topBar(c, title, onAdd: () => _add(c, g), addKey: const Key('level_add'), menu: ShareBackupMenu(key: const Key('section_menu'), level: ShareLevel.section, section: 'assets', target: () => ShareTarget.section('assets'))) : bar(title, actions: [if (!loose) add, if (g != null) _menu(c, g)]),
              body: ListView(padding: const EdgeInsets.only(bottom: Space.xl), children: [
                if (!top) _crumbs(c, loose ? null : g, path),
                Builder(builder: (_) {
                  final all = top ? assets : loose ? t.assetsIn(null) : t.allAssets(g!.id);
                  final ids = all.map((a) => a.id).toSet();
                  return HeroHeader(section: true, 
                      eyebrow: top ? 'Your equipment' : loose ? 'Not in a group' : (path.length > 1 ? path[path.length - 2].name : 'Area'),
                      title: top ? 'Assets' : title,
                      subtitle: top ? 'Your areas, cells and machines. Tap an area to drill in, or search every machine' : 'Groups and machines inside $title. Tap one to open it',
                      icon: top ? Icons.precision_manufacturing : Icons.folder_open,
                      color: AppColors.assets,
                      image: top ? null : _cover(all)?.cover,
                      stats: [
                        if (top) HeroStat('areas', value: t.children(null).length) else HeroStat('groups', value: subs.length),
                        HeroStat('machines', value: all.length),
                        HeroStat('jobs', value: jobs.where((j) => j.onAny(ids)).length),
                        HeroStat('parts', value: PartsStore.i.parts.where((p) => p.assetIds.any(ids.contains)).length),
                      ],
                      quick: top ? [
                        HeroQuick('Add area', Icons.add, () => _add(c, g), key: const Key('hq_add')),
                        HeroQuick('Quick photos', Icons.photo_camera_back, () => go(c, const QuickInboxScreen()), key: const Key('hq_inbox')),
                        HeroQuick('Gallery', Icons.photo_library, () => go(c, const GalleryScreen()), key: const Key('hq_gallery')),
                      ] : const [],
                      bottom: AppSearchField(key: const Key('assets_search'), hint: top ? 'Search machines: name, make, control, serial' : 'Search in $title', onChanged: (v) => _q.value = v.trim().toLowerCase()));
                }),
                ValueListenableBuilder<String>(
                    valueListenable: _q,
                    builder: (_, q, rest) {
                      if (q.isEmpty) return rest!;
                      final pool = top ? assets : loose ? t.assetsIn(null) : t.allAssets(g!.id);
                      final hits = pool.where((a) => '${a.name} ${a.make} ${a.model} ${a.control} ${a.area} ${a.serial} ${a.id} ${a.custom.values.join(' ')}'.toLowerCase().contains(q)).toList();
                      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        SectionHeader('Machines', count: hits.length),
                        if (hits.isEmpty) const EmptyState('No machines match', icon: Icons.search_off) else Column(children: [for (final a in hits) AssetCard(a, sel: sel)]),
                      ]);
                    },
                    child: ValueListenableBuilder<String>(valueListenable: _f, builder: (_, f, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                FilterBar([
                  AppFilterChip('All', key: const Key('assetf_all'), color: AppColors.assets, count: subs.length + as_.length + (top && t.assetsIn(null).isNotEmpty ? 1 : 0), selected: f == 'all', onSelected: (_) => _f.value = 'all'),
                  AppFilterChip('Groups', key: const Key('assetf_groups'), icon: Icons.folder, color: AppColors.assets, count: subs.length, selected: f == 'groups', onSelected: (_) => _f.value = 'groups'),
                  AppFilterChip('Machines', key: const Key('assetf_machines'), icon: Icons.precision_manufacturing, color: AppColors.assets, count: top ? assets.length : as_.length, selected: f == 'machines', onSelected: (_) => _f.value = 'machines'),
                ]),
                if (g != null)
                  Padding(
                      padding: const EdgeInsets.fromLTRB(Space.m, Space.xs, Space.m, Space.s),
                      child: OutlinedButton.icon(key: const Key('overview'), onPressed: () => go(c, GroupScreen(groupId: g.id)), icon: const Icon(Icons.insights), label: Text('Overview · ${t.allAssets(g.id).length} machines, jobs, manuals'))),
                if (f == 'machines' && top) ...[SectionHeader('Machines', count: assets.length), if (assets.isEmpty) const SizedBox() else Column(children: [for (final a in assets) AssetCard(a, sel: sel)])],
                if (f != 'machines' && (subs.isNotEmpty || (top && t.assetsIn(null).isNotEmpty))) ...[
                  SectionHeader('Groups', count: subs.length + (top && t.assetsIn(null).isNotEmpty ? 1 : 0)),
                  _grid([for (final s in subs) GroupBox(group: s), if (top && t.assetsIn(null).isNotEmpty) const GroupBox()]),
                ],
                if (f != 'groups' && as_.isNotEmpty) ...[SectionHeader('Machines', count: as_.length), Column(children: [for (final a in as_) AssetCard(a, sel: sel)])],
                if (subs.isEmpty && as_.isEmpty && (!top || assets.isEmpty)) ListEmpty(icon: Icons.precision_manufacturing, color: AppColors.assets, title: top ? 'No machines yet' : 'This group is empty', hint: top ? 'Add an area or cell, then machines inside it. Or import your assets CSV.' : 'Add a sub-group or a machine here.', action: top ? 'Add area or machine' : 'Add', onAction: () => _add(c, g)),
                if (top) Padding(padding: const EdgeInsets.all(Space.l), child: Text('Tip: long-press a box to move it. Use ⋯ to rename or delete.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Theme.of(c).colorScheme.outline))),
                    ]))),
              ]));
          });
        });
  }

  /// Slim breadcrumb, scrolled so the current level is visible.
  Widget _crumbs(BuildContext c, Group? g, List<Group> path) {
    const cur = TextStyle(fontWeight: FontWeight.w800);
    final items = <Widget>[
      TextButton(onPressed: () => Navigator.of(c).popUntil((r) => r.isFirst), child: const Text('Assets')),
      if (g == null) const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Center(child: Text('Ungrouped', style: cur))),
      for (final p in path)
        p.id == g!.id
            ? Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Center(child: Text(p.name, style: cur)))
            : TextButton(onPressed: () => Navigator.of(c).popUntil((r) => r.settings.name == p.id || r.isFirst), child: Text(p.name)),
    ];
    final row = <Widget>[];
    for (var i = 0; i < items.length; i++) {
      if (i > 0) row.add(const Icon(Icons.chevron_right, size: 16));
      row.add(items[i]);
    }
    return SizedBox(height: 40, child: ListView(scrollDirection: Axis.horizontal, reverse: true, padding: const EdgeInsets.symmetric(horizontal: Space.s), children: row.reversed.toList()));
  }

  Future<void> _add(BuildContext c, Group? g) async {
    final t = TreeStore.i;
    final v = g == null
        ? 'group'
        : await showAppSheet<String>(
            context: c,
            title: 'Add to ${g.name}',
            builder: (_) => Column(mainAxisSize: MainAxisSize.min, children: [
                  ListCard(icon: Icons.create_new_folder, color: AppColors.assets, title: 'Sub-group', subtitle: 'A cell or area inside ${g.name}', onTap: () => Navigator.pop(c, 'group')),
                  ListCard(icon: Icons.add_box, color: AppColors.accent, title: 'Machine / asset', subtitle: 'New, or move an existing one here', onTap: () => Navigator.pop(c, 'asset')),
                  const SizedBox(height: Space.s),
                ]));
    if (v == null || !c.mounted) return;
    if (v == 'asset') return GroupScreen(groupId: g!.id).addAsset(c, g);
    final n = await askText(c, g == null ? 'New top-level group' : 'New sub-group in ${g.name}', hint: 'e.g. Site, Area or Cell');
    if (n != null) t.add(n, g?.id);
  }
}

// ---------------- Group hub ----------------
class GroupScreen extends StatelessWidget {
  final String groupId;
  const GroupScreen({super.key, required this.groupId});

  @override
  Widget build(BuildContext c) {
    final t = TreeStore.i;
    return ListenableBuilder(
        listenable: t,
        builder: (_, _) {
          final g = t.byId(groupId);
          if (g == null) return Scaffold(appBar: bar('Group'), body: const EmptyState('Group deleted'));
          final all = t.allAssets(g.id);
          final ids = all.map((a) => a.id).toSet();
          final js = jobs.where((j) => j.onAny(ids)).toList();
          final mans = <String, List<Asset>>{};
          for (final a in all) {
            for (final m in DocStore.i.titlesFor(a.id)) {
              (mans[m] ??= []).add(a);
            }
          }
          final path = t.path(g.id);
          Asset byId(String id) => assets.firstWhere((a) => a.id == id);
          return Scaffold(
              appBar: bar(g.name, actions: [
                ShareBackupMenu(key: const Key('share_group'), level: ShareLevel.group, section: 'assets', groupId: g.id, tooltip: 'Group: share & backup', target: () => ShareTarget.group(g)),
                optionsButton(key: const Key('group_menu'), tooltip: 'Group options', onPressed: () async {
                      final v = await pickOption(c, g.name, const [Opt('rename', 'Rename', Icons.edit), Opt('move', 'Move', Icons.drive_file_move), Opt('delete', 'Delete group', Icons.delete_outline, danger: true)], color: AppColors.assets);
                      if (v == null || !c.mounted) return;
                      switch (v) {
                        case 'rename':
                          final n = await askText(c, 'Rename group', hint: g.name);
                          if (n != null) t.rename(g, n);
                        case 'move':
                          final to = await pickGroup(c, exclude: g.id);
                          if (to != null) t.move(g, to.isEmpty ? null : to);
                        case 'delete':
                          final ok = await showPanelDialog<bool>(
                              context: c,
                              useRootNavigator: false,
                              builder: (d) => PanelDialog(
                                      title: Text('Delete "${g.name}"?'),
                                      content: Text('Its ${t.children(g.id).length} sub-groups and ${t.assetsIn(g.id).length} assets move up to ${path.length > 1 ? path[path.length - 2].name : 'the top level'}. Nothing else is deleted.'),
                                      actions: [
                                        TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
                                        FilledButton(style: FilledButton.styleFrom(backgroundColor: AppColors.danger), onPressed: () => Navigator.pop(d, true), child: const Text('Delete group')),
                                      ]));
                          if (ok == true) {
                            final tr = trashGroup(g);
                            if (c.mounted) { _groupUndo(c, g, tr); Navigator.pop(c); }
                          }
                      }
                    }),
              ]),
              body: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
                // Breadcrumbs
                SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, 0),
                    child: Row(children: [
                      ActionChip(avatar: const Icon(Icons.account_tree, size: 18), label: const Text('Assets'), onPressed: () => Navigator.of(c).popUntil((r) => r.isFirst)),
                      for (final p in path) ...[
                        const Icon(Icons.chevron_right, size: 18),
                        p.id == g.id ? Chip(label: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w800)), backgroundColor: AppColors.accent.withValues(alpha: 0.25)) : ActionChip(label: Text(p.name), onPressed: () => Navigator.of(c).pushReplacement(MaterialPageRoute(builder: (_) => GroupScreen(groupId: p.id)))),
                      ],
                    ])),
                Padding(
                    padding: const EdgeInsets.all(Space.m),
                    child: Row(children: [
                      for (final s in [('${t.children(g.id).length}', 'sub-groups'), ('${all.length}', 'assets'), ('${js.length}', 'jobs'), ('${mans.length}', 'manuals')])
                        Expanded(child: Column(children: [Text(s.$1, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: AppColors.accent)), Text(s.$2, style: const TextStyle(fontSize: 11))])),
                    ])),
                SectionCard(icon: Icons.folder, title: 'Sub-groups (${t.children(g.id).length})', action: AddButton('sub-group', onPressed: () async {
                  final n = await askText(c, 'New sub-group in ${g.name}', hint: 'e.g. Cell 2');
                  if (n != null) t.add(n, g.id);
                }), children: t.children(g.id).isEmpty ? [const EmptyState('No sub-groups')] : [
                  for (final ch in t.children(g.id)) ListTile(leading: const Icon(Icons.folder, color: AppColors.accent), title: Text(ch.name), subtitle: _counts(ch.id), trailing: const Icon(Icons.chevron_right), onTap: () => go(c, GroupScreen(groupId: ch.id))),
                ]),
                SectionCard(icon: Icons.precision_manufacturing, title: 'Assets here (${t.assetsIn(g.id).length})', action: AddButton('asset', onPressed: () => addAsset(c, g)), children: t.assetsIn(g.id).isEmpty ? [const EmptyState('No assets directly in this group')] : [
                  for (final a in t.assetsIn(g.id))
                    ListTile(
                        leading: hubFor(a.id).photos.isEmpty ? const Icon(Icons.precision_manufacturing) : ClipRRect(borderRadius: BorderRadius.circular(6), child: Image(image: hubFor(a.id).photos.first.thumb, width: 44, height: 44, fit: BoxFit.cover)),
                        title: Text('${a.make} ${a.name}'),
                        subtitle: a.tag.isEmpty ? null : Text(a.tag),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => go(c, AssetScreen(asset: a))),
                ]),
                SectionCard(icon: Icons.build, title: 'Jobs from all assets below (${js.length})', children: js.isEmpty ? [const EmptyState('No jobs yet')] : [
                  for (final j in js)
                    ListTile(
                        leading: j.photos.isEmpty ? const Icon(Icons.history) : ClipRRect(borderRadius: BorderRadius.circular(6), child: Image(image: j.photos.first.thumb, width: 44, height: 44, fit: BoxFit.cover)),
                        title: Text('${j.id} ${j.title}'),
                        subtitle: Text('${j.date} · ${j.machines.where((m) => ids.contains(m)).map((m) => byId(m).name).join(', ')}'),
                        onTap: () => go(c, JobScreen(job: j))),
                ]),
                SectionCard(icon: Icons.picture_as_pdf, title: 'Manuals below (${mans.length})', children: mans.isEmpty ? [const EmptyState('No manuals yet')] : [
                  for (final m in mans.entries) ListTile(leading: const Icon(Icons.picture_as_pdf), title: Text(m.key), subtitle: Text(m.value.map((a) => a.name).join(', ')), onTap: () => openDoc(c, m.key)),
                ]),
                SectionCard(icon: Icons.note, title: 'Group notes (${g.notes.length})', action: AddButton('note', onPressed: () async {
                  final n = await askText(c, 'Note for ${g.name}');
                  if (n != null) { g.notes.insert(0, n); t.save(); }
                }), children: g.notes.isEmpty ? [const EmptyState('No notes')] : [for (final n in g.notes) ListTile(leading: const Icon(Icons.sticky_note_2), title: Text(n))]),
                SectionCard(icon: Icons.attach_file, title: 'Group documents (${g.docs.length})', action: AddButton('document', onPressed: () async {
                  final d = await pickDoc(c);
                  if (d != null && !g.docs.contains(d)) { g.docs.add(d); t.save(); }
                }), children: g.docs.isEmpty ? [const EmptyState('No documents')] : [for (final d in g.docs) ListTile(leading: const Icon(Icons.picture_as_pdf), title: Text(d), onTap: () => openDoc(c, d))]),
              ]));
        });
  }

  Future<void> addAsset(BuildContext c, Group g) async {
    final t = TreeStore.i;
    final v = await showAppSheet<String>(
        context: c,
        title: 'Add an asset to ${g.name}',
        builder: (x) => Column(mainAxisSize: MainAxisSize.min, children: [
              ListCard(icon: Icons.add_box, color: AppColors.accent, title: 'New asset', subtitle: 'Type a name and maker', onTap: () => Navigator.pop(x, '+')),
              ListCard(key: const Key('move_existing'), icon: Icons.drive_file_move, color: AppColors.assets, title: 'Move existing machines here', subtitle: 'Pick from every group', onTap: () => Navigator.pop(x, 'move')),
              const SizedBox(height: Space.l),
            ]));
    if (v == 'move' && c.mounted) {
      // The one standard machine picker (multi mode).
      final ids = await pickAssets(c, {}, title: 'Move machines into ${g.name}');
      for (final id in ids ?? const <String>{}) { t.putAsset(id, g.id); }
      return;
    }
    if (v == null || !c.mounted) return;
    if (v != '+') return;
    final n = await askText(c, 'New asset name', hint: 'e.g. Wash station #3');
    if (n == null || !c.mounted) return;
    final m = await askText(c, 'Maker (optional)', hint: 'e.g. Siemens');
    t.newAsset(n, m ?? '', g.id);
  }
}

// ---------- v2.9.1 Duplicate ----------
String _freeAssetId() {
  final reserved = {
    for (final a in assets) a.id,
    for (final a in TreeStore.i.userAssets) a.id,
    for (final t in Trash.i.items) if (t.kind == 'asset') '${t.data['id'] ?? (t.data['asset'] as Map?)?['id'] ?? ''}',
  };
  var n = assets.length + 1;
  while (reserved.contains('USR-${n.toString().padLeft(3, '0')}')) { n++; }
  return 'USR-${n.toString().padLeft(3, '0')}';
}

/// Copies an asset with all its fields, custom fields, photo, hub (Information, SOPs, manuals, notes, parts, links,
/// photos) and its links (SOPs, parts, docs). The copy goes in [group] (default: the same group as the original).
Asset duplicateAsset(Asset a, String name, {String? group, bool save = true}) {
  final t = TreeStore.i;
  final b = Asset(_freeAssetId(), name, a.make, a.control, a.area, a.rs, model: a.model, serial: a.serial, tag: a.tag, custom: Map.of(a.custom), photo: a.photo);
  assets.add(b);
  t.userAssets.add(b);
  final g = group ?? t.assetGroup[a.id];
  if (g != null) t.assetGroup[b.id] = g;
  final h = hubFor(a.id);
  hubs[b.id] = Hub(
      info: infoFromJson(jsonDecode(jsonEncode(infoToJson(h.info)))),
      sops: [...h.sops], manuals: [...h.manuals], notes: [...h.notes], logins: [...h.logins],
      parts: [for (final p in h.parts) Part(p.name, p.source, p.qty)], links: [for (final l in h.links) [...l]], photos: [...h.photos]);
  for (final s in sopLinks.values) { if (s.contains(a.id)) s.add(b.id); }
  for (final p in PartsStore.i.parts) { if (p.assetIds.contains(a.id)) p.assetIds.add(b.id); }
  for (final d in DocStore.i.docs) { if (d.assets.contains(a.id)) d.assets.add(b.id); }
  if (save) _saveAll();
  return b;
}

/// Copies a group with its notes/docs, sub-groups and assets (recursively) next to the original.
Group duplicateGroup(Group g, String name, {String? parent, bool top = true}) {
  final t = TreeStore.i;
  final n = Group('g${DateTime.now().microsecondsSinceEpoch}${t.groups.length}', name, top ? g.parent : parent, notes: [...g.notes], docs: [...g.docs]);
  t.groups.add(n);
  for (final a in t.assetsIn(g.id)) { duplicateAsset(a, a.name, group: n.id, save: false); }
  for (final ch in t.children(g.id)) { duplicateGroup(ch, ch.name, parent: n.id, top: false); }
  if (top) _saveAll();
  return n;
}

void _saveAll() {
  TreeStore.i.save();
  PartsStore.i.changed();
  DocStore.i.save();
  AppDb.i.save();
}
