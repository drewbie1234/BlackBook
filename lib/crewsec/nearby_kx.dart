// v2.32 fix for Send to a nearby phone: the file key is no longer sent next to the file. Each phone makes a
// one-off X25519 key, they swap the public halves ('FXP2' + 32 bytes) and both work out the same file key.
// Someone listening sees only public keys. The 4-digit Nearby code both users already confirm is mixed in, so a
// phone in the middle would show different codes.
import 'dart:convert';
import 'dart:typed_data';
import 'sec.dart';

class NearbyKx {
  final XKeys e;
  NearbyKx._(this.e);
  static Future<NearbyKx> start() async => NearbyKx._(await xNew());
  static const tag = 'FXP2';
  Uint8List hello() => cat([ascii.encode(tag), e.pub]);
  static Uint8List? parse(Uint8List b) => b.length == 36 && ascii.decode(b.sublist(0, 4), allowInvalid: true) == tag ? Uint8List.fromList(b.sublist(4)) : null;
  /// [senderPub]/[receiverPub] in that order on both phones; [code] = the Nearby authentication token.
  Future<Uint8List> key(Uint8List peer, {required bool sender, required String code}) async {
    final s = sender ? e.pub : peer, r = sender ? peer : e.pub;
    return hkdf(await dh(e.priv, peer), salt: cat([s, r]), info: 'BBNEARBY2|$code');
  }
}
