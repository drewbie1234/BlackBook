import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/docs.dart';
import 'package:fix_it/parts.dart';
import 'package:fix_it/projects.dart';
import 'package:fix_it/reset.dart';
import 'package:fix_it/shift.dart';
import 'package:fix_it/store.dart';
import 'package:fix_it/tree.dart';
import 'package:fix_it/vault.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Reset app clears every store, preferences and the vault', () async {
    SharedPreferences.setMockInitialValues({'fixit_tree_v2': '{}', 'fixit_docs_v1': '[]', 'fixit_projects_v1': '[]', 'fixit_shift_v1': '{}', 'fixit_vault_data': 'x'});
    await Future.wait([TreeStore.i.load(), DocStore.i.load(), ProjectStore.i.load(), ShiftStore.i.load()]);
    final inbox = <Photo>[demo('robot_arm')];
    inboxRef = () => inbox;
    sops['X'] = Sop('X');
    sopLinks['X'] = {'DEMO-A101'};
    hubFor(assets.first.id).notes.add('n');
    TreeStore.i.add('Cell X', null);
    VaultStore.i.entries.add(VaultEntry(id: 'V1', title: 'HMI'));
    expect([jobs, PartsStore.i.parts, assets].every((l) => l.isNotEmpty), isTrue);

    await wipeStorage(startEmpty: true);

    expect(jobs, isEmpty);
    expect(PartsStore.i.parts, isEmpty);
    expect(assets, isEmpty);
    expect(sops, isEmpty);
    expect(sopLinks, isEmpty);
    expect(hubs, isEmpty);
    expect(inbox, isEmpty);
    expect(TreeStore.i.groups, isEmpty);
    expect(TreeStore.i.assetGroup, isEmpty);
    expect(TreeStore.i.userAssets, isEmpty);
    expect(DocStore.i.docs, isEmpty);
    expect(ProjectStore.i.projects, isEmpty);
    expect(VaultStore.i.entries, isEmpty);
    expect(VaultStore.i.links, isEmpty);
    expect(VaultStore.i.isSetUp, isFalse);
    expect(ShiftStore.i.pattern, isNull);
    expect(ShiftStore.i.exc, isEmpty);
    expect(AppDb.i.loaded, isFalse, reason: 'autosave stopped so it cannot rewrite the wiped store');
    final p = await SharedPreferences.getInstance();
    expect(p.getKeys(), {kStartEmpty, kShowFirstRun}, reason: 'only the reset markers remain');

    assets.add(Asset('DEMO-Z', 'Demo', '', '', '', '')); // as if re-created from data.dart on the next launch
    expect(await afterReset(), 'empty');
    expect(TreeStore.i.deleted, contains('DEMO-Z'), reason: 'demo machines stay gone after Start empty');
    expect(p.getKeys().intersection({kStartEmpty, kShowFirstRun}), isEmpty);
    expect(p.getString('fixit_docs_v1'), '[]', reason: 'start empty saves empty stores so the demo is not re-seeded');
    expect(p.getString('fixit_projects_v1'), '[]');
    expect(await afterReset(), isNull, reason: 'welcome shows once');
  });

  test('Load demo data: no start-empty marker', () async {
    SharedPreferences.setMockInitialValues({'a': 1});
    await wipeStorage(startEmpty: false);
    expect((await SharedPreferences.getInstance()).getKeys(), {kShowFirstRun});
  });
}
