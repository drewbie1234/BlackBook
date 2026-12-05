// Thread / tap drill / torque quick lookup (split out of screens.dart in v2.9-clean).
import 'package:flutter/material.dart';
import 'main.dart';
import 'data.dart';

Widget formula(String f, List<String> assumptions) => Card(
    margin: const EdgeInsets.only(top: 16),
    child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Formula: $f', style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          const Text('Assumptions:'),
          for (final a in assumptions) Text('• $a'),
        ])));

Widget numField(TextEditingController t, String l, VoidCallback on) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(controller: t, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: l), onChanged: (_) => on()));

String f2(double v) => v.toStringAsFixed(v.abs() >= 100 ? 1 : 3);

// 13c Thread lookup
class ThreadLookupScreen extends StatefulWidget {
  const ThreadLookupScreen({super.key});
  @override
  State<ThreadLookupScreen> createState() => _TLState();
}

class _TLState extends State<ThreadLookupScreen> {
  final q = TextEditingController(text: 'M8');
  String grade = '8.8';
  double mu = 0.14;
  @override
  Widget build(BuildContext c) {
    final proof = {'8.8': 600.0, '10.9': 830.0, '12.9': 970.0}[grade]!; // proof stress MPa (≤M16 nominal)
    final row = threads.where((t) => (t[0] as String).toLowerCase() == q.text.trim().toLowerCase()).toList();
    Widget res;
    if (row.isEmpty) {
      res = const Text('Type a metric coarse size, e.g. M6, M8, M10');
    } else {
      final t = row.first;
      final d = double.parse((t[0] as String).substring(1));
      // ignore: non_constant_identifier_names
      final As = t[3] as double; // tensile stress area, engineering symbol
      final F = 0.75 * proof * As; // N preload
      final K = mu + 0.06; // nut factor approx
      final T = K * F * d / 1000; // Nm
      res = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${t[0]} × ${t[1]} coarse', style: Theme.of(c).textTheme.headlineSmall),
        Text('Tap drill: ${t[2]} mm', key: const Key('tap_out'), style: Theme.of(c).textTheme.titleLarge),
        Text('Stress area: ${t[3]} mm²'),
        Text('Clearance hole (medium): ${(d * 1.1).toStringAsFixed(1)} mm'),
        Text('Preload: ${(F / 1000).toStringAsFixed(1)} kN'),
        Text('Torque ($grade, μ=$mu): ${T.toStringAsFixed(1)} Nm', style: Theme.of(c).textTheme.titleLarge),
        TextButton.icon(onPressed: () => searchRs('${t[0]} cap screw'), icon: const Icon(Icons.shopping_cart), label: Text('Search RS for ${t[0]} cap screw')),
      ]);
    }
    return Scaffold(
        appBar: bar('Thread & torque lookup', actions: [
          ValueListenableBuilder(valueListenable: metric, builder: (_, m, _) => TextButton(onPressed: () => metric.value = !m, child: Text(m ? 'Metric' : 'Imperial'))),
        ]),
        body: ValueListenableBuilder(
            valueListenable: metric,
            builder: (_, m, _) => m
                ? ListView(padding: const EdgeInsets.all(16), children: [
                    TextField(controller: q, decoration: const InputDecoration(labelText: 'Thread size', prefixIcon: Icon(Icons.search)), onChanged: (_) => setState(() {})),
                    const SizedBox(height: 12),
                    SegmentedButton<String>(segments: const [ButtonSegment(value: '8.8', label: Text('8.8')), ButtonSegment(value: '10.9', label: Text('10.9')), ButtonSegment(value: '12.9', label: Text('12.9'))], selected: {grade}, onSelectionChanged: (s) => setState(() => grade = s.first)),
                    const SizedBox(height: 8),
                    SegmentedButton<double>(segments: const [ButtonSegment(value: 0.10, label: Text('Oiled μ0.10')), ButtonSegment(value: 0.14, label: Text('Dry μ0.14'))], selected: {mu}, onSelectionChanged: (s) => setState(() => mu = s.first)),
                    const SizedBox(height: 16),
                    res,
                    formula('F = 0.75 × proof stress × As\nT = K × F × d,  K ≈ μ + 0.06', [
                      'Steel bolt, grade selected, 75 % of proof load',
                      'Friction μ as selected (thread and head), K is an approximation',
                      'Tap drill ≈ d − pitch; values from freely published data',
                      'Indicative only – use the maker\'s or design torque where given',
                    ]),
                  ])
                : ListView(children: [
                    const Padding(padding: EdgeInsets.all(12), child: Text('Imperial (occasional use) – UNC/UNF tap drills')),
                    for (final t in imperial) ListTile(title: Text(t[0] as String), subtitle: Text('${t[1]} TPI · tap drill ${t[2]}')),
                  ])));
  }
}
