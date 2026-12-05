// v2.3 standard 'Share & backup' menu: the same entries on every section, group and item.
import 'package:flutter/material.dart';
import 'backups.dart' show restoreFromFile;
import 'share_bundle.dart';
import 'bundle_io.dart';
import 'share_ui.dart' show shareItem;
import 'crew_drop.dart';
import 'ds.dart' show snack;
import 'summary_share.dart' show summaryPanel;
import 'team.dart' show TeamStore;
import 'vault.dart' show ensureVault;

enum ShareLevel { section, group, item }

/// One page action. Every bar button and page option is also listed in the ⋯ master menu.
class BarAction {
  final String id, label;
  final IconData icon;
  final String? sub;
  final VoidCallback onTap;
  const BarAction(this.id, this.label, this.icon, this.onTap, {this.sub});
  PopupMenuItem<String> item() => PopupMenuItem(value: 'x_$id', key: Key('menu_$id'), child: ListTile(leading: Icon(icon), title: Text(label), subtitle: sub == null ? null : Text(sub!)));
}

class ShareBackupMenu extends StatefulWidget {
  /// Screenshot hook (web only): open the first menu of this level once it's built.
  static String? autoOpen;
  final ShareLevel level;
  /// The section this page belongs to (assets, jobs, sops, parts, docs, projects, vault).
  final String section;
  /// Builds the target lazily (counts are taken when the menu is used).
  final ShareTarget Function()? target;
  final String? groupId;
  final VoidCallback? onDuplicate;
  final String? tooltip;
  /// Page actions listed first (the master menu). [target] null = no share & backup block.
  final List<BarAction> extra;
  final String? pageTitle;
  const ShareBackupMenu({super.key, required this.level, required this.section, required this.target, this.groupId, this.onDuplicate, this.tooltip, this.extra = const [], this.pageTitle});
  /// Plain master menu for pages with nothing to share (Home, Shift, Calculators...).
  const ShareBackupMenu.page({super.key, required String title, this.extra = const []})
      : level = ShareLevel.section, section = '', target = null, groupId = null, onDuplicate = null, tooltip = 'Menu', pageTitle = title;
  ShareBackupMenu withExtra(List<BarAction> more, String title) => ShareBackupMenu(key: key, level: level, section: section, target: target, groupId: groupId, onDuplicate: onDuplicate, tooltip: tooltip ?? 'Menu', extra: [...more, ...extra], pageTitle: title);

  @override
  State<ShareBackupMenu> createState() => _SBMState();
}

class _SBMState extends State<ShareBackupMenu> {
  final _k = GlobalKey<PopupMenuButtonState<String>>();
  ShareLevel get level => widget.level;
  String get section => widget.section;
  @override
  void initState() {
    super.initState();
    final want = ShareBackupMenu.autoOpen?.split(':');
    if (want != null && (widget.target != null || want[0] == 'page') && (want[0] == level.name || want[0] == 'page') && (want[1].isEmpty || want[1] == section)) {
      Future.delayed(const Duration(milliseconds: 900), () {
        // Only the visible tab's menu opens (IndexedStack keeps the others offstage).
        if (!mounted || ShareBackupMenu.autoOpen == null || !TickerMode.valuesOf(context).enabled) return;
        ShareBackupMenu.autoOpen = null;
        _k.currentState?.showButtonMenu();
      });
    }
  }

  String get _noun => switch (level) { ShareLevel.section => 'this section', ShareLevel.group => 'group', ShareLevel.item => 'item' };

  @override
  Widget build(BuildContext c) => PopupMenuButton<String>(
      key: _k,
      tooltip: widget.tooltip ?? 'Share & backup',
      icon: Icon(level == ShareLevel.item && widget.extra.isEmpty ? Icons.share : Icons.more_vert),
      onSelected: (k) async {
        if (k.startsWith('x_')) { widget.extra.firstWhere((a) => 'x_${a.id}' == k).onTap(); return; }
        switch (k) {
          case 'share': await shareItem(c, widget.target!());
          case 'backup': await shareItem(c, widget.target!(), backup: true);
          case 'import': await restoreFromFile(c, here: section);
          case 'dup': widget.onDuplicate?.call();
          case 'crew': await sendTargetToCrew(c, widget.target!());
          case 'wa': await summaryPanel(c, widget.target!());
        }
      },
      itemBuilder: (_) => [
            if (widget.extra.isNotEmpty) ...[
              PopupMenuItem(enabled: false, height: 32, child: Text((widget.pageTitle ?? 'Page').toUpperCase(), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .6))),
              for (final a in widget.extra) a.item(),
              if (widget.target != null) const PopupMenuDivider(),
            ],
            if (widget.target != null) ...[
            PopupMenuItem(enabled: false, height: 32, child: Text('SHARE & BACKUP · ${(sectionLabel[section] ?? section).toUpperCase()}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .6))),
            if (level == ShareLevel.item) ...[
              const PopupMenuItem(value: 'share', key: Key('menu_share'), child: ListTile(leading: Icon(Icons.share), title: Text('Share'))),
              const PopupMenuItem(value: 'crew', key: Key('menu_crew'), child: ListTile(leading: Icon(Icons.group_add), title: Text('Send to team'), subtitle: Text('Encrypted, phone to phone'))),
              if (section != 'vault') const PopupMenuItem(value: 'wa', key: Key('menu_wa'), child: ListTile(leading: Icon(Icons.chat), title: Text('Share a summary'), subtitle: Text('WhatsApp or any app: text, photo or PDF'))),
              const PopupMenuItem(value: 'backup', key: Key('menu_backup'), child: ListTile(leading: Icon(Icons.save_alt), title: Text('Back up item'), subtitle: Text('Save a .blackbook'))),
              if (widget.onDuplicate != null) const PopupMenuItem(value: 'dup', child: ListTile(leading: Icon(Icons.copy), title: Text('Duplicate'))),
            ] else ...[
              PopupMenuItem(value: 'backup', key: const Key('menu_backup'), child: ListTile(leading: const Icon(Icons.save_alt), title: Text('Back up $_noun'))),
              PopupMenuItem(value: 'share', key: const Key('menu_share'), child: ListTile(leading: const Icon(Icons.share), title: Text('Share $_noun'))),
              PopupMenuItem(value: 'crew', key: const Key('menu_crew'), child: ListTile(leading: const Icon(Icons.group_add), title: Text('Send $_noun to team'))),
              PopupMenuItem(value: 'import', key: const Key('menu_import'), child: ListTile(leading: const Icon(Icons.file_open), title: Text('Import into $_noun'), subtitle: const Text('Pick a .blackbook file'))),
            ],
            ],
          ]);
}

/// Standard item ⋯ menu block: Share and Back up item, between the page's edit entries and Delete.
List<PopupMenuEntry<String>> shareBackupEntries() => const [
      PopupMenuDivider(),
      PopupMenuItem(value: 'sb_share', key: Key('menu_share'), child: ListTile(leading: Icon(Icons.share), title: Text('Share'))),
      PopupMenuItem(value: 'sb_crew', key: Key('menu_crew'), child: ListTile(leading: Icon(Icons.group_add), title: Text('Send to team'))),
      PopupMenuItem(value: 'sb_wa', key: Key('menu_wa'), child: ListTile(leading: Icon(Icons.chat), title: Text('Share a summary'))),
      PopupMenuItem(value: 'sb_backup', key: Key('menu_backup'), child: ListTile(leading: Icon(Icons.save_alt), title: Text('Back up item'), subtitle: Text('Save a .blackbook'))),
      PopupMenuDivider(),
    ];

/// Handles the entries above; true if [k] was one of them.
Future<bool> handleShareBackup(BuildContext c, String k, ShareTarget Function() t) async {
  if (k == 'sb_share') { await shareItem(c, t()); return true; }
  if (k == 'sb_crew') { await sendTargetToCrew(c, t()); return true; }
  if (k == 'sb_wa') { final x = t(); if (x.vault.isNotEmpty) { snack(c, 'Vault items can\'t go as a summary. Use Send to team.'); return true; } await summaryPanel(c, x); return true; }
  if (k == 'sb_backup') { await shareItem(c, t(), backup: true); return true; }
  return false;
}

/// v2.5 standard list-card action: one subtle ⋯ on every Jobs / Parts / Assets / SOPs card.
/// Item quick actions first, then Share and Back up item (same flow as the item page).
class CardMenu extends StatelessWidget {
  final List<BarAction> actions;
  final ShareTarget Function()? target;
  final String tooltip;
  const CardMenu({super.key, this.actions = const [], this.target, this.tooltip = 'Options'});
  @override
  Widget build(BuildContext c) => PopupMenuButton<String>(
      tooltip: tooltip,
      icon: const Icon(Icons.more_horiz, size: 20),
      style: IconButton.styleFrom(visualDensity: VisualDensity.compact, minimumSize: const Size(44, 44)),
      onSelected: (k) async {
        if (k.startsWith('x_')) { actions.firstWhere((a) => 'x_${a.id}' == k).onTap(); return; }
        if (target != null) await handleShareBackup(c, k, target!);
      },
      itemBuilder: (_) => [
            for (final a in actions) a.item(),
            if (target != null) ...shareBackupEntries().take(5),
          ]);
}

/// v2.33: any share target (item, group, section or full backup) → the one Send to crew panel.
Future<void> sendTargetToCrew(BuildContext c, ShareTarget t) async {
  final withVault = t.vault.isNotEmpty || t.sealVault;
  if (withVault && (!await ensureVault(c) || !c.mounted)) return;
  final n = countsOfJson({'jobs': t.jobs, 'parts': t.parts, 'sops': {for (final s in t.sops) s.title: 1}, 'assets': t.assets, 'docs': t.docs, 'vault': t.vault}).values.fold<int>(0, (a, b) => a + b);
  await sendToCrew(c, CrewPayload(kind: withVault ? 'vault' : 'bundle', name: t.title, detail: '$n item${n == 1 ? '' : 's'} · ${sectionLabel[t.section] ?? t.section}',
      pack: () => packBundleZip(t, from: TeamStore.i.me.name)));
}
