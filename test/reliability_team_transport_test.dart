import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/crewlink/link.dart';
import 'package:fix_it/crewlink/sync.dart';
import 'package:fix_it/crewlink/transport_nearby.dart';
import 'package:fix_it/crewsec/team2.dart';
import 'package:fix_it/team.dart';

Future<void> _settle() async {
  for (var i = 0; i < 700; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

Future<TeamStore> _phone(String name) async {
  final s = TeamStore()..persist = false;
  s.fromJson({
    'self': 'M$name', 'team': 'T$name', 'name': 'Team',
    'key': base64.encode(Uint8List(32)..fillRange(0, 32, 7)),
    'members': [Member(id: 'M$name', name: name, updated: 1).toJson()],
  }, restore: true);
  await s.initSec(store: MemorySecrets());
  return s;
}

class _RadioNetwork {
  final nodes = <String, _Radio>{};
  void discover() {
    for (final a in nodes.values) {
      for (final b in nodes.values) {
        if (a != b && a.discovering && b.advertising && a.tag == b.tag) {
          a.seen.add(PeerInfo(b.id, b.me, b.name));
        }
      }
    }
  }
}

class _Pipe implements LinkConn {
  @override
  final String peerName;
  final input = StreamController<Uint8List>();
  final Duration latency;
  final Future<void>? holdSealed;
  bool _held = false;
  Future<void> _delivery = Future.value();
  late _Pipe other;
  _Pipe(this.peerName, {this.latency = Duration.zero, this.holdSealed});
  @override
  Stream<Uint8List> get frames => input.stream;
  @override
  Future<void> send(Uint8List data) async {
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    if (holdSealed != null && (_held || (data.length > Chunker.header && data[Chunker.header] == 4))) {
      _held = true;
      _delivery = _delivery.then((_) => holdSealed!).then((_) { if (!other.input.isClosed) other.input.add(data); });
      return;
    }
    scheduleMicrotask(() { if (!other.input.isClosed) other.input.add(data); });
  }
  @override
  Future<void> close() async {
    if (!input.isClosed) await input.close();
    if (!other.input.isClosed) await other.input.close();
  }
}

// Unlike the project's MemoryTransport, discovery honours Nearby's advertise role.
class _Radio implements LinkTransport, RoleAware, LiveRoleAware {
  final _RadioNetwork network;
  final String id;
  final String kind;
  final Duration latency;
  final Future<void>? holdSealed;
  bool advertising = true, discovering = true;
  bool _advertise = true, _discover = true;
  int starts = 0, stops = 0;
  String tag = '', me = '';
  final seen = StreamController<PeerInfo>.broadcast();
  final accepted = StreamController<LinkConn>.broadcast();
  _Radio(this.network, this.id, {this.kind = 'nearby', this.latency = Duration.zero, this.holdSealed});
  @override
  String get name => kind;
  @override
  int get maxFrame => 30000;
  @override
  int get bulkFrame => 30000;
  @override
  Stream<PeerInfo> get found => seen.stream;
  @override
  Stream<LinkConn> get incoming => accepted.stream;
  @override
  void setRole({required bool advertise, required bool discover}) {
    _advertise = advertise;
    _discover = discover;
  }
  @override
  Future<void> refreshRole() async {
    advertising = _advertise;
    discovering = _discover;
    network.discover();
  }
  @override
  Future<void> start({required String me, required String tag}) async {
    starts++;
    this.me = me;
    this.tag = tag;
    network.nodes[id] = this;
    await refreshRole();
  }
  @override
  Future<LinkConn> connect(PeerInfo p) async {
    final other = network.nodes[p.id];
    if (other == null) throw StateError('Phone out of range');
    final a = _Pipe(other.me, latency: latency, holdSealed: holdSealed), b = _Pipe(me, latency: other.latency, holdSealed: other.holdSealed);
    a.other = b;
    b.other = a;
    other.accepted.add(b);
    return a;
  }
  @override
  Future<void> stop() async { stops++; network.nodes.remove(id); }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('simultaneous Nearby and Wi-Fi links choose the same survivor on both phones', () async {
    SharedPreferences.setMockInitialValues({});
    final a = await _phone('Admin'), b = await _phone('Bob');
    await a.createTeam('Team');
    await a.team2!.add(b.sec!.card);
    b.teamId = a.teamId;
    b.sec!.team = await Team2.fromJson(a.team2!.toJson(), b.sec!.dev);
    final near = _RadioNetwork(), wifi = _RadioNetwork();
    final la = CrewLinkService.build(transports: [
      _Radio(near, 'a'),
      _Radio(wifi, 'a', kind: 'wifi', latency: const Duration(milliseconds: 80)),
    ], store: a, confirm: (_, _) async => true);
    final lb = CrewLinkService.build(transports: [
      _Radio(near, 'b', latency: const Duration(milliseconds: 80)),
      _Radio(wifi, 'b', kind: 'wifi'),
    ], store: b, confirm: (_, _) async => true);
    try {
      await la.start(); await lb.start();
      await _settle();
      // Both links are opened by A. B sees Nearby first; A sees Wi-Fi first.
      final links = await Future.wait([
        la.connect(la.peers['nearby:b']!),
        la.connect(la.peers['wifi:b']!),
      ]);
      await Future<void>.delayed(const Duration(seconds: 2));
      expect(links.where((s) => s.state == SessionState.open).length, 1,
        reason: 'Expected a common survivor. States: ${links.map((s) => '${s.transport}:${s.state.name}:${s.error}').join(', ')}. A: ${la.log.map((e) => e.text).join(' | ')}; B: ${lb.log.map((e) => e.text).join(' | ')}');
      expect(lb.sessions.where((s) => s.state == SessionState.open).length, 1);
      expect(links.singleWhere((s) => s.state == SessionState.open).transport,
        lb.sessions.singleWhere((s) => s.state == SessionState.open).transport);
    } finally {
      await la.stop(); await lb.stop();
    }
  });

  test('new team members advertise after joining so they can find each other without the admin', () async {
    SharedPreferences.setMockInitialValues({});
    final a = await _phone('Admin'), b = await _phone('Bob'), c = await _phone('Carol');
    await a.createTeam('Team');
    final net = _RadioNetwork();
    final ra = _Radio(net, 'a'), rb = _Radio(net, 'b'), rc = _Radio(net, 'c');
    CrewLink hub(TeamStore s, _Radio r) => CrewLinkService.build(
      transports: [r], store: s, confirm: (_, _) async => true,
    )..autoConnect = true;
    final la = hub(a, ra), lb = hub(b, rb), lc = hub(c, rc);
    try {
      await la.start();
      b.startJoin(await a.newInvite());
      await lb.start();
      await _settle();
      expect(b.joining, isNull, reason: lb.log.map((e) => e.text).join(' | '));
      final original = lb.sessions.singleWhere((s) => s.state == SessionState.open);
      expect(rb.advertising, isTrue);
      expect(rb.starts, 1);
      expect(rb.stops, 0, reason: 'Role update must not disconnect the approved link.');
      c.startJoin(await a.newInvite());
      await lc.start();
      await _settle();
      expect(c.joining, isNull, reason: lc.log.map((e) => e.text).join(' | '));
      expect(original.state, SessionState.open);
      await la.stop();
      await _settle();
      net.discover();
      await _settle();
      expect(lb.sessions.any((s) => s.state == SessionState.open && s.peerId == c.selfId), isTrue,
        reason: 'Both joins succeeded, but Bob advertise=${rb.advertising}, Carol advertise=${rc.advertising}; neither can discover the other.');
    } finally {
      await la.stop(); await lb.stop(); await lc.stop();
    }
  });

  test('member auth delayed on one transport still chooses a common survivor', () async {
    SharedPreferences.setMockInitialValues({});
    final a = await _phone('Admin'), b = await _phone('Bob');
    await a.createTeam('Team');
    await a.team2!.add(b.sec!.card);
    b.teamId = a.teamId;
    b.sec!.team = await Team2.fromJson(a.team2!.toJson(), b.sec!.dev);
    final near = _RadioNetwork(), wifi = _RadioNetwork();
    final auth = Completer<void>();
    final la = CrewLinkService.build(transports: [_Radio(near, 'a'), _Radio(wifi, 'a', kind: 'wifi')],
      store: a, confirm: (_, _) async => true);
    final lb = CrewLinkService.build(transports: [_Radio(near, 'b'), _Radio(wifi, 'b', kind: 'wifi', holdSealed: auth.future)],
      store: b, confirm: (_, _) async => true);
    try {
      await la.start(); await lb.start(); await _settle();
      final old = await la.connect(la.peers['wifi:b']!);
      await _settle();
      expect(old.state, SessionState.handshake);
      expect(lb.sessions.single.state, SessionState.confirm);
      // Bob already checked A, but A has not received Bob's auth yet.
      // The new Nearby link must not make them retain opposite connections.
      await la.connect(la.peers['nearby:b']!);
      await _settle();
      expect(la.sessions.where((s) => s.state == SessionState.open).length, 1,
        reason: 'A: ${la.log.map((e) => e.text).join(' | ')}; B: ${lb.log.map((e) => e.text).join(' | ')}');
      expect(lb.sessions.where((s) => s.state == SessionState.open).length, 1);
    } finally {
      if (!auth.isCompleted) auth.complete();
      await la.stop(); await lb.stop();
    }
  });

  test('a non-member claiming an open member ID cannot evict the authenticated link', () async {
    SharedPreferences.setMockInitialValues({});
    final a = await _phone('Admin'), b = await _phone('Bob'), stranger = await _phone('Stranger');
    await a.createTeam('Team');
    await a.team2!.add(b.sec!.card);
    b.teamId = a.teamId;
    b.sec!.team = await Team2.fromJson(a.team2!.toJson(), b.sec!.dev);
    final net = _RadioNetwork();
    final la = CrewLinkService.build(transports: [_Radio(net, 'a')], store: a, confirm: (_, _) async => true);
    final lb = CrewLinkService.build(transports: [_Radio(net, 'b')], store: b, confirm: (_, _) async => true);
    final fake = LinkSec(stranger.sec!.dev, await stranger.sec!.dev.card(b.selfId, 'Bob'));
    final rogue = CrewLink(transports: [_Radio(net, 'rogue')],
      identity: () => CrewIdentity(crewId: a.teamId, key: Uint8List(0), me: b.selfId, myName: 'Bob', sec: fake),
      confirmCode: (_, _) async => true);
    try {
      await la.start(); await lb.start(); await _settle();
      final real = await la.connect(la.peers['nearby:b']!);
      await real.opened;
      final existing = la.sessions.singleWhere((s) => s.state == SessionState.open);
      await rogue.start(); await _settle();
      final attack = await rogue.connect(rogue.peers['nearby:a']!);
      await _settle();
      expect(attack.state, SessionState.closed);
      expect(existing.state, SessionState.open);
      expect(real.state, SessionState.open);
      expect(la.sessions.where((s) => s.state == SessionState.open).length, 1);
    } finally {
      await rogue.stop(); await la.stop(); await lb.stop();
    }
  });

  for (final nearbyOnly in [false, true]) {
    test('joining enables member discovery in place (Nearby only=$nearbyOnly)', () async {
      SharedPreferences.setMockInitialValues({});
      final a = await _phone('Admin'), b = await _phone('Bob');
      await a.createTeam('Team');
      b.startJoin(await a.newInvite());
      final near = _RadioNetwork(), wifi = _RadioNetwork();
      final ra = _Radio(near, 'a'), rb = _Radio(near, 'b');
      final wa = _Radio(wifi, 'a', kind: 'wifi'), wb = _Radio(wifi, 'b', kind: 'wifi');
      final allow = Completer<bool>();
      var adminCodes = 0, joinerCodes = 0;
      final la = CrewLinkService.build(transports: [ra, wa], store: a,
        confirm: (_, _) { adminCodes++; return allow.future; })..autoConnect = true;
      final lb = CrewLinkService.build(transports: [rb, wb], store: b,
        confirm: (_, _) async { joinerCodes++; return true; })..autoConnect = true..nearbyOnly = nearbyOnly;
      try {
        await la.start(); await lb.start(); await _settle();
        expect(wb.starts, 0, reason: 'Every invitation uses Nearby only.');
        expect(rb.advertising, isFalse);
        final approvedLink = lb.sessions.singleWhere((s) => s.state == SessionState.confirm);
        allow.complete(true);
        await _settle();
        expect(b.joining, isNull);
        expect(approvedLink.state, SessionState.open);
        expect(rb.advertising, isTrue);
        expect(rb.starts, 1);
        expect(rb.stops, 0);
        expect(wb.starts, nearbyOnly ? 0 : 1);
        expect(lb.activeTransports.contains('wifi'), !nearbyOnly);
        expect(adminCodes, 1);
        expect(joinerCodes, 1);
      } finally {
        if (!allow.isCompleted) allow.complete(false);
        await la.stop(); await lb.stop();
      }
    });
  }

  test('Nearby starts advertising after a join without stopping discovery or endpoints', () async {
    final calls = <String>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const methods = MethodChannel('nearby_connections');
    const events = MethodChannel('nearby_connections/events');
    messenger.setMockMethodCallHandler(methods, (call) async { calls.add(call.method); return true; });
    messenger.setMockMethodCallHandler(events, (_) async => null);
    final transport = NearbyTransport()..setRole(advertise: false, discover: true);
    try {
      await transport.start(me: 'Bob', tag: 'tag');
      expect(calls, ['startDiscovery']);
      transport.setRole(advertise: true, discover: true);
      await transport.refreshRole();
      await transport.refreshRole();
      expect(calls, ['startDiscovery', 'startAdvertising']);
    } finally {
      await transport.stop();
      messenger.setMockMethodCallHandler(methods, null);
      messenger.setMockMethodCallHandler(events, null);
    }
  });
}
