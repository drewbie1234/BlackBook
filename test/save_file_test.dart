import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/save_file.dart';

void main() {
  test('export file names are safe and dated', () {
    final n = datedName('J-0142 Electrode guide/wear: holes?', 'fettle');
    expect(n, matches(RegExp(r'^J-0142_Electrode_guidewear_holes-\d{8}-\d{4}\.fettle$')));
    expect(datedName('???', 'csv'), startsWith('blackbook-'));
  });
}
