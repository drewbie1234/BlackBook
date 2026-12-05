import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/crewsec/noise.dart';
import 'package:fix_it/crewsec/sec.dart';

String hex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
Uint8List k(int b) => Uint8List(32)..fillRange(0, 32, b);

void main() {
  test('Noise XX matches the Python noiseprotocol package byte for byte', () async {
    final i = Noise(initiator: true, s: await xFromSeed(k(1)), prologue: utf8.encode('BBLINK2'), fixedE: await xFromSeed(k(2)));
    final r = Noise(initiator: false, s: await xFromSeed(k(3)), prologue: utf8.encode('BBLINK2'), fixedE: await xFromSeed(k(4)));
    final m1 = await i.write(); await r.read(m1);
    final m2 = await r.write(utf8.encode('two')); expect(utf8.decode(await i.read(m2)), 'two');
    final m3 = await i.write(utf8.encode('three')); expect(utf8.decode(await r.read(m3)), 'three');
    expect(hex(m1), 'ce8d3ad1ccb633ec7b70c17814a5c76ecd029685050d344745ba05870e587d59');
    expect(hex(m2), 'ac01b2209e86354fb853237b5de0f4fab13c7fcbf433a61c019369617fecf10bd4c9856676fde558f69b9347b4f34194bf4af4b72afef9b550038a764652bcd402574afc60ed28616f0665f77b8604df69a09c46c1ec67261ccbd99875336d3bf8844d');
    expect(hex(m3), '599b61d8987775d21570135cae3d36e5cdf4629e9dd0f9506de827d8ee9e17ed5dff58474932721bbbc2c9f72514fc90e37244b81d3628245bbf3261cecc648ac4190af17a');
    expect(hex(i.h), '04acfcc0643973149e694bc5b3f596ea9f8dd4274750170a49af87600d9491a0');
    final (send, _) = i.split();
    expect(hex(await send.encrypt(const [], utf8.encode('hello'))), '1e9f96ef3a1545be8ccd5e329a0eb2985530379780');
    expect(ctEq(i.rs!, (await xFromSeed(k(3))).pub), isTrue);
    expect(ctEq(r.rs!, (await xFromSeed(k(1))).pub), isTrue);
  });

  test('a tampered handshake fails', () async {
    final i = Noise(initiator: true, s: await xNew()), r = Noise(initiator: false, s: await xNew());
    await r.read(await i.write());
    final m2 = await r.write();
    m2[40] ^= 1;
    expect(() => i.read(m2), throwsA(anything));
  });
}
