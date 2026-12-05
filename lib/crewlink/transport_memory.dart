// In-process transport: two (or more) CrewLink hubs in one process, for tests and demos.
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'link.dart';

class MemoryNetwork {
  final nodes = <String, MemoryTransport>{};
}

class _MemConn implements LinkConn {
  @override
  final String peerName;
  final _in = StreamController<Uint8List>();
  late _MemConn other;
  final int cap;
  _MemConn(this.peerName, this.cap);
  @override
  Stream<Uint8List> get frames => _in.stream;
  @override
  Future<void> send(Uint8List f) async {
    if (f.length > cap) throw StateError('frame ${f.length} > $cap');
    scheduleMicrotask(() { if (!other._in.isClosed) other._in.add(f); });
  }
  @override
  Future<void> close() async { if (!_in.isClosed) await _in.close(); if (!other._in.isClosed) await other._in.close(); }
}

class MemoryTransport implements LinkTransport {
  final MemoryNetwork net;
  final String id;
  @override
  final int maxFrame;
  @override
  final int bulkFrame;
  String _me = '', _tag = '';
  final _found = StreamController<PeerInfo>.broadcast();
  final _incoming = StreamController<LinkConn>.broadcast();
  /// Every frame sent through this node (for tests that check nothing is sent in the clear).
  final sent = <Uint8List>[];
  /// v2.37.1 tests: pretend to be another transport ('nearby', 'wifi') and take time to connect, like a real radio.
  final String kind;
  final Duration delay;
  /// v2.37.2 tests: fail to start (e.g. Wi-Fi off).
  final Object? failStart;
  /// v2.37.2 tests: connects fail with this after [delay] (e.g. a Wi-Fi that isolates clients).
  final Object? connectError;
  /// Connects made from this node.
  int connects = 0;
  MemoryTransport(this.net, this.id, {this.maxFrame = 1024, int? bulkFrame, this.kind = 'memory', this.delay = Duration.zero, this.failStart, this.connectError}) : bulkFrame = bulkFrame ?? maxFrame;
  /// v2.37.2 tests: report every other node again (real radios repeat discoveries).
  void rediscover() { for (final n in net.nodes.values) { if (n != this && n._tag == _tag) _found.add(PeerInfo(n.id, n._me, name)); } }
  @override
  String get name => kind;
  @override
  Stream<PeerInfo> get found => _found.stream;
  @override
  Stream<LinkConn> get incoming => _incoming.stream;
  @override
  Future<void> start({required String me, required String tag}) async {
    if (failStart != null) throw failStart!;
    _me = me; _tag = tag;
    net.nodes[id] = this;
    for (final n in net.nodes.values) {
      if (n == this || n._tag != _tag) continue;
      n._found.add(PeerInfo(id, _me, name));
      _found.add(PeerInfo(n.id, n._me, name));
    }
  }
  @override
  Future<LinkConn> connect(PeerInfo p) async {
    connects++;
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    if (connectError != null) throw connectError!;
    final o = net.nodes[p.id]!;
    final a = _Spy(_MemConn(o._me, math.max(maxFrame, bulkFrame)), sent), b = _MemConn(_me, math.max(o.maxFrame, o.bulkFrame));
    a.inner.other = b; b.other = a.inner;
    o._incoming.add(b);
    return a;
  }
  @override
  Future<void> stop() async { net.nodes.remove(id); }
}

class _Spy implements LinkConn {
  final _MemConn inner;
  final List<Uint8List> log;
  _Spy(this.inner, this.log);
  @override
  String get peerName => inner.peerName;
  @override
  Stream<Uint8List> get frames => inner.frames;
  @override
  Future<void> send(Uint8List f) { log.add(f); return inner.send(f); }
  @override
  Future<void> close() => inner.close();
}
