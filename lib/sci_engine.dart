// v2.18: scientific calculator engine. A tokeniser and recursive-descent parser; no code is ever evaluated.
import 'dart:math' as m;

enum AngleUnit { deg, rad, gra }

class CalcError implements Exception {
  final String msg;
  const CalcError(this.msg);
  @override
  String toString() => msg;
}

/// Key token ids → what the display shows.
const tokDisp = <String, String>{
  '+': '+', '-': '−', '*': '×', '/': '÷', 'neg': '-', '^(': '^(', 'xrt(': 'ˣ√(', 'sq': '²', 'cube': '³', 'inv': '⁻¹', 'fact': '!', 'pct': '%', 'deg': '°',
  '(': '(', ')': ')', ',': ',', 'E': 'ᴇ', 'frac': '⌟', 'nCr': 'C', 'nPr': 'P', 'pi': 'π', 'e': 'e', 'Ans': 'Ans', 'PreAns': 'PreAns', 'Ran#': 'Ran#',
  'sin(': 'sin(', 'cos(': 'cos(', 'tan(': 'tan(', 'asin(': 'sin⁻¹(', 'acos(': 'cos⁻¹(', 'atan(': 'tan⁻¹(',
  'sinh(': 'sinh(', 'cosh(': 'cosh(', 'tanh(': 'tanh(', 'asinh(': 'sinh⁻¹(', 'acosh(': 'cosh⁻¹(', 'atanh(': 'tanh⁻¹(',
  'log(': 'log(', 'ln(': 'ln(', '10^(': '10^(', 'e^(': 'e^(', 'sqrt(': '√(', 'cbrt(': '∛(', 'logb(': 'logₓ(', 'abs(': 'Abs(',
  'GCD(': 'GCD(', 'LCM(': 'LCM(', 'Ceil(': 'Ceil(', 'Floor(': 'Floor(', 'RanInt(': 'RanInt(', 'mod(': 'mod(',
  'A': 'A', 'B': 'B', 'C': 'C', 'D': 'D', 'E_': 'E', 'F': 'F', 'M': 'M', 'X': 'x', 'Y': 'y',
};
String showTokens(List<String> t) => t.map((x) => tokDisp[x] ?? x).join();

const _funcs = {'sin(', 'cos(', 'tan(', 'asin(', 'acos(', 'atan(', 'sinh(', 'cosh(', 'tanh(', 'asinh(', 'acosh(', 'atanh(', 'log(', 'ln(', '10^(', 'e^(', 'sqrt(', 'cbrt(', 'logb(', 'abs(', 'GCD(', 'LCM(', 'Ceil(', 'Floor(', 'RanInt(', 'mod('};
const _vars = {'A', 'B', 'C', 'D', 'E_', 'F', 'M', 'X', 'Y'};
const _consts = {'pi', 'e', 'Ans', 'PreAns', 'Ran#'};

class SciEngine {
  AngleUnit unit;
  double ans = 0, preAns = 0;
  final vars = <String, double>{for (final v in _vars) v: 0};
  m.Random rnd;
  SciEngine({this.unit = AngleUnit.deg, m.Random? random}) : rnd = random ?? m.Random();

  late List<Object> _t; // lexed: double numbers or String ids
  int _i = 0;

  double eval(List<String> tokens) {
    _t = _lex(tokens);
    _i = 0;
    if (_t.isEmpty) throw const CalcError('Syntax ERROR');
    final v = _expr();
    if (_i < _t.length) throw const CalcError('Syntax ERROR');
    if (v.isNaN || v.isInfinite) throw const CalcError('Math ERROR');
    return _tidy(v);
  }

  /// Evaluate and remember as Ans (PreAns gets the old Ans).
  double run(List<String> tokens) {
    final v = eval(tokens);
    preAns = ans;
    ans = v;
    return v;
  }

  static double _tidy(double v) {
    if (v == 0) return 0;
    if (v.abs() < 1e-13) return 0;
    final p = double.parse(v.toStringAsPrecision(13));
    return p;
  }

  List<Object> _lex(List<String> tk) {
    final out = <Object>[];
    final b = StringBuffer();
    void flush() {
      if (b.isEmpty) return;
      final s = b.toString();
      if (s == '.' || '.'.allMatches(s).length > 1) throw const CalcError('Syntax ERROR');
      out.add(double.parse(s.startsWith('.') ? '0$s' : s));
      b.clear();
    }
    for (final x in tk) {
      if (x.length == 1 && ('0123456789.'.contains(x))) { b.write(x); } else { flush(); out.add(x); }
    }
    flush();
    return out;
  }

  Object? get _p => _i < _t.length ? _t[_i] : null;
  bool _is(String s) => _p == s;
  bool _eat(String s) { if (_is(s)) { _i++; return true; } return false; }
  void _close() { if (_i < _t.length) { if (!_eat(')')) throw const CalcError('Syntax ERROR'); } } // a missing ')' at the end is fine

  bool _startsPrimary(Object? x) => x is double || x == '(' || _consts.contains(x) || _vars.contains(x) || _funcs.contains(x);

  double _expr() {
    var v = _term();
    while (true) {
      if (_eat('+')) { v += _term(); } else if (_eat('-')) { v -= _term(); } else { break; }
    }
    return v;
  }

  double _term() {
    var v = _signed();
    while (true) {
      if (_eat('*')) { v *= _signed(); }
      else if (_eat('/')) { final d = _signed(); if (d == 0) throw const CalcError('Math ERROR'); v /= d; }
      else if (_eat('nCr')) { v = nCr(v, _signed()); }
      else if (_eat('nPr')) { v = nPr(v, _signed()); }
      else if (_startsPrimary(_p)) { v *= _signed(); } // implicit ×: 2π, 3(4), 2sin(30)
      else { break; }
    }
    return v;
  }

  double _signed() {
    if (_eat('neg') || _eat('-')) return -_signed();
    if (_eat('+')) return _signed();
    return _power();
  }

  double _power() {
    var v = _postfix();
    while (true) {
      if (_eat('^(')) { final e = _expr(); _close(); v = _pow(v, e); }
      else if (_eat('xrt(')) { final x = _expr(); _close(); v = _root(x, v); }
      else if (_eat('E')) { final neg = _eat('neg') || _eat('-'); final e = _p is double ? _t[_i++] as double : throw const CalcError('Syntax ERROR'); v = v * m.pow(10, neg ? -e : e); }
      else if (_eat('frac')) { final d = _postfix(); if (d == 0) throw const CalcError('Math ERROR'); v = v / d; }
      else { break; }
    }
    return v;
  }

  double _postfix() {
    final startsNum = _p is double;
    var v = _primary();
    while (true) {
      if (_eat('sq')) { v = v * v; }
      else if (_eat('cube')) { v = v * v * v; }
      else if (_eat('inv')) { if (v == 0) throw const CalcError('Math ERROR'); v = 1 / v; }
      else if (_eat('fact')) { v = fact(v); }
      else if (_eat('pct')) { v = v / 100; }
      else if (_eat('deg')) {
        // degrees ° minutes ° seconds °: 12°30°15° = 12.504166…
        if (startsNum) {
          var div = 60.0;
          while (_p is double && _i + 1 < _t.length && _t[_i + 1] == 'deg' && div <= 3600) { v += (_t[_i] as double) / div; _i += 2; div *= 60; }
        }
        // a value marked ° is in degrees: convert to the current unit for trig
        v = switch (unit) { AngleUnit.deg => v, AngleUnit.rad => v * m.pi / 180, AngleUnit.gra => v * 200 / 180 };
      }
      else { break; }
    }
    return v;
  }

  double _primary() {
    final x = _p;
    if (x == null) throw const CalcError('Syntax ERROR');
    _i++;
    if (x is double) return x;
    if (x == '(') { final v = _expr(); _close(); return v; }
    if (x == 'pi') return m.pi;
    if (x == 'e') return m.e;
    if (x == 'Ans') return ans;
    if (x == 'PreAns') return preAns;
    if (x == 'Ran#') return (rnd.nextInt(1000)) / 1000;
    if (_vars.contains(x)) return vars[x]!;
    if (_funcs.contains(x)) {
      final a = <double>[_expr()];
      while (_eat(',')) { a.add(_expr()); }
      _close();
      return _call(x as String, a);
    }
    throw const CalcError('Syntax ERROR');
  }

  double _toRad(double a) => switch (unit) { AngleUnit.deg => a * m.pi / 180, AngleUnit.rad => a, AngleUnit.gra => a * m.pi / 200 };
  double _fromRad(double r) => switch (unit) { AngleUnit.deg => r * 180 / m.pi, AngleUnit.rad => r, AngleUnit.gra => r * 200 / m.pi };

  double _trig(String f, double a) {
    // exact values at multiples of 90° so sin(180) is 0 and tan(90) is an error
    final q = switch (unit) { AngleUnit.deg => a / 90, AngleUnit.gra => a / 100, AngleUnit.rad => a / (m.pi / 2) };
    final exact = (q - q.roundToDouble()).abs() < 1e-12;
    final k = ((q.round() % 4) + 4) % 4;
    if (exact) {
      switch (f) {
        case 'sin': return const [0.0, 1.0, 0.0, -1.0][k];
        case 'cos': return const [1.0, 0.0, -1.0, 0.0][k];
        case 'tan': if (k.isOdd) throw const CalcError('Math ERROR'); return 0;
      }
    }
    final r = _toRad(a);
    return switch (f) { 'sin' => m.sin(r), 'cos' => m.cos(r), _ => m.tan(r) };
  }

  double _call(String f, List<double> a) {
    double one() { if (a.length != 1) throw const CalcError('Syntax ERROR'); return a[0]; }
    double two(int i) { if (a.length != 2) throw const CalcError('Syntax ERROR'); return a[i]; }
    double dom(bool ok, double v) => ok ? v : throw const CalcError('Math ERROR');
    switch (f) {
      case 'sin(': return _trig('sin', one());
      case 'cos(': return _trig('cos', one());
      case 'tan(': return _trig('tan', one());
      case 'asin(': final x = one(); return dom(x.abs() <= 1, _fromRad(m.asin(x)));
      case 'acos(': final x = one(); return dom(x.abs() <= 1, _fromRad(m.acos(x)));
      case 'atan(': return _fromRad(m.atan(one()));
      case 'sinh(': final x = one(); return (m.exp(x) - m.exp(-x)) / 2;
      case 'cosh(': final x = one(); return (m.exp(x) + m.exp(-x)) / 2;
      case 'tanh(': final x = one(); final e2 = m.exp(2 * x); return (e2 - 1) / (e2 + 1);
      case 'asinh(': final x = one(); return m.log(x + m.sqrt(x * x + 1));
      case 'acosh(': final x = one(); return dom(x >= 1, m.log(x + m.sqrt(x * x - 1)));
      case 'atanh(': final x = one(); return dom(x.abs() < 1, .5 * m.log((1 + x) / (1 - x)));
      case 'log(':
        if (a.length == 2) return _logb(a[0], a[1]);
        final x = one(); return dom(x > 0, m.log(x) / m.ln10);
      case 'logb(': return _logb(two(0), two(1));
      case 'ln(': final x = one(); return dom(x > 0, m.log(x));
      case '10^(': return m.pow(10, one()).toDouble();
      case 'e^(': return m.exp(one());
      case 'sqrt(': final x = one(); return dom(x >= 0, m.sqrt(x));
      case 'cbrt(': final x = one(); return x < 0 ? -m.pow(-x, 1 / 3).toDouble() : m.pow(x, 1 / 3).toDouble();
      case 'abs(': return one().abs();
      case 'GCD(': return _gcd(_int(two(0)), _int(two(1))).toDouble();
      case 'LCM(': final x = _int(two(0)), y = _int(two(1)); return x == 0 || y == 0 ? 0 : (x * y).abs() / _gcd(x, y);
      case 'Ceil(': return one().ceilToDouble();
      case 'Floor(': return one().floorToDouble();
      case 'RanInt(': final lo = _int(two(0)), hi = _int(two(1)); if (hi < lo) throw const CalcError('Math ERROR'); return (lo + rnd.nextInt(hi - lo + 1)).toDouble();
      case 'mod(': final y = two(1); if (y == 0) throw const CalcError('Math ERROR'); final x = two(0); return x - y * (x / y).floorToDouble();
    }
    throw const CalcError('Syntax ERROR');
  }

  double _logb(double b, double x) { if (b <= 0 || b == 1 || x <= 0) throw const CalcError('Math ERROR'); return m.log(x) / m.log(b); }

  static int _int(double v) { if (v != v.roundToDouble() || v.abs() > 1e15) throw const CalcError('Math ERROR'); return v.round(); }
  static int _gcd(int a, int b) { a = a.abs(); b = b.abs(); while (b != 0) { final t = a % b; a = b; b = t; } return a; }

  static double _pow(double b, double e) {
    if (b < 0 && e != e.roundToDouble()) {
      // odd roots of negatives: (−8)^(1/3) = −2
      final f = toFraction(e);
      if (f != null && f.$2.isOdd) { final r = m.pow(-b, e).toDouble(); return f.$1.isOdd ? -r : r; }
      throw const CalcError('Math ERROR');
    }
    if (b == 0 && e < 0) throw const CalcError('Math ERROR');
    return m.pow(b, e).toDouble();
  }

  static double _root(double x, double n) {
    if (n == 0) throw const CalcError('Math ERROR');
    if (x < 0) {
      if (n == n.roundToDouble() && n.round().isOdd) return -m.pow(-x, 1 / n).toDouble();
      throw const CalcError('Math ERROR');
    }
    return m.pow(x, 1 / n).toDouble();
  }

  static double fact(double v) {
    if (v < 0 || v != v.roundToDouble() || v > 170) throw const CalcError('Math ERROR');
    var r = 1.0;
    for (var k = 2; k <= v; k++) { r *= k; }
    return r;
  }

  static double nPr(double n, double r) {
    final a = _int(n), b = _int(r);
    if (a < 0 || b < 0 || b > a) throw const CalcError('Math ERROR');
    var x = 1.0;
    for (var k = a - b + 1; k <= a; k++) { x *= k; }
    return x;
  }

  static double nCr(double n, double r) {
    final a = _int(n), b0 = _int(r);
    if (a < 0 || b0 < 0 || b0 > a) throw const CalcError('Math ERROR');
    final b = m.min(b0, a - b0);
    var x = 1.0;
    for (var k = 1; k <= b; k++) { x = x * (a - b + k) / k; }
    return x.roundToDouble();
  }

  // ───── result formatting ─────
  /// Plain decimal, up to 10 significant digits; scientific (×10ⁿ) outside 1e-9 … 1e10.
  static String fmt(double v) {
    if (v.isNaN || v.isInfinite) return 'Math ERROR';
    if (v == 0) return '0';
    final a = v.abs();
    if (a >= 1e10 || a < 1e-9) {
      final e = (m.log(a) / m.ln10).floor();
      var mant = v / m.pow(10, e);
      var ee = e;
      if (double.parse(mant.abs().toStringAsPrecision(10)) >= 10) { mant /= 10; ee += 1; }
      return '${_trim(mant.toStringAsPrecision(10))}×10^$ee';
    }
    return _trim(v.toStringAsPrecision(10));
  }

  static String _trim(String s) {
    if (s.contains('e')) return s;
    if (!s.contains('.')) return s;
    s = s.replaceFirst(RegExp(r'0+$'), '');
    return s.endsWith('.') ? s.substring(0, s.length - 1) : s;
  }

  /// Engineering notation: exponent a multiple of 3, shifted by [step] groups (ENG / ←ENG).
  static String eng(double v, int step) {
    if (v == 0) return '0';
    var e = ((m.log(v.abs()) / m.ln10).floor() / 3).floor() * 3 + step * 3;
    final mant = v / m.pow(10, e);
    return '${_trim(mant.toStringAsPrecision(10))}×10^$e';
  }

  /// Best fraction n/d with d ≤ 99999, or null if none is within 1e-10.
  static (int, int)? toFraction(double v) {
    if (v.isNaN || v.isInfinite || v.abs() > 1e10) return null;
    final sign = v < 0 ? -1 : 1;
    var x = v.abs();
    var h0 = 0, h1 = 1, k0 = 1, k1 = 0;
    for (var i = 0; i < 40; i++) {
      final a = x.floor();
      final h2 = a * h1 + h0, k2 = a * k1 + k0;
      if (k2 > 99999) break;
      h0 = h1; h1 = h2; k0 = k1; k1 = k2;
      if ((v.abs() - h1 / k1).abs() < 1e-10 * m.max(1, v.abs())) return (sign * h1, k1);
      final f = x - a;
      if (f < 1e-14) break;
      x = 1 / f;
    }
    return null;
  }

  static String fracText(double v) { final f = toFraction(v); if (f == null) return fmt(v); return f.$2 == 1 ? '${f.$1}' : '${f.$1}⌟${f.$2}'; }

  /// Degrees, minutes, seconds: 12°30'15".
  static String dms(double v) {
    final s = v < 0 ? '-' : '';
    var a = v.abs();
    var d = a.floor();
    var mi = ((a - d) * 60).floor();
    var se = ((a - d) * 3600 - mi * 60);
    se = double.parse(se.toStringAsFixed(2));
    if (se >= 60) { se -= 60; mi += 1; }
    if (mi >= 60) { mi -= 60; d += 1; }
    return '$s$d°$mi\'${_trim(se.toStringAsFixed(2))}"';
  }
}
