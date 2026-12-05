// v2.32 Noise_XX_25519_AESGCM_SHA256 (noiseprotocol.org rev 34), written for Crew Link.
//   -> e
//   <- e, ee, s, es
//   -> s, se
// Both phones prove their long-term X25519 key; the session keys come only from fresh ephemeral keys, so a key
// stolen later can't decrypt what was recorded (forward secrecy). Checked against the Python `noiseprotocol`
// package in test/v232_test.dart (fixed vectors).
import 'dart:convert';
import 'dart:typed_data';
import 'sec.dart';

const kNoiseName = 'Noise_XX_25519_AESGCM_SHA256';

Uint8List _nonce(int n) { final b = Uint8List(12); final d = ByteData.sublistView(b); d.setUint32(4, n ~/ 0x100000000); d.setUint32(8, n % 0x100000000); return b; }

/// One direction of an open session. Nonces count up; a gap, replay or reorder fails to decrypt.
class CipherState {
  Uint8List? k;
  int n = 0;
  CipherState([this.k]);
  bool get hasKey => k != null;
  Future<Uint8List> encrypt(List<int> ad, List<int> p) async { if (k == null) return Uint8List.fromList(p); final c = await gcmSeal(k!, _nonce(n), p, aad: ad); n++; return c; }
  Future<Uint8List> decrypt(List<int> ad, Uint8List c) async { if (k == null) return c; final p = await gcmOpen(k!, _nonce(n), c, aad: ad); n++; return p; }
}

(Uint8List, Uint8List) _hkdf2(List<int> ck, List<int> ikm) {
  final t = hmac256(ck, ikm);
  final o1 = hmac256(t, [1]);
  return (o1, hmac256(t, [...o1, 2]));
}

class Noise {
  final bool initiator;
  final XKeys s;
  /// Fixed ephemeral key: test vectors only.
  final XKeys? fixedE;
  XKeys? e;
  Uint8List? re, rs;
  late Uint8List h, ck;
  final cs = CipherState();
  int step = 0;
  Noise({required this.initiator, required this.s, List<int> prologue = const [], this.fixedE}) {
    final name = utf8.encode(kNoiseName);
    h = name.length <= 32 ? (Uint8List(32)..setRange(0, name.length, name)) : sha256(name);
    ck = Uint8List.fromList(h);
    _mixHash(prologue);
  }
  void _mixHash(List<int> d) => h = sha256([...h, ...d]);
  void _mixKey(List<int> ikm) { final (a, b) = _hkdf2(ck, ikm); ck = a; cs..k = b..n = 0; }
  Future<Uint8List> _encHash(List<int> p) async { final c = await cs.encrypt(h, p); _mixHash(c); return c; }
  Future<Uint8List> _decHash(Uint8List c) async { final p = await cs.decrypt(h, c); _mixHash(c); return p; }

  /// Next handshake message to send (step 0 and 2 for the initiator, 1 for the responder).
  Future<Uint8List> write([List<int> payload = const []]) async {
    final out = BytesBuilder();
    switch (step) {
      case 0:
        e = fixedE ?? await xNew();
        out.add(e!.pub); _mixHash(e!.pub);
      case 1:
        e = fixedE ?? await xNew();
        out.add(e!.pub); _mixHash(e!.pub);
        _mixKey(await dh(e!.priv, re!));
        out.add(await _encHash(s.pub));
        _mixKey(await dh(s.priv, re!));
      case 2:
        out.add(await _encHash(s.pub));
        _mixKey(await dh(s.priv, re!));
      default: throw StateError('handshake done');
    }
    out.add(await _encHash(payload));
    step++;
    return out.toBytes();
  }

  /// Read the peer's handshake message; returns its payload. Throws if anything doesn't check out.
  Future<Uint8List> read(Uint8List m) async {
    var i = 0;
    Uint8List take(int n) { if (m.length < i + n) throw const FormatException('short handshake'); final r = Uint8List.sublistView(m, i, i + n); i += n; return r; }
    switch (step) {
      case 0:
        re = Uint8List.fromList(take(32)); _mixHash(re!);
      case 1:
        re = Uint8List.fromList(take(32)); _mixHash(re!);
        _mixKey(await dh(e!.priv, re!));
        rs = Uint8List.fromList(await _decHash(take(48)));
        _mixKey(await dh(e!.priv, rs!));
      case 2:
        rs = Uint8List.fromList(await _decHash(take(48)));
        _mixKey(await dh(e!.priv, rs!));
      default: throw StateError('handshake done');
    }
    final p = await _decHash(Uint8List.sublistView(m, i));
    step++;
    return p;
  }

  bool get done => step == 3;
  /// (send, receive) cipher states. [h] is the handshake hash: the same on both phones, used for channel binding.
  (CipherState, CipherState) split() {
    final (a, b) = _hkdf2(ck, const []);
    return initiator ? (CipherState(a), CipherState(b)) : (CipherState(b), CipherState(a));
  }
}
