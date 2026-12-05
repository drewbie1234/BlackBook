import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/add_content.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/vault.dart';

void main() {
  test('ContentItem JSON round trip for every kind', () {
    final items = [
      ContentItem(ContentKind.photo, photo: Photo(bytes: Uint8List.fromList([1, 2]), label: 'x')),
      ContentItem(ContentKind.voice, text: 'spoken'),
      ContentItem(ContentKind.text, text: 'note'),
      ContentItem(ContentKind.video, text: 'clip'),
      ContentItem(ContentKind.doc, ref: 'Manual'),
      ContentItem(ContentKind.part, ref: 'P001', qty: 3),
    ];
    final back = [for (final i in items) ContentItem.fromJson(i.toJson())];
    expect(back.map((b) => b.kind), items.map((i) => i.kind));
    expect(back[0].photo!.bytes, [1, 2]);
    expect(back[1].text, 'spoken');
    expect(back[4].ref, 'Manual');
    expect([back[5].ref, back[5].qty], ['P001', 3]);
  });

  test('pre-v1.9 vault entry migrates notes, photos and docs into content', () {
    final e = VaultEntry.fromJson({
      'id': 'V1', 'title': 'HMI', 'notes': 'Level 2', 'photos': [photoToJson(demo('control_panel'))], 'docs': ['Manual A'],
    });
    expect(e.content.map((c) => c.kind), [ContentKind.text, ContentKind.photo, ContentKind.doc]);
    expect(e.content.first.text, 'Level 2');
    expect(e.content.last.ref, 'Manual A');
    final again = VaultEntry.fromJson(e.toJson());
    expect(again.content.length, 3);
    expect(e.toJson().containsKey('notes'), isFalse);
  });
}
