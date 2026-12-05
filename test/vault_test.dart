import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/vault.dart';
import 'package:fix_it/vault_crypto.dart' as vc;
import 'package:fix_it/projects.dart';

void main() {
  test('PBKDF2-HMAC-SHA256 matches RFC 7914 vector', () {
    final k = vc.pbkdf2('passwd', utf8.encode('salt') as dynamic, 1);
    expect(k.map((b) => b.toRadixString(16).padLeft(2, '0')).join(), '55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc');
  });

  test('AES-GCM wrap: right PIN opens, wrong PIN fails', () {
    final salt = vc.randomBytes(16), dek = vc.randomBytes(32);
    final sealed = vc.seal(vc.pbkdf2('1234', salt, 1000), dek);
    expect(vc.open(vc.pbkdf2('1234', salt, 1000), sealed), dek);
    expect(() => vc.open(vc.pbkdf2('4321', salt, 1000), sealed), throwsA(anything));
  });

  test('vault entry JSON round-trip (encrypted)', () {
    final key = vc.randomBytes(32);
    final e = VaultEntry(id: 'V1', title: 'HMI', user: 'service', pass: 'p@ss', host: '10.0.0.5', assets: {'A1', 'A2'}, fields: [['Port', '8080']]);
    final sealed = vc.seal(key, utf8.encode(jsonEncode([e.toJson()])));
    expect(sealed.contains('p@ss'), isFalse);
    final back = VaultEntry.fromJson((jsonDecode(utf8.decode(vc.open(key, sealed))) as List).first);
    expect([back.title, back.user, back.pass, back.host], ['HMI', 'service', 'p@ss', '10.0.0.5']);
    expect(back.assets, {'A1', 'A2'});
    expect(back.fields.first, ['Port', '8080']);
  });

  test('project CSV escapes and counts', () {
    final p = Project(id: 'P', name: 'Test', items: [ProjItem(id: '1', name: 'Screw, M8 "A2"', qty: 4, status: 'ordered'), ProjItem(id: '2', name: 'Washer', status: 'received')]);
    final csv = projectCsv(p).split('\n');
    expect(csv.first, 'Item,Part no,Qty,Status,Supplier,RS no,Notes');
    expect(csv[1], '"Screw, M8 ""A2""",,4,ordered,,,');
    expect(p.qty, 5);
    expect(p.progress, 0.5);
    expect(Project.fromJson(p.toJson()).items.length, 2);
  });
}
