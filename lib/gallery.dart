// v1.9 – Gallery: every photo in the app, with filters, linked item, and multi-select actions.
import 'package:flutter/material.dart';
import 'add_content.dart';
import 'asset_edit.dart';
import 'data.dart';
import 'ds.dart';
import 'hub.dart';
import 'main.dart' show bar, quickInbox;
import 'media_export.dart';
import 'parts.dart';
import 'quick_photo.dart' show fileGroup;
import 'photos.dart';
import 'vault.dart';
import 'video.dart';

class MediaRef {
  final Photo? photo;
  final VideoClip? clip;
  Object get key => photo ?? clip!;
  final String group; // Inbox, Jobs, Assets, Parts, SOPs, Vault
  final String label;
  final Widget Function()? page;
  final Future<void> Function() remove;
  MediaRef(this.photo, this.group, this.label, this.page, this.remove, {this.clip});
  bool get linked => group != 'Inbox';
  bool get sensitive => group == 'Vault';
}

/// Collects every photo. Vault media only while the vault is unlocked.
List<MediaRef> allMedia() {
  final out = <MediaRef>[
    for (final p in quickInbox) MediaRef(p, 'Inbox', 'Unfiled', null, () async => quickInbox.remove(p)),
    for (final g in quickGroups)
      for (final p in g.photos) MediaRef(p, 'Inbox', g.text.isEmpty ? 'Quick photo' : g.text, null, () async { g.photos.remove(p); if (g.photos.isEmpty) quickGroups.remove(g); }),
  ];
  for (final j in jobs) {
    for (var i = 0; i < j.steps.length; i++) {
      final s = j.steps[i];
      for (final p in s.photos) {
        out.add(MediaRef(p, 'Jobs', '${j.id} · step ${i + 1}', () => JobScreen(job: j), () async => s.photos.remove(p)));
      }
      for (final k in s.clips) {
        out.add(MediaRef(null, 'Jobs', '${j.id} · step ${i + 1}', () => JobScreen(job: j), () async => s.clips.remove(k), clip: k));
      }
    }
  }
  for (final a in assets) {
    if (a.photo != null) out.add(MediaRef(a.photo!, 'Assets', a.name, () => AssetScreen(asset: a), () async => a.photo = null));
    if (hubs.containsKey(a.id)) {
      for (final p in hubFor(a.id).photos) {
        out.add(MediaRef(p, 'Assets', a.name, () => AssetScreen(asset: a), () async => hubFor(a.id).photos.remove(p)));
      }
    }
  }
  for (final pr in PartsStore.i.parts) {
    for (final p in pr.photos) {
      out.add(MediaRef(p, 'Parts', '${pr.partNo} · ${pr.desc}', () => PartScreen(part: pr), () async { pr.photos.remove(p); PartsStore.i.changed(); }));
    }
  }
  final v = VaultStore.i;
  if (v.unlocked) {
    for (final e in v.entries) {
      for (final it in e.content.where((x) => x.photo != null || x.clip != null)) {
        out.add(MediaRef(it.photo, 'Vault', e.title, () => VaultEntryScreen(id: e.id), () async { e.content.remove(it); await v.save(e); }, clip: it.clip));
      }
    }
  }
  return out;
}

class GalleryScreen extends StatefulWidget {
  final String initialFilter;
  final bool selectDemo;
  const GalleryScreen({super.key, this.initialFilter = 'All', this.selectDemo = false});
  @override
  State<GalleryScreen> createState() => _GalleryState();
}

class _GalleryState extends State<GalleryScreen> {
  late String filter = widget.initialFilter;
  final sel = <Object>{};
  bool selecting = false;
  bool _demoDone = false;

  @override
  Widget build(BuildContext c) {
    final all = allMedia();
    final groups = ['All', 'Videos', 'Inbox', 'Jobs', 'Assets', 'Parts', if (VaultStore.i.unlocked) 'Vault'];
    if (!groups.contains(filter)) filter = 'All';
    final list = all.where((m) => filter == 'All' || m.group == filter || (filter == 'Videos' && m.clip != null)).toList();
    if (widget.selectDemo && !_demoDone && list.length > 2) {
      _demoDone = true;
      selecting = true;
      sel.addAll(list.take(3).map((m) => m.key));
    }
    final chosen = list.where((m) => sel.contains(m.key)).toList();
    return Scaffold(
        appBar: bar(selecting ? '${sel.length} selected' : 'Gallery', actions: [
          if (selecting) TextButton(onPressed: () => setState(() { selecting = false; sel.clear(); }), child: const Text('Done'))
          else IconButton(key: const Key('gallery_select'), tooltip: 'Select', icon: const Icon(Icons.checklist), onPressed: () => setState(() => selecting = true)),
        ]),
        bottomNavigationBar: !selecting || chosen.isEmpty
            ? null
            : SafeArea(
                child: Padding(
                    padding: const EdgeInsets.fromLTRB(Space.s, Space.xs, Space.s, Space.s),
                    child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                      _act(Icons.drive_file_move, 'File', chosen.every((m) => m.group == 'Inbox') ? () => _file(c, chosen) : null),
                      _act(Icons.share, 'Share', () async { await sharePhotos(c, [for (final m in chosen) if (m.photo != null) m.photo!]); if (c.mounted) await shareClips(c, [for (final m in chosen) if (m.clip != null) m.clip!]); }),
                      _act(Icons.save_alt, 'Export', () async { final ph = [for (final m in chosen) if (m.photo != null) m.photo!], vs = [for (final m in chosen) if (m.clip != null) m.clip!]; if (ph.isNotEmpty) await exportToGallery(c, ph, sensitive: chosen.any((m) => m.sensitive && m.photo != null)); if (vs.isNotEmpty && c.mounted) await exportClips(c, vs, sensitive: chosen.any((m) => m.sensitive && m.clip != null)); }),
                      _act(Icons.delete_outline, 'Delete', () => _delete(c, chosen), color: AppColors.danger),
                    ]))),
        body: CustomScrollView(slivers: [
          SliverToBoxAdapter(
              child: HeroHeader(eyebrow: 'Stored in the app · hybrid', title: 'Gallery', subtitle: 'Every photo in Black Book. App copy is the master; export or share any time.', icon: Icons.photo_library, color: AppColors.section['Photos']!, stats: [
            HeroStat('photos', value: all.where((m) => m.photo != null).length),
            HeroStat('videos', value: all.where((m) => m.clip != null).length),
            HeroStat('inbox', value: all.where((m) => m.group == 'Inbox').length),
            HeroStat('linked', value: all.where((m) => m.linked).length),
          ])),
          SliverToBoxAdapter(
              child: SizedBox(
                  height: 52,
                  child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: Space.l), children: [
                    for (final g in groups)
                      Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(key: Key('gf_$g'), label: Text('$g ${g == 'All' ? all.length : g == 'Videos' ? all.where((m) => m.clip != null).length : all.where((m) => m.group == g).length}'), selected: filter == g, onSelected: (_) => setState(() => filter = g))),
                  ]))),
          if (!VaultStore.i.unlocked) const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s), child: Text('Vault photos are hidden while the vault is locked.', style: TextStyle(fontSize: 12)))),
          if (list.isEmpty) const SliverToBoxAdapter(child: EmptyState('No photos here yet', icon: Icons.photo_library)),
          SliverPadding(
              padding: const EdgeInsets.fromLTRB(Space.m, 0, Space.m, Space.xl),
              sliver: SliverGrid.count(crossAxisCount: 3, mainAxisSpacing: 6, crossAxisSpacing: 6, childAspectRatio: 0.8, children: [for (var i = 0; i < list.length; i++) _tile(c, list, i)])),
        ]));
  }

  Widget _act(IconData i, String l, VoidCallback? f, {Color? color}) => TextButton(
      key: Key('gact_$l'), onPressed: f, child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(i, color: f == null ? null : color), Text(l, style: TextStyle(color: f == null ? null : color))]));

  Widget _tile(BuildContext c, List<MediaRef> list, int i) {
    final m = list[i];
    final on = sel.contains(m.key);
    final col = {'Inbox': AppColors.accent, 'Jobs': AppColors.jobs, 'Assets': AppColors.assets, 'Parts': AppColors.parts, 'SOPs': AppColors.sops, 'Vault': AppColors.vault}[m.group] ?? AppColors.accent;
    return GestureDetector(
        onLongPress: () => setState(() { selecting = true; sel.add(m.key); }),
        onTap: () {
          if (selecting) { setState(() => on ? sel.remove(m.key) : sel.add(m.key)); return; }
          if (m.clip != null) { playClip(c, m.clip!, sensitive: m.sensitive); return; }
          final ph = [for (final x in list) if (x.photo != null) x.photo!];
          openViewer(c, ph, ph.indexOf(m.photo!), sensitive: m.sensitive);
        },
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
              child: Stack(fit: StackFit.expand, children: [
            ClipRRect(borderRadius: BorderRadius.circular(Radii.m), child: m.photo != null ? Image(image: m.photo!.thumb, fit: BoxFit.cover) : m.clip!.thumbImage != null ? Image(image: m.clip!.thumbImage!, fit: BoxFit.cover) : const ColoredBox(color: Colors.black54, child: Icon(Icons.movie))),
            if (m.clip != null) ...[
              const Center(child: Icon(Icons.play_circle_fill, color: Colors.white, size: 34, shadows: [Shadow(blurRadius: 8)])),
              if (m.clip!.ms > 0) Positioned(right: 5, bottom: 5, child: durationBadge(m.clip!.duration)),
            ],
            if (selecting) Positioned(top: 4, right: 4, child: Icon(on ? Icons.check_circle : Icons.radio_button_unchecked, color: on ? AppColors.accent : Colors.white)),
            if (on) DecoratedBox(decoration: BoxDecoration(borderRadius: BorderRadius.circular(Radii.m), border: Border.all(color: AppColors.accent, width: 3))),
          ])),
          InkWell(
              onTap: m.page == null ? null : () async { await Navigator.push(c, MaterialPageRoute(builder: (_) => m.page!())); setState(() {}); },
              child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    Container(width: 8, height: 8, decoration: BoxDecoration(color: col, shape: BoxShape.circle)),
                    const SizedBox(width: 4),
                    Expanded(child: Text(m.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: col, fontWeight: FontWeight.w600))),
                  ]))),
        ]));
  }

  Future<void> _file(BuildContext c, List<MediaRef> ms) async {
    // v2.10: a Quick photo entry is always filed whole, as one Information item
    final groups = [for (final g in quickGroups) if (ms.any((m) => g.photos.contains(m.photo))) g];
    for (final g in groups) {
      if (!c.mounted || !await fileGroup(c, g)) break;
    }
    final ps = [for (final m in ms) if (m.photo != null && !groups.any((g) => g.photos.contains(m.photo))) m.photo!];
    if (ps.isEmpty || !c.mounted) { setState(() { sel.clear(); selecting = false; }); return; }
    final to = await showAppSheet<String>(
        context: c,
        title: 'File ${ps.length} photo${ps.length == 1 ? '' : 's'} to…',
        builder: (x) => ListView(shrinkWrap: true, children: [
              ListCard(key: const Key('file_job'), icon: Icons.build, color: AppColors.jobs, title: 'A job step', onTap: () => Navigator.pop(x, 'job')),
              ListCard(icon: Icons.precision_manufacturing, color: AppColors.assets, title: 'A machine', onTap: () => Navigator.pop(x, 'asset')),
              ListCard(icon: Icons.inventory_2, color: AppColors.parts, title: 'A part', onTap: () => Navigator.pop(x, 'part')),
              const SizedBox(height: Space.l),
            ]));
    if (to == null || !c.mounted) return;
    String? done;
    if (to == 'job') {
      final j = await showAppSheet<Job>(context: c, title: 'Which job?', builder: (x) => ListView(shrinkWrap: true, children: [for (final j in jobs) ListCard(leading: jobThumb(x, j, size: 44), color: AppColors.jobs, title: '${j.id} ${j.title}', subtitle: j.date, onTap: () => Navigator.pop(x, j)), const SizedBox(height: Space.l)]));
      if (j == null || !c.mounted) return;
      final si = await showAppSheet<int>(context: c, title: 'Which step?', builder: (x) => ListView(shrinkWrap: true, children: [
            for (var i = 0; i < j.steps.length; i++) ListCard(icon: Icons.format_list_numbered, color: AppColors.jobs, title: 'Step ${i + 1}', subtitle: j.steps[i].text, onTap: () => Navigator.pop(x, i)),
            ListCard(icon: Icons.add, color: AppColors.accent, title: 'New step', onTap: () => Navigator.pop(x, -1)),
            const SizedBox(height: Space.l),
          ]));
      if (si == null) return;
      if (si < 0) j.steps.add(JobStep('Photos from inbox'));
      (si < 0 ? j.steps.last : j.steps[si]).photos.addAll(ps);
      done = j.id;
    } else if (to == 'asset') {
      final id = await pickMachine(c, title: 'File photos to which machine?');
      if (id == null || id.isEmpty) return;
      hubFor(id).photos.addAll(ps);
      done = assets.firstWhere((a) => a.id == id).name;
    } else {
      final id = await choosePart(c);
      if (id == null) return;
      final p = PartsStore.i.parts.firstWhere((p) => p.id == id);
      p.photos.addAll(ps);
      PartsStore.i.changed();
      done = p.partNo;
    }
    quickInbox.removeWhere(ps.contains);
    setState(() { sel.clear(); selecting = false; });
    if (c.mounted) snack(c, 'Filed ${ps.length} to $done');
  }

  Future<void> _delete(BuildContext c, List<MediaRef> ms) async {
    final linked = ms.where((m) => m.linked).toList();
    final ok = await showPanelDialog<bool>(
        context: c,
        builder: (d) => PanelDialog(
                title: Text('Delete ${ms.length} item${ms.length == 1 ? '' : 's'}?'),
                content: Text(linked.isEmpty ? 'They\'re removed from the app. Copies already exported to the phone gallery stay there.' : '${linked.length} ${linked.length == 1 ? 'is' : 'are'} linked to ${linked.map((m) => m.label).toSet().take(3).join(', ')}${linked.map((m) => m.label).toSet().length > 3 ? '…' : ''}. They\'ll be removed from those items too.'),
                actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')), FilledButton(style: FilledButton.styleFrom(backgroundColor: AppColors.danger), onPressed: () => Navigator.pop(d, true), child: const Text('Delete'))]));
    if (ok != true) return;
    for (final m in ms) {
      // Repeated jobs and duplicated records can reference the same media file.
      // Unlink only the selected record; deleting the file would break the others.
      await m.remove();
    }
    setState(() { sel.clear(); selecting = false; });
  }
}
