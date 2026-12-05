// v2.18: full-screen offline scientific calculator (Casio-style layout, Black Book dark/amber theme).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'ds.dart';
import 'sci_engine.dart';

const _shiftCol = Color(0xFFFFB300), _alphaCol = Color(0xFFB39DDB), _lcd = Color(0xFFD5E0D8), _lcdInk = Color(0xFF1B2420);

class SciCalcScreen extends StatefulWidget {
  /// Screenshot hook: start with a worked example on the display.
  final bool demo;
  const SciCalcScreen({super.key, this.demo = false});
  @override
  State<SciCalcScreen> createState() => SciCalcState();
}

enum SciShow { dec, frac, dms, eng }

class SciCalcState extends State<SciCalcScreen> {
  final e = SciEngine();
  final List<String> tok = [];
  int cur = 0; // cursor position in [tok]
  bool shift = false, alpha = false, hyp = false, done = false;
  String? result, error;
  double? value;
  SciShow show = SciShow.dec;
  int engStep = 0;
  final history = <(List<String>, double)>[];
  int hIndex = -1;

  @override
  void initState() {
    super.initState();
    if (widget.demo) {
      for (final x in ['sin(', '3', '0', ')', '+', '1', '8', '8', '/', '1', '2']) { ins(x); }
      equals();
    }
  }

  // ───── input ─────
  void ins(String t) {
    setState(() {
      if (done) {
        // after =, an operator continues from Ans; anything else starts afresh
        tok.clear();
        if (const {'+', '-', '*', '/', 'sq', 'cube', 'inv', 'fact', 'pct', '^(', 'xrt(', 'nCr', 'nPr', 'frac'}.contains(t)) tok.add('Ans');
        cur = tok.length;
        done = false;
        result = null;
        error = null;
      }
      if (hyp && const {'sin(', 'cos(', 'tan(', 'asin(', 'acos(', 'atan('}.contains(t)) t = t.startsWith('a') ? 'a${t.substring(1, 4)}h(' : '${t.substring(0, 3)}h(';
      tok.insert(cur, t);
      cur++;
      shift = alpha = hyp = false;
    });
  }

  void del() => setState(() { if (done) { done = false; return; } if (cur > 0) { tok.removeAt(cur - 1); cur--; } shift = alpha = false; });
  void ac() => setState(() { tok.clear(); cur = 0; result = error = null; value = null; done = false; shift = alpha = hyp = false; show = SciShow.dec; engStep = 0; });

  void equals() {
    if (tok.isEmpty) return;
    setState(() {
      try {
        final v = e.run(tok);
        value = v;
        error = null;
        show = tok.contains('frac') ? SciShow.frac : tok.contains('deg') ? SciShow.dms : SciShow.dec;
        engStep = 0;
        history.insert(0, (List.of(tok), v));
        if (history.length > 50) history.removeLast();
        HapticFeedback.selectionClick();
      } on CalcError catch (x) {
        error = x.msg;
        value = null;
        HapticFeedback.heavyImpact();
      }
      done = true;
      hIndex = -1;
      shift = alpha = hyp = false;
    });
  }

  String get shown {
    if (error != null) return error!;
    final v = value;
    if (v == null) return '';
    return switch (show) { SciShow.frac => SciEngine.fracText(v), SciShow.dms => SciEngine.dms(v), SciShow.eng => SciEngine.eng(v, engStep), _ => SciEngine.fmt(v) };
  }

  void toggle(SciShow s) => setState(() { if (value == null) return; show = show == s ? SciShow.dec : s; });
  void engKey(int d) => setState(() { if (value == null) return; if (show != SciShow.eng) { show = SciShow.eng; engStep = 0; } else { engStep += d; } shift = false; });

  void move(int d) => setState(() { if (done) { done = false; cur = d < 0 ? tok.length : 0; return; } cur = (cur + d).clamp(0, tok.length); });
  void hist(int d) => setState(() {
        if (history.isEmpty) return;
        hIndex = (hIndex + d).clamp(0, history.length - 1);
        final h = history[hIndex];
        tok..clear()..addAll(h.$1);
        cur = tok.length;
        value = h.$2;
        error = null;
        done = true;
        show = SciShow.dec;
      });

  void memPlus(bool minus) {
    if (!done) equals();
    if (value == null) return;
    setState(() { e.vars['M'] = e.vars['M']! + (minus ? -value! : value!); shift = false; });
  }

  void sto() => showAppSheet(
      context: context,
      title: 'Store Ans in…',
      builder: (x) => _VarPicker(e, (v) { setState(() { e.vars[v] = e.ans; shift = false; }); Navigator.pop(x); }));
  void rcl() => showAppSheet(
      context: context,
      title: 'Recall a variable',
      builder: (x) => _VarPicker(e, (v) { Navigator.pop(x); ins(v); }));

  void soon(String what) { setState(() => shift = alpha = false); snack(context, '$what: coming soon'); }

  void mode() => showAppSheet(
      context: context,
      title: 'Mode & setup',
      builder: (x) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
            const Text('ANGLE UNIT', style: AppText.section),
            const SizedBox(height: Space.xs),
            SegmentedButton<AngleUnit>(
                key: const Key('angle_unit'),
                segments: const [ButtonSegment(value: AngleUnit.deg, label: Text('Degrees')), ButtonSegment(value: AngleUnit.rad, label: Text('Radians')), ButtonSegment(value: AngleUnit.gra, label: Text('Grads'))],
                selected: {e.unit},
                onSelectionChanged: (s) { setState(() => e.unit = s.first); Navigator.pop(x); }),
            const SizedBox(height: Space.m),
            const Text('CALCULATION MODE', style: AppText.section),
            ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.check_circle, color: _shiftCol), title: const Text('Calculate (COMP)'), onTap: () => Navigator.pop(x)),
            for (final s in const ['Statistics', 'Distribution', 'Complex', 'Base-N', 'Matrix', 'Vector', 'Equation / Solve', 'Table', 'Integration & d/dx'])
              ListTile(contentPadding: EdgeInsets.zero, enabled: false, leading: const Icon(Icons.schedule), title: Text(s), trailing: const Text('coming soon')),
          ]));

  void showHistory() => showAppSheet(
      context: context,
      title: 'History',
      builder: (x) => history.isEmpty
          ? const Padding(padding: EdgeInsets.all(Space.l), child: EmptyState('No calculations yet', icon: Icons.history))
          : ListView(key: const Key('sci_history'), shrinkWrap: true, padding: const EdgeInsets.only(bottom: Space.l), children: [
              for (final h in history)
                ListTile(
                    title: Text(showTokens(h.$1)),
                    trailing: Text(SciEngine.fmt(h.$2), style: const TextStyle(fontWeight: FontWeight.w800, fontFeatures: AppText.tabular)),
                    onTap: () { Navigator.pop(x); setState(() { tok..clear()..addAll(h.$1); cur = tok.length; done = false; result = null; }); }),
            ]));

  Future<void> copy() async { setState(() => shift = false); final s = value == null ? showTokens(tok) : SciEngine.fmt(value!); await Clipboard.setData(ClipboardData(text: s)); if (mounted) snack(context, 'Copied $s'); }
  Future<void> paste() async {
    setState(() => alpha = false);
    final d = (await Clipboard.getData('text/plain'))?.text?.trim() ?? '';
    final n = double.tryParse(d.replaceAll(',', '').replaceAll(' ', ''));
    if (n == null) { if (mounted) snack(context, 'Nothing to paste: copy a number first'); return; }
    final s = SciEngine.fmt(n.abs()).replaceAll('×10^', 'E');
    if (n < 0) ins('neg');
    for (final ch in s.split('')) {
      if (ch == 'E') { ins('E'); } else if (ch == '-') { ins('neg'); } else { ins(ch); }
    }
  }

  // ───── layout ─────
  @override
  Widget build(BuildContext c) {
    final unit = switch (e.unit) { AngleUnit.deg => 'DEG', AngleUnit.rad => 'RAD', AngleUnit.gra => 'GRA' };
    return Scaffold(
        backgroundColor: const Color(0xFF111111),
        appBar: AppBar(title: const Text('Scientific calculator'), actions: [
          IconButton(key: const Key('sci_history_btn'), tooltip: 'History', icon: const Icon(Icons.history), onPressed: showHistory),
          IconButton(tooltip: 'Copy result', icon: const Icon(Icons.copy), onPressed: copy),
          IconButton(tooltip: 'Paste number', icon: const Icon(Icons.content_paste), onPressed: paste),
        ]),
        body: SafeArea(
            child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                child: Column(children: [
                  // status line
                  Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                      child: Row(children: [
                        _flag('S', shift, _shiftCol), _flag('A', alpha, _alphaCol), _flag('hyp', hyp, Colors.white), _flag('M', e.vars['M'] != 0, Colors.white),
                        const Spacer(),
                        Text('COMP  $unit  ${show == SciShow.frac ? 'FRAC' : show == SciShow.dms ? 'DMS' : show == SciShow.eng ? 'ENG' : 'NORM'}', key: const Key('sci_status'), style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: .8)),
                      ])),
                  _display(),
                  const SizedBox(height: 8),
                  Expanded(child: _keys()),
                ]))));
  }

  Widget _flag(String t, bool on, Color col) => Padding(padding: const EdgeInsets.only(right: 8), child: Text(t, style: TextStyle(color: on ? col : Colors.white12, fontSize: 11, fontWeight: FontWeight.w900)));

  Widget _display() {
    final before = showTokens(tok.sublist(0, cur)), after = showTokens(tok.sublist(cur));
    return Container(
        key: const Key('sci_lcd'),
        height: 132,
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(color: _lcd, borderRadius: BorderRadius.circular(10), border: Border.all(color: _shiftCol.withValues(alpha: .35), width: 1.5), boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 6, offset: Offset(0, 2))]),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              reverse: true,
              child: Text.rich(
                  key: const Key('sci_expr'),
                  TextSpan(children: [
                    TextSpan(text: before),
                    if (!done) const WidgetSpan(alignment: PlaceholderAlignment.middle, child: _Caret()),
                    TextSpan(text: after),
                  ]),
                  style: const TextStyle(color: _lcdInk, fontSize: 22, fontFamily: 'monospace', fontWeight: FontWeight.w600))),
          const Spacer(),
          Align(
              alignment: Alignment.centerRight,
              child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(done ? shown : '', key: const Key('sci_result'), style: TextStyle(color: error != null ? const Color(0xFF8E1B1B) : _lcdInk, fontSize: 34, fontFamily: 'monospace', fontWeight: FontWeight.w700, fontFeatures: AppText.tabular)))),
        ]));
  }

  Widget _keys() {
    Widget k(String main, VoidCallback onMain, {String? s, VoidCallback? onS, String? a, VoidCallback? onA, int kind = 0, Key? key, double fs = 17}) =>
        _Key(main: main, shiftLabel: s, alphaLabel: a, kind: kind, fs: fs, key: key ?? Key('k_$main'), onTap: () {
          HapticFeedback.selectionClick();
          if (shift && onS != null) { onS(); } else if (alpha && onA != null) { onA(); } else { onMain(); }
        });
    void t(String x) => ins(x);
    Widget row(List<Widget> ks) => Expanded(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final w in ks) Expanded(child: w)]));
    return Column(children: [
      // modifiers + d-pad
      Expanded(
          flex: 2,
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: Column(children: [
              Expanded(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(child: k('SHIFT', () => setState(() { shift = !shift; alpha = false; }), kind: shift ? 5 : 3, fs: 14)),
                Expanded(child: k('ALPHA', () => setState(() { alpha = !alpha; shift = false; }), kind: alpha ? 6 : 4, fs: 14)),
              ])),
              Expanded(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(child: k('CALC', () => soon('CALC'), s: 'SOLVE', onS: () => soon('SOLVE'), fs: 14)),
                Expanded(child: k('∫dx', () => soon('Integration'), s: 'd/dx', onS: () => soon('d/dx'), fs: 15)),
              ])),
            ])),
            Expanded(child: _DPad(onLeft: () => move(-1), onRight: () => move(1), onUp: () => hist(1), onDown: () => hist(-1))),
            Expanded(child: Column(children: [
              Expanded(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(child: k('MODE', mode, fs: 14)),
                Expanded(child: k(switch (e.unit) { AngleUnit.deg => 'DEG', AngleUnit.rad => 'RAD', AngleUnit.gra => 'GRA' }, () => setState(() => e.unit = AngleUnit.values[(e.unit.index + 1) % 3]), key: const Key('k_drg'), fs: 14)),
              ])),
              Expanded(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(child: k('x⁻¹', () => t('inv'), s: 'x!', onS: () => t('fact'))),
                Expanded(child: k('logₓy', () => t('logb('), s: 'Σ', onS: () => soon('Σ sums'), fs: 15)),
              ])),
            ])),
          ])),
      row([
        k('▭⁄▭', () => t('frac'), s: '÷R', onS: () => soon('Division with remainder'), key: const Key('k_frac')),
        k('√x', () => t('sqrt('), s: '∛x', onS: () => t('cbrt('), a: 'mod', onA: () => t('mod(')),
        k('x²', () => t('sq'), s: 'x³', onS: () => t('cube'), a: '|x|', onA: () => t('abs(')),
        k('xʸ', () => t('^('), s: 'ˣ√y', onS: () => t('xrt(')),
        k('log', () => t('log('), s: '10ˣ', onS: () => t('10^(')),
        k('ln', () => t('ln('), s: 'eˣ', onS: () => t('e^(')),
      ]),
      row([
        k('(−)', () => t('neg'), a: 'A', onA: () => t('A'), key: const Key('k_neg')),
        k('°\'"', () { if (done && value != null) { toggle(SciShow.dms); } else { t('deg'); } }, a: 'B', onA: () => t('B'), key: const Key('k_dms')),
        k('hyp', () => setState(() => hyp = !hyp), a: 'C', onA: () => t('C'), kind: hyp ? 7 : 0),
        k('sin', () => t('sin('), s: 'sin⁻¹', onS: () => t('asin('), a: 'D', onA: () => t('D')),
        k('cos', () => t('cos('), s: 'cos⁻¹', onS: () => t('acos('), a: 'E', onA: () => t('E_')),
        k('tan', () => t('tan('), s: 'tan⁻¹', onS: () => t('atan('), a: 'F', onA: () => t('F')),
      ]),
      row([
        k('RCL', rcl, s: 'STO', onS: sto, fs: 15),
        k('ENG', () => engKey(1), s: '←ENG', onS: () => engKey(-1), fs: 15),
        k('(', () => t('('), s: '%', onS: () => t('pct')),
        k(')', () => t(')'), s: ',', onS: () => t(','), a: 'x', onA: () => t('X')),
        k('S⇔D', () => toggle(SciShow.frac), a: 'y', onA: () => t('Y'), fs: 15, key: const Key('k_sd')),
        k('M+', () => memPlus(false), s: 'M−', onS: () => memPlus(true), a: 'M', onA: () => t('M'), fs: 15),
      ]),
      row([
        k('7', () => t('7'), s: 'CONST', onS: () => soon('Constants')),
        k('8', () => t('8'), s: 'CONV', onS: () => soon('Conversions')),
        k('9', () => t('9')),
        k('⌫', del, kind: 2, key: const Key('k_del')),
        k('AC', ac, kind: 2, fs: 18),
      ]),
      row([
        k('4', () => t('4'), s: 'MATRIX', onS: () => soon('Matrix')),
        k('5', () => t('5'), s: 'VECTOR', onS: () => soon('Vector')),
        k('6', () => t('6')),
        k('×', () => t('*'), s: 'nPr', onS: () => t('nPr'), a: 'GCD', onA: () => t('GCD(')),
        k('÷', () => t('/'), s: 'nCr', onS: () => t('nCr'), a: 'LCM', onA: () => t('LCM(')),
      ]),
      row([
        k('1', () => t('1'), s: 'STAT', onS: () => soon('Statistics')),
        k('2', () => t('2'), s: 'CMPLX', onS: () => soon('Complex numbers')),
        k('3', () => t('3'), s: 'DISTR', onS: () => soon('Distributions')),
        k('+', () => t('+'), s: 'Pol', onS: () => soon('Pol'), a: 'Ceil', onA: () => t('Ceil(')),
        k('−', () => t('-'), s: 'Rec', onS: () => soon('Rec'), a: 'Floor', onA: () => t('Floor(')),
      ]),
      row([
        k('0', () => t('0'), s: 'COPY', onS: copy, a: 'PASTE', onA: paste),
        k('.', () => t('.'), s: 'Ran#', onS: () => t('Ran#'), a: 'RanInt', onA: () => t('RanInt(')),
        k('Exp', () => t('E'), s: 'π', onS: () => t('pi'), a: 'e', onA: () => t('e'), fs: 18),
        k('Ans', () => t('Ans'), s: 'PreAns', onS: () => t('PreAns'), fs: 18),
        k('=', equals, s: 'History', onS: () { setState(() => shift = false); showHistory(); }, kind: 1, fs: 22, key: const Key('k_eq')),
      ]),
    ]);
  }
}

class _Caret extends StatefulWidget {
  const _Caret();
  @override
  State<_Caret> createState() => _CaretState();
}

class _CaretState extends State<_Caret> with SingleTickerProviderStateMixin {
  late final a = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000))..repeat();
  @override
  void dispose() { a.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext c) => AnimatedBuilder(animation: a, builder: (_, _) => Opacity(opacity: a.value < .55 ? 1 : 0, child: Container(width: 2, height: 24, color: _lcdInk)));
}

/// One key: secondary labels (SHIFT amber, ALPHA purple) above a rounded key face.
class _Key extends StatelessWidget {
  final String main;
  final String? shiftLabel, alphaLabel;
  final int kind; // 0 normal, 1 equals, 2 delete/AC, 3 shift, 4 alpha, 5 shift on, 6 alpha on, 7 toggle on
  final double fs;
  final VoidCallback onTap;
  const _Key({super.key, required this.main, this.shiftLabel, this.alphaLabel, this.kind = 0, this.fs = 17, required this.onTap});
  @override
  Widget build(BuildContext c) {
    final (bg, fg) = switch (kind) {
      1 => (const Color(0xFFFFB300), Colors.black),
      2 => (const Color(0xFFE07B39), Colors.black),
      3 => (const Color(0xFF3A2F12), _shiftCol),
      4 => (const Color(0xFF2E2840), _alphaCol),
      5 => (_shiftCol, Colors.black),
      6 => (_alphaCol, Colors.black),
      7 => (const Color(0xFF555555), Colors.white),
      _ => (const Color(0xFF3B3B3B), Colors.white),
    };
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2.5, vertical: 1.5),
        child: Column(children: [
          SizedBox(
              height: 14,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                if (shiftLabel != null) Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(shiftLabel!, style: const TextStyle(color: _shiftCol, fontSize: 10.5, fontWeight: FontWeight.w800)))),
                if (shiftLabel != null && alphaLabel != null) const SizedBox(width: 4),
                if (alphaLabel != null) Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(alphaLabel!, style: const TextStyle(color: _alphaCol, fontSize: 10.5, fontWeight: FontWeight.w800)))),
              ])),
          Expanded(
              child: Material(
                  color: bg,
                  elevation: 2,
                  shadowColor: Colors.black,
                  borderRadius: BorderRadius.circular(9),
                  child: InkWell(
                      borderRadius: BorderRadius.circular(9),
                      onTap: onTap,
                      child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: Text(main, style: TextStyle(color: fg, fontSize: fs, fontWeight: FontWeight.w600)))))))),
        ]));
  }
}

class _DPad extends StatelessWidget {
  final VoidCallback onLeft, onRight, onUp, onDown;
  const _DPad({required this.onLeft, required this.onRight, required this.onUp, required this.onDown});
  @override
  Widget build(BuildContext c) {
    Widget b(IconData i, VoidCallback f, Alignment al, String k) => Align(alignment: al, child: IconButton(key: Key(k), visualDensity: VisualDensity.compact, icon: Icon(i, color: Colors.white70), onPressed: () { HapticFeedback.selectionClick(); f(); }));
    return Padding(
        padding: const EdgeInsets.fromLTRB(4, 14, 4, 2),
        child: Container(
            decoration: BoxDecoration(color: const Color(0xFF4A4A4A), borderRadius: BorderRadius.circular(28), border: Border.all(color: Colors.white10)),
            child: Stack(children: [
              Center(child: Container(width: 22, height: 22, decoration: const BoxDecoration(color: Color(0xFF1E1E1E), shape: BoxShape.circle))),
              b(Icons.arrow_left, onLeft, Alignment.centerLeft, 'dpad_left'),
              b(Icons.arrow_right, onRight, Alignment.centerRight, 'dpad_right'),
              b(Icons.arrow_drop_up, onUp, Alignment.topCenter, 'dpad_up'),
              b(Icons.arrow_drop_down, onDown, Alignment.bottomCenter, 'dpad_down'),
            ])));
  }
}

class _VarPicker extends StatelessWidget {
  final SciEngine e;
  final void Function(String) pick;
  const _VarPicker(this.e, this.pick);
  @override
  Widget build(BuildContext c) => Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l),
      child: Wrap(spacing: 8, runSpacing: 8, children: [
        for (final v in const ['A', 'B', 'C', 'D', 'E_', 'F', 'X', 'Y', 'M'])
          ActionChip(key: Key('var_$v'), label: Text('${tokDisp[v]} = ${SciEngine.fmt(e.vars[v]!)}'), onPressed: () => pick(v)),
      ]));
}
