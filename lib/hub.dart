import 'store.dart' show AppDb;
import 'add_content.dart' show InformationSection, InfoSlots, infoItems;
import 'package:flutter/material.dart';
import 'main.dart';
import 'ds.dart';
import 'data.dart';
import 'docs.dart';
import 'vault.dart';
import 'tree.dart';
import 'parts.dart';
import 'ocr.dart';
import 'asset_edit.dart';
export 'jobs.dart';
import 'jobs.dart';
export 'tree.dart' show AssetsTab, GroupScreen, TreeStore, LevelScreen, assetType;


/// v2.6 STANDARD edit pop-up: the SOP-step bottom sheet layout (title, field(s), Cancel | primary).
/// Every inline edit / change action on Jobs, SOPs, Parts and Assets goes through this.
Future<String?> askText(BuildContext c, String title, {String hint = '', String? scan, String initial = '', String ok = 'Add', String? label}) {
  final t = TextEditingController(text: initial);
  return showAppSheet<String>(
      context: c,
      title: title,
      builder: (x) => Padding(
          key: const Key('edit_sheet'),
          padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(key: const Key('edit_field'), controller: t, autofocus: true, maxLines: 4, minLines: 1, decoration: InputDecoration(labelText: label, hintText: hint, suffixIcon: scan == null ? null : scanButton(x, t, kind: scan))),
            const SizedBox(height: Space.m),
            Row(children: [
              Expanded(child: SecondaryButton('Cancel', icon: Icons.close, onPressed: () => Navigator.pop(x))),
              const SizedBox(width: Space.s),
              Expanded(flex: 2, child: PrimaryButton(ok, key: const Key('edit_ok'), icon: Icons.check, onPressed: () => Navigator.pop(x, t.text.trim().isEmpty ? null : t.text.trim()))),
            ]),
          ])));
}

// ---------------- Asset hub ----------------
class AssetScreen extends StatefulWidget {
  final Asset asset;
  const AssetScreen({super.key, required this.asset});
  @override
  State<AssetScreen> createState() => _AssetHubState();
}

class _AssetHubState extends State<AssetScreen> {
  Hub get h => hubFor(widget.asset.id);

  final collapsed = <String>{};
  final keys = {for (final t in AppColors.section.keys) t: GlobalKey()};
  bool _init = false;

  Widget section(IconData icon, String title, int count, String addLabel, VoidCallback onAdd, List<Widget> items, {String empty = 'Nothing added yet'}) => HubSection(
      key: keys[title],
      color: AppColors.section[title] ?? AppColors.accent,
      icon: icon,
      title: title,
      count: count,
      collapsed: collapsed.contains(title),
      onToggle: () => setState(() => collapsed.contains(title) ? collapsed.remove(title) : collapsed.add(title)),
      action: AddButton(addLabel, onPressed: onAdd, color: AppColors.section[title]),
      menu: [
        MenuAct('Add ${addLabel.toLowerCase()}', Icons.add, onAdd),
        MenuAct(collapsed.contains(title) ? 'Expand section' : 'Collapse section', collapsed.contains(title) ? Icons.unfold_more : Icons.unfold_less, () => setState(() => collapsed.contains(title) ? collapsed.remove(title) : collapsed.add(title))),
      ],
      children: items.isEmpty ? [EmptyState(empty)] : items);

  /// Jump-to chip bar: tap to open and scroll to a section.
  Widget _jump(Map<String, (IconData, int)> secs) => SizedBox(
      height: 52,
      child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.xs), children: [
        for (final e in secs.entries)
          Padding(
              padding: const EdgeInsets.only(right: 6),
              child: AppChip('${e.key.split(' ').first} ${e.value.$2}', icon: e.value.$1, color: AppColors.section[e.key], onTap: () {
                setState(() => collapsed.remove(e.key));
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  final ctx = keys[e.key]?.currentContext;
                  if (ctx != null) Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 300), alignment: 0.02);
                });
              })),
      ]));

  @override
  Widget build(BuildContext c) {
    final a = widget.asset;
    final js = jobs.where((j) => j.on(a.id)).toList()..sort((x, y) => _d(y.date).compareTo(_d(x.date)));
    final lp = PartsStore.i.forAsset(a.id);
    final secs = <String, (IconData, int)>{
      'Job history': (Icons.build, js.length), 'Manuals & documents': (Icons.picture_as_pdf, DocStore.i.forAsset(a.id).length), 'Parts': (Icons.inventory_2, lp.length),
      'Information': (Icons.attach_file, infoItems(InfoSlots(notes: h.notes, photos: h.photos, extra: h.info)).length), 'Logins': (Icons.key, VaultStore.i.countFor(a.id)), 'Custom links': (Icons.link, h.links.length),
    };
    if (!_init) {
      _init = true;
      collapsed.addAll(secs.entries.where((e) => e.value.$2 == 0).map((e) => e.key));
    }
    return Scaffold(
        bottomNavigationBar: BottomActions(
            secondary: SecondaryButton('Link part', key: const Key('asset_link_part'), icon: Icons.inventory_2, onPressed: () async { await linkPart(c, widget.asset.id); if (mounted) setState(() {}); }),
            primary: PrimaryButton('Start job here', key: const Key('asset_new_job'), icon: Icons.build, onPressed: () async { await newJob(c, machine: widget.asset.id, askMachine: false); if (mounted) setState(() {}); })),
        appBar: bar(a.name, actions: [
          
          IconButton(key: const Key('move_asset'), tooltip: 'Move to group', icon: const Icon(Icons.drive_file_move), onPressed: () async {
            final to = await pickGroup(c);
            if (to != null) setState(() => TreeStore.i.putAsset(a.id, to.isEmpty ? null : to));
          }),
          assetMenu(c, a, onPage: true, changed: () { if (mounted) setState(() {}); }),
        ]),
        body: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
          HeroHeader(
              actions: [
                HeroAction(Icons.edit, 'Edit details', onPressed: () async { await editAsset(c, a); setState(() {}); }),
                HeroAction(Icons.add_a_photo, 'Change photo', onPressed: () async { await changeAssetPhoto(c, a); setState(() {}); }),
              ],
              eyebrow: [a.make, a.model].where((x) => x.isNotEmpty).join(' · '),
              title: a.name,
              subtitle: [a.tag, a.control, if (a.serial.isNotEmpty) 'S/N ${a.serial}'].where((x) => x.isNotEmpty).join(' · '),
              icon: assetType(a).$2,
              color: AppColors.assets,
              image: assetPhoto(a)?.cover,
              stats: [HeroStat('jobs', value: js.length), HeroStat('parts', value: lp.length), HeroStat('photos', value: h.photos.length)]),
          if (TreeStore.i.assetGroup[a.id] != null)
            SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: Space.m),
                child: Row(children: [
                  const Icon(Icons.account_tree, size: 18),
                  for (final g in TreeStore.i.path(TreeStore.i.assetGroup[a.id])) ...[
                    const Icon(Icons.chevron_right, size: 18),
                    ActionChip(label: Text(g.name), onPressed: () => go(c, GroupScreen(groupId: g.id))),
                  ],
                ])),
          _jump(secs),
          if (a.custom.isNotEmpty)
            Padding(padding: const EdgeInsets.fromLTRB(Space.l, Space.xs, Space.l, Space.xs), child: Wrap(spacing: Space.xs, runSpacing: Space.xs, children: [for (final e in a.custom.entries) AppChip('${e.key}: ${e.value}', icon: Icons.label_outline, color: AppColors.section['Custom links']!)])),
          section(Icons.build, 'Job history', js.length, 'Job', () async {
            await newJob(c, machine: a.id);
            setState(() {});
          }, [for (final j in js) ListTile(leading: jobThumb(c, j, size: 44), title: Text('${j.id} ${j.title}'), subtitle: Text('${j.date} · ${j.steps.length} steps · alarm ${j.alarm}'), onTap: () => go(c, JobScreen(job: j)))]),
          ListenableBuilder(
              listenable: DocStore.i,
              builder: (_, _) {
                final ds = DocStore.i.forAsset(a.id);
                return section(Icons.picture_as_pdf, 'Manuals & documents', ds.length, 'Doc', () async {
                  final t = await pickDoc(c, title: 'Add a document to ${a.name}', assetId: a.id);
                  final d = t == null ? null : DocStore.i.byRef(t);
                  if (d != null && d.assets.add(a.id)) DocStore.i.changed();
                }, [for (final d in ds) docTile(c, d)], empty: 'No manuals or documents linked yet');
              }),
          ListenableBuilder(
              listenable: PartsStore.i,
              builder: (_, _) {
                final lp = PartsStore.i.forAsset(a.id);
                return section(Icons.inventory_2, 'Parts', lp.length, 'Part', () => linkPart(c, a.id), [
                  for (final p in lp)
                    partTile(c, p, trailing: IconButton(tooltip: 'Search RS', icon: const Icon(Icons.shopping_cart), onPressed: () => searchRs(p.rs.isNotEmpty && !p.rs.startsWith('DEMO') ? p.rs : '${p.partNo} ${p.maker}'))),
                ]);
              }),
          // v2.8: one standard Information section (notes, photos, docs, voice, video) replaces Notes + Photos.
          KeyedSubtree(
              key: keys['Information'],
              child: InformationSection(
                  slots: InfoSlots(notes: h.notes, photos: h.photos, extra: h.info),
                  assetId: a.id,
                  onChanged: () async { if (mounted) setState(() {}); await AppDb.i.save(); })),
          AssetLogins(assetId: a.id, section: (n, add, items) => section(Icons.key, 'Logins', n, 'Login', add, items, empty: 'No logins linked')),
          section(Icons.link, 'Custom links', h.links.length, 'Link', () async {
            final t = await askText(c, 'Link label and URL', hint: 'Supplier page | https://…');
            if (t == null) return;
            final parts = t.split('|');
            setState(() => h.links.add([parts.first.trim(), parts.length > 1 ? parts[1].trim() : 'https://uk.rs-online.com/web/c/?searchTerm=${Uri.encodeQueryComponent(parts.first.trim())}']));
          }, [
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Wrap(spacing: Space.s, runSpacing: Space.s, children: [for (final l in h.links) AppChip(l[0], icon: Icons.open_in_new, color: Colors.lightBlueAccent, onTap: () => openUrl(l[1]))])),
          ]),
        ]));
  }

}

int _d(String s) {
  final p = s.split('/');
  return int.parse(p[2]) * 10000 + int.parse(p[1]) * 100 + int.parse(p[0]);
}

/// Confirm dialog; true when the destructive action is chosen.
Future<bool> confirm(BuildContext c, String title, String body, String action) async =>
    await showPanelDialog<bool>(
        context: c,
        builder: (d) => PanelDialog(
                icon: const Icon(Icons.delete_outline, color: AppColors.danger),
                title: Text(title),
                content: Text(body),
                actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')), FilledButton(key: const Key('confirm_ok'), style: FilledButton.styleFrom(backgroundColor: AppColors.danger), onPressed: () => Navigator.pop(d, true), child: Text(action))])) ??
    false;
