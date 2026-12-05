// v2.39 Arcade transfer: send the Arcade files on this phone (the games you imported yourself, saves, save states and other
// per-game files; never BIOS) to your own other phone or a team mate, over the encrypted Team Link.
// One Accept for the whole batch, then the files arrive one after another with their own progress and checksum; a file that
// fails is retried on its own; a dropped link picks up again from the 1-hour retry queue. Nothing is merged until the
// person taps "Merge into Arcade", and the merge never replaces what is already in Arcade or the rest of the phone.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'app_log.dart';
import 'arcade_pick.dart';
import 'crewlink/link.dart';
import 'ds.dart';
import 'package:crypto/crypto.dart' show sha1;
import 'emu_store.dart';
import 'ext_emu.dart' show ExtStore, ExtGame;
import 'game_folders.dart' show GameFolders, folderFor, kGamesDir;
import 'library.dart' show consoleOfApp;
import 'file_share.dart';
import 'storage_scan.dart' show fmtBytes;

/// The line shown on the sender's panel (and in the Arcade guide).
const arcadeSendNote = 'Game files are for moving to your own phone. Only files you imported yourself go, and only to the team mate you pick, who must accept. BIOS files are never sent.';

String _id() => 'A${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${(DateTime.now().millisecondsSinceEpoch % 9973).toRadixString(36)}';

/// Offers every Arcade file as one batch to [s]. Returns the batch. The other phone accepts once.
Future<Batch> queueArcadeBatch(LinkSession s, {bool games = true, ArcadeInventory? inventory, FileShare? share, Set<String>? only}) async {
  final fs = share ?? FileShare.i;
  var inv = inventory ?? await EmuStore.i.arcadeInventory(games: games, consoles: true);
  if (only != null) inv = inv.subset(only); // v2.39.2: just what was ticked in the picker
  if (inv.items.isEmpty) throw 'There are no Arcade files to send yet';
  final id = _id();
  final manifest = utf8.encode(jsonEncode({'v': 1, 'arcade': {...inv.json, 'files': [for (final i in inv.items) {'rel': i.rel, 'role': i.role, if (i.rom != null) 'rom': i.rom, 'size': i.size}]}}));
  final total = inv.items.length + 1, bytes = inv.bytes + manifest.length;
  Map<String, dynamic> meta(int bi, String role, {String rel = '', String? rom}) => {'batch': id, 'bi': bi, 'bn': total, 'bz': bytes, 'bname': 'Arcade transfer', 'arcade': true, 'role': role, 'rel': rel, 'rom': ?rom};
  AppLog.add('arcade', 'sending $total files (${inv.bytes} bytes) in batch $id to ${s.peerName}');
  await fs.offer(s, kind: 'file', name: 'arcade.json', src: BytesSource(Uint8List.fromList(manifest)), meta: meta(1, 'manifest'));
  var bi = 2;
  for (final i in inv.items) {
    final FileSource src = i.uri != null ? UriSource(i.uri!, i.size) : PathSource(File(i.path!));
    await fs.offer(s, kind: 'file', name: i.rel, src: src, meta: meta(bi++, i.role, rel: i.rel, rom: i.rom));
  }
  return fs.batches['out:$id']!;
}

/// Arcade ▸ Arcade transfer (also Team ▸ Share ▸ Send to team): pick who, see what goes, send.
Future<void> sendArcadePanel(BuildContext c, {LinkSession? to}) async {
  final s = to ?? await pickLinked(c);
  if (s == null || !c.mounted) return;
  final inv = await EmuStore.i.arcadeInventory(games: true, consoles: true);
  if (!c.mounted) return;
  final pick = ArcadePick(inv); // everything ticked to start with
  final go = await showPanel<bool>(context: c, title: 'Arcade transfer', builder: (d) => SingleChildScrollView(key: const Key('arcade_send_panel'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text('To ${s.peerName}', style: Theme.of(d).textTheme.titleMedium),
        const SizedBox(height: Space.xs),
        if (inv.items.isEmpty) const Text('Nothing to send yet.', key: Key('arcade_send_empty')) else ArcadePicker(pick: pick),
        if (inv.skipped.isNotEmpty) Padding(padding: const EdgeInsets.only(top: Space.xs), child: Text('Not sent, Black Book can no longer open ${inv.skipped.length == 1 ? 'this game' : 'these ${inv.skipped.length} games'}: ${inv.skipped.take(3).join(', ')}${inv.skipped.length > 3 ? '…' : ''}', key: const Key('arcade_send_skipped'), style: Theme.of(d).textTheme.bodySmall)),
        const SizedBox(height: Space.s),
        Text(arcadeSendNote, key: const Key('arcade_send_note'), style: Theme.of(d).textTheme.bodySmall),
        const SizedBox(height: Space.xs),
        Text('They accept once for the whole batch, then the files arrive one after another. If the link drops it carries on when you link again.', style: Theme.of(d).textTheme.bodySmall),
        const SizedBox(height: Space.m),
        ListenableBuilder(listenable: pick, builder: (d, _) => Row(children: [
          Expanded(child: TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel'))),
          Expanded(flex: 2, child: FilledButton.icon(key: const Key('arcade_send_go'), onPressed: pick.count == 0 ? null : () => Navigator.pop(d, true), icon: const Icon(Icons.send, size: 18), label: oneLine(pick.count == 0 ? 'Send' : 'Send ${pick.count}'))),
        ])),
      ])));
  if (go != true || !c.mounted) return;
  try {
    final b = await queueArcadeBatch(s, inventory: inv, only: pick.chosen);
    if (c.mounted) { snack(c, 'Waiting for ${s.peerName} to accept ${b.total} files'); await showBatchPanel(c, b); }
  } catch (e) { if (c.mounted) snack(c, '$e'); }
}

/// Everything about one batch: overall and per-file progress, Retry on a file that failed, and (receiving) Merge into Arcade.
Future<void> showBatchPanel(BuildContext c, Batch b) => showPanel<void>(
    context: c, useRootNavigator: true, title: b.incoming ? 'Arcade transfer' : 'Sending Arcade files', dismissible: true,
    builder: (d) => ListenableBuilder(listenable: FileShare.i, builder: (d, _) => BatchBody(b: b, close: () => Navigator.of(d).pop())));

String _fileLabel(Transfer t) {
  final rel = '${t.meta['rel'] ?? ''}';
  if (t.meta['role'] == 'manifest') return 'Game list';
  final n = rel.isEmpty ? t.name : rel.split('/').last;
  final r = '${t.meta['role'] ?? ''}';
  return '${r == 'rom' ? 'Game' : r == 'save' ? 'Save' : r == 'state' ? 'Save state' : 'File'} · $n';
}

String _stateText(Transfer t) => switch (t.state) {
      TState.done => t.incoming ? 'Received' : 'Sent',
      TState.receiving || TState.sending => '${(t.progress * 100).floor()}%',
      TState.failed || TState.blocked => t.note.isEmpty ? 'Did not arrive' : t.note,
      TState.paused || TState.queued => 'Waiting for the link',
      TState.declined => 'Declined',
      _ => 'Waiting',
    };

class BatchBody extends StatelessWidget {
  final Batch b;
  final VoidCallback close;
  const BatchBody({super.key, required this.b, required this.close});
  @override
  Widget build(BuildContext c) {
    final fs = FileShare.i, tt = Theme.of(c).textTheme;
    final p = fs.batchProgress(b), ms = fs.members(b);
    final complete = p.done == b.total && b.total > 0;
    final active = ms.where((t) => t.active).firstOrNull;
    final overall = b.bytes <= 0 ? (complete ? 1.0 : 0.0) : (p.bytesDone / b.bytes).clamp(0.0, 1.0);
    return SingleChildScrollView(key: const Key('batch_panel'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text('${b.incoming ? 'From' : 'To'} ${b.peerName.isEmpty ? 'a team mate' : b.peerName}', style: tt.titleMedium),
      const SizedBox(height: Space.xs),
      Text(b.merged ? 'Merged into Arcade' : '${p.done} of ${b.total} files${p.failed > 0 ? ' · ${p.failed} need a retry' : ''} · ${fmtBytes(p.bytesDone)} of ${fmtBytes(b.bytes)}', key: const Key('batch_line')),
      const SizedBox(height: Space.s),
      LinearProgressIndicator(key: const Key('batch_bar'), value: overall, minHeight: 8, borderRadius: BorderRadius.circular(4)),
      if (active != null) Padding(padding: const EdgeInsets.only(top: Space.s), child: Text('Now: ${_fileLabel(active)} · ${(active.progress * 100).floor()}%', key: const Key('batch_now'), style: tt.bodySmall)),
      if (!complete && !b.merged && !b.declined && ms.any((t) => t.state == TState.paused || t.state == TState.queued)) Padding(padding: const EdgeInsets.only(top: Space.xs), child: Text('Transfer stopped: the link dropped. It carries on by itself when the other phone links again, or tap Cancel transfer.', key: const Key('batch_stopped'), style: tt.bodySmall)),
      if (b.note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: Space.xs), child: Text(b.note, style: tt.bodySmall)),
      const SizedBox(height: Space.s),
      if (ms.length <= 40) ...[
        for (final t in ms) ListTile(key: Key('batch_file_${t.meta['bi']}'), dense: true, contentPadding: EdgeInsets.zero,
            leading: Icon(t.state == TState.done ? Icons.check_circle : t.state == TState.failed || t.state == TState.blocked ? Icons.error_outline : t.active ? Icons.sync : Icons.schedule, size: 20, color: t.state == TState.done ? AppColors.ok : t.state == TState.failed ? AppColors.danger : null),
            title: Text(_fileLabel(t), maxLines: 1, overflow: TextOverflow.ellipsis), subtitle: Text('${fmtBytes(t.size)} · ${_stateText(t)}', maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: (t.state == TState.failed || t.state == TState.blocked) && (t.incoming ? t.s?.state == SessionState.open : fs.linked.any((x) => x.peerId == t.peerId))
                ? TextButton(key: Key('batch_retry_${t.meta['bi']}'), onPressed: () => t.incoming ? fs.retryFile(t) : fs.retrySend(t, fs.linked.firstWhere((x) => x.peerId == t.peerId)), child: const Text('Retry')) : null),
      ] else Text('${ms.length} files', style: tt.bodySmall),
      const SizedBox(height: Space.m),
      if (b.incoming && !b.accepted && !b.declined) Row(children: [
        Expanded(child: TextButton(key: const Key('batch_no'), onPressed: () => fs.declineBatch(b), child: const Text('No'))),
        Expanded(flex: 2, child: FilledButton(key: const Key('batch_accept'), onPressed: () => fs.acceptBatch(b), child: const Text('Accept all'))),
      ]) else if (b.incoming && complete && !b.merged) ...[
        const Text('Every file arrived and was checked. Merging adds these games and saves to Arcade. Anything already in Arcade stays as it is, and nothing else on this phone changes.'),
        const SizedBox(height: Space.s),
        FilledButton.icon(key: const Key('batch_merge'), icon: const Icon(Icons.call_merge), label: const Text('Merge into Arcade'), onPressed: () async {
          final r = await mergeArcadeBatch(b);
          if (c.mounted) { close(); snack(c, r); }
        }),
        TextButton(key: const Key('batch_discard'), onPressed: () async { await fs.discardBatch(b); close(); }, child: const Text('Discard these files')),
      ] else Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        if (!complete && !b.merged && !b.declined && (!b.incoming || b.accepted)) TextButton(key: const Key('batch_cancel'), onPressed: () async { await fs.cancelBatch(b); close(); }, child: const Text('Cancel transfer')),
        TextButton(key: const Key('batch_close'), onPressed: close, child: Text(b.merged || complete ? 'Done' : 'Hide')),
      ]),
    ]));
  }
}

/// A row for a batch in the Files card: "Arcade transfer · 3 of 12 files" with a bar and an Open button.
class BatchRow extends StatelessWidget {
  final Batch b;
  const BatchRow(this.b, {super.key});
  @override
  Widget build(BuildContext c) {
    final fs = FileShare.i, p = fs.batchProgress(b);
    return Padding(padding: const EdgeInsets.only(top: Space.s), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const Icon(Icons.sports_esports, size: 20),
        const SizedBox(width: Space.s),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${b.name} · ${b.incoming ? 'from' : 'to'} ${b.peerName}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
          Text(b.merged ? 'Merged into Arcade' : b.declined ? (b.note.isEmpty ? 'Declined' : b.note) : '${p.done} of ${b.total} files${p.failed > 0 ? ' · ${p.failed} need a retry' : ''}${b.incoming && !b.accepted ? ' · waiting for you' : ''}', key: Key('batch_row_${b.id}'), style: Theme.of(c).textTheme.bodySmall),
        ])),
        TextButton(key: Key('batch_open_${b.id}'), onPressed: () => showBatchPanel(c, b), child: Text(b.incoming && !b.accepted && !b.declined ? 'Review' : 'Open')),
      ]),
      if (!b.merged && !b.declined && p.done < b.total) Padding(padding: const EdgeInsets.only(top: 4), child: LinearProgressIndicator(value: b.bytes <= 0 ? null : (p.bytesDone / b.bytes).clamp(0.0, 1.0), minHeight: 4, borderRadius: BorderRadius.circular(2))),
    ]));
  }
}

/// Test hook: put a received console game (PS2, GameCube, Wii) into this phone's own BlackBook folder and return {uri, size, sha}, or
/// null when there is no BlackBook folder yet. The file is copied in chunks by the phone, checked, and the staged file is removed.
Future<Map?> Function(String path, String folder, String name) placeConsoleGame = (path, folder, name) async {
  if (!GameFolders.i.ready) return null;
  return GameFolders.i.moveIn(path, folder, name, delete: true);
};

/// Merge a fully received batch into Arcade. Games, saves and states already here are kept (never overwritten, except a game file
/// of the wrong size, which is replaced); records and options already here are kept; nothing outside Arcade is touched.
/// Every game file is written into this phone's own storage and its record points at that copy, never at the other phone's links.
/// A single-file game is checked against its own checksum (its id) first. Console games (PS2, GameCube, Wii) go into the BlackBook
/// folder and are linked there; with no folder set up they wait until one is. Returns a plain summary.
Future<String> mergeArcadeBatch(Batch b, {EmuStore? store, FileShare? share}) async {
  final st = store ?? EmuStore.i, fs = share ?? FileShare.i;
  final ms = fs.members(b);
  if (ms.where((t) => t.state == TState.done).length < b.total) return 'Not every file has arrived yet';
  final mt = ms.where((t) => t.meta['role'] == 'manifest').firstOrNull;
  Map<String, dynamic> arcade = const {};
  try { if (mt?.savedAt != null) arcade = Map<String, dynamic>.from((jsonDecode(await File(mt!.savedAt!).readAsString()) as Map)['arcade'] as Map); } catch (_) { return 'The game list in this transfer could not be read'; }
  final root = (await EmuStore.root()).path;
  var games = 0, saves = 0, states = 0, other = 0, kept = 0, damaged = 0, consoles = 0, waiting = 0, replaced = 0;
  final addedRoms = <String>{}, damagedRoms = <String>{};
  final extInfo = {for (final e in (arcade['ext'] as List? ?? const [])) '${(e as Map)['rel']}': e};
  final romIds = {for (final r in (arcade['roms'] as List? ?? const [])) '${(r as Map)['id']}'};
  for (final t in ms) {
    final role = '${t.meta['role']}', rel = t.meta['rel'];
    if (role == 'manifest' || t.savedAt == null) continue;
    if (!safeArcadeRel(rel)) continue;
    final src = File(t.savedAt!);
    if (!await src.exists()) continue;
    if (role == 'ext') {
      final e = extInfo['$rel'];
      if (e == null) continue;
      final name = '${e['name']}';
      if (ExtStore.i.games.any((g) => g.name == name && g.size == (e['size'] as num?)?.toInt() && g.uri.isNotEmpty)) { kept++; try { await src.delete(); } catch (_) {} continue; }
      final folder = folderFor(consoleOfApp('${e['app']}'), name) ?? '$kGamesDir/PS2';
      Map? m;
      try { m = await placeConsoleGame(src.path, folder, name); } catch (err) { AppLog.add('arcade', 'could not place $name: $err'); }
      if (m == null || '${m['uri']}'.isEmpty) { waiting++; continue; }
      ExtStore.i.games.add(ExtGame(id: 'X${DateTime.now().microsecondsSinceEpoch}', app: '${e['app']}', name: name, uri: '${m['uri']}', size: (m['size'] as num?)?.toInt() ?? t.size, sha: m['sha'] is String ? m['sha'] as String : (e['sha'] as String?)));
      consoles++;
      continue;
    }
    final target = File('$root/$rel');
    // a single-file game is its own checksum: its id is the first 16 hex of its SHA-1
    if (role == 'rom') {
      final base = '$rel'.split('/').last, id = base.contains('.') ? base.substring(0, base.lastIndexOf('.')) : base;
      if (romIds.contains(id) && !base.contains('_t') && !base.endsWith('.cue')) {
        final got = (await sha1.bind(src.openRead()).first).toString().substring(0, 16);
        if (got != id) { damaged++; damagedRoms.add(id); AppLog.add('arcade', 'game file $base did not match its checksum ($got)'); try { await src.delete(); } catch (_) {} continue; }
      }
    }
    if (await target.exists()) {
      if (role == 'rom' && await target.length() != t.size) { try { await target.delete(); replaced++; } catch (_) { kept++; continue; } }
      else { kept++; continue; }
    }
    await target.parent.create(recursive: true);
    try { await src.rename(target.path); } catch (_) { await src.copy(target.path); await src.delete(); }
    switch (role) { case 'rom': addedRoms.add('${t.meta['rom']}'); case 'save': saves++; case 'state': states++; default: other++; }
  }
  final known = {for (final r in st.roms) r.id};
  for (final j in (arcade['roms'] as List? ?? const [])) {
    final r = Rom.fromJson(Map.from(j as Map));
    // the other phone's links never come along: the record points at the copy now in this phone's storage
    r..uri = null..cue = null..tracks = {};
    if (known.contains(r.id)) continue;
    st.roms.add(r);
    if (addedRoms.contains(r.id) && r.partOf == null) games++;
  }
  // a record already here whose link this phone cannot open (left by an earlier transfer) now uses the copy that arrived
  for (final r in st.roms.where((x) => addedRoms.contains(x.id))) { if (r.uri != null && !await ArcadeTransfer.linkReadable(r.uri!)) { r..uri = null..cue = null..tracks = {}; } }
  for (final e in (arcade['options'] as Map? ?? const {}).entries) { st.options.putIfAbsent('${e.key}', () => Map<String, String>.from(e.value)); }
  await st.refreshPresent(cues: arcade['cues'] as Map?);
  await st.save();
  AppLog.add('arcade', 'merged batch ${b.id}: $games games, $consoles console games ($waiting waiting for a folder), $saves saves, $states states, $other other, $kept already here, $damaged damaged, $replaced replaced');
  final needs = st.roms.where((r) => (addedRoms.contains(r.id) || damagedRoms.contains(r.id)) && !r.present && r.ext != 'm3u').length;
  final tail = [
    if (kept > 0) '$kept already here (kept as they were).',
    if (damaged > 0) '$damaged game file${damaged == 1 ? '' : 's'} did not arrive intact and ${damaged == 1 ? 'was' : 'were'} not added. Ask to have ${damaged == 1 ? 'it' : 'them'} sent again.',
    if (needs > 0 && damaged == 0) '$needs game${needs == 1 ? '' : 's'} still need${needs == 1 ? 's' : ''} the file: send again or pick it.',
  ];
  if (waiting > 0) {
    // console games stay where they are until there is a BlackBook folder to put them in; nothing else is lost
    return ['Added to Arcade: $games game${games == 1 ? '' : 's'}, $saves save${saves == 1 ? '' : 's'}, $states state${states == 1 ? '' : 's'}.',
      '$waiting console game${waiting == 1 ? '' : 's'} (PS2, GameCube, Wii) ${waiting == 1 ? 'is' : 'are'} waiting: set up your BlackBook folder (Arcade › Folders), then tap Merge into Arcade again.', ...tail].join(' ');
  }
  b.merged = true;
  await fs.discardBatch(b);
  b.merged = true;
  return [
    'Added to Arcade:',
    '${games == 0 && addedRoms.isNotEmpty ? addedRoms.length : games} game${games == 1 ? '' : 's'},',
    if (consoles > 0) '$consoles console game${consoles == 1 ? '' : 's'} linked in your BlackBook folder,',
    '$saves save${saves == 1 ? '' : 's'},',
    '$states state${states == 1 ? '' : 's'}${other > 0 ? ', $other other file${other == 1 ? '' : 's'}' : ''}.',
    ...tail,
  ].join(' ');
}
