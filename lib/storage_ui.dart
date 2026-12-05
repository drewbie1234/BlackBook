import 'dart:math' as math;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'ds.dart';
import 'main.dart' show bar, go;
import 'me.dart' show lastBackup;
import 'backups.dart';
import 'backup_job.dart';
import 'storage_scan.dart';
import 'app_stats.dart';
import 'media_cleanup.dart';

const catColor = {
  StoreCat.photos: Color(0xFF26A69A), StoreCat.videos: Color(0xFFFFB300), StoreCat.voice: Color(0xFF7E57C2),
  StoreCat.docs: Color(0xFF42A5F5), StoreCat.data: Color(0xFF9CCC65), StoreCat.backups: Color(0xFFEC407A), StoreCat.cache: Color(0xFF78909C),
};
const catIcon = {
  StoreCat.photos: Icons.photo, StoreCat.videos: Icons.videocam, StoreCat.voice: Icons.mic, StoreCat.docs: Icons.description,
  StoreCat.data: Icons.storage, StoreCat.backups: Icons.backup, StoreCat.cache: Icons.cached,
};


/// Green / amber / red pill for the last backup.
class BackupPill extends StatelessWidget {
  final DateTime? last;
  const BackupPill(this.last, {super.key});
  @override
  Widget build(BuildContext c) {
    final h = backupHealth(last);
    final d = last == null ? 0 : DateTime.now().difference(last!).inDays;
    final (col, ic, t) = switch (h) {
      BackupHealth.good => (AppColors.ok, Icons.check_circle, d == 0 ? 'Backed up today' : 'Backed up $d day${d == 1 ? '' : 's'} ago'),
      BackupHealth.stale => (const Color(0xFFFFA000), Icons.warning_amber, 'No backup in $d days'),
      BackupHealth.never => (AppColors.danger, Icons.error_outline, 'Never backed up'),
    };
    return Container(
        key: Key('backup_pill_${h.name}'),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: col.withValues(alpha: .16), borderRadius: BorderRadius.circular(99), border: Border.all(color: col.withValues(alpha: .6))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(ic, size: 16, color: col), const SizedBox(width: 6), Flexible(child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: col)))]));
  }
}

const partColor = {
  'Photos': Color(0xFF26A69A), 'Videos': Color(0xFFFFB300), 'Voice notes': Color(0xFF7E57C2), 'Documents': Color(0xFF42A5F5),
  'App data': Color(0xFF9CCC65), 'Backups kept in app': Color(0xFFEC407A), 'Cache': Color(0xFF78909C),
};
const partIcon = {
  'Photos': Icons.photo, 'Videos': Icons.videocam, 'Voice notes': Icons.mic, 'Documents': Icons.description,
  'App data': Icons.storage, 'Backups kept in app': Icons.backup, 'Cache': Icons.cached,
};
const _short = {'Voice notes': 'Voice', 'Documents': 'Docs', 'App data': 'Data', 'Backups kept in app': 'Backups'};

class _Ring extends CustomPainter {
  final List<(String, int, int)> parts;
  final Color track;
  _Ring(this.parts, this.track);
  @override
  void paint(Canvas cv, Size s) {
    final r = Rect.fromLTWH(7, 7, s.width - 14, s.height - 14);
    final p = Paint()..style = PaintingStyle.stroke..strokeWidth = 12..strokeCap = StrokeCap.butt;
    cv.drawArc(r, 0, math.pi * 2, false, p..color = track);
    final tot = parts.fold<int>(0, (a, b) => a + b.$3);
    if (tot == 0) return;
    var a = -math.pi / 2;
    for (final e in parts) {
      if (e.$3 == 0) continue;
      final sw = math.pi * 2 * e.$3 / tot;
      cv.drawArc(r, a, math.max(sw - .02, .02), false, p..color = partColor[e.$1]!);
      a += sw;
    }
  }
  @override
  bool shouldRepaint(_Ring o) => o.parts != parts;
}

class StorageRing extends StatelessWidget {
  final AppStats? s;
  final double size;
  const StorageRing(this.s, {super.key, this.size = 96});
  @override
  Widget build(BuildContext c) => SizedBox(
      width: size, height: size,
      child: CustomPaint(
          painter: _Ring(s?.parts ?? const [], Theme.of(c).colorScheme.onSurface.withValues(alpha: .08)),
          child: Center(child: s == null ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : Column(mainAxisSize: MainAxisSize.min, children: [
                Text(fmtBytes(s!.total), key: const Key('used_total'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                Text('used', style: TextStyle(fontSize: 11, color: Theme.of(c).colorScheme.onSurfaceVariant)),
              ]))));
}

/// Legend: every slice of the ring (same labels, units and rounding as the Storage list).
Widget _legend(AppStats s) => Wrap(spacing: 10, runSpacing: 4, children: [
      for (final p in s.parts)
        Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 9, height: 9, decoration: BoxDecoration(color: partColor[p.$1], shape: BoxShape.circle)),
          const SizedBox(width: 4),
          Text('${_short[p.$1] ?? p.$1} ${fmtBytes(p.$3)}', style: const TextStyle(fontSize: 12)),
        ]),
    ]);

/// The rich card at the top of Me › Storage & backups.
class StorageBackupCard extends StatefulWidget {
  const StorageBackupCard({super.key});
  @override
  State<StorageBackupCard> createState() => _CardState();
}

class _CardState extends State<StorageBackupCard> {
  AppStats? r = AppStats.current.value;
  @override
  void initState() { super.initState(); if (!BackupStore.i.loaded) BackupStore.i.load(); _scan(); }
  Future<void> _scan() async { final x = await computeStats(); if (mounted) setState(() => r = x); }
  Future<void> _create() async { await createBackupFlow(context); _scan(); }
  Future<void> _open(Widget w) async { await Navigator.push(context, MaterialPageRoute(builder: (_) => w)); _scan(); }

  @override
  Widget build(BuildContext c) => Card(
      key: const Key('storage_card'),
      margin: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
          onTap: () => _open(const StorageScreen()),
          child: Container(
              decoration: BoxDecoration(gradient: LinearGradient(colors: [AppColors.health.withValues(alpha: .14), Colors.transparent], begin: Alignment.topLeft, end: Alignment.bottomRight)),
              padding: const EdgeInsets.all(Space.l),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  StorageRing(r),
                  const SizedBox(width: Space.l),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('On this phone', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                    const SizedBox(height: 6),
                    ValueListenableBuilder<DateTime?>(valueListenable: lastBackup, builder: (_, d, _) => BackupPill(d)),
                    const SizedBox(height: 8),
                    if (r != null) _legend(r!) else const Text('Measuring…', style: TextStyle(fontSize: 12)),
                    if (kIsWeb) const Text('Web preview: app files on disk aren\'t measured', style: TextStyle(fontSize: 11)),
                  ])),
                  const Icon(Icons.chevron_right),
                ]),
                const SizedBox(height: Space.m),
                LayoutBuilder(builder: (c, box) {
                  final create = PrimaryButton('Create backup', key: const Key('me_create_backup'), icon: Icons.add, onPressed: _create);
                  final backups = SecondaryButton('Backups', key: const Key('me_backups'), icon: Icons.backup, onPressed: () => _open(const BackupsScreen()));
                  if (box.maxWidth < 360) {
                    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [create, const SizedBox(height: Space.s), backups]);
                  }
                  return Row(children: [Expanded(child: create), const SizedBox(width: Space.s), Expanded(child: backups)]);
                }),
              ]))));
}

/// Full Storage & backups page: breakdown, largest items, clear cache, backups list.
class StorageScreen extends StatefulWidget {
  const StorageScreen({super.key});
  @override
  State<StorageScreen> createState() => _StorageState();
}

class _StorageState extends State<StorageScreen> {
  AppStats? r = AppStats.current.value;
  @override
  void initState() { super.initState(); if (!BackupStore.i.loaded) BackupStore.i.load(); _scan(); }
  Future<void> _scan() async { final x = await computeStats(); if (mounted) setState(() => r = x); }

  Future<void> _openFile(StoredFile f) async {
    if (f.vault) { snack(context, 'Encrypted vault file. Open it from the vault.'); return; }
    if (f.cat == StoreCat.backups) { go(context, const BackupsScreen()); return; }
    if (f.cat == StoreCat.data) { snack(context, 'App data file (${fmtBytes(f.size)}). Used internally.'); return; }
    final res = await OpenFilex.open(f.path);
    if (res.type != ResultType.done && mounted) snack(context, 'No app can open this file (${res.message})');
  }

  Future<void> _clear() async {
    if (BackupJob.i.running) { snack(context, 'A backup is running. Clear the cache after it finishes.'); return; }
    final n = await clearCache();
    if (mounted) snack(context, n == 0 ? 'Cache already empty' : 'Cleared ${fmtBytes(n)} of cache');
    _scan();
  }

  Future<void> _cleanUp() async {
    final found = await findUnusedMedia();
    if (!mounted) return;
    if (found.isEmpty) { snack(context, 'No unused files. Everything on disk belongs to an item'); return; }
    final size = found.fold<int>(0, (a, f) => a + f.size);
    final ok = await showPanel<bool>(
        context: context,
        title: 'Clean up unused files',
        size: PanelSize.half,
        builder: (d) => ListView(key: const Key('cleanup_panel'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
              Text('${found.length} file${found.length == 1 ? '' : 's'} · ${fmtBytes(size)}. No job, part, machine, document or note uses ${found.length == 1 ? 'it' : 'them'} any more. Vault files and anything from the last 24 hours are never touched.'),
              const SizedBox(height: Space.s),
              for (final f in found.take(20))
                ListTile(dense: true, leading: Icon(catIcon[f.cat], color: catColor[f.cat]), title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis), subtitle: Text(fmtDate(f.modified)), trailing: Text(fmtBytes(f.size))),
              if (found.length > 20) Text('…and ${found.length - 20} more'),
            ]),
        footer: (d) => Row(children: [
              Expanded(child: SecondaryButton('Cancel', key: const Key('cleanup_cancel'), icon: Icons.close, onPressed: () => Navigator.pop(d, false))),
              const SizedBox(width: Space.s),
              Expanded(child: PrimaryButton('Delete ${found.length}', key: const Key('cleanup_confirm'), icon: Icons.delete_outline, onPressed: () => Navigator.pop(d, true))),
            ]));
    if (ok != true) return;
    final n = await deleteUnusedMedia(found);
    if (mounted) snack(context, 'Freed ${fmtBytes(n)}');
    _scan();
  }

  @override
  Widget build(BuildContext c) {
    final s = r;
    final largest = s?.disk?.largest() ?? const <StoredFile>[];
    return Scaffold(
        appBar: bar('Storage & backups'),
        bottomNavigationBar: SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.m), child: PrimaryButton('Create backup', key: const Key('storage_create_backup'), icon: Icons.add, onPressed: () async { await createBackupFlow(c); _scan(); }))),
        body: RefreshIndicator(
            onRefresh: _scan,
            child: ListView(padding: const EdgeInsets.only(bottom: Space.xl), children: [
              HeroHeader(eyebrow: 'Me', title: 'Storage & backups', subtitle: 'What Black Book holds, by type. Used is the sum of the rows below', icon: Icons.sd_storage, color: AppColors.health, stats: [
                HeroStat('used', text: s == null ? '…' : fmtBytes(s.total)),
                HeroStat('attachments', value: s == null ? 0 : AppStats.mediaKinds.fold<int>(0, (a, k) => a + s.of(k).$1)),
                HeroStat('kept in app', value: s?.kept.$1 ?? 0),
              ]),
              Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
                  child: Row(children: [
                    StorageRing(s, size: 120),
                    const SizedBox(width: Space.l),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      ValueListenableBuilder<DateTime?>(valueListenable: lastBackup, builder: (_, d, _) => BackupPill(d)),
                      const SizedBox(height: 8),
                      if (s != null) Text('In Downloads/Black Book: ${s.downloads.$1} file${s.downloads.$1 == 1 ? '' : 's'} · ${fmtBytes(s.downloads.$2)} (outside the app, not in Used)', style: const TextStyle(fontSize: 12)),
                    ])),
                  ])),
              SectionCard(icon: Icons.donut_large, title: 'Breakdown', accent: AppColors.health, children: [
                for (final p in s?.parts ?? const <(String, int, int)>[])
                  ListTile(
                      key: Key('part_${p.$1}'),
                      dense: true,
                      leading: Icon(partIcon[p.$1], color: partColor[p.$1]),
                      title: Text(p.$1),
                      subtitle: s!.total == 0 ? null : LinearProgressIndicator(value: p.$3 / s.total, color: partColor[p.$1], backgroundColor: partColor[p.$1]!.withValues(alpha: .12), minHeight: 5, borderRadius: BorderRadius.circular(3)),
                      trailing: Text('${fmtBytes(p.$3)} · ${p.$2}', style: const TextStyle(fontWeight: FontWeight.w600))),
                if (s != null) ListTile(dense: true, title: const Text('Used', style: TextStyle(fontWeight: FontWeight.w800)), trailing: Text(fmtBytes(s.total), style: const TextStyle(fontWeight: FontWeight.w800))),
                const Padding(padding: EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s), child: Text('Attachments are counted the way a full backup packs them (each use, including built-in demo media), so these match the share sheet and import screens.', style: TextStyle(fontSize: 11))),
              ]),
              SectionCard(icon: Icons.inventory, title: 'Items', accent: AppColors.assets, children: [
                for (final x in s?.counts ?? const <(String, int, String)>[])
                  ListTile(dense: true, title: Text(x.$1), subtitle: x.$3.isEmpty ? null : Text(x.$3), trailing: Text('${x.$2}', style: const TextStyle(fontWeight: FontWeight.w700))),
              ]),
              SectionCard(icon: Icons.sort, title: 'Largest files on disk', accent: partColor['Videos'], children: [
                if (s != null && largest.isEmpty) const Padding(padding: EdgeInsets.all(Space.m), child: Text('No files stored on disk yet (built-in demo media lives inside the app).')),
                for (final f in largest)
                  ListTile(
                      dense: true,
                      leading: Icon(f.vault ? Icons.lock : catIcon[f.cat], color: catColor[f.cat]),
                      title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text('${catLabel[f.cat]} · ${fmtDate(f.modified)}${f.vault ? ' · encrypted' : ''}'),
                      trailing: Text(fmtBytes(f.size), style: const TextStyle(fontWeight: FontWeight.w600)),
                      onTap: () => _openFile(f)),
              ]),
              SectionCard(icon: Icons.cached, title: 'Cache', accent: partColor['Cache'], children: [
                ListTile(
                    title: Text('Temporary files · ${s == null ? '…' : fmtBytes(s.cacheBytes)}'),
                    subtitle: const Text('Thumbnails, decrypted previews, share copies and unfinished backup files. Safe to clear; nothing you saved is touched.'),
                    trailing: TextButton(key: const Key('clear_cache'), onPressed: _clear, child: const Text('Clear cache'))),
                ListTile(
                    title: const Text('Unused files'),
                    subtitle: const Text('Photos, videos and voice notes left behind after items were deleted. You see the list before anything goes.'),
                    trailing: TextButton(key: const Key('clean_unused'), onPressed: _cleanUp, child: const Text('Clean up unused files'))),
              ]),
              ListenableBuilder(
                  listenable: BackupStore.i,
                  builder: (c, _) => SectionCard(icon: Icons.backup, title: 'Backups kept in app · ${s?.kept.$1 ?? 0} · ${fmtBytes(s?.kept.$2 ?? 0)}', accent: partColor['Backups kept in app'], action: TextButton(onPressed: () => go(c, const BackupsScreen()), child: const Text('Manage')), children: [
                        if (BackupStore.i.list.isEmpty) const Padding(padding: EdgeInsets.all(Space.m), child: Text('No backups kept in the app yet. Create one before reinstalling, resetting or changing phone.')),
                        for (final x in BackupStore.i.list.take(5))
                          ListTile(dense: true, leading: Icon(x.vault ? Icons.enhanced_encryption : Icons.inventory_2, color: partColor['Backups kept in app']), title: Text(x.label), subtitle: Text('${fmtBytes(x.size)} · ${x.summary}'), trailing: const Icon(Icons.chevron_right), onTap: () => go(c, const BackupsScreen())),
                      ])),
            ])));
  }
}
