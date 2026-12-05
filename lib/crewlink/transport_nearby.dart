// Crew Link over Google Nearby Connections (Bluetooth + Wi-Fi direct, no network needed). Android only.
// Nearby's own connection is accepted automatically: the Crew Link handshake on top does the crew check and the
// 4-digit confirm, so users see one code, not two.
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:nearby_connections/nearby_connections.dart';
import 'link.dart';
import 'nearby_status.dart';

const _service = 'uk.demo.fix_it.crewlink';

class _NearbyConn implements LinkConn {
  final String id;
  @override
  final String peerName;
  final _in = StreamController<Uint8List>();
  _NearbyConn(this.id, this.peerName);
  @override
  Stream<Uint8List> get frames => _in.stream;
  @override
  Future<void> send(Uint8List f) => Nearby().sendBytesPayload(id, f);
  @override
  Future<void> close() async { try { await Nearby().disconnectFromEndpoint(id); } catch (_) {} if (!_in.isClosed) await _in.close(); }
}

class NearbyTransport implements LinkTransport, RoleAware, LiveRoleAware {
  bool _adv = true, _disc = true;
  bool _advertising = false, _discovering = false;
  /// v2.37: a joiner only discovers; everyone else advertises and discovers. (Same P2P_CLUSTER strategy as v2.36,
  /// so v2.36 phones still see us.)
  @override
  void setRole({required bool advertise, required bool discover}) { _adv = advertise; _disc = discover; }
  @override
  String get name => 'nearby';
  @override
  int get maxFrame => 30000; // BYTES payloads are capped at 32 KB
  @override
  int get bulkFrame => 30000;
  final _found = StreamController<PeerInfo>.broadcast();
  final _incoming = StreamController<LinkConn>.broadcast();
  final _conns = <String, _NearbyConn>{};
  final _pending = <String, Completer<LinkConn>>{};
  String _tag = '', _ep = '';
  @override
  Stream<PeerInfo> get found => _found.stream;
  @override
  Stream<LinkConn> get incoming => _incoming.stream;

  // endpoint name carries the crew tag so other crews are filtered out: "<tag>|<name>"
  @override
  Future<void> start({required String me, required String tag}) async {
    _tag = tag;
    _ep = '$tag|$me';
    await refreshRole();
  }

  /// Becoming a member only needs to start advertising. Stopping endpoints here would discard the approved join.
  @override
  Future<void> refreshRole() async {
    if (_adv && !_advertising) {
      try {
        if (!await Nearby().startAdvertising(_ep, Strategy.P2P_CLUSTER, serviceId: _service, onConnectionInitiated: _init, onConnectionResult: _result, onDisconnected: _gone)) throw StateError('the phone refused');
      } catch (e) {
        if (!nearbyAlreadyRunning(e)) throw NearbyStartError('advertising', e); // 8001: already advertising is fine
      }
      _advertising = true;
    } else if (!_adv && _advertising) {
      await Nearby().stopAdvertising();
      _advertising = false;
    }
    if (_disc && !_discovering) {
      try {
        if (!await Nearby().startDiscovery(_ep, Strategy.P2P_CLUSTER, serviceId: _service,
          onEndpointFound: (id, n, _) { final p = n.split('|'); if (p.length > 1 && p.first == _tag) _found.add(PeerInfo(id, p.sublist(1).join('|'), name)); },
          onEndpointLost: (_) {})) {
          throw StateError('the phone refused');
        }
      } catch (e) {
        if (!nearbyAlreadyRunning(e)) throw NearbyStartError('discovery', e); // 8002: already discovering is fine
      }
      _discovering = true;
    } else if (!_disc && _discovering) {
      await Nearby().stopDiscovery();
      _discovering = false;
    }
  }

  Future<void> _init(String id, ConnectionInfo info) async {
    final p = info.endpointName.split('|');
    if (p.first != _tag) { await Nearby().rejectConnection(id); return; }
    final c = _NearbyConn(id, p.length > 1 ? p.sublist(1).join('|') : 'Phone');
    _conns[id] = c;
    await Nearby().acceptConnection(id, onPayLoadRecieved: (eid, pl) { if (pl.type == PayloadType.BYTES && pl.bytes != null) _conns[eid]?._in.add(pl.bytes!); });
  }

  void _result(String id, Status s) {
    final c = _conns[id];
    final w = _pending.remove(id);
    if (s != Status.CONNECTED || c == null) { w?.completeError('Not connected'); return; }
    if (w != null) { w.complete(c); } else { _incoming.add(c); }
  }

  // v2.37: a drop also fails a connect still waiting (it used to wait the full 30 s).
  void _gone(String id) { final c = _conns.remove(id); c?._in.close(); _pending.remove(id)?.completeError('disconnected'); }

  @override
  Future<LinkConn> connect(PeerInfo p) async {
    final w = Completer<LinkConn>();
    _pending[p.id] = w;
    try {
      await Nearby().requestConnection(_ep, p.id, onConnectionInitiated: _init, onConnectionResult: _result, onDisconnected: _gone);
    } catch (e) { _pending.remove(p.id); rethrow; }
    return w.future.timeout(const Duration(seconds: 25), onTimeout: () { _pending.remove(p.id); throw TimeoutException('Nearby connect timeout'); });
  }

  @override
  Future<void> stop() async {
    try { await Nearby().stopAdvertising(); } catch (_) {}
    try { await Nearby().stopDiscovery(); } catch (_) {}
    try { await Nearby().stopAllEndpoints(); } catch (_) {}
    _advertising = false; _discovering = false;
    for (final w in _pending.values) { if (!w.isCompleted) w.completeError('stopped'); }
    _pending.clear(); _conns.clear();
  }
}
