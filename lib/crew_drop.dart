// v2.33 Send to crew: one slide-up panel used everywhere (SOPs, jobs, assets, parts, docs, vault, backups, photos,
// videos, files, saves, presets). Small items are sealed with the v2.32 per-item API (SealedItem): wrapped to the
// whole team key, or to the chosen people's own keys. Vault items only ever go to chosen people, after a confirm.
// Files, videos, saves and presets stream with FileShare (v2.32: a fresh key per file, sealed to that person).
// Nothing sends automatically: the user taps Send, the receiver taps Accept, and it lands in its proper section
// (or Received). Items for people not linked right now wait here and go the next time you link.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'crewlink/link.dart';
import 'crewsec/team2.dart';
import 'add_content.dart' show ContentItem;
import 'data.dart';
import 'ds.dart';
import 'ext_emu.dart' show ExtHost;
import 'transfer_progress.dart' show acceptTransfer;
import 'file_share.dart';
import 'arcade_transfer.dart' show showBatchPanel, sendArcadePanel, arcadeSendNote;
import 'emu_store.dart' show EmuStore, ArcadeTransfer;
import 'storage_scan.dart' show fmtBytes;
import 'vault.dart' show VaultStore, ensureVault;
import 'bundle_io.dart';
import 'share_bundle.dart' show ShareTarget;
import 'share_menu.dart' show sendTargetToCrew;
import 'hub.dart' show confirm;
import 'store.dart' show AppDb;
import 'team.dart';

/// Bigger than this streams as a file instead of one sealed message.
const kDropInline = 16 << 20;
/// Kinds a SealedItem carries (the rest stream with FileShare).
const kDropKinds = {'bundle', 'vault', 'photo'};

/// What to send. Either [bytes] (bundle / vault / photo) or [src] (file / video / save / preset).
class CrewPayload {
  final String kind, name, detail;
  final Future<Uint8List> Function()? bytes;
  final FileSource? src;
  /// Pack a share/backup to a zip file (streamed). Used when the payload may be large.
  final Future<File> Function()? pack;
  final Map<String, dynamic> meta;
  const CrewPayload({required this.kind, required this.name, this.detail = '', this.bytes, this.src, this.pack, this.meta = const {}});
  bool get vault => kind == 'vault';
  bool get streamed => src != null;
}

class DropIn {
  final SealedItem item;
  final Uint8List data;
  final String from;
  DropIn(this.item, this.data, this.from);
  String get id => '${item.head['id']}';
  String get kind => item.kind;
  String get name => '${item.head['name']}';
}

class _Out {
  final SealedItem item;
  final Set<String>? to; // device ids; null = whole team
  final delivered = <String>{};
  _Out(this.item, this.to);
  Map toJson() => {'i': item.toJson(), 'to': to?.toList(), 'd': delivered.toList()};
  static _Out fromJson(Map j) => _Out(SealedItem.fromJson(j['i']), j['to'] == null ? null : {...(j['to'] as List).map((e) => '$e')})..delivered.addAll([...(j['d'] as List? ?? const []).map((e) => '$e')]);
}

class CrewDrop extends ChangeNotifier implements LinkChannel {
  static final i = CrewDrop();
  @override
  String get name => 'drop';
  CrewLink? hub;
  Team2? Function() team = () => TeamStore.i.team2;
  final pending = <DropIn>[];
  /// v2.38.3: told when a new item arrives (the app asks on screen, or notifies in the background).
  void Function(DropIn x)? onIncoming;
  void _log(String text, {String kind = 'transfer', String? fix}) { try { hub?.note(kind, text, fix: fix); } catch (_) {} }
  final _out = <_Out>[];
  final _seen = <String>{};
  /// Accepted items: (name, where it went).
  final received = <(String, String)>[];
  /// Where an accepted item lands, by kind. Returns a plain "where" for the snack. Wired by the app (and tests).
  final landers = <String, Future<String> Function(BuildContext? c, DropIn x)>{};
  /// Where the outbox is kept between runs. Tests point it at a temp folder; null = memory only.
  Future<Directory?> Function() dir = () async { try { return Directory('${(await getApplicationSupportDirectory()).path}/crew_drop'); } catch (_) { return null; } };

  void useHub(CrewLink h) { if (h.channels.containsKey(name)) return; hub = h; h.register(this); }
  List<LinkSession> get linked => [for (final s in hub?.sessions ?? const <LinkSession>[]) if (s.state == SessionState.open && s.v2 && s.peerCard != null) s];
  bool isLinked(String dev) => linked.any((s) => s.peerCard!.dev == dev);
  int get waiting => _out.length;

  /// Team mates (not me) who could receive.
  List<KeyCard> people() { final t = team(); if (t == null) return []; return [for (final m in t.members.values) if (m.card.dev != t.me.id) m.card]; }

  /// Seal and queue; goes now to anyone linked, later to the rest. Returns how many got it now.
  Future<int> send(SealedItem it, {Set<String>? to}) async {
    final o = _Out(it, to);
    _out.add(o);
    var n = 0;
    for (final s in linked) { if (await _deliver(o, s)) n++; }
    final total = to?.length ?? people().length;
    if (n < total) _log('"${it.head['name']}" is queued: ${total - n} ${total - n == 1 ? 'person has' : 'people have'} not got it yet. It goes when they link', fix: 'Keep both phones near each other with Black Book open');
    _prune(); await _persist(); notifyListeners();
    return n;
  }

  Future<bool> _deliver(_Out o, LinkSession s) async {
    final t = team(); final dev = s.peerCard?.dev;
    if (t == null || dev == null || !t.members.containsKey(dev) || o.delivered.contains(dev)) return false;
    if (o.to != null && !o.to!.contains(dev)) return false;
    try {
      await s.send(name, 'item', o.item.toJson()); o.delivered.add(dev);
      _log('Sent "${o.item.head['name']}" to ${s.peerName.isEmpty ? 'a team mate' : s.peerName}. Waiting for them to accept');
      return true;
    } catch (e) {
      _log('Not delivered to ${s.peerName.isEmpty ? 'a team mate' : s.peerName}: $e. It goes when they link again', kind: 'error');
      return false;
    }
  }
  void _prune() {
    final everyone = people().map((c) => c.dev).toSet();
    _out.removeWhere((o) => (o.to ?? everyone).every(o.delivered.contains));
  }

  @override
  Future<void> onOpen(LinkSession s) async {
    var any = false;
    for (final o in [..._out]) { if (await _deliver(o, s)) any = true; }
    if (any) { _prune(); await _persist(); notifyListeners(); }
  }

  @override
  Future<void> onBulk(LinkSession s, Uint8List data) async {}

  @override
  Future<void> onMessage(LinkSession s, LinkMessage m) async {
    if (m.type != 'item') return;
    final t = team(); if (t == null) return;
    try {
      final it = SealedItem.fromJson(m.body);
      final id = '${it.head['id']}';
      if (_seen.contains(id) || it.head['author'] == t.me.id) return;
      if (it.head['team'] != t.teamId) return;
      final data = await it.openWith(t); // checks the signature and that the author is in the team
      _seen.add(id);
      final din = DropIn(it, data, s.peerName.isEmpty ? (t.members[it.head['author']]?.card.name ?? 'A team mate') : s.peerName);
      pending.add(din);
      _log('${din.from} sent you "${din.name}". Tap Accept', fix: 'Open Black Book and tap Accept (Team › Share › Received)');
      notifyListeners();
      try { onIncoming?.call(din); } catch (_) {}
    } catch (e) { debugPrint('drop: $e'); _log('An item from ${s.peerName.isEmpty ? 'a team mate' : s.peerName} could not be opened: $e', kind: 'error', fix: 'Update Black Book to 2.38.3 on both phones'); }
  }

  /// Receiver taps Accept: hand it to its section. Nothing lands before this.
  Future<String> accept(DropIn x, {BuildContext? c}) async {
    pending.remove(x); notifyListeners();
    _log('You accepted "${x.name}" from ${x.from}');
    final l = landers[x.kind];
    final where = l == null ? 'Received' : await l(c, x);
    received.insert(0, (x.name, where)); if (received.length > 20) received.removeLast();
    notifyListeners();
    return where;
  }
  void decline(DropIn x) { pending.remove(x); _log('You declined "${x.name}" from ${x.from}'); notifyListeners(); }

  Future<void> _persist() async {
    final d = await dir(); if (d == null) return;
    try { await d.create(recursive: true); await File('${d.path}/outbox.json').writeAsString(jsonEncode([for (final o in _out) o.toJson()])); } catch (_) {}
  }
  Future<void> load() async {
    final d = await dir(); if (d == null) return;
    try { final f = File('${d.path}/outbox.json'); if (await f.exists()) { _out..clear()..addAll([for (final j in jsonDecode(await f.readAsString()) as List) _Out.fromJson(j)]); } } catch (_) {}
    notifyListeners();
  }
  void clearForTests() { pending.clear(); _out.clear(); _seen.clear(); received.clear(); }
}

/// Photo bytes from memory or its saved file.
Future<Uint8List> photoBytes(Photo p) async => p.bytes ?? (p.path != null ? await File(p.path!).readAsBytes() : Uint8List(0));
CrewPayload photoPayload(Photo p, {String name = 'Photo'}) => CrewPayload(kind: 'photo', name: p.label.isEmpty ? name : p.label, bytes: () => photoBytes(p));

/// Default landers: photos to the quick-photo inbox (bundles and vault are wired by share_ui to the import preview).
void wireDefaultLanders(List<ContentItem> inbox, Future<Photo> Function(Uint8List) persist) {
  CrewDrop.i.landers['photo'] ??= (c, x) async {
    inbox.add(ContentItem.group([await persist(x.data)], text: 'From ${x.from}${x.name.isEmpty ? '' : ': ${x.name}'}'));
    AppDb.i.markDirty();
    return 'Quick photo inbox';
  };
}

/// Hook so the panel can make sure Crew Link is running (set by the app; tests leave it).
Future<void> Function(BuildContext c) ensureDropHub = (c) async {};
/// Hook to open the Team panel (for "Upgrade team security first").
void Function(BuildContext c)? openTeam;

/// The one Send to crew panel.
Future<void> sendToCrew(BuildContext c, CrewPayload p) async {
  await ensureDropHub(c);
  if (!c.mounted) return;
  final dr = CrewDrop.i;
  final t = dr.team();
  final chosen = <String>{};
  var whole = !p.vault;
  await showPanel(context: c, title: 'Send to team', builder: (d) => StatefulBuilder(builder: (d, ss) {
        final tt = Theme.of(d).textTheme;
        final ppl = dr.people();
        if (t == null || !TeamStore.i.upgraded) {
          return Padding(key: const Key('drop_panel'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Text('Turn on team security first. Then items go encrypted from your phone to your team\'s phones only.', style: tt.bodyMedium),
            const SizedBox(height: Space.s),
            FilledButton.tonal(key: const Key('drop_upgrade'), onPressed: () { Navigator.pop(d); openTeam?.call(c); }, child: const Text('Open Team')),
          ]));
        }
        bool canPick(KeyCard k) => !p.streamed || dr.isLinked(k.dev);
        final ready = whole ? ppl.isNotEmpty : chosen.isNotEmpty;
        return SingleChildScrollView(key: const Key('drop_panel'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(p.name, style: tt.titleMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
          if (p.detail.isNotEmpty) Text(p.detail, style: tt.bodySmall),
          const SizedBox(height: Space.s),
          if (!p.vault) ListTile(key: const Key('drop_whole'), contentPadding: EdgeInsets.zero, leading: Icon(whole ? Icons.radio_button_checked : Icons.radio_button_off), onTap: () => ss(() => whole = true), title: const Text('Whole team'), subtitle: Text(p.streamed ? 'Everyone linked now' : '${ppl.length} ${ppl.length == 1 ? 'person' : 'people'} · goes to anyone not nearby next time you link')),
          ListTile(key: const Key('drop_choose'), contentPadding: EdgeInsets.zero, leading: Icon(!whole ? Icons.radio_button_checked : Icons.radio_button_off), onTap: () => ss(() => whole = false), title: const Text('Choose people'), subtitle: p.vault ? const Text('Vault items only go to people you pick') : null),
          if (!whole) for (final k in ppl) CheckboxListTile(key: Key('drop_to_${k.mid}'), contentPadding: const EdgeInsets.only(left: Space.l), dense: true, value: chosen.contains(k.dev),
              onChanged: canPick(k) ? (v) => ss(() => v == true ? chosen.add(k.dev) : chosen.remove(k.dev)) : null,
              title: Text(k.name), subtitle: Text(dr.isLinked(k.dev) ? 'Nearby now' : p.streamed ? 'Link first to send files' : 'Gets it next time you link')),
          if (ppl.isEmpty) Text('Nobody else in your team yet. Team › Invite someone.', style: tt.bodySmall),
          const SizedBox(height: Space.s),
          Row(children: [const Icon(Icons.lock_outline, size: 16), const SizedBox(width: Space.s), Expanded(child: Text('Encrypted end to end. Nothing goes until you tap Send, and they choose to accept it.', style: tt.bodySmall))]),
          const SizedBox(height: Space.s),
          FilledButton.icon(key: const Key('drop_send'), onPressed: ready ? () async {
            Navigator.pop(d);
            final to = whole ? null : ppl.where((k) => chosen.contains(k.dev)).toList();
            final msg = await crewSend(c, p, to);
            if (c.mounted) snack(c, msg);
          } : null, icon: const Icon(Icons.send, size: 18), label: const Text('Send')),
        ]));
      }));
}

/// Does the sending (separate from the panel so tests can drive it). Returns a plain status line.
Future<String> crewSend(BuildContext? c, CrewPayload p, List<KeyCard>? to) async {
  final dr = CrewDrop.i; final t = dr.team();
  if (t == null) return 'Turn on team security first';
  try {
    FileSource? src = p.src;
    File? packed;
    if (src == null && p.pack != null) {
      packed = await p.pack!();
      if (await packed.length() > kDropInline) src = PathSource(packed);
    }
    if (src == null && p.bytes != null) {
      final data = await p.bytes!();
      if (data.length > kDropInline) {
        packed = File('${(await getTemporaryDirectory()).path}/drop_${DateTime.now().millisecondsSinceEpoch}.bin');
        await packed.parent.create(recursive: true);
        // write in chunks
        final out = await packed.open(mode: FileMode.write);
        try {
          const step = 1 << 20;
          for (var i = 0; i < data.length; i += step) {
            await out.writeFrom(data.sublist(i, i + step > data.length ? data.length : i + step));
          }
        } finally { await out.close(); }
        src = PathSource(packed);
      } else {
        final it = await SealedItem.make(t, kind: p.kind, name: p.name, data: data, to: to,
            confirm: (who) async => c != null && c.mounted && await confirm(c, 'Send this vault item?', 'Only ${who.map((k) => k.name).join(', ')} can open it. It travels encrypted and goes into their vault if they accept.', 'Send'));
        final now = await dr.send(it, to: to?.map((k) => k.dev).toSet());
        final total = to?.length ?? dr.people().length;
        return now >= total ? 'Sent. They\'ll see it in Team › Share › Received' : 'Sent to $now now; the rest get it next time you link';
      }
    }
    if (src == null && packed != null && await packed.length() <= kDropInline) {
      final data = await packed.readAsBytes();
      final it = await SealedItem.make(t, kind: p.kind, name: p.name, data: data, to: to,
          confirm: (who) async => c != null && c.mounted && await confirm(c, 'Send this vault item?', 'Only ${who.map((k) => k.name).join(', ')} can open it. It travels encrypted and goes into their vault if they accept.', 'Send'));
      final now = await dr.send(it, to: to?.map((k) => k.dev).toSet());
      final total = to?.length ?? dr.people().length;
      return now >= total ? 'Sent. They\'ll see it in Team › Share › Received' : 'Sent to $now now; the rest get it next time you link';
    }
    if (src != null) {
      if (p.vault) {
        if (to == null || to.isEmpty) return 'Vault items only go to people you pick, never the whole team';
        if (c == null || !c.mounted || !await confirm(c, 'Send this vault item?', 'Only ${to.map((k) => k.name).join(', ')} can open it. It travels encrypted and goes into their vault if they accept.', 'Send')) return 'Not sent';
      }
      final targets = [for (final s in dr.linked) if (to == null ? t.members.containsKey(s.peerCard!.dev) : to.any((k) => k.dev == s.peerCard!.dev)) s];
      if (targets.isEmpty) return 'Nobody you picked is linked right now';
      final fileKind = p.streamed && p.kind != 'bundle' && p.kind != 'vault' ? p.kind : 'file';
      final name = (p.kind == 'bundle' || p.kind == 'vault') && !p.name.endsWith('.blackbook') ? '${p.name}.blackbook' : p.name;
      final meta = {...p.meta, if (p.kind == 'bundle' || p.kind == 'vault') 'bb': 'bundle'};
      final made = <Transfer>[for (final s in targets) await FileShare.i.offer(s, kind: fileKind == 'save' ? 'save' : 'file', name: name, src: src, meta: meta)];
      // v2.38.3: say what really happened, not just "waiting": did the other phone get the offer?
      for (final t in made) { await FileShare.i.awaitDelivery(t); }
      final got = [for (final t in made) if (t.state != TState.waiting && t.state != TState.queued && t.state != TState.done) t.peerName], had = [for (final t in made) if (t.state == TState.done) t.peerName], queued = [for (final t in made) if (t.state == TState.queued) t.peerName], unsure = [for (final t in made) if (t.state == TState.waiting) t.peerName];
      return [
        if (had.isNotEmpty) '${had.join(', ')} already has it',
        if (got.isNotEmpty) 'Delivered to ${got.join(', ')}. Waiting for them to accept',
        if (unsure.isNotEmpty) 'Sent to ${unsure.join(', ')}, no confirmation yet. It is sent again by itself',
        if (queued.isNotEmpty) 'Not delivered to ${queued.join(', ')} yet. It goes when they link',
      ].join('. ');
    }
    return 'Nothing to send';
  } catch (e) { return backupError(e, action: 'send the file'); }
}

/// Crew › Share: what's waiting to accept.
Future<void> receivedPanel(BuildContext c) => showPanel(context: c, title: 'Received from team', builder: (d) => ListenableBuilder(listenable: CrewDrop.i, builder: (d, _) {
      final dr = CrewDrop.i; final tt = Theme.of(d).textTheme;
      return SingleChildScrollView(key: const Key('received_panel'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        if (dr.pending.isEmpty && FileShare.i.batches.values.where((b) => b.incoming && !b.merged && !b.declined).isEmpty && FileShare.i.transfers.values.where((x) => x.incoming && x.state == TState.offered).isEmpty) Text('Nothing waiting. Items your team send appear here for you to accept.', style: tt.bodySmall),
        for (final b in FileShare.i.batches.values.where((b) => b.incoming && !b.merged && !b.declined).toList()) ListTile(key: Key('recv_batch_${b.id}'), contentPadding: EdgeInsets.zero, leading: const Icon(Icons.sports_esports), title: Text('${b.name}: ${b.total} files'), subtitle: Text('From ${b.peerName}${b.accepted ? '' : ' · one Accept takes them all'}'), trailing: FilledButton.tonal(key: Key('recv_batch_open_${b.id}'), onPressed: () { Navigator.pop(d); showBatchPanel(c, b); }, child: Text(b.accepted ? 'Open' : 'Review'))),
        for (final x in FileShare.i.transfers.values.where((x) => x.incoming && x.state == TState.offered && x.meta['batch'] == null).toList()) ListTile(key: Key('recv_file_${x.id}'), contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.insert_drive_file_outlined),
            title: Text(x.name), subtitle: Text('From ${x.peerName}'),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              TextButton(onPressed: () => FileShare.i.decline(x), child: const Text('No')),
              FilledButton.tonal(key: Key('recv_file_ok_${x.id}'), onPressed: () async { Navigator.pop(d); await acceptTransfer(c, x); }, child: const Text('Accept')),
            ])),
        for (final x in [...dr.pending]) ListTile(key: Key('recv_${x.id}'), contentPadding: EdgeInsets.zero,
            leading: Icon(switch (x.kind) { 'photo' => Icons.photo, 'vault' => Icons.key, _ => Icons.inventory_2_outlined }),
            title: Text(x.name), subtitle: Text('From ${x.from}'),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              TextButton(onPressed: () => dr.decline(x), child: const Text('No')),
              FilledButton.tonal(key: Key('recv_ok_${x.id}'), onPressed: () async { Navigator.pop(d); final w = await dr.accept(x, c: c); if (c.mounted) snack(c, 'Saved to $w'); }, child: const Text('Accept')),
            ])),
        if (dr.received.isNotEmpty) ...[const Divider(), const Text('RECENT', style: AppText.section), for (final (n, w) in dr.received.take(5)) ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text(n), subtitle: Text(w))],
      ]));
    }));

/// Crew › Share › Send to crew: pick what to send. Items inside sections use their own ⋮ › Send to crew.
Future<void> sendSomethingPanel(BuildContext c) => showPanel(context: c, title: 'Send to team', builder: (d) {
      Widget row(String k, IconData i, String t, String s, Future<void> Function() on) => ListTile(key: Key(k), contentPadding: EdgeInsets.zero, leading: Icon(i, color: AppColors.accent), title: Text(t), subtitle: Text(s), onTap: () { Navigator.pop(d); on(); });
      return SingleChildScrollView(key: const Key('send_what'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        row('send_photo', Icons.photo, 'A photo', 'From your phone\'s photos', () async {
          final x = await pickHook('photo'); if (x == null || !c.mounted) return;
          await sendToCrew(c, CrewPayload(kind: 'photo', name: x.$1, bytes: () async => File(x.$2).readAsBytes()));
        }),
        row('send_video', Icons.videocam, 'A video', 'Streams phone to phone; they accept first', () async {
          final x = await pickHook('video'); if (x == null || !c.mounted) return;
          await sendToCrew(c, CrewPayload(kind: 'file', name: x.$1, src: PathSource(File(x.$2))));
        }),
        row('send_file', Icons.attach_file, 'A file', 'Any file: a PDF, a manual, a spreadsheet', () async {
          final r = await ExtHost.pick(); if (r == null || !c.mounted) return;
          final size = (r['size'] as num?)?.toInt() ?? -1; if (size < 0) { snack(c, 'Couldn\'t read that file\'s size'); return; }
          await sendToCrew(c, CrewPayload(kind: 'file', name: '${r['name']}', src: UriSource('${r['uri']}', size)));
        }),
        row('send_backup', Icons.backup_outlined, 'A full backup', 'Everything, to a new phone of yours. The vault only if you choose, still locked', () async { await sendFullTransferPanel(c); }),
        row('send_arcade', Icons.sports_esports, 'Arcade transfer', 'Games you imported, saves and save states, to your own phone', () async { await sendArcadePanel(c); }),
        const Divider(),
        Text('Jobs, assets, parts, documents and vault logins: open one and tap ⋮ › Send to team. Game saves: Arcade › the game ⋮. Controller presets: Arcade › Controllers › the preset.', style: Theme.of(d).textTheme.bodySmall),
      ]));
    });

/// Test hook: pick a photo or video → (name, path), or null.
Future<(String, String)?> Function(String what) pickHook = (what) async {
  try {
    final x = what == 'video' ? await ImagePicker().pickVideo(source: ImageSource.gallery) : await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85, maxWidth: 2400);
    return x == null ? null : (x.name, x.path);
  } catch (_) { return null; }
};


/// v2.39: Full transfer options. The vault goes only as its locked copy (the other phone asks for your vault passcode), after you
/// unlock it here and confirm; Arcade game files go along unless you turn them off. Then it is sent like any other Team Link file.
Future<void> sendFullTransferPanel(BuildContext c) async {
  final inv = await EmuStore.i.arcadeInventory(games: true);
  if (!c.mounted) return;
  var vault = false, games = inv.items.any((i) => i.role == 'rom');
  final vaultReady = VaultStore.i.isSetUp || VaultStore.i.unlocked || VaultStore.i.links.isNotEmpty;
  final go = await showPanel<bool>(context: c, title: 'Full transfer', builder: (d) => StatefulBuilder(builder: (d, set) => SingleChildScrollView(key: const Key('full_send_panel'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text('Jobs, parts, machines, procedures, documents, projects, shift, settings and Arcade saves.', style: Theme.of(d).textTheme.bodyMedium),
        SwitchListTile(key: const Key('full_send_vault'), contentPadding: EdgeInsets.zero, value: vault, onChanged: vaultReady ? (v) => set(() => vault = v) : null, title: const Text('Include the vault'), subtitle: Text(vaultReady ? 'Sent locked, as it is kept here. You type your vault passcode on the new phone to open it.' : 'No vault on this phone')),
        SwitchListTile(key: const Key('full_send_games'), contentPadding: EdgeInsets.zero, value: games, onChanged: inv.items.any((i) => i.role == 'rom') ? (v) => set(() => games = v) : null, title: const Text('Include my Arcade game files'), subtitle: Text(inv.items.any((i) => i.role == 'rom') ? '${inv.games} game${inv.games == 1 ? '' : 's'}, ${fmtBytes(inv.bytes)} of Arcade files' : 'No game files in Arcade')),
        Text(arcadeSendNote, key: const Key('full_send_note'), style: Theme.of(d).textTheme.bodySmall),
        const SizedBox(height: Space.m),
        Row(children: [
          Expanded(child: TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel'))),
          Expanded(flex: 2, child: FilledButton.icon(key: const Key('full_send_go'), onPressed: () => Navigator.pop(d, true), icon: const Icon(Icons.send, size: 18), label: oneLine('Choose who'))),
        ]),
      ]))));
  if (go != true || !c.mounted) return;
  if (vault && !await ensureVault(c)) return; // the vault must be unlocked here to be sent (and is confirmed again when you pick who)
  if (!c.mounted) return;
  await sendTargetToCrew(c, ShareTarget.full(sealVault: vault, gameFiles: games));
}
