import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/projects.dart';

void main() {
  late Project p;
  late Job j;
  setUp(() {
    p = Project(id: 'PT', name: 'Alloc test', items: [ProjItem(id: 'a', name: 'Screw', qty: 5), ProjItem(id: 'b', name: 'Washer', qty: 2), ProjItem(id: 'c', name: 'Elbow', qty: 1)]);
    ProjectStore.i.projects..removeWhere((x) => x.id == 'PT')..add(p);
    j = Job('JT', '', 'Alloc test', '—', '', [JobStep('one'), JobStep('two')], projectId: 'PT');
  });

  test('allocating to steps decrements remaining; removing returns it', () {
    final k = projKey('PT', 'a');
    j.steps[0].parts[k] = 3;
    j.steps[1].parts[k] = 1;
    expect(allocated(j, p.items[0]), 4);
    expect(remaining(j, p.items[0]), 1);
    j.steps[0].parts.remove(k);
    expect(remaining(j, p.items[0]), 4);
  });

  test('usage counts items and pcs, never over the list quantity', () {
    j.steps[0].parts[projKey('PT', 'a')] = 9; // over-allocated
    j.steps[1].parts[projKey('PT', 'b')] = 1;
    final u = usage(j, p);
    expect(u.itemsUsed, 2);
    expect(u.items, 3);
    expect(u.qtyUsed, 5 + 1);
    expect(u.qty, 8);
    expect(remaining(j, p.items[0]), 0);
  });

  test('step cap = what is free plus what the step already holds', () {
    final k = projKey('PT', 'a');
    j.steps[0].parts[k] = 2;
    j.steps[1].parts[k] = 1;
    expect(capFor(j, j.steps[0], k), 4); // 2 free + 2 held
    expect(capFor(j, j.steps[1], k), 3);
    expect(capFor(j, j.steps[0], 'P001'), isNull); // normal part: no cap
  });

  test('project item key resolves and survives JSON with job links', () {
    p.jobIds.add('JT');
    final back = Project.fromJson(p.toJson());
    expect(back.jobIds, ['JT']);
    expect(projItemFor(projKey('PT', 'b'))?.name, 'Washer');
    expect(isProjKey('P001'), isFalse);
  });
}
