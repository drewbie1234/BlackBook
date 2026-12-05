// v2.32 Crew security: this phone's keys, the signed team log, one-time invites and per-item encryption.
//
//   Device keys   each phone makes an Ed25519 (signing) and an X25519 (encryption) key pair once. The private halves
//                 live in flutter_secure_storage, which Android protects with a Keystore key (hardware-backed where
//                 the phone has it). They never leave the phone.
//   Team log      every change to a team (create, add, remove, leave, admin, rotate, rename) is an entry signed by
//                 the phone that made it. Every phone replays the same entries in the same order (Lamport count,
//                 then hash) and so agrees on who is in, who is admin and which team key is current. Entries that
//                 aren't signed by someone allowed to make them are ignored.
//   Team key      32 random bytes per "epoch". It is never sent in the clear: each copy is sealed to one member's
//                 X25519 key inside a log entry. When someone leaves or is removed an admin makes a new epoch sealed
//                 to everyone left, so nobody rescans anything.
//   Invites       one-time, short-lived: the QR has the team id, the admin's public key and a random secret, not the
//                 team key. The joiner proves the secret inside the encrypted link and the admin approves.
//   Items         each shared thing gets its own random content key, sealed either to the team key (anyone in the
//                 team) or to chosen people. Vault items can only go to chosen people. Items are signed by the author.
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'sec.dart';

// ───────────── secret storage ─────────────
abstract class SecretStore { Future<String?> read(String k); Future<void> write(String k, String? v); }
class MemorySecrets implements SecretStore {
  final m = <String, String>{};
  @override Future<String?> read(String k) async => m[k];
  @override Future<void> write(String k, String? v) async { if (v == null) { m.remove(k); } else { m[k] = v; } }
}
class KeystoreSecrets implements SecretStore {
  static const _s = FlutterSecureStorage();
  @override Future<String?> read(String k) => _s.read(key: k);
  @override Future<void> write(String k, String? v) => v == null ? _s.delete(key: k) : _s.write(key: k, value: v);
}

// ───────────── this phone ─────────────
class DeviceKeys {
  final EdKeys ed;
  final XKeys x;
  DeviceKeys(this.ed, this.x);
  String get id => deviceIdOf(ed.pub);
  static const _k = 'bb_device_keys_v232';
  static Future<DeviceKeys> make() async => DeviceKeys(await edFromSeed(rnd(32)), await xNew());
  static Future<DeviceKeys> loadOrCreate(SecretStore s) async {
    final j = await s.read(_k);
    if (j != null) { final m = jsonDecode(j) as Map; return DeviceKeys(await edFromSeed(unb64(m['ed'])), await xFromSeed(unb64(m['x']))); }
    final d = await make();
    await s.write(_k, jsonEncode({'ed': b64(d.ed.seed), 'x': b64(d.x.priv)}));
    return d;
  }
  /// Public card: binds the X25519 key and crew member id to the signing key.
  Future<KeyCard> card(String memberId, String name) async => KeyCard(id, ed.pub, x.pub, memberId, name, await sign(ed, KeyCard.msg(x.pub, memberId)));
}

/// A device's public identity. [sig] = Ed25519(ed, 'BBID2'‖x‖memberId).
class KeyCard {
  final String dev, mid, name;
  final Uint8List ed, x, sig;
  const KeyCard(this.dev, this.ed, this.x, this.mid, this.name, this.sig);
  static List<int> msg(List<int> x, String mid) => [...utf8.encode('BBID2'), ...x, ...utf8.encode(mid)];
  Map<String, dynamic> toJson() => {'dev': dev, 'ed': b64(ed), 'x': b64(x), 'mid': mid, 'name': name, 'sig': b64(sig)};
  static KeyCard fromJson(Map j) => KeyCard('${j['dev']}', unb64('${j['ed']}'), unb64('${j['x']}'), '${j['mid']}', _clip('${j['name'] ?? ''}'), unb64('${j['sig']}'));
  Future<bool> valid() async => ed.length == 32 && x.length == 32 && dev == deviceIdOf(ed) && await verify(ed, msg(x, mid), sig);
}
/// Max base64 length of the team photo (~30 KB JPEG).
const kTeamPhotoMax = 40000;
String _clip(String s) => s.length > 40 ? s.substring(0, 40) : s;

// ───────────── log ─────────────
class Entry {
  final String raw; // the exact signed body (JSON)
  final Uint8List sig;
  late final Map<String, dynamic> body = Map<String, dynamic>.from(jsonDecode(raw) as Map);
  late final String hash = b64(sha256(utf8.encode(raw)).sublist(0, 16));
  Entry(this.raw, this.sig);
  String get op => '${body['op']}';
  String get by => '${body['by']}';
  int get lc => (body['lc'] as num? ?? 0).toInt();
  Map<String, dynamic> toJson() => {'b': raw, 's': b64(sig)};
  static Entry fromJson(Map j) => Entry('${j['b']}', unb64('${j['s']}'));
  Future<bool> sigOk() async { try { return deviceIdOf(unb64('${body['ed']}')) == by && await verify(unb64('${body['ed']}'), utf8.encode(raw), sig); } catch (_) { return false; } }
}

class Mem { final KeyCard card; bool admin; Mem(this.card, this.admin); }

/// Everything a phone knows about one v2 team. Replaying [entries] gives [members], [admins], [name], keys.
class Team2 {
  final String teamId;
  final DeviceKeys me;
  String? root; // hash of the create entry this phone trusts
  final entries = <String, Entry>{};
  final _sigOk = <String, bool>{};
  // derived
  final members = <String, Mem>{};
  String name = 'My team';
  /// v2.33.3: team photo (small JPEG, base64), set by an admin; '' = initials badge.
  String photo = '';
  String epoch = '';
  final keys = <String, Uint8List>{}; // epoch → team key (only the ones sealed to me)
  final _holders = <String, Set<String>>{}; // epoch → devices it was sealed to
  final removed = <String>{};
  // A readmission is a new membership, so old signed actions cannot become
  // valid again. Empty generations retain compatibility for original members.
  final _generations = <String, String>{};
  final _departures = <String, String>{}; // device → latest effective leave/remove
  /// Historical revocations must keep the old shared crew key disabled, even
  /// after every departed device has been explicitly admitted again.
  bool get hasRevocations => _departures.isNotEmpty;
  bool get joined => members.containsKey(me.id);
  bool get amAdmin => members[me.id]?.admin ?? false;
  Uint8List? get teamKey => keys[epoch];
  /// Admin only: invites made on this phone (id → secret, expiry, used).
  final invites = <String, Map<String, dynamic>>{};
  Team2(this.teamId, this.me);

  int get _lc => entries.values.fold(0, (a, e) => math.max(a, e.lc));

  Future<Entry> _make(String op, Map<String, dynamic> f) async {
    final gen = _generations[me.id] ?? '';
    final raw = jsonEncode({'v': 2, 'team': teamId, 'op': op, 'by': me.id, 'ed': b64(me.ed.pub), 'at': DateTime.now().millisecondsSinceEpoch, 'lc': _lc + 1, 'nn': b64(rnd(6)), if (gen.isNotEmpty) 'gen': gen, ...f});
    return Entry(raw, await sign(me.ed, utf8.encode(raw)));
  }

  Future<Map<String, String>> _wrap(Uint8List key, Iterable<KeyCard> to) async => {for (final c in to) c.dev: b64(await sealTo(c.x, key, ctx: 'BBTEAMKEY2|$teamId'))};

  /// Founder: a new team (or an upgraded v1 crew keeping its id).
  static Future<Team2> create(String teamId, String name, DeviceKeys me, KeyCard myCard) async {
    final t = Team2(teamId, me);
    final k = rnd(32), ep = b64(rnd(8));
    final e = await t._make('create', {'name': name, 'member': myCard.toJson(), 'key': {'ep': ep, 'w': await t._wrap(k, [myCard])}});
    t.root = e.hash;
    await t.addEntries([e]);
    return t;
  }

  Future<Entry> _append(String op, Map<String, dynamic> f) async { final e = await _make(op, f); await addEntries([e]); if (!entries.containsKey(e.hash)) throw 'Not allowed'; return e; }

  /// Admin: add an approved device. It gets the current team key sealed to it.
  Future<Entry> add(KeyCard c, {bool admin = false}) async {
    if (!amAdmin) throw 'Only an admin can add people';
    if (!await c.valid()) throw 'That phone\'s key card is damaged';
    final after = removed.contains(c.dev) ? _departures[c.dev] : null;
    // An explicit readmission starts a fresh epoch. It grants current/future
    // access without giving the returning device keys from its absence.
    final key = after == null
        ? {'ep': epoch, 'w': await _wrap(teamKey!, [c])}
        : {'ep': b64(rnd(8)), 'w': await _wrap(rnd(32), [...members.values.map((m) => m.card), c])};
    final e = await _append('add', {'member': c.toJson(), 'admin': admin, if (after != null) ...{'after': after, 'keep': _keepOf(c.dev)}, 'key': key});
    if (!isMember(c)) throw 'The team changed while adding that phone. Try again';
    return e;
  }

  Future<Map<String, dynamic>> _newKeyFor(Iterable<String> devs) async {
    final k = rnd(32);
    return {'ep': b64(rnd(8)), 'w': await _wrap(k, [for (final d in devs) members[d]!.card])};
  }

  /// Admin: remove someone. A new team key goes to everyone left in the same signed entry.
  Future<Entry> remove(String dev) async {
    if (!amAdmin) throw 'Only an admin can remove people';
    if (!members.containsKey(dev) || dev == me.id) throw 'Can\'t remove that phone';
    return _append('remove', {'dev': dev, 'keep': _keepOf(dev), 'key': await _newKeyFor(members.keys.where((d) => d != dev))});
  }

  /// Leave. If I'm the last admin, [next] (or the longest-standing member) becomes admin.
  Future<Entry> leave() async {
    String? next;
    if (amAdmin && members.values.where((m) => m.admin).length == 1) next = members.keys.where((d) => d != me.id).firstOrNull;
    return _append('leave', {'dev': me.id, 'next': ?next});
  }

  Future<Entry> setAdmin(String dev, bool on) async { if (!amAdmin) throw 'Only an admin can do that'; return _append('admin', {'dev': dev, 'on': on}); }
  /// v2.33.3: admin only. [img] base64 JPEG ('' removes it). Older versions ignore this entry.
  Future<Entry> setPhoto(String img) async { if (!amAdmin) throw 'Only an admin can do that'; if (img.length > kTeamPhotoMax) throw 'Photo too large'; return _append('photo', {'img': img}); }
  Future<Entry> rename(String n) async { if (!amAdmin) throw 'Only an admin can do that'; return _append('rename', {'name': _clip(n)}); }

  /// Admin: the current key is held by someone who has left → seal a new one to everyone still in.
  /// Also when a member doesn't hold the current key (added at the same time as a rotation elsewhere).
  bool get needsRotation { final h = _holders[epoch] ?? {}; return h.any((d) => !members.containsKey(d)) || members.keys.any((d) => !h.contains(d)); }
  Future<Entry?> rotateIfNeeded() async {
    if (!amAdmin || !needsRotation) return null;
    final gone = (_holders[epoch] ?? {}).where((d) => !members.containsKey(d)).toList();
    return _append('rotate', {'keep': {for (final d in gone) d: _keepOf(d)}, 'key': await _newKeyFor(members.keys)});
  }
  Future<Entry> rotate() async { if (!amAdmin) throw 'Only an admin can do that'; return _append('rotate', {'keep': const {}, 'key': await _newKeyFor(members.keys)}); }

  List<String> _keepOf(String dev) => [for (final e in entries.values) if (e.by == dev && (e.body['gen'] ?? '') == (_generations[dev] ?? '')) e.hash];

  /// Merge entries from another phone (or storage) and replay. Returns how many were new.
  Future<int> addEntries(Iterable<Entry> es) async {
    var n = 0;
    for (final e in es) {
      if (entries.containsKey(e.hash)) continue;
      if (e.body['team'] != teamId || e.body['v'] != 2) continue;
      final ok = _sigOk[e.hash] ??= await e.sigOk();
      if (!ok) continue;
      entries[e.hash] = e; n++;
    }
    if (n > 0 || members.isEmpty) await _replay();
    return n;
  }

  List<Entry> get ordered => entries.values.toList()..sort((a, b) => a.lc != b.lc ? a.lc.compareTo(b.lc) : a.hash.compareTo(b.hash));

  Future<void> _replay() async {
    var banned = <String>{};
    for (var pass = 0; pass < 6; pass++) {
      final nb = await _run(banned);
      if (nb.length == banned.length) break;
      banned = nb;
    }
    // drop entries that never became valid (they'd only take space)
  }

  /// One replay. Returns entries to ignore: those a removed/left device made after its removal was decided.
  Future<Set<String>> _run(Set<String> banned) async {
    members.clear(); keys.clear(); _holders.clear(); removed.clear(); _generations.clear(); _departures.clear(); epoch = ''; name = 'My team'; photo = '';
    final out = {...banned};
    var started = false;
    for (final e in ordered) {
      if (banned.contains(e.hash)) continue;
      final b = e.body;
      if (!started) {
        if (e.op != 'create' || (root != null && e.hash != root)) continue;
        final c = KeyCard.fromJson(b['member']);
        if (c.dev != e.by || !await c.valid()) continue;
        root ??= e.hash;
        started = true;
        name = _clip('${b['name']}');
        members[c.dev] = Mem(c, true);
        await _key(b['key']);
        continue;
      }
      final by = members[e.by];
      if (by == null) continue; // not (or no longer) a member
      if ((b['gen'] ?? '') != (_generations[e.by] ?? '')) continue;
      switch (e.op) {
        case 'add':
          if (!by.admin) continue;
          final c = KeyCard.fromJson(b['member']);
          if (!await c.valid()) continue;
          final readmitting = removed.contains(c.dev);
          if (readmitting) {
            if (b['after'] != _departures[c.dev] || b['after'] is! String || b['keep'] is! List) continue;
            final k = b['key'];
            if (k is! Map || k['ep'] == epoch || k['w'] is! Map || !(k['w'] as Map).containsKey(c.dev)) continue;
            // A leave may not yet have reached a rotating admin. Freeze the
            // departed generation here too, before replacing its generation.
            out.addAll(_after(c.dev, b['keep']));
            removed.remove(c.dev);
            _generations[c.dev] = e.hash;
          } else if (b.containsKey('after')) {
            // Concurrent approvals of one departure choose the first effective
            // entry in the shared log order; they cannot reset its generation.
            continue;
          }
          members[c.dev] = Mem(c, b['admin'] == true);
          if (readmitting) {
            await _key(b['key']);
          } else {
            await _key(b['key'], only: {c.dev}, sameEpoch: true);
          }
        case 'remove':
          final d = '${b['dev']}';
          if (!by.admin || !members.containsKey(d) || d == e.by) continue;
          members.remove(d); removed.add(d);
          _departures[d] = e.hash;
          out.addAll(_after(d, b['keep']));
          await _key(b['key']);
        case 'leave':
          if ('${b['dev']}' != e.by) continue;
          final nx = b['next'] == null ? null : members['${b['next']}'];
          members.remove(e.by); removed.add(e.by);
          _departures[e.by] = e.hash;
          if (nx != null && by.admin) nx.admin = true;
        case 'rotate':
          if (!by.admin) continue;
          final k = b['keep'] is Map ? b['keep'] as Map : const {};
          for (final d in k.keys) { if (removed.contains(d)) out.addAll(_after('$d', k[d])); }
          await _key(b['key']);
        case 'admin':
          final m = members['${b['dev']}'];
          if (!by.admin || m == null) continue;
          if (b['on'] != true && members.values.where((x) => x.admin).length == 1 && m.admin) continue; // keep one admin
          m.admin = b['on'] == true;
        case 'rename':
          if (by.admin) name = _clip('${b['name']}');
        case 'photo':
          final img = '${b['img'] ?? ''}';
          if (by.admin && img.length <= kTeamPhotoMax) photo = img;
      }
    }
    return out;
  }

  /// Entries [dev] made that the remover/rotater didn't know of when it decided: ignored (a removed phone can't backdate changes).
  Set<String> _after(String dev, Object? keep) {
    final k = keep is List ? {for (final x in keep) '$x'} : <String>{};
    final gen = _generations[dev] ?? '';
    return {for (final e in entries.values) if (e.by == dev && (e.body['gen'] ?? '') == gen && !k.contains(e.hash)) e.hash};
  }

  Future<void> _key(Object? k, {Set<String>? only, bool sameEpoch = false}) async {
    if (k is! Map) return;
    final ep = '${k['ep']}';
    final w = k['w'] is Map ? Map<String, dynamic>.from(k['w']) : <String, dynamic>{};
    if (sameEpoch && ep != epoch) return;
    final holders = _holders.putIfAbsent(ep, () => {});
    for (final d in w.keys) { if (only == null || only.contains(d)) holders.add(d); }
    if (!sameEpoch) epoch = ep;
    final mine = w[me.id];
    if (mine != null && (only == null || only.contains(me.id))) {
      try { keys[ep] = await openFrom(me.x, unb64('$mine'), ctx: 'BBTEAMKEY2|$teamId'); } catch (_) {}
    }
  }

  /// Is this card a current member (same keys as in the log)?
  bool isMember(KeyCard c) { final m = members[c.dev]; return m != null && ctEq(m.card.ed, c.ed) && ctEq(m.card.x, c.x); }

  // ── invites ──
  static const inviteLife = Duration(minutes: 15);
  /// Admin: a one-time invite. The QR text holds no team key.
  Future<String> newInvite({DateTime? now, List<String> hints = const []}) async {
    if (!amAdmin) throw 'Only an admin can invite people';
    final id = b64(rnd(6)), secret = rnd(16), exp = (now ?? DateTime.now()).add(inviteLife).millisecondsSinceEpoch;
    invites[id] = {'s': b64(secret), 'x': exp, 'used': false};
    return 'BBINV2:${b64(utf8.encode(jsonEncode({'t': teamId, 'n': name, 'a': me.id, 'ae': b64(me.ed.pub), 'i': id, 's': b64(secret), 'x': exp, if (hints.isNotEmpty) 'h': hints.take(4).toList()})))}';
  }
  /// Admin: check a join proof. [h] is the link's handshake hash; the proof is HMAC(secret, h) so it can't be replayed.
  String? checkJoin(String inviteId, Uint8List proof, Uint8List h, {DateTime? now}) {
    final i = invites[inviteId];
    if (i == null) return 'That invite isn\'t from this phone';
    if (i['used'] == true) return 'That invite was already used';
    if ((now ?? DateTime.now()).millisecondsSinceEpoch > (i['x'] as num)) return 'That invite has run out. Make a new one';
    if (!ctEq(hmac256(unb64(i['s']), h), proof)) return 'Invite check failed';
    return null;
  }
  void useInvite(String id) => invites[id]?['used'] = true;

  // ── persistence ──
  Map<String, dynamic> toJson() => {'team': teamId, 'root': root, 'e': [for (final e in ordered) e.toJson()], 'inv': invites};
  static Future<Team2> fromJson(Map j, DeviceKeys me) async {
    final t = Team2('${j['team']}', me)..root = j['root'];
    (j['inv'] as Map? ?? {}).forEach((k, v) => t.invites['$k'] = Map<String, dynamic>.from(v));
    await t.addEntries([for (final e in (j['e'] as List? ?? [])) Entry.fromJson(e)]);
    return t;
  }
}

/// What the joiner reads from an invite QR.
class Invite {
  final String teamId, teamName, adminDev, id;
  final Uint8List adminEd, secret;
  final int expires;
  /// v2.37: where the admin's phone was reachable when the QR was made ("ip:port" on Wi-Fi). Older phones ignore it.
  final List<String> hints;
  const Invite(this.teamId, this.teamName, this.adminDev, this.adminEd, this.id, this.secret, this.expires, [this.hints = const []]);
  static bool looksLike(String s) => s.trim().startsWith('BBINV2:');
  static Invite parse(String code) {
    final c = code.trim();
    if (!looksLike(c)) throw 'That isn\'t a Black Book team invite';
    try {
      final j = jsonDecode(utf8.decode(unb64(c.substring(7)))) as Map;
      final i = Invite('${j['t']}', _clip('${j['n']}'), '${j['a']}', unb64('${j['ae']}'), '${j['i']}', unb64('${j['s']}'), (j['x'] as num).toInt(),
          [for (final h in (j['h'] as List? ?? const [])) if ('$h'.length < 40 && RegExp(r'^[0-9.]+:[0-9]{1,5}$').hasMatch('$h')) '$h']);
      if (i.secret.length != 16 || i.adminEd.length != 32 || deviceIdOf(i.adminEd) != i.adminDev) throw 0;
      return i;
    } catch (_) { throw 'That invite is damaged'; }
  }
  bool expired([DateTime? now]) => (now ?? DateTime.now()).millisecondsSinceEpoch > expires;
  Uint8List proof(Uint8List h) => hmac256(secret, h);
}

// ───────────── items ─────────────
/// Kinds that hold secrets: never sealed to the whole team.
const kPrivateKinds = {'vault'};

/// An encrypted, signed thing to share. Header is signed with the ciphertext hash, so nothing can be swapped.
class SealedItem {
  final Map<String, dynamic> head; // id, kind, name, author, ed, at, to ('team' + ep | 'people'), wraps
  final Uint8List ct; // nonce‖ciphertext‖tag under the content key
  final Uint8List sig;
  SealedItem(this.head, this.ct, this.sig);
  String get kind => '${head['kind']}';
  static List<int> _signed(Map head, Uint8List ct) => utf8.encode('BBITEM2|${jsonEncode(head)}|${b64(sha256(ct))}');
  Map<String, dynamic> toJson() => {'h': head, 'c': b64(ct), 's': b64(sig)};
  static SealedItem fromJson(Map j) => SealedItem(Map<String, dynamic>.from(j['h']), unb64('${j['c']}'), unb64('${j['s']}'));

  /// Seal [data]. [to] = null → the team key (anyone in the team); otherwise exactly those devices.
  /// Vault items need [to] and [confirm] (the user said yes to who gets it).
  static Future<SealedItem> make(Team2 t, {required String kind, required String name, required Uint8List data, List<KeyCard>? to, Future<bool> Function(List<KeyCard> to)? confirm}) async {
    if (kPrivateKinds.contains(kind)) {
      if (to == null || to.isEmpty) throw 'Vault items only go to people you pick, never the whole team';
      if (confirm == null || !await confirm(to)) throw 'Not sent';
    }
    final ck = rnd(32), id = b64(rnd(9));
    final Map<String, dynamic> dest;
    if (to == null) {
      final k = t.teamKey; if (k == null) throw 'No team key on this phone yet';
      dest = {'to': 'team', 'ep': t.epoch, 'w': b64(await seal(k, ck, aad: utf8.encode('BBCK2|$id')))};
    } else {
      dest = {'to': 'people', 'w': {for (final c in to) c.dev: b64(await sealTo(c.x, ck, ctx: 'BBCK2|$id'))}};
    }
    final head = {'v': 2, 'id': id, 'kind': kind, 'name': _clip(name), 'team': t.teamId, 'author': t.me.id, 'ed': b64(t.me.ed.pub), 'at': DateTime.now().millisecondsSinceEpoch, ...dest};
    final ct = await seal(ck, data, aad: utf8.encode('BBITEM2|$id'));
    return SealedItem(head, ct, await sign(t.me.ed, _signed(head, ct)));
  }

  /// Check the author's signature (and that the author is or was in the team), then decrypt with my key.
  Future<Uint8List> openWith(Team2 t) async {
    final ed = unb64('${head['ed']}');
    if (deviceIdOf(ed) != head['author'] || !await verify(ed, _signed(head, ct), sig)) throw 'Signature check failed';
    final a = t.members[head['author']];
    final known = a != null ? ctEq(a.card.ed, ed) : t.entries.values.any((e) => e.by == head['author']);
    if (!known) throw 'Not from someone in this team';
    final id = '${head['id']}';
    Uint8List ck;
    if (head['to'] == 'team') {
      final k = t.keys['${head['ep']}']; if (k == null) throw 'This phone doesn\'t have that team key';
      ck = await open(k, unb64('${head['w']}'), aad: utf8.encode('BBCK2|$id'));
    } else {
      final w = (head['w'] as Map)[t.me.id]; if (w == null) throw 'Not addressed to this phone';
      ck = await openFrom(t.me.x, unb64('$w'), ctx: 'BBCK2|$id');
    }
    return open(ck, ct, aad: utf8.encode('BBITEM2|$id'));
  }
}
