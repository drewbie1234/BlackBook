// v2.5: every tab bar reads title, +, ⋯, camera, search, Me (far right); no BETA; full title shown.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/docs.dart';
import 'package:fix_it/main.dart';
import 'package:fix_it/projects.dart';
import 'package:fix_it/shift.dart';
import 'package:fix_it/tree.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Future.wait([TreeStore.i.load(), DocStore.i.load(), ProjectStore.i.load(), ShiftStore.i.load()]);
  });
  const titles = ['Black Book', 'Assets', 'Jobs', 'Parts', 'Team', 'Arcade', 'Reference'];
  for (var tab = 0; tab < 7; tab++) {
    testWidgets('tab ${titles[tab]} bar order and title', (t) async {
      await t.binding.setSurfaceSize(const Size(412, 915));
      await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: Shell(initialTab: tab)));
      for (var i = 0; i < 6; i++) { await t.pump(const Duration(milliseconds: 300)); }
      expect(find.text('BETA'), findsNothing);
      Finder h(Finder f) => f.hitTestable();
      double x(Finder f) => t.getCenter(h(f).first).dx;
      final me = x(find.byKey(const Key('me')));
      final search = x(find.byKey(const Key('global_search')));
      final cam = x(find.byKey(const Key('header_camera')));
      final menuF = h(find.byIcon(Icons.more_vert)).evaluate().where((e) => t.getCenter(find.byWidget(e.widget)).dy < 100);
      expect(menuF, isNotEmpty, reason: '⋯ master menu on the bar');
      final menu = t.getCenter(find.byWidget(menuF.first.widget)).dx;
      expect(me > search && search > cam && cam > menu, isTrue, reason: 'Me | search | camera | ⋯ from the right');
      final addE = h(find.byIcon(Icons.add)).evaluate().where((e) => (e.renderObject! as RenderBox).localToGlobal(Offset.zero).dy < 100);
      final mRect = t.getRect(find.byWidget(menuF.first.widget));
      final left = addE.isEmpty ? mRect.left : (addE.first.renderObject! as RenderBox).localToGlobal(Offset.zero).dx;
      if (addE.isNotEmpty) expect((addE.first.renderObject! as RenderBox).localToGlobal(Offset.zero).dx < menu, isTrue, reason: '+ left of ⋯');
      // Full title visible, not under the icons.
      final tt = h(find.text(titles[tab])).evaluate().where((e) => t.getCenter(find.byWidget(e.widget)).dy < 100);
      expect(tt, isNotEmpty, reason: 'title on the bar');
      expect(t.getRect(find.byWidget(tt.first.widget)).right <= left + 1, isTrue, reason: 'title fits');
      await t.pumpWidget(const SizedBox());
    });
  }
}
