// v1.9 – THE standard add component: one 'Add content' section holding a mixed list of
// photos, voice notes, text notes, videos, doc links and parts. Drop it into any page:
//   AddContentSection(items: myList, onChanged: save)
// Items serialise with ContentItem.toJson / fromJson (photos inline, so an encrypted owner keeps them encrypted).
import 'dart:convert';
import 'package:flutter/material.dart';
import 'data.dart';
import 'docs.dart';
import 'ds.dart';
import 'hub.dart' show askText, askQty;
import 'voice.dart';
import 'parts.dart';
import 'photos.dart';
import 'video.dart';

/// v2.10: [group] = a Quick photo capture (several photos + per-photo comments + one group comment), filed as ONE item.
enum ContentKind { photo, voice, text, video, doc, part, group }

const contentLabels = {ContentKind.photo: 'Photo', ContentKind.voice: 'Voice', ContentKind.text: 'Text', ContentKind.video: 'Video', ContentKind.doc: 'Doc', ContentKind.part: 'Part', ContentKind.group: 'Photo group'};

/// v2.10: Quick photo captures waiting in the inbox (each one entry = one [ContentKind.group] item).
final quickGroups = <ContentItem>[];

class ContentItem {
  final ContentKind kind;
  String text; // note text, voice transcript, video caption
  final Photo? photo;
  final VideoClip? clip;
  final VoiceNote? audio;
  final String? ref; // doc title or part id
  int qty;
  final DateTime at;
  /// v2.10 photo group: the photos and one (optional, maybe empty) comment per photo. [text] is the group comment.
  final List<Photo> photos;
  final List<String> notes;
  ContentItem(this.kind, {this.text = '', this.photo, this.clip, this.audio, this.ref, this.qty = 1, DateTime? at, List<Photo>? photos, List<String>? notes})
      : at = at ?? DateTime.now(), photos = photos ?? [], notes = notes ?? [];
  factory ContentItem.group(List<Photo> photos, {List<String>? notes, String text = ''}) =>
      ContentItem(ContentKind.group, photos: photos, notes: [for (var i = 0; i < photos.length; i++) (notes != null && i < notes.length) ? notes[i] : ''], text: text);
  String noteFor(int i) => i < notes.length ? notes[i] : '';
  /// Independent editable metadata; immutable media bytes/files can be shared.
  ContentItem copy() => ContentItem(kind, text: text, photo: photo?.copy(), clip: clip?.copy(), audio: audio?.copy(), ref: ref, qty: qty, at: at, photos: [for (final p in photos) p.copy()], notes: [...notes]);
  Map<String, dynamic> toJson() => {'k': kind.name, 't': text, if (photo != null) 'p': photoToJson(photo!), if (clip != null) 'v': clip!.toJson(), if (audio != null) 'au': audio!.toJson(), if (ref != null) 'r': ref, 'q': qty, 'at': at.toIso8601String(),
        if (photos.isNotEmpty) 'ps': [for (final p in photos) photoToJson(p)], if (photos.isNotEmpty) 'pn': notes};
  factory ContentItem.fromJson(Map j) => ContentItem(ContentKind.values.firstWhere((k) => k.name == j['k'], orElse: () => ContentKind.text),
      text: j['t'] ?? '', photo: j['p'] == null ? null : photoFromJson(j['p']), clip: j['v'] == null ? null : VideoClip.fromJson(j['v']), audio: j['au'] == null ? null : VoiceNote.fromJson(j['au']), ref: j['r'], qty: j['q'] ?? 1, at: DateTime.tryParse(j['at'] ?? ''),
      photos: [for (final p in (j['ps'] ?? const []) as List) photoFromJson(p as Map)], notes: [for (final n in (j['pn'] ?? const []) as List) '$n']);
}

(IconData, String, Color) _opt(ContentKind k) => stepAddOptions.firstWhere((o) => o.$2 == contentLabels[k]);

/// Shared add sheet (same as the job step '+ Add'). Returns the new item, or null.
Future<ContentItem?> addContent(BuildContext c, {List<ContentKind> kinds = ContentKind.values, String title = 'Add', String? assetId, bool sensitive = false}) async {
  final pick = await showAppSheet<String>(
      context: c, title: title, builder: (x) => Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), child: AddActionGrid(options: [for (final k in kinds) _opt(k)], onPick: (l) => Navigator.pop(x, l))));
  if (pick == null || !c.mounted) return null;
  final k = contentLabels.entries.firstWhere((e) => e.value == pick).key;
  switch (k) {
    case ContentKind.group:
      return null; // made by Quick photo, not from this sheet
    case ContentKind.photo:
      final p = await pickPhoto(c, sensitive: sensitive);
      return p == null ? null : ContentItem(k, photo: p);
    case ContentKind.voice:
      final v = await recordVoice(c, sensitive: sensitive);
      return v == null ? null : ContentItem(k, audio: v, text: v.transcript);
    case ContentKind.text:
      final t = await askText(c, 'Add a note');
      return t == null ? null : ContentItem(k, text: t);
    case ContentKind.video:
      final v = await pickClip(c, sensitive: sensitive);
      return v == null ? null : ContentItem(k, clip: v, text: v.label);
    case ContentKind.doc:
      final d = await pickDoc(c, title: 'Link a document', assetId: assetId);
      return d == null ? null : ContentItem(k, ref: d);
    case ContentKind.part:
      final id = await choosePart(c, assetId: assetId);
      if (id == null || !c.mounted) return null;
      final n = await askQty(c, partLabel(id), 1);
      return n == null || n <= 0 ? null : ContentItem(k, ref: id, qty: n);
  }
}

String partLabel(String id) => PartsStore.i.parts.where((p) => p.id == id).map((p) => p.desc).firstOrNull ?? id;

/// Pick a part (search) or quick-add one with the wizard. Returns the part id.
Future<String?> choosePart(BuildContext c, {String? assetId}) async {
  final q = TextEditingController();
  final id = await showAppSheet<String>(
      context: c,
      title: 'Add a part',
      builder: (x) => StatefulBuilder(builder: (x, set) {
            final t = q.text.trim().toLowerCase();
            final list = PartsStore.i.parts.where((p) => t.isEmpty || p.hay.contains(t)).take(60).toList();
            return Column(mainAxisSize: MainAxisSize.min, children: [
              AppSearchField(controller: q, hint: 'Search parts', onChanged: (_) => set(() {})),
              ListCard(icon: Icons.add_box, color: AppColors.parts, title: 'Quick add a new part', subtitle: 'Only the part number is required', onTap: () => Navigator.pop(x, '+')),
              Flexible(child: ListView(shrinkWrap: true, children: [
                for (final p in list)
                  ListCard(leading: thumbOr(p.photos.isEmpty ? null : p.photos.first.thumb, partIcons[p.category] ?? Icons.inventory_2, partColours[p.category] ?? AppColors.parts, size: 44), color: partColours[p.category] ?? AppColors.parts, title: p.desc, subtitle: '${p.partNo} · ${p.location}', onTap: () => Navigator.pop(x, p.id)),
              ])),
            ]);
          }));
  if (id != '+' || !c.mounted) return id;
  return (await newPart(c, assetId: assetId))?.id;
}

/// The standard 'Add content' section.
class AddContentSection extends StatefulWidget {
  final List<ContentItem> items;
  final Future<void> Function()? onChanged;
  final String title;
  final IconData icon;
  final Color? accent;
  final List<ContentKind> kinds;
  final String? assetId;
  /// Vault: media is never auto-saved to the gallery and export warns first.
  final bool sensitive;
  final String? footnote;
  const AddContentSection({super.key, required this.items, this.onChanged, this.title = 'Content', this.icon = Icons.dashboard_customize, this.accent, this.kinds = ContentKind.values, this.assetId, this.sensitive = false, this.footnote});
  @override
  State<AddContentSection> createState() => _AddContentState();
}

class _AddContentState extends State<AddContentSection> {
  List<ContentItem> get items => widget.items;
  Future<void> _changed() async {
    setState(() {});
    await widget.onChanged?.call();
  }

  void _remove(BuildContext c, ContentItem it) {
    final i = items.indexOf(it);
    items.remove(it);
    _changed();
    // Media files may also belong to repeated jobs or duplicated records. Remove
    // this reference only, just as step removal does; never unlink shared files.
    ScaffoldMessenger.of(c)
        .showSnackBar(SnackBar(content: Text('${contentLabels[it.kind]} removed'), action: SnackBarAction(label: 'Undo', onPressed: () { items.insert(i.clamp(0, items.length), it); _changed(); })));
  }

  List<Photo> get _photoList => [for (final x in items) if (x.photo != null) x.photo!];

  Future<void> _open(BuildContext c, ContentItem it) async {
    switch (it.kind) {
      case ContentKind.doc:
        await openDoc(c, it.ref!);
      case ContentKind.part:
        final p = PartsStore.i.parts.where((p) => p.id == it.ref).firstOrNull;
        if (p != null) await Navigator.push(c, MaterialPageRoute(builder: (_) => PartScreen(part: p)));
      case ContentKind.video when it.clip != null:
        await playClip(c, it.clip!, sensitive: widget.sensitive);
      case ContentKind.group:
        await openViewer(c, it.photos, 0, sensitive: widget.sensitive);
      case ContentKind.photo:
        final ph = [for (final x in items) if (x.photo != null) x.photo!];
        await openViewer(c, ph, ph.indexOf(it.photo!), sensitive: widget.sensitive, onSaved: (_, copy) { items.insert(items.indexOf(it) + 1, ContentItem(ContentKind.photo, photo: copy)); _changed(); });
      default:
        await _edit(c, it);
    }
  }

  Future<void> _edit(BuildContext c, ContentItem it) async {
    if (it.kind == ContentKind.part) {
      final n = await askQty(c, partLabel(it.ref!), it.qty);
      if (n == null) return;
      if (n <= 0) { if (c.mounted) _remove(c, it); return; }
      it.qty = n;
    } else {
      final t = await askText(c, it.audio != null ? 'Edit transcript' : it.kind == ContentKind.group ? 'Comment for the group' : 'Edit ${contentLabels[it.kind]!.toLowerCase()}', initial: it.audio?.transcript ?? it.text, ok: 'Save');
      if (t == null) return;
      it.text = t;
      it.audio?.transcript = t;
    }
    _changed();
  }

  Widget _menu(BuildContext c, ContentItem it, {Color? color}) => PopupMenuButton<String>(
      tooltip: 'More',
      icon: Icon(Icons.more_horiz, color: color),
      onSelected: (v) => v == 'rm' ? _remove(c, it) : v == 'open' ? _open(c, it) : _edit(c, it),
      itemBuilder: (_) => [
            const PopupMenuItem(value: 'open', child: ListTile(leading: Icon(Icons.open_in_new), title: Text('Open'))),
            if (it.kind == ContentKind.text || it.kind == ContentKind.voice || it.kind == ContentKind.group || (it.kind == ContentKind.video && it.clip == null)) const PopupMenuItem(value: 'edit', child: ListTile(leading: Icon(Icons.edit), title: Text('Edit'))),
            if (it.kind == ContentKind.part) const PopupMenuItem(value: 'edit', child: ListTile(leading: Icon(Icons.pin), title: Text('Change quantity'))),
            const PopupMenuItem(value: 'rm', child: ListTile(leading: Icon(Icons.delete_outline, color: AppColors.danger), title: Text('Remove'))),
          ]);

  @override
  Widget build(BuildContext c) {
    final accent = widget.accent ?? AppColors.accent;
    final photos = items.where((i) => (i.kind == ContentKind.photo && i.photo != null) || i.clip != null).toList();
    final rest = items.where((i) => !photos.contains(i)).toList();
    return SectionCard(
        key: const Key('add_content'),
        icon: widget.icon,
        title: widget.title,
        accent: accent,
        action: AddButton('content', color: accent, onPressed: () async {
          final it = await addContent(c, kinds: widget.kinds, title: 'Add ${widget.title.toLowerCase()}', assetId: widget.assetId, sensitive: widget.sensitive);
          if (it != null) { items.add(it); _changed(); }
        }),
        children: [
          if (items.isEmpty) EmptyState('Nothing yet. Tap Add for ${[for (final k in widget.kinds) contentLabels[k]!.toLowerCase()].join(', ')}.', icon: Icons.add_circle_outline),
          if (photos.isNotEmpty)
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.xs),
                child: Wrap(runSpacing: Space.xs, children: [
                  for (final it in photos)
                    Padding(
                        padding: const EdgeInsets.only(right: Space.s),
                        child: Stack(children: [
                          it.clip != null
                              ? ClipThumb(it.clip!, size: 84, sensitive: widget.sensitive)
                              : PhotoThumb(_photoList, _photoList.indexOf(it.photo!), size: 84, sensitive: widget.sensitive, onSaved: (_, copy) { items.insert(items.indexOf(it) + 1, ContentItem(ContentKind.photo, photo: copy)); _changed(); }),
                          Positioned(right: 2, top: 2, child: Container(width: 36, height: 36, decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle), child: Center(child: _menu(c, it, color: Colors.white)))),
                        ])),
                ])),
          for (final it in rest.where((x) => x.kind == ContentKind.group))
            Padding(key: ObjectKey(it), padding: const EdgeInsets.fromLTRB(Space.m, Space.xs, Space.xs, Space.xs), child: PhotoGroupCard(it, sensitive: widget.sensitive, trailing: _menu(c, it))),
          for (final it in rest.where((x) => x.audio != null))
            Padding(key: ObjectKey(it), padding: const EdgeInsets.fromLTRB(Space.s, 0, 0, 0), child: VoicePlayer(it.audio!, onEdit: () => _edit(c, it), trailing: _menu(c, it))),
          for (final it in rest.where((x) => x.audio == null && x.kind != ContentKind.group))
            ListTile(
                key: ObjectKey(it),
                leading: IconBadge(_opt(it.kind).$1, _opt(it.kind).$3, size: 40),
                title: Text(switch (it.kind) { ContentKind.doc => it.ref!, ContentKind.part => partLabel(it.ref!), _ => it.text }, maxLines: 3, overflow: TextOverflow.ellipsis),
                subtitle: Text(switch (it.kind) {
                  ContentKind.part => '${PartsStore.i.parts.where((p) => p.id == it.ref).map((p) => p.partNo).firstOrNull ?? ''} · qty ${it.qty}',
                  ContentKind.voice => 'Voice note · transcribed on the phone',
                  ContentKind.doc => 'Document',
                  ContentKind.video => 'Video',
                  _ => 'Note',
                }),
                onTap: () => _open(c, it),
                trailing: _menu(c, it)),
          if (widget.footnote != null && items.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s), child: Text(widget.footnote!, style: const TextStyle(fontSize: 12))),
        ]);
  }
}

// ───────────────────────── v2.8: the app-wide 'Information' section ─────────────────────────
/// Where an item's information lives. Notes, photos and doc links stay in the item's existing fields
/// (so thumbnails, gallery, search, backups and stats keep reading them); everything else (voice, video,
/// extra notes on single-note items, photos on items with no photo list) goes into [extra].
/// Nothing is ever dropped: [infoItems] then [infoWriteBack] is lossless.
class InfoSlots {
  final List<String>? notes;
  final String Function()? getNote;
  final void Function(String)? setNote;
  final List<Photo>? photos;
  final List<String>? docs;
  final List<ContentItem> extra;
  const InfoSlots({this.notes, this.getNote, this.setNote, this.photos, this.docs, required this.extra});
}

List<ContentItem> infoItems(InfoSlots s) => [
      if (s.notes != null) for (final n in s.notes!) ContentItem(ContentKind.text, text: n),
      if (s.getNote != null && s.getNote!().trim().isNotEmpty) ContentItem(ContentKind.text, text: s.getNote!()),
      if (s.photos != null) for (final p in s.photos!) ContentItem(ContentKind.photo, photo: p),
      if (s.docs != null) for (final d in s.docs!) ContentItem(ContentKind.doc, ref: d),
      ...s.extra,
    ];

void infoWriteBack(InfoSlots s, List<ContentItem> items) {
  final rest = <ContentItem>[];
  final texts = items.where((i) => i.kind == ContentKind.text).toList();
  if (s.notes != null) {
    s.notes!..clear()..addAll(texts.map((t) => t.text));
  } else if (s.setNote != null) {
    s.setNote!(texts.isEmpty ? '' : texts.first.text);
    rest.addAll(texts.skip(1));
  } else {
    rest.addAll(texts);
  }
  final photos = items.where((i) => i.kind == ContentKind.photo && i.photo != null).toList();
  if (s.photos != null) { s.photos!..clear()..addAll(photos.map((i) => i.photo!)); } else { rest.addAll(photos); }
  final docs = items.where((i) => i.kind == ContentKind.doc && i.ref != null).toList();
  if (s.docs != null) { s.docs!..clear()..addAll(docs.map((i) => i.ref!)); } else { rest.addAll(docs); }
  rest.addAll(items.where((i) => !texts.contains(i) && !photos.contains(i) && !docs.contains(i)));
  // keep the user's order for extras
  rest.sort((a, b) => items.indexOf(a).compareTo(items.indexOf(b)));
  s.extra..clear()..addAll(rest);
}

/// The standard Information section (notes, photos, docs, voice, video) for any item page.
class InformationSection extends StatelessWidget {
  final InfoSlots slots;
  final Future<void> Function() onChanged;
  final String? assetId;
  final Color? accent;
  final List<ContentKind> kinds;
  final String title;
  const InformationSection({super.key, required this.slots, required this.onChanged, this.assetId, this.accent, this.title = 'Information',
      this.kinds = const [ContentKind.text, ContentKind.photo, ContentKind.voice, ContentKind.video, ContentKind.doc]});
  @override
  Widget build(BuildContext c) {
    final items = infoItems(slots);
    return AddContentSection(
        items: items,
        title: title,
        icon: Icons.attach_file,
        accent: accent ?? AppColors.section['Notes'],
        kinds: kinds,
        assetId: assetId,
        onChanged: () async { infoWriteBack(slots, items); await onChanged(); });
  }
}

List<Map<String, dynamic>> infoToJson(List<ContentItem> l) => [for (final c in l) c.toJson()];
List<ContentItem> infoFromJson(dynamic l) => [if (l is List) for (final c in l) ContentItem.fromJson(c as Map)];

// ───────── v2.9: SOP step media ─────────
// SOP steps are string maps; their Information items (photos, video, voice, docs, notes) are stored under 'info'
// as JSON. The original demo photo key 'img' is shown as the step's first photo.
List<ContentItem> sopStepMedia(Map<String, String> s) {
  List<ContentItem> rest = const [];
  try { rest = s['info'] == null ? const [] : infoFromJson(jsonDecode(s['info']!)); } catch (_) {}
  return [if (s['img'] != null) ContentItem(ContentKind.photo, photo: demo(s['img']!, s['t'])), ...rest];
}

void setSopStepMedia(Map<String, String> s, List<ContentItem> items) {
  final rest = [...items];
  final img = s['img'];
  if (img != null) {
    if (rest.isNotEmpty && rest.first.kind == ContentKind.photo && rest.first.photo?.asset == 'assets/demo/$img.jpg') {
      rest.removeAt(0);
    } else {
      s.remove('img');
    }
  }
  if (rest.isEmpty) { s.remove('info'); } else { s['info'] = jsonEncode(infoToJson(rest)); }
}

List<Photo> mediaPhotos(List<ContentItem> l) => [for (final c in l) if (c.photo != null) c.photo! else ...c.photos];

/// v2.10: export text for a photo group ("3 photos — group comment" + numbered per-photo comments).
String groupLine(ContentItem g) => [
      'Photo group · ${g.photos.length} photo${g.photos.length == 1 ? '' : 's'}${g.text.isEmpty ? '' : ': ${g.text}'}',
      for (var i = 0; i < g.photos.length; i++) if (g.noteFor(i).isNotEmpty) '  ${i + 1}. ${g.noteFor(i)}',
    ].join('\n');

/// One line per non-photo item, for exports ("Video: …", "Voice: …", "Doc: …").
List<String> mediaLines(List<ContentItem> l) => [
      for (final c in l)
        switch (c.kind) {
          ContentKind.video => 'Video${c.text.isEmpty ? '' : ': ${c.text}'}',
          ContentKind.voice => 'Voice note${c.text.isEmpty ? '' : ': ${c.text}'}',
          ContentKind.doc => 'Doc: ${c.ref ?? ''}',
          ContentKind.text => c.text,
          ContentKind.group => groupLine(c),
          _ => '',
        }
    ].where((s) => s.isNotEmpty).toList();

/// Step thumbnails + media chips (SOP builder rows and guided view).
class StepMediaStrip extends StatelessWidget {
  final List<ContentItem> items;
  final double size;
  const StepMediaStrip(this.items, {super.key, this.size = 56});
  @override
  Widget build(BuildContext c) {
    final ps = mediaPhotos(items);
    return Wrap(spacing: 6, runSpacing: 4, children: [
      for (var i = 0; i < ps.length; i++) PhotoThumb(ps, i, size: size),
      for (final it in items)
        if (it.kind == ContentKind.video && it.clip != null) ClipThumb(it.clip!, size: size)
        else if (it.kind == ContentKind.voice && it.audio != null) SizedBox(width: 320, child: VoicePlayer(it.audio!))
        else if (it.kind == ContentKind.voice) AppChip(it.text.isEmpty ? 'Voice note' : it.text, icon: Icons.mic, color: AppColors.accent)
        else if (it.kind == ContentKind.doc) AppChip(it.ref ?? 'Document', key: Key('doc_chip_${it.ref}'), icon: Icons.picture_as_pdf, color: Colors.lightBlueAccent, onTap: it.ref == null ? null : () => openDoc(c, it.ref!))
        else if (it.kind == ContentKind.text && it.text.isNotEmpty) AppChip(it.text, icon: Icons.notes, color: AppColors.ref)
        else if (it.kind == ContentKind.group && (it.text.isNotEmpty || it.notes.any((n) => n.isNotEmpty))) AppChip(it.text.isNotEmpty ? it.text : it.notes.firstWhere((n) => n.isNotEmpty), icon: Icons.photo_library, color: AppColors.accent),
    ]);
  }
}

/// A job step's media as Information items (photos, videos, voice, docs).
List<ContentItem> jobStepMedia(JobStep st) => [
      for (final p in st.photos) ContentItem(ContentKind.photo, photo: p),
      for (final k in st.clips) ContentItem(ContentKind.video, clip: k, text: k.label),
      for (final v in st.audio) ContentItem(ContentKind.voice, audio: v, text: v.transcript),
      for (final v in st.voice) ContentItem(ContentKind.voice, text: v),
      for (final d in st.docs) ContentItem(ContentKind.doc, ref: d),
      ...st.info,
    ];


String fmtDur(int ms) { final s = (ms / 1000).round(); return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}'; }

/// Export lines for media that can't play on paper: name, duration and the offline transcript.
List<String> mediaExportLines(List<ContentItem> l) => [
      for (final c in l)
        switch (c.kind) {
          ContentKind.video => '▶ Video${c.clip == null ? '' : ' · ${c.clip!.label} · ${fmtDur(c.clip!.ms)}'}${c.text.isEmpty || c.text == c.clip?.label ? '' : ' · ${c.text}'}',
          ContentKind.voice => '♪ Voice note${c.audio == null ? '' : ' · ${fmtDur(c.audio!.ms)}'}${c.text.isEmpty ? '' : ' · "${c.text}"'}',
          ContentKind.doc => 'Doc: ${c.ref ?? ''}',
          ContentKind.text => c.text,
          ContentKind.group => groupLine(c),
          _ => '',
        }
    ].where((s) => s.isNotEmpty).toList();

/// v2.10: one Quick photo group shown as ONE Information item: its photos (shared photo widget, so the usual
/// tap behaviour), the photo count, the group comment, then each photo's own comment.
class PhotoGroupCard extends StatelessWidget {
  final ContentItem g;
  final bool sensitive;
  final Widget? trailing;
  final double size;
  const PhotoGroupCard(this.g, {super.key, this.sensitive = false, this.trailing, this.size = 72});
  @override
  Widget build(BuildContext c) {
    final muted = TextStyle(fontSize: 13, color: Theme.of(c).colorScheme.outline);
    return Container(
        key: const Key('photo_group'),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(Radii.m), border: Border.all(color: AppColors.accent.withValues(alpha: .4))),
        padding: const EdgeInsets.all(Space.s),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.photo_library, size: 18, color: AppColors.accent),
            const SizedBox(width: 6),
            Expanded(child: Text('${g.photos.length} photo${g.photos.length == 1 ? '' : 's'}${g.text.isEmpty ? '' : ' · ${g.text}'}', key: const Key('photo_group_title'), maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
            ?trailing,
          ]),
          const SizedBox(height: Space.xs),
          Wrap(spacing: 6, runSpacing: 6, children: [for (var i = 0; i < g.photos.length; i++) PhotoThumb(g.photos, i, size: size, sensitive: sensitive, badge: g.noteFor(i).isEmpty ? null : '${i + 1}')]),
          for (var i = 0; i < g.photos.length; i++)
            if (g.noteFor(i).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('${i + 1}. ${g.noteFor(i)}', style: muted)),
        ]));
  }
}

