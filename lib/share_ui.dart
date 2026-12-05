// v2.0 – Sharing UI: share sheet (untick attachments), nearby send/receive with a matching 4-digit code,
// PIN-protected .blackbook files (test mode on one phone), preview + Accept, merge (machines, duplicates), full transfer.
import 'save_file.dart';
import 'storage_scan.dart' show fmtBytes;
import 'backups.dart' show BackupStore;
import 'me.dart' show markBackup;
import 'dart:async';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nearby_connections/nearby_connections.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'asset_edit.dart' show pickMachine;
import 'crew_drop.dart' show sendToCrew, CrewPayload;
import 'data.dart';
import 'ds.dart';
import 'main.dart' show bar;
import 'restore_pick.dart';
import 'share_bundle.dart';
import 'bundle_io.dart';
import 'app_log.dart';
import 'dart:io';
import 'crewsec/nearby_kx.dart';
import 'tree.dart';
import 'vault.dart';
import 'video_io.dart' if (dart.library.js_interop) 'video_io_web.dart' as vio;

const _service = 'uk.demo.fix_it.share';
final _col = AppColors.section['SOPs']!;

/// The 4 digits both phones show (from Nearby's authentication token).
String pairCode(String token) {
  final d = token.replaceAll(RegExp(r'\D'), '');
  if (d.length >= 4) return d.substring(d.length - 4);
  var h = 0;
  for (final u in token.codeUnits) { h = (h * 31 + u) % 10000; }
  return h.toString().padLeft(4, '0');
}

Future<Uint8List> _sealIso(List<Object?> a) => sealBundleArgon(a[0] as Bundle, pin: a[1] as String?, sessionKey: a[2] as Uint8List?, strong: a.length > 3 && a[3] == true);
Future<Bundle> _openIso(List<Object?> a) => openBundleAny(a[0] as Uint8List, pin: a[1] as String?, sessionKey: a[2] as Uint8List?);
Future<Uint8List> sealAsync(Bundle b, {String? pin, Uint8List? key, bool strong = false}) => kIsWeb ? sealBundleArgon(b, pin: pin, sessionKey: key, strong: strong) : compute(_sealIso, <Object?>[b, pin, key, strong]);
Future<Bundle> openAsync(Uint8List f, {String? pin, Uint8List? key}) => kIsWeb ? openBundleAny(f, pin: pin, sessionKey: key) : compute(_openIso, [f, pin, key]);

/// Entry point used by every Share button.
Future<void> shareItem(BuildContext c, ShareTarget t, {bool backup = false}) async {
  if (t.vault.isNotEmpty) {
    if (!await ensureVault(c) || !c.mounted) return;
    final ok = await showPanelDialog<bool>(
        context: c,
        builder: (d) => PanelDialog(
                icon: const Icon(Icons.key, color: AppColors.vault),
                title: Text('Share ${t.vault.length} vault login${t.vault.length == 1 ? '' : 's'}?'),
                content: const Text('Usernames and passwords will be sent to the other phone. They travel encrypted and are saved into its vault. Only share with someone you trust.'),
                actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')), FilledButton(key: const Key('vault_share_ok'), onPressed: () => Navigator.pop(d, true), child: const Text('Share logins'))]));
    if (ok != true || !c.mounted) return;
  }
  await Navigator.of(c).push(MaterialPageRoute(builder: (_) => ShareSheetScreen(target: t, backup: backup)));
}

class ShareSheetScreen extends StatefulWidget {
  final ShareTarget target;
  /// Opened from 'Back up …': Keep in app is the main action.
  final bool backup;
  const ShareSheetScreen({super.key, required this.target, this.backup = false});
  @override
  State<ShareSheetScreen> createState() => _ShareSheetState();
}

class _ShareSheetState extends State<ShareSheetScreen> {
  final opts = ShareOpts();
  Bundle? bundle;
  Map<String, (int, int)> all = const {}; // counts/sizes with everything ticked
  /// v2.33.2: every item with nothing crossed out, and the counts then (chips keep showing crossed-out kinds).
  Map<String, List<ShareEntry>> catalog = const {};
  Map<String, int> allCounts = const {};
  final rev = ValueNotifier(0);
  bool busy = true;

  @override
  void initState() { super.initState(); _build(); }
  Future<void> _build() async {
    setState(() => busy = true);
    final b = await planBundle(widget.target, opts: opts, loadBytes: false);
    if (mounted) setState(() { bundle = b; if (all.isEmpty) { all = b.stats; catalog = b.items; allCounts = previewOf(b).counts; } busy = false; });
    rev.value++;
  }

  @override
  void dispose() { rev.dispose(); super.dispose(); }

  /// Left out: crossed out by the user, or because what it belongs to is left out (a job's steps, a step's photos…).
  late final Map<Object, ShareEntry> _byObj = Map.identity();
  String? outBecause(ShareEntry e) {
    if (_byObj.isEmpty) { for (final l in catalog.values) { for (final x in l) { _byObj[x.obj] = x; } } }
    if (opts.skip.contains(e.obj)) return '';
    if (e.obj is Job && opts.skip.any((x) => x is Asset && (e.obj as Job).machines.isNotEmpty && (e.obj as Job).machines.every((m) => opts.skip.any((y) => y is Asset && y.id == m)) && x.id == (e.obj as Job).assetId)) return 'left out with its machine';
    var p = e.parent;
    while (p != null) {
      final pe = _byObj[p];
      if (opts.skip.contains(p)) return 'left out with its ${pe?.kind == 'steps' ? 'step' : pe?.kind == 'jobs' ? 'job' : pe?.kind == 'machines' ? 'machine' : pe?.kind == 'parts' ? 'part' : 'item'}';
      if (pe?.obj is Job && opts.skip.any((x) => x is Asset && (pe!.obj as Job).machines.every((m) => opts.skip.any((y) => y is Asset && y.id == m)) && x.id == (pe.obj as Job).assetId)) return 'left out with its machine';
      p = pe?.parent;
    }
    if (!_on(e.kind)) return 'type switched off below';
    return null;
  }
  bool _on(String k) => switch (k) { 'photos' => opts.photos, 'videos' => opts.videos, 'voice notes' => opts.voice, 'documents' => opts.docs, _ => true };
  int included(String k) => (catalog[k] ?? const []).where((e) => outBecause(e) == null).length;

  /// The slide-up list for one chip: tick what goes, untick to leave it out.
  Future<void> pickItems(BuildContext c, String kind) async {
    await showPanel<void>(context: c, useRootNavigator: true, size: PanelSize.half, title: 'Choose ${kind == 'SOPs' ? kind : kind.toLowerCase()}',
        builder: (x) => ValueListenableBuilder<int>(valueListenable: rev, builder: (x, _, _) {
              final l = catalog[kind] ?? const <ShareEntry>[];
              final n = l.where((e) => outBecause(e) == null).length;
              final dropped = l.where((e) => (outBecause(e) ?? '').isNotEmpty).length;
              final bytes = l.where((e) => outBecause(e) == null).fold<int>(0, (a, e) => a + e.bytes);
              void setAll(bool on) { for (final e in l) { on ? opts.skip.remove(e.obj) : opts.skip.add(e.obj); } _build(); }
              return Column(key: Key('pick_$kind'), children: [
                Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.xs), child: Row(children: [
                  Expanded(child: Text('$n of ${l.length} included${bytes > 0 ? ' · ${fmtSizeShare(bytes)}' : ''}', key: const Key('pick_count'), style: const TextStyle(fontWeight: FontWeight.w700))),
                  TextButton(key: const Key('pick_all'), onPressed: () => setAll(true), child: const Text('All')),
                  TextButton(key: const Key('pick_none'), onPressed: () => setAll(false), child: const Text('None')),
                ])),
                if (dropped > 0 || kind == 'jobs' || kind == 'steps' || kind == 'machines')
                  Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.xs), child: Text(
                      dropped > 0 ? '$dropped left out because what they belong to is left out.' : kind == 'jobs' ? 'Leaving out a job also leaves out its steps and their photos, videos and voice notes.' : kind == 'steps' ? 'Leaving out a step also leaves out its photos, videos and voice notes.' : 'Leaving out a machine also leaves out its jobs and photos.',
                      key: const Key('pick_note'), style: Theme.of(x).textTheme.bodySmall)),
                Expanded(child: ListView(children: [
                  for (var i = 0; i < l.length; i++)
                    Builder(builder: (_) {
                      final e = l[i];
                      final why = outBecause(e);
                      final mine = opts.skip.contains(e.obj);
                      return CheckboxListTile(
                          key: Key('pick_${kind}_$i'),
                          dense: true,
                          value: why == null,
                          onChanged: why != null && !mine ? null : (v) { v == true ? opts.skip.remove(e.obj) : opts.skip.add(e.obj); _build(); },
                          title: Text(e.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(decoration: why == null ? null : TextDecoration.lineThrough, color: why == null ? null : Theme.of(x).disabledColor)),
                          subtitle: why == null && e.bytes == 0 ? null : Text([if (e.bytes > 0) fmtSizeShare(e.bytes), if (why != null && why.isNotEmpty) why, if (mine) 'left out'].join(' · ')));
                    }),
                ])),
              ]);
            }),
        footer: (x) => Padding(padding: const EdgeInsets.fromLTRB(Space.l, Space.xs, Space.l, Space.m), child: SizedBox(width: double.infinity, child: FilledButton(key: const Key('pick_done'), onPressed: () => Navigator.pop(x), child: const Text('Done')))));
  }

  int get _bytes => bundle?.mediaBytes ?? 0;

  /// Save the PIN-protected bundle: quick save to Downloads/Black Book, or Save as… (pick the folder).
  Future<void> _save(BuildContext c) async {
    final name = datedName(widget.target.title, 'blackbook');
    final where = await showAppSheet<String>(
        context: c,
        title: 'Save to phone',
        builder: (x) => ListView(shrinkWrap: true, children: [
              ListCard(key: const Key('save_downloads'), icon: Icons.download, color: AppColors.parts, title: 'Downloads/Black Book', subtitle: name, onTap: () => Navigator.pop(x, 'dl')),
              ListCard(key: const Key('save_as'), icon: Icons.save_as, color: AppColors.ref, title: 'Save as…', subtitle: 'Choose the folder (SD card, Drive…)', onTap: () => Navigator.pop(x, 'as')),
              const SizedBox(height: Space.l),
            ]));
    if (where == null || !c.mounted) return;
    final pr = await askProtection(c, 'Protect the file', logins: bundle!.vault.length);
    if (pr == null || !c.mounted) return;
    final pin = pr.pin;
    setState(() => busy = true);
    File? tmp;
    try {
      final packed = await packAndSeal(widget.target, opts: opts, pin: pin, strong: pr.strong);
      tmp = packed.file;
      if (!c.mounted) return;
      if (where == 'dl') { await quickSaveFile(c, packed.file.path, name, 'application/octet-stream'); } else { await saveAsFileWithSnack(c, packed.file.path, name, 'application/octet-stream'); }
      if (widget.target.kind == 'full') await markBackup();
    } catch (e) {
      if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(backupError(e, action: 'save the file'))));
    } finally {
      try { await tmp?.delete(); } catch (_) {} // the saved copy is the one that matters; never leave the temporary one in the cache
    }
    if (mounted) setState(() => busy = false);
  }

  /// Keep a PIN-protected copy in the app's Backups list.
  Future<void> _keep(BuildContext c) async {
    final pr = await askProtection(c, 'Protect the backup', logins: bundle!.vault.length);
    if (pr == null || !c.mounted) return;
    final pin = pr.pin;
    setState(() => busy = true);
    File? tmp;
    try {
      final packed = await packAndSeal(widget.target, opts: opts, pin: pin, strong: pr.strong);
      tmp = packed.file;
      await BackupStore.i.keepFile(packed.file, previewOf(pin == null ? withoutVault(packed.preview) : packed.preview).counts, vault: pin != null && packed.preview.vault.isNotEmpty, locked: pin != null, scope: packed.preview.scope, section: packed.preview.section, title: packed.preview.scope == 'app' ? '' : widget.target.title);
      if (widget.target.kind == 'full') await markBackup();
      if (c.mounted) snack(c, 'Kept in app · ${packed.preview.badge}');
    } catch (e) {
      if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(backupError(e, action: 'keep the backup'))));
    } finally {
      try { await tmp?.delete(); } catch (_) {}
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _file(BuildContext c) async {
    final pr = await askProtection(c, 'Protect the file', logins: bundle!.vault.length);
    if (pr == null || !c.mounted) return;
    final pin = pr.pin;
    setState(() => busy = true);
    try {
      final packed = await packAndSeal(widget.target, opts: opts, pin: pin, strong: pr.strong);
      final name = '${widget.target.title.replaceAll(RegExp(r'[^\w\- ]'), '').trim().replaceAll(' ', '_')}.blackbook';
      await shareFile(packed.file.path, name, 'application/octet-stream', text: pin == null ? 'Black Book share · open with Me › Import .blackbook file.' : 'Black Book share · open with Me › Import .blackbook file. PIN sent separately.');
    } catch (e) {
      if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(backupError(e, action: 'create the file'))));
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext c) {
    final p = bundle == null ? null : previewOf(bundle!);
    Widget tog(String label, IconData i, bool v, void Function(bool) f) {
      final st = all[label];
      final n = st?.$1 ?? 0;
      return ListTile(
          key: Key('att_$label'),
          enabled: n > 0 && !busy,
          leading: Icon(i, color: v && n > 0 ? _col : null),
          title: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(n == 0 ? 'None' : !v ? '$n · ${fmtSizeShare(st!.$2)} · not included' : () { final cur = bundle?.stats[label] ?? (0, 0); return cur.$1 == n ? '$n · ${fmtSizeShare(cur.$2)}' : '${cur.$1} of $n · ${fmtSizeShare(cur.$2)}'; }()),
          trailing: Switch(value: v && n > 0, onChanged: n == 0 || busy ? null : (x) { f(x); _build(); }),
          onTap: n == 0 || busy ? null : () { f(!v); _build(); });
    }
    return Scaffold(
        appBar: bar(widget.backup ? 'Back up' : 'Share & backup'),
        bottomNavigationBar: SafeArea(
            child: Padding(
                padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.m),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Row(children: [
                    Expanded(child: SecondaryButton('Save to phone', key: const Key('share_save'), icon: Icons.download, onPressed: busy ? null : () => _save(c))),
                    const SizedBox(width: Space.s),
                    Expanded(child: SecondaryButton('Share via file', key: const Key('share_file'), icon: Icons.insert_drive_file, onPressed: busy ? null : () => _file(c))),
                  ]),
                  const SizedBox(height: Space.s),
                  Row(children: [
                    Expanded(child: SecondaryButton('Keep in app', key: const Key('share_keep'), icon: Icons.inventory_2, onPressed: busy ? null : () => _keep(c))),
                    const SizedBox(width: Space.s),
                    Expanded(child: SecondaryButton('Nearby phone', key: const Key('share_nearby'), icon: Icons.phonelink_ring, onPressed: busy ? null : () => Navigator.push(c, MaterialPageRoute(builder: (_) => NearbySendScreen(bundle: bundle!))))),
                  ]),
                  // v2.33.2: Send to crew sends exactly what's ticked here
                  if (widget.target.kind != 'full') TextButton.icon(key: const Key('share_crew'), icon: const Icon(Icons.groups, size: 18), label: const Text('Send to team'), onPressed: busy || bundle == null ? null : () {
                    final b = bundle!;
                    final n = b.counts.values.fold<int>(0, (a, x) => a + x);
                    sendToCrew(c, CrewPayload(kind: b.vault.isNotEmpty ? 'vault' : 'bundle', name: widget.target.title, detail: '$n item${n == 1 ? '' : 's'} · ${sectionLabel[b.section] ?? b.section}', pack: () => packBundleZip(widget.target, opts: opts)));
                  }),
                ]))),
        body: ListView(padding: const EdgeInsets.only(bottom: Space.xl), children: [
          HeroHeader(eyebrow: widget.backup ? 'Back up' : 'Share & backup', title: widget.target.title, subtitle: '.blackbook file (PIN-protected by default). Keep it in the app, save it, share it or send it to a nearby phone (no internet).', icon: Icons.share, color: _col, stats: [
            for (final e in (p?.counts ?? const <String, int>{}).entries.take(4)) HeroStat(countLabel(e.value, e.key), value: e.value),
          ]),
          if (busy && bundle == null) const Padding(padding: EdgeInsets.all(Space.xl), child: Center(child: CircularProgressIndicator())),
          if (bundle != null) Padding(padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, 0), child: Row(children: [ScopeBadge(bundle)])),
          if (p != null) ...[
            SectionCard(icon: Icons.inventory, title: 'What\'s included', accent: _col, children: [
              Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.xs), child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (final e in (allCounts.isEmpty ? p.counts : allCounts).entries)
                  () {
                    final now = p.counts[e.key] ?? 0, can = (catalog[e.key] ?? const []).isNotEmpty;
                    final txt = now == e.value ? '${e.value} ${countLabel(e.value, e.key)}' : '$now of ${e.value} ${countLabel(e.value, e.key)}';
                    return ActionChip(
                        key: Key('inc_${e.key}'),
                        label: Text(txt, style: TextStyle(decoration: now == 0 ? TextDecoration.lineThrough : null, fontWeight: FontWeight.w600)),
                        avatar: can ? Icon(now == e.value ? Icons.check_circle_outline : Icons.remove_circle_outline, size: 16, color: _col) : null,
                        side: BorderSide(color: _col.withValues(alpha: now == 0 ? .3 : .8)),
                        onPressed: can && !busy ? () => pickItems(c, e.key) : null);
                  }(),
              ])),
              Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s), child: Text('Tap a chip to choose what goes.', style: Theme.of(c).textTheme.bodySmall)),
              if (p.machines.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s), child: Text('Machines: ${p.machines.take(8).join(', ')}${p.machines.length > 8 ? '…' : ''}', key: const Key('inc_machine_list'), style: const TextStyle(fontSize: 13))),
              if (p.linked.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.m), child: Text('Also linked, not in this file: ${p.linked.take(6).join(', ')}${p.linked.length > 6 ? ' +${p.linked.length - 6} more' : ''}', key: const Key('inc_linked'), style: Theme.of(c).textTheme.bodySmall)),
            ]),
            SectionCard(icon: Icons.attach_file, title: busy ? 'Attachments · packing…' : 'Attachments · ${fmtSizeShare(_bytes)} total', accent: AppColors.section['Photos'], children: [
              tog('Photos', Icons.photo, opts.photos, (v) => opts.photos = v),
              tog('Videos', Icons.videocam, opts.videos, (v) => opts.videos = v),
              tog('Voice notes', Icons.mic, opts.voice, (v) => opts.voice = v),
              tog('Documents', Icons.picture_as_pdf, opts.docs, (v) => opts.docs = v),
            ]),
            if (widget.target.vault.isNotEmpty) const Banner2('Vault logins are included. They arrive encrypted in the other phone\'s vault.', icon: Icons.key, color: AppColors.vault),
            const Padding(padding: EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, 0), child: Text('Keep in app: listed in Me › Storage & backups › Backups. Save to phone: Downloads/Black Book or a folder you pick. Share via file: email, messages or Drive. Import any of them with Import .blackbook file (Me, Backups or the section\'s ⋯ menu).', style: TextStyle(fontSize: 12))),
          ],
        ]));
  }
}

String countLabel(int n, String k) => n == 1 ? (k.endsWith('ies') ? '${k.substring(0, k.length - 3)}y' : k.endsWith('s') ? k.substring(0, k.length - 1) : k) : k;

String fmtSizeShare(int b) => fmtBytes(b);

/// v2.8: the result of the protection step. [pin] null = saved unprotected.
class Protection {
  final String? pin;
  /// v2.10: [pin] is a passphrase (mode 3, 600k-round KDF).
  final bool strong;
  const Protection(this.pin, {this.strong = false});
  bool get on => pin != null;
}

/// 'Protect with PIN' (on by default) + PIN. Off → a MINI warning that anyone with the file can read it.
/// [logins] = vault logins in the file: they are LEFT OUT when unprotected (never written in the clear).
Future<Protection?> askProtection(BuildContext c, String title, {int logins = 0, bool startOn = true}) async {
  // v2.32: a file with vault logins needs a passphrase (a PIN alone is too few guesses for logins)
  var on = startOn, strong = logins > 0;
  final a = TextEditingController(), b = TextEditingController();
  final r = await showAppSheet<String>(
      context: c,
      title: title,
      builder: (x) => StatefulBuilder(builder: (x, set) {
            final ok = !on || (a.text.length >= (strong ? minPassphrase : minPin) && a.text == b.text);
            return SingleChildScrollView(child: Padding(
                padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SwitchListTile(
                      key: const Key('protect_pin'),
                      contentPadding: EdgeInsets.zero,
                      secondary: Icon(on ? Icons.lock : Icons.lock_open, color: on ? AppColors.ok : AppColors.danger),
                      title: const Text('Protect with PIN'),
                      subtitle: Text(on ? 'Encrypted. The PIN is needed to open it.' : 'Not encrypted. Anyone with the file can read it.'),
                      value: on,
                      onChanged: (v) => set(() => on = v)),
                  if (on) ...[
                    // v2.10: PIN (quick) or passphrase (much stronger: letters + 600k-round key derivation)
                    SegmentedButton<bool>(
                        key: const Key('protect_kind'),
                        segments: [ButtonSegment(value: false, enabled: logins == 0, label: const Text('PIN'), icon: const Icon(Icons.pin)), const ButtonSegment(value: true, label: Text('Passphrase'), icon: Icon(Icons.password))],
                        selected: {strong},
                        onSelectionChanged: (v) => set(() { strong = v.first; a.clear(); b.clear(); })),
                    if (logins > 0) Padding(padding: const EdgeInsets.only(top: Space.xs), child: Text('Vault logins are included, so this file needs a passphrase.', key: const Key('vault_needs_pass'), style: Theme.of(x).textTheme.bodySmall)),
                    const SizedBox(height: Space.s),
                    if (strong) ...[
                      TextField(key: const Key('pass1'), controller: a, autofocus: true, obscureText: true, decoration: const InputDecoration(labelText: 'Passphrase (10+ characters)', helperText: 'e.g. four random words. Much harder to guess than a PIN.'), onChanged: (_) => set(() {})),
                      TextField(key: const Key('pass2'), controller: b, obscureText: true, decoration: const InputDecoration(labelText: 'Repeat passphrase'), onChanged: (_) => set(() {})),
                    ] else ...[
                    TextField(key: const Key('pin1'), controller: a, autofocus: true, keyboardType: TextInputType.number, obscureText: true, maxLength: 8, inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: const InputDecoration(labelText: 'PIN (6–8 digits)'), onChanged: (_) => set(() {})),
                    TextField(key: const Key('pin2'), controller: b, keyboardType: TextInputType.number, obscureText: true, maxLength: 8, inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: const InputDecoration(labelText: 'Repeat PIN'), onChanged: (_) => set(() {})),
                    ],
                    Text('Tell the other person the ${strong ? 'passphrase' : 'PIN'} separately (not in the same message as the file).', style: const TextStyle(fontSize: 12)),
                  ] else if (logins > 0)
                    Banner2('$logins vault login${logins == 1 ? '' : 's'} will be LEFT OUT. Logins are only ever saved in a PIN-protected file. Turn protection on to include them.', key: const Key('vault_left_out'), icon: Icons.key_off, color: AppColors.danger),
                  const SizedBox(height: Space.m),
                  PrimaryButton(on ? 'Continue' : 'Continue without PIN', key: const Key('protect_ok'), icon: on ? Icons.lock : Icons.lock_open, onPressed: ok ? () => Navigator.pop(x, on ? '${strong ? 'P' : 'N'}${a.text}' : '') : null),
                ])));
          }));
  if (r == null || !c.mounted) return null;
  if (r.isNotEmpty) return Protection(r.substring(1), strong: r.startsWith('P'));
  return await warnUnprotected(c, logins) ? const Protection(null) : null;
}

/// MINI warning before writing a file without a PIN.
Future<bool> warnUnprotected(BuildContext c, int logins) async {
  final sure = await showAppSheet<bool>(
      context: c,
      title: 'Save without a PIN?',
      builder: (x) => Padding(
          key: const Key('unprotected_warning'),
          padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Row(children: [Icon(Icons.warning_amber, color: AppColors.danger), SizedBox(width: Space.s), Expanded(child: Text('Anyone with this file can open and read everything in it: jobs, notes, photos, videos and documents.', style: TextStyle(fontWeight: FontWeight.w600)))]),
            if (logins > 0) Padding(padding: const EdgeInsets.only(top: Space.s), child: Text('Vault logins ($logins) are left out.', style: const TextStyle(fontSize: 13))),
            const SizedBox(height: Space.m),
            Row(children: [
              Expanded(child: SecondaryButton('Back', icon: Icons.arrow_back, onPressed: () => Navigator.pop(x, false))),
              const SizedBox(width: Space.s),
              Expanded(child: PrimaryButton('Save unprotected', key: const Key('unprotected_ok'), icon: Icons.lock_open, onPressed: () => Navigator.pop(x, true))),
            ]),
          ])));
  return sure == true;
}

Future<String?> askPin(BuildContext c, String title, {bool confirmIt = false, bool passphrase = false}) {
  if (passphrase) return askPassphrase(c, title.replaceAll('PIN', 'passphrase'));
  final a = TextEditingController(), b = TextEditingController();
  return showPanelDialog<String>(
      context: c,
      builder: (d) => StatefulBuilder(
          builder: (d, set) => PanelDialog(
                  title: Text(title),
                  content: Column(mainAxisSize: MainAxisSize.min, children: [
                    TextField(key: const Key('pin1'), controller: a, autofocus: true, keyboardType: TextInputType.number, obscureText: true, maxLength: 8, inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: const InputDecoration(labelText: 'PIN (6–8 digits)'), onChanged: (_) => set(() {})),
                    if (confirmIt) TextField(key: const Key('pin2'), controller: b, keyboardType: TextInputType.number, obscureText: true, maxLength: 8, inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: const InputDecoration(labelText: 'Repeat PIN'), onChanged: (_) => set(() {})),
                    if (confirmIt) const Text('Tell the other person the PIN separately (not in the same message as the file).', style: TextStyle(fontSize: 12)),
                  ]),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
                    FilledButton(key: const Key('pin_ok'), onPressed: a.text.length >= 4 && (!confirmIt || a.text == b.text) ? () => Navigator.pop(d, a.text) : null, child: const Text('OK')),
                  ])));
}

Future<bool> _nearbyPermissions(BuildContext c) async {
  if (kIsWeb) return false;
  final res = await [Permission.location, Permission.bluetoothScan, Permission.bluetoothAdvertise, Permission.bluetoothConnect, Permission.nearbyWifiDevices].request();
  final ok = res.values.every((s) => s.isGranted || s.isLimited || s == PermissionStatus.restricted) || (res[Permission.bluetoothConnect]?.isGranted == true && res[Permission.nearbyWifiDevices]?.isGranted == true);
  if (!ok && c.mounted) ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('Nearby sharing needs Bluetooth, Nearby devices and Location permissions')));
  return ok;
}

/// Both phones show the same 4 digits; each user confirms.
Future<bool> confirmCode(BuildContext c, String name, String code, {bool incoming = false}) async =>
    await showPanelDialog<bool>(
        context: c,
        barrierDismissible: false,
        builder: (d) => PanelDialog(
                icon: Icon(Icons.verified_user, color: _col, size: 36),
                title: Text(incoming ? '$name wants to send you something' : 'Pair with $name'),
                content: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('Check the other phone shows the same code:'),
                  const SizedBox(height: Space.m),
                  Text(code.split('').join(' '), key: const Key('pair_code'), style: TextStyle(fontSize: 44, fontWeight: FontWeight.w900, letterSpacing: 6, color: _col, fontFeatures: AppText.tabular)),
                ]),
                actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Codes differ')), FilledButton(key: const Key('pair_ok'), onPressed: () => Navigator.pop(d, true), child: const Text('Codes match'))])) ==
    true;

String get _me => 'Black Book ${DateTime.now().millisecondsSinceEpoch % 1000}';

class NearbySendScreen extends StatefulWidget {
  final Bundle bundle;
  final File? file;
  final bool demo;
  const NearbySendScreen({super.key, required this.bundle, this.file, this.demo = false});
  @override
  State<NearbySendScreen> createState() => _SendState();
}

class _SendState extends State<NearbySendScreen> {
  final found = <String, String>{};
  String status = 'Looking for phones on the Receive screen…';
  double? progress;
  bool done = false;
  String? sendFile;
  final _peer = Completer<Uint8List>();
  String _token = '';

  @override
  void initState() {
    super.initState();
    if (widget.demo) {
      found['demo'] = 'Engineer 2 · Galaxy S24';
      WidgetsBinding.instance.addPostFrameCallback((_) => confirmCode(context, 'Engineer 2 · Galaxy S24', '4817'));
    } else {
      _start();
    }
  }

  Future<void> _start() async {
    if (kIsWeb) { setState(() => status = 'Nearby sharing works on the phone. On the web preview use "Share via file".'); return; }
    if (!await _nearbyPermissions(context)) { setState(() => status = 'Permissions needed'); return; }
    try {
      await Nearby().startDiscovery(_me, Strategy.P2P_POINT_TO_POINT, serviceId: _service,
          onEndpointFound: (id, name, _) => setState(() => found[id] = name), onEndpointLost: (id) => setState(() => found.remove(id)));
    } catch (e) {
      setState(() => status = 'Couldn\'t start Bluetooth discovery. Is Bluetooth on?');
    }
  }

  Future<void> _connect(String id) async {
    setState(() => status = 'Connecting to ${found[id]}…');
    try {
      await Nearby().requestConnection(_me, id,
          onConnectionInitiated: (eid, info) async {
            final ok = await confirmCode(context, info.endpointName, pairCode(info.authenticationToken));
            if (!ok) { await Nearby().rejectConnection(eid); setState(() => status = 'Pairing cancelled'); return; }
            _token = info.authenticationToken;
            await Nearby().acceptConnection(eid, onPayLoadRecieved: (_, p) { final pub = p.type == PayloadType.BYTES && p.bytes != null ? NearbyKx.parse(p.bytes!) : null; if (pub != null && !_peer.isCompleted) _peer.complete(pub); }, onPayloadTransferUpdate: (_, u) {
              if (u.totalBytes > 0 && u.totalBytes > 100) setState(() => progress = u.bytesTransferred / u.totalBytes);
              if (u.status == PayloadStatus.SUCCESS && u.totalBytes > 100) setState(() { done = true; status = 'Sent. Waiting for the other phone to accept.'; });
              if (u.status == PayloadStatus.FAILURE) setState(() => status = 'Transfer failed. Try again.');
            });
          },
          onConnectionResult: (eid, s) async {
            if (s != Status.CONNECTED) { setState(() => status = 'Not connected (${s.name.toLowerCase()})'); return; }
            setState(() => status = 'Paired. Encrypting and sending…');
            final kx = await NearbyKx.start();
            final Uint8List peer;
            try { peer = await _peer.future.timeout(const Duration(seconds: 15)); } catch (_) { setState(() => status = 'The other phone needs Black Book 2.32 or newer'); return; }
            await Nearby().sendBytesPayload(eid, kx.hello());
            final key = await kx.key(peer, sender: true, code: _token);
            final out = File('${(await getTemporaryDirectory()).path}/send_${DateTime.now().millisecondsSinceEpoch}.blackbook');
            File zip;
            var base = 0;
            var owned = false;
            if (widget.file != null) {
              final peek = await peekProtection(widget.file!);
              final pin = peek.$2 && mounted ? await askPin(context, 'Backup PIN', passphrase: peek.$3) : null;
              if (peek.$2 && pin == null) { setState(() => status = 'PIN needed to send this backup'); return; }
              final opened = await openSealedToZip(widget.file!, pin: pin);
              zip = opened.zip; base = opened.base; owned = opened.owned;
            } else {
              zip = File('${(await getTemporaryDirectory()).path}/z_${DateTime.now().millisecondsSinceEpoch}.zip');
              owned = true;
              await writeBundleZip(widget.bundle, zip);
            }
            try {
              await sealZipFile(zip, out, sessionKey: key, base: base);
            } finally {
              if (owned) { try { await zip.delete(); } catch (_) {} }
            }
            sendFile = out.path;
            await Nearby().sendFilePayload(eid, out.path);
          },
          onDisconnected: (_) { if (!done) setState(() => status = 'Disconnected'); });
    } catch (e) {
      setState(() => status = 'Couldn\'t connect. Keep both phones close and try again.');
    }
  }

  @override
  void dispose() {
    if (!kIsWeb && !widget.demo) { Nearby().stopDiscovery(); Nearby().stopAllEndpoints(); }
    if (sendFile != null) vio.remove(sendFile!);
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => Scaffold(
      appBar: bar('Send to a nearby phone'),
      body: ListView(children: [
        HeroHeader(eyebrow: 'Nearby · no internet', title: widget.bundle.title, subtitle: status, icon: Icons.phonelink_ring, color: _col, bottom: progress == null ? null : LinearProgressIndicator(value: progress, minHeight: 6, color: Colors.white, backgroundColor: Colors.black26)),
        const SectionLabel('Phones nearby', icon: Icons.radar),
        if (found.isEmpty) const EmptyState('On the other phone open Me › Receive from a phone', icon: Icons.bluetooth_searching),
        for (final e in found.entries) ListCard(key: Key('ep_${e.key}'), icon: Icons.smartphone, color: _col, title: e.value, subtitle: 'Tap to pair', onTap: done ? null : () => _connect(e.key)),
        if (done) const Banner2('Sent. The other phone sees a preview and taps Accept.', icon: Icons.check_circle, color: AppColors.ok),
      ]));
}

class ReceiveScreen extends StatefulWidget {
  const ReceiveScreen({super.key});
  @override
  State<ReceiveScreen> createState() => _ReceiveState();
}

class _ReceiveState extends State<ReceiveScreen> {
  String status = 'Starting…';
  double? progress;
  Uint8List? key;
  NearbyKx? _kx;
  final files = <int, String>{};

  @override
  void initState() { super.initState(); _start(); }

  Future<void> _start() async {
    if (kIsWeb) { setState(() => status = 'Nearby receiving works on the phone. Use Import .blackbook file on the web preview.'); return; }
    if (!await _nearbyPermissions(context)) { setState(() => status = 'Permissions needed'); return; }
    try {
      await Nearby().startAdvertising(_me, Strategy.P2P_POINT_TO_POINT, serviceId: _service,
          onConnectionInitiated: (id, info) async {
            final ok = await confirmCode(context, info.endpointName, pairCode(info.authenticationToken), incoming: true);
            if (!ok) { await Nearby().rejectConnection(id); return; }
            final token = info.authenticationToken;
            _kx = await NearbyKx.start();
            await Nearby().acceptConnection(id, onPayLoadRecieved: (_, p) async {
              final pub = p.type == PayloadType.BYTES && p.bytes != null ? NearbyKx.parse(p.bytes!) : null;
              if (pub != null && _kx != null) key = await _kx!.key(pub, sender: false, code: token);
              if (p.type == PayloadType.FILE && p.uri != null) files[p.id] = p.uri!;
            }, onPayloadTransferUpdate: (_, u) async {
              if (files.containsKey(u.id) && u.totalBytes > 0) setState(() { progress = u.bytesTransferred / u.totalBytes; status = 'Receiving…'; });
              if (u.status == PayloadStatus.SUCCESS && files.containsKey(u.id)) await _received(files.remove(u.id)!);
            });
          },
          onConnectionResult: (eid, s) async {
            setState(() => status = s == Status.CONNECTED ? 'Paired. Waiting for the file…' : 'Not connected');
            if (s == Status.CONNECTED && _kx != null) await Nearby().sendBytesPayload(eid, _kx!.hello());
          },
          onDisconnected: (_) {});
      setState(() => status = 'Visible to nearby phones. On the other phone tap Share › Nearby phone.');
    } catch (_) {
      setState(() => status = 'Couldn\'t start. Is Bluetooth on?');
    }
  }

  Future<void> _received(String uri) async {
    try {
      final dst = '${(await getTemporaryDirectory()).path}/recv_${DateTime.now().millisecondsSinceEpoch}.blackbook';
      await Nearby().copyFileAndDeleteOriginal(uri, dst);
      final b = await openBundleFile(File(dst), sessionKey: key);
      if (!mounted) return;
      Nearby().stopAllEndpoints();
      await Navigator.push(context, MaterialPageRoute(builder: (_) => PreviewScreen(bundle: b)));
    } catch (e) {
      setState(() => status = backupError(e, action: 'open the file'));
    }
  }

  @override
  void dispose() { if (!kIsWeb) { Nearby().stopAdvertising(); Nearby().stopAllEndpoints(); } super.dispose(); }

  @override
  Widget build(BuildContext c) => Scaffold(
      appBar: bar('Receive from a phone'),
      body: ListView(children: [
        HeroHeader(eyebrow: 'Nearby · no internet', title: 'Ready to receive', subtitle: status, icon: Icons.download_for_offline, color: _col, bottom: progress == null ? null : LinearProgressIndicator(value: progress, minHeight: 6, color: Colors.white, backgroundColor: Colors.black26)),
        const Padding(padding: EdgeInsets.all(Space.l), child: Text('Keep this screen open. When the other phone pairs, both show the same 4-digit code. You\'ll see a preview before anything is saved.')),
        Padding(padding: const EdgeInsets.symmetric(horizontal: Space.l), child: SecondaryButton('Import a .blackbook file instead', icon: Icons.file_open, onPressed: () => importFixitFile(c))),
      ]));
}

/// Test mode on one phone: pick a .blackbook, enter its PIN, then the same preview / accept / merge.
Future<void> importFixitFile(BuildContext c) async {
  File? file;
  try {
    final r = await FilePicker.pickFiles(dialogTitle: 'Import .blackbook file', type: FileType.any);
    if (r.isEmpty) return;
    final f = r.first;
    if (f.path != null && f.path!.isNotEmpty) {
      file = File(f.path!);
    } else {
      return;
    }
  } catch (e) {
    if (c.mounted) snack(c, backupError(e, action: 'open the file'));
    return;
  }
  if (!c.mounted) return;
  try {
    final peek = await peekProtection(file);
    final pin = peek.$2 ? await askPin(c, 'Enter the file PIN', passphrase: peek.$3) : null;
    if (peek.$2 && pin == null) return;
    final b = await openBundleFile(file, pin: pin);
    if (c.mounted) await Navigator.push(c, MaterialPageRoute(builder: (_) => PreviewScreen(bundle: b)));
  } on FormatException catch (e) {
    if (c.mounted) snack(c, backupError(e, action: 'open the file'));
  } catch (e) {
    if (c.mounted) snack(c, backupError(e, action: 'open the file'));
  }
}

/// Import with level recognition: scope badge, fit check for the section you're in, Merge (default) or Replace.
class PreviewScreen extends StatefulWidget {
  final Bundle bundle;
  /// The section the user is importing from (e.g. 'parts'); null = from Me / Backups.
  final String? here;
  const PreviewScreen({super.key, required this.bundle, this.here});
  @override
  State<PreviewScreen> createState() => _PreviewState();
}

class _PreviewState extends State<PreviewScreen> {
  Bundle get bundle => widget.bundle;
  /// v2.38.6: Replace / Merge hand the open bundle to the next screen, which closes it. Closing it here as well (when this screen is
  /// replaced) shut the zip the import was about to read ("File closed"), so every restore from a streamed file failed at Import.
  bool _handedOn = false;
  @override
  void dispose() {
    if (!_handedOn) unawaited(bundle.close());
    pick.removeListener(_picked);
    pick.dispose();
    super.dispose();
  }
  late bool replace = bundle.full;
  bool anyway = false;
  late final RestorePick pick = RestorePick(widget.bundle);
  @override
  void initState() {
    super.initState();
    pick.addListener(_picked);
  }
  void _picked() { if (mounted) setState(() {}); }
  /// v2.39.3: a partial selection of a section / group share is merged in, never a replace (a Full backup stays a replace of just the ticked categories).
  bool get _replace => replace && (bundle.full || pick.isAll);
  String get _actionLabel => pick.isAll ? (_replace ? 'Replace' : 'Merge in') : '${bundle.full ? 'Restore' : 'Merge'} ${pick.count} of ${pick.total}';

  String get _replaceText => switch (bundle.scope) {
        'app' => 'Full restore: everything on this phone is replaced by this backup (jobs, parts, machines, projects, documents, shift, settings, inbox).',
        'section' => 'Replace all ${sectionLabel[bundle.section]} on this phone with the ${bundle.counts[bundle.section] ?? 0} in this file.',
        _ => bundle.section == 'parts' ? 'Replace the parts in this category with the ones in the file.' : 'Replace matching items inside this group; nothing outside it is touched.',
      };

  Future<void> _go(BuildContext c) async {
    // v2.39.3: only the ticked categories are imported (the original bundle when everything is ticked).
    final b = pick.result;
    final replace = _replace, part = !pick.isAll;
    // the vault passcode is only asked for when the vault is ticked
    if (b.vault.isNotEmpty && !await ensureVault(c)) return;
    if (!c.mounted) return;
    if (replace) {
      final text = part ? 'Replaces only what is ticked (${pick.names}) with the backup\'s copy. Everything else on this phone stays as it is.' : _replaceText;
      final ok = await showPanelDialog<bool>(context: c, builder: (d) => PanelDialog(title: Text(part ? 'Restore ${pick.count} of ${pick.total}?' : bundle.full ? 'Replace everything on this phone?' : 'Replace ${sectionLabel[bundle.section]}?'), content: Text(text), actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(part ? 'Restore' : 'Replace'))]));
      if (ok != true || !c.mounted) return;
    }
    // v2.39: a sealed vault in a Full transfer needs the passcode of the phone that sent it (retry, or skip the vault)
    if (b.full && replace && b.json['vaultSealed'] is Map) {
      final r = await askVaultPasscode(c, b);
      if (r == null || !c.mounted) return;
    }
    // v2.38.6: a full restore has nothing to match or merge (no duplicates, no machine matching), so it goes straight to the import
    _handedOn = true;
    if (b.full && replace) { await Navigator.pushReplacement(c, MaterialPageRoute(builder: (_) => ImportRunScreen(bundle: b))); return; }
    await Navigator.pushReplacement(c, MaterialPageRoute(builder: (_) => MergeScreen(bundle: b, replace: replace)));
  }

  @override
  Widget build(BuildContext c) {
    final p = previewOf(bundle);
    final miss = widget.here == null ? null : sectionMismatch(bundle, widget.here!);
    final blocked = miss != null && !anyway;
    final m = bundle.manifest;
    return Scaffold(
        appBar: bar('Import'),
        bottomNavigationBar: SafeArea(
            child: Padding(
                padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.m),
                child: Row(children: [
                  Expanded(flex: 2, child: SecondaryButton('Cancel', key: const Key('cancel_share'), icon: Icons.close, onPressed: () => Navigator.pop(c))),
                  const SizedBox(width: Space.s),
                  Expanded(flex: 3, child: PrimaryButton(_actionLabel, key: const Key('accept_share'), icon: _replace ? Icons.swap_horiz : Icons.call_merge, onPressed: blocked || pick.isNone ? null : () => _go(c))),
                ]))),
        body: ListView(key: const Key('import_scope'), padding: const EdgeInsets.only(bottom: Space.xl), children: [
          HeroHeader(eyebrow: 'From ${m['device'] ?? bundle.json['from'] ?? 'another phone'}${m['appVersion'] != null ? ' · v${m['appVersion']}' : ''}', title: p.title, subtitle: 'Nothing is saved until you tap $_actionLabel', icon: Icons.move_to_inbox, color: _col, stats: [for (final e in p.counts.entries.take(4)) HeroStat(countLabel(e.value, e.key), value: e.value)]),
          Padding(padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.s), child: Row(children: [ScopeBadge(bundle), if (bundle.legacy) ...[const SizedBox(width: 8), const AppChip('older file', icon: Icons.history)]])),
          if (miss != null)
            SectionCard(icon: Icons.warning_amber, title: 'Different section', accent: AppColors.warn, children: [
              Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s), child: Text('$miss It will be imported into ${sectionLabel[bundle.section] ?? 'the right sections'}.')),
              if (!anyway) Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.m), child: SecondaryButton('Import anyway into ${sectionLabel[bundle.section] ?? 'its section'}', key: const Key('import_anyway'), icon: Icons.drive_file_move, onPressed: () => setState(() => anyway = true))),
            ]),
          SectionCard(icon: Icons.tune, title: 'How to import', accent: _col, children: [
            RadioGroup<bool>(groupValue: _replace, onChanged: (v) => setState(() => replace = v!), child: Column(children: [
            RadioListTile<bool>(key: const Key('mode_merge'), value: false, enabled: !bundle.full, title: const Text('Merge into current'), subtitle: Text(bundle.full ? 'Not available for a full backup' : 'Adds new items. For duplicates choose Keep both / Replace / Merge (or apply to all).')),
            RadioListTile<bool>(key: const Key('mode_replace'), value: true, enabled: canReplace(bundle) && (bundle.full || pick.isAll), title: Text(bundle.full ? 'Full restore' : 'Replace'), subtitle: Text(!(bundle.full || pick.isAll) && canReplace(bundle) ? 'Replace needs everything ticked. With a partial selection the ticked items are merged in.' : canReplace(bundle) ? _replaceText : 'Not available for a single item. Use Replace on the duplicate instead.')),
            ])),
          ]),
          SectionCard(icon: Icons.inventory, title: 'Contents', accent: _col, children: [
            RestorePicker(pick: pick, color: _col),
            if (bundle.manifest['media'] is Map) ListTile(key: const Key('import_media_size'), dense: true, leading: Icon(Icons.attach_file, color: _col), title: const Text('Attachments size'), trailing: Text(fmtBytes((bundle.manifest['media'] as Map).values.fold<int>(0, (a, v) => a + ((v as List)[1] as int))), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
          ]),
          if (p.machines.isNotEmpty) SectionCard(icon: Icons.precision_manufacturing, title: 'Linked machines', accent: AppColors.assets, children: [Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.m), child: Wrap(spacing: 6, runSpacing: 6, children: [for (final n in p.machines.take(12)) AppChip(n, icon: Icons.precision_manufacturing, color: AppColors.assets)]))]),
          if (bundle.vault.isNotEmpty) const Banner2('Includes vault logins. Your vault must be unlocked; they are saved encrypted.', icon: Icons.key, color: AppColors.vault),
        ]));
  }

}

class MergeScreen extends StatefulWidget {
  final Bundle bundle;
  final bool replace;
  const MergeScreen({super.key, required this.bundle, this.replace = false});
  @override
  State<MergeScreen> createState() => _MergeState();
}

class _MergeState extends State<MergeScreen> {
  late final conflicts = widget.bundle.full || widget.replace ? <Conflict>[] : conflictsOf(widget.bundle);
  late final decisions = {for (final k in conflicts) k.id: Dup.keepBoth};
  late final machines = matchMachines(widget.bundle);
  String? groupParent;
  bool busy = false;
  final _touched = <String>{};
  @override
  void dispose() {
    unawaited(widget.bundle.close()); // v2.38.6: this screen owns the bundle once Preview hands it on
    super.dispose();
  }
  Widget _machineTile(BuildContext c, MapEntry<String, String?> e) =>
                ListTile(
                    key: Key('mm_${e.key}'),
                    leading: Icon(e.value == null ? Icons.help_outline : Icons.check_circle, color: e.value == null ? AppColors.warn : AppColors.ok),
                    title: Text(widget.bundle.refAssets[e.key] ?? e.key),
                    subtitle: Text(e.value == null ? 'Not found on this phone · tap to choose' : e.value == '' ? 'No machine' : '→ ${assets.where((a) => a.id == e.value).map((a) => a.name).firstOrNull ?? e.value}'),
                    trailing: const Icon(Icons.edit),
                    onTap: () async {
                      final id = await pickMachine(c, initial: e.value, title: 'Match "${widget.bundle.refAssets[e.key]}"');
                      if (id != null) setState(() { machines[e.key] = id; _touched.add(e.key); });
                    });
  bool get needsPlace => !widget.bundle.full && (widget.bundle.assetsJ.isNotEmpty || widget.bundle.groups.isNotEmpty);

  Future<void> _import(BuildContext c) async {
    setState(() => busy = true);
    try {
      final hasGroups = widget.bundle.groups.isNotEmpty;
      final r = await applyBundleSafely(widget.bundle,
          decisions: decisions, machineMap: {for (final e in machines.entries) e.key: e.value ?? ''}, groupParent: hasGroups ? groupParent : null, assetGroup: hasGroups ? null : groupParent, replace: widget.replace);
      if (!c.mounted) return;
      Navigator.pop(c);
      Navigator.push(c, MaterialPageRoute(builder: (_) => RestoreSummaryScreen(full: widget.bundle.full, result: r)));
    } catch (e) {
      if (!mounted) return;
      setState(() => busy = false);
      if (c.mounted) {
        ScaffoldMessenger.of(c).showSnackBar(SnackBar(
          duration: const Duration(seconds: 10),
          content: Text('${importFailureMessage(e)} ${importFailureReason(e)}'),
          action: SnackBarAction(label: 'Share log', onPressed: () => exportAppLog(c))));
      }
    }
  }

  @override
  Widget build(BuildContext c) {
    final unresolved = machines.entries.where((e) => e.value == null).length;
    return Scaffold(
        appBar: bar('Import'),
        bottomNavigationBar: SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.m), child: PrimaryButton(busy ? 'Importing…' : 'Import now', key: const Key('merge_import'), icon: Icons.download_done, onPressed: busy ? null : () => _import(c)))),
        body: ListView(padding: const EdgeInsets.only(bottom: Space.xl), children: [
          HeroHeader(eyebrow: 'Import · ${widget.bundle.title}', title: 'Where should it go?', subtitle: conflicts.isEmpty ? 'No duplicates found' : '${conflicts.length} item${conflicts.length == 1 ? '' : 's'} already on this phone', icon: Icons.merge_type, color: _col, stats: [HeroStat('duplicates', value: conflicts.length), HeroStat('machines to match', value: unresolved)]),
          if (needsPlace)
            SectionCard(icon: Icons.folder_open, title: 'Put new machines and groups in', accent: AppColors.section['Manuals & documents'], children: [
              ListTile(
                  key: const Key('merge_place'),
                  leading: const Icon(Icons.account_tree),
                  title: Text(groupParent == null ? 'Top level' : TreeStore.i.byId(groupParent!)?.name ?? 'Top level'),
                  subtitle: const Text('Machines that already exist stay where they are'),
                  trailing: const Icon(Icons.edit),
                  onTap: () async {
                    final g = await pickGroup(c, title: 'Put the import in…');
                    if (g != null) setState(() => groupParent = g.isEmpty ? null : g);
                  }),
            ]),
          if (conflicts.isNotEmpty)
            SectionCard(icon: Icons.content_copy, title: 'Already on this phone', accent: AppColors.warn, action: PopupMenuButton<Dup>(
                tooltip: 'Apply to all',
                icon: const Icon(Icons.done_all),
                onSelected: (d) => setState(() { for (final k in conflicts) { decisions[k.id] = d; } }),
                itemBuilder: (_) => [for (final d in Dup.values) PopupMenuItem(value: d, child: Text('All: ${_dupLabel(d)}'))]), children: [
              for (final k in conflicts)
                Padding(
                    padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.s),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${k.type[0].toUpperCase()}${k.type.substring(1)} · ${k.label}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      SegmentedButton<Dup>(
                          key: Key('dup_${k.id}'),
                          showSelectedIcon: false,
                          segments: [for (final d in Dup.values) ButtonSegment(value: d, label: Text(_dupLabel(d)))],
                          selected: {decisions[k.id]!},
                          onSelectionChanged: (s) => setState(() => decisions[k.id] = s.first)),
                    ])),
              const Padding(padding: EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s), child: Text('Keep both adds a copy · Replace overwrites yours · Merge combines steps, photos, notes and links', style: TextStyle(fontSize: 12))),
            ]),
          if (machines.isNotEmpty)
            SectionCard(icon: Icons.precision_manufacturing, title: 'Machines', accent: AppColors.assets, children: [
              for (final e in machines.entries.where((e) => e.value == null || e.value == '' || _touched.contains(e.key))) _machineTile(c, e),
              if (machines.values.where((v) => v != null && v != '').length > _touched.length)
                ExpansionTile(
                    leading: const Icon(Icons.check_circle, color: AppColors.ok),
                    title: Text('${machines.entries.where((e) => e.value != null && e.value != '' && !_touched.contains(e.key)).length} matched automatically'),
                    subtitle: const Text('By machine ID or name · tap to review'),
                    children: [for (final e in machines.entries.where((e) => e.value != null && e.value != '' && !_touched.contains(e.key))) _machineTile(c, e)]),
            ]),
        ]));
  }
}

String _dupLabel(Dup d) => switch (d) { Dup.keepBoth => 'Keep both', Dup.replace => 'Replace', Dup.merge => 'Merge' };


/// Shown after every import; for a full restore it lists live counts per category.
class RestoreSummaryScreen extends StatelessWidget {
  final bool full;
  final ImportResult result;
  const RestoreSummaryScreen({super.key, required this.full, required this.result});
  @override
  Widget build(BuildContext c) {
    final rows = full ? restoreCounts() : [for (final e in result.counts.entries) (e.key[0].toUpperCase() + e.key.substring(1), e.value, '')];
    return Scaffold(
        appBar: bar(full ? 'Restore complete' : 'Import complete'),
        bottomNavigationBar: SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.m), child: PrimaryButton('Done', key: const Key('restore_done'), icon: Icons.check, onPressed: () => Navigator.pop(c)))),
        body: ListView(key: const Key('restore_summary'), padding: const EdgeInsets.only(bottom: Space.xl), children: [
          HeroHeader(eyebrow: full ? 'Full restore' : 'Import', title: full ? 'Everything is back' : 'Imported', subtitle: full ? 'Check the counts match the phone you backed up' : 'Added to this phone', icon: Icons.task_alt, color: AppColors.ok, stats: [
            HeroStat('categories', value: rows.where((r) => r.$2 > 0).length),
            HeroStat('items', value: rows.fold<int>(0, (a, r) => a + r.$2)),
          ]),
          SectionCard(icon: Icons.fact_check, title: 'Restored', accent: AppColors.ok, children: [
            if (rows.isEmpty) const Padding(padding: EdgeInsets.all(Space.m), child: Text('Nothing new was imported.')),
            for (final r in rows)
              ListTile(dense: true, leading: Icon(r.$2 > 0 ? Icons.check_circle : Icons.remove_circle_outline, color: r.$2 > 0 ? AppColors.ok : null), title: Text(r.$1), subtitle: r.$3.isEmpty ? null : Text(r.$3), trailing: Text('${r.$2}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
          ]),
        ]));
  }
}


/// Scope badge for a .blackbook: APP / SECTION / GROUP / ITEM with the section and count.
class ScopeBadge extends StatelessWidget {
  final Bundle? bundle;
  final String? text;
  final String? scope;
  const ScopeBadge(this.bundle, {super.key, this.text, this.scope});
  static Color colorOf(String s) => switch (s) { 'app' => AppColors.health, 'section' => AppColors.parts, 'group' => AppColors.assets, _ => AppColors.sops };
  @override
  Widget build(BuildContext c) {
    final sc = scope ?? bundle!.scope;
    final col = colorOf(sc);
    return Flexible(child: Container(
        key: Key('scope_badge_$sc'),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: col.withValues(alpha: .16), borderRadius: BorderRadius.circular(6), border: Border.all(color: col.withValues(alpha: .6))),
        child: Text(text ?? bundle!.badge, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: col, fontWeight: FontWeight.w800, fontSize: 12, letterSpacing: .4))));
  }
}

/// v2.10: unlock a passphrase-protected (mode 3) file.
Future<String?> askPassphrase(BuildContext c, String title) {
  final a = TextEditingController();
  return showPanelDialog<String>(
      context: c,
      builder: (d) => StatefulBuilder(
          builder: (d, set) => PanelDialog(
                  title: Text(title),
                  content: TextField(key: const Key('pass1'), controller: a, autofocus: true, obscureText: true, decoration: const InputDecoration(labelText: 'Passphrase'), onChanged: (_) => set(() {})),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
                    FilledButton(key: const Key('pin_ok'), onPressed: a.text.isNotEmpty ? () => Navigator.pop(d, a.text) : null, child: const Text('Open')),
                  ])));
}

String importFailureMessage(Object e) => e is ImportRecoveryError
    ? 'Import failed and recovery could not finish. Keep the app open, free some storage, and restore a known good backup.'
    : 'Import failed. Your previous records were kept.';

/// v2.38.6: a full restore runs here (no merge or machine-matching step): what it is doing, then the summary, or why it failed
/// with Share log (the app debug log), Try again and Close.
class ImportRunScreen extends StatefulWidget {
  final Bundle bundle;
  const ImportRunScreen({super.key, required this.bundle});
  @override
  State<ImportRunScreen> createState() => _ImportRunState();
}

class _ImportRunState extends State<ImportRunScreen> {
  String phase = 'Starting';
  double? frac;
  Object? error;
  bool busy = true;

  @override
  void dispose() {
    unawaited(widget.bundle.close()); // v2.38.6: this screen owns the bundle once Preview hands it on
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  Future<void> _run() async {
    if (!mounted) return;
    setState(() { busy = true; error = null; phase = 'Starting'; frac = null; });
    try {
      final r = await applyBundleSafely(widget.bundle, replace: true, onPhase: (p, f) { if (mounted) setState(() { phase = p; frac = f; }); });
      if (!mounted) return;
      await Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => RestoreSummaryScreen(full: true, result: r)));
    } catch (e) {
      if (!mounted) return;
      setState(() { busy = false; error = e; });
    }
  }

  @override
  Widget build(BuildContext c) {
    final tt = Theme.of(c).textTheme;
    final b = widget.bundle;
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: bar('Import'),
        body: ListView(padding: const EdgeInsets.all(Space.l), children: [
          if (error == null) ...[
            Text('Restoring everything on this phone', style: tt.titleLarge),
            const SizedBox(height: Space.s),
            Text('Keep Black Book open. Nothing is lost if it fails: your current records are put back.', style: tt.bodyMedium),
            const SizedBox(height: Space.l),
            LinearProgressIndicator(key: const Key('import_run_bar'), value: frac),
            const SizedBox(height: Space.s),
            Text(phase, key: const Key('import_run_phase')),
            const SizedBox(height: Space.s),
            Text('${b.jobs.length} jobs · ${b.assetsJ.length} machines · ${b.mediaCount} attachments (${fmtBytes(b.mediaBytes)})', style: tt.bodySmall),
          ] else ...[
            Text(importFailureMessage(error!), key: const Key('import_run_error'), style: tt.titleMedium),
            const SizedBox(height: Space.s),
            Text(importFailureReason(error!), key: const Key('import_run_reason')),
            const SizedBox(height: Space.s),
            Text('Step: ${importPhase.isEmpty ? 'start' : importPhase}', style: tt.bodySmall),
            const SizedBox(height: Space.l),
            PrimaryButton('Share log', key: const Key('import_share_log'), icon: Icons.ios_share, onPressed: () => exportAppLog(c)),
            const SizedBox(height: Space.s),
            SecondaryButton('Try again', key: const Key('import_try_again'), icon: Icons.refresh, onPressed: _run),
            const SizedBox(height: Space.s),
            SecondaryButton('Close', key: const Key('import_close'), icon: Icons.close, onPressed: () => Navigator.pop(c)),
          ],
        ]),
      ),
    );
  }
}


/// v2.39: asks for the vault passcode of the phone that sent a Full transfer. true = the vault opens and will be restored,
/// false = skip the vault and restore the rest, null = cancelled. A wrong passcode lets the person try again.
Future<bool?> askVaultPasscode(BuildContext c, Bundle b) async {
  final blob = b.json['vaultSealed'] as Map;
  final n = blob['count'] ?? 0;
  final ctl = TextEditingController();
  var busy = false;
  String? err;
  final r = await showPanelDialog<String>(
      context: c,
      builder: (d) => StatefulBuilder(builder: (d, set) => PanelDialog(
          icon: const Icon(Icons.lock, color: AppColors.vault),
          title: const Text('Vault passcode'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('This backup has $n vault login${n == 1 ? '' : 's'}, locked with the passcode of the phone that made it. Enter that passcode to restore the vault here${VaultStore.i.isSetUp ? '; it replaces the vault on this phone' : ''}. Or skip the vault and restore everything else.'),
            const SizedBox(height: Space.s),
            TextField(key: const Key('vault_pass_field'), controller: ctl, obscureText: true, autofocus: true, enabled: !busy, decoration: InputDecoration(labelText: 'Vault passcode', errorText: err), onChanged: (_) { if (err != null) set(() => err = null); }),
            if (busy) const Padding(padding: EdgeInsets.only(top: Space.s), child: LinearProgressIndicator()),
          ]),
          actions: [
            TextButton(key: const Key('vault_pass_cancel'), onPressed: busy ? null : () => Navigator.pop(d, 'cancel'), child: const Text('Cancel')),
            TextButton(key: const Key('vault_pass_skip'), onPressed: busy ? null : () => Navigator.pop(d, 'skip'), child: const Text('Skip vault')),
            FilledButton(key: const Key('vault_pass_ok'), onPressed: busy ? null : () async {
              set(() { busy = true; err = null; });
              final k = await VaultStore.openSealedKey(blob, ctl.text);
              if (k == null) { set(() { busy = false; err = 'Wrong passcode. Try again, or skip the vault'; }); return; }
              b.vaultKey = k;
              if (d.mounted) Navigator.pop(d, 'ok');
            }, child: const Text('Unlock')),
          ])));
  ctl.dispose();
  return r == 'ok' ? true : r == 'skip' ? false : null;
}
