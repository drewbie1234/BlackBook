// v2.39: multi-select on every main list: enter / exit, select all, bulk delete + Undo, layout at the Fold sizes.
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/docs.dart';
import 'package:fix_it/jobs.dart';
import 'package:fix_it/parts.dart';
import 'package:fix_it/projects.dart';
import 'package:fix_it/selection.dart';
import 'package:fix_it/tree.dart';
import 'package:fix_it/vault.dart';

const sizes = [Size(360, 800), Size(412, 874), Size(690, 840), Size(800, 960)];

class ListCase {
  final String name, prefix;
  final Widget Function() screen;
  final List<String> Function() ids;
  final String Function() count; // text expected after Select all
  final String noun;
  final bool undoReplaces;
  ListCase(this.name, this.prefix, this.screen, this.ids, this.count, this.noun, {this.undoReplaces = false});
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) { await t.pump(const Duration(milliseconds: 150)); }
}

final _vert = find.byWidgetPredicate((w) => w is Scrollable && w.axis == Axis.vertical);
Future<void> reach(WidgetTester t, Finder f) async {
  for (var i = 0; i < 30 && f.evaluate().isEmpty; i++) { await t.drag(_vert.first, const Offset(0, 300)); await t.pump(); }
  await t.ensureVisible(f);
}

Future<void> press(WidgetTester t, Finder f) async { await reach(t, f); await t.pump(); await t.longPress(f); }
Future<void> tapIt(WidgetTester t, Finder f) async { await reach(t, f); await t.pump(); await t.tap(f); }

List<Finder> visible(WidgetTester t, ListCase c) => [
      for (final id in c.ids()) if (find.byKey(Key('${c.prefix}$id')).evaluate().isNotEmpty) find.byKey(Key('${c.prefix}$id'))
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Group g;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    g = TreeStore.i.add('Test cell', null);
    for (final a in assets.take(4)) { TreeStore.i.putAsset(a.id, g.id); }
    DocStore.i.loaded = true;
    DocStore.i.docs..clear()..addAll([for (var i = 1; i <= 4; i++) DocRec(id: 'D$i', title: 'Manual $i', type: 'pdf', size: 1000, date: DateTime(2026, 1, i), path: 'web:none$i')]);
    ProjectStore.i.projects.clear();
    for (var i = 1; i <= 4; i++) { ProjectStore.i.projects.add(Project(id: 'PT$i', name: 'Project $i')); }
  });

  final cases = <ListCase>[
    ListCase('Jobs', 'job_row_', () => const JobsScreen(), () => [for (final j in jobs) j.id], () => '${jobs.length} selected', 'job'),
    ListCase('Parts', 'part_', () => const Scaffold(body: PartsTab()), () => [for (final p in PartsStore.i.parts) p.id], () => '${PartsStore.i.parts.length} selected', 'part'),
    ListCase('Machines', 'asset_', () => LevelScreen(groupId: g.id), () => [for (final a in TreeStore.i.assetsIn(g.id)) a.id], () => '${TreeStore.i.assetsIn(g.id).length} selected', 'machine', undoReplaces: true),
    ListCase('Projects', 'proj_', () => const ProjectsScreen(), () => [for (final p in ProjectStore.i.projects) p.id], () => '${ProjectStore.i.projects.length} selected', 'project'),
    ListCase('Documents', 'doc_', () => const DocsTab(), () => [for (final d in DocStore.i.docs) d.id], () => '${DocStore.i.docs.length} selected', 'document'),
  ];

  int total(ListCase c) => c.ids().length;

  for (final c in cases) {
    for (final size in sizes) {
      testWidgets('${c.name}: select, select all, exit, Back, delete + Undo at ${size.width.toInt()}x${size.height.toInt()}', (t) async {
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(MaterialApp(home: c.screen()));
        await settle(t);
        final before = c.ids();
        final vis = visible(t, c);
        expect(vis.length, greaterThanOrEqualTo(2), reason: '${c.name} needs two visible items');
        final a = vis[0], b = vis[1];
        expect(find.byKey(const Key('selection_bar')), findsNothing);

        // enter with a long-press: the pressed item is selected, ticks appear, tapping toggles
        await press(t, a);
        await settle(t);
        expect(find.byKey(const Key('selection_bar')), findsOneWidget);
        expect(find.text('1 selected'), findsOneWidget);
        expect(find.byKey(const Key('tick_on')), findsOneWidget);
        expect(find.byKey(const Key('selection_actions')), findsOneWidget);
        expect(find.byKey(const Key('sel_act_delete')), findsOneWidget);
        await tapIt(t, b);
        await settle(t);
        expect(find.text('2 selected'), findsOneWidget);
        await tapIt(t, b);
        await settle(t);
        expect(find.text('1 selected'), findsOneWidget);

        // select all, then the X leaves
        await t.tap(find.byKey(const Key('sel_all')));
        await settle(t);
        expect(find.text(c.count()), findsOneWidget);
        await t.tap(find.byKey(const Key('sel_exit')));
        await settle(t);
        expect(find.byKey(const Key('selection_bar')), findsNothing);
        expect(find.byKey(const Key('tick_on')), findsNothing);

        // Back leaves selection before leaving the screen
        await press(t, a);
        await settle(t);
        expect(find.byKey(const Key('selection_bar')), findsOneWidget);
        await t.binding.handlePopRoute();
        await settle(t);
        expect(find.byKey(const Key('selection_bar')), findsNothing);
        expect(find.byKey(const Key('tick_on')), findsNothing);

        // the ⋯ panel offers Select all / Invert / Clear
        await press(t, a);
        await settle(t);
        await t.tap(find.byKey(const Key('sel_more')));
        await settle(t);
        expect(find.byKey(const Key('sel_opt_all')), findsOneWidget);
        expect(find.byKey(const Key('sel_opt_invert')), findsOneWidget);
        await t.tap(find.byKey(const Key('sel_opt_none')));
        await settle(t);
        expect(find.byKey(const Key('selection_bar')), findsNothing);

        // bulk delete: slide-up confirm, Cancel keeps everything, OK deletes with an Undo bar
        await press(t, a);
        await settle(t);
        await tapIt(t, b);
        await settle(t);
        await t.tap(find.byKey(const Key('sel_act_delete')));
        await settle(t);
        expect(find.byKey(const Key('bulk_delete_title')), findsOneWidget);
        expect(find.text('Delete 2 ${c.noun}${c.noun == 'machine' || c.noun == 'job' || c.noun == 'part' || c.noun == 'project' || c.noun == 'document' ? 's' : ''}?'), findsOneWidget);
        await t.tap(find.byKey(const Key('bulk_delete_cancel')));
        await settle(t);
        expect(total(c), before.length);
        expect(find.text('2 selected'), findsOneWidget);
        await t.tap(find.byKey(const Key('sel_act_delete')));
        await settle(t);
        await t.tap(find.byKey(const Key('bulk_delete_ok')));
        await settle(t);
        expect(total(c), before.length - 2);
        expect(find.byKey(const Key('selection_bar')), findsNothing);
        expect(find.byKey(const Key('bulk_undo_bar')), findsOneWidget);
        await t.tap(find.text('Undo'));
        await settle(t);
        expect(total(c), before.length);
        if (c.undoReplaces) { expect(c.ids().toSet(), before.toSet(), reason: 'Undo brings every one back (a restored machine goes to the end, as with a single undo)'); } else { expect(c.ids(), before, reason: 'Undo puts them back in the same places'); }

        await t.pump(const Duration(seconds: 9));
        await t.pumpWidget(const SizedBox.shrink());
      });
    }
  }

  testWidgets('Vault: logins can be selected and deleted (unlocked), Undo restores them', (t) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      await VaultStore.i.load();
      await VaultStore.i.create('2468');
      for (var i = 1; i <= 3; i++) { await VaultStore.i.save(VaultEntry(id: 'V$i', title: 'Login $i')); }
    });
    await t.pumpWidget(const MaterialApp(home: VaultScreen()));
    await settle(t);
    await t.longPress(find.byKey(const Key('vault_V1')));
    await settle(t);
    await t.tap(find.byKey(const Key('vault_V2')));
    await settle(t);
    expect(find.text('2 selected'), findsOneWidget);
    await t.tap(find.byKey(const Key('sel_act_delete')));
    await settle(t);
    expect(find.text('Delete 2 logins?'), findsOneWidget);
    await t.tap(find.byKey(const Key('bulk_delete_ok')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await settle(t);
    expect(VaultStore.i.entries.map((e) => e.id), ['V3']);
    await t.tap(find.text('Undo'));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await settle(t);
    expect(VaultStore.i.entries.map((e) => e.id), ['V3', 'V2', 'V1']);
    await t.pump(const Duration(seconds: 9));
    VaultStore.i.lock();
    await t.pumpWidget(const SizedBox.shrink());
  });

  test('SelectionController: toggle to empty exits, prune drops vanished ids, exitTop/exitAll', () {
    final a = SelectionController<String>(), b = SelectionController<String>();
    a.enter('x');
    expect(a.active, isTrue);
    a.toggle('y');
    expect(a.count, 2);
    a.prune(['x']);
    expect(a.items, {'x'});
    a.toggle('x');
    expect(a.active, isFalse);
    a.enter('1');
    b.enter('2');
    expect(SelectionController.exitTop(), isTrue);
    expect(b.active, isFalse);
    expect(a.active, isTrue);
    SelectionController.exitAll();
    expect(a.active, isFalse);
    expect(SelectionController.exitTop(), isFalse);
    a.dispose();
    b.dispose();
  });
}
