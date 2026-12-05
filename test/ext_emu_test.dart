import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/ext_emu.dart';
import 'package:fix_it/team.dart';

void main() {
  test('apps, file types and test messages', () {
    expect(extApp('dolphin').pkgs.first, 'org.dolphinemu.dolphinemu');
    expect(extApp('nethersx2').mode, 'aether');
    expect(extApp('dolphin').exts, contains('rvz'));
    final a = extApp('dolphin');
    expect(testMessage(a, {'installed': false}), contains('isn\'t installed'));
    expect(testMessage(a, {'installed': true, 'readable': false}), contains('moved'));
    expect(testMessage(a, {'installed': true, 'readable': true, 'size': 100 << 20}), contains('100 MB'));
  });

  test('saved game round-trips and holds only a link', () {
    final g = ExtGame(id: 'a', app: 'dolphin', name: 'x.iso', uri: 'content://x', size: 5, plays: 2, played: DateTime(2026, 10, 1));
    final j = ExtGame.fromJson(jsonDecode(jsonEncode(g.toJson())));
    expect([j.name, j.uri, j.plays, j.played], ['x.iso', 'content://x', 2, DateTime(2026, 10, 1)]);
    expect(g.toJson().keys.toSet(), {'id', 'app', 'name', 'uri', 'size', 'plays', 'played'});
  });

  test('log result credits a head-to-head win', () {
    final s = TeamStore()..persist = false;
    s.fromJson({'self': 'MA', 'team': 'T1', 'name': 'Team', 'key': base64.encode(Uint8List(32)), 'members': [Member(id: 'MA', name: 'A', updated: 1).toJson(), Member(id: 'MB', name: 'Bo', updated: 1).toJson()]}, restore: true);
    expect(logExtResult(s, winner: 'MB', game: 'Wii: Party'), contains('Bo'));
    expect(logExtResult(s, winner: 'MA', game: 'Wii: Party'), 'Win logged for you');
    expect(s.scores.values.where((e) => e.kind == 'duel').length, 2);
  });

}
