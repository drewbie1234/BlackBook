// Crew Link over the local network: same Wi-Fi or one phone's hotspot. Discovery by a small UDP broadcast beacon
// (crew tag + name + TCP port, never the key), data over TCP with 4-byte length-prefixed frames.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'link.dart';

const lanBeaconPort = 47811;
/// v2.37: TCP port tried first, so an invite QR can say where to reach the admin (falls back to any free port).
const lanLinkPort = 47812;
/// v2.37 test seam / app hook: hold a Wi-Fi multicast lock while searching (Android drops broadcasts without it).
Future<void> Function(bool on) lanMulticastLock = (_) async {};
/// v2.32 phones accept frames up to 4 MB (v2.20–2.31 phones: 1 MB, so they're only sent 64 KB frames).
const kLanMaxFrame = 4 << 20;

class _TcpConn implements LinkConn, EndReason {
  final Socket s;
  @override
  final String peerName;
  final _in = StreamController<Uint8List>();
  // v2.32: a list of pending chunks instead of re-copying the whole buffer on every read
  final _pend = <Uint8List>[];
  int _have = 0;
  String _end = '';
  @override
  String get endReason => _end;
  _TcpConn(this.s, this.peerName) {
    s.setOption(SocketOption.tcpNoDelay, true);
    // v2.37: a dead peer is also noticed by the link heartbeat; keepalive helps the OS drop it.
    // v2.38.2: and probes early (after 15 s idle, every 10 s), so a Wi-Fi that quietly drops idle connections keeps seeing traffic.
    try { s.setRawOption(RawSocketOption.fromBool(RawSocketOption.levelSocket, 9 /* SO_KEEPALIVE */, true)); } catch (_) {}
    for (final o in const [(4, 15) /* TCP_KEEPIDLE */, (5, 10) /* TCP_KEEPINTVL */, (6, 3) /* TCP_KEEPCNT */]) {
      try { s.setRawOption(RawSocketOption.fromInt(6 /* IPPROTO_TCP */, o.$1, o.$2)); } catch (_) {}
    }
    s.listen(_data, onDone: () { if (_end.isEmpty) _end = 'the other phone closed the connection'; _in.close(); }, onError: (e) { _end = 'socket error: ${'$e'.replaceAll(RegExp(r'\s+'), ' ')}'; _in.close(); });
  }
  Uint8List _take(int n) {
    final out = Uint8List(n);
    var o = 0;
    while (o < n) {
      final c = _pend.first, k = c.length <= n - o ? c.length : n - o;
      out.setRange(o, o + k, c);
      o += k;
      if (k == c.length) { _pend.removeAt(0); } else { _pend[0] = Uint8List.sublistView(c, k); }
    }
    _have -= n;
    return out;
  }
  int _peek4() { final h = _take(4); _pend.insert(0, h); _have += 4; return (h[0] << 24) | (h[1] << 16) | (h[2] << 8) | h[3]; }
  void _data(Uint8List d) {
    _pend.add(d); _have += d.length;
    while (_have >= 4) {
      final n = _peek4();
      if (n > kLanMaxFrame) { _end = 'this phone dropped it: bad frame size $n'; s.destroy(); return; }
      if (_have < 4 + n) break;
      _take(4);
      _in.add(_take(n));
    }
  }
  @override
  Stream<Uint8List> get frames => _in.stream;
  @override
  Future<void> send(Uint8List f) async { s.add(Uint8List(4)..[0] = (f.length >> 24) & 255..[1] = (f.length >> 16) & 255..[2] = (f.length >> 8) & 255..[3] = f.length & 255); s.add(f); await s.flush(); }
  @override
  Future<void> close() async { if (_end.isEmpty) _end = 'this phone closed it'; await s.close(); }
}

class LanTransport implements LinkTransport, ReachHints, RoleAware {
  bool _adv = true;
  /// v2.37.1: a joiner listens for the admin's beacon but doesn't beacon itself.
  @override
  void setRole({required bool advertise, required bool discover}) { _adv = advertise; }
  /// v2.37: this phone's Wi-Fi addresses with the link port ("192.168.1.20:47812") for the invite QR.
  @override
  List<String> reach = const [];
  final _bcast = <InternetAddress>[];
  @override
  String get name => 'wifi';
  @override
  int get maxFrame => 64 * 1024;
  @override
  int get bulkFrame => (1 << 20) + 4096;
  final _found = StreamController<PeerInfo>.broadcast();
  final _incoming = StreamController<LinkConn>.broadcast();
  ServerSocket? _server;
  RawDatagramSocket? _udp;
  Timer? _beacon;
  final _id = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  String _me = '', _tag = '';
  @override
  Stream<PeerInfo> get found => _found.stream;
  @override
  Stream<LinkConn> get incoming => _incoming.stream;

  @override
  Future<void> start({required String me, required String tag}) async {
    // v2.38.3: a second start never leaves the first server, beacon or socket running (the port changed between runs
    // in the logs, so the other phone kept trying an address that no longer listened)
    if (_server != null || _udp != null || _beacon != null) await stop();
    _me = me; _tag = tag;
    try { _server = await ServerSocket.bind(InternetAddress.anyIPv4, lanLinkPort); } catch (_) { _server = await ServerSocket.bind(InternetAddress.anyIPv4, 0); }
    try { await lanMulticastLock(true); } catch (_) {}
    // v2.37: also beacon to each network's own broadcast address (many routers and hotspots drop 255.255.255.255)
    _bcast..clear()..add(InternetAddress('255.255.255.255'));
    final mine = <String>[];
    try {
      for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
        for (final a in i.addresses) {
          if (a.isLoopback) continue;
          final p = a.address.split('.');
          if (p.length != 4) continue;
          mine.add('${a.address}:${_server!.port}');
          _bcast.add(InternetAddress('${p[0]}.${p[1]}.${p[2]}.255'));
        }
      }
    } catch (_) {}
    reach = mine;
    _server!.listen((s) => _incoming.add(_TcpConn(s, 'Phone')));
    _udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, lanBeaconPort, reuseAddress: true);
    _udp!.broadcastEnabled = true;
    _udp!.listen((e) {
      if (e != RawSocketEvent.read) return;
      final d = _udp!.receive();
      if (d == null) return;
      try {
        final j = jsonDecode(utf8.decode(d.data)) as Map;
        if (j['bb'] != 'link1' || j['tag'] != _tag || j['id'] == _id) return;
        _found.add(PeerInfo('${d.address.address}:${j['port']}', '${j['name']}', name));
      } catch (_) {}
    });
    final msg = utf8.encode(jsonEncode({'bb': 'link1', 'tag': _tag, 'id': _id, 'name': _me, 'port': _server!.port}));
    void beacon() { if (!_adv) return; for (final b in _bcast) { try { _udp?.send(msg, b, lanBeaconPort); } catch (_) {} } }
    beacon();
    // v2.30.3 battery: every 2 s for the first 30 s (finding a crew mate quickly), then every 10 s
    var n = 0;
    _beacon = Timer.periodic(const Duration(seconds: 2), (t) {
      beacon();
      if (++n == 15) { t.cancel(); _beacon = Timer.periodic(const Duration(seconds: 10), (_) => beacon()); }
    });
  }

  @override
  Future<LinkConn> connect(PeerInfo p) async {
    final i = p.id.lastIndexOf(':');
    final s = await Socket.connect(p.id.substring(0, i), int.parse(p.id.substring(i + 1)), timeout: const Duration(seconds: 8));
    return _TcpConn(s, p.name);
  }

  @override
  Future<void> stop() async { _beacon?.cancel(); _udp?.close(); await _server?.close(); _udp = null; _server = null; reach = const []; try { await lanMulticastLock(false); } catch (_) {} }
}
