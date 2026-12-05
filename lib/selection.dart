// v2.39: multi-select for lists. One shared set of pieces so Jobs, Parts, Machines, Projects, Documents, Backups, received files
// and Vault logins all behave the same: long-press starts it, tap toggles, X or Back leaves; top bar (X, "N selected", Select all,
// ⋯), a bottom action bar, and a slide-up confirm for Delete with an Undo bar afterwards.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'ds.dart';
import 'selection_core.dart';
export 'selection_core.dart';

/// One command on the bottom bar or in the ⋯ panel.
class SelAction {
  final String id, label;
  final IconData icon;
  final bool danger;
  final FutureOr<void> Function() run;
  const SelAction(this.id, this.label, this.icon, this.run, {this.danger = false});
}

/// Owns a [SelectionController] for the screen, rebuilds when it changes, and uses Back to leave selection first.
class SelectionHost<T> extends StatefulWidget {
  final Widget Function(BuildContext c, SelectionController<T> sel) builder;
  const SelectionHost({super.key, required this.builder});
  @override
  State<SelectionHost<T>> createState() => _SelectionHostState<T>();
}

class _SelectionHostState<T> extends State<SelectionHost<T>> {
  final sel = SelectionController<T>();
  @override
  void dispose() { sel.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: sel,
      builder: (c, _) => PopScope(canPop: !sel.active, onPopInvokedWithResult: (didPop, _) { if (!didPop) sel.exit(); }, child: widget.builder(c, sel)));
}

/// "N selected" · Select all · ⋯ (the ⋯ is a slide-up panel: select all / clear / invert, plus the list's own extras).
PreferredSizeWidget selectionAppBar<T>(BuildContext c, SelectionController<T> sel, {required Iterable<T> Function() all, List<SelAction> extras = const []}) {
  final total = all().length;
  final everything = total > 0 && sel.count >= total;
  return AppBar(
      key: const Key('selection_bar'),
      leading: IconButton(key: const Key('sel_exit'), tooltip: 'Exit selection', icon: const Icon(Icons.close), onPressed: sel.exit),
      title: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('${sel.count} selected', key: const Key('sel_count'), maxLines: 1, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
      actions: [
        IconButton(
            key: const Key('sel_all'),
            tooltip: everything ? 'Deselect all' : 'Select all',
            icon: Icon(everything ? Icons.deselect : Icons.select_all),
            onPressed: () => everything ? sel.exit() : sel.selectAll(all())),
        IconButton(
            key: const Key('sel_more'),
            tooltip: 'More',
            icon: const Icon(Icons.more_vert),
            onPressed: () async {
              final v = await pickOption(c, '${sel.count} selected', [
                const Opt('sel:all', 'Select all', Icons.select_all, key: Key('sel_opt_all')),
                const Opt('sel:invert', 'Invert selection', Icons.flip, key: Key('sel_opt_invert')),
                const Opt('sel:none', 'Clear selection', Icons.deselect, key: Key('sel_opt_none')),
                for (final e in extras) Opt('x:${e.id}', e.label, e.icon, danger: e.danger, key: Key('sel_opt_${e.id}')),
              ]);
              if (v == null) return;
              if (v == 'sel:all') { sel.selectAll(all()); } else if (v == 'sel:invert') { sel.invert(all()); } else if (v == 'sel:none') { sel.exit(); }
              else if (v.startsWith('x:')) { await extras.firstWhere((e) => 'x:${e.id}' == v).run(); }
            }),
      ]);
}

/// The bottom command bar: icon over a short label, equal widths (fits 360 dp with four commands).
class SelectionActionBar extends StatelessWidget {
  final List<SelAction> actions;
  const SelectionActionBar({super.key, required this.actions});
  @override
  Widget build(BuildContext c) {
    final t = Theme.of(c);
    return Material(
        key: const Key('selection_actions'),
        elevation: 8,
        color: t.colorScheme.surfaceContainer,
        child: SafeArea(
            top: false,
            child: SizedBox(
                height: 64,
                child: Row(children: [
                  for (final a in actions)
                    Expanded(
                        child: InkWell(
                            key: Key('sel_act_${a.id}'),
                            onTap: () => a.run(),
                            child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
                                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                                  Icon(a.icon, size: 24, color: a.danger ? t.colorScheme.error : t.colorScheme.onSurface),
                                  const SizedBox(height: 2),
                                  FittedBox(fit: BoxFit.scaleDown, child: Text(a.label, maxLines: 1, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: a.danger ? t.colorScheme.error : t.colorScheme.onSurface))),
                                ])))),
                ]))));
  }
}

/// Tick circle shown at the left of a selected / selectable row.
class SelectTick extends StatelessWidget {
  final bool on;
  const SelectTick(this.on, {super.key});
  @override
  Widget build(BuildContext c) => Padding(
      padding: const EdgeInsets.only(right: Space.s),
      child: Icon(on ? Icons.check_circle : Icons.radio_button_unchecked, key: Key(on ? 'tick_on' : 'tick_off'), color: on ? AppColors.accent : Theme.of(c).colorScheme.outline, size: 26));
}

/// Row highlight for a selected item.
Color selectedTint(BuildContext c) => AppColors.accent.withValues(alpha: Theme.of(c).brightness == Brightness.dark ? .20 : .22);

void selectHaptic() { try { HapticFeedback.mediumImpact(); } catch (_) {} }

/// "Delete 5 jobs?" on a slide-up panel with a danger button, then an Undo bar for about 8 seconds.
/// [run] does the deleting (the same code a single delete uses) and returns the function that puts them all back.
Future<bool> bulkDelete<T>(BuildContext c, SelectionController<T> sel, {
  required String noun,
  String? plural,
  required int count,
  String? detail,
  required Future<FutureOr<void> Function()> Function() run,
  VoidCallback? changed,
  /// Runs once the Undo window closes without Undo (e.g. to remove files that were kept for the undo).
  Future<void> Function()? finalize,
}) async {
  final what = count == 1 ? noun : (plural ?? '${noun}s');
  final ok = await showPanelDialog<bool>(
      context: c,
      useRootNavigator: true,
      builder: (d) => PanelDialog(
          icon: const Icon(Icons.delete_outline, color: AppColors.danger),
          title: Text('Delete $count $what?', key: const Key('bulk_delete_title')),
          content: Text(detail ?? 'You can undo straight after, or restore from Settings › Recently deleted for 7 days.'),
          actions: [
            TextButton(key: const Key('bulk_delete_cancel'), onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
            FilledButton(key: const Key('bulk_delete_ok'), style: FilledButton.styleFrom(backgroundColor: AppColors.danger), onPressed: () => Navigator.pop(d, true), child: Text('Delete $count')),
          ]));
  if (ok != true || !c.mounted) return false;
  final undo = await run();
  sel.exit();
  changed?.call();
  if (c.mounted) {
    final m = ScaffoldMessenger.of(c);
    m.hideCurrentSnackBar();
    m.showSnackBar(SnackBar(
        key: const Key('bulk_undo_bar'),
        content: Text('Deleted $count $what'),
        duration: const Duration(seconds: 8),
        persist: false,
        action: SnackBarAction(label: 'Undo', onPressed: () async { await undo(); changed?.call(); }))).closed.then((r) {
      if (r != SnackBarClosedReason.action) finalize?.call();
    });
  }
  return true;
}
