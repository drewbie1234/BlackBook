import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/ds.dart';

void main() {
  testWidgets('section heroes are the same height whatever the blurb length', (t) async {
    t.view.physicalSize = const Size(412 * 3, 915 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    Future<double> h(String sub) async {
      await t.pumpWidget(MaterialApp(home: Scaffold(body: ListView(children: [
        HeroHeader(key: const Key('h'), section: true, eyebrow: 'Eyebrow', title: 'Assets', subtitle: sub, icon: Icons.build, color: Colors.teal, stats: const [HeroStat('a', value: 1), HeroStat('b', value: 2)], bottom: const SizedBox(height: 48)),
      ]))));
      await t.pumpAndSettle();
      return t.getSize(find.byKey(const Key('h'))).height;
    }
    final one = await h('Short');
    final two = await h('A much longer blurb that certainly wraps onto a second line at this width of the phone');
    final three = await h('Very long ' * 30);
    expect(two, one);
    expect(three, one);
  });
}
