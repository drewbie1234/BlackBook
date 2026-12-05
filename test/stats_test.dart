// v2.4: storage / backup figures come from one service and agree on every screen.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/app_stats.dart';
import 'package:fix_it/backups.dart';
import 'package:fix_it/share_bundle.dart';
import 'package:fix_it/share_ui.dart' show fmtSizeShare;
import 'package:fix_it/storage_scan.dart';
import 'package:fix_it/vault.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Me / Storage / Backups / share sheet / import figures all match', () async {
    SharedPreferences.setMockInitialValues({});
    final d = DateTime(2026, 10, 11);
    statsDisk = () async => StorageReport([
          StoredFile('/docs/fixit_db.json', 54000, d), StoredFile('/docs/backups/b1.json', 300, d),
          StoredFile('/docs/backups/b1.fixit', 3800000, d), StoredFile('/tmp/x.jpg', 2500000, d, cache: true),
        ]);
    BackupStore.i.list..clear()..add(BackupRec('b1', d, 3800000, {'jobs': 9}));
    final s = await computeStats();

    // Totals are the sum of their parts; cache is included in Used.
    expect(s.total, s.parts.fold<int>(0, (a, p) => a + p.$3));
    expect(s.cacheBytes, 2500000);
    expect(s.dataBytes, 54300, reason: 'backup metadata counts as app data, not backups');
    expect(s.kept, (1, 3800000), reason: 'Storage and Backups page use the same kept-in-app figure');
    expect(s.downloads.$1, 0);

    // Built-in demo media is counted (was 0 B · 0).
    expect(s.of('Photos').$1, greaterThan(0));
    expect(s.of('Photos').$2, greaterThan(0));

    // Share sheet (full backup) uses the same packing figures.
    final b = await buildBundle(ShareTarget.full());
    for (final k in AppStats.mediaKinds) {
      expect(b.stats[k] ?? (0, 0), s.of(k), reason: k);
    }
    // Import screen of the sealed file shows the same counts.
    final back = openBundle(sealBundle(b, pin: '9999'), pin: '9999');
    final p = previewOf(back);
    expect(p.counts['photos'] ?? 0, s.of('Photos').$1);
    expect(p.counts['videos'] ?? 0, s.of('Videos').$1);
    expect(p.counts['voice notes'] ?? 0, s.of('Voice notes').$1);
    final packed = (back.manifest['media'] as Map).values.fold<int>(0, (a, v) => a + ((v as List)[1] as int));
    expect(packed, s.mediaBytes);

    // Logins are counted while the vault is locked; Me chips and Storage use the same count.
    expect(s.countOf('Vault logins'), VaultStore.i.count);

    // One formatter: same units and rounding everywhere.
    for (final n in [0, 900, 27000, 54300, 3800000, 7600000, 1500000000]) {
      expect(fmtSizeShare(n), fmtBytes(n));
    }
    expect(fmtBytes(3800000), '3.6 MB');
  });
}
