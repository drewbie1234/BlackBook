// v2.33 Share a summary (WhatsApp or any app): a few plain lines about a job, SOP or asset, plus an optional photo
// or PDF. Opens the share sheet or WhatsApp with it typed; the user picks the chat and taps Send. Full detail and
// anything sensitive should go by Send to crew (end to end) instead.
import 'dart:io' show File;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'data.dart';
import 'ds.dart';
import 'export_docs.dart' show jobExport, sopExport, toPdf;
import 'share_bundle.dart';
import 'whatsapp.dart';

/// Plain summary text for a share target (no vault data, ever).
String summaryText(ShareTarget t) {
  final b = StringBuffer();
  for (final j in t.jobs.take(3)) {
    b.writeln('Job: ${j.title}${j.date.isEmpty ? '' : ' (${j.date})'}');
    if (j.alarm.isNotEmpty) b.writeln('Fault: ${j.alarm}');
    for (final (i, s) in j.steps.take(6).indexed) { if (s.text.trim().isNotEmpty) b.writeln('${i + 1}. ${s.text.trim()}'); }
    if (j.notes.trim().isNotEmpty) b.writeln('Notes: ${j.notes.trim()}');
  }
  for (final s in t.sops.take(3)) {
    b.writeln('SOP: ${s.title} (v${s.version}, ${s.steps.length} steps)');
    for (final (i, st) in s.steps.take(6).indexed) { final x = st['t'] ?? ''; if (x.trim().isNotEmpty) b.writeln('${i + 1}. ${x.trim()}'); }
  }
  if (t.jobs.isEmpty && t.sops.isEmpty) {
    for (final a in t.assets.take(5)) { b.writeln('Asset: ${a.name}${a.tag.isEmpty ? '' : ' [${a.tag}]'}${a.make.isEmpty ? '' : ' · ${a.make}'}${a.area.isEmpty ? '' : ' · ${a.area}'}'); }
  }
  if (b.isEmpty) b.writeln(t.title);
  b.write('(Black Book summary)');
  return b.toString();
}

Photo? firstPhoto(ShareTarget t) => [for (final j in t.jobs) ...j.photos, for (final a in t.assets) if (a.photo != null) a.photo!].firstOrNull;

Future<Uint8List?> summaryPdf(ShareTarget t) async {
  if (t.jobs.isNotEmpty) return toPdf(await jobExport(t.jobs.first));
  if (t.sops.isNotEmpty) return toPdf(await sopExport(t.sops.first, machines: const {}));
  return null;
}

Future<void> summaryPanel(BuildContext c, ShareTarget t) async {
  final text = summaryText(t);
  final ph = firstPhoto(t);
  final canPdf = t.jobs.isNotEmpty || t.sops.isNotEmpty;
  var addPhoto = false, addPdf = false;
  await showPanel(context: c, title: 'Share a summary', builder: (d) => StatefulBuilder(builder: (d, ss) => SingleChildScrollView(key: const Key('summary_panel'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Container(padding: const EdgeInsets.all(Space.s), decoration: BoxDecoration(color: Theme.of(d).colorScheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(Radii.m)), child: Text(text, key: const Key('summary_text'), maxLines: 10, overflow: TextOverflow.ellipsis)),
        if (ph != null) CheckboxListTile(key: const Key('summary_photo'), contentPadding: EdgeInsets.zero, value: addPhoto, onChanged: (v) => ss(() => addPhoto = v == true), title: const Text('Add a photo')),
        if (canPdf) CheckboxListTile(key: const Key('summary_pdf'), contentPadding: EdgeInsets.zero, value: addPdf, onChanged: (v) => ss(() => addPdf = v == true), title: const Text('Add a PDF')),
        Text(waNote, style: Theme.of(d).textTheme.bodySmall),
        const SizedBox(height: Space.s),
        Row(children: [
          Expanded(child: TextButton.icon(key: const Key('summary_wa'), onPressed: addPhoto || addPdf ? null : () { Navigator.pop(d); openWhatsApp(c, text); }, icon: const Icon(Icons.chat, size: 18), label: const Text('WhatsApp'))),
          Expanded(child: FilledButton.icon(key: const Key('summary_share'), onPressed: () async {
            Navigator.pop(d);
            final files = <XFile>[];
            if (addPhoto && ph != null) {
              final b = ph.bytes ?? (ph.path != null ? await File(ph.path!).readAsBytes() : null);
              if (b != null) files.add(XFile.fromData(b, name: 'photo.jpg', mimeType: 'image/jpeg'));
            }
            if (addPdf) { final p = await summaryPdf(t); if (p != null) files.add(XFile.fromData(p, name: '${t.title}.pdf', mimeType: 'application/pdf')); }
            await shareSummary(text, files: files, subject: t.title);
          }, icon: const Icon(Icons.ios_share, size: 18), label: const Text('Share…'))),
        ]),
        Text('WhatsApp opens with the text typed. For a photo or PDF use Share… and pick WhatsApp. You always tap Send.', style: Theme.of(d).textTheme.bodySmall),
      ]))));
}
