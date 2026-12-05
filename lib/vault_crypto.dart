// Pure crypto helpers for the vault (unit-tested).
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:encrypt/encrypt.dart' as enc;

final _rng = Random.secure();
Uint8List randomBytes(int n) => Uint8List.fromList(List.generate(n, (_) => _rng.nextInt(256)));

/// PBKDF2-HMAC-SHA256, one 32-byte block.
Uint8List pbkdf2(String pin, Uint8List salt, int iterations) {
  final h = Hmac(sha256, utf8.encode(pin));
  final block = Uint8List.fromList([...salt, 0, 0, 0, 1]);
  var u = Uint8List.fromList(h.convert(block).bytes);
  final out = Uint8List.fromList(u);
  for (var i = 1; i < iterations; i++) {
    u = Uint8List.fromList(h.convert(u).bytes);
    for (var k = 0; k < out.length; k++) {
      out[k] ^= u[k];
    }
  }
  return out;
}

/// AES-256-GCM. Output: base64(iv) + ':' + base64(ciphertext+tag).
String seal(Uint8List key, List<int> plain) {
  final iv = enc.IV(randomBytes(12));
  final e = enc.Encrypter(enc.AES(enc.Key(key), mode: enc.AESMode.gcm));
  return '${iv.base64}:${e.encryptBytes(plain, iv: iv).base64}';
}

/// Throws if the key is wrong or the data was tampered with (GCM tag check).
Uint8List open(Uint8List key, String sealed) {
  final i = sealed.indexOf(':');
  if (i < 0) throw const FormatException('bad vault data');
  final iv = enc.IV.fromBase64(sealed.substring(0, i));
  final e = enc.Encrypter(enc.AES(enc.Key(key), mode: enc.AESMode.gcm));
  return Uint8List.fromList(e.decryptBytes(enc.Encrypted.fromBase64(sealed.substring(i + 1)), iv: iv));
}

/// Binary AES-256-GCM for large blobs (vault videos): iv(12) ‖ ciphertext+tag.
Uint8List sealBytes(Uint8List key, Uint8List plain) {
  final iv = randomBytes(12);
  final e = enc.Encrypter(enc.AES(enc.Key(key), mode: enc.AESMode.gcm));
  return Uint8List.fromList([...iv, ...e.encryptBytes(plain, iv: enc.IV(iv)).bytes]);
}

Uint8List openBytes(Uint8List key, Uint8List sealed) {
  final e = enc.Encrypter(enc.AES(enc.Key(key), mode: enc.AESMode.gcm));
  return Uint8List.fromList(e.decryptBytes(enc.Encrypted(sealed.sublist(12)), iv: enc.IV(sealed.sublist(0, 12))));
}
