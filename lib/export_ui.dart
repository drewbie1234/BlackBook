// v2.8.1 – Export (PDF / Word / Excel) and Quick email for SOPs, jobs and part lists.
// Quick email only OPENS the phone's mail app pre-filled (to, subject, file); the user presses Send there.
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'ds.dart';
import 'export_docs.dart';
import 'save_file.dart';

const _fmts = [('pdf', 'PDF', Icons.picture_as_pdf, 'Best for printing and sharing'), ('docx', 'Word (.docx)', Icons.description, 'Edit in Word or Google Docs'), ('xlsx', 'Excel (.xlsx)', Icons.table_chart, 'Edit in Excel or Sheets'), ('zip', 'Export with media (.zip)', Icons.folder_zip, 'PDF plus the photos, videos and voice files')];

/// Preset addresses for Quick email (Settings › Data).
class EmailPresets {
  static const _k = 'quick_email_to';
  static final value = ValueNotifier<List<String>>([]);
  static Future<void> load() async => value.value = (await SharedPreferences.getInstance()).getStringList(_k) ?? [];
  static Future<void> save(List<String> l) async { value.value = l; await (await SharedPreferences.getInstance()).setStringList(_k, l); }
}

bool validEmail(String s) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(s.trim());

Future<String?> _pickFormat(BuildContext c, String title) => showAppSheet<String>(
    context: c,
    title: title,
    builder: (x) => ListView(shrinkWrap: true, children: [
          for (final f in _fmts) ListCard(key: Key('export_${f.$1}'), icon: f.$3, color: f.$1 == 'pdf' ? AppColors.danger : f.$1 == 'docx' ? AppColors.ref : f.$1 == 'zip' ? AppColors.me : AppColors.parts, title: f.$2, subtitle: f.$4, onTap: () => Navigator.pop(x, f.$1)),
          const SizedBox(height: Space.l),
        ]));

String _fileName(ExportDoc d, String fmt) => datedName('${d.kind} ${d.title}'.replaceAll(RegExp(r'[^\w\- ]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim(), fmt);

/// Export: choose PDF / Word / Excel, then the usual save / share sheet.
Future<void> exportDocFlow(BuildContext c, Future<ExportDoc> Function() make) async {
  final fmt = await _pickFormat(c, 'Export');
  if (fmt == null || !c.mounted) return;
  try {
    final d = await make();
    final b = await renderExport(d, fmt);
    if (c.mounted) await exportBytes(c, b, _fileName(d, fmt), exportMimes[fmt]!, title: 'Save or share');
  } catch (e) {
    if (c.mounted) snack(c, 'Couldn\'t build the file');
  }
}

/// Quick email: preset address (ask which if several) → format → the phone's mail app opens pre-filled.
Future<void> quickEmail(BuildContext c, Future<ExportDoc> Function() make) async {
  await EmailPresets.load();
  if (!c.mounted) return;
  var to = EmailPresets.value.value;
  if (to.isEmpty) {
    final added = await editEmailPresets(c);
    if (added == null || added.isEmpty || !c.mounted) return;
    to = added;
  }
  if (to.length > 1) {
    final one = await showAppSheet<String>(
        context: c,
        title: 'Email to',
        builder: (x) => ListView(shrinkWrap: true, children: [
              for (final a in to) ListCard(key: Key('email_to_$a'), icon: Icons.alternate_email, color: AppColors.me, title: a, onTap: () => Navigator.pop(x, a)),
              ListCard(icon: Icons.groups, color: AppColors.ref, title: 'All ${to.length} addresses', onTap: () => Navigator.pop(x, '*')),
              const SizedBox(height: Space.l),
            ]));
    if (one == null || !c.mounted) return;
    if (one != '*') to = [one];
  }
  final fmt = await _pickFormat(c, 'Quick email · attach as');
  if (fmt == null || !c.mounted) return;
  try {
    final d = await make();
    final b = await renderExport(d, fmt);
    final name = _fileName(d, fmt), subject = '${d.kind}: ${d.title}';
    const text = 'Attached from Black Book.';
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      await const MethodChannel('fixit/downloads').invokeMethod('email', {'to': to, 'subject': subject, 'text': text, 'name': name, 'mime': exportMimes[fmt], 'bytes': b});
    } else {
      await SharePlus.instance.share(ShareParams(files: [XFile.fromData(b, name: name, mimeType: exportMimes[fmt])], fileNameOverrides: [name], subject: subject, text: 'To: ${to.join(', ')}\n$text'));
    }
    if (c.mounted) snack(c, 'Opened your mail app · press Send there');
  } catch (_) {
    if (c.mounted) snack(c, 'Couldn\'t open a mail app');
  }
}

/// Settings: edit the preset Quick email addresses (one per line or comma separated).
Future<List<String>?> editEmailPresets(BuildContext c) async {
  await EmailPresets.load();
  if (!c.mounted) return null;
  final t = TextEditingController(text: EmailPresets.value.value.join('\n'));
  String? err;
  final r = await showAppSheet<List<String>>(
      context: c,
      title: 'Quick email addresses',
      builder: (x) => StatefulBuilder(builder: (x, set) => Padding(
          padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Jobs and part lists get a Quick email action that opens your mail app with these addresses filled in. Black Book never sends mail itself.', style: TextStyle(fontSize: 13)),
            const SizedBox(height: Space.s),
            TextField(key: const Key('email_presets'), controller: t, autofocus: true, minLines: 2, maxLines: 5, keyboardType: TextInputType.emailAddress, decoration: InputDecoration(labelText: 'Addresses (one per line)', hintText: 'supervisor@site.co.uk', errorText: err)),
            const SizedBox(height: Space.m),
            PrimaryButton('Save', key: const Key('email_save'), icon: Icons.check, onPressed: () {
              final l = t.text.split(RegExp(r'[\s,;]+')).map((s) => s.trim()).where((s) => s.isNotEmpty).toSet().toList();
              final bad = l.where((s) => !validEmail(s)).toList();
              if (bad.isNotEmpty) return set(() => err = 'Check: ${bad.join(', ')}');
              Navigator.pop(x, l);
            }),
          ]))));
  if (r != null) await EmailPresets.save(r);
  return r;
}

