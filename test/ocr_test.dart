import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/ocr.dart';

void main() {
  const lines = ['DEMO BEARINGS LTD', 'Deep groove ball bearing', 'Part No: 6204-2RS', 'RS 123-4567 Qty 1', 'Loc: Stores A1-03'];
  test('part number ranks the labelled code first', () => expect(candidates(lines, 'partNo').first, '6204-2RS'));
  test('location strips the label', () => expect(candidates(lines, 'location').first, 'Stores A1-03'));
  test('description prefers long wordy lines', () => expect(candidates(lines, 'description').first, 'Deep groove ball bearing'));
}
