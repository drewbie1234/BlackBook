import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/sci_calc.dart';

void main() {
  Future<void> open(WidgetTester t) async {
    await t.binding.setSurfaceSize(const Size(412, 915));
    await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: const SciCalcScreen()));
    await t.pump();
  }
  Future<void> press(WidgetTester t, List<String> keys) async { for (final k in keys) { await t.tap(find.byKey(Key(k))); await t.pump(); } }
  String result(WidgetTester t) => (t.widget<Text>(find.byKey(const Key('sci_result')))).data!;

  testWidgets('188 ÷ 12 = 15.66666667, S⇔D shows 47⌟3', (t) async {
    await open(t);
    await press(t, ['k_1', 'k_8', 'k_8', 'k_÷', 'k_1', 'k_2', 'k_eq']);
    expect(result(t), '15.66666667');
    await press(t, ['k_sd']);
    expect(result(t), '47⌟3');
    expect(t.takeException(), isNull);
  });

  testWidgets('SHIFT sin = sin⁻¹; hyp; Ans continues; DEL and AC', (t) async {
    await open(t);
    await press(t, ['k_SHIFT', 'k_sin', 'k_0', 'k_.', 'k_5', 'k_eq']);
    expect(result(t), '30');
    await press(t, ['k_+', 'k_1', 'k_eq']);
    expect(result(t), '31');
    await press(t, ['k_AC', 'k_2', 'k_x²', 'k_9', 'k_del', 'k_eq']);
    expect(result(t), '4');
    await press(t, ['k_hyp', 'k_cos', 'k_0', 'k_eq']);
    expect(result(t), '1');
  });

  testWidgets('M+ memory, ALPHA M recall; errors show Math ERROR', (t) async {
    await open(t);
    await press(t, ['k_5', 'k_M+', 'k_AC', 'k_ALPHA', 'k_M+', 'k_×', 'k_2', 'k_eq']);
    expect(result(t), '10');
    await press(t, ['k_1', 'k_÷', 'k_0', 'k_eq']);
    expect(result(t), 'Math ERROR');
  });
}
