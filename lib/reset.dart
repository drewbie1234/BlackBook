// v2.0.2 – Reset app: wipe every store, media folder, shared_preferences, secure storage and cache,
// then cold-restart to the first-run state (empty, or with the demo data re-seeded).
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'add_content.dart' show quickGroups;
import 'data.dart';
import 'docs.dart';
import 'parts.dart';
import 'projects.dart';
import 'shift.dart';
import 'store.dart';
import 'tree.dart';
import 'vault.dart';
import 'reset_io.dart' if (dart.library.js_interop) 'reset_io_web.dart' as io;

const kStartEmpty = 'fixit_reset_start_empty';
const kShowFirstRun = 'fixit_reset_first_run';

/// Clears every in-memory store (used by the reset and by "Start empty" after the restart).
void wipeMemory() {
  jobs.clear();
  PartsStore.i.parts.clear();
  assets.clear();
  sops.clear();
  sopLinks.clear();
  hubs.clear();
  inboxRef().clear();
  quickGroups.clear();
  final t = TreeStore.i;
  t.groups.clear();
  t.assetGroup.clear();
  t.userAssets.clear();
  t.edits.clear();
  t.deleted.clear();
  DocStore.i.docs.clear();
  ProjectStore.i.projects.clear();
  VaultStore.i.wipeMemory();
  final s = ShiftStore.i;
  s.pattern = null;
  s.exc.clear();
  s.adj.clear();
  s.teams.clear();
}

/// Wipes everything on disk. [startEmpty] = don't re-seed the demo data on the next launch.
Future<void> wipeStorage({required bool startEmpty}) async {
  AppDb.i.halt();
  wipeMemory();
  try { await const FlutterSecureStorage().deleteAll(); } catch (_) {}
  final p = await SharedPreferences.getInstance();
  await p.clear();
  await io.wipeAppFiles();
  if (startEmpty) await p.setBool(kStartEmpty, true);
  await p.setBool(kShowFirstRun, true);
}

Future<void> resetApp({required bool startEmpty}) async {
  await wipeStorage(startEmpty: startEmpty);
  await io.restartApp();
}

/// Drops the demo data in place (the welcome's 'Start empty', and Reset app › Start empty on the next launch).
Future<void> startEmptyNow() async {
  final demoIds = assets.map((a) => a.id).toList(); // built-in demo machines: remember them as deleted
  wipeMemory();
  TreeStore.i.deleted.addAll(demoIds);
  await AppDb.i.save();
  await TreeStore.i.save();
  await DocStore.i.save();
  await ProjectStore.i.save();
  await ShiftStore.i.save();
}

/// Called at launch after the stores load. Returns 'empty' or 'demo' if a welcome should show once, else null.
Future<String?> afterReset() async {
  final p = await SharedPreferences.getInstance();
  final empty = p.getBool(kStartEmpty) == true;
  if (empty) {
    await startEmptyNow();
    await p.remove(kStartEmpty);
  }
  final show = p.getBool(kShowFirstRun) == true;
  if (show) await p.remove(kShowFirstRun);
  return show ? (empty ? 'empty' : 'demo') : null;
}
