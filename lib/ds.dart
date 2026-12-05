// Black Book design system: tokens + shared widgets. Every screen builds from these.
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'selection.dart';
export 'ds_hero.dart';
export 'ds_panels.dart';

class Space {
  static const xs = 4.0, s = 8.0, m = 12.0, l = 16.0, xl = 24.0;
}

class Radii {
  static const s = 8.0, m = 12.0, l = 16.0, xl = 20.0, hero = 24.0, pill = 32.0;
}

class AppColors {
  // Asset-page section colours, in display order. Neighbours never share a hue family
  // (teal, amber, indigo, green, pink, sky, lime, slate).
  static const section = <String, Color>{
    'SOPs': Color(0xFF26C6DA), 'Job history': Color(0xFFFFB300), 'Manuals & documents': Color(0xFF7986CB), 'Parts': Color(0xFF66BB6A),
    'Notes': Color(0xFFF06292), 'Information': Color(0xFFF06292), 'Photos': Color(0xFF4FC3F7), 'Logins': Color(0xFFD4E157), 'Custom links': Color(0xFF90A4AE),
  };
  // Hero tints per area of the app.
  static const assets = Color(0xFFFFB300), jobs = Color(0xFFFF8A65), sops = Color(0xFF26C6DA), parts = Color(0xFF66BB6A),
      shift = Color(0xFF7986CB), ref = Color(0xFF4FC3F7), calcs = Color(0xFFFFD54F), search = Color(0xFFFFB300), me = Color(0xFFBA68C8), vault = Color(0xFF81C784), health = Color(0xFF26A69A);
  static const accent = Color(0xFFFFB300); // amber
  static const onAccent = Colors.black;
  static const warn = Color(0xFFFFC107);
  static const danger = Color(0xFFB71C1C);
  static const ok = Color(0xFF2E7D32);
  static const darkBg = Color(0xFF121212);
  static const darkSurface = Color(0xFF1E1E1E);
  static const darkSurfaceHi = Color(0xFF2A2A2A);
  static const category = <String, Color>{
    'Threads': Color(0xFF4FC3F7), 'Fasteners': Color(0xFF81C784), 'Fits & finish': Color(0xFFBA68C8), 'Materials': Color(0xFFA1887F),
    'Drills & conversions': Color(0xFF4DD0E1), 'Machining': Color(0xFFFF8A65), 'Bearings & seals': Color(0xFF9575CD), 'Power transmission': Color(0xFF90A4AE),
    'Electrical': Color(0xFFFFD54F), 'Fluid power': Color(0xFF64B5F6), 'Units & maths': Color(0xFFAED581), 'Drawing symbols': Color(0xFFF06292),
  };
  static Color forCategory(String c) => category[c] ?? accent;
}

class AppText {
  static const section = TextStyle(fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 1.1, color: AppColors.accent);
  static const mono = TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w600);
  static const tabular = [FontFeature.tabularFigures()];
}

/// Builds the full app theme from tokens. Glove mode scales targets and type.
ThemeData buildTheme(Brightness b, {required bool glove}) {
  final dark = b == Brightness.dark;
  final scheme = ColorScheme.fromSeed(seedColor: AppColors.accent, brightness: b, contrastLevel: 1.0).copyWith(
      primary: dark ? AppColors.accent : const Color(0xFF8A5A00), onPrimary: dark ? AppColors.onAccent : Colors.white,
      surface: dark ? AppColors.darkBg : null, surfaceContainer: dark ? AppColors.darkSurface : null, surfaceContainerHighest: dark ? AppColors.darkSurfaceHi : null);
  final tap = glove ? 64.0 : 52.0;
  final btnH = glove ? 56.0 : 48.0;
  final btnText = TextStyle(fontWeight: FontWeight.w700, fontSize: glove ? 17 : 15, letterSpacing: 0.2);
  final base = ThemeData(useMaterial3: true, brightness: b, colorScheme: scheme, materialTapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: glove ? const VisualDensity(horizontal: 2, vertical: 2) : VisualDensity.standard);
  return base.copyWith(
    scaffoldBackgroundColor: scheme.surface,
    textTheme: glove ? base.textTheme.apply(fontSizeFactor: 1.2) : base.textTheme,
    appBarTheme: AppBarTheme(backgroundColor: scheme.surface, surfaceTintColor: Colors.transparent, centerTitle: false, titleTextStyle: TextStyle(fontSize: glove ? 22 : 20, fontWeight: FontWeight.w700, color: scheme.onSurface)),
    cardTheme: CardThemeData(color: dark ? AppColors.darkSurface : null, elevation: 2, shadowColor: Colors.black54, margin: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.s), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.xl), side: BorderSide(color: Colors.white.withValues(alpha: dark ? 0.06 : 0.0)))),
    listTileTheme: ListTileThemeData(minTileHeight: glove ? 72 : 56, contentPadding: const EdgeInsets.symmetric(horizontal: Space.l), iconColor: scheme.onSurfaceVariant),
    // Buttons: one height, radius and type scale everywhere (see docs/ui-v2.md "Buttons").
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: Size(64, btnH), shape: const StadiumBorder(), padding: const EdgeInsets.symmetric(horizontal: 16), textStyle: btnText, elevation: 0)),
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
            minimumSize: Size(64, btnH), shape: const StadiumBorder(), padding: const EdgeInsets.symmetric(horizontal: 16), textStyle: btnText,
            foregroundColor: scheme.primary, backgroundColor: scheme.primary.withValues(alpha: 0.08), side: BorderSide(color: scheme.primary.withValues(alpha: 0.55)))),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(minimumSize: Size(48, btnH), shape: const StadiumBorder(), padding: const EdgeInsets.symmetric(horizontal: 14), textStyle: btnText)),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(minimumSize: Size(tap - 4, tap - 4))),
    inputDecorationTheme: InputDecorationTheme(border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.l)), enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.l), borderSide: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5))), focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.l), borderSide: BorderSide(color: scheme.primary, width: 2)), filled: true, fillColor: dark ? AppColors.darkSurfaceHi : null, contentPadding: EdgeInsets.symmetric(horizontal: Space.l, vertical: glove ? 20 : 16)),
    chipTheme: ChipThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.pill)), padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: Space.xs)),
    navigationBarTheme: NavigationBarThemeData(height: glove ? 84 : 72, backgroundColor: dark ? AppColors.darkSurface : null, indicatorColor: scheme.primary,
        iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(color: s.contains(WidgetState.selected) ? scheme.onPrimary : scheme.onSurfaceVariant, size: glove ? 30 : 26)),
        labelTextStyle: WidgetStatePropertyAll(TextStyle(fontSize: glove ? 13 : 12, fontWeight: FontWeight.w600))),
    bottomSheetTheme: BottomSheetThemeData(showDragHandle: false, backgroundColor: dark ? AppColors.darkSurface : null, shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28)))),
    dialogTheme: DialogThemeData(backgroundColor: dark ? AppColors.darkSurface : null, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24))),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {TargetPlatform.android: FadeSlideTransitions(), TargetPlatform.iOS: FadeSlideTransitions(), TargetPlatform.linux: FadeSlideTransitions(), TargetPlatform.macOS: FadeSlideTransitions(), TargetPlatform.windows: FadeSlideTransitions(), TargetPlatform.fuchsia: FadeSlideTransitions()}),
    snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.m))),
    floatingActionButtonTheme: FloatingActionButtonThemeData(backgroundColor: scheme.primary, foregroundColor: scheme.onPrimary, sizeConstraints: BoxConstraints.tight(Size.square(glove ? 72 : 60))),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant.withValues(alpha: 0.4), space: 1),
  );
}

// ---------- Shared widgets ----------
class SectionHeader extends StatelessWidget {
  final String text;
  final Widget? trailing;
  final int? count;
  const SectionHeader(this.text, {super.key, this.trailing, this.count});
  @override
  Widget build(BuildContext c) => SectionLabel(text, count: count, trailing: trailing);
}

/// v2.6 container ⋯ action (top right of every section container).
class MenuAct {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool danger;
  const MenuAct(this.label, this.icon, this.onTap, {this.danger = false});
}

class ContainerMenu extends StatelessWidget {
  final List<MenuAct> acts;
  final String tooltip;
  const ContainerMenu(this.acts, {super.key, this.tooltip = 'Section options'});
  @override
  Widget build(BuildContext c) => PopupMenuButton<int>(
      tooltip: tooltip,
      icon: const Icon(Icons.more_horiz, size: 20),
      style: IconButton.styleFrom(visualDensity: VisualDensity.compact, minimumSize: const Size(44, 44)),
      onSelected: (i) => acts[i].onTap(),
      itemBuilder: (_) => [
            for (var i = 0; i < acts.length; i++)
              PopupMenuItem(value: i, child: ListTile(leading: Icon(acts[i].icon, color: acts[i].danger ? AppColors.danger : null), title: Text(acts[i].label))),
          ]);
}

/// Standard inline edit button (as on the part page fields).
class EditButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final String tooltip;
  const EditButton({super.key, this.onPressed, this.tooltip = 'Edit'});
  @override
  Widget build(BuildContext c) => IconButton(tooltip: tooltip, icon: const Icon(Icons.edit, size: 20), visualDensity: VisualDensity.compact, constraints: const BoxConstraints.tightFor(width: 44, height: 44), onPressed: onPressed);
}

/// Standard detail-page bottom action bar: optional secondary + one primary (large, fixed at the bottom).
class BottomActions extends StatelessWidget {
  final Widget primary;
  final Widget? secondary;
  const BottomActions({super.key, required this.primary, this.secondary});
  @override
  // v2.7: two exactly equal buttons: same width (1:1), height (52dp) and pill shape.
  // Pattern on every item page: left = outlined yellow (secondary), right = filled yellow (primary).
  Widget build(BuildContext c) {
    final t = Theme.of(c);
    const shape = WidgetStatePropertyAll<OutlinedBorder>(StadiumBorder());
    const size = WidgetStatePropertyAll<Size>(Size.fromHeight(52));
    const text = WidgetStatePropertyAll<TextStyle>(TextStyle(fontSize: 15, fontWeight: FontWeight.w800));
    Widget cell(Widget w) => Expanded(child: SizedBox(height: 52, child: w));
    return SafeArea(
        child: Theme(
            data: t.copyWith(
                filledButtonTheme: FilledButtonThemeData(style: (t.filledButtonTheme.style ?? const ButtonStyle()).copyWith(shape: shape, minimumSize: size, textStyle: text, backgroundColor: const WidgetStatePropertyAll(AppColors.accent), foregroundColor: const WidgetStatePropertyAll(Colors.black))),
                outlinedButtonTheme: OutlinedButtonThemeData(style: (t.outlinedButtonTheme.style ?? const ButtonStyle()).copyWith(shape: shape, minimumSize: size, textStyle: text, foregroundColor: const WidgetStatePropertyAll(AppColors.accent), side: const WidgetStatePropertyAll(BorderSide(color: AppColors.accent, width: 1.5)), backgroundColor: const WidgetStatePropertyAll(Colors.transparent)))),
            child: DefaultTextStyle.merge(
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                child: Padding(
                    key: const Key('bottom_actions'),
                    padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.m),
                    child: Row(children: [
                      if (secondary != null) ...[cell(secondary!), const SizedBox(width: Space.s)],
                      cell(primary),
                    ])))));
  }
}

class SectionCard extends StatelessWidget {
  final IconData? icon;
  final String title;
  final Widget? action;
  final List<Widget> children;
  final Color? accent;
  final List<MenuAct>? menu;
  final Widget? lead;
  const SectionCard({super.key, this.icon, required this.title, this.action, this.children = const [], this.accent, this.menu, this.lead});
  @override
  Widget build(BuildContext c) {
    final col = accent ?? AppColors.accent;
    return Card(
        clipBehavior: Clip.antiAlias,
        margin: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
        child: Container(
            decoration: BoxDecoration(border: Border(left: BorderSide(color: col, width: 4))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(
                  color: col.withValues(alpha: 0.10),
                  constraints: const BoxConstraints(minHeight: 52),
                  padding: const EdgeInsets.fromLTRB(Space.m, Space.xs, Space.s, Space.xs),
                  child: Row(children: [
                    if (lead != null) ...[lead!, const SizedBox(width: Space.m)] else if (icon != null) ...[IconBadge(icon!, col, size: 34), const SizedBox(width: Space.m)],
                    Expanded(child: Text(title, style: Theme.of(c).textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w800))),
                    if (action != null) AccentScope(color: col, child: action!),
                    if (menu != null && menu!.isNotEmpty) ContainerMenu(menu!),
                  ])),
              Padding(padding: const EdgeInsets.symmetric(vertical: Space.xs), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children)),
            ])));
  }
}

class AppTile extends StatelessWidget {
  final IconData? icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;
  final Color? color;
  const AppTile({super.key, this.icon, required this.title, this.subtitle, this.onTap, this.trailing, this.color});
  @override
  Widget build(BuildContext c) => ListCard(icon: icon ?? Icons.chevron_right, color: color ?? AppColors.accent, title: title, subtitle: subtitle, trailing: trailing, onTap: onTap);
}

class HubSection extends StatelessWidget {
  final Color color;
  final IconData icon;
  final String title;
  final int count;
  final Widget? action;
  final bool collapsed;
  final VoidCallback onToggle;
  final List<Widget> children;
  final List<MenuAct>? menu;
  const HubSection({super.key, required this.color, required this.icon, required this.title, required this.count, this.action, required this.collapsed, required this.onToggle, this.children = const [], this.menu});
  @override
  Widget build(BuildContext c) {
    final scheme = Theme.of(c).colorScheme;
    return Card(
        clipBehavior: Clip.antiAlias,
        child: Container(
            decoration: BoxDecoration(border: Border(left: BorderSide(color: color, width: 5))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              InkWell(
                  key: Key('sec_$title'),
                  onTap: onToggle,
                  child: Container(
                      color: color.withValues(alpha: 0.12),
                      constraints: const BoxConstraints(minHeight: 56),
                      padding: const EdgeInsets.fromLTRB(Space.m, Space.xs, Space.xs, Space.xs),
                      child: Row(children: [
                        Container(width: 36, height: 36, decoration: BoxDecoration(color: color.withValues(alpha: 0.25), shape: BoxShape.circle), child: Icon(icon, size: 20, color: color)),
                        const SizedBox(width: Space.m),
                        Expanded(child: Text(title, style: Theme.of(c).textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w800))),
                        Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                            decoration: BoxDecoration(color: count > 0 ? color : scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(Radii.pill)),
                            child: Text('$count', style: TextStyle(fontWeight: FontWeight.w800, color: count > 0 ? (color.computeLuminance() > 0.4 ? Colors.black : Colors.white) : scheme.outline))),
                        if (action != null) Padding(padding: const EdgeInsets.only(left: Space.xs), child: AccentScope(color: color, child: action!)),
                        if (menu != null && menu!.isNotEmpty) ContainerMenu(menu!) else ...[Icon(collapsed ? Icons.expand_more : Icons.expand_less, color: scheme.outline), const SizedBox(width: Space.xs)],
                      ]))),
              if (!collapsed) Padding(padding: const EdgeInsets.symmetric(vertical: Space.xs), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children)),
            ])));
  }
}

/// v2.39.3: a button label is one line that shrinks to fit, never wraps ("Cance" / "l" in a narrow footer).
Widget oneLine(String label) => FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, softWrap: false));

/// Primary CTA: filled amber pill. At most ONE per screen (the main action).
class PrimaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool expand;
  const PrimaryButton(this.label, {super.key, this.icon, this.onPressed, this.expand = true});
  @override
  Widget build(BuildContext c) {
    final t = oneLine(label);
    final b = icon == null ? FilledButton(onPressed: onPressed, child: t) : FilledButton.icon(onPressed: onPressed, icon: Icon(icon, size: 20), label: t);
    return expand ? SizedBox(width: double.infinity, child: b) : b;
  }
}

/// Secondary: tinted outline pill (same height, radius and type as primary).
class SecondaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool expand;
  const SecondaryButton(this.label, {super.key, this.icon, this.onPressed, this.expand = true});
  @override
  Widget build(BuildContext c) {
    final t = oneLine(label);
    final b = icon == null ? OutlinedButton(onPressed: onPressed, child: t) : OutlinedButton.icon(onPressed: onPressed, icon: Icon(icon, size: 20), label: t);
    return expand ? SizedBox(width: double.infinity, child: b) : b;
  }
}

/// Tertiary: text button for low-emphasis actions (Skip, Cancel, Clear, Export…).
class TertiaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  const TertiaryButton(this.label, {super.key, this.icon, this.onPressed});
  @override
  Widget build(BuildContext c) => icon == null ? TextButton(onPressed: onPressed, child: Text(label)) : TextButton.icon(onPressed: onPressed, icon: Icon(icon, size: 20), label: Text(label));
}

/// Grid of add actions (Photo/Voice/Text/Video/Doc/Part) – used by the step '+ Add' sheet
/// and the step capture page so both look the same.
class AddActionGrid extends StatelessWidget {
  final List<(IconData, String, Color)> options;
  final void Function(String) onPick;
  final int columns;
  const AddActionGrid({super.key, required this.options, required this.onPick, this.columns = 3});
  @override
  Widget build(BuildContext c) => GridView.count(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisCount: columns,
      mainAxisSpacing: Space.s,
      crossAxisSpacing: Space.s,
      childAspectRatio: 1.15,
      children: [
        for (final (ic, l, col) in options)
          Material(
              color: col.withValues(alpha: 0.12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.l), side: BorderSide(color: col.withValues(alpha: 0.45))),
              child: InkWell(
                  key: Key('add_opt_$l'),
                  customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.l)),
                  onTap: () => onPick(l),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [IconBadge(ic, col, size: 44), const SizedBox(height: 6), Text(l, style: const TextStyle(fontWeight: FontWeight.w700))]))),
      ]);
}

/// Step add options, in one place.
final stepAddOptions = <(IconData, String, Color)>[
  (Icons.photo_camera, 'Photo', AppColors.section['Photos']!), (Icons.mic, 'Voice', AppColors.section['Notes']!), (Icons.text_fields, 'Text', AppColors.section['SOPs']!),
  (Icons.videocam, 'Video', AppColors.section['Job history']!), (Icons.picture_as_pdf, 'Doc', AppColors.section['Manuals & documents']!), (Icons.inventory_2, 'Part', AppColors.section['Parts']!),
];

/// Compact, subtle add control: tonal "+" icon with a 48dp hit area and a tooltip.
/// Compact '+ Add' pill in a section's colour (48dp hit area). Used by every section header.
class AddButton extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;
  final Color? color;
  final String text;
  const AddButton(this.label, {super.key, required this.onPressed, this.color, this.text = 'Add'});
  @override
  Widget build(BuildContext c) {
    // v2.7.1: inside a container header it is a plain + icon in the container's accent, sitting just left of the ⋯.
    final scope = AccentScope.of(c);
    if (scope != null) {
      return IconButton(key: Key('add_$label'), tooltip: text == 'Add' ? 'Add $label' : '$text $label', icon: Icon(Icons.add, size: 24, color: scope), visualDensity: VisualDensity.compact, constraints: const BoxConstraints.tightFor(width: 44, height: 44), padding: EdgeInsets.zero, onPressed: onPressed);
    }
    final col = color ?? AppColors.accent;
    return Tooltip(
        message: 'Add $label',
        child: InkWell(
            key: Key('add_$label'),
            onTap: onPressed,
            customBorder: const StadiumBorder(),
            child: SizedBox(
                height: 44,
                child: Center(
                    child: Container(
                        height: 28,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: ShapeDecoration(color: col.withValues(alpha: 0.10), shape: StadiumBorder(side: BorderSide(color: col.withValues(alpha: 0.35)))),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.add, size: 16, color: col),
                          const SizedBox(width: 3),
                          Text(text, style: TextStyle(color: col, fontWeight: FontWeight.w700, fontSize: 12)),
                        ]))))));
  }
}

/// Subtle tonal pill with icon and label (48dp hit area).
class PillButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onPressed;
  const PillButton(this.icon, this.label, {super.key, required this.onPressed, this.color = AppColors.accent});
  @override
  Widget build(BuildContext c) => InkWell(
      onTap: onPressed,
      customBorder: const StadiumBorder(),
      child: SizedBox(
          height: 48,
          child: Center(
              child: Container(
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: ShapeDecoration(color: color.withValues(alpha: 0.16), shape: StadiumBorder(side: BorderSide(color: color.withValues(alpha: 0.55)))),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 18, color: color), const SizedBox(width: 6), Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 13))])))));
}

/// Small round glass button for use on top of a hero.
class HeroAction extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  const HeroAction(this.icon, this.tooltip, {super.key, required this.onPressed});
  @override
  Widget build(BuildContext c) => IconButton(
      key: Key('hero_${tooltip.toLowerCase().replaceAll(' ', '_')}'),
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(backgroundColor: Colors.black38, foregroundColor: Colors.white, minimumSize: const Size(44, 44), side: const BorderSide(color: Colors.white24)),
      icon: Icon(icon, size: 20));
}

/// Square photo thumbnail, or a tinted icon badge when there is no photo.
Widget thumbOr(ImageProvider? img, IconData icon, Color color, {double size = 44}) => img == null
    ? IconBadge(icon, color, size: size)
    : ClipRRect(borderRadius: BorderRadius.circular(Radii.m), child: Image(image: img, width: size, height: size, fit: BoxFit.cover));

class MiniAction extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool big;
  const MiniAction(this.icon, this.tooltip, {super.key, required this.onPressed, this.big = false});
  @override
  Widget build(BuildContext c) => Padding(
      padding: const EdgeInsets.only(right: 6),
      child: IconButton.filledTonal(
          key: Key('cap_$tooltip'),
          tooltip: tooltip,
          style: IconButton.styleFrom(minimumSize: Size.square(big ? 56 : 44), fixedSize: Size.square(big ? 56 : 44), padding: EdgeInsets.zero),
          onPressed: onPressed,
          icon: Icon(icon, size: big ? 26 : 20)));
}

/// Containers tell their header buttons which accent to use.
class AccentScope extends InheritedWidget {
  final Color color;
  const AccentScope({super.key, required this.color, required super.child});
  static Color? of(BuildContext c) => c.dependOnInheritedWidgetOfExactType<AccentScope>()?.color;
  @override
  bool updateShouldNotify(AccentScope o) => o.color != color;
}

class EmptyState extends StatelessWidget {
  final String text;
  final IconData icon;
  const EmptyState(this.text, {super.key, this.icon = Icons.inbox});
  @override
  Widget build(BuildContext c) {
    final o = Theme.of(c).colorScheme.outline;
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
        child: Row(children: [
          Container(padding: const EdgeInsets.all(6), decoration: BoxDecoration(color: o.withValues(alpha: 0.15), shape: BoxShape.circle), child: Icon(icon, size: 16, color: o)),
          const SizedBox(width: Space.m),
          Expanded(child: Text(text, style: TextStyle(fontStyle: FontStyle.italic, color: o))),
        ]));
  }
}

/// Standard empty state for a tab's main list (Assets, Jobs, SOPs, Parts, Docs): icon, title, hint and one action.
class ListEmpty extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title, hint;
  final String? action;
  final VoidCallback? onAction;
  const ListEmpty({super.key, required this.icon, required this.color, required this.title, required this.hint, this.action, this.onAction});
  /// The same block when a search or filter hides everything.
  const ListEmpty.noMatch({super.key, required this.color, String what = 'items', this.onAction})
      : icon = Icons.search_off, title = 'No matches', hint = 'No $what match the search or filters.', action = onAction == null ? null : 'Clear filters';
  @override
  Widget build(BuildContext c) => Padding(
      key: const Key('list_empty'),
      padding: const EdgeInsets.fromLTRB(Space.l, Space.xl, Space.l, Space.xl),
      child: Column(children: [
        Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: color.withValues(alpha: .14), shape: BoxShape.circle), child: Icon(icon, size: 32, color: color)),
        const SizedBox(height: Space.m),
        Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(hint, textAlign: TextAlign.center, style: TextStyle(color: Theme.of(c).colorScheme.onSurfaceVariant)),
        if (action != null) ...[const SizedBox(height: Space.m), SecondaryButton(action!, icon: Icons.add, expand: false, onPressed: onAction)],
      ]));
}

/// Standard filter chip row under a tab's hero: same height, spacing and chip style everywhere.
class FilterBar extends StatelessWidget {
  final List<Widget> chips;
  const FilterBar(this.chips, {super.key});
  @override
  Widget build(BuildContext c) => SizedBox(
      height: 52,
      child: ListView.separated(
          key: const Key('filter_bar'),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
          itemCount: chips.length,
          separatorBuilder: (_, _) => const SizedBox(width: 6),
          itemBuilder: (_, i) => chips[i]));
}

class AppFilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final ValueChanged<bool> onSelected;
  final IconData? icon;
  final Color? color;
  final int? count;
  const AppFilterChip(this.label, {super.key, required this.selected, required this.onSelected, this.icon, this.color, this.count});
  @override
  Widget build(BuildContext c) {
    final col = color ?? AppColors.accent;
    return FilterChip(
        showCheckmark: false,
        avatar: icon == null ? null : Icon(icon, size: 16, color: selected ? col : null),
        label: Text(count == null ? label : '$label $count'),
        selected: selected,
        onSelected: onSelected,
        selectedColor: col.withValues(alpha: .22),
        side: BorderSide(color: selected ? col : Theme.of(c).colorScheme.outlineVariant),
        shape: const StadiumBorder(),
        labelStyle: TextStyle(fontWeight: selected ? FontWeight.w700 : FontWeight.w500));
  }
}

class AppChip extends StatelessWidget {
  final String label;
  final IconData? icon;
  final Color? color;
  final VoidCallback? onTap;
  const AppChip(this.label, {super.key, this.icon, this.color, this.onTap});
  @override
  Widget build(BuildContext c) {
    final col = color ?? Theme.of(c).colorScheme.onSurfaceVariant;
    final chip = Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: col.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(Radii.pill), border: Border.all(color: col.withValues(alpha: 0.6))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 16, color: col), const SizedBox(width: 4)],
          Flexible(child: Text(label, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: col))),
        ]));
    return onTap == null ? chip : InkWell(borderRadius: BorderRadius.circular(Radii.pill), onTap: onTap, child: chip);
  }
}

class AppField extends StatelessWidget {
  final TextEditingController controller;
  final String? label, hint;
  final IconData? icon;
  final bool numeric;
  final ValueChanged<String>? onChanged;
  final int maxLines;
  const AppField({super.key, required this.controller, this.label, this.hint, this.icon, this.numeric = false, this.onChanged, this.maxLines = 1});
  @override
  Widget build(BuildContext c) => Padding(
      padding: const EdgeInsets.only(bottom: Space.m),
      child: TextField(
          controller: controller,
          onChanged: onChanged,
          maxLines: maxLines,
          minLines: 1,
          keyboardType: numeric ? const TextInputType.numberWithOptions(decimal: true, signed: true) : null,
          decoration: InputDecoration(labelText: label, hintText: hint, prefixIcon: icon == null ? null : Icon(icon))));
}

class Banner2 extends StatelessWidget {
  final String text;
  final Color color;
  final IconData icon;
  const Banner2(this.text, {super.key, this.color = AppColors.warn, this.icon = Icons.warning_amber});
  @override
  Widget build(BuildContext c) => Container(
      margin: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.s),
      padding: const EdgeInsets.all(Space.m),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(Radii.m)),
      child: Row(children: [
        Icon(icon, color: color.computeLuminance() > 0.4 ? Colors.black : Colors.white),
        const SizedBox(width: Space.s),
        Expanded(child: Text(text, style: TextStyle(fontWeight: FontWeight.w700, color: color.computeLuminance() > 0.4 ? Colors.black : Colors.white))),
      ]));
}


// ======================= v1.0 shared widgets =======================

/// Subtle fade + slide for every pushed page.
class FadeSlideTransitions extends PageTransitionsBuilder {
  const FadeSlideTransitions();
  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> a, Animation<double> b, Widget child) {
    final c = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
    return FadeTransition(opacity: c, child: SlideTransition(position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(c), child: child));
  }
}

/// Fade + slide up once, with a stagger.
class Appear extends StatelessWidget {
  final int order;
  final Widget child;
  const Appear(this.order, {super.key, required this.child});
  @override
  Widget build(BuildContext c) => TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 360 + order * 60),
      curve: Curves.easeOutCubic,
      builder: (_, v, w) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, (1 - v) * 16), child: w)),
      child: child);
}

/// Number that counts up from zero.
class CountUp extends StatelessWidget {
  final double value;
  final String Function(double) fmt;
  final TextStyle style;
  const CountUp(this.value, {super.key, required this.fmt, required this.style});
  @override
  Widget build(BuildContext c) => TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value), duration: const Duration(milliseconds: 850), curve: Curves.easeOutCubic,
      builder: (_, v, _) => Text(fmt(v), style: style));
}

/// Raised, rounded search field (or tappable bar when [onTap] is set).
/// THE search bar (one style everywhere): raised pill, amber search icon, hint, clear button.
/// Standard placement on tab roots: inside the HeroHeader `bottom` (see docs/ui-v2.md "Search").
class AppSearchField extends StatefulWidget {
  final TextEditingController? controller;
  final String hint;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onTap;
  final bool autofocus;
  final List<Widget> trailing;
  const AppSearchField({super.key, this.controller, required this.hint, this.onChanged, this.onTap, this.autofocus = false, this.trailing = const []});
  @override
  State<AppSearchField> createState() => _AppSearchFieldState();
}

class _AppSearchFieldState extends State<AppSearchField> {
  late final TextEditingController ctl = widget.controller ?? TextEditingController();
  void _changed() { if (mounted) setState(() {}); }
  @override
  void initState() { super.initState(); ctl.addListener(_changed); }
  @override
  void dispose() {
    ctl.removeListener(_changed);
    if (widget.controller == null) ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final scheme = Theme.of(c).colorScheme;
    final hintStyle = TextStyle(color: scheme.onSurfaceVariant, fontSize: 16);
    return Padding(
        padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.s),
        child: Material(
            elevation: 5,
            shadowColor: Colors.black54,
            color: scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(Radii.pill),
            child: SizedBox(
                height: 56,
                child: Row(children: [
                  const SizedBox(width: Space.l),
                  const Icon(Icons.search, color: AppColors.accent),
                  const SizedBox(width: Space.m),
                  Expanded(
                      child: widget.onTap != null
                          ? InkWell(onTap: widget.onTap, child: Align(alignment: Alignment.centerLeft, child: Text(widget.hint, style: hintStyle, maxLines: 1, overflow: TextOverflow.ellipsis)))
                          : TextField(
                              controller: ctl,
                              autofocus: widget.autofocus,
                              onChanged: widget.onChanged,
                              textInputAction: TextInputAction.search,
                              style: const TextStyle(fontSize: 16),
                              decoration: InputDecoration(hintText: widget.hint, hintStyle: hintStyle, hintMaxLines: 1, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, filled: false, isDense: true, contentPadding: EdgeInsets.zero))),
                  if (ctl.text.isNotEmpty) IconButton(key: const Key('search_clear'), tooltip: 'Clear', icon: const Icon(Icons.close), onPressed: () { ctl.clear(); widget.onChanged?.call(''); }),
                  ...widget.trailing,
                  const SizedBox(width: Space.xs),
                ]))));
  }
}

/// List row inside a tinted card with an icon badge.
/// v2.15 EXPLORATORY layout drafts (Settings › Appearance › Layout preview). Not the default.
/// 0 = Standard (cards under a hero card) · 1 = Banner (hero runs edge to edge under the header)
/// 2 = Flat list (list boxes become rows on one surface) · 3 = One surface (banner + flat rows + the section's colour fading down the page).
/// v2.16: Banner (1) is the standard design for everyone; the others stay selectable in Layout preview.
const kDefaultDraft = 1;
final heroDraft = ValueNotifier<int>(kDefaultDraft);
const heroDraftNames = ['Classic cards', 'Standard', 'Flat list', 'One surface'];
const heroDraftHints = ['The v2.15 look: a floating hero card, then boxed cards', 'Banner hero edge to edge under the header (default)', 'List boxes become rows on one surface', 'Banner + rows + the section colour fading down the page'];
const _kDraft = 'fixit_hero_draft_v216'; // new key: everyone starts on Banner in v2.16
bool get draftBanner => heroDraft.value == 1 || heroDraft.value == 3;
bool get draftFlat => heroDraft.value == 2 || heroDraft.value == 3;
Future<void> loadHeroDraft() async { try { heroDraft.value = ((await SharedPreferences.getInstance()).getInt(_kDraft) ?? kDefaultDraft).clamp(0, 3); } catch (_) {} }
Future<void> setHeroDraft(int v) async { heroDraft.value = v; try { await (await SharedPreferences.getInstance()).setInt(_kDraft, v); } catch (_) {} }

/// Drafts 2/3: every card on a tab page becomes a flat row (no box, hairline divider); draft 3 also lets the page tint show through.
ThemeData draftTheme(ThemeData t, int d) => t.copyWith(
    scaffoldBackgroundColor: d == 3 ? Colors.transparent : null,
    cardTheme: CardThemeData(
        color: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        elevation: 0,
        margin: const EdgeInsets.symmetric(horizontal: Space.l),
        shape: Border(bottom: BorderSide(color: t.colorScheme.outlineVariant.withValues(alpha: .35)))));

/// Page background for a section tab: plain, or (draft 3) the section colour fading down from the top.
class SectionSurface extends StatelessWidget {
  final Color color;
  final Widget child;
  const SectionSurface({super.key, required this.color, required this.child});
  @override
  Widget build(BuildContext c) => ValueListenableBuilder<int>(
      valueListenable: heroDraft,
      builder: (_, d, _) => d != 3 ? child : DecoratedBox(
          decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.lerp(color, Colors.black, .45)!.withValues(alpha: .75), Color.lerp(color, Colors.black, .7)!.withValues(alpha: .45), color.withValues(alpha: .08)], stops: const [0, .45, 1])),
          child: child));
}

class ListCard extends StatelessWidget {
  final IconData? icon;
  final Widget? leading;
  final Color color;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  /// v2.35: long-press opens the item's options panel.
  final VoidCallback? onLongPress;
  /// v2.35: one line of status tags under the subtitle (kept within the fixed row height).
  final List<Widget>? tags;
  /// Standard fixed height for top-level section lists (Jobs, Parts, Assets, SOPs).
  final bool fixed;
  static const fixedHeight = 80.0;
  /// v2.39: multi-select. With a controller and an id, long-press starts selection (the pressed row is ticked), taps toggle while it
  /// is on, the row shows a tick and a highlight, and the row's own ⋯ button is hidden. Without one the card is unchanged.
  final SelectionController? selection;
  final Object? selectionId;
  const ListCard({super.key, this.icon, this.leading, required this.color, required this.title, this.subtitle, this.trailing, this.onTap, this.fixed = false, this.onLongPress, this.tags, this.selection, this.selectionId});
  @override
  Widget build(BuildContext c) {
    final sel = selection;
    if (sel == null) return _build(c, false, false, onTap, onLongPress);
    return ListenableBuilder(listenable: sel, builder: (c, _) {
      final id = selectionId, active = sel.active, on = active && sel.has(id);
      return _build(c, active, on,
          active ? () => sel.toggle(id) : onTap,
          active ? () => sel.toggle(id) : () { selectHaptic(); sel.enter(id); });
    });
  }

  Widget _build(BuildContext c, bool selecting, bool on, VoidCallback? tap, VoidCallback? longPress) =>
      ValueListenableBuilder<int>(valueListenable: heroDraft, builder: (_, _, _) => draftFlat ? _flat(c, selecting, on, tap, longPress) : _card(c, selecting, on, tap, longPress));

  /// Draft 2/3: a row on the page surface with a hairline divider, no box.
  Widget _flat(BuildContext c, bool selecting, bool on, VoidCallback? tap, VoidCallback? longPress) => InkWell(
      onTap: tap,
      onLongPress: longPress,
      child: Container(
          decoration: BoxDecoration(color: on ? selectedTint(c) : null, border: Border(bottom: BorderSide(color: Theme.of(c).colorScheme.outlineVariant.withValues(alpha: .35)))),
          margin: const EdgeInsets.symmetric(horizontal: Space.l),
          constraints: _box(c),
          padding: const EdgeInsets.fromLTRB(0, Space.s, 0, Space.s),
          child: _row(c, selecting, on, tap)));

  /// v2.30.3: fixed rows grow with large text (1.3x / 2x) instead of cutting the subtitle off.
  BoxConstraints _box(BuildContext c) {
    final k = MediaQuery.textScalerOf(c).scale(14) / 14;
    return fixed ? (k <= 1.05 ? const BoxConstraints.tightFor(height: fixedHeight) : BoxConstraints.tightFor(height: fixedHeight * k.clamp(1.0, 2.2))) : const BoxConstraints(minHeight: 64);
  }

  Widget _card(BuildContext c, bool selecting, bool on, VoidCallback? tap, VoidCallback? longPress) => Card(
      margin: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 5),
      clipBehavior: Clip.antiAlias,
      color: on ? selectedTint(c) : null,
      shape: on ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.m), side: const BorderSide(color: AppColors.accent, width: 2)) : null,
      child: InkWell(
          onTap: tap,
          onLongPress: longPress,
          child: Container(
              decoration: BoxDecoration(gradient: LinearGradient(colors: [color.withValues(alpha: 0.10), Colors.transparent], stops: const [0, 0.6])),
              constraints: _box(c),
              padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.s, Space.s),
              child: _row(c, selecting, on, tap))));

  Widget _row(BuildContext c, bool selecting, bool on, VoidCallback? tap) => Row(children: [
                if (selecting) SelectTick(on),
                leading ?? IconBadge(icon ?? Icons.circle, color),
                const SizedBox(width: Space.m),
                Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text(title, maxLines: fixed ? 1 : 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  if (subtitle != null) Text(subtitle!, maxLines: tags?.isNotEmpty == true ? 1 : 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: Theme.of(c).colorScheme.onSurfaceVariant)),
                  if (tags?.isNotEmpty == true) ClipRect(child: SingleChildScrollView(scrollDirection: Axis.horizontal, physics: const NeverScrollableScrollPhysics(), child: Row(children: tags!))),
                ])),
                selecting ? const SizedBox(width: Space.s) : (trailing ?? (tap != null ? Icon(Icons.chevron_right, color: Theme.of(c).colorScheme.outline) : const SizedBox())),
              ]);
}

/// Round tinted icon badge.
class IconBadge extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;
  const IconBadge(this.icon, this.color, {super.key, this.size = 40});
  @override
  Widget build(BuildContext c) => Container(width: size, height: size, decoration: BoxDecoration(color: color.withValues(alpha: 0.2), shape: BoxShape.circle), child: Icon(icon, color: color, size: size * 0.5));
}

/// Coloured section label with a small badge.
/// THE standard section header: yellow label on the left, optional count (or widget) on the right.
class SectionLabel extends StatelessWidget {
  final String text;
  final Color color; // kept for call-site compatibility; the label is always the standard yellow (v2.6)
  final IconData? icon;
  final int? count;
  final Widget? trailing;
  const SectionLabel(this.text, {super.key, this.color = AppColors.accent, this.icon, this.count, this.trailing});
  static const _st = TextStyle(color: AppColors.accent, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.1);
  @override
  Widget build(BuildContext c) => Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, Space.xs),
      child: Row(children: [
        if (icon != null) ...[Icon(icon, size: 16, color: AppColors.accent), const SizedBox(width: 6)],
        Expanded(child: Text(text.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: _st)),
        if (count != null) Text('$count', key: Key('count_$text'), style: _st.copyWith(fontSize: 13)),
        ?trailing,
      ]));
}

/// Standard short message at the bottom of the screen. Safe to call after an await (does nothing if the page has gone).
void snack(BuildContext c, String m) {
  if (!c.mounted) return;
  ScaffoldMessenger.maybeOf(c)?.showSnackBar(SnackBar(content: Text(m)));
}
