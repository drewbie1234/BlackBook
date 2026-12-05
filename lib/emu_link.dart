// v2.21 Link cable: two phones play linked Game Boy / Game Boy Color / Game Boy Advance games over Crew Link.
// The native core (tool/mgba_link/bb_link.inc) turns the game's serial port into small 16-byte link records;
// this file carries them over an encrypted Crew Link session ('cable' channel) and runs the host/join flow.
// Only link records and the game family (gb or gba) are sent. Nothing about the ROM, saves or the game title.
import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'dart:typed_data' show BytesBuilder;
import 'crewlink/link.dart';
import 'emu_store.dart';
import 'team.dart';

/// Link cable: gb and gbc games link with each other (same cable); gba links with gba.
/// Netplay (v2.22): both phones run the same system; the family is the system id.
String linkFamily(String system) => system == 'gba' ? 'gba' : (system == 'gb' || system == 'gbc') ? 'gb' : system;
const _famNames = {'gba': 'Game Boy Advance', 'gb': 'Game Boy / Game Boy Color', 'snes': 'Super Nintendo', 'md': 'Mega Drive / Genesis', 'psx': 'PlayStation', 'n64': 'Nintendo 64'};
String familyName(String f) => _famNames[f] ?? f;
/// Systems that link with the mGBA link cable; everything else plays two-player over frame-input netplay.
bool usesCable(String family) => family == 'gb' || family == 'gba';

/// The native side, swappable in tests.
abstract class CableNative {
  Future<int> attach(int role, {bool netplay = false});
  Future<void> detach();
  Future<void> rx(Uint8List b);
  Future<List<int>> stats();
  /// Set by [CableLink]: outgoing records from the core.
  void Function(Uint8List b)? onTx;
}

class HostCableNative extends CableNative {
  HostCableNative() {
    EmuHost.linkHandler = (b) => onTx?.call(b);
  }
  @override
  Future<int> attach(int role, {bool netplay = false}) async => await EmuHost.channel.invokeMethod<int>('linkAttach', {'role': role, 'mode': netplay ? 1 : 0}) ?? 1;
  @override
  Future<void> detach() => EmuHost.channel.invokeMethod('linkDetach');
  @override
  Future<void> rx(Uint8List b) => EmuHost.channel.invokeMethod('linkRx', {'b': b});
  @override
  Future<List<int>> stats() async => [for (final v in await EmuHost.channel.invokeMethod<List>('linkStats') ?? const []) v as int];
}

/// A result the crew mate logged that this phone is asked to agree with.
class ResultClaim {
  final LinkSession from;
  final String id, winner, peerName;
  ResultClaim(this.from, this.id, this.winner, this.peerName);
}

class CableInvite {
  final LinkSession from;
  final String family;
  const CableInvite(this.from, this.family);
}

enum CableState { idle, inviting, invited, waiting, linked, ended }

/// One link cable at a time. Lives across screens (the link screen and the game).
class CableLink extends ChangeNotifier implements LinkChannel {
  @override
  Future<void> onBulk(LinkSession s, Uint8List data) async {}
  static CableLink? _i;
  static CableLink get i => _i ??= CableLink(HostCableNative());
  static set i(CableLink v) => _i = v;
  final CableNative native;
  CableLink(this.native) { native.onTx = _tx; }

  @override
  String get name => 'cable';
  CrewLink? hub;
  LinkSession? session;
  CableState state = CableState.idle;
  CableInvite? invite;
  int role = 0;          // 0 host (GBA parent), 1 guest
  String family = 'gba';
  bool gameRunning = false, nativeOn = false, peerReady = false;
  String status = '';
  List<int> lastStats = const [0, 0, 0, 0, 0, 0];
  int sentRecords = 0, gotRecords = 0;
  final _out = BytesBuilder();
  bool _flushQueued = false;

  String get peerName => session?.peerName ?? 'team mate';
  bool get linked => state == CableState.linked;
  bool get busy => state != CableState.idle && state != CableState.ended;

  void useHub(CrewLink h) { hub = h; h.register(this); }

  void _set(CableState s, [String? msg]) { state = s; if (msg != null) status = msg; notifyListeners(); }

  /// Host: invite the connected crew mate to link a game of this family.
  Future<void> host(LinkSession s, String fam) async {
    session = s; family = fam; role = 0; peerReady = false;
    _set(CableState.inviting, 'Waiting for ${s.peerName} to pick their copy…');
    await s.send(name, 'invite', {'v': 1, 'fam': fam});
    await _maybeAttach();
  }

  /// Guest: accept the invitation; the game is started next and [gameStarted] attaches the cable.
  Future<void> accept() async {
    final inv = invite; if (inv == null) return;
    session = inv.from; family = inv.family; role = 1; invite = null; peerReady = false;
    _set(CableState.waiting, 'Starting your game…');
    await inv.from.send(name, 'accept', {});
  }

  Future<void> decline() async {
    final inv = invite; invite = null;
    _set(CableState.idle, '');
    await inv?.from.send(name, 'decline', {});
  }

  /// PlayScreen calls this when its game is running (or stopped).
  Future<void> gameStarted(bool on) async {
    gameRunning = on;
    if (on) { await _maybeAttach(); } else if (busy) { await unlink(quiet: true); }
  }

  Future<void> _maybeAttach() async {
    final s = session;
    if (s == null || nativeOn || !gameRunning) return;
    if (role == 0 && !peerReady) return; // host waits until the guest's game is running
    if (role == 1 && state != CableState.waiting) return;
    final r = await native.attach(role, netplay: !usesCable(family));
    if (r != 0) { _set(CableState.ended, 'This game system can\'t link on this phone'); return; }
    nativeOn = true;
    _set(CableState.linked, 'Linked with ${s.peerName}');
    if (role == 1) await s.send(name, 'ready', {});
  }

  void _tx(Uint8List b) {
    if (!nativeOn) return;
    _out.add(b); sentRecords += b.length ~/ 16;
    if (_flushQueued) return;
    _flushQueued = true;
    scheduleMicrotask(() async {
      _flushQueued = false;
      final data = _out.takeBytes();
      final s = session;
      if (data.isEmpty || s == null || s.state != SessionState.open) return;
      try { await s.send(name, 'f', {'b': base64.encode(data)}); } catch (_) {}
    });
  }

  Future<void> unlink({bool quiet = false}) async {
    final s = session;
    if (nativeOn) { nativeOn = false; await native.detach(); }
    if (s != null && s.state == SessionState.open) { try { await s.send(name, 'bye', {}); } catch (_) {} }
    session = null; peerReady = false;
    _set(quiet ? CableState.idle : CableState.ended, quiet ? '' : 'Unlinked');
  }

  Future<List<int>> poll() async {
    if (session != null && session!.state == SessionState.closed && busy) {
      if (nativeOn) { nativeOn = false; await native.detach(); }
      session = null; _set(CableState.ended, 'Lost the connection to your team mate');
    }
    if (nativeOn) lastStats = await native.stats();
    return lastStats;
  }

  /// Plain-language link health for the game's top bar.
  String health() {
    if (!linked) return status;
    final st = lastStats;
    if (st[5] == 1) return '$peerName left the link';
    if (st[4] > 3000) return 'Waiting for $peerName…';
    if (!usesCable(family) && st[3] == 1) return 'Out of sync with $peerName: check you both have the same version';
    return '${usesCable(family) ? 'Linked' : 'Player ${role + 1}'} · $peerName${st[0] > 0 ? ' · ${st[0]} ms' : ''}';
  }

  /// Win/loss goes to the crew leaderboard (kind 'link', one point per win).
  String logResult(TeamStore store, {required bool iWon, String game = ''}) {
    final winner = iWon ? store.selfId : (session?.peerId ?? lastPeerId);
    if (winner.isEmpty) return 'No team mate to credit';
    store.addScore(winner, 'link', 1, note: game.isEmpty ? 'Link battle' : '$game link battle');
    final n = store.members[winner]?.name ?? peerName;
    return iWon ? 'Win logged for you' : 'Win logged for $n';
  }
  String lastPeerId = '';

  // ── v2.28 agreed results ──
  // "Who won?" on one phone becomes a claim the other phone must agree to. Both phones then write the same
  // score id (so it merges into one entry). Disagree = disputed, no answer = pending; neither counts.
  // Only the result id and who won (you / me) are sent: never the game title or anything about the game.
  TeamStore Function() resultStore = () => TeamStore.i;
  final claims = <ResultClaim>[];
  final _answers = <String, Completer<bool?>>{};
  String gameNote = 'Link battle';

  /// Ask the crew mate to agree. Returns their answer (true agree, false disagree, null no answer in [wait]).
  Future<bool?> propose({required bool iWon, String game = '', Duration wait = const Duration(seconds: 25)}) async {
    final st = resultStore();
    final s = session;
    final peer = s?.peerId ?? lastPeerId;
    if (peer.isEmpty) return null;
    final id = st.newId('R');
    st.putResult(id, iWon ? st.selfId : peer, 'link', note: game.isEmpty ? 'Link battle' : '$game link battle', status: 'pending', vs: iWon ? peer : st.selfId);
    if (s == null || s.state != SessionState.open) return null;
    final c = _answers[id] = Completer<bool?>();
    try { await s.send(name, 'res', {'id': id, 'w': iWon ? 'me' : 'you'}); } catch (_) { _answers.remove(id); return null; }
    return c.future.timeout(wait, onTimeout: () { _answers.remove(id); return null; });
  }

  /// The other phone's answer to a claim shown here.
  Future<void> answer(ResultClaim c, bool agree, {String game = ''}) async {
    claims.remove(c);
    final st = resultStore();
    st.putResult(c.id, c.winner, 'link', note: game.isEmpty ? 'Link battle' : '$game link battle', status: agree ? '' : 'disputed', vs: c.winner == st.selfId ? c.from.peerId : st.selfId);
    notifyListeners();
    if (c.from.state == SessionState.open) { try { await c.from.send(name, agree ? 'resok' : 'resno', {'id': c.id}); } catch (_) {} }
  }

  void _settle(String id, bool ok) {
    final st = resultStore();
    final e = st.scores[id];
    if (e != null) st.putResult(id, e.member, e.kind, note: e.note, status: ok ? '' : 'disputed');
    _answers.remove(id)?.complete(ok);
    notifyListeners();
  }

  @override
  Future<void> onOpen(LinkSession s) async {}

  @override
  Future<void> onMessage(LinkSession s, LinkMessage m) async {
    switch (m.type) {
      case 'invite':
        if (busy) { await s.send(name, 'decline', {'busy': true}); return; }
        final f = '${m.body['fam']}';
        invite = CableInvite(s, _famNames.containsKey(f) ? f : 'gb');
        lastPeerId = s.peerId;
        _set(CableState.invited, usesCable(invite!.family) ? '${s.peerName} wants to link a ${familyName(invite!.family)} game' : '${s.peerName} wants a two-player ${familyName(invite!.family)} game');
      case 'accept':
        if (s != session) return;
        lastPeerId = s.peerId;
        _set(CableState.waiting, '${s.peerName} is starting their game…');
      case 'decline':
        if (s != session) return;
        session = null;
        _set(CableState.ended, m.body['busy'] == true ? '${s.peerName} is busy in another link' : '${s.peerName} said no thanks');
      case 'ready':
        if (s != session) return;
        peerReady = true;
        await _maybeAttach();
      case 'f':
        if (s != session || !nativeOn) return;
        final b = base64.decode('${m.body['b']}');
        gotRecords += b.length ~/ 16;
        await native.rx(b);
      case 'res':
        final id = '${m.body['id']}';
        if (!id.startsWith('R') || id.length > 40 || claims.any((c) => c.id == id)) return;
        final st = resultStore();
        claims.add(ResultClaim(s, id, m.body['w'] == 'me' ? s.peerId : st.selfId, s.peerName));
        notifyListeners();
      case 'resok':
        _settle('${m.body['id']}', true);
      case 'resno':
        _settle('${m.body['id']}', false);
      case 'bye':
        if (s != session) return;
        if (nativeOn) { nativeOn = false; await native.detach(); }
        session = null;
        _set(CableState.ended, '${s.peerName} unplugged the cable');
    }
  }
}
