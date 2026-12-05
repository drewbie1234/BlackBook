// v2.36.2: Home hub has Team, not Backups.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/main.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('Home hub: Team tile opens Team tab; no Backups tile', (t) async {
    await t.binding.setSurfaceSize(const Size(384, 832));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: const Shell()));
    for (var i = 0; i < 6; i++) { await t.pump(const Duration(milliseconds: 300)); }
    expect(find.byKey(const Key('hub_backups')), findsNothing);
    expect(find.byKey(const Key('hub_team')), findsOneWidget);
    await t.ensureVisible(find.byKey(const Key('hub_team')));
    await t.tap(find.byKey(const Key('hub_team')));
    for (var i = 0; i < 4; i++) { await t.pump(const Duration(milliseconds: 300)); }
    expect(tabIndex.value, kTabTeam);
  });
}
