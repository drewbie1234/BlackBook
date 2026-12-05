import 'package:flutter/material.dart';
export 'thread_lookup.dart';
export 'setup_screens.dart';
export 'sop_screens.dart';
export 'photos.dart';
import 'main.dart';
import 'ds.dart';

Widget sect(String s) => SectionHeader(s);
Widget tile(BuildContext c, IconData i, String t, String? s, Widget? to, {Key? key}) =>
    AppTile(key: key, icon: i, title: t, subtitle: s, onTap: to == null ? null : () => go(c, to));

// v2.21: Today screen (shift + handover) removed (D24).

double? p(TextEditingController t) => double.tryParse(t.text.trim());