import 'package:flutter/material.dart';
import 'main.dart';
import 'ds.dart';
import 'data.dart';
import 'parts.dart';
import 'ocr.dart';
import 'asset_edit.dart';
import 'photos.dart';

/// Part number (required) > Description > Location > Linked machines > Notes > Photo > Review.
class PartWizard extends StatefulWidget {
  final String? assetId;
  final int initialStep;
  final bool demoFill;
  const PartWizard({super.key, this.assetId, this.initialStep = 0, this.demoFill = false});
  @override
  State<PartWizard> createState() => _PWState();
}

class _PWState extends State<PartWizard> {
  late int step = widget.initialStep;
  final no = TextEditingController(), desc = TextEditingController(), loc = TextEditingController(), note = TextEditingController(), maker = TextEditingController(), rs = TextEditingController();
  late final Set<String> machines = {if (widget.assetId != null) widget.assetId!};
  Photo? photo;
  String? category;
  static const titles = ['Part number', 'Description', 'Location', 'Linked machines', 'Notes', 'Photo', 'Review'];
  static const icons = [Icons.qr_code, Icons.description, Icons.place, Icons.precision_manufacturing, Icons.sticky_note_2, Icons.photo_camera, Icons.fact_check];

  @override
  void initState() {
    super.initState();
    if (widget.demoFill) {
      no.text = '6204-2RS';
      desc.text = 'Deep groove ball bearing 20×47×14';
      loc.text = 'Stores A1-03';
      maker.text = 'SKF';
      machines.addAll(['DEMO-A105', 'DEMO-A106']);
      note.text = 'Wash pump motor DE bearing';
      photo = Photo(asset: 'assets/parts/bearing.jpg', label: 'DEMO photo');
    }
  }

  String get guessCat {
    if (category != null) return category!;
    final d = desc.text.toLowerCase();
    const k = {'bearing': 'Bearings', 'filter': 'Filters', 'sensor': 'Sensors', 'prox': 'Sensors', 'contactor': 'Electrical', 'relay': 'Electrical', 'breaker': 'Electrical', 'fuse': 'Fuses', 'belt': 'Belts & drives', 'chain': 'Belts & drives', 'valve': 'Pneumatics', 'pneumatic': 'Pneumatics', 'hydraulic': 'Hydraulics', 'seal': 'Seals', 'o-ring': 'Seals'};
    for (final e in k.entries) { if (d.contains(e.key)) return e.value; }
    return 'Consumables';
  }

  void next() => setState(() => step++);

  void save() {
    final p = PartRec('U${DateTime.now().millisecondsSinceEpoch}', no.text.trim(), desc.text.trim().isEmpty ? no.text.trim() : desc.text.trim(), maker.text.trim().isEmpty ? '—' : maker.text.trim(), rs.text.trim(),
        loc.text.trim().isEmpty ? 'Not set' : loc.text.trim(), guessCat,
        source: 'Added by hand', assets: machines, notes: [if (note.text.trim().isNotEmpty) note.text.trim()], photos: [?photo]);
    Navigator.pop(context, PartsStore.i.add(p));
  }

  Widget _field(TextEditingController t, String label, String kind, {String? hint, int lines = 1, Key? key, bool auto = true}) => TextField(
      key: key,
      controller: t,
      autofocus: auto,
      minLines: lines,
      maxLines: lines + 2,
      style: const TextStyle(fontSize: 18),
      onChanged: (_) => setState(() {}),
      onSubmitted: (_) { if (step == 0 ? no.text.trim().isNotEmpty : true) next(); },
      decoration: InputDecoration(labelText: label, hintText: hint, suffixIcon: scanButton(context, t, kind: kind, onFilled: () => setState(() {}))));

  Widget body(BuildContext c) => switch (step) {
        0 => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _field(no, 'Part number *', 'partNo', hint: 'Maker part no, e.g. 6204-2RS', key: const Key('pw_no')),
            const SizedBox(height: Space.m),
            _field(maker, 'Maker (optional)', 'text', hint: 'e.g. SKF', auto: false),
            const SizedBox(height: Space.m),
            _field(rs, 'RS stock no (optional)', 'partNo', hint: 'e.g. 123-4567', auto: false),
            const SizedBox(height: Space.m),
            const Banner2('Tap the scan icon to read the number off a label or box.', icon: Icons.document_scanner_outlined),
          ]),
        1 => _field(desc, 'Description', 'description', hint: 'e.g. Proximity sensor M12 PNP', lines: 2),
        2 => _field(loc, 'Location', 'location', hint: 'e.g. Stores A1-03, cell shelf 2'),
        3 => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            machines.isEmpty ? const EmptyState('No machines linked yet', icon: Icons.link_off) : machineChips(c, machines),
            const SizedBox(height: Space.m),
            SecondaryButton(machines.isEmpty ? 'Choose machines' : 'Change machines', icon: Icons.checklist, onPressed: () async {
              final v = await pickAssets(c, machines, title: 'Machines that use this part');
              if (v != null) setState(() => machines..clear()..addAll(v));
            }),
          ]),
        4 => _field(note, 'Notes', 'text', hint: 'e.g. Order as a matched pair', lines: 3),
        5 => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (photo != null) SizedBox(height: 220, child: PhotoThumb([photo!], 0, size: double.infinity)) else const EmptyState('No photo yet', icon: Icons.hide_image),
            const SizedBox(height: Space.m),
            SecondaryButton(photo == null ? 'Add a photo' : 'Change photo', icon: Icons.add_a_photo, onPressed: () async {
              final p = await pickPhoto(c, title: 'Part photo', allowRemove: photo != null);
              if (p != null) setState(() => photo = p.label == 'none' ? null : p);
            }),
          ]),
        _ => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Card(
                margin: EdgeInsets.zero,
                child: Column(children: [
                  for (final (i, l, v) in [
                    (0, 'Part number', no.text), (0, 'Maker', maker.text), (0, 'RS stock no', rs.text), (1, 'Description', desc.text), (2, 'Location', loc.text),
                    (3, 'Machines', machines.isEmpty ? '' : '${machines.length} linked'), (4, 'Notes', note.text), (5, 'Photo', photo == null ? '' : 'Added'),
                  ])
                    ListTile(
                        dense: true,
                        leading: Icon(icons[i], color: AppColors.parts),
                        title: Text(l, style: AppText.section),
                        subtitle: Text(v.trim().isEmpty ? 'Skipped' : v, style: TextStyle(fontSize: 15, fontStyle: v.trim().isEmpty ? FontStyle.italic : null)),
                        trailing: IconButton(tooltip: 'Edit $l', icon: const Icon(Icons.edit, size: 20), onPressed: () => setState(() => step = i))),
                ])),
            const SizedBox(height: Space.m),
            DropdownButtonFormField<String>(
                initialValue: guessCat,
                decoration: const InputDecoration(labelText: 'Category (guessed from the description)'),
                items: [for (final k in partCategories) DropdownMenuItem(value: k, child: Row(children: [Icon(partIcons[k], color: partColours[k], size: 20), const SizedBox(width: 8), Text(k)]))],
                onChanged: (v) => setState(() => category = v)),
          ]),
      };

  @override
  Widget build(BuildContext c) {
    final last = titles.length - 1;
    final canNext = step != 0 || no.text.trim().isNotEmpty;
    return Scaffold(
        appBar: bar('New part'),
        body: ListView(padding: const EdgeInsets.only(bottom: Space.xl), children: [
          HeroHeader(
              eyebrow: 'Step ${step + 1} of ${titles.length}${step == 0 ? ' · required' : step < last ? ' · optional' : ''}',
              title: titles[step],
              subtitle: step == last ? 'Check it over, then save' : step == 0 ? 'Everything after this can be skipped' : null,
              icon: icons[step],
              color: AppColors.parts,
              bottom: ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(key: const Key('pw_progress'), value: (step + 1) / titles.length, minHeight: 6, color: Colors.white, backgroundColor: Colors.black26))),
          Padding(padding: const EdgeInsets.all(Space.l), child: AnimatedSwitcher(duration: const Duration(milliseconds: 220), child: KeyedSubtree(key: ValueKey(step), child: body(c)))),
        ]),
        bottomNavigationBar: SafeArea(
            child: Padding(
                padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.m),
                child: Row(children: [
                  if (step > 0) ...[IconButton.outlined(tooltip: 'Back', onPressed: () => setState(() => step--), icon: const Icon(Icons.arrow_back)), const SizedBox(width: Space.s)],
                  if (step > 0 && step < last) ...[Expanded(child: SecondaryButton('Skip', key: const Key('pw_skip'), onPressed: next)), const SizedBox(width: Space.s)],
                  Expanded(
                      flex: 2,
                      child: step == last
                          ? PrimaryButton('Save part', key: const Key('pw_save'), icon: Icons.check, onPressed: save)
                          : PrimaryButton('Next', key: const Key('pw_next'), icon: Icons.arrow_forward, onPressed: canNext ? next : null)),
                ]))));
  }
}
