// v2.38.4: what the receiving phone sees while a team file arrives (percent, MB, speed, time left), the clear result
// when it ends, and what to do with a received backup: Restore from it, keep it in Backups, save or share it.
// Nothing here opens, restores or imports by itself: every action is a button the person taps.
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'backups.dart' show restoreFile, importFileToList;
import 'ds.dart';
import 'file_share.dart';
import 'arcade_transfer.dart' show showBatchPanel;
import 'main.dart' show rootNavKey;
import 'save_file.dart' show exportFile;
import 'storage_scan.dart' show fmtBytes;
import 'team_link.dart' show TlPlatform;

String speedText(double bps) => bps <= 0 ? '' : '${fmtBytes(bps.round())}/s';
String etaText(int? s) => s == null ? '' : s < 60 ? 'about $s s left' : 'about ${(s / 60).ceil()} min left';

/// "42% · 134.2 MB of 319.6 MB · 31.5 MB/s · about 6 s left"
String progressLine(Transfer t) {
  final pct = t.size <= 0 ? 0 : (t.done * 100 / t.size).floor().clamp(0, 100);
  return [
    '$pct%',
    '${fmtBytes(t.done)} of ${fmtBytes(t.size)}',
    if (t.active && speedText(t.rate).isNotEmpty) speedText(t.rate),
    if (t.active && etaText(t.etaSeconds).isNotEmpty) etaText(t.etaSeconds),
  ].join(' · ');
}

bool isReceivedBackup(Transfer t) => t.incoming && t.state == TState.done && t.finalPath != null && isBlackbookName(t.finalPath!);

BuildContext? _root() => rootNavKey.currentContext;

/// Restore (preview first, then the person confirms): the existing flow with its PIN prompt and verification.
Future<void> restoreReceived(BuildContext c, File f) async {
  if (!await f.exists()) { if (c.mounted) snack(c, 'That file is no longer there'); return; }
  if (c.mounted) await restoreFile(c, f);
}

Future<void> saveOrShareReceived(BuildContext c, File f, String name) =>
    exportFile(c, f.path, name.endsWith('.blackbook') ? name : '$name.blackbook', 'application/octet-stream', title: 'Save or share backup');

/// Accept an incoming offer and then show the progress. Files go through the "save where" panel first.
Future<void> acceptTransfer(BuildContext c, Transfer t) async {
  // v2.39: a file of an Arcade transfer: one Accept for the whole batch, then the files come one after another
  final batch = FileShare.i.batchOf(t);
  if (batch != null) {
    await FileShare.i.acceptBatch(batch);
    final c3 = _root() ?? c;
    if (c3.mounted && batch.accepted) unawaited(showBatchPanel(c3, batch));
    return;
  }
  // a general file asks where to save it; a team backup (bundle) is kept inside Black Book, and a save goes to a game
  if (t.kind == 'file' && t.meta['bb'] != 'bundle') { await receivePanel(c, t); }
  else { await FileShare.i.accept(t); }
  final c2 = _root() ?? c;
  if (c2.mounted && (t.active || t.state == TState.receiving)) unawaited(showTransferProgress(c2, t));
}

/// The receive progress panel. It can be hidden at any time; the transfer carries on and shows in the Files card.
Future<void> showTransferProgress(BuildContext c, Transfer t) => showPanel<void>(
    context: c, useRootNavigator: true, title: t.state == TState.done ? 'Received' : 'Receiving', dismissible: true,
    builder: (d) => ListenableBuilder(listenable: FileShare.i, builder: (d, _) => TransferProgressBody(t: t, close: () => Navigator.of(d).pop())));

class TransferProgressBody extends StatelessWidget {
  final Transfer t;
  final VoidCallback close;
  const TransferProgressBody({super.key, required this.t, required this.close});
  @override
  Widget build(BuildContext c) {
    final tt = Theme.of(c).textTheme;
    final fin = t.finalPath == null ? null : File(t.finalPath!);
    final Widget head;
    if (t.state == TState.done) {
      head = Row(children: [const Icon(Icons.check_circle, color: AppColors.ok), const SizedBox(width: Space.s), Expanded(child: Text('Received ${t.name}', key: const Key('tp_title'), style: tt.titleMedium))]);
    } else if (t.state == TState.failed || t.state == TState.declined || t.state == TState.blocked) {
      head = Row(children: [const Icon(Icons.error_outline, color: AppColors.danger), const SizedBox(width: Space.s), Expanded(child: Text('${t.name} did not arrive', key: const Key('tp_title'), style: tt.titleMedium))]);
    } else {
      head = Text(t.name, key: const Key('tp_title'), maxLines: 2, overflow: TextOverflow.ellipsis, style: tt.titleMedium);
    }
    return Padding(key: const Key('transfer_progress'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      head,
      const SizedBox(height: Space.xs),
      Text('From ${t.peerName.isEmpty ? 'a team mate' : t.peerName}', style: tt.bodySmall),
      const SizedBox(height: Space.m),
      if (t.state == TState.receiving || t.state == TState.paused || t.verifying) ...[
        LinearProgressIndicator(key: const Key('tp_bar'), value: t.verifying ? null : t.progress, minHeight: 8, borderRadius: BorderRadius.circular(4)),
        const SizedBox(height: Space.s),
        Text(t.verifying ? 'Checking the file is complete and unchanged…' : progressLine(t), key: const Key('tp_line')),
        if (t.state == TState.paused) Padding(padding: const EdgeInsets.only(top: Space.xs), child: Text(t.note.isEmpty ? 'Paused. It carries on when the link is back.' : t.note, style: tt.bodySmall)),
        const SizedBox(height: Space.m),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton(key: const Key('tp_cancel'), onPressed: () { FileShare.i.cancel(t); close(); }, child: const Text('Cancel transfer')),
          TextButton(key: const Key('tp_hide'), onPressed: close, child: const Text('Hide')),
        ]),
      ] else if (t.state == TState.done) ...[
        Text('${fmtBytes(t.size)} · size and checksum checked', key: const Key('tp_line')),
        if (t.savedAt != null) Padding(padding: const EdgeInsets.only(top: Space.xs), child: Text(t.finalPath != null ? 'Kept in Black Book (Backups › Received from team)' : 'Saved to ${t.savedAt}', style: tt.bodySmall)),
        const SizedBox(height: Space.m),
        if (fin != null) ...[
          FilledButton.icon(key: const Key('tp_restore'), icon: const Icon(Icons.restore), label: const Text('Restore from this backup'), onPressed: () { close(); final r = _root(); if (r != null) unawaited(restoreReceived(r, fin)); }),
          const SizedBox(height: Space.xs),
          Row(children: [
            Expanded(child: OutlinedButton(key: const Key('tp_keep'), onPressed: () { close(); final r = _root(); if (r != null) unawaited(importFileToList(r, fin)); }, child: const Text('Keep in Backups'))),
            const SizedBox(width: Space.s),
            Expanded(child: OutlinedButton(key: const Key('tp_save'), onPressed: () { close(); final r = _root(); if (r != null) unawaited(saveOrShareReceived(r, fin, t.name)); }, child: const Text('Save / share'))),
          ]),
        ] else Align(alignment: Alignment.centerRight, child: TextButton(key: const Key('tp_close'), onPressed: close, child: const Text('Done'))),
      ] else ...[
        Text(t.note.isEmpty ? 'It did not arrive.' : t.note, key: const Key('tp_line')),
        const SizedBox(height: Space.m),
        Align(alignment: Alignment.centerRight, child: TextButton(key: const Key('tp_close'), onPressed: close, child: const Text('Close'))),
      ],
    ]));
  }
}

/// While the app is in the background: a progress notification, then a result notification. Tapping opens the app.
class TransferNotifier {
  static bool Function() appActive = () { try { final s = WidgetsBinding.instance.lifecycleState; return s == null || s == AppLifecycleState.resumed; } catch (_) { return false; } };
  static Future<void> Function(int id, String title, String text, int max, int value) progress = (id, t, x, m, v) => TlPlatform.progress(id, t, x, m, v);
  static Future<void> Function(String title, String text, int id) notify = (t, x, id) => TlPlatform.notify(t, x, id);
  static Future<void> Function(int id) cancel = (id) => TlPlatform.cancelNotify(id);
  static bool _on = false;
  static final _last = <String, TState>{};
  static final _at = <String, DateTime>{};
  static int idOf(Transfer t) => 5300 + (t.id.hashCode & 0xFFF);

  static void install() {
    if (_on) return;
    _on = true;
    FileShare.i.addListener(_changed);
  }
  static void reset() { _last.clear(); _at.clear(); _batchLast.clear(); _batchAt.clear(); }

  static final _batchLast = <String, int>{};
  static final _batchAt = <String, DateTime>{};
  /// One notification per Arcade batch ("3 of 12"), not one per file.
  static void _batches() {
    if (appActive()) return;
    for (final b in FileShare.i.batches.values.where((b) => b.incoming && b.accepted && !b.merged && !b.declined).toList()) {
      final p = FileShare.i.batchProgress(b), id = 5200 + (b.id.hashCode & 0xFF);
      if (p.done == b.total) { if (_batchLast[b.id] != -1) { _batchLast[b.id] = -1; unawaited(cancel(id).catchError((_) {})); unawaited(notify('${b.name} received', '${b.total} files from ${b.peerName}. Open Black Book to merge', id + 1).catchError((_) {})); } continue; }
      final now = DateTime.now();
      if (_batchLast[b.id] == p.done && (_batchAt[b.id] != null && now.difference(_batchAt[b.id]!).inMilliseconds < 3000)) continue;
      if (_batchAt[b.id] != null && now.difference(_batchAt[b.id]!).inMilliseconds < 1000) continue;
      _batchLast[b.id] = p.done; _batchAt[b.id] = now;
      unawaited(progress(id, 'Receiving ${b.name}', '${p.done} of ${b.total} files', b.total, p.done).catchError((_) {}));
    }
  }

  static void _changed() {
    _batches();
    for (final t in FileShare.i.transfers.values.toList()) {
      if (!t.incoming || t.kind == 'invite' || t.meta['batch'] != null) continue; // a batch has its own single notification below
      final was = _last[t.id];
      _last[t.id] = t.state;
      if (appActive()) { if (was == TState.receiving && t.state != TState.receiving) unawaited(cancel(idOf(t)).catchError((_) {})); continue; }
      if (t.state == TState.receiving) {
        final now = DateTime.now();
        if (_at[t.id] != null && now.difference(_at[t.id]!).inMilliseconds < 1000 && was == TState.receiving) continue;
        _at[t.id] = now;
        final pct = t.size <= 0 ? 0 : (t.done * 100 / t.size).floor().clamp(0, 100);
        unawaited(progress(idOf(t), 'Receiving ${t.name}', progressLine(t), 100, pct).catchError((_) {}));
      } else if (was == TState.receiving) {
        unawaited(cancel(idOf(t)).catchError((_) {}));
        if (t.state == TState.done) { unawaited(notify('Received ${t.name}', t.finalPath != null ? 'Tap to restore from it' : 'From ${t.peerName}', idOf(t) + 1).catchError((_) {})); }
        else if (t.state == TState.failed) { unawaited(notify('${t.name} did not arrive', t.note.isEmpty ? 'Open Black Book to see why' : t.note, idOf(t) + 1).catchError((_) {})); }
      }
    }
  }
}
