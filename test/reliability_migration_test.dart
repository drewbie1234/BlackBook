import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/sop_migrate.dart';

void main() {
  test('SOP migration preserves procedures that share an open job title', () {
    assets.clear();
    jobs.clear();
    sops.clear();
    sopLinks.clear();
    hubs.clear();
    deletedSops.clear();
    sopsMigrated = false;
    jobs.add(Job('J-0001', '', 'Bearing change', '', '', [JobStep('Existing repair')], status: 'new'));
    sops['Bearing change'] = Sop('Bearing change', steps: [sopStep('Procedure to preserve')]);

    expect(migrateSopsToJobs(), 1);
    expect(jobs, hasLength(2));
    expect(jobs.map((j) => j.steps.single.text), containsAll(['Existing repair', 'Procedure to preserve']));
    expect(jobs.map((j) => j.id).toSet(), hasLength(2));
    expect(migrateSopsToJobs(), 0);
    expect(jobs, hasLength(2));
    // v2.36.3: the same old SOPs arriving again (backup restored twice) are not converted twice
    sops['Bearing change'] = Sop('Bearing change', steps: [sopStep('Procedure to preserve')]);
    deletedSops.clear();
    expect(migrateSopsToJobs(), 0);
    expect(jobs, hasLength(2));
    expect(jobs.where((j) => j.fromSop == 'Bearing change'), hasLength(1));
  });
}
