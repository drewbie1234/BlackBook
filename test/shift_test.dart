import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/shift.dart';

void main() {
  test('user 28-day example 3+3+3+2+3+3+3+8', () {
    final p = fromPreset(presets.first, anchor: DateTime.utc(2026, 10, 12));
    expect(p.total, 28);
    expect(p.length, 28);
    expect(p.on(DateTime.utc(2026, 10, 12)).name, 'Days');
    expect(p.on(DateTime.utc(2026, 10, 18)).name, 'Nights');
    expect(p.on(DateTime.utc(2026, 11, 8)).off, true);
    expect(p.on(DateTime.utc(2026, 11, 9)).name, 'Days'); // cycle repeats after 28 days
    expect(p.on(DateTime.utc(2026, 9, 14)).name, 'Days'); // and backwards
  });
  test('night shift across UK clock changes', () {
    final n = defaultTypes()[1];
    expect(n.crosses, true);
    final autumn = n.span(DateTime(2026, 10, 24))!;
    expect(autumn.$2.difference(autumn.$1).inHours, 13);
    final spring = n.span(DateTime(2027, 3, 27))!;
    expect(spring.$2.difference(spring.$1).inHours, 11);
    final normal = n.span(DateTime(2026, 10, 18))!;
    expect(normal.$2.difference(normal.$1).inHours, 12);
  });
  test('all presets add up', () {
    for (final p in presets) {
      expect(fromPreset(p).total, p.length, reason: p.name);
    }
  });
}
