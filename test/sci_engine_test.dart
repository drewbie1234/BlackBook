import 'dart:math' as m;
import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/sci_engine.dart';

List<String> t(String s) {
  // test helper: split a compact spec like "2 + 3 * 4" (space separated ids; numbers split into digits)
  final out = <String>[];
  for (final p in s.split(' ').where((x) => x.isNotEmpty)) {
    if (RegExp(r'^[0-9.]+$').hasMatch(p)) { out.addAll(p.split('')); } else { out.add(p); }
  }
  return out;
}

void main() {
  final e = SciEngine(random: m.Random(1));
  double v(String s) => e.eval(t(s));
  test('precedence, brackets, implicit ×, unary minus', () {
    expect(v('2 + 3 * 4'), 14);
    expect(v('( 2 + 3 ) * 4'), 20);
    expect(v('2 ( 3 + 4'), 14); // closing bracket optional at the end
    expect(v('neg 2 sq'), -4);
    expect(v('2 ^( 3 ) ^( 2 )'), 64); // left to right like the keys
    expect(v('188 / 12'), closeTo(15.6666666667, 1e-9));
    expect(v('2 pi'), closeTo(2 * m.pi, 1e-12));
    expect(v('1.5 E 3'), 1500);
    expect(v('1 E neg 3'), .001);
    expect(v('50 pct * 80'), 40);
  });
  test('trig in degrees and radians, inverses, hyperbolic', () {
    e.unit = AngleUnit.deg;
    expect(v('sin( 30'), closeTo(.5, 1e-12));
    expect(v('sin( 180'), 0);
    expect(v('cos( 90'), 0);
    expect(() => v('tan( 90'), throwsA(isA<CalcError>()));
    expect(v('asin( 0.5'), closeTo(30, 1e-9));
    expect(v('sinh( 0'), 0);
    expect(v('acosh( 1'), 0);
    e.unit = AngleUnit.rad;
    expect(v('sin( pi / 2'), 1);
    expect(v('sin( 90 deg'), 1); // ° marks degrees whatever the mode
    e.unit = AngleUnit.deg;
  });
  test('logs, powers, roots', () {
    expect(v('log( 1000'), closeTo(3, 1e-12));
    expect(v('ln( e'), 1);
    expect(v('logb( 2 , 8'), closeTo(3, 1e-12));
    expect(v('10^( 2'), 100);
    expect(v('sqrt( 16'), 4);
    expect(v('cbrt( neg 27'), closeTo(-3, 1e-12));
    expect(v('3 xrt( 8'), closeTo(2, 1e-12));
    expect(v('4 inv'), .25);
    expect(v('3 cube'), 27);
    expect(() => v('sqrt( neg 1'), throwsA(isA<CalcError>()));
    expect(() => v('1 / 0'), throwsA(isA<CalcError>()));
  });
  test('factorial, nCr, nPr, GCD, LCM, mod, fractions', () {
    expect(v('5 fact'), 120);
    expect(v('5 nCr 2'), 10);
    expect(v('5 nPr 2'), 20);
    expect(v('GCD( 12 , 18'), 6);
    expect(v('LCM( 4 , 6'), 12);
    expect(v('mod( 17 , 5'), 2);
    expect(v('1 frac 2 + 1 frac 3'), closeTo(5 / 6, 1e-12));
    expect(SciEngine.fracText(5 / 6), '5⌟6');
    expect(SciEngine.fracText(188 / 12), '47⌟3');
  });
  test('DMS, ENG, formatting, Ans and memory', () {
    expect(v('12 deg 30 deg'), closeTo(12.5, 1e-12));
    expect(SciEngine.dms(12.5), '12°30\'0"');
    expect(SciEngine.fmt(15.666666666666666), '15.66666667');
    expect(SciEngine.fmt(1e12), '1×10^12');
    expect(SciEngine.eng(12345, 0), '12.345×10^3');
    e.run(t('6 * 7'));
    expect(v('Ans + 1'), 43);
    e.run(t('1'));
    expect(v('PreAns'), 42);
    e.vars['A'] = 5;
    expect(v('2 A'), 10);
    expect(() => v('2 +'), throwsA(isA<CalcError>()));
  });
}
