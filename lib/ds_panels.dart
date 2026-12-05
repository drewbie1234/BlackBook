// Design system: slide-up panels (FULL / HALF / MINI), sheet header/footer and panel dialogs (split out of ds.dart in v2.9-clean).
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'ds.dart';

/// Standard header for every bottom sheet: a 48dp full-width drag area with a
/// handle (drag down to dismiss) and an X close button top right.
class SheetHeader extends StatelessWidget {
  final String? title;
  /// v2.38.1: false for a sheet that must stay until its work is done (no X button).
  final bool showClose;
  const SheetHeader({super.key, this.title, this.showClose = true});
  @override
  Widget build(BuildContext c) => Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
            key: const Key('sheet_handle'),
            height: 48,
            width: double.infinity,
            child: Stack(children: [
              Center(child: Container(width: 56, height: 6, decoration: BoxDecoration(color: Theme.of(c).colorScheme.outline, borderRadius: BorderRadius.circular(3)))),
              if (showClose) Positioned(right: 4, top: 0, bottom: 0, child: IconButton(key: const Key('sheet_close'), tooltip: 'Close', iconSize: 28, onPressed: () => Navigator.pop(c), icon: const Icon(Icons.close))),
            ])),
        if (title != null) Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s), child: Align(alignment: Alignment.centerLeft, child: Text(title!, style: Theme.of(c).textTheme.titleLarge))),
      ]);
}

/// v2.7 STANDARD PANEL: every pop-up in the app is a slide-up panel in one of three sizes.
/// MINI = quick edits, confirms and short option lists (hugs its content, max 60%).
/// HALF = mid-size forms and lists (55% of the screen).
/// FULL = pickers and long content: Link machine, add documents, add / link parts (94%).
/// All share the handle, title, close X and the Cancel | Save footer ([PanelFooter]).
enum PanelSize { mini, half, full }

Future<T?> showPanel<T>({required BuildContext context, required WidgetBuilder builder, String? title, PanelSize size = PanelSize.mini, bool useRootNavigator = false, WidgetBuilder? footer, bool dismissible = true}) {
  final mq = MediaQuery.of(context);
  final h = mq.size.height;
  // v2.8: never under the status bar. FULL = 92% of the space below the status bar; HALF/MINI capped to it too.
  final avail = h - mq.padding.top;
  final full = avail * 0.92;
  return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: useRootNavigator,
      showDragHandle: false,
      isDismissible: dismissible,
      enableDrag: dismissible,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      clipBehavior: Clip.antiAlias,
      constraints: size == PanelSize.mini ? BoxConstraints(maxHeight: math.min(h * 0.6, full)) : BoxConstraints.tightFor(height: size == PanelSize.half ? math.min(h * 0.55, full) : full),
      builder: (ctx) => Padding(padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom), child: SafeArea(
          top: false,
          child: Column(key: Key('panel_${size.name}'), mainAxisSize: size == PanelSize.mini ? MainAxisSize.min : MainAxisSize.max, children: [
            SheetHeader(title: title, showClose: dismissible),
            if (size == PanelSize.mini) Flexible(child: builder(ctx)) else Expanded(child: builder(ctx)),
            if (footer != null) footer(ctx),
          ]))));
}

/// Back-compat name: all older call sites now open a standard panel (MINI unless told otherwise).
Future<T?> showAppSheet<T>({required BuildContext context, required WidgetBuilder builder, String? title, bool isScrollControlled = true, bool useRootNavigator = false, PanelSize size = PanelSize.mini}) =>
    showPanel<T>(context: context, builder: builder, title: title, size: size, useRootNavigator: useRootNavigator);

/// Standard panel footer: Cancel | primary action.
class PanelFooter extends StatelessWidget {
  final String ok;
  final IconData icon;
  final VoidCallback? onOk;
  final VoidCallback? onCancel;
  final bool danger;
  const PanelFooter({super.key, this.ok = 'Save', this.icon = Icons.check, this.onOk, this.onCancel, this.danger = false});
  @override
  Widget build(BuildContext c) => Padding(
      key: const Key('panel_footer'),
      padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.l),
      child: Row(children: [
        Expanded(child: SecondaryButton('Cancel', icon: Icons.close, onPressed: onCancel ?? () => Navigator.pop(c))),
        const SizedBox(width: Space.s),
        Expanded(flex: 2, child: danger
            ? FilledButton.icon(key: const Key('panel_ok'), style: FilledButton.styleFrom(backgroundColor: AppColors.danger, minimumSize: const Size.fromHeight(48), shape: const StadiumBorder()), onPressed: onOk, icon: Icon(icon, size: 20), label: Text(ok))
            : PrimaryButton(ok, key: const Key('panel_ok'), icon: icon, onPressed: onOk)),
      ]));
}

/// Drop-in for the old AlertDialog: same fields, rendered inside a MINI panel with the standard footer.
class PanelDialog extends StatelessWidget {
  final Widget? title, content, icon;
  final List<Widget>? actions;
  const PanelDialog({super.key, this.title, this.content, this.actions, this.icon, Object? scrollable, Object? contentPadding, Object? actionsAlignment, Object? insetPadding, Object? titlePadding});
  @override
  Widget build(BuildContext c) {
    final t = Theme.of(c);
    const pill = WidgetStatePropertyAll<OutlinedBorder>(StadiumBorder());
    const h = WidgetStatePropertyAll<Size>(Size.fromHeight(48));
    return Column(key: const Key('panel_dialog'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (title != null)
        Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s),
            child: Row(children: [
              if (icon != null) ...[icon!, const SizedBox(width: Space.s)],
              Expanded(child: DefaultTextStyle(style: t.textTheme.titleLarge!, child: title!)),
            ])),
      if (content != null) Flexible(child: SingleChildScrollView(padding: const EdgeInsets.symmetric(horizontal: Space.l), child: content!)),
      if (actions != null && actions!.isNotEmpty)
        Theme(
            data: t.copyWith(
                textButtonTheme: TextButtonThemeData(style: ButtonStyle(shape: pill, minimumSize: h, side: WidgetStatePropertyAll(BorderSide(color: AppColors.accent.withValues(alpha: .6))), foregroundColor: const WidgetStatePropertyAll(AppColors.accent))),
                filledButtonTheme: FilledButtonThemeData(style: (t.filledButtonTheme.style ?? const ButtonStyle()).copyWith(shape: pill, minimumSize: h))),
            child: Padding(
                key: const Key('panel_footer'),
                padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.l),
                child: Row(children: [
                  for (var i = 0; i < actions!.length; i++) ...[if (i > 0) const SizedBox(width: Space.s), Expanded(flex: i == actions!.length - 1 && actions!.length > 1 ? 2 : 1, child: actions![i])],
                ]))),
    ]);
  }
}

/// Drop-in for showDialog: opens a MINI panel.
Future<T?> showPanelDialog<T>({required BuildContext context, required WidgetBuilder builder, bool useRootNavigator = false, bool barrierDismissible = true}) =>
    showPanel<T>(context: context, builder: builder, useRootNavigator: useRootNavigator);

/// v2.35: one entry on a slide-up options panel (replaces pop-up menus everywhere).
class Opt {
  final String v, label;
  final IconData icon;
  final String? sub;
  final bool danger;
  final Key? key;
  const Opt(this.v, this.label, this.icon, {this.sub, this.danger = false, this.key});
}

/// Share & backup entries, same values as the old pop-up menu so handleShareBackup still works.
const shareOpts = [
  Opt('sb_share', 'Share', Icons.share, key: Key('menu_share')),
  Opt('sb_crew', 'Send to team', Icons.group_add, key: Key('menu_crew')),
  Opt('sb_wa', 'Share a summary', Icons.chat, key: Key('menu_wa')),
  Opt('sb_backup', 'Back up item', Icons.save_alt, sub: 'Save a .blackbook', key: Key('menu_backup')),
];

/// Slide-up options panel. Returns the chosen [Opt.v] (null if dismissed). Danger items go last, in red.
Future<String?> pickOption(BuildContext c, String title, List<Opt> opts, {Color color = AppColors.accent}) => showPanel<String>(
    context: c,
    useRootNavigator: true,
    size: opts.length > 6 ? PanelSize.half : PanelSize.mini,
    title: title,
    builder: (x) => ListView(key: const Key('options_panel'), shrinkWrap: true, padding: const EdgeInsets.only(bottom: Space.l), children: [
          for (final o in opts) ListCard(key: o.key ?? Key('opt_${o.v}'), icon: o.icon, color: o.danger ? AppColors.danger : color, title: o.label, subtitle: o.sub, trailing: const SizedBox(), onTap: () => Navigator.pop(x, o.v)),
        ]));

/// The standard ⋯ button that opens an options panel.
Widget optionsButton({required Key key, required String tooltip, required VoidCallback onPressed, bool overlay = false, double size = 24}) => IconButton(
    key: key,
    tooltip: tooltip,
    style: overlay ? IconButton.styleFrom(backgroundColor: Colors.black45, foregroundColor: Colors.white) : IconButton.styleFrom(minimumSize: const Size(44, 44)),
    icon: Icon(Icons.more_horiz, size: size),
    onPressed: onPressed);

/// v2.35: small coloured status / info tag for list rows.
class RowTag extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;
  final VoidCallback? onTap;
  const RowTag(this.text, this.color, {super.key, this.icon, this.onTap});
  @override
  Widget build(BuildContext c) {
    final t = Container(
        margin: const EdgeInsets.only(right: 6, top: 3),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
        decoration: BoxDecoration(color: color.withValues(alpha: .16), borderRadius: BorderRadius.circular(99)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [if (icon != null) ...[Icon(icon, size: 11, color: color), const SizedBox(width: 3)], Text(text, style: TextStyle(fontSize: 11, height: 1.3, fontWeight: FontWeight.w700, color: color))]));
    return onTap == null ? t : InkWell(borderRadius: BorderRadius.circular(99), onTap: onTap, child: t);
  }
}
