import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/storage_scan.dart';

void main() {
  test('files are categorised by type and folder', () {
    expect(catOf('/d/media/1_2.jpg'), StoreCat.photos);
    expect(catOf('/d/media/clip.MP4'), StoreCat.videos);
    expect(catOf('/d/media/v.m4a'), StoreCat.voice);
    expect(catOf('/d/docs/manual.pdf'), StoreCat.docs);
    expect(catOf('/d/fixit_db.json'), StoreCat.data);
    expect(catOf('/d/backups/abc.fixit'), StoreCat.backups);
    expect(catOf('/tmp/x.jpg', cache: true), StoreCat.cache);
    final r = StorageReport([StoredFile('/a.jpg', 100, DateTime(2026)), StoredFile('/b.mp4', 900, DateTime(2026)), StoredFile('/t.jpg', 50, DateTime(2026), cache: true)]);
    expect(r.total, 1050);
    expect(r.bytes[StoreCat.videos], 900);
    expect(r.largest().map((f) => f.name), ['b.mp4', 'a.jpg']); // cache excluded
  });
  test('backup status pill thresholds', () {
    final now = DateTime(2026, 10, 11);
    expect(backupHealth(null, now), BackupHealth.never);
    expect(backupHealth(now.subtract(const Duration(days: 2)), now), BackupHealth.good);
    expect(backupHealth(now.subtract(const Duration(days: 30)), now), BackupHealth.stale);
  });
}
