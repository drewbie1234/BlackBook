// v2.20 – Crew Link: a small, generic, local-only link layer between crew phones. No server, no internet.
//
//   Transport  (Nearby Connections, local Wi-Fi/hotspot, in-memory for tests): find peers, open a raw byte pipe.
//   Frames     chunked messages, so any size goes over transports with a per-message cap (Nearby BYTES: 32 KB).
//   Session    v2.32: when both phones have the v2.32 app, a Noise XX handshake (X25519, AES-256-GCM, SHA-256)
//              gives fresh keys per link (forward secrecy) and proves each phone's own key. A team member is
//              checked against the signed team log (no code to compare); a join is checked against a one-time
//              invite and approved by an admin. An older phone on the same crew still links the v2.20 way
//              (crew key + 4-digit code) until the crew drops its old key.
//              Bulk data (file chunks) is already end-to-end encrypted with its own key, so it goes as binary
//              frames without a second layer of encryption.
//   Channels   typed message channels ('sync', 'files', 'cable' …) plug in by name.
//
// See docs/crewlink.md.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import '../crewsec/noise.dart';
import '../crewsec/sec.dart' as sec;
import '../crewsec/team2.dart';
import '../vault_crypto.dart' as vc;
import 'nearby_status.dart';
// ───────────────────────── transports ─────────────────────────
/// A phone seen by a transport. [id] is transport-specific.
class PeerInfo {
  final String id, name, transport;
  const PeerInfo(this.id, this.name, this.transport);
}

/// A raw, ordered, reliable byte pipe. Each [send] is delivered as one frame (transports may cap the frame size).
/// v2.38.2: a pipe that can say how it ended ('the other phone closed the connection', 'socket error: … errno = 104'), for the debug log.
abstract class EndReason { String get endReason; }

abstract class LinkConn {
  String get peerName;

  Stream<Uint8List> get frames;
  Future<void> send(Uint8List frame);
  Future<void> close();
}

abstract class LinkTransport {
  String get name;
  /// Largest frame this transport sends in one go.
  int get maxFrame;
  /// v2.32: largest frame a v2.32 phone on this transport accepts (bulk data). Old phones get [maxFrame].
  int get bulkFrame;
  Stream<PeerInfo> get found;
  Stream<LinkConn> get incoming;
  /// [tag] is a short public hash of the crew id so only the same crew is listed (never the key).
  Future<void> start({required String me, required String tag});
  Future<LinkConn> connect(PeerInfo p);
  Future<void> stop();
}

/// v2.37: a transport that can advertise only or discover only (the admin advertises, a joiner discovers).
abstract class RoleAware { void setRole({required bool advertise, required bool discover}); }
/// A running transport can change discovery roles without disconnecting its byte pipes.
abstract class LiveRoleAware { Future<void> refreshRole(); }
/// v2.37: a transport that can tell a joiner where to reach this phone directly (LAN "ip:port"), carried in the invite QR.
abstract class ReachHints { List<String> get reach; }

// ───────────────────────── framing / chunking ─────────────────────────
/// Frame: 'BL' | ver(1) | msgId(4) | index(2) | count(2) | payload.
class Chunker {
  static const header = 11;
  /// v1 phones accept up to 8 MB per message; v2 bulk messages are ~1 MB, so this only bounds memory.
  static const maxMessage = 18 << 20;
  static List<Uint8List> split(int msgId, Uint8List data, int maxFrame) {
    final per = math.max(1, maxFrame - header);
    final count = math.max(1, (data.length + per - 1) ~/ per);
    if (count > 0xFFFF) throw ArgumentError('message too large');
    return [for (var i = 0; i < count; i++) _frame(msgId, i, count, data, i * per, math.min(data.length, (i + 1) * per))];
  }
  static Uint8List _frame(int id, int i, int count, Uint8List d, int s, int e) {
    final f = Uint8List(header + e - s);
    f..[0] = 0x42..[1] = 0x4C..[2] = 1
      ..[3] = (id >> 24) & 255..[4] = (id >> 16) & 255..[5] = (id >> 8) & 255..[6] = id & 255
      ..[7] = (i >> 8) & 255..[8] = i & 255..[9] = (count >> 8) & 255..[10] = count & 255;
    f.setRange(header, f.length, d, s);
    return f;
  }
}

/// Reassembles chunked frames (any order); drops malformed or oversized messages.
class Reassembler {
  static const maxPending = 8;
  static const maxFragments = 0x10000;
  static const idleLimit = Duration(seconds: 30);
  final _parts = <int, List<Uint8List?>>{};
  final _size = <int, int>{};
  final _touched = <int, DateTime>{};
  final DateTime Function() _now;
  int _slots = 0, _bytes = 0;
  Reassembler({DateTime Function()? now}) : _now = now ?? DateTime.now;
  void _drop(int id) {
    _slots -= _parts.remove(id)?.length ?? 0;
    _bytes -= _size.remove(id) ?? 0;
    _touched.remove(id);
  }
  Uint8List? add(Uint8List f) {
    final now = _now();
    for (final id in _touched.keys.toList()) { if (now.difference(_touched[id]!) >= idleLimit) _drop(id); }
    if (f.length < Chunker.header || f[0] != 0x42 || f[1] != 0x4C || f[2] != 1) return null;
    final id = (f[3] << 24) | (f[4] << 16) | (f[5] << 8) | f[6];
    final idx = (f[7] << 8) | f[8], count = (f[9] << 8) | f[10];
    if (count == 0 || idx >= count) return null;
    final payloadSize = f.length - Chunker.header;
    if (payloadSize > Chunker.maxMessage) return null;
    if (count == 1) { _drop(id); return Uint8List.sublistView(f, Chunker.header); }
    if (!_parts.containsKey(id)) {
      if (_parts.length >= maxPending || _slots + count > maxFragments || _bytes + payloadSize > Chunker.maxMessage) return null;
      _parts[id] = List<Uint8List?>.filled(count, null);
      _slots += count;
    }
    final parts = _parts[id]!;
    if (parts.length != count) { _drop(id); return null; }
    if (parts[idx] == null) {
      if (_bytes + payloadSize > Chunker.maxMessage) { _drop(id); return null; }
      parts[idx] = Uint8List.sublistView(f, Chunker.header);
      _size[id] = (_size[id] ?? 0) + parts[idx]!.length;
      _bytes += payloadSize;
      _touched[id] = now;
    }
    if (parts.any((p) => p == null)) return null;
    final out = Uint8List(_size[id]!);
    _drop(id);
    var o = 0;
    for (final p in parts) { out.setRange(o, o + p!.length, p); o += p.length; }
    return out;
  }
}

// ───────────────────────── crew identity ─────────────────────────
/// v2.32: this phone's keys and team, shared by all sessions. Owned by the Team store.
class LinkSec {
  final DeviceKeys dev;
  final KeyCard card;
  Team2? team;
  /// Set while joining from an invite QR.
  Invite? joining;
  /// Save after the team log changed.
  Future<void> Function()? changed;
  /// A team arrived over the link: a join was approved, or an upgraded crew adopted this phone. Return true to take it.
  Future<bool> Function(Team2 t, LinkSession s)? adopt;
  /// The log says this phone was removed.
  Future<void> Function()? removed;
  LinkSec(this.dev, this.card);
}

class CrewIdentity {
  final String crewId, me, myName;
  final Uint8List key; // v1: 32-byte crew key, shared by QR. Empty once the crew has dropped it.
  final LinkSec? sec;
  const CrewIdentity({required this.crewId, required this.key, required this.me, required this.myName, this.sec});
  /// Public, non-secret tag used in discovery so other crews' phones aren't listed.
  String get tag => sha256.convert(utf8.encode('bbcrew:$crewId')).toString().substring(0, 8);
}

Uint8List hmac(List<int> key, List<int> msg) => Uint8List.fromList(Hmac(sha256, key).convert(msg).bytes);

/// 4 digits both phones show, from the session key: they match only if both hold the crew key and see the same nonces.
String codeFrom(Uint8List sessionKey) {
  final h = hmac(sessionKey, utf8.encode('code'));
  return (((h[0] << 16) | (h[1] << 8) | h[2]) % 10000).toString().padLeft(4, '0');
}

bool _eq(List<int> a, List<int> b) { if (a.length != b.length) return false; var d = 0; for (var i = 0; i < a.length; i++) { d |= a[i] ^ b[i]; } return d == 0; }

// ───────────────────────── session ─────────────────────────
enum SessionState { handshake, confirm, open, closed }

class LinkMessage {
  final String channel, type;
  final Map<String, dynamic> body;
  const LinkMessage(this.channel, this.type, this.body);
}

/// How a session was checked. v1: crew key (old app). legacy: v2 link, old crew key + code. member: both in the
/// signed team log, no code. join: a one-time invite, approved by an admin.
enum LinkMode { v1, legacy, member, join }

/// One encrypted conversation with one peer.
class LinkSession {
  final LinkConn conn;
  final CrewIdentity id;
  final int maxFrame;
  final CrewLink hub;
  final int _bulkFrame;
  SessionState state = SessionState.handshake;
  String peerId = '', peerName = '';
  String? error;
  Uint8List? _key;
  final _nonce = vc.randomBytes(16);
  Uint8List? _peerNonce;
  bool _iConfirmed = false, _theyConfirmed = false;
  int _msg = 0;
  final _re = Reassembler();
  final _code = Completer<String>();
  final _opened = Completer<void>();
  StreamSubscription? _sub;
  // v2
  LinkMode mode = LinkMode.v1;
  Noise? _noise;
  CipherState? _tx, _rx;
  /// Handshake hash: the same on both phones only if nobody is in the middle.
  Uint8List? hh;
  KeyCard? peerCard;
  /// Set on an admin's phone while someone asks to join (the confirm is the approval).
  KeyCard? joinRequest;
  bool _welcomed = false;
  bool _joinLink = false;
  int frame;
  /// v2.37: this phone opened the connection (used to keep one of two links to the same phone).
  bool outgoing = false;
  /// v2.37: 'nearby' or 'wifi'.
  String transport = '';
  /// v2.37: backoff key of the connect that made this session.
  String? retryKey;
  DateTime _lastRx = DateTime.now();
  DateTime? _openedAt;
  bool _peerPings = false;
  Timer? _step, _hb;
  /// v2.37: one timer per step. Fires unless the link opened (or closed) first.
  void _arm(Duration d, String why) {
    _step?.cancel();
    _step = Timer(d, () { if (state != SessionState.open && state != SessionState.closed) unawaited(_close(why)); });
  }
  LinkSession(this.conn, this.id, this.maxFrame, this.hub, [int? bulkFrame]) : _bulkFrame = bulkFrame ?? maxFrame, frame = maxFrame {
    // the incoming side may never await these: don't let a refused pairing become an unhandled error
    _opened.future.catchError((_) {});
    _code.future.catchError((_) => '');
  }

  bool get v2 => mode != LinkMode.v1;
  Future<String> get code => _code.future;
  Future<void> get opened => _opened.future;
  LinkSec? get _sec => id.sec;

  Future<void> start() async {
    _arm(CrewLink.handshakeLimit, 'The other phone didn\'t answer in time');
    _sub = conn.frames.listen((f) { _rq = _rq.then((_) => _frame(f)); }, onDone: () { _rq = _rq.then((_) => _close('disconnected')); }, onError: (_) => _close('link error'));
    await _raw({'t': 'hello', 'crew': id.tag, 'id': id.me, 'name': id.myName, 'n': base64.encode(_nonce), if (_sec != null) 'v2': 1, if (_sec != null) 'mf': _bulkFrame});
  }
  Future<void> _rq = Future.value();
  Future<void> _lock = Future.value();
  /// Whole messages go out one at a time, so the receiver decrypts them in the order they were encrypted.
  Future<void> _locked(Future<void> Function() f) { final r = _lock.then((_) => f()); _lock = r.catchError((_) {}); return r; }
  Future<void> _out(int kind, Uint8List body) async {
    final m = Uint8List(body.length + 1)..[0] = kind..setRange(1, body.length + 1, body);
    for (final f in Chunker.split(_msg++, m, frame)) { await conn.send(f); }
  }

  Future<void> _raw(Map<String, dynamic> j) => _locked(() => _out(0, Uint8List.fromList(utf8.encode(jsonEncode(j)))));
  Future<void> _sealed(Map<String, dynamic> j) => _locked(() async {
        if (v2) { await _out(4, await _tx!.encrypt(const [], utf8.encode(jsonEncode(j)))); return; }
        await _out(1, vc.sealBytes(_key!, Uint8List.fromList(utf8.encode(jsonEncode(j)))));
      });

  Future<void> _frame(Uint8List f) async {
    if (state == SessionState.closed) return;
    _lastRx = DateTime.now();
    final m = _re.add(f);
    if (m == null || m.isEmpty) return;
    try {
      switch (m[0]) {
        case 0: await _plain(jsonDecode(utf8.decode(Uint8List.sublistView(m, 1))) as Map);
        case 1:
          if (_key == null || v2) return;
          await _secure(jsonDecode(utf8.decode(vc.openBytes(_key!, m.sublist(1)))) as Map); // throws on a wrong key / tampering
        case 3: await _hs(Uint8List.sublistView(m, 1));
        case 4:
          if (_rx == null) return;
          await _secure(jsonDecode(utf8.decode(await _rx!.decrypt(const [], Uint8List.sublistView(m, 1)))) as Map);
        case 2:
          if (state != SessionState.open || !v2 || m.length < 2) return;
          if (!hub._authorized(this)) { await _close('That phone has left the team'); return; }
          final n = m[1];
          if (m.length < 2 + n) return;
          final ch = utf8.decode(Uint8List.sublistView(m, 2, 2 + n));
          await hub.channels[ch]?.onBulk(this, Uint8List.sublistView(m, 2 + n));
      }
    } catch (e) {
      await _close(e is String ? e : 'Couldn\'t read the other phone. Are you on the same team?');
    }
  }

  Future<void> _plain(Map j) async {
    if (j['t'] != 'hello' || state != SessionState.handshake || _peerNonce != null) return;
    if (j['crew'] != id.tag) { await _close('That phone is on a different team. Scan their team QR first.'); return; }
    peerId = '${j['id']}'; peerName = '${j['name']}';
    _peerNonce = base64.decode(j['n']);
    if (_peerNonce!.length != 16) { await _close('Invalid link hello'); return; }
    if (hub._dedupe(this)) return;
    final a = base64.encode(_nonce), b = base64.encode(_peerNonce!);
    final ns = (a.compareTo(b) < 0 ? [a, b] : [b, a]).join('|');
    if (_sec != null && j['v2'] == 1) {
      mode = LinkMode.legacy; // until auth says more
      final mf = (j['mf'] as num? ?? maxFrame).toInt();
      frame = math.max(maxFrame, math.min(mf, _bulkFrame));
      _noise = Noise(initiator: a.compareTo(b) < 0, s: _sec!.dev.x, prologue: utf8.encode('BBLINK2|${id.tag}|$ns'));
      if (_noise!.initiator) await _locked(() async => _out(3, await _noise!.write()));
      return;
    }
    if (id.key.length != 32) { await _close('That phone needs the latest Black Book to link with this team.'); return; }
    _key = hmac(id.key, utf8.encode('BBLINK1|$ns'));
    // proof: only someone with the crew key can produce this tag for the peer's nonce
    await _sealed({'t': 'proof', 'p': base64.encode(hmac(_key!, [..._peerNonce!, ...utf8.encode(id.me)]))});
  }

  // ── v2 handshake ──
  Future<void> _hs(Uint8List m) async {
    final n = _noise; if (n == null || n.done) return;
    await n.read(m);
    if (!n.done) await _locked(() async => _out(3, await n.write()));
    if (!n.done) return;
    hh = n.h;
    final (tx, rx) = n.split(); _tx = tx; _rx = rx;
    final s = _sec!, t = s.team;
    // v2.35.1: an invite being used wins (a joiner whose phone had made its own one-person team was treated as a member of it and refused)
    final my = s.joining != null ? LinkMode.join : t != null && t.joined ? LinkMode.member : LinkMode.legacy;
    await _sealed({'t': 'auth', 'card': s.card.toJson(), 'mode': my.name, 'team': id.crewId,
      if (my == LinkMode.member) 'e': [for (final e in t!.ordered) e.toJson()],
      if (my == LinkMode.join) 'inv': s.joining!.id, if (my == LinkMode.join) 'p': sec.b64(s.joining!.proof(hh!)),
      if (id.key.length == 32) 'lp': sec.b64(hmac(id.key, [...utf8.encode('BBLEGACY2'), ...hh!]))});
  }

  Future<void> _auth(Map j) async {
    final s = _sec!, c = KeyCard.fromJson(j['card'] as Map);
    if (!await c.valid() || !sec.ctEq(c.x, _noise!.rs!)) { await _close('Couldn\'t check that phone\'s key'); return; }
    if (state == SessionState.closed) return;
    peerCard = c; peerId = c.mid; if (c.name.isNotEmpty) peerName = c.name;
    final t = s.team;
    if (t != null && t.joined && j['e'] is List) {
      if (await t.addEntries([for (final e in j['e'] as List) Entry.fromJson(e)]) > 0) await hub._logChanged(t, from: this);
      if (!t.joined) { await s.removed?.call(); await _close('This phone was removed from the team'); return; }
    }
    if (state == SessionState.closed) return;
    if (t != null && t.joined && t.isMember(c)) {
      // A retry of an approved invitation must keep its original live approval/link.
      if (j['mode'] == 'join' && t.amAdmin && hub._otherLive(this)) { hub.note('info', '${c.name.isEmpty ? 'A phone' : c.name} retried while already linked: ignored'); await _close('duplicate'); return; }
      if (j['mode'] == 'join') _joinLink = true;
      mode = LinkMode.member;
      // A hello alone must not evict an authenticated member. Now both the Noise key and membership are checked,
      // simultaneous ordinary member links can choose a common winner even if one side's auth arrived later.
      if (hub._dedupe(this, authenticated: true)) return;
      state = SessionState.confirm;
      if (!_code.isCompleted) _code.complete('');
      _iConfirmed = true;
      // v2.37: a join that was approved but whose welcome never arrived (the link dropped). Send it again, no second Allow.
      if (j['mode'] == 'join' && t.amAdmin) { hub.note('info', '${c.name.isEmpty ? 'A phone' : c.name} is already allowed: sending the team list again'); await _sealed({'t': 'welcome', 'e': [for (final e in t.ordered) e.toJson()]}); }
      await _sealed({'t': 'ok'});
      _maybeOpen();
      return;
    }
    if (j['mode'] == 'join' && t != null && t.amAdmin) {
      if (hub._otherLive(this)) { hub.note('info', '${c.name.isEmpty ? 'A phone' : c.name} tried a second link while its join is open: ignored'); await _close('duplicate'); return; }
      final why = t.checkJoin('${j['inv']}', sec.unb64('${j['p'] ?? ''}'), hh!);
      if (why != null) { await _close(why); return; }
      mode = LinkMode.join; _joinLink = true; joinRequest = c; _joinInvite = '${j['inv']}';
      return _ask();
    }
    final inv = s.joining;
    if (inv != null && c.dev == inv.adminDev && sec.ctEq(c.ed, inv.adminEd)) { mode = LinkMode.join; _joinLink = true; return _ask(); }
    if (id.key.length == 32 && j['lp'] != null && _eq(sec.unb64('${j['lp']}'), hmac(id.key, [...utf8.encode('BBLEGACY2'), ...hh!]))) { mode = LinkMode.legacy; return _ask(); }
    await _close(inv != null ? 'That isn\'t the phone that made your invite' : 'That phone isn\'t on your team');
  }

  Future<void> _ask() async {
    state = SessionState.confirm;
    if (!_code.isCompleted) _code.complete(sec.digits(hh!));
    hub._askConfirm(this);
  }

  /// Admin approved a join (or an upgraded crew adds an old-crew phone): add it, send the log.
  Future<void> _admit(KeyCard c, {String? invite}) async {
    final t = _sec!.team!;
    if (!t.isMember(c)) await t.add(c);
    if (invite != null) t.useInvite(invite);
    await hub._logChanged(t, from: this);
    if (state == SessionState.open) mode = LinkMode.member;
    await _sealed({'t': 'welcome', 'e': [for (final e in t.ordered) e.toJson()]});
  }

  Future<void> _welcome(Map j) async {
    final s = _sec!;
    final cur = s.team;
    final es = [for (final e in j['e'] as List) Entry.fromJson(e)];
    // v2.35.1: while joining, the welcome is for the NEW team: don't merge it into this phone's own old team (that silently failed the join)
    if (cur != null && cur.joined && mode != LinkMode.join) { if (await cur.addEntries(es) > 0) await hub._logChanged(cur, from: this); return; }
    final create = es.where((e) => e.op == 'create').toList();
    final t = Team2(create.isEmpty ? '' : '${create.first.body['team']}', s.dev);
    await t.addEntries(es);
    final pc = peerCard;
    // v2.37.1: say why a welcome is ignored (it used to vanish silently)
    // v2.37.2: before Allow the list can't include this phone yet. Not a failure: keep waiting on this same link.
    if (!t.joined) { hub.trace('join: team list without this phone yet, still waiting for Allow'); return; }
    if (pc == null || !(t.members[pc.dev]?.admin ?? false) || !t.isMember(pc)) { hub.note('error', 'The team list didn\'t come from an admin', fix: 'Join with the admin who showed you the invite'); return; }
    if (mode == LinkMode.join && t.teamId != s.joining?.teamId) { hub.note('error', 'That admin sent a different team', fix: 'Scan the invite again'); return; }
    if (mode == LinkMode.legacy && t.teamId != id.crewId) return;
    final joiningNow = mode == LinkMode.join;
    if (await (s.adopt?.call(t, this) ?? Future.value(false))) {
      s.team = t; s.joining = null; _welcomed = true; if (state == SessionState.open) mode = LinkMode.member; await s.changed?.call(); hub._changed();
      if (joiningNow) {
        hub.note('joined', 'You joined ${t.name}');
        hub.onJoined?.call('You joined ${t.name}');
        // ack, so the admin knows it arrived (v2.36 admins ignore it)
        try { await _sealed({'t': 'welcomed'}); } catch (_) {}
        // The signed team list from the invite's admin already proves the admin let this phone in (e.g. Allow was
        // tapped on an earlier link that then dropped). Don't ask for the code again.
        if (state == SessionState.confirm && !_iConfirmed) { _iConfirmed = true; try { await _sealed({'t': 'ok'}); } catch (_) {} }
        _maybeOpen();
      }
    }
  }

  Future<void> _secure(Map j) async {
    switch (j['t']) {
      case 'auth':
        if (v2 && peerCard == null) await _auth(j);
      case 'proof':
        if (v2) return;
        if (!_eq(base64.decode(j['p']), hmac(_key!, [..._nonce, ...utf8.encode(peerId)]))) { await _close('Team check failed'); return; }
        state = SessionState.confirm;
        if (!_code.isCompleted) _code.complete(codeFrom(_key!));
        hub._askConfirm(this);
      case 'ok':
        _theyConfirmed = true; _maybeOpen();
      case 'ping':
        _peerPings = true;
      case 'no':
        await _close('Cancelled on the other phone');
      case 'welcomed':
        hub.note('joined', '$peerName joined the team');
        hub.onJoined?.call('$peerName joined the team');
      case 'welcome':
        if (v2) await _welcome(j);
      case 'log':
        final t = _sec?.team;
        if (state != SessionState.open || mode != LinkMode.member || t == null) return;
        if (await t.addEntries([for (final e in j['e'] as List) Entry.fromJson(e)]) > 0) await hub._logChanged(t, from: this);
        if (!t.joined) { await _sec?.removed?.call(); await _close('This phone was removed from the team'); }
        else if (peerCard != null && !t.isMember(peerCard!)) { await _close('That phone has left the team'); }
      case 'msg':
        if (state != SessionState.open) return;
        if (!hub._authorized(this)) { await _close('That phone has left the team'); return; }
        hub._deliver(this, LinkMessage('${j['c']}', '${j['y']}', Map<String, dynamic>.from(j['b'] ?? {})));
    }
  }

  Future<void> confirm(bool ok) async {
    if (!ok) { await _sealed({'t': 'no'}); await _close(joinRequest != null ? 'Join refused' : 'Codes didn\'t match'); return; }
    if (joinRequest != null) {
      try { await _admit(joinRequest!, invite: _joinInvite); } catch (e) { await _close('$e'); return; }
    }
    _iConfirmed = true;
    await _sealed({'t': 'ok'});
    _maybeOpen();
  }
  String? _joinInvite;

  void _maybeOpen() {
    if (_iConfirmed && _theyConfirmed && state == SessionState.confirm) {
      // v2.37.2: both said ok but the team list isn't here yet: wait for it on this link (the Allow timer still runs).
      if (mode == LinkMode.join && joinRequest == null && !_welcomed) { hub.trace('join: ok before team list, waiting'); return; }
      if (mode == LinkMode.join) mode = LinkMode.member;
      state = SessionState.open;
      _openedAt = DateTime.now();
      _step?.cancel();
      _startHeartbeat();
      if (!_opened.isCompleted) _opened.complete();
      hub._open(this);
    }
  }

  /// v2.37 heartbeat: a sealed ping every [CrewLink.pingEvery]; a phone that also pings (v2.37+) and goes quiet for
  /// [CrewLink.pingDead] is closed, so a reconnect can start. v2.36 phones ignore the ping and are never timed out.
  void _startHeartbeat() {
    _hb?.cancel();
    _hb = Timer.periodic(CrewLink.pingEvery, (_) async {
      if (state != SessionState.open) { _hb?.cancel(); return; }
      if (_peerPings && DateTime.now().difference(_lastRx) > CrewLink.pingDead) { await _close('No reply from the other phone'); return; }
      try { await _sealed({'t': 'ping'}); } catch (_) {}
    });
  }

  /// Send on a channel. Any size: chunked under the transport's frame cap.
  Future<void> send(String channel, String type, Map<String, dynamic> body) async {
    if (state != SessionState.open) throw StateError('session not open');
    if (!hub._authorized(this)) throw StateError('phone is no longer on this team');
    await _sealed({'t': 'msg', 'c': channel, 'y': type, 'b': body});
  }

  /// v2: raw bytes for [channel] (already end-to-end encrypted by the caller). No base64, no JSON.
  Future<void> sendBulk(String channel, Uint8List data) {
    if (state != SessionState.open || !v2) throw StateError('session not open');
    if (!hub._authorized(this)) throw StateError('phone is no longer on this team');
    final ch = utf8.encode(channel);
    final m = Uint8List(1 + ch.length + data.length)..[0] = ch.length..setRange(1, 1 + ch.length, ch)..setRange(1 + ch.length, 1 + ch.length + data.length, data);
    return _locked(() => _out(2, m));
  }

  /// Push new log entries to this peer (member sessions).
  Future<void> sendLog(List<Entry> es) async { if (state == SessionState.open && mode == LinkMode.member) await _sealed({'t': 'log', 'e': [for (final e in es) e.toJson()]}); }

  Future<void> _close(String why) async {
    if (state == SessionState.closed) return;
    final wasOpen = state == SessionState.open;
    error = why; state = SessionState.closed;
    _step?.cancel(); _hb?.cancel();
    // v2.38.2: say how and when the link ended, so a drop after ~1 minute can be told apart in the debug log.
    final now = DateTime.now(), er = conn is EndReason ? (conn as EndReason).endReason : '';
    hub.trace('link ended: ${peerName.isEmpty ? 'phone' : peerName} via $transport, why="$why"${er.isEmpty ? '' : ', pipe: $er'}, '
        '${wasOpen && _openedAt != null ? 'open ${now.difference(_openedAt!).inSeconds} s' : 'never opened'}, last data ${now.difference(_lastRx).inSeconds} s ago, ${_peerPings ? 'peer pings' : 'peer does not ping'}');
    if (why == 'duplicate') {
      hub.trace('dedupe: closed a second link to the same phone');
    } else {
      hub.note(wasOpen || why == 'closed' ? 'info' : 'error', why == 'closed' ? 'Link with ${peerName.isEmpty ? 'phone' : peerName} closed' : '${peerName.isEmpty ? 'Phone' : peerName}: $why', fix: wasOpen ? null : fixFor(why, member: hub._iAmMember));
    }
    if (!_opened.isCompleted) _opened.completeError(why);
    if (!_code.isCompleted) _code.completeError(why);
    await _sub?.cancel();
    await conn.close();
    hub._closed(this);
  }
  Future<void> close() => _close('closed');
}

// ───────────────────────── channels & hub ─────────────────────────
/// A feature that talks over Crew Link. Register with [CrewLink.register].
abstract class LinkChannel {
  String get name;
  /// Called when a session opens (both phones confirmed the code).
  Future<void> onOpen(LinkSession s) async {}
  Future<void> onMessage(LinkSession s, LinkMessage m);
  /// v2.32 binary data for this channel (v2 sessions only).
  Future<void> onBulk(LinkSession s, Uint8List data) async {}
}

class CrewLink extends ChangeNotifier {
  final List<LinkTransport> transports;
  CrewIdentity Function() identity;
  /// UI hook: show the 4-digit code; return true if the user says they match.
  Future<bool> Function(LinkSession s, String code) confirmCode;
  final channels = <String, LinkChannel>{};
  final peers = <String, PeerInfo>{};
  final sessions = <LinkSession>[];
  final _subs = <StreamSubscription>[];
  final _watched = <LinkTransport>{};
  final _started = <LinkTransport>{};
  /// Transports that started successfully, rather than transports merely configured on the hub.
  Set<String> get activeTransports => Set.unmodifiable(_started.map((t) => t.name));
  String status = '';
  bool running = false;
  /// v2.35.1 activity log (newest last), shown in the Crew Link panel. Plain words; never keys or codes.
  final log = <LinkEvent>[];
  /// Transports that failed to start (name → plain reason).
  final failed = <String, String>{};
  /// Connect by itself to crew phones it finds (the phone whose name sorts first starts, so they don't collide).
  /// Off by default (tests and tools connect by hand); the app turns it on.
  bool autoConnect = false;
  String _tag = '';
  bool _roleJoining = false;
  final _out = <String, LinkSession>{};
  CrewLink({required List<LinkTransport> transports, required this.identity, required this.confirmCode}) : transports = [...transports];

  // v2.37 timings (tests shorten them).
  static Duration handshakeLimit = const Duration(seconds: 20);
  static Duration allowLimit = const Duration(seconds: 90);
  static Duration pingEvery = const Duration(seconds: 10);
  static Duration pingDead = const Duration(seconds: 30);
  static Duration napDelay = const Duration(minutes: 2);
  /// v2.38.2: told when the first link opens / the last one closes, so the app can keep the phone's radios and the app
  /// awake while linked (a foreground service on Android). Null in tests.
  static void Function(bool on, String who)? holdHook;
  bool _held = false;
  void _updateHold() {
    final open = [for (final s in sessions) if (s.state == SessionState.open) s.peerName.isEmpty ? 'phone' : s.peerName];
    final on = open.isNotEmpty;
    if (on == _held) return;
    _held = on;
    try { holdHook?.call(on, open.join(', ')); } catch (_) {}
  }
  static Duration retryTick = const Duration(seconds: 3);
  /// Backoff after failed connects: 2, 4, 8, 16, 30, 30 … seconds, with up to 30% jitter.
  static Duration backoff(int failures, [math.Random? r]) {
    if (failures <= 0) return Duration.zero;
    final b = math.min(30000, 1000 << math.min(failures, 5));
    return Duration(milliseconds: b + ((r ?? _rng).nextDouble() * b * .3).round());
  }
  static final _rng = math.Random();

  /// v2.37: extra lines for the exported debug log (never keys, codes or team data). Set by the app.
  static void Function(String line)? debugSink;
  /// Names to shorten to initials in the debug log.
  Iterable<String> get _names => {identity().myName, for (final p in peers.values) p.name, for (final s in sessions) s.peerName, ?identity().sec?.joining?.teamName}.where((n) => n.trim().length > 1);
  String redact(String text) {
    var t = text;
    for (final n in _names) { t = t.replaceAll(n, '${n.trim().split(RegExp(r'\s+')).map((w) => w.isEmpty ? '' : w[0].toUpperCase()).join()}.'); }
    return t;
  }
  /// Debug-log only (not shown in the activity list).
  void trace(String text) => debugSink?.call(redact('trace  $text'));

  void note(String kind, String text, {String? fix}) {
    log.add(LinkEvent(DateTime.now(), kind, text, fix: fix));
    if (log.length > 200) log.removeRange(0, log.length - 200);
    debugSink?.call(redact('${kind.padRight(6)} $text${fix == null ? '' : ' | fix: $fix'}'));
    notifyListeners();
  }

  // ── v2.37 retry with backoff ──
  final _fails = <String, int>{};
  final _inFlight = <String>{};
  /// v2.37.2: use Nearby only (no Wi-Fi/LAN links at all). A join is always Nearby only.
  bool nearbyOnly = false;
  /// v2.37.2: the Wi-Fi beacon is heard but TCP connects time out: the network keeps phones apart (client isolation).
  bool lanBlocked = false;
  int _lanTimeouts = 0;
  bool get _joining => identity().sec?.joining != null;
  /// v2.38.2: Nearby is really running (started, and not failed). "Nearby only" is only ever honoured when it is:
  /// with Nearby dead the Wi-Fi link is the only way left, so it is never switched off.
  bool get nearbyUp => transports.any((t) => t.name == 'nearby' && _started.contains(t) && !failed.containsKey('nearby'));
  /// This phone is already on a team (so a failed connect is never "the admin must tap Allow").
  bool get _iAmMember { try { final s = identity().sec; return s != null && s.joining == null && (s.team?.joined ?? false); } catch (_) { return false; } }
  bool _wifiOff() => nearbyUp && (nearbyOnly || lanBlocked || _joining);
  /// The one join attempt in progress (joiner): a connect in flight or a live link. Nothing else starts meanwhile.
  bool get joinBusy => _inFlight.isNotEmpty || sessions.any((s) => s.state != SessionState.closed);
  bool _otherLive(LinkSession s) => sessions.any((o) => o != s && o.state != SessionState.closed && o.state != SessionState.handshake && o.peerId == s.peerId);
  /// v2.37.1: told when a join completes on this phone (joiner: "You joined X"; admin: "X joined"). The app shows a success card.
  void Function(String text)? onJoined;
  final _nextTry = <String, DateTime>{};
  Timer? _tick;
  /// Where this phone can be reached directly (for a new invite QR).
  List<String> get reach => [for (final t in transports) if (t is ReachHints) ...(t as ReachHints).reach];
  /// Hints from an invite QR ("ip:port"): tried directly over Wi-Fi while joining.
  final hints = <PeerInfo>[];
  /// > 0 while a screen needs Team Link to stay searching (join, self-test): no nap.
  int keepAwake = 0;
  Timer? _napT;
  Future<void> _ops = Future.value();
  /// Start/stop/restart run one at a time (a quick stop + start used to overlap and Nearby refused to advertise).
  int _pendingOps = 0;
  Future<void> _serial(Future<void> Function() f) {
    // Wait for the one before (but never for ever: a stuck start mustn't block a stop).
    final prev = _pendingOps == 0 ? Future<void>.value() : _ops.timeout(const Duration(seconds: 5), onTimeout: () {});
    _pendingOps++;
    final r = prev.then((_) => f()).whenComplete(() => _pendingOps--);
    _ops = r.catchError((_) {});
    return r;
  }

  void _maybeConnect(PeerInfo p) {
    if (!autoConnect || !running) return;
    if (p.transport == 'wifi' && _wifiOff()) return;
    // v2.37.2 single flight: a joiner makes exactly one attempt at a time, across Nearby and Wi-Fi.
    if (_joining && joinBusy) return;
    final k = '${p.transport}:${p.id}';
    final busy = _out[k];
    if (busy != null && busy.state != SessionState.closed) return;
    if (_inFlight.contains(k)) return;
    if (sessions.any((s) => s.state != SessionState.closed && s.peerName.isNotEmpty && s.peerName == p.name)) return;
    // one Nearby request at a time (overlapping requests gave STATUS_RADIO_ERROR 8007)
    if (p.transport == 'nearby' && _inFlight.any((x) => x.startsWith('nearby:'))) return;
    final next = _nextTry[k];
    if (next != null && DateTime.now().isBefore(next)) return;
    final n = _fails[k] ?? 0;
    _fails[k] = n + 1;
    _nextTry[k] = DateTime.now().add(backoff(n + 1));
    if (n > 0) trace('retry ${p.transport} try=${n + 1}');
    _inFlight.add(k);
    connect(p).then((s) { _inFlight.remove(k); return s.opened; }).then((_) { _fails.remove(k); _nextTry.remove(k); }).catchError((e) {
      _inFlight.remove(k);
      // radio busy / endpoint I/O: wait longer before the next try
      if (p.transport == 'wifi' && RegExp('timed out|timeout|unreachable', caseSensitive: false).hasMatch('$e') && ++_lanTimeouts >= 2 && !lanBlocked) {
        // v2.38.2: only when Nearby is really running. With Nearby dead this would switch off the last working link.
        if (nearbyUp) {
          lanBlocked = true;
          note('info', 'This Wi-Fi keeps phones apart, so Team Link uses Nearby only', fix: 'Nothing to do: Nearby works with Wi-Fi off or not connected');
        } else {
          trace('wifi timeouts, but Nearby is not running: keeping Wi-Fi on');
        }
      }
      if ('$e'.contains('8007') || '$e'.contains('8012') || '$e'.contains('8011')) { _nextTry[k] = DateTime.now().add(backoff((_fails[k] ?? 1) + 2)); trace('radio busy, next try later'); }
    });
  }
  /// One tap Retry: forget the backoff and search again from scratch.
  Future<void> retryNow() async {
    _fails.clear(); _nextTry.clear(); _inFlight.clear();
    lanBlocked = false; _lanTimeouts = 0;
    note('info', 'Retrying');
    await _serial(() async { await _stop(); await _start(); });
  }
  LinkEvent? get lastError => log.reversed.where((e) => e.kind == 'error').firstOrNull;

  /// A new team tag needs a restart. Finishing a join keeps the same tag: update discovery in place so the
  /// approved link stays open while this phone starts advertising and enables its ordinary team transports.
  Future<void> refreshIdentity() => _serial(() async {
    if (!running) return;
    final me = identity();
    if (me.tag == _tag) {
      final joining = me.sec?.joining != null;
      if (joining == _roleJoining) return;
      _roleJoining = joining;
      for (final t in transports) { await _startTransport(t, me); }
      _checkSearching();
      notifyListeners();
      return;
    }
    note('info', 'Team changed, searching again');
    await _stop();
    await _start();
  });

  /// Recover a failed transport, or add one after Android permissions were granted, without dropping live links.
  Future<void> ensureTransport(LinkTransport candidate) => _serial(() async {
    final t = transports.where((t) => t.name == candidate.name).firstOrNull ?? candidate;
    if (!transports.contains(t)) transports.add(t);
    if (!running) return;
    _watchTransport(t);
    final recovering = !_started.contains(t) || failed.containsKey(t.name);
    await _startTransport(t, identity());
    if (recovering && _started.contains(t) && !failed.containsKey(t.name)) note('info', '${t.name == 'wifi' ? 'Wi-Fi' : 'Nearby'} is searching');
    _checkSearching();
    notifyListeners();
  });

  /// v2.38.2: when a beacon from each peer was last heard (Wi-Fi peers go stale when the beacons stop).
  final _seen = <String, DateTime>{};
  static String _hostOf(String id) { final i = id.lastIndexOf(':'); return i < 0 ? id : id.substring(0, i); }
  /// Wi-Fi peers are heard by beacon (every 2 s for the first 30 s, then 10 s). Not heard for this long = gone.
  static Duration peerStale = const Duration(seconds: 60);
  void _dropStalePeers() {
    final now = DateTime.now();
    final gone = [for (final e in peers.entries) if (e.value.transport == 'wifi' && now.difference(_seen[e.key] ?? now) > peerStale) e.key];
    for (final k in gone) { peers.remove(k); _seen.remove(k); _fails.remove(k); _nextTry.remove(k); trace('wifi peer gone (no beacon for ${peerStale.inSeconds} s)'); }
    if (gone.isNotEmpty) notifyListeners();
  }

  void _found(PeerInfo p) {
    final k = '${p.transport}:${p.id}';
    if (p.transport == 'wifi' && _wifiOff()) { trace('ignored wifi peer (nearby only)'); return; }
    final isNew = !peers.containsKey(k);
    // v2.38.2: a phone that restarted Team Link beacons from a new port. Forget its old entries (they only ever gave
    // "connection refused"), so retries go to where it is now.
    if (p.transport == 'wifi') {
      final host = _hostOf(p.id);
      peers.removeWhere((ok, op) => ok != k && op.transport == 'wifi' && _hostOf(op.id) == host);
      _seen.removeWhere((ok, _) => !peers.containsKey(ok));
      _fails.removeWhere((ok, _) => ok != k && ok.startsWith('wifi:$host:'));
      _nextTry.removeWhere((ok, _) => ok != k && ok.startsWith('wifi:$host:'));
    }
    peers[k] = p; _seen[k] = DateTime.now();
    if (isNew) note('found', 'Found ${p.name} (${p.transport == 'wifi' ? 'Wi-Fi' : 'Nearby'})');
    notifyListeners();
    // v2.37: either phone may connect (it used to be only the one whose name sorted first, so one failure, or two
    // phones with the same name, left both waiting). A second link to the same phone is closed in [_dedupe].
    _maybeConnect(p);
  }

  /// Both phones calculate the same rank from the opener, transport and the two hello nonces. In particular,
  /// two links opened by the same phone must not each keep the hello they happened to receive first.
  bool _dedupe(LinkSession s, {bool authenticated = false}) {
    if (s.peerId.isEmpty) return false;
    for (final o in [...sessions]) {
      if (o == s || o.state == SessionState.closed) continue;
      final samePeer = authenticated && o.peerCard != null
          ? o.peerCard!.dev == s.peerCard?.dev
          : o.peerId == s.peerId;
      if (!samePeer) continue;
      // Do not trust a newcomer claiming an authenticated member's ID in its plaintext hello.
      if (!authenticated && o.mode == LinkMode.member && o.state != SessionState.handshake) continue;
      String opener(LinkSession x) => x.outgoing ? x.id.me : x.peerId;
      String rank(LinkSession x) {
        final ns = [base64.encode(x._nonce), base64.encode(x._peerNonce!)]..sort();
        return '${opener(x)}|${x.transport}|${ns.join('|')}';
      }
      final LinkSession keep;
      // Keep approved joins and legacy code comparisons intact. Ordinary member links use their shared rank,
      // rather than local confirm/open state: auth and ok frames can arrive later in one direction.
      if (o.state != SessionState.handshake && (o._joinLink || o.mode != LinkMode.member)) { keep = o; }
      else { keep = rank(s).compareTo(rank(o)) <= 0 ? s : o; }
      final lose = keep == s ? o : s;
      unawaited(lose._close('duplicate'));
      if (lose == s) return true;
    }
    return false;
  }

  void register(LinkChannel c) => channels[c.name] = c;

  Future<void> start() => _serial(_start);
  void _watchTransport(LinkTransport t) {
    if (!_watched.add(t)) return;
    _subs.add(t.found.listen(_found));
    _subs.add(t.incoming.listen((c) {
      // v2.38.2: a phone that managed to reach us over Wi-Fi proves the network does not keep phones apart.
      if (t.name == 'wifi' && lanBlocked && !nearbyOnly && !_joining) { lanBlocked = false; _lanTimeouts = 0; trace('wifi link came in: Wi-Fi is fine, using it again'); }
      if ((t.name == 'wifi' && _wifiOff()) || (_joining && joinBusy)) { trace('ignored a second incoming link (${t.name})'); unawaited(c.close()); return; }
      note('info', 'Connecting with ${c.peerName}'); _session(c, t);
    }));
  }

  Future<void> _startTransport(LinkTransport t, CrewIdentity me) async {
    final joining = me.sec?.joining != null;
    if (t is RoleAware) (t as RoleAware).setRole(advertise: !joining, discover: true);
    if (t.name == 'wifi' && _wifiOff()) { trace('wifi skipped (nearby only)'); return; }
    try {
      if (_started.contains(t)) {
        if (t is LiveRoleAware) await (t as LiveRoleAware).refreshRole();
      } else {
        await t.start(me: me.myName, tag: me.tag);
        _started.add(t);
      }
      failed.remove(t.name);
    } catch (e) {
      failed[t.name] = '$e';
      final label = nearbyStatusLabel(e);
      note('error', '${t.name == 'wifi' ? 'Wi-Fi' : 'Nearby'} could not start: ${label == null ? _short(e) : '${e is NearbyStartError ? '${e.step} · ' : ''}$label'}', fix: fixFor('$e', transport: t.name));
      if (t.name == 'nearby') {
        trace('nearby start failed → Wi-Fi stays on (nearbyOnly/lanBlocked are ignored while Nearby is down)');
        // Wi-Fi may have been skipped on the strength of Nearby working: it is the only link left now.
        for (final w in transports.where((x) => x.name == 'wifi' && !_started.contains(x))) { await _startTransport(w, me); }
      }
    }
  }

  void _checkSearching() {
    final eligible = transports.where((t) => t.name != 'wifi' || !_wifiOff());
    if (!eligible.any(_started.contains)) note('error', 'Team Link could not search at all', fix: 'Turn on Bluetooth, allow Nearby devices and Location for Black Book, then try again');
  }

  Future<void> _start() async {
    if (running) return;
    running = true;
    final me = identity();
    _tag = me.tag;
    failed.clear();
    final joining = me.sec?.joining != null;
    _roleJoining = joining;
    _lanTimeouts = 0;
    lanBlocked = false; // v2.38.2: a fresh start always tries Wi-Fi again
    // v2.37.2: a join is Nearby only (no Wi-Fi needed), so invite Wi-Fi hints aren't tried.
    hints.clear();
    note('info', me.sec?.joining != null ? 'Looking for the admin\'s phone (joining ${me.sec!.joining!.teamName})' : 'Looking for phones in your team');
    for (final t in transports) {
      _watchTransport(t);
      await _startTransport(t, me);
    }
    _checkSearching();
    trace('start transports=${activeTransports.join(',')} joining=$joining hints=${hints.length}');
    _tick?.cancel();
    if (autoConnect) _tick = Timer.periodic(retryTick, (_) { _dropStalePeers(); for (final p in [...hints, ...peers.values]) { _maybeConnect(p); } });
    for (final p in hints) { _maybeConnect(p); }
    notifyListeners();
  }

  /// v2.30.3 battery: while the app is in the background with nobody connected, stop advertising, discovery and
  /// the Wi-Fi beacon; [wake] starts them again when the app comes back. Open sessions (a game, a transfer) are left.
  bool napping = false;
  /// v2.37: only after [napDelay] in the background, and never while joining or while a Team Link screen is open
  /// (switching to WhatsApp to send the invite used to stop the search straight away).
  Future<void> nap() async {
    if (!running || napping) return;
    _napT?.cancel();
    if (napDelay == Duration.zero) return _doNap();
    _napT = Timer(napDelay, _doNap);
  }
  Future<void> _doNap() async {
    if (!running || napping || keepAwake > 0 || identity().sec?.joining != null || sessions.any((s) => s.state != SessionState.closed)) return;
    napping = true;
    trace('nap');
    await stop();
  }
  Future<void> wake() async {
    _napT?.cancel();
    if (!napping) return;
    napping = false;
    await start();
  }

  Future<void> stop() => _serial(_stop);
  Future<void> _stop() async {
    _tick?.cancel(); _tick = null;
    for (final s in _subs) { await s.cancel(); }
    _subs.clear();
    _watched.clear();
    for (final s in [...sessions]) { await s.close(); }
    for (final t in transports) { try { await t.stop(); } catch (_) {} }
    _started.clear();
    peers.clear(); _seen.clear(); running = false;
    notifyListeners();
  }

  Future<LinkSession> connect(PeerInfo p) async {
    final k = '${p.transport}:${p.id}';
    final busy = _out[k];
    if (busy != null && busy.state != SessionState.closed) return busy;
    final t = transports.firstWhere((t) => t.name == p.transport);
    note('info', 'Connecting with ${p.name}');
    try {
      final c = await t.connect(p);
      return _out[k] = await _session(c, t, outgoing: true, retryKey: k);
    } catch (e) {
      // v2.37: both phones may connect at once; Nearby then refuses one of them. That's expected, not an error.
      if ('$e'.contains('8003') || '$e'.toUpperCase().contains('ALREADY_CONNECTED')) { trace('connect ${p.transport}: already connected'); rethrow; }
      note('error', 'Could not connect with ${p.name}: ${_short(e)}', fix: fixFor('$e', transport: p.transport, member: _iAmMember));
      rethrow;
    }
  }

  Future<LinkSession> _session(LinkConn c, LinkTransport t, {bool outgoing = false, String? retryKey}) async {
    final s = LinkSession(c, identity(), t.maxFrame, this, t.bulkFrame)..outgoing = outgoing..retryKey = retryKey..transport = t.name;
    sessions.add(s);
    await s.start();
    notifyListeners();
    return s;
  }

  Future<void> _askConfirm(LinkSession s) async {
    note('info', s.joinRequest != null ? '${s.peerName} wants to join: check the code and tap Allow' : s.mode == LinkMode.join ? 'Waiting for the admin (${s.peerName}) to tap Allow' : 'Check the 4-digit code with ${s.peerName}');
    notifyListeners();
    s._arm(allowLimit, s.joinRequest != null || s.mode == LinkMode.join ? 'Nobody tapped Allow in time' : 'Nobody checked the code in time');
    try { final code = await s.code; final ok = await confirmCode(s, code); if (s.state == SessionState.confirm && !s._iConfirmed) await s.confirm(ok); } catch (_) {}
  }
  Future<void> _open(LinkSession s) async {
    note('secured', 'Secured link with ${s.peerName}');
    _updateHold();
    notifyListeners();
    // v2.32 migration: an upgraded admin adds a teammate still on the old crew format (checked by the old crew key
    // and the 4-digit code just now) and sends it the team log; that phone moves over by itself.
    final t = s._sec?.team, pc = s.peerCard;
    // v2.37.3 (PR #2 review): a phone that left or was removed comes back only through a fresh invite and Allow,
    // never through this automatic old-crew upgrade.
    if (s.mode == LinkMode.legacy && t != null && t.amAdmin && pc != null && !t.isMember(pc) && !t.removed.contains(pc.dev) && t.teamId == s.id.crewId) {
      try { await s._admit(pc); } catch (e) { debugPrint('team upgrade: $e'); }
    }
    for (final c in [...channels.values]) { await c.onOpen(s); }
  }
  /// Log changed through [from]: save, let an admin rotate the key if someone left, and tell the other members.
  Future<void> _logChanged(Team2 t, {LinkSession? from}) async {
    final before = t.entries.keys.toSet();
    try { await t.rotateIfNeeded(); } catch (_) {}
    await sessionsSec?.changed?.call();
    notifyListeners();
    final all = t.ordered;
    for (final s in [...sessions]) {
      if (s.state == SessionState.open && !_authorized(s)) {
        // Tell a cooperative phone why, but enforce removal here even if it ignores the log.
        try { await s.sendLog(all).timeout(const Duration(seconds: 2)); } catch (_) {}
        await s._close('That phone has left the team');
        continue;
      }
      if (s == from && before.length == t.entries.length) continue;
      if (s.state == SessionState.open && s.mode == LinkMode.member) { try { await s.sendLog(all); } catch (_) {} }
    }
  }
  /// Tell every linked member about a change made on this phone (remove, leave, rename …).
  Future<void> pushLog() async { final t = sessionsSec?.team; if (t != null) await _logChanged(t); }
  LinkSec? get sessionsSec => identity().sec;
  bool _authorized(LinkSession s) {
    final current = identity();
    if (s.id.crewId != current.crewId) return false;
    if (s.mode == LinkMode.member) {
      final t = current.sec?.team, card = s.peerCard;
      return t != null && t.joined && card != null && t.isMember(card);
    }
    // Once the shared legacy key is rotated or dropped, its existing sessions are revoked too.
    return current.key.length == 32 && _eq(current.key, s.id.key);
  }
  void _changed() => notifyListeners();
  void _deliver(LinkSession s, LinkMessage m) { channels[m.channel]?.onMessage(s, m); }
  void _closed(LinkSession s) { sessions.remove(s); _updateHold(); notifyListeners(); }
}


/// v2.35.1 one Crew Link activity line.
class LinkEvent {
  final DateTime at;
  /// 'info' | 'found' | 'secured' | 'synced' | 'error'
  final String kind;
  final String text;
  final String? fix;
  /// v2.38.3: a number that is unique per event, so a list row can have its own key (the activity page used the kind
  /// as the key, so repeated kinds collided and the page blanked when new events arrived).
  final int id;
  static int _n = 0;
  LinkEvent(this.at, this.kind, this.text, {this.fix}) : id = ++_n;
}

String _short(Object e) { final t = '$e'.replaceAll(RegExp(r'^(Exception|PlatformException)\(?'), ''); return t.length > 120 ? '${t.substring(0, 120)}…' : t; }

/// Plain fix for a Crew Link failure reason (null when there's nothing to do).
/// [member]: the other phone is already on this team (so "tap Allow" is never the answer).
String? fixFor(String why, {String? transport, bool member = false}) {
  final w = why.toLowerCase();
  if (nearbyNeedsLocation(why) || w.contains('access_coarse_location') || w.contains('access_fine_location')) return 'Allow Location for Black Book (approximate is enough) and switch Location on: Settings › Apps › Black Book › Permissions › Location › Allow, then Location on in quick settings';
  if (nearbyNeedsNearbyDevices(why) || w.contains('missing_permission') || w.contains('permission') || w.contains('securityexception')) return 'Allow Nearby devices for Black Book: Settings › Apps › Black Book › Permissions › Nearby devices › Allow';
  if (w.contains('bluetooth') || w.contains('8007') || w.contains('radio')) return 'Turn on Bluetooth, then try again';
  if (w.contains('location')) return 'Turn on Location in quick settings';
  if (w.contains('different team') || w.contains('isn\'t on your team') || w.contains('not on your team')) return 'You are not in the same team yet. Scan the admin\'s invite QR first (Team › Join a team)';
  if (w.contains('isn\'t the phone that made your invite')) return 'Link with the phone that showed you the invite QR';
  if (w.contains('run out') || w.contains('expired')) return 'Ask the admin for a new invite (they last 15 minutes)';
  // Only a refused JOIN means "tap Allow". A refused socket (nothing listening) is not that, and never for a member.
  if (!member && (w.contains('join refused') || w.contains('didn\'t add'))) return 'The admin needs to tap Allow on their phone. Try again and watch their screen';
  if (w.contains('connection refused') || w.contains('errno = 111')) return 'Team Link is not running on that phone right now. Open Black Book there; this phone keeps trying by itself';
  if (w.contains('codes didn\'t match')) return 'Both phones must show the same 4 digits. Try again';
  if (w.contains('latest black book')) return 'Update Black Book on both phones';
  if (w.contains('timeout') || w.contains('timed out') || w.contains('not connected') || w.contains('disconnected')) return transport == 'wifi' ? 'Put both phones on the same Wi-Fi or hotspot, or move them closer' : 'Keep both phones close, screens on and Black Book open, then try again';
  return null;
}
