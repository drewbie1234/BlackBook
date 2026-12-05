// v2.35.1 Delete everywhere: one place that deletes user entries (SOPs, machines, groups, steps), cleans up links,
// keeps them 7 days in Recently deleted and restores them.
import 'package:flutter/material.dart';
import 'data.dart';
import 'parts.dart';
import 'store.dart';
import 'tree.dart';
import 'add_content.dart' show infoToJson, infoFromJson;
import 'hub.dart' show confirm;

void _undo(BuildContext c, String msg, TrashItem t) {
  if (!c.mounted) return;
  ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 6), action: SnackBarAction(label: 'Undo', onPressed: () => restoreTrash(t))));
}

// ── SOPs ──
TrashItem trashSop(String title) {
  final s = sopFor(title);
  final hubsWith = [for (final e in hubs.entries) if (e.value.sops.contains(title)) e.key];
  final t = TrashItem(DateTime.now(), kind: 'sop', label: title, data: {'id': title, 'sop': s.toJson(), 'info': infoToJson(s.info), 'links': [...?sopLinks[title]], 'hubs': hubsWith});
  sops.remove(title);
  sopLinks.remove(title);
  for (final a in assets) { hubFor(a.id).sops.remove(title); }
  for (final h in hubs.values) { h.sops.remove(title); }
  deletedSops.add(title);
  Trash.i.add(t);
  AppDb.i.save();
  return t;
}

Future<bool> deleteSopFlow(BuildContext c, String title) async {
  final n = (sopLinks[title] ?? {}).length;
  if (!await confirm(c, 'Delete SOP?', '"$title" will be removed${n > 0 ? ' and unlinked from $n machine${n == 1 ? '' : 's'}' : ''}. Jobs made from it are kept. You can undo straight after, or restore it from Settings › Recently deleted for 7 days.', 'Delete')) return false;
  final t = trashSop(title);
  if (c.mounted) _undo(c, 'Deleted SOP "$title"', t);
  return true;
}

// ── machines ──
TrashItem trashAsset(Asset a) {
  final t = TrashItem(DateTime.now(), kind: 'asset', label: a.name, data: {
    'id': a.id, 'asset': a.toJson(), 'user': TreeStore.i.userAssets.contains(a), 'group': TreeStore.i.assetGroup[a.id],
    'jobs': [for (final j in jobs) if (j.on(a.id)) [j.id, j.machines.indexOf(a.id)]],
    'parts': [for (final p in PartsStore.i.parts) if (p.assetIds.contains(a.id)) p.id],
    'sops': [for (final e in sopLinks.entries) if (e.value.contains(a.id)) e.key],
  });
  for (final j in jobs) { j.machines.remove(a.id); }
  for (final p in PartsStore.i.parts) { p.assetIds.remove(a.id); }
  for (final s in sopLinks.values) { s.remove(a.id); }
  PartsStore.i.changed();
  TreeStore.i.deleteAsset(a);
  Trash.i.add(t);
  AppDb.i.save();
  return t;
}

Future<bool> deleteAssetFlow(BuildContext c, Asset a) async {
  final js = jobs.where((j) => j.on(a.id)).length;
  if (!await confirm(c, 'Delete ${a.name}?', '${js > 0 ? 'Its $js job${js == 1 ? ' is' : 's are'} kept, just without this machine. ' : ''}Its notes and photos go too. Linked parts and SOPs are kept but unlinked. You can undo straight after, or restore it from Settings › Recently deleted for 7 days.', 'Delete')) return false;
  final t = trashAsset(a);
  if (c.mounted) _undo(c, 'Deleted ${a.name}', t);
  return true;
}

// ── groups ──
TrashItem trashGroup(Group g) {
  final tr = TreeStore.i;
  final t = TrashItem(DateTime.now(), kind: 'group', label: g.name, data: {'id': g.id, 'group': g.toJson(), 'children': [for (final x in tr.children(g.id)) x.id], 'assets': [for (final a in tr.assetsIn(g.id)) a.id]});
  tr.delete(g);
  Trash.i.add(t);
  AppDb.i.save();
  return t;
}

// ── steps ──
TrashItem trashJobStep(Job j, int i) {
  final s = j.steps.removeAt(i);
  final t = TrashItem(DateTime.now(), kind: 'step', step: s, label: 'Step ${i + 1} of ${j.id}${s.text.isEmpty ? '' : ': ${s.text.split('\n').first}'}', data: {'id': '${j.id}#${DateTime.now().microsecondsSinceEpoch}', 'owner': 'job', 'of': j.id, 'index': i});
  Trash.i.add(t);
  AppDb.i.save();
  return t;
}

TrashItem trashSopStep(Sop sop, int i) {
  final s = sop.steps.removeAt(i);
  final t = TrashItem(DateTime.now(), kind: 'step', label: 'Step ${i + 1} of ${sop.title}: ${s['t'] ?? ''}', data: {'id': '${sop.title}#${DateTime.now().microsecondsSinceEpoch}', 'owner': 'sop', 'of': sop.title, 'index': i, 'sopStep': s});
  Trash.i.add(t);
  AppDb.i.save();
  return t;
}

Future<bool> deleteJobStepFlow(BuildContext c, Job j, int i) async {
  if (!await confirm(c, 'Delete step ${i + 1}?', 'Its photos, notes, parts and safety go with it. You can undo straight after, or restore it from Settings › Recently deleted for 7 days.', 'Delete')) return false;
  final t = trashJobStep(j, i);
  if (c.mounted) _undo(c, 'Step ${i + 1} deleted', t);
  return true;
}

Future<bool> deleteSopStepFlow(BuildContext c, Sop sop, int i) async {
  final t = trashSopStep(sop, i);
  if (c.mounted) _undo(c, 'Step ${i + 1} deleted', t);
  return true;
}

/// Puts any Recently deleted item back, re-linking what it was linked to (where those things still exist).
void restoreTrash(TrashItem t) {
  Trash.i.remove(t);
  if (t.job != null) { if (!jobs.any((j) => j.id == t.job!.id)) jobs.insert(0, t.job!); }
  if (t.part != null) { if (!PartsStore.i.parts.any((p) => p.id == t.part!.id)) PartsStore.i.parts.insert(0, t.part!); PartsStore.i.changed(); }
  final d = t.data;
  switch (t.kind) {
    case 'sop':
      final title = d['id'] as String;
      final s = Sop.fromJson(d['sop'] as Map)..info.addAll(infoFromJson(d['info']));
      sops[title] = s;
      deletedSops.remove(title);
      final links = {for (final x in (d['links'] ?? []) as List) '$x'}..removeWhere((id) => !assets.any((a) => a.id == id));
      if (links.isNotEmpty) sopLinks[title] = links;
      for (final h in (d['hubs'] ?? []) as List) { final hub = hubFor('$h'); if (!hub.sops.contains(title)) hub.sops.add(title); }
    case 'asset':
      final m = d['asset'] as Map;
      final tr = TreeStore.i;
      if (!assets.any((a) => a.id == m['id'])) {
        final a = Asset(m['id'], m['name'] ?? '', m['make'] ?? '', m['control'] ?? '', m['area'] ?? '', m['rs'] ?? '')..apply(m);
        assets.add(a);
        if (d['user'] == true) tr.userAssets.add(a);
        tr.deleted.remove(a.id);
        tr.edits[a.id] = a.toJson();
        final g = d['group'] as String?;
        if (g != null && tr.byId(g) != null) tr.assetGroup[a.id] = g;
        for (final x in (d['jobs'] ?? []) as List) {
          final j = jobs.where((j) => j.id == x[0]).firstOrNull;
          if (j != null && !j.on(a.id)) j.machines.insert((x[1] as int).clamp(0, j.machines.length), a.id);
        }
        for (final p in PartsStore.i.parts) { if (((d['parts'] ?? []) as List).contains(p.id)) p.assetIds.add(a.id); }
        for (final s in (d['sops'] ?? []) as List) { sopLinks.putIfAbsent('$s', () => {}).add(a.id); }
        PartsStore.i.changed();
        tr.save();
      }
    case 'group':
      final tr = TreeStore.i;
      final g = Group.fromJson(d['group'] as Map);
      if (tr.byId(g.id) == null) {
        if (g.parent != null && tr.byId(g.parent) == null) g.parent = null;
        tr.groups.add(g);
        for (final x in (d['children'] ?? []) as List) { final ch = tr.byId('$x'); if (ch != null && ch.parent == g.parent) ch.parent = g.id; }
        for (final x in (d['assets'] ?? []) as List) { if (tr.assetGroup['$x'] == g.parent && assets.any((a) => a.id == '$x')) tr.assetGroup['$x'] = g.id; }
        tr.save();
      }
    case 'step':
      final i = (d['index'] as int?) ?? 0;
      if (d['owner'] == 'job') {
        final j = jobs.where((j) => j.id == d['of']).firstOrNull;
        if (j != null && t.step != null) j.steps.insert(i.clamp(0, j.steps.length), t.step!);
      } else if (sops.containsKey(d['of'])) {
        final s = sops[d['of']]!;
        s.steps.insert(i.clamp(0, s.steps.length), Map<String, String>.from(d['sopStep'] as Map));
      }
  }
  AppDb.i.save();
}

/// Can this item still go back? (Its job or SOP may have gone too.)
bool canRestore(TrashItem t) => t.kind != 'step' || (t.data['owner'] == 'job' ? jobs.any((j) => j.id == t.data['of']) : sops.containsKey(t.data['of']));
