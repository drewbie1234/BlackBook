// v2.10 Quick photo: Single or Multiple capture, optional comments (per photo and/or one for the group), saved to
// the inbox as ONE entry, and filed later as ONE Information item (a ContentKind.group). Design: review-v2.8.1 §0.
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'add_content.dart';
import 'app_camera.dart';
import 'asset_edit.dart' show pickMachine;
import 'data.dart';
import 'ds.dart';
import 'hub.dart' show askText;
import 'parts.dart';
import 'photos.dart';
import 'projects.dart';
import 'store.dart';
import 'store_io.dart' if (dart.library.js_interop) 'store_io_web.dart' as sio;

/// Test / web seam: takes one photo with the camera (null = cancelled).
Future<Photo?> Function(BuildContext c) quickShoot = _shoot;

Future<Photo?> _shoot(BuildContext c) => takeOnePhoto(c); // v2.36.1: Black Book's own camera

/// v2.36.1: Multiple uses the in-app camera's strip (names and notes per photo, a name for the set).
Future<ContentItem?> _multiApp(BuildContext c) async {
  final r = await openAppCamera(c, multi: true);
  if (r == null || r.shots.isEmpty) return null; // cancelled, or moved to a new job
  for (final s in r.shots.where((s) => s.isVideo)) {
    quickGroups.add(ContentItem(ContentKind.video, clip: s.labelledClip, text: [if (s.name.isNotEmpty) s.name, if (s.note.isNotEmpty) s.note].join('\n')));
  }
  final photoShots = [for (final s in r.shots) if (!s.isVideo) s];
  if (photoShots.isEmpty) return quickGroups.isNotEmpty ? quickGroups.last : null;
  final ps = [for (final s in photoShots) await _persist(s.labelledPhoto)];
  return ContentItem.group(ps, notes: [for (final s in photoShots) s.note], text: r.collection);
}

/// Photos go to files straight away (native), so filing them anywhere never inlines big bytes into JSON.
Future<Photo> persistPhoto(Photo p) => _persist(p);
Future<Photo> _persist(Photo p) async {
  if (!sio.storeHasFiles || p.bytes == null) return p;
  try {
    return Photo(path: await sio.saveMedia(p.bytes!, 'jpg'), label: p.label);
  } catch (_) {
    return p;
  }
}

const _kMode = 'fixit_quick_mode';

/// The quick camera button. Asks Single / Multiple (the last choice is first and highlighted); Single opens the
/// camera straight away. Returns the saved inbox entry, or null.
Future<ContentItem?> quickPhoto(BuildContext c) async {
  final prefs = await SharedPreferences.getInstance();
  final last = prefs.getString(_kMode) ?? 'single';
  if (!c.mounted) return null;
  final mode = await showAppSheet<String>(
      context: c,
      title: 'Quick photo',
      builder: (x) => Padding(
          padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l),
          child: Row(children: [
            for (final m in [('single', 'Single', Icons.photo_camera), ('multi', 'Multiple', Icons.burst_mode)]) ...[
              if (m.$1 == 'multi') const SizedBox(width: Space.m),
              Expanded(
                  child: SizedBox(
                      height: 112,
                      child: (m.$1 == last ? FilledButton.new : FilledButton.tonal)(
                          key: Key('quick_${m.$1}'),
                          onPressed: () => Navigator.pop(x, m.$1),
                          child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(m.$3, size: 40), const SizedBox(height: 6), Text(m.$2, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))])))),
            ],
          ])));
  if (mode == null || !c.mounted) return null;
  await prefs.setString(_kMode, mode);
  if (!c.mounted) return null;
  final e = await (mode == 'single' ? _single(c) : (quickShoot == _shoot ? _multiApp(c) : Navigator.push<ContentItem>(c, MaterialPageRoute(builder: (_) => const MultiCaptureScreen()))));
  if (e == null) return null;
  quickGroups.add(e);
  AppDb.i.markDirty();
  if (c.mounted) {
    ScaffoldMessenger.maybeOf(c)?.showSnackBar(SnackBar(
        content: Text('Saved to the inbox: ${e.photos.length} photo${e.photos.length == 1 ? '' : 's'}${e.text.isNotEmpty || e.notes.any((n) => n.isNotEmpty) ? ' with comments' : ''}'),
        action: SnackBarAction(label: 'Inbox', onPressed: () { if (c.mounted) Navigator.push(c, MaterialPageRoute(builder: (_) => const QuickInboxScreen())); })));
  }
  return e;
}

/// Single: camera at once, then a MINI panel with an optional comment. Done or Skip saves; swiping it away also
/// saves (a photo is never lost because the comment step was dismissed).
Future<ContentItem?> _single(BuildContext c) async {
  final p = await quickShoot(c);
  if (p == null || !c.mounted) return null;
  final t = TextEditingController();
  final r = await showPanel<String>(
      context: c,
      title: 'Add a comment? (optional)',
      builder: (x) => Padding(
          padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.m),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            PhotoThumb([p], 0, size: 96),
            const SizedBox(width: Space.m),
            Expanded(child: TextField(key: const Key('quick_comment'), controller: t, minLines: 2, maxLines: 4, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(hintText: 'Comment (optional)'))),
          ])),
      footer: (x) => Row(children: [
            Expanded(child: SecondaryButton('Skip', key: const Key('quick_skip'), onPressed: () => Navigator.pop(x, ''))),
            const SizedBox(width: Space.m),
            Expanded(flex: 2, child: PrimaryButton('Done', key: const Key('quick_done'), icon: Icons.check, onPressed: () => Navigator.pop(x, t.text.trim()))),
          ]));
  return ContentItem.group([await _persist(p)], text: r ?? '');
}

/// Multiple: opens the camera at once; each shot lands in the strip. Big shutter for the next one, tap a thumbnail
/// for its own comment, long-press to drop it. Done → one optional group comment (Skip with one tap) → saved.
class MultiCaptureScreen extends StatefulWidget {
  const MultiCaptureScreen({super.key});
  @override
  State<MultiCaptureScreen> createState() => MultiCaptureState();
}

class MultiCaptureState extends State<MultiCaptureScreen> {
  final shots = <Photo>[];
  final notes = <String>[];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => shoot());
  }

  Future<void> shoot() async {
    if (_busy) return;
    _busy = true;
    final p = await quickShoot(context);
    _busy = false;
    if (p != null && mounted) setState(() { shots.add(p); notes.add(''); });
  }

  Future<void> _comment(int i) async {
    final t = await askText(context, 'Comment for photo ${i + 1} (optional)', initial: notes[i], ok: 'Save');
    if (t != null && mounted) setState(() => notes[i] = t.trim());
  }

  Future<void> done() async {
    final c = context;
    final t = TextEditingController();
    final r = await showPanel<String>(
        context: c,
        title: 'Comment for the group? (optional)',
        builder: (x) => Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.m),
            child: TextField(key: const Key('quick_group_comment'), controller: t, minLines: 2, maxLines: 4, textCapitalization: TextCapitalization.sentences, decoration: InputDecoration(hintText: 'About all ${shots.length} photos (optional)'))),
        footer: (x) => Row(children: [
              Expanded(child: SecondaryButton('Skip', key: const Key('quick_skip'), onPressed: () => Navigator.pop(x, ''))),
              const SizedBox(width: Space.m),
              Expanded(flex: 2, child: PrimaryButton('Save', key: const Key('quick_save'), icon: Icons.check, onPressed: () => Navigator.pop(x, t.text.trim()))),
            ]));
    final ps = [for (final p in shots) await _persist(p)];
    if (c.mounted) Navigator.pop(c, ContentItem.group(ps, notes: notes, text: r ?? ''));
  }

  @override
  Widget build(BuildContext c) => Scaffold(
      appBar: AppBar(title: Text(shots.isEmpty ? 'Multiple photos' : '${shots.length} photo${shots.length == 1 ? '' : 's'}')),
      body: Column(children: [
        Expanded(
            child: shots.isEmpty
                ? const EmptyState('Tap the shutter to take the first photo.', icon: Icons.photo_camera)
                : GridView.count(
                    key: const Key('quick_strip'),
                    padding: const EdgeInsets.all(Space.m),
                    crossAxisCount: 3,
                    mainAxisSpacing: Space.s,
                    crossAxisSpacing: Space.s,
                    children: [
                      for (var i = 0; i < shots.length; i++)
                        GestureDetector(
                            key: Key('quick_shot_$i'),
                            onTap: () => _comment(i),
                            onLongPress: () => setState(() { shots.removeAt(i); notes.removeAt(i); }),
                            child: Stack(fit: StackFit.expand, children: [
                              ClipRRect(borderRadius: BorderRadius.circular(Radii.m), child: Image(image: shots[i].thumb, fit: BoxFit.cover)),
                              Positioned(
                                  left: 4,
                                  right: 4,
                                  bottom: 4,
                                  child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                                      child: Row(children: [
                                        Icon(notes[i].isEmpty ? Icons.add_comment_outlined : Icons.comment, size: 14, color: Colors.white),
                                        const SizedBox(width: 4),
                                        Expanded(child: Text(notes[i].isEmpty ? '${i + 1}' : notes[i], maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 11))),
                                      ]))),
                            ])),
                    ])),
        if (shots.isNotEmpty) const Padding(padding: EdgeInsets.only(bottom: Space.xs), child: Text('Tap a photo to add its comment · long-press to remove', style: TextStyle(fontSize: 12))),
        SafeArea(
            top: false,
            child: Padding(
                padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.l),
                child: Row(children: [
                  Expanded(child: SecondaryButton('Cancel', onPressed: () => Navigator.pop(c))),
                  const SizedBox(width: Space.m),
                  SizedBox(
                      width: 88,
                      height: 88,
                      child: FilledButton(key: const Key('quick_shutter'), style: FilledButton.styleFrom(shape: const CircleBorder(), padding: EdgeInsets.zero), onPressed: shoot, child: const Icon(Icons.camera, size: 44))),
                  const SizedBox(width: Space.m),
                  Expanded(child: PrimaryButton('Done', key: const Key('quick_done'), icon: Icons.check, onPressed: shots.isEmpty ? null : done)),
                ]))),
      ]));
}

// ───────────────────────── inbox + filing ─────────────────────────

/// The Quick photo inbox: one card per capture, each filed (or deleted) as a whole.
class QuickInboxScreen extends StatefulWidget {
  const QuickInboxScreen({super.key});
  @override
  State<QuickInboxScreen> createState() => _QuickInboxState();
}

class _QuickInboxState extends State<QuickInboxScreen> {
  @override
  Widget build(BuildContext c) => Scaffold(
      appBar: AppBar(title: const Text('Quick photo inbox')),
      floatingActionButton: FloatingActionButton.extended(key: const Key('inbox_camera'), onPressed: () async { await quickPhoto(c); setState(() {}); }, icon: const Icon(Icons.photo_camera), label: const Text('Quick photo')),
      body: quickGroups.isEmpty
          ? const EmptyState('Nothing waiting. Quick photos land here until you file them.', icon: Icons.inbox)
          : ListView(padding: const EdgeInsets.fromLTRB(Space.m, Space.m, Space.m, 96), children: [
              for (final g in quickGroups.reversed)
                Padding(
                    key: ObjectKey(g),
                    padding: const EdgeInsets.only(bottom: Space.m),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      PhotoGroupCard(g,
                          trailing: IconButton(tooltip: 'Edit group comment', icon: const Icon(Icons.edit), onPressed: () async {
                            final t = await askText(c, 'Comment for the group', initial: g.text, ok: 'Save');
                            if (t != null) setState(() => g.text = t.trim());
                            AppDb.i.markDirty();
                          })),
                      const SizedBox(height: Space.xs),
                      Row(children: [
                        Text(_ago(g.at), style: TextStyle(fontSize: 12, color: Theme.of(c).colorScheme.outline)),
                        const Spacer(),
                        TextButton.icon(onPressed: () async { quickGroups.remove(g); AppDb.i.markDirty(); setState(() {}); }, icon: const Icon(Icons.delete_outline), label: const Text('Delete')),
                        FilledButton.icon(key: const Key('inbox_file'), onPressed: () async { if (await fileGroup(c, g)) setState(() {}); }, icon: const Icon(Icons.drive_file_move), label: const Text('File to…')),
                      ]),
                    ])),
            ]));
}

String _ago(DateTime t) {
  final d = DateTime.now().difference(t);
  return d.inMinutes < 1 ? 'just now' : d.inHours < 1 ? '${d.inMinutes} min ago' : d.inDays < 1 ? '${d.inHours} h ago' : '${t.day}/${t.month}/${t.year}';
}

/// Files [g] as ONE Information item into a job (or one of its steps), machine, part or project,
/// then removes it from the inbox. Returns true when filed.
Future<bool> fileGroup(BuildContext c, ContentItem g) async {
  final to = await showAppSheet<String>(
      context: c,
      title: 'File ${g.photos.length} photo${g.photos.length == 1 ? '' : 's'} to…',
      builder: (x) => ListView(shrinkWrap: true, children: [
            for (final t in [
              ('job', Icons.build, AppColors.jobs, 'A job or job step'),
              ('asset', Icons.precision_manufacturing, AppColors.assets, 'A machine'),
              ('part', Icons.inventory_2, AppColors.parts, 'A part'),
              ('project', Icons.folder_special, AppColors.accent, 'A project'),
            ])
              ListCard(key: Key('file_to_${t.$1}'), icon: t.$2, color: t.$3, title: t.$4, onTap: () => Navigator.pop(x, t.$1)),
            const SizedBox(height: Space.l),
          ]));
  if (to == null || !c.mounted) return false;
  String? done;
  Future<int?> step(String title, List<String> steps) => showAppSheet<int>(
      context: c,
      title: title,
      builder: (x) => ListView(shrinkWrap: true, children: [
            ListCard(key: const Key('file_whole'), icon: Icons.attach_file, color: AppColors.accent, title: 'Its Information section', onTap: () => Navigator.pop(x, -1)),
            for (var i = 0; i < steps.length; i++) ListCard(key: Key('file_step_$i'), icon: Icons.format_list_numbered, color: AppColors.ref, title: 'Step ${i + 1}', subtitle: steps[i], onTap: () => Navigator.pop(x, i)),
            const SizedBox(height: Space.l),
          ]));
  switch (to) {
    case 'job':
      final j = await showAppSheet<Job>(context: c, title: 'Which job?', builder: (x) => ListView(shrinkWrap: true, children: [for (final j in jobs) ListCard(key: Key('file_job_${j.id}'), icon: Icons.build, color: AppColors.jobs, title: '${j.id} ${j.title}', subtitle: j.date, onTap: () => Navigator.pop(x, j)), const SizedBox(height: Space.l)]));
      if (j == null || !c.mounted) return false;
      final i = await step('Where in ${j.id}?', [for (final s in j.steps) s.text]);
      if (i == null) return false;
      (i < 0 ? j.info : j.steps[i].info).add(g);
      done = i < 0 ? j.id : '${j.id} step ${i + 1}';
    case 'asset':
      final id = await pickMachine(c, title: 'File to which machine?');
      if (id == null || id.isEmpty) return false;
      hubFor(id).info.add(g);
      done = assets.where((a) => a.id == id).map((a) => a.name).firstOrNull ?? id;
    case 'part':
      final id = await choosePart(c);
      if (id == null) return false;
      final p = PartsStore.i.parts.firstWhere((p) => p.id == id);
      p.info.add(g);
      PartsStore.i.changed();
      done = p.partNo;
    case 'project':
      await ProjectStore.i.ensureLoaded();
      if (!c.mounted) return false;
      final p = await showAppSheet<Project>(context: c, title: 'Which project?', builder: (x) => ListView(shrinkWrap: true, children: [for (final p in ProjectStore.i.projects) ListCard(key: Key('file_project_${p.id}'), icon: Icons.folder_special, color: AppColors.accent, title: p.name, onTap: () => Navigator.pop(x, p)), const SizedBox(height: Space.l)]));
      if (p == null) return false;
      p.info.add(g);
      await ProjectStore.i.save();
      done = p.name;
  }
  quickGroups.remove(g);
  AppDb.i.markDirty();
  if (c.mounted) snack(c, 'Filed to $done as one item');
  return true;
}
