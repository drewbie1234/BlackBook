import 'dart:math' as m;
import 'package:flutter/material.dart';
import 'main.dart';
import 'ds.dart';
import 'screens.dart' show ThreadLookupScreen;
import 'sci_calc.dart';

class In {
  final String label;
  final double def;
  const In(this.label, this.def);
}

class Calc {
  final String group, name, formula;
  final List<In> inputs;
  final List<String> assumptions;
  final List<String> Function(List<double> v) run;
  const Calc(this.group, this.name, this.inputs, this.run, this.formula, this.assumptions);
}

String n(double v, [int dp = 3]) {
  if (v.isNaN || v.isInfinite) return '–';
  final a = v.abs();
  if (a >= 1000) return v.toStringAsFixed(0);
  if (a >= 100) return v.toStringAsFixed(1);
  if (a >= 1) return v.toStringAsFixed(2);
  return v.toStringAsPrecision(dp);
}

const _r3 = 1.7320508;
const _cable = [[1.0, 15.0], [1.5, 19.5], [2.5, 27.0], [4.0, 36.0], [6.0, 46.0], [10.0, 63.0], [16.0, 85.0], [25.0, 112.0], [35.0, 138.0]];

final calcs = <Calc>[
  // ---------- Electrical ----------
  Calc('Electrical', "Ohm's law", const [In('Voltage V', 24), In('Resistance Ω', 120)], (v) => ['Current: ${n(v[0] / v[1])} A', 'Power: ${n(v[0] * v[0] / v[1])} W'],
      'I = V / R,  P = V² / R', ['DC or resistive AC', 'Ideal conductors']),
  Calc('Electrical', 'Power (single-phase / DC)', const [In('Voltage V', 230), In('Current A', 10), In('Power factor', 1)], (v) => ['Real power: ${n(v[0] * v[1] * v[2])} W', 'Apparent: ${n(v[0] * v[1])} VA'],
      'P = V × I × cos φ', ['pf = 1 for DC or resistive loads']),
  Calc('Electrical', '3-phase power', const [In('Line voltage V', 400), In('Line current A', 15.5), In('Power factor', 0.85)], (v) {
    final s = _r3 * v[0] * v[1];
    return ['Real power: ${n(s * v[2] / 1000)} kW', 'Apparent: ${n(s / 1000)} kVA', 'Reactive: ${n(s * m.sqrt(1 - v[2] * v[2]) / 1000)} kVAr'];
  }, 'P = √3 × V_L × I_L × cos φ', ['Balanced load', 'Sinusoidal supply']),
  Calc('Electrical', '3-phase motor current', const [In('Output kW', 7.5), In('Line voltage V', 400), In('Power factor', 0.85), In('Efficiency 0–1', 0.89)],
      (v) => ['Full-load current: ${n(v[0] * 1000 / (_r3 * v[1] * v[2] * v[3]))} A'], 'I = P / (√3 × V × cos φ × η)', ['Rated load', 'Use rating-plate pf and η', 'Indicative']),
  Calc('Electrical', 'Star/delta currents', const [In('Output kW', 7.5), In('Line voltage V', 400), In('Power factor', 0.85), In('Efficiency 0–1', 0.89)], (v) {
    final fl = v[0] * 1000 / (_r3 * v[1] * v[2] * v[3]);
    return ['Line FLC: ${n(fl)} A', 'Delta winding current: ${n(fl / _r3)} A', 'Overload set (in delta leg): ${n(fl * 0.58)} A', 'Star start current ≈ ⅓ of DOL'];
  }, 'I_ph(Δ) = I_FL / √3;  I_start(Y) ≈ I_DOL / 3', ['Overload relay fitted in the delta legs', 'Balanced 3-phase supply', 'Indicative']),
  Calc('Electrical', 'Voltage drop', const [In('mV/A/m (from cable table)', 18), In('Current A', 16), In('Length m', 25), In('Supply V', 230)], (v) {
    final d = v[0] * v[1] * v[2] / 1000;
    return ['Drop: ${n(d)} V', '${n(d / v[3] * 100)} % of supply', d / v[3] * 100 > 5 ? 'Over 5 % – check BS 7671 limits' : 'Within 5 % (typical power limit)'];
  }, 'Vd = (mV/A/m × I × L) / 1000', ['mV/A/m from the BS 7671 table for your cable and method', 'Indicative']),
  Calc('Electrical', 'Cable size (indicative)', const [In('Design current A', 20), In('Combined derating factor', 1.0)], (v) {
    final need = v[0] / v[1];
    final c = _cable.firstWhere((e) => e[1] >= need, orElse: () => [0, 0]);
    return ['Required tabulated rating: ${n(need)} A', c[0] == 0 ? 'Larger than 35 mm² – consult tables' : 'Smallest size: ${c[0]} mm² (${c[1]} A)'];
  }, 'It ≥ Ib / (Ca × Cg × Ci)', ['2-core PVC 70 °C, clipped direct (method C), 30 °C', 'Voltage drop and fault protection NOT checked', 'INDICATIVE ONLY – check BS 7671']),
  Calc('Electrical', 'Resistors in series', const [In('R1 Ω', 100), In('R2 Ω', 220), In('R3 Ω (0 = none)', 0)], (v) => ['Total: ${n(v[0] + v[1] + v[2])} Ω'], 'R = R1 + R2 + R3', ['Ideal resistors']),
  Calc('Electrical', 'Resistors in parallel', const [In('R1 Ω', 100), In('R2 Ω', 220), In('R3 Ω (0 = none)', 0)], (v) {
    final s = v.where((x) => x > 0).fold<double>(0, (a, b) => a + 1 / b);
    return ['Total: ${n(1 / s)} Ω'];
  }, '1/R = 1/R1 + 1/R2 + 1/R3', ['Zero entries ignored']),
  Calc('Electrical', 'Capacitor: reactance and RC', const [In('Capacitance µF', 10), In('Frequency Hz', 50), In('Series R Ω', 1000)], (v) {
    final c = v[0] * 1e-6;
    return ['Reactance Xc: ${n(1 / (2 * m.pi * v[1] * c))} Ω', 'Time constant τ: ${n(v[2] * c * 1000)} ms', '≈ fully charged after 5τ: ${n(5 * v[2] * c * 1000)} ms'];
  }, 'Xc = 1 / (2π f C),  τ = R × C', ['Ideal capacitor']),
  Calc('Electrical', 'LED series resistor', const [In('Supply V', 24), In('LED forward V', 2.0), In('LED current mA', 10)], (v) {
    final r = (v[0] - v[1]) / (v[2] / 1000);
    return ['Resistor: ${n(r)} Ω (pick next E12 up)', 'Resistor power: ${n((v[0] - v[1]) * v[2] / 1000)} W (use ×2 rating)'];
  }, 'R = (Vs − Vf) / I', ['Single LED', 'Forward voltage from the datasheet']),
  Calc('Electrical', '4–20 mA to value', const [In('Signal mA', 12), In('Range min', 0), In('Range max', 10)], (v) => [
        'Value: ${n(v[1] + (v[0] - 4) / 16 * (v[2] - v[1]))}', '${n((v[0] - 4) / 16 * 100)} % of span', if (v[0] < 3.6 || v[0] > 21) 'Fault level (NAMUR NE 43)'
      ], 'Value = min + (mA − 4) / 16 × (max − min)', ['Linear transmitter']),
  Calc('Electrical', 'Value to 4–20 mA', const [In('Value', 5), In('Range min', 0), In('Range max', 10)], (v) => ['Signal: ${n(4 + (v[0] - v[1]) / (v[2] - v[1]) * 16)} mA', 'Across 250 Ω: ${n((4 + (v[0] - v[1]) / (v[2] - v[1]) * 16) * 0.25)} V'],
      'mA = 4 + 16 × (value − min) / (max − min)', ['Linear transmitter']),
  Calc('Electrical', 'Transformer', const [In('Primary V', 400), In('Secondary V', 24), In('Rating VA', 250)], (v) => ['Turns ratio: ${n(v[0] / v[1])} : 1', 'Primary current: ${n(v[2] / v[0])} A', 'Secondary current: ${n(v[2] / v[1])} A'],
      'Vp/Vs = Np/Ns,  I = VA / V', ['Ideal single-phase transformer, no losses']),
  Calc('Electrical', 'Single-phase motor current', const [In('Output kW', 0.75), In('Voltage V', 230), In('Power factor', 0.8), In('Efficiency 0–1', 0.75)],
      (v) => ['Full-load current: ${n(v[0] * 1000 / (v[1] * v[2] * v[3]))} A'], 'I = P / (V × cos φ × η)', ['Rated load', 'Indicative']),
  Calc('Electrical', 'kVA / kW / power factor', const [In('Real power kW', 30), In('Apparent power kVA', 36)], (v) => ['Power factor: ${n(v[0] / v[1])}', 'Reactive: ${n(m.sqrt(v[1] * v[1] - v[0] * v[0]))} kVAr', 'Angle φ: ${n(m.acos(v[0] / v[1]) * 180 / m.pi)}°'],
      'pf = kW / kVA,  kVAr = √(kVA² − kW²)', ['Sinusoidal, no harmonics']),
  // ---------- Mechanical ----------
  Calc('Mechanical', 'Bolt preload from torque', const [In('Torque Nm', 25), In('Nominal dia mm', 8), In('Nut factor K', 0.2)], (v) => ['Preload: ${n(v[0] / (v[2] * v[1] / 1000) / 1000)} kN'],
      'F = T / (K × d)', ['K ≈ 0.2 dry steel, ≈ 0.15 oiled', 'Large scatter (±25 %) – indicative']),
  Calc('Mechanical', 'Gear ratio', const [In('Driver teeth', 20), In('Driven teeth', 60), In('Input rpm', 1450), In('Input torque Nm', 10)], (v) => ['Ratio: ${n(v[1] / v[0])} : 1', 'Output rpm: ${n(v[2] * v[0] / v[1])}', 'Output torque: ${n(v[3] * v[1] / v[0])} Nm (no losses)'],
      'i = z2 / z1,  n2 = n1 / i,  T2 = T1 × i', ['No friction losses']),
  Calc('Mechanical', 'Belt length (open drive)', const [In('Large pulley dia mm', 200), In('Small pulley dia mm', 100), In('Centre distance mm', 400)], (v) {
    final l = 2 * v[2] + m.pi / 2 * (v[0] + v[1]) + m.pow(v[0] - v[1], 2) / (4 * v[2]);
    return ['Belt pitch length: ${n(l)} mm', 'Wrap on small pulley: ${n(180 - 2 * m.asin((v[0] - v[1]) / (2 * v[2])) * 180 / m.pi)}°'];
  }, 'L = 2C + π(D + d)/2 + (D − d)² / 4C', ['Pitch diameters', 'Open belt']),
  Calc('Mechanical', 'Pulley speed ratio', const [In('Driver dia mm', 100), In('Driven dia mm', 250), In('Driver rpm', 1450)], (v) => ['Driven rpm: ${n(v[2] * v[0] / v[1])}', 'Ratio: ${n(v[1] / v[0])} : 1', 'Belt speed: ${n(m.pi * v[0] / 1000 * v[2] / 60)} m/s'],
      'n2 = n1 × D1 / D2', ['No belt slip']),
  Calc('Mechanical', 'Bearing life L10', const [In('Dynamic rating C kN', 14), In('Equivalent load P kN', 2), In('Speed rpm', 1450), In('Exponent (3 ball, 3.33 roller)', 3)], (v) {
    final l = m.pow(v[0] / v[1], v[3]).toDouble();
    return ['L10: ${n(l)} million revs', 'L10h: ${n(l * 1e6 / (60 * v[2]))} hours'];
  }, 'L10 = (C/P)^p,  L10h = L10 × 10⁶ / (60 n)', ['90 % reliability', 'Normal lubrication, no contamination factor']),
  Calc('Mechanical', 'Spring rate (coil)', const [In('Wire dia mm', 2), In('Mean coil dia mm', 16), In('Active coils', 8), In('Shear modulus G MPa', 79300)], (v) {
    final k = v[3] * m.pow(v[0], 4) / (8 * m.pow(v[1], 3) * v[2]);
    return ['Rate: ${n(k)} N/mm', 'Force at 10 mm: ${n(k * 10)} N'];
  }, 'k = G d⁴ / (8 D³ n)', ['Helical compression spring', 'G = 79 300 MPa for spring steel']),
  Calc('Mechanical', 'Spring force (Hooke)', const [In('Rate N/mm', 5), In('Deflection mm', 12)], (v) => ['Force: ${n(v[0] * v[1])} N'], 'F = k × x', ['Linear region only']),
  Calc('Mechanical', 'Lever', const [In('Effort N', 100), In('Effort arm mm', 500), In('Load arm mm', 100)], (v) => ['Load force: ${n(v[0] * v[1] / v[2])} N', 'Mechanical advantage: ${n(v[1] / v[2])}'],
      'F1 × L1 = F2 × L2', ['Rigid lever, no friction']),
  Calc('Mechanical', 'Shaft power / torque / rpm', const [In('Power kW', 7.5), In('Speed rpm', 1450)], (v) => ['Torque: ${n(9550 * v[0] / v[1])} Nm'], 'T = 9550 × P / n', ['P in kW, n in rpm']),
  Calc('Mechanical', 'Power from torque', const [In('Torque Nm', 50), In('Speed rpm', 1450)], (v) => ['Power: ${n(v[0] * v[1] / 9550)} kW', '${n(v[0] * v[1] / 9550 * 1.341)} hp'], 'P = T × n / 9550', ['Steady state']),
  // ---------- Machining ----------
  Calc('Machining', 'Spindle speed from Vc', const [In('Cutting speed m/min', 150), In('Tool/work dia mm', 20)], (v) => ['Speed: ${n(v[0] * 1000 / (m.pi * v[1]))} rpm'], 'n = Vc × 1000 / (π D)', ['Vc from tool maker data']),
  Calc('Machining', 'Cutting speed from rpm', const [In('Speed rpm', 2000), In('Dia mm', 20)], (v) => ['Vc: ${n(m.pi * v[1] * v[0] / 1000)} m/min'], 'Vc = π D n / 1000', ['']),
  Calc('Machining', 'Milling feed rate', const [In('Speed rpm', 2400), In('Teeth', 4), In('Feed per tooth mm', 0.05)], (v) => ['Table feed: ${n(v[0] * v[1] * v[2])} mm/min'], 'vf = n × z × fz', ['']),
  Calc('Machining', 'Metal removal rate', const [In('Depth of cut ap mm', 2), In('Width of cut ae mm', 10), In('Feed mm/min', 480)], (v) => ['MRR: ${n(v[0] * v[1] * v[2] / 1000)} cm³/min'], 'Q = ap × ae × vf / 1000', ['Milling']),
  Calc('Machining', 'Turned surface finish', const [In('Feed mm/rev', 0.15), In('Nose radius mm', 0.8)], (v) => ['Ra ≈ ${n(v[0] * v[0] / (32 * v[1]) * 1000)} µm', 'Rz (peak) ≈ ${n(v[0] * v[0] / (8 * v[1]) * 1000)} µm'],
      'Ra ≈ f² / (32 r),  Rmax ≈ f² / (8 r)', ['Theoretical – real finish is worse with wear, vibration, BUE']),
  Calc('Machining', 'Taper', const [In('Large dia mm', 30), In('Small dia mm', 20), In('Length mm', 50)], (v) {
    final h = m.atan((v[0] - v[1]) / (2 * v[2])) * 180 / m.pi;
    return ['Half angle (set compound): ${n(h)}°', 'Included angle: ${n(2 * h)}°', 'Taper per mm on dia: ${n((v[0] - v[1]) / v[2])}'];
  }, 'tan(α/2) = (D − d) / (2L)', ['']),
  Calc('Machining', 'Sine bar slip gauges', const [In('Sine bar length mm', 100), In('Angle °', 15)], (v) => ['Gauge stack: ${n(v[0] * m.sin(v[1] * m.pi / 180), 5)} mm'], 'h = L × sin θ', ['Bar length between roller centres']),
  Calc('Machining', 'Grinding wheel speed', const [In('Wheel dia mm', 300), In('Spindle rpm', 2200), In('Max marked speed m/s', 35)], (v) {
    final s = m.pi * v[0] / 1000 * v[1] / 60;
    return ['Peripheral speed: ${n(s)} m/s', s > v[2] ? 'OVER marked maximum – do not run' : 'Within marked speed', 'Max rpm for this wheel: ${n(v[2] * 60 / (m.pi * v[0] / 1000))}'];
  }, 'v = π D n / 60 000', ['Never exceed the speed marked on the wheel']),
  Calc('Machining', 'Bolt circle (PCD) holes', const [In('PCD mm', 100), In('Number of holes', 6), In('Start angle °', 0)], (v) {
    final r = v[0] / 2, k = v[1].round().clamp(1, 24);
    return [
      'Chord between holes: ${n(2 * r * m.sin(m.pi / k))} mm',
      for (var i = 0; i < k; i++) 'Hole ${i + 1}: X ${n(r * m.cos((v[2] + i * 360 / k) * m.pi / 180))}, Y ${n(r * m.sin((v[2] + i * 360 / k) * m.pi / 180))}'
    ];
  }, 'x = r cos θ,  y = r sin θ,  chord = 2r sin(180°/n)', ['Origin at PCD centre', 'Angles anticlockwise from +X']),
  Calc('Machining', 'Chord length / arc', const [In('Radius mm', 50), In('Angle °', 60)], (v) => ['Chord: ${n(2 * v[0] * m.sin(v[1] * m.pi / 360))} mm', 'Arc length: ${n(v[0] * v[1] * m.pi / 180)} mm', 'Sagitta: ${n(v[0] * (1 - m.cos(v[1] * m.pi / 360)))} mm'],
      'c = 2r sin(θ/2),  s = r θ,  h = r(1 − cos θ/2)', ['']),
  Calc('Machining', 'Drill time', const [In('Depth mm', 30), In('rpm', 1200), In('Feed mm/rev', 0.15)], (v) => ['Time: ${n(v[0] / (v[1] * v[2]) * 60)} s'], 't = L / (n × f)', ['Excludes approach and point length']),
  // ---------- Fluid power ----------
  Calc('Fluid power', 'Cylinder force', const [In('Bore mm', 50), In('Rod mm', 20), In('Pressure bar', 6)], (v) => [
        'Extend: ${n(m.pi / 4 * v[0] * v[0] * v[2] / 10)} N', 'Retract: ${n(m.pi / 4 * (v[0] * v[0] - v[1] * v[1]) * v[2] / 10)} N', '(${n(m.pi / 4 * v[0] * v[0] * v[2] / 10 / 9.81)} kgf extend)'
      ], 'F = p × A,  A = π d² / 4', ['Theoretical – allow 10–20 % friction']),
  Calc('Fluid power', 'Cylinder speed', const [In('Flow l/min', 20), In('Bore mm', 63), In('Rod mm', 36)], (v) {
    final a = m.pi / 4 * v[1] * v[1], ar = m.pi / 4 * (v[1] * v[1] - v[2] * v[2]);
    return ['Extend: ${n(v[0] * 1e6 / 60 / a)} mm/s', 'Retract: ${n(v[0] * 1e6 / 60 / ar)} mm/s'];
  }, 'v = Q / A', ['Hydraulic, no leakage']),
  Calc('Fluid power', 'Flow for cylinder speed', const [In('Bore mm', 63), In('Speed mm/s', 100)], (v) => ['Flow: ${n(m.pi / 4 * v[0] * v[0] * v[1] * 60 / 1e6)} l/min'], 'Q = A × v', ['Extend stroke']),
  Calc('Fluid power', 'Pipe velocity', const [In('Flow l/min', 40), In('Pipe ID mm', 12)], (v) {
    final s = v[0] / 60000 / (m.pi / 4 * m.pow(v[1] / 1000, 2));
    return ['Velocity: ${n(s)} m/s', 'Typical limits: suction 0.6–1.2, return 2–4, pressure 3–6 m/s'];
  }, 'v = Q / A', ['Hydraulic oil guidance, indicative']),
  Calc('Fluid power', 'Hydraulic power', const [In('Flow l/min', 40), In('Pressure bar', 160), In('Overall efficiency 0–1', 0.85)], (v) => ['Hydraulic power: ${n(v[0] * v[1] / 600)} kW', 'Motor input needed: ${n(v[0] * v[1] / 600 / v[2])} kW'],
      'P (kW) = Q (l/min) × p (bar) / 600', ['Pump and motor efficiency combined']),
  Calc('Fluid power', 'Pump flow', const [In('Displacement cc/rev', 16), In('Speed rpm', 1450), In('Volumetric eff. 0–1', 0.95)], (v) => ['Flow: ${n(v[0] * v[1] * v[2] / 1000)} l/min'], 'Q = Vg × n × ηv / 1000', ['']),
  Calc('Fluid power', 'Pressure conversion', const [In('Pressure bar', 6)], (v) => ['${n(v[0] * 14.5038)} psi', '${n(v[0] * 100)} kPa', '${n(v[0] / 10)} MPa', '${n(v[0] * 1.01972)} kgf/cm²', '${n(v[0] * 0.986923)} atm'],
      '1 bar = 100 kPa = 14.5038 psi', ['Gauge or absolute as entered']),
  Calc('Fluid power', 'Air consumption (cylinder)', const [In('Bore mm', 50), In('Rod mm', 20), In('Stroke mm', 200), In('Pressure bar g', 6), In('Cycles per min', 10)], (v) {
    final vol = (m.pi / 4 * (2 * v[0] * v[0] - v[1] * v[1]) * v[2]) / 1e6; // litres per double stroke
    return ['Free air per cycle: ${n(vol * (v[3] + 1.013) / 1.013)} l', 'Free air: ${n(vol * (v[3] + 1.013) / 1.013 * v[4])} l/min'];
  }, 'Q = A_total × stroke × (p + 1.013)/1.013 × cycles', ['Double acting, excludes tubing dead volume']),
  // ---------- General ----------
  Calc('General', 'Unit converter', const [In('Value', 1)], (v) => [
        '${n(v[0])} in = ${n(v[0] * 25.4)} mm', '${n(v[0])} mm = ${n(v[0] / 25.4, 4)} in', '${n(v[0])} Nm = ${n(v[0] * 0.73756)} lbf·ft', '${n(v[0])} kg = ${n(v[0] * 2.20462)} lb',
        '${n(v[0])} kW = ${n(v[0] * 1.34102)} hp', '${n(v[0])} l/min = ${n(v[0] * 0.26417)} US gpm', '${n(v[0])} N = ${n(v[0] / 9.80665)} kgf'
      ], 'Standard SI factors', ['NIST SP 811 factors']),
  Calc('General', 'Temperature', const [In('°C', 20)], (v) => ['${n(v[0] * 9 / 5 + 32)} °F', '${n(v[0] + 273.15)} K'], '°F = °C × 9/5 + 32', ['']),
  Calc('General', 'Right-angled triangle', const [In('Opposite', 3), In('Adjacent', 4)], (v) => ['Hypotenuse: ${n(m.sqrt(v[0] * v[0] + v[1] * v[1]))}', 'Angle at adjacent: ${n(m.atan(v[0] / v[1]) * 180 / m.pi)}°', 'Other angle: ${n(90 - m.atan(v[0] / v[1]) * 180 / m.pi)}°'],
      'c = √(a² + b²),  θ = atan(opp/adj)', ['90° triangle']),
  Calc('General', 'Circle and cylinder', const [In('Diameter mm', 50), In('Height/length mm', 100)], (v) => [
        'Circle area: ${n(m.pi / 4 * v[0] * v[0])} mm²', 'Circumference: ${n(m.pi * v[0])} mm', 'Cylinder volume: ${n(m.pi / 4 * v[0] * v[0] * v[1] / 1000)} cm³ (${n(m.pi / 4 * v[0] * v[0] * v[1] / 1e6)} l)'
      ], 'A = πd²/4,  V = A × h', ['']),
  Calc('General', 'Weight: plate / block', const [In('Length mm', 500), In('Width mm', 200), In('Thickness mm', 20), In('Density g/cm³ (steel 7.85)', 7.85)], (v) => ['Weight: ${n(v[0] * v[1] * v[2] / 1000 * v[3] / 1000)} kg'],
      'm = L × W × T × ρ', ['See Reference › Materials for densities']),
  Calc('General', 'Weight: round bar / tube', const [In('OD mm', 50), In('ID mm (0 = solid)', 0), In('Length mm', 1000), In('Density g/cm³', 7.85)],
      (v) => ['Weight: ${n(m.pi / 4 * (v[0] * v[0] - v[1] * v[1]) * v[2] / 1000 * v[3] / 1000)} kg'], 'm = π/4 (D² − d²) × L × ρ', ['']),
  Calc('General', 'Percentage', const [In('Value', 45), In('Of total', 60), In('New value (for change)', 50)], (v) => ['${n(v[0] / v[1] * 100)} % of total', 'Change ${n(v[0])} → ${n(v[2])}: ${n((v[2] - v[0]) / v[0] * 100)} %'],
      '% = value / total × 100', ['']),
];

const calcGroups = ['Electrical', 'Mechanical', 'Machining', 'Fluid power', 'General'];
const calcColours = <String, Color>{'Electrical': Color(0xFFFFD54F), 'Mechanical': Color(0xFF4DB6AC), 'Machining': Color(0xFFFF8A65), 'Fluid power': Color(0xFF4FC3F7), 'General': Color(0xFFBA68C8)};
const groupIcons = {'Electrical': Icons.bolt, 'Mechanical': Icons.settings, 'Machining': Icons.precision_manufacturing, 'Fluid power': Icons.water_drop, 'General': Icons.functions};

class CalculatorsTab extends StatefulWidget {
  const CalculatorsTab({super.key, this.embedded = false});
  final bool embedded;
  @override
  State<CalculatorsTab> createState() => _CalcsTabState();
}

class _CalcsTabState extends State<CalculatorsTab> {
  String q = '';
  bool _hit(Calc k) => q.isEmpty || '${k.name} ${k.formula} ${k.group}'.toLowerCase().contains(q);
  @override
  Widget build(BuildContext c) => Scaffold(
      appBar: widget.embedded ? null : topBar(c, 'Calculators'),
      body: ListView(children: [
        HeroHeader(section: true, eyebrow: 'Working calculators', title: 'Calculators', subtitle: 'Every one shows its formula and assumptions', icon: Icons.calculate, color: AppColors.calcs, stats: [HeroStat('calcs', value: calcs.length + 1), HeroStat('groups', value: calcGroups.length)],
            quick: [
              HeroQuick('Scientific calculator', Icons.functions, () => go(c, const SciCalcScreen()), key: const Key('hq_sci')),
              HeroQuick('Tables', Icons.menu_book, () => refSub.value = 0, key: const Key('hq_tables')),
              HeroQuick('Docs', Icons.folder, () => refSub.value = 2),
              HeroQuick('Thread lookup', Icons.hardware, () => go(c, const ThreadLookupScreen())),
            ],
            bottom: AppSearchField(key: const Key('calc_search'), hint: 'Search calculators: ohm, torque, speed', onChanged: (v) => setState(() => q = v.trim().toLowerCase()))),
        if (widget.embedded) const RefSubBar(),
        // v2.18: the big one: a full scientific calculator
        Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.xs),
            child: Material(
                key: const Key('sci_card'),
                color: Color.lerp(Theme.of(c).colorScheme.surfaceContainerHigh, AppColors.calcs, .12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.l), side: BorderSide(color: AppColors.calcs.withValues(alpha: .5))),
                child: InkWell(
                    borderRadius: BorderRadius.circular(Radii.l),
                    onTap: () => go(c, const SciCalcScreen()),
                    child: Padding(
                        padding: const EdgeInsets.all(Space.m),
                        child: Row(children: [
                          Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: AppColors.calcs.withValues(alpha: .18), shape: BoxShape.circle), child: const Icon(Icons.functions, color: AppColors.calcs, size: 28)),
                          const SizedBox(width: Space.m),
                          const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('Scientific calculator', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                            Text('Trig, logs, powers, fractions, DMS, memory and history. Works offline', style: TextStyle(fontSize: 12)),
                          ])),
                          const Icon(Icons.chevron_right, color: AppColors.calcs),
                        ]))))),
        if (q.isNotEmpty && !calcs.any(_hit) && !'thread tap drill torque lookup'.contains(q)) const EmptyState('No calculators match', icon: Icons.search_off),
        for (final g in calcGroups)
          if (calcs.any((k) => k.group == g && _hit(k)) || (g == 'Mechanical' && (q.isEmpty || 'thread tap drill torque lookup'.contains(q)))) ...[
          SectionLabel(g, icon: groupIcons[g], color: calcColours[g]!),
          if (g == 'Mechanical' && (q.isEmpty || 'thread tap drill torque lookup'.contains(q))) AppTile(icon: Icons.hardware, color: calcColours[g], title: 'Thread, tap drill and torque lookup', subtitle: 'Type M8 – tap drill, clearance, torque', onTap: () => go(c, const ThreadLookupScreen())),
          for (final k in calcs.where((x) => x.group == g && _hit(x))) AppTile(icon: groupIcons[g], color: calcColours[g], title: k.name, subtitle: k.formula, onTap: () => go(c, CalcScreen(calc: k))),
        ],
      ]));
}

class CalcScreen extends StatefulWidget {
  final Calc calc;
  const CalcScreen({super.key, required this.calc});
  @override
  State<CalcScreen> createState() => _CalcState();
}

class _CalcState extends State<CalcScreen> {
  late final ctl = [for (final i in widget.calc.inputs) TextEditingController(text: _fmt(i.def))];
  static String _fmt(double d) => d == d.roundToDouble() ? d.toStringAsFixed(0) : '$d';
  @override
  Widget build(BuildContext c) {
    final k = widget.calc;
    final vals = ctl.map((t) => double.tryParse(t.text.trim())).toList();
    List<String> out;
    if (vals.any((x) => x == null)) {
      out = ['Enter all values'];
    } else {
      try {
        out = k.run(vals.cast<double>());
      } catch (_) {
        out = ['Check inputs'];
      }
    }
    return Scaffold(
        appBar: bar(k.name),
        body: ListView(padding: const EdgeInsets.symmetric(vertical: Space.s), children: [
          Padding(padding: const EdgeInsets.symmetric(horizontal: Space.m), child: Align(alignment: Alignment.centerLeft, child: AppChip('Calculators › ${k.group}', icon: groupIcons[k.group], color: AppColors.accent))),
          SectionCard(icon: Icons.input, title: 'Inputs', children: [
            Padding(
                padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, 0),
                child: Column(children: [for (var i = 0; i < k.inputs.length; i++) AppField(controller: ctl[i], label: k.inputs[i].label, numeric: true, onChanged: (_) => setState(() {}))])),
          ]),
          SectionCard(icon: Icons.check_circle, title: 'Result', accent: Colors.lightGreenAccent, children: [
            Padding(
                padding: const EdgeInsets.fromLTRB(Space.l, Space.xs, Space.l, Space.s),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final o in out) Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text(o, style: Theme.of(c).textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w700, fontFeatures: AppText.tabular))),
                ])),
          ]),
          SectionCard(icon: Icons.functions, title: 'Formula and assumptions', children: [
            Padding(
                padding: const EdgeInsets.fromLTRB(Space.l, Space.xs, Space.l, Space.s),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(k.formula, style: AppText.mono),
                  const SizedBox(height: Space.s),
                  for (final a in k.assumptions.where((a) => a.isNotEmpty)) Text('• $a'),
                  if (k.assumptions.every((a) => a.isEmpty)) const Text('• Exact geometric/arithmetic relationship'),
                ])),
          ]),
        ]));
  }
}
