import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/docs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('page refs', () {
    expect(docBase('FANUC alarm list (DEMO) p.12'), 'FANUC alarm list (DEMO)');
    expect(docPage('FANUC alarm list (DEMO) p.12'), 12);
    expect(docPage('FANUC alarm list (DEMO)'), 1);
  });

  test('seed, rename and delete keep links consistent and persist', () async {
    await DocStore.i.load();
    final d = DocStore.i.byRef('EDM operator guide (DEMO) p.1')!;
    expect(d.assets, contains('DEMO-A002'));
    DocStore.i.rename(d, 'EDM guide v2');
    final step = jobs.expand((j) => j.steps).firstWhere((s) => s.docs.any((r) => r.startsWith('EDM guide v2')));
    expect(step.docs, contains('EDM guide v2 p.1'));
    await DocStore.i.delete(d);
    expect(step.docs.any((r) => r.contains('EDM guide v2')), isFalse);
    expect(DocStore.i.forAsset('DEMO-A002'), isEmpty);
    await DocStore.i.load(); // reload from JSON
    expect(DocStore.i.byRef('EDM guide v2'), isNull);
    expect(DocStore.i.docs.length, 9);
  });
}
