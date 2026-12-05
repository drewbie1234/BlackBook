import 'store.dart';
import 'tree.dart';

/// Asset records must exist before the database attaches photos and hub data.
/// Keep this sequence shared by real startup and cold-start regression tests.
Future<void> loadWorkStores() async {
  await TreeStore.i.load();
  await AppDb.i.load();
}
