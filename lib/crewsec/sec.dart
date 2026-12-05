// v2.32 Crew security foundation: the small set of primitives everything else uses.
//   Ed25519      signatures (team log entries, items, identity binding)
//   X25519       key agreement (Noise handshake, sealing a key to one device)
//   AES-256-GCM  all symmetric encryption. On Android this runs in the OS crypto (ARMv8 AES instructions) through
//                cryptography_flutter; tests and desktop use the Dart implementation.
//   HKDF/HMAC-SHA256, SHA-256
// Licence: cryptography / cryptography_flutter are Apache-2.0.
import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart' as c;
import 'package:cryptography/cryptography.dart';
import '../vault_crypto.dart' as vc;

final _aes = AesGcm.with256bits();
final _x = X25519();
final _ed = Ed25519();

Uint8List rnd(int n) => vc.randomBytes(n);
Uint8List sha256(List<int> b) => Uint8List.fromList(c.sha256.convert(b).bytes);
Uint8List hmac256(List<int> key, List<int> msg) => Uint8List.fromList(c.Hmac(c.sha256, key).convert(msg).bytes);
Uint8List cat(List<List<int>> parts) { final b = BytesBuilder(copy: false); for (final p in parts) { b.add(p); } return b.toBytes(); }
bool ctEq(List<int> a, List<int> b) { if (a.length != b.length) return false; var d = 0; for (var i = 0; i < a.length; i++) { d |= a[i] ^ b[i]; } return d == 0; }
String b64(List<int> b) => base64Url.encode(b).replaceAll('=', '');
Uint8List unb64(String s) => base64Url.decode(s.padRight((s.length + 3) & ~3, '='));

/// HKDF-SHA256 (RFC 5869), [n] bytes.
Uint8List hkdf(List<int> ikm, {List<int> salt = const [], String info = '', int n = 32}) {
  final prk = hmac256(salt.isEmpty ? Uint8List(32) : salt, ikm);
  final out = BytesBuilder();
  var t = <int>[];
  for (var i = 1; out.length < n; i++) { t = hmac256(prk, [...t, ...utf8.encode(info), i]); out.add(t); }
  return Uint8List.sublistView(out.toBytes(), 0, n);
}

// ── AES-256-GCM ──
/// Encrypt with an explicit 12-byte nonce. Returns ct‖tag(16).
Future<Uint8List> gcmSeal(List<int> key, List<int> nonce, List<int> plain, {List<int> aad = const []}) async {
  final box = await _aes.encrypt(plain, secretKey: SecretKeyData(key), nonce: nonce, aad: aad);
  final out = Uint8List(box.cipherText.length + 16);
  out.setRange(0, box.cipherText.length, box.cipherText);
  out.setRange(box.cipherText.length, out.length, box.mac.bytes);
  return out;
}
/// Throws on a wrong key or any change.
Future<Uint8List> gcmOpen(List<int> key, List<int> nonce, Uint8List sealed, {List<int> aad = const []}) async {
  if (sealed.length < 16) throw const FormatException('short');
  final n = sealed.length - 16;
  final p = await _aes.decrypt(SecretBox(Uint8List.sublistView(sealed, 0, n), nonce: nonce, mac: Mac(Uint8List.sublistView(sealed, n))), secretKey: SecretKeyData(key), aad: aad);
  return p is Uint8List ? p : Uint8List.fromList(p);
}
/// Random nonce form: nonce(12)‖ct‖tag.
Future<Uint8List> seal(List<int> key, List<int> plain, {List<int> aad = const []}) async { final n = rnd(12); return cat([n, await gcmSeal(key, n, plain, aad: aad)]); }
Future<Uint8List> open(List<int> key, Uint8List b, {List<int> aad = const []}) => gcmOpen(key, Uint8List.sublistView(b, 0, 12), Uint8List.sublistView(b, 12), aad: aad);

// ── X25519 / Ed25519 ──
class XKeys { final Uint8List priv, pub; const XKeys(this.priv, this.pub); }
Future<XKeys> xFromSeed(List<int> seed) async { final k = await _x.newKeyPairFromSeed(seed); return XKeys(Uint8List.fromList(seed), Uint8List.fromList((await k.extractPublicKey()).bytes)); }
Future<XKeys> xNew() => xFromSeed(rnd(32));
Future<Uint8List> dh(List<int> priv, List<int> pub) async {
  final k = await _x.newKeyPairFromSeed(priv);
  final s = await (await _x.sharedSecretKey(keyPair: k, remotePublicKey: SimplePublicKey(pub, type: KeyPairType.x25519))).extractBytes();
  if (s.every((b) => b == 0)) throw const FormatException('bad public key');
  return Uint8List.fromList(s);
}

class EdKeys { final Uint8List seed, pub; const EdKeys(this.seed, this.pub); }
Future<EdKeys> edFromSeed(List<int> seed) async { final k = await _ed.newKeyPairFromSeed(seed); return EdKeys(Uint8List.fromList(seed), Uint8List.fromList((await k.extractPublicKey()).bytes)); }
Future<Uint8List> sign(EdKeys k, List<int> msg) async => Uint8List.fromList((await _ed.sign(msg, keyPair: await _ed.newKeyPairFromSeed(k.seed))).bytes);
Future<bool> verify(List<int> pub, List<int> msg, List<int> sig) async {
  if (pub.length != 32 || sig.length != 64) return false;
  try { return await _ed.verify(msg, signature: Signature(sig, publicKey: SimplePublicKey(pub, type: KeyPairType.ed25519))); } catch (_) { return false; }
}

// ── sealed box: a secret for one device only ──
/// ephPub(32)‖nonce(12)‖ct‖tag. Only the holder of [toPub]'s private key can open it.
Future<Uint8List> sealTo(List<int> toPub, List<int> secret, {String ctx = 'BBSEAL1'}) async {
  final e = await xNew();
  final k = hkdf(await dh(e.priv, toPub), salt: cat([e.pub, toPub]), info: ctx);
  return cat([e.pub, await seal(k, secret, aad: utf8.encode(ctx))]);
}
Future<Uint8List> openFrom(XKeys me, Uint8List box, {String ctx = 'BBSEAL1'}) async {
  if (box.length < 32 + 12 + 16) throw const FormatException('short');
  final ep = Uint8List.sublistView(box, 0, 32);
  final k = hkdf(await dh(me.priv, ep), salt: cat([ep, me.pub]), info: ctx);
  return open(k, Uint8List.sublistView(box, 32), aad: utf8.encode(ctx));
}

/// Short, stable id for a device: from its signing key.
String deviceIdOf(List<int> edPub) => 'D${b64(sha256(edPub).sublist(0, 12))}';

/// 4 digits from a handshake hash (shown on both phones for a join).
String digits(List<int> h) { final x = hmac256(h, utf8.encode('code')); return (((x[0] << 16) | (x[1] << 8) | x[2]) % 10000).toString().padLeft(4, '0'); }
