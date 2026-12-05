// v2.4: ONE source for storage and backup figures. Me, Storage & backups, the Backups page header,
// the share sheet and import all read these numbers, so totals always equal the sum of their parts.
import 'package:flutter/foundation.dart';
import 'backups.dart' show BackupStore;
import 'save_file.dart' show listDownloadsFixit;
import 'share_bundle.dart';
import 'storage_scan.dart';

class AppStats {
  /// Attachments the app holds, per type: (items, bytes). Same packing pass as a full backup,
  /// so it includes built-in demo media and matches what a backup / share sheet / import shows.
  final Map<String, (int, int)> media;
  final int dataBytes, dataFiles;
  final (int, int) kept; // backups kept in app: (files, bytes)
  final (int, int) downloads; // .blackbook files in Downloads/Black Book (outside the app)
  final int cacheBytes, cacheFiles;
  final List<(String, int, String)> counts;
  final StorageReport? disk;
  AppStats({required this.media, required this.dataBytes, required this.dataFiles, required this.kept, required this.downloads, required this.cacheBytes, required this.cacheFiles, required this.counts, this.disk});

  static const mediaKinds = ['Photos', 'Videos', 'Voice notes', 'Documents'];
  (int, int) of(String kind) => media[kind] ?? (0, 0);
  int get mediaBytes => mediaKinds.fold(0, (a, k) => a + of(k).$2);

  /// The breakdown used by the ring, the legend and the Storage list (in this order).
  List<(String, int, int)> get parts => [
        for (final k in mediaKinds) (k, of(k).$1, of(k).$2),
        ('App data', dataFiles, dataBytes),
        ('Backups kept in app', kept.$1, kept.$2),
        ('Cache', cacheFiles, cacheBytes),
      ];
  /// Used = exactly the sum of the parts.
  int get total => parts.fold(0, (a, p) => a + p.$3);
  int countOf(String label) => counts.firstWhere((c) => c.$1 == label, orElse: () => (label, 0, '')).$2;

  static final current = ValueNotifier<AppStats?>(null);
}

/// Disk-only hook so tests can run without path_provider.
Future<StorageReport> Function() statsDisk = scanStorage;

Future<AppStats> computeStats() async {
  final b = await buildBundle(ShareTarget.full());
  final disk = await statsDisk();
  final by = disk.bytes, n = disk.counts;
  final kept = BackupStore.i.list;
  final dl = await listDownloadsFixit();
  final s = AppStats(
    media: Map.of(b.stats),
    dataBytes: by[StoreCat.data]!, dataFiles: n[StoreCat.data]!,
    kept: (kept.length, kept.fold(0, (a, r) => a + r.size)),
    downloads: (dl.length, dl.fold(0, (a, f) => a + f.size)),
    cacheBytes: by[StoreCat.cache]!, cacheFiles: n[StoreCat.cache]!,
    counts: restoreCounts(),
    disk: disk,
  );
  AppStats.current.value = s;
  return s;
}
